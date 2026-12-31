#property strict
#property version   "1.00"
#property description "UT Bot demo-only EA with HTTPS event reporting"

#include <Trade/Trade.mqh>

input string InpSymbol = "GBPUSD";
input ENUM_TIMEFRAMES InpTimeframe = PERIOD_M15;
input double InpKeyValue = 3.0;
input int InpATRPeriod = 10;
input double InpStopATR = 1.5;
input double InpRiskPercent = 0.5;
input double InpRewardRisk = 2.0;
input ulong InpMagic = 310126;
input string InpBridgeURL = "https://your-host.example";
input string InpBridgeToken = "";
input int InpBarsToRead = 300;

CTrade trade;
int atrHandle = INVALID_HANDLE;
datetime lastBarTime = 0;

string JsonEscape(const string value)
{
   string escaped = value;
   StringReplace(escaped, "\\", "\\\\");
   StringReplace(escaped, "\"", "\\\"");
   StringReplace(escaped, "\r", " ");
   StringReplace(escaped, "\n", " ");
   return escaped;
}

void ReportEvent(const string kind, const string message, const bool demoGuard, const double price = 0.0, const double pnl = 0.0, const bool hasPnl = false)
{
   if(StringFind(InpBridgeURL, "https://") != 0 || StringLen(InpBridgeToken) < 32)
      return;

   string priceText = (price > 0.0 ? DoubleToString(price, _Digits) : "null");
   string pnlText = (hasPnl ? DoubleToString(pnl, 2) : "null");
   string guardText = (demoGuard ? "true" : "false");
   string body = StringFormat("{\"event_type\":\"%s\",\"message\":\"%s\",\"price\":%s,\"pnl\":%s,\"demo_guard\":%s}",
                              kind, JsonEscape(message), priceText, pnlText, guardText);
   char request[];
   int copied = StringToCharArray(body, request, 0, WHOLE_ARRAY, CP_UTF8);
   if(copied <= 1)
      return;
   ArrayResize(request, copied - 1);

   char response[];
   string responseHeaders;
   string headers = "Content-Type: application/json\r\nAuthorization: Bearer " + InpBridgeToken + "\r\n";
   ResetLastError();
   int code = WebRequest("POST", InpBridgeURL + "/v1/events", headers, 5000, request, response, responseHeaders);
   if(code < 200 || code >= 300)
      Print("Bridge report failed; HTTP=", code, " error=", GetLastError());
}

bool IsDemoAccount()
{
   return (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_DEMO);
}

bool HasOurPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; --i)
   {
      string symbol = PositionGetSymbol(i);
      if(symbol == InpSymbol && (ulong)PositionGetInteger(POSITION_MAGIC) == InpMagic)
         return true;
   }
   return false;
}

int VolumeDigits(const double step)
{
   for(int digits = 0; digits <= 8; ++digits)
      if(MathAbs(step - NormalizeDouble(step, digits)) < 1e-10)
         return digits;
   return 8;
}

