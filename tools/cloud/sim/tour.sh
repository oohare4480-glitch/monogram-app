#!/bin/bash
# iPadの模擬機で、縦と横の画面を順に開いて写真に撮る。指は使わず、アプリの中から動かす(App/Deck.swift の tour)ので、Intel の Mac でも動く。
# 前半はにせのサイト、後半は本物のYouTubeとX(ログインなし。インスタへの道は、ふさいだまま)
PAD="${PAD-1}"; source "$(dirname "$0")/setup.sh"; mkdir -p "$O/pad"
walk() {   # 名前 長くても何秒か アプリへの頼み…
  local n=$1 end=$((SECONDS + $2)) k=0 c l; shift 2; D=$(xcrun simctl get_app_container "$U" $B data)/Documents; rm -f "$D/tour.txt"; xcrun simctl launch --terminate-running-process "$U" $B "$@" >/dev/null
  while [ $SECONDS -lt $end ]; do
    c=$(grep -c '^SNAP' "$D/tour.txt" 2>/dev/null); c=${c:-0}
    while [ "$c" -gt $k ]; do k=$((k + 1)); l=$(grep '^SNAP' "$D/tour.txt" | sed -n "${k}p" | cut -c6-); xcrun simctl io "$U" screenshot --type=jpeg "$O/pad/$n-$(printf %02d $k)-$l.jpg" >/dev/null 2>&1; done
    grep -q '^END' "$D/tour.txt" 2>/dev/null && break; sleep 0.25
  done
  cp "$D/tour.txt" "$O/tour-$n.txt" 2>/dev/null; cp "$D/trail.txt" "$O/trail-$n.txt" 2>/dev/null; echo "== $n"; cat "$O/tour-$n.txt"; echo; echo "-- アプリの記録"; cat "$O/trail-$n.txt"; echo
}
walk fake 900 -tour
sudo sed -i '' '/m\.youtube\.com/d' /etc/hosts; printf '127.0.0.1 %s\n' "www.instagram.com instagram.com i.instagram.com" | sudo tee -a /etc/hosts >/dev/null; sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder || true
xcrun simctl terminate "$U" $B; xcrun simctl uninstall "$U" $B; xcrun simctl install "$U" "$W/dd/Build/Products/Debug-iphonesimulator/Checker.app"
walk real 700 -tour -noig -noread
sips -Z 1000 "$O"/pad/*.jpg >/dev/null 2>&1; echo "写真 $(ls "$O/pad" | wc -l)枚"
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i checker && { cp ~/Library/Logs/DiagnosticReports/*hecker* "$O/"; echo "NG アプリが落ちました"; exit 1; }
grep -q '^END' "$O/tour-fake.txt" && grep -q '^END' "$O/tour-real.txt" && ! grep '^NG' "$O/tour-fake.txt" "$O/tour-real.txt"
