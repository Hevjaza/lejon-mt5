#!/usr/bin/env python3
"""Lejon Trader – gratis nyhetsanalytiker (guld + krypto).

* Hämtar publika RSS-flöden (inga nycklar, inga betaltjänster).
* Tar bort dubbletter, viktar källor, låter gamla rubriker tona ut (halveringstid).
* Poängsätter med VADER + egna termlistor per tillgång.
* Upptäcker högimpact-händelser (Fed/CPI/NFP, ETF/SEC, hack ...) => RÖD (pausa nya affärer).
* Skriver signal_gold.json, signal_crypto.json och signal.json (= guld, bakåtkompatibelt).

Användning:  python analyst/news_analyst.py [utkatalog]
"""
import json
import math
import os
import re
import sys
import tempfile
import urllib.request
import xml.etree.ElementTree as ET
from datetime import datetime, timedelta, timezone
from email.utils import parsedate_to_datetime

VERSION = "2.0"
UA = {"User-Agent": "Mozilla/5.0 (LejonTrader news analyst; +https://github.com/Hevjaza/lejon-mt5)"}
MAX_AGE_H = 36          # äldre rubriker ignoreras
HALF_LIFE_H = 4.0       # rubrikens vikt halveras var 4:e timme
MIN_ITEMS = 5           # färre rubriker => "för lite data" (gul)
GN = "https://news.google.com/rss/search?hl=en-US&gl=US&ceid=US:en&q="

# --------------------------------------------------------------------------
# Källor: (url, vikt). Vikt 0.5–1.5. Google News-rubriker får även källvikt via SOURCE_W.
# --------------------------------------------------------------------------
FEEDS = {
    "gold": [
        (GN + "gold+price+when:1d", 1.0),
        (GN + "gold+Fed+dollar+yields+when:1d", 1.0),
        (GN + "gold+safe+haven+geopolitical+when:1d", 0.9),
        (GN + "site:kitco.com+gold+when:2d", 1.1),
        ("https://www.fxstreet.com/rss/news", 1.0),
        ("https://www.fxstreet.com/rss/analysis", 0.7),
    ],
    "crypto": [
        (GN + "bitcoin+price+when:1d", 1.0),
        (GN + "ethereum+price+when:1d", 0.9),
        (GN + "bitcoin+ETF+SEC+when:1d", 1.0),
        ("https://www.coindesk.com/arc/outboundfeeds/rss/", 1.2),
        ("https://cointelegraph.com/rss", 1.0),
        ("https://decrypt.co/feed", 0.9),
        ("https://www.theblock.co/rss.xml", 1.1),
    ],
}

SOURCE_W = {  # efter " - " i Google News-rubriker
    "reuters": 1.5, "bloomberg": 1.5, "wsj": 1.4, "financial times": 1.4, "cnbc": 1.2,
    "kitco": 1.2, "fxstreet": 1.0, "coindesk": 1.2, "the block": 1.1, "cointelegraph": 1.0,
    "marketwatch": 1.1, "yahoo finance": 1.0, "barron": 1.1, "investopedia": 0.8,
}
DEFAULT_SRC_W = 0.8

