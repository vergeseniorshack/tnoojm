import Foundation

struct MarketSnapshot: Sendable {
    var candles: [Candle]
    /// Latest traded / marked price when available (Yahoo `regularMarketPrice`).
    var livePrice: Double?
}

enum YahooFinanceClient {
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    static func fetchSnapshot(
        symbol: MarketSymbol,
        interval: ChartInterval,
        limit: Int
    ) async throws -> MarketSnapshot {
        let encoded = symbol.apiSymbol.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
            ?? symbol.apiSymbol
        var components = URLComponents(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)")!
        components.queryItems = [
            URLQueryItem(name: "interval", value: interval.yahooInterval),
            URLQueryItem(name: "range", value: interval.yahooRange),
            URLQueryItem(name: "includePrePost", value: "false")
        ]
        let data = try await get(components.url!)
        return try parseChart(data, limit: limit)
    }

    static func fetchCandles(
        symbol: MarketSymbol,
        interval: ChartInterval,
        limit: Int
    ) async throws -> [Candle] {
        try await fetchSnapshot(symbol: symbol, interval: interval, limit: limit).candles
    }

    static func search(query: String, kind: AssetKind, limit: Int = 40) async throws -> [MarketSymbol] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }

        var components = URLComponents(string: "https://query1.finance.yahoo.com/v1/finance/search")!
        components.queryItems = [
            URLQueryItem(name: "q", value: q),
            URLQueryItem(name: "quotesCount", value: "\(max(limit, 20))"),
            URLQueryItem(name: "newsCount", value: "0"),
            URLQueryItem(name: "listsCount", value: "0"),
            URLQueryItem(name: "enableFuzzyQuery", value: "false")
        ]
        let data = try await get(components.url!)
        let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
        let quotes = decoded.quotes ?? []

        var results: [MarketSymbol] = []
        var seen = Set<String>()
        for quote in quotes {
            guard let symbol = mapQuote(quote, preferredKind: kind) else { continue }
            guard symbol.kind == kind else { continue }
            guard seen.insert(symbol.id).inserted else { continue }
            results.append(symbol)
            if results.count >= limit { break }
        }
        return results
    }

    // MARK: - Networking

    private static func get(_ url: URL) async throws -> Data {
        var lastError: Error = URLError(.badServerResponse)
        for attempt in 0..<3 {
            var request = URLRequest(url: url)
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("application/json,text/plain,*/*", forHTTPHeaderField: "Accept")
            request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
            request.timeoutInterval = 20
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw URLError(.badServerResponse)
                }
                if http.statusCode == 429 {
                    let delay = UInt64((attempt + 1) * 800_000_000)
                    try await Task.sleep(nanoseconds: delay)
                    lastError = URLError(.resourceUnavailable)
                    continue
                }
                guard (200..<300).contains(http.statusCode) else {
                    throw URLError(.badServerResponse)
                }
                return data
            } catch {
                lastError = error
                if attempt < 2 {
                    try await Task.sleep(nanoseconds: 400_000_000)
                }
            }
        }
        throw lastError
    }

    // MARK: - Chart parse

    private static func parseChart(_ data: Data, limit: Int) throws -> MarketSnapshot {
        let decoded = try JSONDecoder().decode(ChartResponse.self, from: data)
        guard let result = decoded.chart.result?.first else {
            throw URLError(.cannotParseResponse)
        }

        let livePrice = result.meta?.regularMarketPrice
        let timestamps = result.timestamp ?? []
        let quote = result.indicators.quote.first

        var candles: [Candle] = []
        if let quote {
            let opens = quote.open
            let highs = quote.high
            let lows = quote.low
            let closes = quote.close
            candles.reserveCapacity(timestamps.count)

            for i in timestamps.indices {
                guard i < opens.count, i < highs.count, i < lows.count, i < closes.count,
                      let open = opens[i], let high = highs[i], let low = lows[i], let close = closes[i],
                      open.isFinite, high.isFinite, low.isFinite, close.isFinite
                else { continue }

                candles.append(
                    Candle(
                        openTime: Date(timeIntervalSince1970: TimeInterval(timestamps[i])),
                        open: open,
                        high: high,
                        low: low,
                        close: close,
                        isClosed: true
                    )
                )
            }
        }

        if candles.count > limit {
            candles = Array(candles.suffix(limit))
        }

        // Prefer live mark on the forming bar when Yahoo left trailing nulls.
        if let livePrice, livePrice.isFinite, !candles.isEmpty {
            let last = candles[candles.count - 1]
            candles[candles.count - 1] = Candle(
                openTime: last.openTime,
                open: last.open,
                high: max(last.high, livePrice),
                low: min(last.low, livePrice),
                close: livePrice,
                isClosed: false
            )
        }

        guard !candles.isEmpty || livePrice != nil else {
            throw URLError(.cannotParseResponse)
        }

        if candles.isEmpty, let livePrice {
            let now = Date()
            candles = [
                Candle(openTime: now, open: livePrice, high: livePrice, low: livePrice, close: livePrice, isClosed: false)
            ]
        } else {
            candles = candles.enumerated().map { index, candle in
                Candle(
                    openTime: candle.openTime,
                    open: candle.open,
                    high: candle.high,
                    low: candle.low,
                    close: candle.close,
                    isClosed: index < candles.count - 1
                )
            }
        }

        return MarketSnapshot(candles: candles, livePrice: livePrice ?? candles.last?.close)
    }

    // MARK: - Search mapping

    private static func mapQuote(_ quote: SearchQuote, preferredKind: AssetKind) -> MarketSymbol? {
        guard let symbol = quote.symbol, !symbol.isEmpty else { return nil }
        let quoteType = (quote.quoteType ?? "").uppercased()
        let typeDisp = (quote.typeDisp ?? "").uppercased()
        let shortName = quote.shortname ?? quote.longname ?? symbol

        if preferredKind == .metal {
            if isMetalSymbol(symbol) || quoteType == "FUTURE" && isMetalName(shortName) {
                return metalSymbol(api: symbol, name: shortName)
            }
            if quoteType == "ETF" && isMetalETF(symbol, name: shortName) {
                return MarketSymbol(kind: .metal, apiSymbol: symbol, ticker: symbol, quoteLabel: "USD")
            }
            if quoteType == "CURRENCY" && symbol.uppercased().contains("XAU") {
                return MarketSymbol(
                    kind: .metal,
                    apiSymbol: symbol,
                    ticker: MarketSymbol.fxDisplayTicker(symbol),
                    quoteLabel: "FX"
                )
            }
            return nil
        }

        switch preferredKind {
        case .stock:
            guard quoteType == "EQUITY" || quoteType == "ETF" || typeDisp == "EQUITY" || typeDisp == "ETF" else {
                return nil
            }
            let ticker = displayStockTicker(symbol)
            let quoteLabel: String
            if symbol.hasSuffix(".KS") || symbol.hasSuffix(".KQ") {
                quoteLabel = "KRW"
            } else if let currency = quote.currency, !currency.isEmpty {
                quoteLabel = currency.uppercased()
            } else {
                quoteLabel = "USD"
            }
            let name = cleanedName(quote.shortname ?? quote.longname)
            return MarketSymbol(
                kind: .stock,
                apiSymbol: symbol,
                ticker: ticker,
                quoteLabel: quoteLabel,
                name: name
            )

        case .index:
            guard quoteType == "INDEX" || typeDisp == "INDEX" || symbol.hasPrefix("^") else {
                return nil
            }
            let name = cleanedName(quote.shortname ?? quote.longname)
            return MarketSymbol(
                kind: .index,
                apiSymbol: symbol,
                ticker: MarketSymbol.indexDisplayTicker(symbol),
                quoteLabel: "IDX",
                name: name
            )

        case .fx:
            guard quoteType == "CURRENCY" || typeDisp == "CURRENCY" || symbol.hasSuffix("=X") else {
                return nil
            }
            return MarketSymbol(
                kind: .fx,
                apiSymbol: symbol,
                ticker: MarketSymbol.fxDisplayTicker(symbol),
                quoteLabel: "FX"
            )

        case .crypto, .metal:
            return nil
        }
    }

    private static func cleanedName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func displayStockTicker(_ api: String) -> String {
        if let dot = api.firstIndex(of: ".") {
            return String(api[..<dot])
        }
        return api
    }

    private static func isMetalSymbol(_ symbol: String) -> Bool {
        let s = symbol.uppercased()
        return s == "GC=F" || s == "SI=F" || s == "HG=F"
            || s.hasPrefix("XAU") || s == "GLD" || s == "IAU" || s == "SGOL"
    }

    private static func isMetalName(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.contains("gold") || n.contains("silver") || n.contains("xau")
    }

    private static func isMetalETF(_ symbol: String, name: String) -> Bool {
        let s = symbol.uppercased()
        if ["GLD", "IAU", "SGOL", "GLDM", "BAR", "OUNZ"].contains(s) { return true }
        return name.lowercased().contains("gold")
    }

    private static func metalSymbol(api: String, name: String) -> MarketSymbol {
        let upper = api.uppercased()
        let ticker: String
        if upper == "GC=F" { ticker = "GOLD" }
        else if upper == "SI=F" { ticker = "SILVER" }
        else if upper.hasSuffix("=X") { ticker = MarketSymbol.fxDisplayTicker(api) }
        else { ticker = api }
        let quote = upper.hasSuffix("=X") ? "FX" : "USD"
        return MarketSymbol(kind: .metal, apiSymbol: api, ticker: ticker, quoteLabel: quote)
    }
}

// MARK: - DTOs

private struct ChartResponse: Decodable {
    let chart: ChartBody
}

private struct ChartBody: Decodable {
    let result: [ChartResult]?
}

private struct ChartResult: Decodable {
    let meta: ChartMeta?
    let timestamp: [Int]?
    let indicators: ChartIndicators
}

private struct ChartMeta: Decodable {
    let regularMarketPrice: Double?
}

private struct ChartIndicators: Decodable {
    let quote: [ChartQuote]
}

private struct ChartQuote: Decodable {
    let open: [Double?]
    let high: [Double?]
    let low: [Double?]
    let close: [Double?]
}

private struct SearchResponse: Decodable {
    let quotes: [SearchQuote]?
}

private struct SearchQuote: Decodable {
    let symbol: String?
    let shortname: String?
    let longname: String?
    let quoteType: String?
    let typeDisp: String?
    let currency: String?
}
