> 📈 **free trading signals — daily picks** — [subscribe here](https://194-242-56-10.sslip.io/m/gh)

# coget

A small floating candlestick chart for macOS that stays out of your way.

It has no Dock icon. Drag it wherever you like. Look up crypto, stocks, FX, or gold. It's made for a quiet corner of your screen — from 64×64 up to 128×128.

![macOS](https://img.shields.io/badge/macOS-13%2B-black) ![Swift](https://img.shields.io/badge/Swift-5-orange) ![License](https://img.shields.io/badge/license-MIT-blue)

## Features

- Floating, borderless panel that always stays on top
- **Coin**: live Binance klines (1m … 1M) over WebSocket with a REST fallback; longer presets (3h / 3M / 1y / 5y / all) come via REST
- **Stock / Index / FX / Gold**: Yahoo Finance candles (REST polling, no API key) across the same interval menu
- Search any Binance USDT pair, or Yahoo stocks, indices (KOSPI, Nikkei, S&P 500…), FX, and metals
- Stock and index search returns ticker plus name (e.g. `005930` / 삼성전자)
- Mini candlesticks with axes and a hover OHLC tooltip
- Menu bar extra plus a right-click menu
- Panel sizes: **64 / 96 / 128**

## Requirements

- macOS 13.0+
- Xcode 15+ (to build)
- Network access to the public Binance and Yahoo Finance endpoints (no API keys)

## Run from source

```bash
open Coget.xcodeproj
```

Then press **Run** (⌘R) in Xcode.

Or:

```bash
xcodebuild -scheme coget -configuration Debug -derivedDataPath build CODE_SIGN_IDENTITY="-"
open build/Build/Products/Debug/coget.app
```

## Package a shareable `.app`

```bash
./scripts/package.sh
```

Creates `dist/coget.app` and `dist/coget.zip` (ad-hoc signed, for local or friend-to-friend sharing).

> On another Mac, the first launch may require **System Settings → Privacy & Security → Open Anyway**, since the build isn't notarized.

## Controls

| Action | What it does |
|--------|----------------|
| Drag | Move the panel |
| Double-click / click ticker | Open symbol search |
| Right-click | Search, favorites, interval, size, quit |
| Menu bar icon | Show chart, search, size, quit |

## Data

- Crypto REST: `api.binance.com` (history + fallback ticks)
- Crypto WebSocket: `stream.binance.com:443` (`@kline_*`)
- Stock / Index / FX / Gold: `query1.finance.yahoo.com` chart + search (unofficial, keyless; delayed; subject to change)
- No API keys. Public market data only.

## Project layout

```
Coget/                  SwiftUI + AppKit sources
Coget.xcodeproj/        Xcode project
scripts/package.sh      Release zip helper
```

## Disclaimer

Not financial advice. For personal use / demos. Trading involves risk.

## License

MIT

---

### 📡 Daily signals

- free trading signals — daily picks → https://194-242-56-10.sslip.io/m/gh
- [Get the picks →](https://194-242-56-10.sslip.io/m/gh)
