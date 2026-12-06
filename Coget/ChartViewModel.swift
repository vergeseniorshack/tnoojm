import Foundation
import Combine

@MainActor
final class ChartViewModel: ObservableObject {
    @Published private(set) var candles: [Candle] = []
    @Published private(set) var lastPrice: Double?
    @Published private(set) var changePercent: Double?
    @Published private(set) var isConnected = false
    @Published private(set) var lastTickAt: Date?
    @Published private(set) var recentSymbols: [MarketSymbol] = MarketSymbol.indexFavorites
    @Published var symbol: MarketSymbol = .kospi {
        didSet {
            guard oldValue != symbol else { return }
            remember(symbol)
            reconnect()
        }
    }
    @Published var interval: ChartInterval = .m5 {
        didSet { if oldValue != interval { reconnect() } }
    }

    var isStale: Bool {
        guard let lastTickAt else { return true }
        return Date().timeIntervalSince(lastTickAt) > 10
    }

    private var webSocketTask: URLSessionWebSocketTask?
    private var session: URLSession?
    private var reconnectTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var bootstrapTask: Task<Void, Never>?
    private var flushTask: Task<Void, Never>?
    private var connectionGeneration = 0
    private let maxCandles = 120
    private let maxRecent = 12

    // Staging buffer — mutated often; flushed to @Published on a throttle.
    private var stagedCandles: [Candle] = []
    private var stagedPrice: Double?
    private var stagedTickAt: Date?
    private var uiDirty = false
    private var lastFlushAt: Date = .distantPast
    private let uiMinInterval: TimeInterval = 0.35

    private let streamBases = [
        "wss://stream.binance.com:443",
        "wss://data-stream.binance.vision",
        "wss://stream.binance.com:9443"
    ]
    private var streamBaseIndex = 0

    private let binanceRESTBases = [
        "https://api.binance.com",
        "https://data-api.binance.vision"
    ]
    private var binanceRESTIndex = 0

    func start() {
        SymbolCatalog.shared.ensureLoaded()
        bootstrapTask?.cancel()
        bootstrapTask = Task { await bootstrap() }
    }

    func stop() {
        connectionGeneration += 1
        reconnectTask?.cancel()
        reconnectTask = nil
        pollTask?.cancel()
        pollTask = nil
        pingTask?.cancel()
        pingTask = nil
        bootstrapTask?.cancel()
        bootstrapTask = nil
        flushTask?.cancel()
        flushTask = nil
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
        session?.invalidateAndCancel()
        session = nil
        if isConnected { isConnected = false }
    }

    func select(_ symbol: MarketSymbol) {
        self.symbol = symbol
    }

    func cycleSymbol() {
        let all = recentSymbols.isEmpty ? MarketSymbol.indexFavorites : recentSymbols
        guard let idx = all.firstIndex(of: symbol) else {
            symbol = all[0]
            return
        }
        symbol = all[(idx + 1) % all.count]
    }

    func cycleInterval() {
        let all = ChartInterval.allCases
        guard let idx = all.firstIndex(of: interval) else { return }
        interval = all[(idx + 1) % all.count]
    }

    private func remember(_ symbol: MarketSymbol) {
        var next = recentSymbols.filter { $0 != symbol }
        next.insert(symbol, at: 0)
        if next.count > maxRecent {
            next = Array(next.prefix(maxRecent))
        }
        if next != recentSymbols {
            recentSymbols = next
        }
    }

    private func reconnect() {
        stop()
        start()
    }

    private func bootstrap() async {
        let generation = connectionGeneration
        stagedCandles = []
        stagedPrice = nil
        stagedTickAt = nil
        candles = []
        lastPrice = nil
        changePercent = nil
        lastTickAt = nil

        if let snapshot = try? await fetchSnapshot() {
            guard generation == connectionGeneration else { return }
            applySnapshot(snapshot, flushImmediately: true)
            if symbol.kind != .crypto || !interval.supportsBinanceWebSocket {
                isConnected = true
            }
        }
        guard generation == connectionGeneration else { return }

        if symbol.kind == .crypto && interval.supportsBinanceWebSocket {
            connectWebSocket(generation: generation)
        }
        startPolling(generation: generation)
    }

