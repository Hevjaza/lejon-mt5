#!/bin/bash
# usage: dl_histdata.sh PAIR PERIOD   (PERIOD = 2024 or 2026/3)
P=$1; Y=$2; lp=$(echo $P | tr A-Z a-z)
out=raw/hd_${P}_${Y//\//-}.zip
[ -s $out ] && exit 0
url="https://www.histdata.com/download-free-forex-historical-data/?/ascii/1-minute-bar-quotes/$lp/$Y"
html=$(curl -s -m 60 -A "Mozilla/5.0" "$url")
tk=$(echo "$html" | grep -o 'name="tk" id="tk" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"//')
d=$(echo "$html" | grep -o 'name="date" id="date" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"//')
dm=$(echo "$html" | grep -o 'name="datemonth" id="datemonth" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"//')
[ -z "$tk" ] && { echo "NO TK $P $Y"; exit 1; }
curl -s -m 300 -A "Mozilla/5.0" -e "$url" -d "tk=$tk&date=$d&datemonth=$dm&platform=ASCII&timeframe=M1&fxpair=$P" https://www.histdata.com/get.php -o $out
file $out | grep -q Zip || { echo "BAD $P $Y"; rm -f $out; exit 1; }
echo "OK $P $Y $(stat -c %s $out)"
