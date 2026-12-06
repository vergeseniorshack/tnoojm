import Foundation

struct Candle: Identifiable, Equatable, Sendable {
    let openTime: Date
    let open: Double
    let high: Double
    let low: Double
    let close: Double
    let isClosed: Bool

    var id: Date { openTime }

    var isBullish: Bool { close >= open }
}

enum ChartInterval: String, CaseIterable, Identifiable, Sendable {
    case m1 = "1m"
    case m3 = "3m"
    case m5 = "5m"
    case m15 = "15m"
    case m30 = "30m"
    case h1 = "1h"
    case h3 = "3h"
    case h6 = "6h"
    case h12 = "12h"
    case d1 = "1d"
    case d3 = "3d"
    case w1 = "1w"
    case mo1 = "1M"
    case mo3 = "3M"
    case y1 = "1y"
    case y5 = "5y"
    case all = "all"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .m1: "1"
        case .m3: "3"
        case .m5: "5"
        case .m15: "15"
        case .m30: "30"
        case .h1: "1h"
        case .h3: "3h"
        case .h6: "6h"
        case .h12: "12h"
        case .d1: "1d"
        case .d3: "3d"
        case .w1: "1w"
        case .mo1: "1M"
        case .mo3: "3M"
        case .y1: "1y"
        case .y5: "5y"
        case .all: "all"
        }
    }

    /// Menu grouping for separators: 0 minutes, 1 hours, 2 day/week/month, 3 long presets.
    var menuGroup: Int {
        switch self {
        case .m1, .m3, .m5, .m15, .m30: 0
        case .h1, .h3, .h6, .h12: 1
        case .d1, .d3, .w1, .mo1: 2
        case .mo3, .y1, .y5, .all: 3
        }
    }

    /// Binance REST / WebSocket kline interval (may differ from UI rawValue).
    var binanceInterval: String {
        switch self {
        case .m1: "1m"
        case .m3: "3m"
        case .m5: "5m"
        case .m15: "15m"
        case .m30: "30m"
        case .h1: "1h"
        case .h3: "4h" // Binance has no 3h
        case .h6: "6h"
        case .h12: "12h"
        case .d1: "1d"
        case .d3: "3d"
        case .w1: "1w"
        case .mo1: "1M"
        case .mo3: "1M"
        case .y1: "1d"
        case .y5: "1w"
        case .all: "1M"
        }
    }

    /// True when `binanceInterval` is a native Binance stream and matches the UI selection.
    var supportsBinanceWebSocket: Bool {
        switch self {
        case .m1, .m3, .m5, .m15, .m30, .h1, .h6, .h12, .d1, .d3, .w1, .mo1:
            return true
        case .h3, .mo3, .y1, .y5, .all:
            return false
        }
    }

    /// Yahoo Finance chart interval (unsupported values mapped to nearest).
    var yahooInterval: String {
        switch self {
        case .m1: "1m"
        case .m3, .m5: "5m"
        case .m15: "15m"
        case .m30: "30m"
        case .h1, .h3, .h6, .h12: "1h"
        case .d1, .d3, .y1: "1d"
        case .w1, .y5: "1wk"
        case .mo1, .all: "1mo"
        case .mo3: "3mo"
        }
    }

    var yahooRange: String {
        switch self {
        case .m1: "1d"
        case .m3, .m5, .m15: "5d"
        case .m30, .h1: "1mo"
        case .h3: "3mo"
        case .h6, .h12: "6mo"
        case .d1, .y1: "1y"
        case .d3: "2y"
        case .w1, .y5: "5y"
        case .mo1, .mo3, .all: "max"
        }
    }
}

enum AssetKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case crypto
    case stock
    case index
    case fx
    case metal

    var id: String { rawValue }

    var label: String {
        switch self {
        case .crypto: "Coin"
        case .stock: "Stock"
        case .index: "Index"
        case .fx: "FX"
        case .metal: "Gold"
        }
    }

    var shortLabel: String {
        switch self {
        case .crypto: "Coin"
        case .stock: "Stock"
        case .index: "Index"
        case .fx: "FX"
        case .metal: "Gold"
        }
    }
}

/// Market instrument across crypto (Binance), stocks / indices / FX / metals (Yahoo).
struct MarketSymbol: Hashable, Identifiable, Codable, Sendable {
    let kind: AssetKind
    /// Provider symbol: `btcusdt`, `AAPL`, `^GSPC`, `USDKRW=X`, `GC=F`.
    let apiSymbol: String
    /// Compact UI label: `BTC`, `AAPL`, `GSPC`, `USD/KRW`, `GOLD`.
    let ticker: String
    /// Secondary quote hint: `/USDT`, `USD`, etc.
    let quoteLabel: String
    /// Human-readable name (stocks / indices), e.g. `삼성전자`, `S&P 500`.
    let name: String?

    var id: String { "\(kind.rawValue):\(apiSymbol)" }

    /// Binance stream pair (lowercase), only meaningful for crypto.
    var pair: String { apiSymbol.lowercased() }