bool CalculateVolume(const double stopDistance, double &volume)
{
   double tickSize = SymbolInfoDouble(InpSymbol, SYMBOL_TRADE_TICK_SIZE);
   double tickValue = SymbolInfoDouble(InpSymbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
   double step = SymbolInfoDouble(InpSymbol, SYMBOL_VOLUME_STEP);
   double minVolume = SymbolInfoDouble(InpSymbol, SYMBOL_VOLUME_MIN);
   double maxVolume = SymbolInfoDouble(InpSymbol, SYMBOL_VOLUME_MAX);
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(tickSize <= 0.0 || tickValue <= 0.0 || step <= 0.0 || equity <= 0.0)
      return false;

   double riskMoney = equity * InpRiskPercent / 100.0;
   double lossPerLot = (stopDistance / tickSize) * tickValue;
   if(lossPerLot <= 0.0)
      return false;
   double rawVolume = riskMoney / lossPerLot;
   volume = MathFloor(rawVolume / step + 1e-9) * step;
   volume = NormalizeDouble(volume, VolumeDigits(step));
   // Never round up to broker minimum: that could exceed the requested risk cap.
   return (volume >= minVolume && volume <= maxVolume);
}

bool OpenTrade(const bool isBuy, const double atr, const double signalPrice)
{
   if(HasOurPosition())
   {
      ReportEvent(isBuy ? "signal_buy" : "signal_sell", "Signal ignored: this EA already has a position on the symbol.", true, signalPrice);
      return false;
   }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
   {
      ReportEvent("blocked", "Terminal or EA trading permission is disabled.", true, signalPrice);
      return false;
   }

   double stopDistance = atr * InpStopATR;
   double point = SymbolInfoDouble(InpSymbol, SYMBOL_POINT);
   long minimumStopPoints = SymbolInfoInteger(InpSymbol, SYMBOL_TRADE_STOPS_LEVEL);
   if(stopDistance <= 0.0 || point <= 0.0 || stopDistance < (minimumStopPoints + 1) * point)
   {
      ReportEvent("blocked", "ATR stop is invalid or below the broker minimum stop distance.", true, signalPrice);
      return false;
   }

   double volume = 0.0;
   if(!CalculateVolume(stopDistance, volume))
   {
      ReportEvent("blocked", "Risk-sized volume is below broker minimum or symbol sizing data is invalid.", true, signalPrice);
      return false;
   }

   MqlTick tick;
   if(!SymbolInfoTick(InpSymbol, tick))
      return false;
   int digits = (int)SymbolInfoInteger(InpSymbol, SYMBOL_DIGITS);
   double entry = isBuy ? tick.ask : tick.bid;
   double sl = NormalizeDouble(isBuy ? entry - stopDistance : entry + stopDistance, digits);
   double tp = NormalizeDouble(isBuy ? entry + stopDistance * InpRewardRisk : entry - stopDistance * InpRewardRisk, digits);

   bool sent = isBuy ? trade.Buy(volume, InpSymbol, 0.0, sl, tp, "UTBot demo")
                     : trade.Sell(volume, InpSymbol, 0.0, sl, tp, "UTBot demo");
   uint retcode = trade.ResultRetcode();
   if(!sent || (retcode != TRADE_RETCODE_DONE && retcode != TRADE_RETCODE_PLACED && retcode != TRADE_RETCODE_DONE_PARTIAL))
   {
      ReportEvent("blocked", "Order was rejected by MT5: " + trade.ResultRetcodeDescription(), true, entry);
      return false;
   }

   ReportEvent("order_open", StringFormat("%s opened; volume %s; SL %s; TP %s", isBuy ? "BUY" : "SELL",
               DoubleToString(volume, VolumeDigits(SymbolInfoDouble(InpSymbol, SYMBOL_VOLUME_STEP))),
               DoubleToString(sl, digits), DoubleToString(tp, digits)), true, entry);
   return true;
}

void EvaluateClosedBar()
{
   if(!IsDemoAccount())
   {
      ReportEvent("blocked", "DEMO ACCOUNT REQUIRED. No order was sent.", false);
      return;
   }
   if(_Symbol != InpSymbol || _Period != InpTimeframe)
   {
      ReportEvent("blocked", "Attach EA to the configured symbol and timeframe; no order was sent.", true);
      return;
   }

   int bars = MathMin(InpBarsToRead, Bars(_Symbol, InpTimeframe));
   if(bars < InpATRPeriod + 5)
      return;
   MqlRates rates[];
   double atr[];
   ArraySetAsSeries(rates, true);
   ArraySetAsSeries(atr, true);
   if(CopyRates(_Symbol, InpTimeframe, 0, bars, rates) != bars)
      return;
   if(CopyBuffer(atrHandle, 0, 1, bars - 1, atr) != bars - 1)
      return;

   double trail[];
   ArrayResize(trail, bars);
   ArrayInitialize(trail, 0.0);
   int oldest = bars - 1;
   if(atr[oldest - 1] <= 0.0)
      return;
   trail[oldest] = rates[oldest].close - InpKeyValue * atr[oldest - 1];

   for(int i = oldest - 1; i >= 1; --i)
   {
      double current = rates[i].close;
      double previous = rates[i + 1].close;
      double previousTrail = trail[i + 1];
      double loss = InpKeyValue * atr[i - 1];
      if(loss <= 0.0)
         return;
      if(current > previousTrail && previous > previousTrail)
         trail[i] = MathMax(previousTrail, current - loss);
      else if(current < previousTrail && previous < previousTrail)
         trail[i] = MathMin(previousTrail, current + loss);
      else
         trail[i] = (current > previousTrail ? current - loss : current + loss);
   }

   bool buy = (rates[1].close > trail[1] && rates[2].close <= trail[2]);
   bool sell = (rates[1].close < trail[1] && rates[2].close >= trail[2]);
   if(!buy && !sell)
      return;

   double signalPrice = rates[1].close;
   string side = (buy ? "BUY" : "SELL");
   ReportEvent(buy ? "signal_buy" : "signal_sell", side + " UT Bot signal on closed M15 candle.", true, signalPrice);
   OpenTrade(buy, atr[0], signalPrice);
}

int OnInit()
{
   if(InpKeyValue <= 0 || InpATRPeriod < 1 || InpStopATR <= 0 || InpRiskPercent <= 0 || InpRiskPercent > 0.5 || InpRewardRisk <= 0 || InpBarsToRead < InpATRPeriod + 5)
      return INIT_PARAMETERS_INCORRECT;
   if(StringFind(InpBridgeURL, "https://") != 0 || StringLen(InpBridgeToken) < 32)
   {
      Print("Configure an HTTPS bridge URL and a bearer token of at least 32 characters. EA will not start.");
      return INIT_PARAMETERS_INCORRECT;
   }
   atrHandle = iATR(InpSymbol, InpTimeframe, InpATRPeriod);
   if(atrHandle == INVALID_HANDLE)
   {
      Print("Could not create ATR indicator handle. Error=", GetLastError());
      return INIT_FAILED;
   }
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetTypeFillingBySymbol(InpSymbol);
   ReportEvent("blocked", IsDemoAccount() ? "EA started; demo-account guard passed." : "EA started, but DEMO ACCOUNT REQUIRED; trading disabled.", IsDemoAccount());
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(atrHandle != INVALID_HANDLE)
      IndicatorRelease(atrHandle);
}

void OnTick()
{
   datetime currentBar = iTime(_Symbol, _Period, 0);
   if(currentBar == 0 || currentBar == lastBarTime)
      return;
   lastBarTime = currentBar;
   EvaluateClosedBar();
}

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || trans.deal == 0 || !HistoryDealSelect(trans.deal))
      return;
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != InpSymbol || (ulong)HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagic)
      return;
   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
      return;

   double pnl = HistoryDealGetDouble(trans.deal, DEAL_PROFIT) + HistoryDealGetDouble(trans.deal, DEAL_SWAP) + HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
   double closePrice = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
   ReportEvent("order_close", "MT5 reported a closed deal; P/L includes deal profit, swap, and commission.", IsDemoAccount(), closePrice, pnl, true);
}
