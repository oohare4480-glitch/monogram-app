#!/bin/bash
# iPhoneの模擬機(シミュレータ)で、切り替え・読み直し・バックグラウンド再生を自動で試す。用意は setup.sh、中身の試験は App/Deck.swift の demo()
# run.sh [all|demo|people]  demo=SNSの動き people=アカウントの追加・切り替え・取り外し。続けて動かすと、Intelの遅いMacでは上限の45分に収まらないことがある(試験 #358)ので、2つに分けて別々のMacで動かせるようにした
WHAT=${1:-all}; NEED=""; [ "$WHAT" = people ] || NEED="demo"; [ "$WHAT" = demo ] || NEED="$NEED accounts"
LATE=1500; FUDE=1; source "$(dirname "$0")/setup.sh"

if [ "$WHAT" != people ]; then
echo "== 動かす"
( while [ ! -f "$W/stop" ]; do xcrun simctl io "$U" screenshot --type=jpeg "$O/shots/$(python3 -c 'import time;print("%.2f"%time.time())').jpg" >/dev/null 2>&1; sleep 0.15; done ) & SHOOT=$!
P1=$(xcrun simctl launch --terminate-running-process "$U" $B -demo | awk '{print $2}'); D=$(xcrun simctl get_app_container "$U" $B data)/Documents/demo.txt
end=$((SECONDS + $([ "$WHAT" = demo ] && echo 1700 || echo 900))); did=""
while [ $SECONDS -lt $end ]; do
  sleep 1; [ -f "$D" ] || continue; grep -q ' END$' "$D" && break
  for n in BG1 BG2 BG3; do if grep -q " $n\$" "$D" && [[ "$did" != *$n* ]]; then did="$did $n"; sleep 1; xcrun simctl launch "$U" com.apple.Preferences >/dev/null; echo "$n 閉じました"; sleep 20; P2=$(xcrun simctl launch "$U" $B | awk '{print $2}'); [ "$P1" = "$P2" ] || echo "NG アプリが起動し直しになった($P1 → $P2)" | tee -a "$O/extra.txt"; fi; done
done
cp "${D%demo.txt}trail.txt" "$O/trail-demo.txt" 2>/dev/null; cp "${D%demo.txt}stall.txt" "$O/stall.txt" 2>/dev/null   # stall: 画面が止まったとき、何をしていたか(App/Trail.swift の Stall)
 echo "== アプリの記録"; cat "$O/trail-demo.txt" 2>/dev/null
# もう一度、Xから開く。用意ができるまで、前回のXの画面が出ているかを写真で見る
mkdir -p "$O/again"; xcrun simctl launch --terminate-running-process "$U" $B -site 2 >/dev/null; for i in $(seq 1 24); do xcrun simctl io "$U" screenshot --type=jpeg "$O/again/$(printf %02d $i).jpg" >/dev/null 2>&1; sleep 0.2; done; sips -Z 700 "$O"/again/*.jpg >/dev/null 2>&1
fi
if [ "$WHAT" != demo ]; then
# アカウントの追加・切り替え・取り外し(App/Deck.swift の people())
A=$(xcrun simctl get_app_container "$U" $B data)/Documents/accounts.txt; xcrun simctl launch --terminate-running-process "$U" $B -accounts >/dev/null; end=$((SECONDS + $([ "$WHAT" = people ] && echo 1700 || echo 840))); while [ $SECONDS -lt $end ]; do sleep 1; grep -q ' END$' "$A" 2>/dev/null && break; done; cp "$A" "$O/accounts.txt" 2>/dev/null
fi
# 読み始めるまでに長く待った回があれば、そのあいだのWebKitの記録を残す(2回分まで。混んだMacのせいか、何かを待っているのかを見分けるため。探すのは slow.py)
python3 "$(dirname "$0")/slow.py" "$O/trail-demo.txt" 2>/dev/null | head -2 | while IFS=$'\t' read -r s e; do echo "=== $s 〜 $e"; perl -e 'alarm 60; exec @ARGV' xcrun simctl spawn "$U" log show --start "$s" --end "$e" --style compact --predicate 'subsystem == "com.apple.WebKit" OR process == "runningboardd"' 2>/dev/null < /dev/null | cut -c1-400 | head -4000; done > "$O/slow.log"
if [ "$WHAT" != people ]; then touch "$W/stop"; wait $SHOOT; cp "$D" "$O/demo.txt" 2>/dev/null || echo "結果がありません"; fi
xcrun simctl spawn "$U" log show --last 20m --style compact --predicate 'process == "Checker" AND messageType >= 16' 2>/dev/null | tail -60 > "$O/app-errors.txt"
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i checker && cp ~/Library/Logs/DiagnosticReports/*hecker* "$O/" 2>/dev/null
# 写真は多いので、小さくして残す
sips -Z 700 "$O"/shots/*.jpg >/dev/null 2>&1; echo "写真 $(ls "$O/shots" | wc -l)枚"
for n in $NEED; do echo "== 結果 $n"; cat "$O/$n.txt"; done; cat "$O/extra.txt" 2>/dev/null; bad=0
for n in $NEED; do grep -q ' END$' "$O/$n.txt" || { echo "$n の試験が最後まで進みませんでした"; bad=1; }; grep -q ' NG ' "$O/$n.txt" && bad=1; done
[ $bad = 0 ] && [ ! -f "$O/extra.txt" ]
