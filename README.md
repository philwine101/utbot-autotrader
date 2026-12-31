# UT Bot AutoTrader (demo-only starter)

An Android dashboard, read-only website, and MT5 Expert Advisor starter for **Exness MT5 demo accounts only**. The EA evaluates GBP/USD on M15 using UT Bot-style ATR trailing signals, sizes orders at 0.5% risk with a 1.5×ATR stop and 2R target, and reports observed status/events over HTTPS. Neither dashboard can place or manage orders.

> Trading is risky. This is an unverified starter project, not financial advice or a claim that the strategy is profitable. Do not use a live account. The EA blocks execution unless MT5 reports a demo account. Review and test it in Strategy Tester and on demo before any broader use.

## Project map

- `android/` — Kotlin/Jetpack Compose dashboard, signals, history, analytics.
- `web/` — responsive static dashboard for read-only access from a phone or browser.
- `bridge/` — FastAPI HTTPS-behind-reverse-proxy event/status API. No order endpoint.
- `mt5/UTBotAutoTrader.mq5` — demo-only MQL5 EA; attach to GBPUSD M15.
- `docs/windows-vps.md` — Windows VPS setup, TLS, MT5, and safe testing.
- `.github/workflows/android.yml` — builds a debug APK on push and pull request.
- `.github/workflows/pages.yml` — deploys the static web dashboard to GitHub Pages.

## Website

Enable **Settings → Pages → Build and deployment → Source: GitHub Actions** in the repository. The Pages workflow deploys on a `web/` change; the site address appears in the workflow deployment environment. On the site, enter your bridge HTTPS URL and the separate read token. The website does not save the token and is strictly read-only.

For browser-to-bridge requests, set the bridge environment variable `UTBOT_WEB_ORIGIN` to the exact origin shown in the browser address bar (for example `https://philwine101.github.io`, without a trailing slash or repository path). Restart the bridge after changing it. Keep CORS limited to that exact origin; the default allows no web origins. Do not enable wildcard origins.

## Quick path

1. Follow [Windows VPS setup](docs/windows-vps.md); keep the Exness account set to **Demo**.
2. Configure separate read and ingest bearer tokens for the bridge and serve it through HTTPS.
3. Compile the EA in MetaEditor, configure its HTTPS URL/ingest token and attach to GBPUSD M15.
4. Install the APK artifact from GitHub Actions or open the Pages site, set the HTTPS URL/read token, and compare reported events with MT5.

Settings have no baked-in credentials or endpoint. Never commit tokens. Use separate long random tokens and TLS. The bridge stores a small rolling event history in SQLite; it does not provide trading commands.

## Strategy defaults

Pair `GBPUSD`, period `M15`, UT key `3`, ATR period `10`, stop `1.5 × ATR`, risk `0.5%` of equity, target `2R`. Broker symbol suffixes, contract specifications, minimum lots, and execution behavior vary; verify the symbol and sizing in demo before enabling AutoTrading. The EA evaluates closed candles and allows at most one position per symbol/magic.

## Build

GitHub Actions runs `gradle :app:assembleDebug` from `android/`. Download the `utbot-autotrader-debug-apk` artifact; this debug APK is for demo testing, not Play Store distribution.
