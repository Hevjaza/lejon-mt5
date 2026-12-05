/* Lejon Trader – live signals matching LejonTraderEA.mq5
   Prices and candles are fetched live from public exchange APIs.
   Nothing is fabricated. Gold uses PAXG as a spot-gold proxy and is labeled as such. */
(() => {
  "use strict";

  const TZ = "Europe/Stockholm";
  const SERVER_TZ = "Europe/Athens"; // typical MT5/Fusion server clock (EET/EEST, UTC+2/+3)
  const REFRESH_MS = 60_000;
  const FETCH_MS = 10_000;
  const SL_MULT = 1.5;
  const TP_MULT = 2.5;
  const BE_R = 1.0;
  const TREND_FAST = 50;
  const TREND_SLOW = 200;
  const ENTRY_FAST = 20;
  const ENTRY_SLOW = 50;
  const RSI_PERIOD = 14;
  const RSI_LONG = 40;
  const RSI_SHORT = 60;
  const RSI_LOOKBACK = 5;
  const ATR_PERIOD = 14;
  const MIN_ATR_PCT = 0.04; // % of price, same as EA
  const MAX_ATR_RATIO = 2.5; // EA 1.10: ingen affär om ATR > 2,5 × snitt-ATR
  const ATR_AVG = 100;       // EA 1.10: snitt-ATR över 100 ljus
  const NEED_H1 = 205; // EA: EMA 200 + 5
  const NEED_M15 = 55;
  const CHART_BARS = 45;
  const SESSION_START = 8 * 60;
  const SESSION_END = 20 * 60;

  const INSTRUMENTS = [
    {
      id: "xau",
      mt5: "XAUUSD",
      name: "Guld",
      title: "Guld · XAUUSD",
      proxyLabel: "live via PAXG/USD",
      useSession: true,
      decimals: 2,
      contractSize: 100,
      lotStep: 0.01,
      lotMin: 0.01,
      contractNote: "1 lot ≈ 100 oz (typiskt hos Fusion)",
      sources: [
        { name: "Kraken", kind: "kraken", pair: "PAXGUSD", quote: "USD" },
        { name: "Binance", kind: "binance", pair: "PAXGUSDT", quote: "USDT" }
      ]
    },
    {
      id: "btc",
      mt5: "BTCUSD",
      name: "Bitcoin",
      title: "Bitcoin · BTCUSD",
      proxyLabel: null,
      useSession: false,
      decimals: 1,
      contractSize: 1,
      lotStep: 0.01,
      lotMin: 0.01,
      contractNote: "1 lot ≈ 1 BTC (typiskt hos Fusion)",
      sources: [
        { name: "Kraken", kind: "kraken", pair: "XBTUSD", quote: "USD" },
        { name: "Binance", kind: "binance", pair: "BTCUSDT", quote: "USDT" }
      ]
    },
    {
      id: "eth",
      mt5: "ETHUSD",
      name: "Ethereum",
      title: "Ethereum · ETHUSD",
      proxyLabel: null,
      useSession: false,
      decimals: 2,
      contractSize: 1,
      lotStep: 0.01,
      lotMin: 0.01,
      contractNote: "1 lot ≈ 1 ETH (typiskt hos Fusion)",
      sources: [
        { name: "Kraken", kind: "kraken", pair: "ETHUSD", quote: "USD" },
        { name: "Binance", kind: "binance", pair: "ETHUSDT", quote: "USDT" }
      ]
    }
  ];

  const state = {
    items: {},
    spotGold: null,
    eurusd: null,
    updatedAt: null,
    loading: false,
    lastError: null
  };

  const $ = (id) => document.getElementById(id);
  const els = {
    upd: $("upd"),
    refresh: $("refresh"),
    boot: $("boot"),
    signals: $("signals"),
    toast: $("toast"),
    tabbar: $("tabbar"),
    bal: $("bal"),
    risk: $("risk"),
    riskLbl: $("riskLbl"),
    sldist: $("sldist"),
    slHint: $("slHint"),
    calcOut: $("calcOut"),
    ccy: $("ccy"),
    symSeg: $("symSeg")
  };

  let calc = {
    ccy: "EUR",
    sym: "xau",
    slTouched: false
  };

  try {
    const saved = JSON.parse(localStorage.getItem("lejon-trader-calc") || "{}");
    if (saved.ccy === "EUR" || saved.ccy === "USD") calc.ccy = saved.ccy;
    if (typeof saved.bal === "string") els.bal.value = saved.bal;
    if (typeof saved.risk === "number" && saved.risk >= 0.25 && saved.risk <= 2) els.risk.value = String(saved.risk);
    if (saved.sym && INSTRUMENTS.some((x) => x.id === saved.sym)) calc.sym = saved.sym;
  } catch (_) { /* ignore */ }

  function saveCalc() {
    localStorage.setItem("lejon-trader-calc", JSON.stringify({
      ccy: calc.ccy,
      bal: els.bal.value,
      risk: Number(els.risk.value),
      sym: calc.sym
    }));
  }

  function toast(msg) {
    els.toast.textContent = msg;
    els.toast.classList.add("show");
    clearTimeout(toast._t);
    toast._t = setTimeout(() => els.toast.classList.remove("show"), 1800);
  }

  function fmt(n, d) {
    if (!Number.isFinite(n)) return "—";
    return n.toLocaleString("sv-SE", { minimumFractionDigits: d, maximumFractionDigits: d });
  }

  function fmtPx(n, d) {
    return fmt(n, d);
  }

  function copyValue(n, d) {
    if (!Number.isFinite(n)) return "";
    return n.toFixed(d);
  }

  function parseNum(s) {
    if (s == null) return NaN;
    const t = String(s).trim().replace(/\s/g, "").replace(",", ".");
    if (!t) return NaN;
    return Number(t);
  }

  function nowParts(tz) {
    const parts = new Intl.DateTimeFormat("en-GB", {
      timeZone: tz, hour: "2-digit", minute: "2-digit",
      weekday: "short", hourCycle: "h23"
    }).formatToParts(new Date());
    const get = (t) => parts.find((p) => p.type === t)?.value;
    return { hour: Number(get("hour")), minute: Number(get("minute")), weekday: get("weekday") };
  }

  function formatStamp(date) {
    const s = new Intl.DateTimeFormat("sv-SE", {
      timeZone: TZ, day: "numeric", month: "short",
      hour: "2-digit", minute: "2-digit"
    }).format(date);
    return `${s} (svensk tid)`;
  }

  function inGoldSession() {
    const t = nowParts(SERVER_TZ);
    const now = t.hour * 60 + t.minute;
    return now >= SESSION_START && now < SESSION_END;
  }

  /* Gold CFD market is roughly Sun 23:00 UTC – Fri 22:00 UTC (varies with DST).
     PAXG still trades on crypto venues in the weekend, so we warn clearly. */
  function goldCfdLikelyOpen() {
    const parts = new Intl.DateTimeFormat("en-GB", {
      timeZone: "UTC", weekday: "short", hour: "2-digit", hourCycle: "h23"
    }).formatToParts(new Date());
    const wd = parts.find((p) => p.type === "weekday")?.value;
    const hour = Number(parts.find((p) => p.type === "hour")?.value);
    if (wd === "Sat") return false;
    if (wd === "Sun") return hour >= 23;
    if (wd === "Fri") return hour < 22;
    return true;
  }

  async function getJSON(url) {
    const ctrl = new AbortController();
    const t = setTimeout(() => ctrl.abort(), FETCH_MS);
    try {
      const r = await fetch(url, { signal: ctrl.signal, cache: "no-store" });
      if (!r.ok) throw new Error("HTTP " + r.status);
      return await r.json();
    } finally {
      clearTimeout(t);
    }
  }

  function cleanCandles(rows, intervalSec) {
    const out = [];
    let lastT = -1;
    for (const c of rows) {
      const t = c.t, o = c.o, h = c.h, l = c.l, cl = c.c;
      if (![t, o, h, l, cl].every(Number.isFinite)) continue;
      if (!(h >= l) || o <= 0 || cl <= 0 || t <= lastT) continue;
      out.push({ t, o, h, l, c: cl, v: c.v, intervalSec });
      lastT = t;
    }
    return out;
  }

  async function fetchKrakenOHLC(pair, interval) {
    const url = `https://api.kraken.com/0/public/OHLC?pair=${encodeURIComponent(pair)}&interval=${interval}`;
    const d = await getJSON(url);
    if (d.error && d.error.length) throw new Error(d.error.join(", "));
    const key = Object.keys(d.result || {}).find((k) => k !== "last");
    if (!key) throw new Error("Tomt Kraken-svar");
    const intervalSec = interval * 60;
    return cleanCandles((d.result[key] || []).map((r) => ({
      t: r[0] * 1000, o: +r[1], h: +r[2], l: +r[3], c: +r[4], v: +r[6]
    })), intervalSec);
  }

  async function fetchKrakenTicker(pair) {
    const url = `https://api.kraken.com/0/public/Ticker?pair=${encodeURIComponent(pair)}`;
    const d = await getJSON(url);
    if (d.error && d.error.length) throw new Error(d.error.join(", "));
    const key = Object.keys(d.result || {})[0];
    const r = d.result[key];
    const last = +r.c[0];
    const open = +r.o;
    const pct = open > 0 ? ((last - open) / open) * 100 : NaN;
    return { last, open, pct, bid: +r.b[0], ask: +r.a[0] };
  }

  async function fetchBinanceKlines(symbol, interval, limit = 1000) {
    const url = `https://api.binance.com/api/v3/klines?symbol=${encodeURIComponent(symbol)}&interval=${interval}&limit=${limit}`;
    const rows = await getJSON(url);
    const intervalSec = interval === "1h" ? 3600 : 900;
    return cleanCandles((rows || []).map((r) => ({
      t: r[0], o: +r[1], h: +r[2], l: +r[3], c: +r[4], v: +r[5]
    })), intervalSec);
  }

  async function fetchBinanceTicker(symbol) {
    const url = `https://api.binance.com/api/v3/ticker/24hr?symbol=${encodeURIComponent(symbol)}`;
    const r = await getJSON(url);
    const last = +r.lastPrice;
    const pct = +r.priceChangePercent;
    return { last, open: +r.openPrice, pct, bid: +r.bidPrice, ask: +r.askPrice };
  }

  async function loadInstrument(inst) {
    let lastErr = null;
    for (const src of inst.sources) {
      try {
        let m15, h1, tick;
        if (src.kind === "kraken") {
          [m15, h1, tick] = await Promise.all([
            fetchKrakenOHLC(src.pair, 15),
            fetchKrakenOHLC(src.pair, 60),
            fetchKrakenTicker(src.pair)
          ]);
        } else {
          [m15, h1, tick] = await Promise.all([
            fetchBinanceKlines(src.pair, "15m"),
            fetchBinanceKlines(src.pair, "1h"),
            fetchBinanceTicker(src.pair)
          ]);
        }
        if (m15.length < NEED_M15) throw new Error("För få M15-ljus (" + m15.length + ")");
        if (h1.length < NEED_H1) throw new Error("För få H1-ljus (" + h1.length + ")");
        return { m15, h1, tick, source: src };
      } catch (err) {
        lastErr = err;
      }
    }
    throw lastErr || new Error("Kunde inte hämta kurser");
  }

  function splitClosed(candles) {
    if (!candles.length) return { closed: [], forming: null };
    const last = candles[candles.length - 1];
    const closeAt = last.t + last.intervalSec * 1000;
    if (Date.now() < closeAt - 1500) {
      return { closed: candles.slice(0, -1), forming: last };
    }
    return { closed: candles, forming: null };
  }

  /* MT5 MODE_EMA: seed with SMA of the first `period` values. */
  function ema(values, period) {
    const out = new Array(values.length).fill(null);
    if (values.length < period) return out;
    let sum = 0;
    for (let i = 0; i < period; i++) sum += values[i];
    out[period - 1] = sum / period;
    const k = 2 / (period + 1);
    for (let i = period; i < values.length; i++) {
      out[i] = values[i] * k + out[i - 1] * (1 - k);
    }
    return out;
  }

  /* MT5 RSI: Wilder smoothing, first average is SMA of `period` changes. */
  function rsi(closes, period) {
    const out = new Array(closes.length).fill(null);
    if (closes.length < period + 1) return out;
    let gain = 0, loss = 0;
    for (let i = 1; i <= period; i++) {
      const ch = closes[i] - closes[i - 1];
      if (ch >= 0) gain += ch; else loss -= ch;
    }
    let avgGain = gain / period;
    let avgLoss = loss / period;
    out[period] = avgLoss === 0 ? (avgGain === 0 ? 50 : 100) : 100 - 100 / (1 + avgGain / avgLoss);
    for (let i = period + 1; i < closes.length; i++) {
      const ch = closes[i] - closes[i - 1];
      const g = ch > 0 ? ch : 0;
      const l = ch < 0 ? -ch : 0;
      avgGain = (avgGain * (period - 1) + g) / period;
      avgLoss = (avgLoss * (period - 1) + l) / period;
      out[i] = avgLoss === 0 ? (avgGain === 0 ? 50 : 100) : 100 - 100 / (1 + avgGain / avgLoss);
    }
    return out;
  }

  /* MT5 ATR: Wilder smoothing, first value is SMA of `period` true ranges. */
  function atr(candles, period) {
    const out = new Array(candles.length).fill(null);
    if (candles.length < period + 1) return out;
    const tr = new Array(candles.length).fill(0);
    for (let i = 1; i < candles.length; i++) {
      const prev = candles[i - 1].c;
      const h = candles[i].h, l = candles[i].l;
      tr[i] = Math.max(h - l, Math.abs(h - prev), Math.abs(l - prev));
    }
    let sum = 0;
    for (let i = 1; i <= period; i++) sum += tr[i];
    out[period] = sum / period;
    for (let i = period + 1; i < candles.length; i++) {
      out[i] = (out[i - 1] * (period - 1) + tr[i]) / period;
    }
    return out;
  }

  function lastNum(arr) {
    for (let i = arr.length - 1; i >= 0; i--) {
      if (arr[i] != null && Number.isFinite(arr[i])) return { i, v: arr[i] };
    }
    return { i: -1, v: NaN };
  }

  function computeStrategy(inst, data) {
    const m15s = splitClosed(data.m15);
    const h1s = splitClosed(data.h1);
    const m15 = m15s.closed;
    const h1 = h1s.closed;

    if (h1.length < NEED_H1 || m15.length < NEED_M15) {
      return {
        ok: false,
        signal: "wait",
        error: `För lite historik (H1 ${h1.length}, M15 ${m15.length}). Behöver minst ${NEED_H1} timljus.`
      };
    }

    const h1c = h1.map((c) => c.c);
    const m15c = m15.map((c) => c.c);
    const h1ema50 = ema(h1c, TREND_FAST);
    const h1ema200 = ema(h1c, TREND_SLOW);
    const m15ema20 = ema(m15c, ENTRY_FAST);
    const m15ema50 = ema(m15c, ENTRY_SLOW);
    const m15rsi = rsi(m15c, RSI_PERIOD);
    const m15atr = atr(m15, ATR_PERIOD);

    const iH = h1.length - 1;
    const iM = m15.length - 1;
    const ema50h = h1ema50[iH];
    const ema200h = h1ema200[iH];
    const ema20m = m15ema20[iM];
    const ema50m = m15ema50[iM];
    const rsi1 = m15rsi[iM];
    const atr1 = m15atr[iM];
    const close1 = m15[iM].c;

    if (![ema50h, ema200h, ema20m, ema50m, rsi1, atr1, close1].every(Number.isFinite)) {
      return { ok: false, signal: "wait", error: "Indikatorerna kunde inte räknas klart (saknade värden)." };
    }

    let trendDir = 0;
    if (ema50h > ema200h) trendDir = 1;
    else if (ema50h < ema200h) trendDir = -1;
    // EA 1.10: snabba trendlinjen ska luta åt samma håll, och priset ska ligga på rätt sida om EMA 200
    const ema50hPrev = h1ema50[iH - 1];
    if (Number.isFinite(ema50hPrev)) {
      if (trendDir > 0 && !(ema50h > ema50hPrev)) trendDir = 0;
      if (trendDir < 0 && !(ema50h < ema50hPrev)) trendDir = 0;
    }
    if (trendDir > 0 && close1 <= ema200h) trendDir = 0;
    if (trendDir < 0 && close1 >= ema200h) trendDir = 0;

    const entryLongAlign = ema20m > ema50m;
    const entryShortAlign = ema20m < ema50m;

    let dippedLong = false, dippedShort = false;
    for (let k = 1; k <= RSI_LOOKBACK; k++) {
      const v = m15rsi[iM - k];
      if (v != null && v < RSI_LONG) dippedLong = true;
      if (v != null && v > RSI_SHORT) dippedShort = true;
    }
    const rsiLongOk = dippedLong && rsi1 >= RSI_LONG;
    const rsiShortOk = dippedShort && rsi1 <= RSI_SHORT;

    const atrPct = (atr1 / close1) * 100;
    let atrSum = 0, atrN = 0;
    for (let k = 1; k <= ATR_AVG; k++) { const v = m15atr[iM - k]; if (Number.isFinite(v)) { atrSum += v; atrN++; } }
    const atrRatio = atrN >= 20 ? atr1 / (atrSum / atrN) : null;
    const atrWild = atrRatio != null && atrRatio > MAX_ATR_RATIO;
    const atrOk = atr1 > 0 && atrPct >= MIN_ATR_PCT && !atrWild;

    const sessionOk = inst.useSession ? inGoldSession() : true;
    const sessionNow = nowParts(SERVER_TZ);

    const live = Number.isFinite(data.tick.last) ? data.tick.last : (m15s.forming ? m15s.forming.c : close1);
    const slDist = SL_MULT * atr1;
    const tpDist = TP_MULT * atr1;

    const longSignal = trendDir > 0 && entryLongAlign && rsiLongOk && atrOk;
    const shortSignal = trendDir < 0 && entryShortAlign && rsiShortOk && atrOk;

    let signal = "wait";
    let dir = trendDir >= 0 ? 1 : -1;
    if (longSignal && sessionOk) { signal = "buy"; dir = 1; }
    else if (shortSignal && sessionOk) { signal = "sell"; dir = -1; }
    else if (longSignal && !sessionOk) dir = 1;
    else if (shortSignal && !sessionOk) dir = -1;

    const entry = live;
    const levels = dir > 0
      ? { entry, sl: entry - slDist, tp: entry + tpDist, be: entry + BE_R * slDist, dir: 1 }
      : { entry, sl: entry + slDist, tp: entry - tpDist, be: entry - BE_R * slDist, dir: -1 };

    const levelsKind = (signal === "buy" || signal === "sell") ? "active" : "preview";

    const pills = [];
    pills.push({
      key: "h1",
      state: trendDir !== 0 ? "on" : "off",
      title: trendDir > 0 ? "H1-trend upp" : trendDir < 0 ? "H1-trend ner" : "H1-trend oklar (sidledes eller utan lutning)",
      detail: `EMA 50 ${fmt(ema50h, inst.decimals)} ${trendDir > 0 ? "över" : trendDir < 0 ? "under" : "≈"} EMA 200 ${fmt(ema200h, inst.decimals)}`
    });
    const m15ok = (trendDir > 0 && entryLongAlign) || (trendDir < 0 && entryShortAlign);
    pills.push({
      key: "m15",
      state: m15ok ? "on" : "off",
      title: entryLongAlign ? "M15-trend upp" : entryShortAlign ? "M15-trend ner" : "M15-trend sidledes",
      detail: `EMA 20 ${fmt(ema20m, inst.decimals)} ${entryLongAlign ? "över" : entryShortAlign ? "under" : "≈"} EMA 50 ${fmt(ema50m, inst.decimals)}`
    });
    const wantLong = trendDir >= 0;
    const rsiOk = wantLong ? rsiLongOk : rsiShortOk;
    let rsiDetail;
    if (wantLong) {
      rsiDetail = rsiLongOk
        ? `RSI ${fmt(rsi1, 1)} – har dippat under ${RSI_LONG} och hämtat sig`
        : dippedLong
          ? `RSI ${fmt(rsi1, 1)} – dippade under ${RSI_LONG} men har inte hämtat sig än`
          : `RSI ${fmt(rsi1, 1)} – väntar på rekyl under ${RSI_LONG} (senaste ${RSI_LOOKBACK} ljusen)`;
    } else {
      rsiDetail = rsiShortOk
        ? `RSI ${fmt(rsi1, 1)} – har gått över ${RSI_SHORT} och vänt ner`
        : dippedShort
          ? `RSI ${fmt(rsi1, 1)} – gick över ${RSI_SHORT} men har inte vänt ner än`
          : `RSI ${fmt(rsi1, 1)} – väntar på rekyl över ${RSI_SHORT} (senaste ${RSI_LOOKBACK} ljusen)`;
    }
    pills.push({
      key: "rsi",
      state: rsiOk ? "on" : "off",
      title: "RSI-rekyl",
      detail: rsiDetail
    });
    pills.push({
      key: "atr",
      state: atrOk ? "on" : "bad",
      title: atrOk ? "Volatilitet lagom" : (atrWild ? "För vild marknad" : "För låg volatilitet"),
      detail: `ATR ${fmt(atr1, inst.decimals)} (${fmt(atrPct, 3)} % av priset), minst ${fmt(MIN_ATR_PCT, 2)} %` +
        (atrRatio != null ? ` · ${fmt(atrRatio, 1)} × snittet (max ${fmt(MAX_ATR_RATIO, 1)})` : "")
    });
    if (inst.useSession) {
      const hh = String(sessionNow.hour).padStart(2, "0");
      const mm = String(sessionNow.minute).padStart(2, "0");
      pills.push({
        key: "session",
        state: sessionOk ? "on" : "off",
        title: sessionOk ? "Session öppen för guld" : "Session stängd för guld",
        detail: `Filter 08:00–20:00 typisk MT5-servertid (EET, nu ${hh}:${mm}). Samma som guld-preset.`
      });
    } else {
      pills.push({
        key: "session",
        state: "on",
        title: "Session dygnet runt",
        detail: "Krypto har inget tidsfilter i robotens inställningar."
      });
    }

    let blockedNote = null;
    if ((longSignal || shortSignal) && !sessionOk) {
      blockedNote = "Tekniskt sett finns en " + (longSignal ? "köp" : "sälj") + "-setup, men guldens tidsfilter (08–20 servertid) är stängt – därför visas AVVAKTA.";
    }

    return {
      ok: true,
      signal,
      dir,
      pills,
      blockedNote,
      levels,
      levelsKind,
      slDist,
      atr: atr1,
      atrPct,
      rsi: rsi1,
      indicators: { ema50h, ema200h, ema20m, ema50m, rsi1, atr1, close1 },
      m15All: data.m15,
      m15Closed: m15,
      m15ema20,
      m15ema50,
      forming: m15s.forming,
      live
    };
  }

  function drawChart(canvas, strat, inst) {
    if (!canvas) return;
    const candles = (strat.m15All || []).slice(-CHART_BARS);
    if (candles.length < 5) return;

    const dpr = window.devicePixelRatio || 1;
    const cssW = canvas.clientWidth || 360;
    const cssH = 176;
    canvas.width = Math.round(cssW * dpr);
    canvas.height = Math.round(cssH * dpr);
    const ctx = canvas.getContext("2d");
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, cssW, cssH);

    const padL = 52, padR = 8, padT = 10, padB = 18;
    const w = cssW - padL - padR;
    const h = cssH - padT - padB;
    const n = candles.length;
    const slot = w / n;

    const closedLen = strat.m15Closed.length;
    const startIdx = Math.max(0, closedLen - (candles.length - (strat.forming ? 1 : 0)));

    let lo = Infinity, hi = -Infinity;
    for (const c of candles) {
      if (c.l < lo) lo = c.l;
      if (c.h > hi) hi = c.h;
    }
    if (strat.levels) {
      for (const k of ["sl", "tp", "entry"]) {
        const v = strat.levels[k];
        if (Number.isFinite(v)) { if (v < lo) lo = v; if (v > hi) hi = v; }
      }
    }
    const pad = (hi - lo) * 0.08 || 1;
    lo -= pad; hi += pad;
    const y = (p) => padT + (hi - p) / (hi - lo) * h;

    ctx.strokeStyle = "#263042";
    ctx.lineWidth = 1;
    ctx.setLineDash([]);
    ctx.font = "10px -apple-system, BlinkMacSystemFont, sans-serif";
    ctx.fillStyle = "#8b96aa";
    ctx.textAlign = "right";
    ctx.textBaseline = "middle";
    const ticks = 4;
    for (let i = 0; i <= ticks; i++) {
      const p = lo + (hi - lo) * (i / ticks);
      const yy = y(p);
      ctx.beginPath();
      ctx.moveTo(padL, yy);
      ctx.lineTo(cssW - padR, yy);
      ctx.stroke();
      ctx.fillText(fmt(p, inst.decimals), padL - 4, yy);
    }

    function lineAt(price, color, dash) {
      if (!Number.isFinite(price)) return;
      const yy = y(price);
      ctx.strokeStyle = color;
      ctx.lineWidth = 1.25;
      ctx.setLineDash(dash);
      ctx.beginPath();
      ctx.moveTo(padL, yy);
      ctx.lineTo(cssW - padR, yy);
      ctx.stroke();
      ctx.setLineDash([]);
    }
    if (strat.levels) {
      lineAt(strat.levels.sl, "#ff6b5b", [4, 3]);
      lineAt(strat.levels.tp, "#3ccf8e", [4, 3]);
    }

    const bodyW = Math.max(2, slot * 0.62);
    candles.forEach((c, i) => {
      const x = padL + slot * i + slot / 2;
      const up = c.c >= c.o;
      const col = up ? "#3ccf8e" : "#ff6b5b";
      const isForming = strat.forming && i === n - 1 && c.t === strat.forming.t;
      ctx.globalAlpha = isForming ? 0.45 : 1;
      ctx.strokeStyle = col;
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.moveTo(x, y(c.h));
      ctx.lineTo(x, y(c.l));
      ctx.stroke();
      const y1 = y(Math.max(c.o, c.c));
      const y2 = y(Math.min(c.o, c.c));
      const bh = Math.max(1, y2 - y1);
      ctx.fillStyle = col;
      ctx.fillRect(x - bodyW / 2, y1, bodyW, bh);
      ctx.globalAlpha = 1;
    });

    function plotEma(series, color, closedStart) {
      ctx.strokeStyle = color;
      ctx.lineWidth = 1.5;
      ctx.setLineDash([]);
      ctx.beginPath();
      let started = false;
      candles.forEach((c, i) => {
        const isForming = strat.forming && i === n - 1 && c.t === strat.forming.t;
        const idx = isForming ? null : (closedStart + i);
        const v = idx != null ? series[idx] : null;
        if (v == null || !Number.isFinite(v)) return;
        const x = padL + slot * i + slot / 2;
        if (!started) { ctx.moveTo(x, y(v)); started = true; }
        else ctx.lineTo(x, y(v));
      });
      if (started) ctx.stroke();
    }
    plotEma(strat.m15ema20, "#ffc400", startIdx);
    plotEma(strat.m15ema50, "#22d3ee", startIdx);

    ctx.fillStyle = "#8b96aa";
    ctx.textAlign = "center";
    ctx.textBaseline = "top";
    ctx.font = "10px -apple-system, BlinkMacSystemFont, sans-serif";
    const first = candles[0], last = candles[n - 1];
    const fmtT = (ms) => new Intl.DateTimeFormat("sv-SE", { timeZone: TZ, hour: "2-digit", minute: "2-digit" }).format(new Date(ms));
    ctx.fillText(fmtT(first.t), padL + slot / 2, cssH - padB + 4);
    ctx.fillText(fmtT(last.t), padL + w - slot / 2, cssH - padB + 4);
  }

  function esc(s) {
    return String(s).replace(/[&<>"']/g, (c) => ({
      "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
    }[c]));
  }

  function signalBadge(strat) {
    if (!strat.ok) return `<div class="badge err">Kunde inte räkna signal · ${esc(strat.error)}</div>`;
    if (strat.signal === "buy") return `<div class="badge buy">🟢 KÖP-LÄGE</div>`;
    if (strat.signal === "sell") return `<div class="badge sell">🔴 SÄLJ-LÄGE</div>`;
    return `<div class="badge wait">🟡 AVVAKTA</div>`;
  }

  function nowAdvice(strat, item) {
    if (!item || item.error || !strat || !strat.ok) return { cls: "err", txt: "Kunde inte räkna ut läget just nu." };
    if (strat.signal === "buy") return { cls: "buy", txt: "Köpsignal" };
    if (strat.signal === "sell") return { cls: "sell", txt: "Säljsignal" };
    return { cls: "wait", txt: "Vänta – ingen signal" };
  }

  function pillMark(st) {
    if (st === "on") return "✓";
    if (st === "bad") return "!";
    return "•";
  }

  function renderCard(inst, item) {
    const d = inst.decimals;
    if (!item || item.error) {
      return `<article class="card" data-id="${inst.id}">
        <h3>${esc(inst.title)}</h3>
        <div class="badge err">Kunde inte hämta livekurs just nu. Tryck ↻ för att försöka igen.${item && item.error ? "<br>" + esc(item.error) : ""}</div>
      </article>`;
    }
    const strat = item.strat;
    const live = item.tick.last;
    const pct = item.tick.pct;
    const chClass = pct > 0 ? "up" : pct < 0 ? "dn" : "";
    const chSign = pct > 0 ? "+" : "";
    const src = item.source;
    let srcLine = inst.proxyLabel
      ? `${inst.proxyLabel} på ${src.name}`
      : `Live från ${src.name} · ${src.pair}`;
    if (src.kind === "binance") srcLine += " (reserv, USDT)";

    const levelsTitle = strat.levelsKind === "active"
      ? (strat.signal === "buy" ? "Aktiv signal – köp-nivåer" : "Aktiv signal – sälj-nivåer")
      : (strat.levels && strat.levels.dir > 0
        ? "Riktnivåer för köp (om signal kommer nu)"
        : "Riktnivåer för sälj (om signal kommer nu)");

    const L = strat.levels || {};
    const rows = [
      ["Insteg (ca)", L.entry, "Riktpris att lägga affären kring"],
      ["Stop Loss (1,5 × ATR)", L.sl, "Skydd, alltid med"],
      ["Break-even (+1R)", L.be, "När priset når hit: flytta SL till insteg"],
      ["Take Profit (2,5 × ATR)", L.tp, "Vinstmål"]
    ];

    const levelHtml = rows.map(([nm, val, hint]) => `
      <div class="lv">
        <div class="nm">${esc(nm)}<small>${esc(hint)}</small></div>
        <div class="val">${fmtPx(val, d)}</div>
        <button type="button" class="cp" data-copy="${copyValue(val, d)}" ${Number.isFinite(val) ? "" : "disabled"}>Kopiera</button>
      </div>`).join("");

    let extra = "";
    if (inst.id === "xau") {
      const spot = state.spotGold;
      if (spot && Number.isFinite(spot) && Number.isFinite(live)) {
        const diff = live - spot;
        const dpct = (diff / spot) * 100;
        extra += `<div class="spot">Spot-guld (XAU) just nu: <b>${fmt(spot, 2)} USD</b> · PAXG: <b>${fmt(live, 2)}</b> · skillnad ${fmt(dpct, 2)} % (${fmt(diff, 2)} USD). Det är därför nivåerna är riktpriser – kolla alltid XAUUSD i din MT5-app.</div>`;
      } else {
        extra += `<div class="spot">Guldpriset här är PAXG/USD (en token som följer guld), inte exakt XAUUSD hos Fusion. Kolla alltid kursen i din MT5-app innan du handlar.</div>`;
      }
      if (!goldCfdLikelyOpen()) {
        extra += `<div class="note">Guldmarknaden (XAUUSD hos Fusion) ser ut att vara stängd just nu. PAXG handlas ändå på kryptobörser – då är signalen inte jämförbar med din MT5.</div>`;
      }
    }
    if (strat.blockedNote) extra += `<div class="note">${esc(strat.blockedNote)}</div>`;

    const pills = (strat.pills || []).map((p) => `
      <div class="pill ${p.state}">
        <div class="mk">${pillMark(p.state)}</div>
        <div><b>${esc(p.title)}</b><span>${esc(p.detail)}</span></div>
      </div>`).join("");

    const now = nowAdvice(strat, item);
    return `<article class="card" data-id="${inst.id}">
      <div class="inst-head">
        <div class="inst-title">
          <h3>${esc(inst.title)}</h3>
          <div class="src">${esc(srcLine)}</div>
        </div>
        <div class="pricebox">
          <div class="px">${fmtPx(live, d)}</div>
          <div class="ch ${chClass}">${Number.isFinite(pct) ? chSign + fmt(pct, 2) + " % (24h)" : "—"}</div>
        </div>
      </div>
      ${signalBadge(strat)}
      <p class="nowline ${now.cls}">Vad gör jag nu? ${esc(now.txt)}</p>
      <div class="chart-wrap">
        <canvas class="chart" width="360" height="176" aria-label="M15-ljusgraf för ${esc(inst.mt5)}"></canvas>
        <div class="legend"><span><i class="e20"></i>EMA 20</span><span><i class="e50"></i>EMA 50</span><span><i class="sl"></i>SL</span><span><i class="tp"></i>TP</span></div>
      </div>
      <div class="pills-list">${pills}</div>
      <div class="levels">
        <h4>${esc(levelsTitle)}</h4>
        ${levelHtml}
      </div>
      ${extra}
    </article>`;
  }

  function renderSignals() {
    const root = els.signals;
    root.hidden = false;
    els.boot.hidden = true;
    const parts = INSTRUMENTS.map((inst) => renderCard(inst, state.items[inst.id]));
    root.innerHTML = parts.join("");
    root.querySelectorAll("article.card").forEach((card) => {
      const id = card.getAttribute("data-id");
      const inst = INSTRUMENTS.find((x) => x.id === id);
      const item = state.items[id];
      if (inst && item && item.strat && item.strat.ok) {
        drawChart(card.querySelector("canvas"), item.strat, inst);
      }
    });
  }

  function currentView() {
    return document.querySelector(".tabbar button.on")?.dataset.v || "signaler";
  }

  function renderCalc() {
    const inst = INSTRUMENTS.find((x) => x.id === calc.sym);
    const item = state.items[calc.sym];
    const d = inst.decimals;
    const atrSl = item && item.strat && item.strat.ok ? item.strat.slDist : NaN;

    if (!calc.slTouched) {
      if (Number.isFinite(atrSl)) {
        els.sldist.value = atrSl.toFixed(Math.min(d + 2, 5));
        els.slHint.textContent = `Auto från live 1,5 × ATR (${fmt(item.strat.atr, d)}). Du kan ändra själv.`;
      } else {
        els.slHint.textContent = "Hämtas från live-ATR när kurserna är inne. Du kan också skriva ett eget avstånd.";
      }
    }

    const bal = parseNum(els.bal.value);
    const riskPct = Number(els.risk.value);
    const sl = parseNum(els.sldist.value);
    els.riskLbl.textContent = fmt(riskPct, 2) + " %";

    document.querySelectorAll("#ccy button").forEach((b) => b.classList.toggle("on", b.dataset.ccy === calc.ccy));
    document.querySelectorAll("#symSeg button").forEach((b) => b.classList.toggle("on", b.dataset.sym === calc.sym));

    if (!Number.isFinite(bal) || bal <= 0) {
      els.calcOut.innerHTML = `<div class="muted">Fyll i ditt saldo så räknar jag ut lot-storleken.</div>`;
      return;
    }
    if (!Number.isFinite(sl) || sl <= 0) {
      els.calcOut.innerHTML = `<div class="muted">Fyll i SL-avstånd (eller vänta in live-ATR).</div>`;
      return;
    }

    const riskMoney = bal * (riskPct / 100);
    const daily = bal * 0.02;
    let riskQuote = riskMoney;
    let fxNote = "";
    if (calc.ccy === "EUR") {
      if (Number.isFinite(state.eurusd) && state.eurusd > 0) {
        riskQuote = riskMoney * state.eurusd;
        fxNote = `EUR/USD ${fmt(state.eurusd, 4)}`;
      } else {
        els.calcOut.innerHTML = `<div class="muted">Väntar på EUR/USD-kursen för att räkna om till USD-instrumentet…</div>`;
        return;
      }
    }

    const rawLot = riskQuote / (sl * inst.contractSize);
    const step = inst.lotStep;
    let lot = Math.floor(rawLot / step + 1e-12) * step;
    if (lot < 0 && rawLot > 0) lot = 0;
    lot = Math.round(lot / step) * step;
    const lotOk = lot >= inst.lotMin;
    const shownLot = lotOk ? lot : lot;
    const actualLossQuote = lotOk ? (lot * sl * inst.contractSize) : 0;
    const actualLossAcc = calc.ccy === "EUR" && state.eurusd ? actualLossQuote / state.eurusd : actualLossQuote;
    const tradesAtCap = riskPct > 0 ? Math.floor(2 / riskPct) : 0;

    let warn = "";
    if (!lotOk) {
      warn = `<div class="note">Uträknad lot (${fmt(rawLot, 4)}) är under minsta steg ${fmt(inst.lotMin, 2)}. Antingen behöver saldot vara större, risken lite högre, eller SL tightare. Tvinga inte upp lotten.</div>`;
    } else if (rawLot - lot > step * 0.05) {
      warn = `<div class="muted small" style="margin-top:8px">Avrundat nedåt från ${fmt(rawLot, 4)} till ${fmt(lot, 2)} lot (steg ${fmt(step, 2)}).</div>`;
    }

    els.calcOut.innerHTML = `
      <div class="calc-grid">
        <div class="st wide">
          <small>Lot-storlek till MT5 · ${esc(inst.mt5)}</small>
          <b class="biglot">${lotOk ? fmt(shownLot, 2) : "—"}</b>
          ${lotOk ? "" : `<div class="muted small">För litet för minsta lot ${fmt(inst.lotMin, 2)} (uträknat ${fmt(rawLot, 4)}).</div>`}
        </div>
        <div class="st">
          <small>Maxförlust vid SL</small>
          <b>${lotOk ? fmt(actualLossAcc, 2) + " " + calc.ccy : "—"}</b>
        </div>
        <div class="st">
          <small>Risk du valde</small>
          <b>${fmt(riskMoney, 2)} ${calc.ccy}</b>
        </div>
        <div class="st">
          <small>Dagsgräns 2 %</small>
          <b>${fmt(daily, 2)} ${calc.ccy}</b>
        </div>
        <div class="st">
          <small>Affärer till dagsgräns</small>
          <b>${tradesAtCap} st</b>
        </div>
      </div>
      <div class="muted small" style="margin-top:8px">${esc(inst.contractNote)}. ${fxNote ? esc(fxNote) + ". " : ""}Stanna när dagsförlusten når 2 %.</div>
      ${warn}`;
  }

  function setTab(name) {
    document.querySelectorAll(".tabbar button").forEach((b) => b.classList.toggle("on", b.dataset.v === name));
    document.querySelectorAll("main .view").forEach((v) => {
      const on = v.dataset.view === name;
      v.hidden = !on;
      v.classList.toggle("on", on);
    });
    if (name === "kalkylator") renderCalc();
    if (name === "signaler") {
      requestAnimationFrame(() => {
        document.querySelectorAll("#signals article.card").forEach((card) => {
          const id = card.getAttribute("data-id");
          const inst = INSTRUMENTS.find((x) => x.id === id);
          const item = state.items[id];
          if (inst && item && item.strat && item.strat.ok) {
            drawChart(card.querySelector("canvas"), item.strat, inst);
          }
        });
      });
    }
  }

  async function loadExtras() {
    const extras = Promise.allSettled([
      getJSON("https://api.gold-api.com/price/XAU").then((d) => {
        const p = Number(d.price);
        if (Number.isFinite(p) && p > 0) state.spotGold = p;
      }),
      getJSON("https://api.kraken.com/0/public/Ticker?pair=EURUSD").then((d) => {
        const key = Object.keys(d.result || {})[0];
        const last = Number(d.result[key].c[0]);
        if (Number.isFinite(last) && last > 0) state.eurusd = last;
      }).catch(() => getJSON("https://api.frankfurter.app/latest?from=EUR&to=USD").then((d) => {
        const last = Number(d.rates && d.rates.USD);
        if (Number.isFinite(last) && last > 0) state.eurusd = last;
      }))
    ]);
    return extras;
  }

  async function refresh() {
    if (state.loading) return;
    state.loading = true;
    els.refresh.classList.add("spin");
    if (!state.updatedAt) els.upd.textContent = "Hämtar livekurser…";

    const jobs = INSTRUMENTS.map(async (inst) => {
      const raw = await loadInstrument(inst);
      const strat = computeStrategy(inst, raw);
      state.items[inst.id] = {
        tick: raw.tick,
        source: raw.source,
        strat
      };
    });

    const results = await Promise.allSettled([...jobs, loadExtras()]);
    const failed = results.filter((r) => r.status === "rejected");
    if (failed.length && !INSTRUMENTS.some((i) => state.items[i.id] && !state.items[i.id].error)) {
      /* individual job failures are recorded below */
    }
    for (let i = 0; i < INSTRUMENTS.length; i++) {
      if (results[i].status === "rejected") {
        const msg = results[i].reason && results[i].reason.message ? results[i].reason.message : "Okänt fel";
        state.items[INSTRUMENTS[i].id] = { error: msg };
      }
    }

    const anyOk = INSTRUMENTS.some((i) => state.items[i.id] && !state.items[i.id].error);
    state.updatedAt = anyOk ? new Date() : state.updatedAt;
    state.loading = false;
    els.refresh.classList.remove("spin");

    if (anyOk) {
      const srcs = INSTRUMENTS.map((i) => {
        const it = state.items[i.id];
        return it && it.source ? it.source.name : null;
      }).filter(Boolean);
      const uniq = [...new Set(srcs)];
      els.upd.textContent = formatStamp(state.updatedAt) + (uniq.length ? " · " + uniq.join("/") : "");
    } else {
      els.upd.textContent = "Kunde inte hämta kurser. Tryck ↻ Uppdatera.";
    }

    renderSignals();
    if (currentView() === "kalkylator") renderCalc();
  }

  async function copyText(text) {
    try {
      await navigator.clipboard.writeText(text);
      toast("Kopierat: " + text);
    } catch {
      const ta = document.createElement("textarea");
      ta.value = text;
      ta.style.position = "fixed";
      ta.style.left = "-9999px";
      document.body.appendChild(ta);
      ta.select();
      try { document.execCommand("copy"); toast("Kopierat: " + text); }
      catch { toast("Kunde inte kopiera"); }
      ta.remove();
    }
  }

  els.refresh.addEventListener("click", () => refresh());
  els.tabbar.addEventListener("click", (e) => {
    const b = e.target.closest("button[data-v]");
    if (b) setTab(b.dataset.v);
  });
  els.signals.addEventListener("click", (e) => {
    const b = e.target.closest("button[data-copy]");
    if (!b) return;
    const v = b.getAttribute("data-copy");
    if (v) copyText(v);
  });
  els.ccy.addEventListener("click", (e) => {
    const b = e.target.closest("button[data-ccy]");
    if (!b) return;
    calc.ccy = b.dataset.ccy;
    saveCalc();
    renderCalc();
  });
  els.symSeg.addEventListener("click", (e) => {
    const b = e.target.closest("button[data-sym]");
    if (!b) return;
    calc.sym = b.dataset.sym;
    calc.slTouched = false;
    saveCalc();
    renderCalc();
  });
  els.bal.addEventListener("input", () => { saveCalc(); renderCalc(); });
  els.risk.addEventListener("input", () => { saveCalc(); renderCalc(); });
  els.sldist.addEventListener("input", () => { calc.slTouched = true; renderCalc(); });

  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "visible") refresh();
  });
  window.addEventListener("resize", () => {
    if (currentView() !== "signaler") return;
    document.querySelectorAll("#signals article.card").forEach((card) => {
      const id = card.getAttribute("data-id");
      const inst = INSTRUMENTS.find((x) => x.id === id);
      const item = state.items[id];
      if (inst && item && item.strat && item.strat.ok) {
        drawChart(card.querySelector("canvas"), item.strat, inst);
      }
    });
  });

  els.risk.dispatchEvent(new Event("input"));
  document.querySelectorAll("#ccy button").forEach((b) => b.classList.toggle("on", b.dataset.ccy === calc.ccy));
  document.querySelectorAll("#symSeg button").forEach((b) => b.classList.toggle("on", b.dataset.sym === calc.sym));

  if ("serviceWorker" in navigator) {
    navigator.serviceWorker.register("./sw.js").catch(() => {});
  }

  refresh();
  setInterval(() => {
    if (document.visibilityState !== "hidden") refresh();
  }, REFRESH_MS);
})();
