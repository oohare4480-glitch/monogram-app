#!/bin/bash
# iPadの模擬機で、縦と横の画面を順に開いて写真に撮る。指は使わず、アプリの中から動かす(App/Deck.swift の tour)ので、Intel の Mac でも動く。
# tour.sh fake = にせのサイト / tour.sh real = 本物のYouTube(ログインなし。インスタへの道は、ふさいだまま)。別々のMacで同時に動かせる
# tour.sh xlist = iPhoneの模擬機で、Xの一覧(消した投稿の跡が空いて残らないか)と、インスタのログイン前の入口だけ。早く済む
# Xは新しい作りの(xnew.html)。前の作りのXは、pad.sh と run.sh で見る
[ "${1:-}" = xlist ] && PAD=""; PAD="${PAD-1}"; SPA=1; XNEW=1; LATE=4500; source "$(dirname "$0")/setup.sh"; mkdir -p "$O/pad"
walk() {   # 名前 長くても何秒か アプリへの頼み…
  local n=$1 end=$((SECONDS + $2)) k=0 c l; shift 2; D=$(xcrun simctl get_app_container "$U" $B data)/Documents; rm -f "$D/tour.txt" "$D/tour.shot"; xcrun simctl launch --terminate-running-process "$U" $B "$@" >/dev/null
  while [ $SECONDS -lt $end ]; do
    c=$(grep -c '^SNAP' "$D/tour.txt" 2>/dev/null); c=${c:-0}
    while [ "$c" -gt $k ]; do k=$((k + 1)); l=$(grep '^SNAP' "$D/tour.txt" | sed -n "${k}p" | cut -c6-); xcrun simctl io "$U" screenshot --type=jpeg "$O/pad/$n-$(printf %02d $k)-$l.jpg" >/dev/null 2>&1; echo $k > "$D/tour.shot"; done
    grep -q '^END' "$D/tour.txt" 2>/dev/null && break; sleep 0.25
  done
  cp "$D/tour.txt" "$O/tour-$n.txt" 2>/dev/null; cp "$D/trail.txt" "$O/trail-$n.txt" 2>/dev/null; echo "== $n"; cat "$O/tour-$n.txt"; echo; echo "-- アプリの記録"; cat "$O/trail-$n.txt"; echo
}
if [ "${1:-fake}" = fake ]; then walk fake 1200 -tour -noread; elif [ "$1" = xlist ]; then walk xlist 420 -tour -xlist -noread; else
sudo sed -i '' '/m\.youtube\.com/d' /etc/hosts; printf '127.0.0.1 %s\n' "www.instagram.com instagram.com i.instagram.com" | sudo tee -a /etc/hosts >/dev/null; sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder || true
xcrun simctl terminate "$U" $B; xcrun simctl uninstall "$U" $B; xcrun simctl install "$U" "$W/dd/Build/Products/Debug-iphonesimulator/Checker.app"
walk real 900 -tour -noig -noread; fi
sips -Z 1000 "$O"/pad/*.jpg >/dev/null 2>&1; echo "写真 $(ls "$O/pad" | wc -l)枚"
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i checker && { cp ~/Library/Logs/DiagnosticReports/*hecker* "$O/"; echo "NG アプリが落ちました"; exit 1; }
grep -q '^END' "$O"/tour-*.txt && ! grep '^NG' "$O"/tour-*.txt