# --------------------------------------------------------------------------
# Termer. (regex, poäng för tillgången). Positivt = bra för pris uppåt.
# --------------------------------------------------------------------------
MACRO_TERMS = [  # påverkar guld (och krypto med omvänt tecken för dollar via CRYPTO_TERMS)
    (r"\brate[- ]cuts?\b|\bcuts? (interest )?rates?\b|\bdovish\b|\beasing\b|\bpivot\b", +2.0),
    (r"\brate[- ]hikes?\b|\bhikes? (interest )?rates?\b|\bhawkish\b|\bhigher for longer\b|\btightening\b", -2.0),
    (r"\b(inflation|cpi|pce) (cools?|eases|slows|falls|softer|lower|below)\b|\bsoft(er)? (cpi|inflation|jobs|payrolls?|adp)\b", +1.2),
    (r"\b(inflation|cpi|pce) (heats?|accelerates|rises|hotter|higher|above|jumps)\b|\bhot(ter)? (cpi|inflation)\b|\bstrong (jobs|payrolls?)\b", -1.2),
    (r"\bdollar (strengthens|surges|rallies|gains|climbs|firm\w*|jumps)\b|\b(stronger|strong|firmer) (us )?dollar\b|\bdxy (rises|jumps|climbs)\b|\b(treasury )?yields? (rise|jump|surge|climb|spike)\w*", -1.5),
    (r"\bdollar (weakens|slides|falls|drops|slumps|retreats|softens)\b|\b(weaker|weak|softer) (us )?dollar\b|\b(treasury )?yields? (fall|drop|slip|slide|dip|ease)\w*", +1.5),
]
GOLD_TERMS = MACRO_TERMS + [
    (r"\bsafe[- ]haven\b|\bgeopolitical\b|\bwar\b|\bconflict\b|\bescalat\w*|\bmissile\b|\bsanctions?\b|\btensions?\b", +1.5),
    (r"\bde-?escalat\w*|\bceasefire\b|\bpeace (deal|talks)\b", -1.0),
    (r"\bgold (rises|rallies|jumps|surges|climbs|gains|advances|hits (a )?(record|all-time))\b|\brecord high\b", +1.0),
    (r"\bgold (falls|drops|slides|slumps|tumbles|retreats|slips|declines|dips|sinks)\b|\bprofit[- ]taking\b", -1.0),
    (r"\bcentral banks? (buy|buying|purchases?|demand)\b|\betf inflows?\b|\bgold etf\w* (inflows?|holdings rise)\b", +1.0),
    (r"\betf outflows?\b|\bgold etf\w* (outflows?|holdings fall)\b", -1.0),
]
CRYPTO_TERMS = MACRO_TERMS + [
    (r"\betf (inflows?|approv\w*|launch\w*)\b|\binstitutional (buying|demand|adoption)\b|\bstrategic (bitcoin )?reserve\b|\bhalving\b", +1.8),
    (r"\betf outflows?\b|\betf (rejected|delayed|denied)\b|\bsec (sues|charges|rejects|lawsuit)\b|\bban(s|ned)? (crypto|bitcoin)\b|\bcrackdown\b", -1.8),
    (r"\b(bitcoin|btc|ether|ethereum|eth|crypto) (rises|rallies|jumps|surges|climbs|gains|soars|hits (a )?(record|all-time))\b|\brecord high\b|\bbreaks? above\b|\bbullish\b", +1.0),
    (r"\b(bitcoin|btc|ether|ethereum|eth|crypto) (falls|drops|slides|slumps|tumbles|plunges|sinks|slips|dips|crashes)\b|\bbreaks? below\b|\bbearish\b|\bsell[- ]?off\b|\bliquidations?\b", -1.0),
    (r"\bwhales? (accumulat\w*|buy\w*)\b|\bexchange (outflows?|reserves (fall|drop))\b", +0.8),
    (r"\bwhales? (dump\w*|sell\w*)\b|\bexchange inflows?\b", -0.8),
    (r"\bhack(ed|s)?\b|\bexploit(ed)?\b|\bstolen\b|\brug ?pull\b|\binsolven\w*|\bdelist\w*", -1.5),
]

# Högimpact-händelser: (regex, kräver "nära i tid"-ord)
EVENTS = {
    "gold": [
        (r"\bcpi\b|\binflation (data|report)\b|\bpce\b", True),
        (r"\bnfp\b|\bnon-?farm\b|\bpayrolls?\b|\bjobs report\b|\bunemployment rate\b", True),
        (r"\bfomc\b|\bfed (decision|meeting|minutes|announce\w*)\b|\binterest rate decision\b|\bpowell\b|\bjackson hole\b", True),
        (r"\bemergency (rate|meeting)\b|\bflash crash\b|\bmarket turmoil\b|\bwar breaks?\b|\binvasion\b", False),
    ],
    "crypto": [
        (r"\bcpi\b|\binflation (data|report)\b|\bnfp\b|\bnon-?farm\b|\bpayrolls?\b|\bfomc\b|\bfed (decision|meeting|announce\w*)\b|\bpowell\b", True),
        (r"\b(bitcoin|ether\w*|crypto|spot) etfs?\b.*\b(decision|ruling|deadline|approval)\b|\bsec\b.*\b(bitcoin|crypto|ether\w*)\b.*\b(decision|ruling|deadline)\b", True),
        (r"\bhack(ed)?\b|\bexploit(ed)?\b|\bstolen\b|\bbillion\b.*\bliquidat\w*|\bexchange (halts?|suspends?|collapse\w*)\b|\binsolven\w*|\bflash crash\b", False),
    ],
}
NEAR_RE = re.compile(r"\b(today|tonight|this (morning|afternoon|hour)|right now|ahead of|awaits?|looms?|on deck|due|hot|cooler?|surprise|beats?|misses|stuns?|shock\w*)\b")
RELEVANT = {
    "gold": re.compile(r"\bgold\b|\bxau\b|\bbullion\b|\bfed\b|\bfomc\b|\bpowell\b|\bdollar\b|\bdxy\b|\byields?\b|\bcpi\b|\bpayrolls?\b|\binflation\b|\bsafe[- ]haven\b|\bsilver\b"),
    "crypto": re.compile(r"\bbitcoin\b|\bbtc\b|\bether\w*\b|\beth\b|\bcrypto\w*\b|\bblockchain\b|\bstablecoin\w*\b|\bsolana\b|\bxrp\b|\bbinance\b|\bcoinbase\b|\bfed\b|\bfomc\b|\bcpi\b"),
}
UNCERTAIN_RE = re.compile(r"\bvolatil\w*|\bturmoil\b|\bwhipsaw\w*|\bflash crash\b|\bplunge\w*|\bsoar\w*|\bcrash\w*|\bchaos\b|\bpanic\b")

