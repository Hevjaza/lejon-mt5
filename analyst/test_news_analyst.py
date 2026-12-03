import unittest
from datetime import datetime, timedelta, timezone

import news_analyst as na

NOW = datetime(2026, 12, 3, 12, 0, tzinfo=timezone.utc)


def mk(titles, age=1.0, src="Reuters"):
    return [{"title": t, "source": src, "time": NOW - timedelta(hours=age + i * 0.1), "feed_w": 1.0}
            for i, t in enumerate(titles)]


class T(unittest.TestCase):
    def test_bullish_gold(self):
        s = na.analyse("gold", mk(["Fed signals rate cuts as dollar weakens", "Gold rallies on safe haven demand",
                                   "Yields fall, weaker dollar lifts bullion", "Central banks buying gold again",
                                   "Gold surges as tensions escalate"]), NOW, use_vader=False)
        self.assertEqual((s["bias"], s["light"]), ("bullish", "green"))

    def test_bearish_gold(self):
        s = na.analyse("gold", mk(["Fed rate hike expectations rise", "Dollar surges to 20-month high",
                                   "Gold falls as yields jump", "Hawkish Fed weighs on gold", "Gold slides on profit-taking"]),
                       NOW, use_vader=False)
        self.assertEqual((s["bias"], s["light"]), ("bearish", "green"))

    def test_event_red(self):
        s = na.analyse("gold", mk(["US CPI due today, gold waits", "Gold steady ahead of Powell speech",
                                   "Markets brace for jobs report", "Gold flat", "Dollar mixed"]), NOW, use_vader=False)
        self.assertEqual(s["light"], "red")

    def test_crypto_hack_red(self):
        s = na.analyse("crypto", mk(["Exchange hacked, $200M stolen", "Bitcoin dips on hack news", "Ether slides",
                                      "Crypto market jittery", "Bitcoin steady"]), NOW, use_vader=False)
        self.assertEqual(s["light"], "red")

    def test_too_few(self):
        s = na.analyse("gold", mk(["Gold rallies"]), NOW, use_vader=False)
        self.assertEqual((s["bias"], s["light"]), ("neutral", "yellow"))

    def test_dedupe(self):
        d = na.dedupe(mk(["Gold rallies as dollar falls", "Gold rallies as dollar falls today", "Bitcoin up"]))
        self.assertEqual(len(d), 2)

    def test_stale_dropped(self):
        xml = ("<rss><channel><item><title>Old - X</title><pubDate>Mon, 01 Jan 2024 00:00:00 GMT</pubDate></item>"
               "</channel></rss>").encode()
        self.assertEqual(na.parse_feed(xml, NOW), [])


if __name__ == "__main__":
    unittest.main()
