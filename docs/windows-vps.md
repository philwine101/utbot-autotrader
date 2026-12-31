# Windows VPS setup (demo only)

These steps keep the EA on **MT5 Demo**. Leave MT5 AutoTrading off until the complete demo checklist below is passed. The EA has an account-mode guard and refuses to send orders unless MT5 reports a demo account, but this is not a substitute for checking the account yourself.

## 1. Prepare the demo terminal

1. Create/sign in to an **Exness Demo** account in MT5. Never enter a live-account login in this setup.
2. Install MT5 on a Windows VPS and sign in to that demo account.
3. In Market Watch, confirm the broker's exact GBP/USD symbol. Exness may use a suffix; if so, use that exact name in the EA's `InpSymbol` setting.
4. Open that symbol's M15 chart and allow enough history to download.

## 2. Start the HTTPS bridge

Install a current Python 3 release on the VPS. In PowerShell, from the repository's `bridge` folder:

```powershell
py -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r requirements.txt
$env:UTBOT_INGEST_TOKEN = [guid]::NewGuid().ToString() + [guid]::NewGuid().ToString()
$env:UTBOT_READ_TOKEN = [guid]::NewGuid().ToString() + [guid]::NewGuid().ToString()
$env:UTBOT_DB_PATH = "$PWD\events.sqlite3"
python -m uvicorn main:app --host 127.0.0.1 --port 8000
```

Keep both tokens private and distinct. Enter the **ingest** token only in MT5 EA inputs and the **read** token only in the Android app; do not put either in this repository or a screenshot. The API listens only on loopback and has no trading/order endpoint.

## 3. Put TLS in front

Give the VPS a DNS hostname and configure a maintained reverse proxy such as Caddy to terminate HTTPS and proxy that hostname to `127.0.0.1:8000`. Open only the required inbound HTTPS port in the VPS/network firewall; do not expose port 8000 publicly. Confirm the certificate is valid from the phone. Keep the bridge process and reverse proxy updated and run them as restricted Windows services for ongoing use. Do not use a self-signed certificate with the Android app.

## 4. Configure MT5 and EA

1. In MT5, open **Tools → Options → Expert Advisors** and add the exact `https://your-host.example` origin to **Allow WebRequest for listed URL**. Never whitelist an HTTP URL.
2. Open MetaEditor, open `mt5/UTBotAutoTrader.mq5`, and compile it. Inspect compiler messages; this repository does not claim that compilation or live execution has been tested.
3. Attach the EA to the broker's GBP/USD M15 chart. Enter the HTTPS bridge URL and **ingest** token in EA inputs. Check `InpSymbol` matches the chart's exact symbol.
4. Confirm defaults: key 3, ATR 10, stop 1.5×ATR, risk 0.5% equity, target 2R. The EA stops if the account is not demo, symbol/timeframe differs, broker stop distance is too large, or volume at/below minimum cannot stay within the risk cap.
5. Keep AutoTrading disabled initially. Check Experts and Journal tabs and the Android dashboard for truthful bridge events.

## 5. Android dashboard and demo checklist

1. On GitHub, open **Actions → Android debug APK**, download the `utbot-autotrader-debug-apk` artifact, and install it on the phone (Android may ask you to allow this one APK source).
2. Enter the bridge's valid HTTPS URL and the **read** token, then tap **Refresh from MT5**. The app does not save the token and cannot place orders.
3. Verify the dashboard shows the EA's demo-guard event and that signals/history match MT5. Empty history means no events have been received; it does not mean trades occurred.
4. Before enabling AutoTrading, use MT5 Strategy Tester on demo data and inspect order sizing, stop/target placement, symbol properties, and rejected orders. Then monitor demo behavior manually. Do not change to a live account.

The bridge database stores at most the latest 500 reported events. The Android analytics sum only reported closed-deal P/L; they are not a performance forecast and can be incomplete if the terminal is offline or reporting fails.