# --------------------------------------------------------------------------
# Svenska texter
# --------------------------------------------------------------------------
REASON_SV = {
    "red_event": "Stor händelse på gång ({what}) – pausa nya affärer.",
    "red_uncertain": "Mycket osäkerhet och vilda rörelser i nyheterna – pausa nya affärer.",
    "green_bull": "Nyheterna stöder högre pris – inga säljaffärer.",
    "green_bear": "Nyheterna talar för lägre pris – inga köpaffärer.",
    "yellow": "Nyheterna är blandade, ingen tydlig riktning.",
    "nodata": "För få nyheter hämtades – neutral, boten handlar som vanligt.",
}


# --------------------------------------------------------------------------
# Hämtning och tolkning
# --------------------------------------------------------------------------
def fetch(url, retries=2):
    last = None
    for _ in range(retries + 1):
        try:
            req = urllib.request.Request(url, headers=UA)
            with urllib.request.urlopen(req, timeout=20) as r:
                return r.read()
        except Exception as e:  # nätverksfel är normala – logga och gå vidare
            last = e
    print(f"varning: {url[:80]}: {last}", file=sys.stderr)
    return None


def split_source(title):
    """Google News: 'Rubrik - Källa'. Returnerar (rubrik, källa)."""
    m = re.match(r"^(.*)\s[-–|]\s([^-–|]{2,40})$", title)
    return (m.group(1).strip(), m.group(2).strip()) if m else (title, "")


def parse_feed(data, now, asset=None):
    items = []
    try:
        root = ET.fromstring(data)
    except ET.ParseError:
        return items
    for it in root.iter("item"):
        raw = (it.findtext("title") or "").strip()
        if not raw:
            continue
        title, src = split_source(raw)
        if not src:
            src = (it.findtext("source") or "").strip()
        try:
            dt = parsedate_to_datetime(it.findtext("pubDate"))
            if dt.tzinfo is None:
                dt = dt.replace(tzinfo=timezone.utc)
        except Exception:
            continue  # utan datum kan vi inte avgöra färskhet
        if dt > now + timedelta(minutes=10) or now - dt > timedelta(hours=MAX_AGE_H):
            continue
        if asset and not RELEVANT[asset].search(title.lower()):
            continue  # skräp (aktiekurser, valutaomvandlare ...)
        items.append({"title": title, "source": src, "time": dt})
    return items


def tokens(t):
    return set(w for w in re.findall(r"[a-z0-9$]+", t.lower()) if len(w) > 2)


def dedupe(items):
    """Behåll den färskaste av nästan identiska rubriker (Jaccard >= 0.65)."""
    out, toks = [], []
    for it in sorted(items, key=lambda x: x["time"], reverse=True):
        tk = tokens(it["title"])
        dup = False
        for o in toks:
            inter = len(tk & o)
            union = len(tk | o) or 1
            if inter / union >= 0.65:
                dup = True
                break
        if not dup:
            out.append(it)
            toks.append(tk)
    return out


def source_weight(src, feed_w):
    s = src.lower()
    for k, v in SOURCE_W.items():
        if k in s:
            return v * feed_w
    return DEFAULT_SRC_W * feed_w


def recency(age_h):
    return 0.5 ** (age_h / HALF_LIFE_H)


# --------------------------------------------------------------------------
# Poängsättning
# --------------------------------------------------------------------------
_vader = None


def vader_score(text):
    global _vader
    if _vader is None:
        from vaderSentiment.vaderSentiment import SentimentIntensityAnalyzer
        _vader = SentimentIntensityAnalyzer()
    return _vader.polarity_scores(text)["compound"]


def term_score(asset, low):
    terms = GOLD_TERMS if asset == "gold" else CRYPTO_TERMS
    s = 0.0
    for rx, pts in terms:
        if re.search(rx, low):
            s += pts
    return max(-3.0, min(3.0, s))


