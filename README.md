# UT Bot AutoTrader (demo-only starter)

An Android dashboard and MT5 Expert Advisor starter for **Exness MT5 demo accounts only**. The EA evaluates GBP/USD on M15 using UT Bot-style ATR trailing signals, sizes orders at 0.5% risk with a 1.5×ATR stop and 2R target, and reports observed status/events over HTTPS. The Android app is read-only: it does not place trades.

> Trading is risky. This is an unverified starter project, not financial advice or a claim that the strategy is profitable. Do not use a live account. The EA blocks execution unless MT5 reports a demo account. Review and test it in Strategy Tester and on demo before any broader use.

## Project map

- `android/` — Kotlin/Jetpack Compose dashboard, signals, history, analytics.
- `bridge/` — FastAPI HTTPS-behind-reverse-proxy event/status API. No order endpoint.
- `mt5/UTBotAutoTrader.mq5` — demo-only MQL5 EA; attach to GBPUSD M15.
- `docs/windows-vps.md` — Windows VPS setup, TLS, MT5, and safe testing.
- `.github/workflows/android.yml` — builds a debug APK on push and pull request.

## Quick path

1. Follow [Windows VPS setup](docs/windows-vps.md); keep the Exness account set to **Demo**.
2. Configure separate read and ingest bearer tokens for the bridge and serve it through HTTPS.
3. Compile the EA in MetaEditor, configure its HTTPS URL/ingest token and attach to GBPUSD M15.
4. Install the APK artifact from GitHub Actions, set the HTTPS URL/read token in Settings, and compare reported events with MT5.

Settings have no baked-in credentials or endpoint. Never commit tokens. Use separate long random tokens and TLS. The bridge stores a small rolling event history in SQLite; it does not provide trading commands.

## Strategy defaults

Pair `GBPUSD`, period `M15`, UT key `3`, ATR period `10`, stop `1.5 × ATR`, risk `0.5%` of equity, target `2R`. Broker symbol suffixes, contract specifications, minimum lots, and execution behavior vary; verify the symbol and sizing in demo before enabling AutoTrading. The EA evaluates closed candles and allows at most one position per symbol/magic.

## Build

GitHub Actions runs `gradle :app:assembleDebug` from `android/`. Download the `utbot-autotrader-debug-apk` artifact; this debug APK is for demo testing, not Play Store distribution.