    var displayName: String? {
        guard let name, !name.isEmpty else { return nil }
        return name
    }

    var menuTitle: String {
        if let displayName {
            return "\(ticker) · \(displayName)"
        }
        return ticker
    }

    init(kind: AssetKind, apiSymbol: String, ticker: String, quoteLabel: String, name: String? = nil) {
        self.kind = kind
        self.apiSymbol = apiSymbol
        self.ticker = ticker
        self.quoteLabel = quoteLabel
        self.name = name
    }

    // MARK: - Crypto (Binance USDT)

    init(cryptoPair: String) {
        let pair = cryptoPair.lowercased()
        let upper = pair.uppercased()
        let ticker: String
        if upper.hasSuffix("USDT") {
            ticker = String(upper.dropLast(4))
        } else {
            ticker = upper
        }
        self.init(kind: .crypto, apiSymbol: pair, ticker: ticker, quoteLabel: "/USDT")
    }

    init?(cryptoTicker: String) {
        let cleaned = cryptoTicker
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: "/", with: "")
            .replacingOccurrences(of: "-", with: "")
        guard !cleaned.isEmpty else { return nil }
        let pair: String
        if cleaned.hasSuffix("USDT") {
            pair = cleaned.lowercased()
        } else {
            pair = (cleaned + "USDT").lowercased()
        }
        self.init(cryptoPair: pair)
    }

    // MARK: - Favorites

    static let bank = MarketSymbol(cryptoPair: "bankusdt")
    static let btc = MarketSymbol(cryptoPair: "btcusdt")
    static let eth = MarketSymbol(cryptoPair: "ethusdt")
    static let sol = MarketSymbol(cryptoPair: "solusdt")
    static let xrp = MarketSymbol(cryptoPair: "xrpusdt")
    static let tlm = MarketSymbol(cryptoPair: "tlmusdt")
    static let ace = MarketSymbol(cryptoPair: "aceusdt")
    static let pump = MarketSymbol(cryptoPair: "pumpusdt")
    static let prom = MarketSymbol(cryptoPair: "promusdt")
    static let jto = MarketSymbol(cryptoPair: "jtousdt")

    static let cryptoFavorites: [MarketSymbol] = [
        .bank, .btc, .eth, .sol, .xrp, .tlm, .ace, .pump, .prom, .jto
    ]

    static let stockFavorites: [MarketSymbol] = [
        MarketSymbol(kind: .stock, apiSymbol: "AAPL", ticker: "AAPL", quoteLabel: "USD", name: "Apple"),
        MarketSymbol(kind: .stock, apiSymbol: "NVDA", ticker: "NVDA", quoteLabel: "USD", name: "NVIDIA"),
        MarketSymbol(kind: .stock, apiSymbol: "TSLA", ticker: "TSLA", quoteLabel: "USD", name: "Tesla"),
        MarketSymbol(kind: .stock, apiSymbol: "MSFT", ticker: "MSFT", quoteLabel: "USD", name: "Microsoft"),
        MarketSymbol(kind: .stock, apiSymbol: "GOOGL", ticker: "GOOGL", quoteLabel: "USD", name: "Alphabet"),
        MarketSymbol(kind: .stock, apiSymbol: "AMZN", ticker: "AMZN", quoteLabel: "USD", name: "Amazon"),
        MarketSymbol(kind: .stock, apiSymbol: "META", ticker: "META", quoteLabel: "USD", name: "Meta"),
        MarketSymbol(kind: .stock, apiSymbol: "SPY", ticker: "SPY", quoteLabel: "USD", name: "SPDR S&P 500"),
        MarketSymbol(kind: .stock, apiSymbol: "QQQ", ticker: "QQQ", quoteLabel: "USD", name: "Invesco QQQ"),
        MarketSymbol(kind: .stock, apiSymbol: "005930.KS", ticker: "005930", quoteLabel: "KRW", name: "삼성전자"),
        MarketSymbol(kind: .stock, apiSymbol: "000660.KS", ticker: "000660", quoteLabel: "KRW", name: "SK하이닉스"),
        MarketSymbol(kind: .stock, apiSymbol: "035420.KS", ticker: "035420", quoteLabel: "KRW", name: "NAVER"),
    ]

    static let indexFavorites: [MarketSymbol] = [
        MarketSymbol(kind: .index, apiSymbol: "^KS11", ticker: "KS11", quoteLabel: "IDX", name: "KOSPI"),
        MarketSymbol(kind: .index, apiSymbol: "^KQ11", ticker: "KQ11", quoteLabel: "IDX", name: "KOSDAQ"),
        MarketSymbol(kind: .index, apiSymbol: "^N225", ticker: "N225", quoteLabel: "IDX", name: "Nikkei 225"),
        MarketSymbol(kind: .index, apiSymbol: "^GSPC", ticker: "GSPC", quoteLabel: "IDX", name: "S&P 500"),
        MarketSymbol(kind: .index, apiSymbol: "^DJI", ticker: "DJI", quoteLabel: "IDX", name: "Dow Jones"),
        MarketSymbol(kind: .index, apiSymbol: "^IXIC", ticker: "IXIC", quoteLabel: "IDX", name: "NASDAQ"),
        MarketSymbol(kind: .index, apiSymbol: "^HSI", ticker: "HSI", quoteLabel: "IDX", name: "Hang Seng"),
        MarketSymbol(kind: .index, apiSymbol: "^GDAXI", ticker: "GDAXI", quoteLabel: "IDX", name: "DAX"),
    ]

    static let kospi = indexFavorites[0]

    static let fxFavorites: [MarketSymbol] = [
        MarketSymbol(kind: .fx, apiSymbol: "USDKRW=X", ticker: "USD/KRW", quoteLabel: "FX"),
        MarketSymbol(kind: .fx, apiSymbol: "EURUSD=X", ticker: "EUR/USD", quoteLabel: "FX"),
        MarketSymbol(kind: .fx, apiSymbol: "USDJPY=X", ticker: "USD/JPY", quoteLabel: "FX"),
        MarketSymbol(kind: .fx, apiSymbol: "GBPUSD=X", ticker: "GBP/USD", quoteLabel: "FX"),
        MarketSymbol(kind: .fx, apiSymbol: "EURKRW=X", ticker: "EUR/KRW", quoteLabel: "FX"),
        MarketSymbol(kind: .fx, apiSymbol: "JPYKRW=X", ticker: "JPY/KRW", quoteLabel: "FX"),
        MarketSymbol(kind: .fx, apiSymbol: "CNYKRW=X", ticker: "CNY/KRW", quoteLabel: "FX"),
        MarketSymbol(kind: .fx, apiSymbol: "AUDUSD=X", ticker: "AUD/USD", quoteLabel: "FX"),
    ]

    static let metalFavorites: [MarketSymbol] = [
        MarketSymbol(kind: .metal, apiSymbol: "GC=F", ticker: "GOLD", quoteLabel: "USD"),
        MarketSymbol(kind: .metal, apiSymbol: "XAUUSD=X", ticker: "XAU/USD", quoteLabel: "FX"),
        MarketSymbol(kind: .metal, apiSymbol: "GLD", ticker: "GLD", quoteLabel: "USD"),
        MarketSymbol(kind: .metal, apiSymbol: "IAU", ticker: "IAU", quoteLabel: "USD"),
        MarketSymbol(kind: .metal, apiSymbol: "SI=F", ticker: "SILVER", quoteLabel: "USD"),
    ]

    static func favorites(for kind: AssetKind) -> [MarketSymbol] {
        switch kind {
        case .crypto: cryptoFavorites
        case .stock: stockFavorites
        case .index: indexFavorites
        case .fx: fxFavorites
        case .metal: metalFavorites
        }
    }

    static var allFavorites: [MarketSymbol] {
        cryptoFavorites + stockFavorites + indexFavorites + fxFavorites + metalFavorites
    }

    /// Resolve from persisted id (`crypto:btcusdt`).
    static func from(id: String) -> MarketSymbol? {
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let kind = AssetKind(rawValue: parts[0]) else { return nil }
        let api = parts[1]
        if let known = allFavorites.first(where: { $0.kind == kind && $0.apiSymbol == api }) {
            return known
        }
        switch kind {
        case .crypto:
            return MarketSymbol(cryptoPair: api)
        case .stock:
            let ticker = api.split(separator: ".").first.map(String.init) ?? api
            let quote = api.hasSuffix(".KS") || api.hasSuffix(".KQ") ? "KRW" : "USD"
            return MarketSymbol(kind: .stock, apiSymbol: api, ticker: ticker, quoteLabel: quote)
        case .index:
            let ticker = api.hasPrefix("^") ? String(api.dropFirst()) : api
            return MarketSymbol(kind: .index, apiSymbol: api, ticker: ticker, quoteLabel: "IDX")
        case .fx:
            let ticker = Self.fxDisplayTicker(api)
            return MarketSymbol(kind: .fx, apiSymbol: api, ticker: ticker, quoteLabel: "FX")
        case .metal:
            let ticker: String
            if api == "GC=F" { ticker = "GOLD" }
            else if api == "SI=F" { ticker = "SILVER" }
            else { ticker = api.replacingOccurrences(of: "=X", with: "").replacingOccurrences(of: "=F", with: "") }
            return MarketSymbol(kind: .metal, apiSymbol: api, ticker: ticker, quoteLabel: "USD")
        }
    }

    static func fxDisplayTicker(_ api: String) -> String {
        var s = api.uppercased()
        if s.hasSuffix("=X") { s = String(s.dropLast(2)) }
        if s.count == 6 {
            let base = String(s.prefix(3))
            let quote = String(s.suffix(3))
            return "\(base)/\(quote)"
        }
        return s
    }

    static func indexDisplayTicker(_ api: String) -> String {
        api.hasPrefix("^") ? String(api.dropFirst()) : api
    }
}

typealias TradeSymbol = MarketSymbol
