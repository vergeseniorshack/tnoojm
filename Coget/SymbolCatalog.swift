import Foundation

@MainActor
final class SymbolCatalog: ObservableObject {
    static let shared = SymbolCatalog()

    @Published private(set) var cryptoSymbols: [MarketSymbol] = MarketSymbol.cryptoFavorites
    @Published private(set) var isLoading = false
    @Published private(set) var lastError: String?
    @Published private(set) var didLoadCrypto = false
    @Published private(set) var searchResults: [MarketSymbol] = []
    @Published private(set) var isSearching = false

    private var loadTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?

    func ensureLoaded() {
        guard !didLoadCrypto, loadTask == nil else { return }
        loadTask = Task { await reloadCrypto() }
    }

    func reloadCrypto() async {
        isLoading = true
        lastError = nil
        defer {
            isLoading = false
            loadTask = nil
        }

        do {
            let url = URL(string: "https://api.binance.com/api/v3/exchangeInfo")!
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }

            let decoded = try JSONDecoder().decode(ExchangeInfo.self, from: data)
            let usdt = decoded.symbols
                .filter { $0.status == "TRADING" && $0.quoteAsset == "USDT" && $0.isSpotTradingAllowed }
                .map { MarketSymbol(cryptoPair: $0.symbol.lowercased()) }
                .sorted { $0.ticker < $1.ticker }

            let resolved: [MarketSymbol] = usdt.isEmpty
                ? decoded.symbols
                    .filter { $0.status == "TRADING" && $0.symbol.hasSuffix("USDT") }
                    .map { MarketSymbol(cryptoPair: $0.symbol.lowercased()) }
                    .sorted { $0.ticker < $1.ticker }
                : usdt

            guard !resolved.isEmpty else {
                throw URLError(.cannotParseResponse)
            }

            cryptoSymbols = resolved
            didLoadCrypto = true
        } catch {
            lastError = error.localizedDescription
            if cryptoSymbols.isEmpty {
                cryptoSymbols = MarketSymbol.cryptoFavorites
            }
        }
    }

    /// Local filter for crypto; Yahoo remote search for other kinds (call `refreshSearch` for live results).
    func seeds(for kind: AssetKind) -> [MarketSymbol] {
        MarketSymbol.favorites(for: kind)
    }

    func searchCrypto(_ query: String, limit: Int = 80) -> [MarketSymbol] {
        let q = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: "/", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "USDT", with: "")

        if q.isEmpty {
            return Array(cryptoSymbols.prefix(limit))
        }

        let exact = cryptoSymbols.filter { $0.ticker == q }
        let prefix = cryptoSymbols.filter { $0.ticker != q && $0.ticker.hasPrefix(q) }
        let contains = cryptoSymbols.filter {
            $0.ticker != q && !$0.ticker.hasPrefix(q) && $0.ticker.contains(q)
        }
        return Array((exact + prefix + contains).prefix(limit))
    }

    func results(for kind: AssetKind, query: String) -> [MarketSymbol] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .crypto:
            return searchCrypto(q)
        case .stock, .index, .fx, .metal:
            if q.isEmpty {
                return seeds(for: kind)
            }
            if searchResults.isEmpty && !isSearching {
                return filterSeeds(seeds(for: kind), query: q)
            }
            return searchResults
        }
    }

    func refreshSearch(kind: AssetKind, query: String) {
        searchTask?.cancel()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)

        guard kind != .crypto else {
            searchResults = []
            isSearching = false
            return
        }

        if q.isEmpty {
            searchResults = []
            isSearching = false
            return
        }

        isSearching = true
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 280_000_000)
            guard !Task.isCancelled else { return }
            do {
                var remote = try await YahooFinanceClient.search(query: q, kind: kind)
                let local = filterSeeds(seeds(for: kind), query: q)
                // Prefer curated matches first, then remote.
                var seen = Set<String>()
                var merged: [MarketSymbol] = []
                for symbol in local + remote {
                    guard seen.insert(symbol.id).inserted else { continue }
                    merged.append(symbol)
                }
                remote = merged
                guard !Task.isCancelled else { return }
                searchResults = remote
                lastError = nil
            } catch {
                guard !Task.isCancelled else { return }
                searchResults = filterSeeds(seeds(for: kind), query: q)
                lastError = error.localizedDescription
            }
            isSearching = false
        }
    }

    func clearSearch() {
        searchTask?.cancel()
        searchTask = nil
        searchResults = []
        isSearching = false
    }

    private func filterSeeds(_ symbols: [MarketSymbol], query: String) -> [MarketSymbol] {
        let q = query.uppercased()
            .replacingOccurrences(of: "/", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard !q.isEmpty else { return symbols }
        return symbols.filter {
            $0.ticker.uppercased().replacingOccurrences(of: "/", with: "").contains(q)
                || $0.apiSymbol.uppercased().contains(q)
                || ($0.name?.uppercased().replacingOccurrences(of: " ", with: "").contains(q) == true)
        }
    }
}

private struct ExchangeInfo: Decodable {
    let symbols: [ExchangeSymbol]
}

private struct ExchangeSymbol: Decodable {
    let symbol: String
    let status: String
    let quoteAsset: String
    let isSpotTradingAllowed: Bool

    enum CodingKeys: String, CodingKey {
        case symbol, status, quoteAsset, isSpotTradingAllowed
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        symbol = try c.decode(String.self, forKey: .symbol)
        status = try c.decode(String.self, forKey: .status)
        quoteAsset = try c.decodeIfPresent(String.self, forKey: .quoteAsset) ?? ""
        isSpotTradingAllowed = try c.decodeIfPresent(Bool.self, forKey: .isSpotTradingAllowed) ?? true
    }
}
