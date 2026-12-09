for S in BTCUSDT DOGEUSDT ADAUSDT; do
 for y in 2021 2022 2023 2024 2025 2026; do for m in 01 02 03 04 05 06 07 08 09 10 11; do
  f=raw/bn_${S}-15m-$y-$m.zip; [ -s $f ] && continue
  curl -s -f -m 60 -o $f https://data.binance.vision/data/spot/monthly/klines/$S/15m/$S-15m-$y-$m.zip || { echo "miss $S $y-$m"; rm -f $f; }
 done; done
 for m in 12; do for y in 2021 2022 2023 2024 2025; do f=raw/bn_${S}-15m-$y-$m.zip; [ -s $f ] || curl -s -f -m 60 -o $f https://data.binance.vision/data/spot/monthly/klines/$S/15m/$S-15m-$y-$m.zip; done; done
done
echo BN_DONE