def headline_score(asset, title, use_vader=True):
    low = title.lower()
    s = term_score(asset, low)
    if use_vader:  # VADER = svag bas (+-0.3), termerna styr
        v = vader_score(title)
        # krypto: positiv ton = positivt; guld: ton om "krig/rädsla" är redan i termerna
        s += 0.3 * v if asset == "crypto" else 0.15 * v
    return max(-3.0, min(3.0, s))


def detect_event(asset, title, age_h):
    low = title.lower()
    if age_h > 8:
        return None
    for rx, needs_near in EVENTS[asset]:
        if re.search(rx, low) and (not needs_near or NEAR_RE.search(low)):
            return re.search(rx, low).group(0).strip()
    return None


def analyse(asset, items, now, use_vader=True):
    """items: dict(title, source, time, feed_w). Returnerar signal-dict."""
    items = dedupe(items)[:80]
    num = den = 0.0
    pos = neg = 0
    events, uncertain = [], 0.0
    ranked = []
    for it in items:
        age_h = max(0.0, (now - it["time"]).total_seconds() / 3600)
        w = recency(age_h) * source_weight(it["source"], it.get("feed_w", 1.0))
        s = headline_score(asset, it["title"], use_vader)
        num += s * w
        den += w
        if s >= 0.5:
            pos += 1
        elif s <= -0.5:
            neg += 1
        ev = detect_event(asset, it["title"], age_h)
        if ev:
            events.append((it["title"], ev, w))
        if UNCERTAIN_RE.search(it["title"].lower()):
            uncertain += w
        ranked.append((abs(s) * w + (2.0 if ev else 0.0), it))
    score = round(num / den, 2) if den else 0.0
    directional = pos + neg
    agree = (max(pos, neg) / directional) if directional else 0.0
    confidence = round(min(1.0, abs(score) / 1.5) * (0.5 + 0.5 * agree), 2)

    if len(items) < MIN_ITEMS:
        bias, light, reason = "neutral", "yellow", REASON_SV["nodata"]
    elif len(events) >= 2 and sum(w for _, _, w in events) >= 1.5:
        bias = "bullish" if score >= 0.4 else "bearish" if score <= -0.4 else "neutral"
        light = "red"
        reason = REASON_SV["red_event"].format(what=events[0][1].upper())
    elif den and uncertain / den >= (0.30 if asset == "crypto" else 0.25) and abs(score) < 0.5:
        bias, light, reason = "neutral", "red", REASON_SV["red_uncertain"]
    elif abs(score) >= 0.4 and directional >= 3 and agree >= 0.6:
        bias = "bullish" if score > 0 else "bearish"
        light = "green"
        reason = REASON_SV["green_bull" if score > 0 else "green_bear"]
    else:
        bias = "bullish" if score >= 0.4 else "bearish" if score <= -0.4 else "neutral"
        light, reason = "yellow", REASON_SV["yellow"]
        # svag lutning utan stöd: bias neutral så EA inte blockerar på brus
        bias = "neutral"

    top = [e[0] for e in events][:2]
    for _, it in sorted(ranked, key=lambda x: x[0], reverse=True):
        if len(top) >= 5:
            break
        if it["title"] not in top:
            top.append(it["title"])
    return {
        "updated_utc": now.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "asset": asset,
        "bias": bias,
        "light": light,
        "score": score,
        "confidence": confidence,
        "headlines_used": len(items),
        "top_headlines": top[:5],
        "reason_sv": reason,
        "version": VERSION,
    }


def collect(asset, now):
    items = []
    for url, fw in FEEDS[asset]:
        data = fetch(url)
        if not data:
            continue
        for it in parse_feed(data, now, asset):
            it["feed_w"] = fw
            items.append(it)
    return items


def write_json(path, obj):
    d = os.path.dirname(os.path.abspath(path))
    fd, tmp = tempfile.mkstemp(dir=d, suffix=".tmp")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False, indent=2)
        f.write("\n")
    os.replace(tmp, path)


def main():
    outdir = sys.argv[1] if len(sys.argv) > 1 else "."
    os.makedirs(outdir, exist_ok=True)
    now = datetime.now(timezone.utc)
    for asset in ("gold", "crypto"):
        sig = analyse(asset, collect(asset, now), now)
        write_json(os.path.join(outdir, f"signal_{asset}.json"), sig)
        if asset == "gold":
            write_json(os.path.join(outdir, "signal.json"), sig)
        print(f"== {asset} ==")
        print(json.dumps(sig, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