    // MARK: - UI throttle

    private func markUIDirty(immediate: Bool = false) {
        uiDirty = true
        if immediate {
            flushUI()
            return
        }
        let elapsed = Date().timeIntervalSince(lastFlushAt)
        if elapsed >= uiMinInterval {
            flushUI()
            return
        }
        if flushTask == nil {
            let delay = UInt64((uiMinInterval - elapsed) * 1_000_000_000)
            flushTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: delay)
                await MainActor.run {
                    self?.flushTask = nil
                    self?.flushUI()
                }
            }
        }
    }

    private func flushUI() {
        guard uiDirty else { return }
        uiDirty = false
        lastFlushAt = Date()

        if stagedCandles != candles {
            candles = stagedCandles
        }
        if stagedPrice != lastPrice {
            lastPrice = stagedPrice
        }
        if stagedTickAt != lastTickAt {
            lastTickAt = stagedTickAt
        }
        updateStatsFromStaged()
    }

    private func updateStatsFromStaged() {
        guard let first = stagedCandles.first, first.open > 0 else {
            if changePercent != nil { changePercent = nil }
            return
        }
        let price = stagedPrice ?? stagedCandles.last?.close
        guard let price else {
            if changePercent != nil { changePercent = nil }
            return
        }
        let next = ((price - first.open) / first.open) * 100
        if changePercent != next {
            changePercent = next
        }
    }

    // MARK: - Polling / history

    private func startPolling(generation: Int) {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, generation == self.connectionGeneration else { return }

                if self.symbol.kind == .crypto {
                    let useSocket = self.interval.supportsBinanceWebSocket
                    let socketFresh = useSocket
                        && self.isConnected
                        && self.stagedTickAt.map { Date().timeIntervalSince($0) < 4 } == true

                    if !socketFresh {
                        if let snapshot = try? await self.fetchSnapshot() {
                            guard generation == self.connectionGeneration else { return }
                            self.applySnapshot(snapshot, flushImmediately: true)
                            if !useSocket, !self.isConnected { self.isConnected = true }
                        }
                        if useSocket, let price = try? await self.fetchBookTicker() {
                            guard generation == self.connectionGeneration else { return }
                            self.stagedPrice = price
                            self.stagedTickAt = Date()
                            self.markUIDirty(immediate: true)
                        }
                    }
                } else {
                    if let snapshot = try? await self.fetchSnapshot() {
                        guard generation == self.connectionGeneration else { return }
                        self.applySnapshot(snapshot, flushImmediately: true)
                        if !self.isConnected { self.isConnected = true }
                    }
                }

                // Yahoo/markets: faster poll so regularMarketPrice stays fresh.
                let delay: UInt64 = self.symbol.kind == .crypto ? 5_000_000_000 : 2_500_000_000
                try? await Task.sleep(nanoseconds: delay)
            }
        }
    }

    private func applySnapshot(_ snapshot: MarketSnapshot, flushImmediately: Bool) {
        applyHistory(snapshot.candles, flushImmediately: false)
        if let live = snapshot.livePrice, live.isFinite {
            if var last = stagedCandles.last {
                last = Candle(
                    openTime: last.openTime,
                    open: last.open,
                    high: max(last.high, live),
                    low: min(last.low, live),
                    close: live,
                    isClosed: false
                )
                stagedCandles[stagedCandles.count - 1] = last
            }
            stagedPrice = live
            stagedTickAt = Date()
        }
        markUIDirty(immediate: flushImmediately)
    }

    private func applyHistory(_ history: [Candle], flushImmediately: Bool) {
        guard !history.isEmpty else { return }

        if let live = stagedCandles.last, !live.isClosed,
           let histLast = history.last {
            if live.openTime == histLast.openTime {
                let merged = Candle(
                    openTime: live.openTime,
                    open: histLast.open,
                    high: max(live.high, histLast.high),
                    low: min(live.low, histLast.low),
                    close: live.close,
                    isClosed: false
                )
                stagedCandles = Array(history.dropLast()) + [merged]
            } else if live.openTime > histLast.openTime {
                stagedCandles = history + [live]
            } else {
                stagedCandles = history
            }
        } else {
            stagedCandles = history
        }

        if stagedCandles.count > maxCandles {
            stagedCandles = Array(stagedCandles.suffix(maxCandles))
        }
        stagedPrice = stagedCandles.last?.close
        stagedTickAt = Date()
        markUIDirty(immediate: flushImmediately)
    }

    private func fetchSnapshot() async throws -> MarketSnapshot {
        switch symbol.kind {
        case .crypto:
            let candles = try await fetchBinanceHistory()
            return MarketSnapshot(candles: candles, livePrice: candles.last?.close)
        case .stock, .index, .fx, .metal:
            return try await YahooFinanceClient.fetchSnapshot(
                symbol: symbol,
                interval: interval,
                limit: maxCandles
            )
        }
    }

    private func fetchBinanceHistory() async throws -> [Candle] {
        var lastError: Error = URLError(.badServerResponse)
        for offset in 0..<binanceRESTBases.count {
            let base = binanceRESTBases[(binanceRESTIndex + offset) % binanceRESTBases.count]
            var components = URLComponents(string: "\(base)/api/v3/klines")!
            components.queryItems = [
                URLQueryItem(name: "symbol", value: symbol.apiSymbol.uppercased()),
                URLQueryItem(name: "interval", value: interval.binanceInterval),
                URLQueryItem(name: "limit", value: "\(maxCandles)")
            ]
            do {
                let (data, response) = try await URLSession.shared.data(from: components.url!)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    throw URLError(.badServerResponse)
                }
                guard let rows = try JSONSerialization.jsonObject(with: data) as? [[Any]] else {
                    throw URLError(.cannotParseResponse)
                }
                let parsed: [Candle] = rows.compactMap { row in
                    guard row.count >= 7,
                          let openTimeMs = Self.jsonNumber(row[0]),
                          let open = Self.jsonNumber(row[1]),
                          let high = Self.jsonNumber(row[2]),
                          let low = Self.jsonNumber(row[3]),
                          let close = Self.jsonNumber(row[4])
                    else { return nil }
                    return Candle(
                        openTime: Date(timeIntervalSince1970: openTimeMs / 1000),
                        open: open,
                        high: high,
                        low: low,
                        close: close,
                        isClosed: true
                    )
                }
                guard !parsed.isEmpty else { throw URLError(.cannotParseResponse) }
                binanceRESTIndex = (binanceRESTIndex + offset) % binanceRESTBases.count
                return parsed.enumerated().map { index, candle in
                    Candle(
                        openTime: candle.openTime,
                        open: candle.open,
                        high: candle.high,
                        low: candle.low,
                        close: candle.close,
                        isClosed: index < parsed.count - 1
                    )
                }
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func fetchBookTicker() async throws -> Double {
        var lastError: Error = URLError(.badServerResponse)
        for offset in 0..<binanceRESTBases.count {
            let base = binanceRESTBases[(binanceRESTIndex + offset) % binanceRESTBases.count]
            var components = URLComponents(string: "\(base)/api/v3/ticker/bookTicker")!
            components.queryItems = [URLQueryItem(name: "symbol", value: symbol.apiSymbol.uppercased())]
            do {
                let (data, response) = try await URLSession.shared.data(from: components.url!)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    throw URLError(.badServerResponse)
                }
                guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let bid = Self.jsonNumber(json["bidPrice"]),
                      let ask = Self.jsonNumber(json["askPrice"])
                else {
                    throw URLError(.cannotParseResponse)
                }
                binanceRESTIndex = (binanceRESTIndex + offset) % binanceRESTBases.count
                return (bid + ask) / 2
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    // MARK: - WebSocket (crypto only)

    private func connectWebSocket(generation: Int) {
        let host = streamBases[streamBaseIndex % streamBases.count]
        let stream = "\(symbol.pair)@kline_\(interval.binanceInterval)"
        let url = URL(string: "\(host)/ws/\(stream)")!

        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = true
        config.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: config)
        self.session = session
        let task = session.webSocketTask(with: url)
        webSocketTask = task
        task.resume()
        receiveLoop(generation: generation)
        schedulePing(generation: generation)
    }

    private func schedulePing(generation: Int) {
        pingTask?.cancel()
        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard let self, generation == self.connectionGeneration,
                      let task = self.webSocketTask
                else { return }
                task.sendPing { [weak self] error in
                    Task { @MainActor in
                        guard let self, generation == self.connectionGeneration else { return }
                        if error != nil {
                            if self.isConnected { self.isConnected = false }
                            self.rotateStreamAndReconnect(generation: generation)
                        }
                    }
                }
            }
        }
    }

    private func receiveLoop(generation: Int) {
        webSocketTask?.receive { [weak self] result in
            Task { @MainActor in
                guard let self, generation == self.connectionGeneration else { return }
                switch result {
                case .success(let message):
                    if !self.isConnected { self.isConnected = true }
                    self.handle(message)
                    self.receiveLoop(generation: generation)
                case .failure:
                    if self.isConnected { self.isConnected = false }
                    self.rotateStreamAndReconnect(generation: generation)
                }
            }
        }
    }

    private func rotateStreamAndReconnect(generation: Int) {
        guard generation == connectionGeneration else { return }
        guard symbol.kind == .crypto, interval.supportsBinanceWebSocket else { return }
        streamBaseIndex = (streamBaseIndex + 1) % streamBases.count
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, generation == self.connectionGeneration else { return }
            self.webSocketTask?.cancel(with: .goingAway, reason: nil)
            self.webSocketTask = nil
            self.session?.invalidateAndCancel()
            self.session = nil
            self.connectWebSocket(generation: generation)
        }
    }

    private func handle(_ message: URLSessionWebSocketTask.Message) {
        let data: Data
        switch message {
        case .string(let text):
            guard let d = text.data(using: .utf8) else { return }
            data = d
        case .data(let d):
            data = d
        @unknown default:
            return
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let payload = (json["data"] as? [String: Any]) ?? json
        if payload["k"] != nil {
            handleKline(payload)
        }
    }

    private func handleKline(_ payload: [String: Any]) {
        guard let k = payload["k"] as? [String: Any],
              let openTimeMs = Self.jsonNumber(k["t"]),
              let open = Self.jsonNumber(k["o"]),
              let high = Self.jsonNumber(k["h"]),
              let low = Self.jsonNumber(k["l"]),
              let close = Self.jsonNumber(k["c"])
        else { return }

        let isClosed = (k["x"] as? Bool) ?? false
        let candle = Candle(
            openTime: Date(timeIntervalSince1970: openTimeMs / 1000),
            open: open,
            high: high,
            low: low,
            close: close,
            isClosed: isClosed
        )

        if let last = stagedCandles.last, last.openTime == candle.openTime {
            stagedCandles[stagedCandles.count - 1] = candle
        } else if let last = stagedCandles.last, candle.openTime > last.openTime {
            if !last.isClosed {
                stagedCandles[stagedCandles.count - 1] = Candle(
                    openTime: last.openTime,
                    open: last.open,
                    high: last.high,
                    low: last.low,
                    close: last.close,
                    isClosed: true
                )
            }
            stagedCandles.append(candle)
            if stagedCandles.count > maxCandles {
                stagedCandles.removeFirst(stagedCandles.count - maxCandles)
            }
        } else if stagedCandles.isEmpty {
            stagedCandles = [candle]
        }

        stagedPrice = close
        stagedTickAt = Date()
        markUIDirty(immediate: isClosed)
    }

    private static func jsonNumber(_ value: Any?) -> Double? {
        switch value {
        case let n as Double: return n
        case let n as Float: return Double(n)
        case let n as Int: return Double(n)
        case let n as Int64: return Double(n)
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s)
        default: return nil
        }
    }
}
