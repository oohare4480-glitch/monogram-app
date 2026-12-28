#!/bin/bash
# iPhoneの模擬機(シミュレータ)で、切り替え・読み直し・バックグラウンド再生を自動で試す。用意は setup.sh、中身の試験は App/Deck.swift の demo()
LATE=1500; source "$(dirname "$0")/setup.sh"

echo "== 動かす"
( while [ ! -f "$W/stop" ]; do xcrun simctl io "$U" screenshot --type=jpeg "$O/shots/$(python3 -c 'import time;print("%.2f"%time.time())').jpg" >/dev/null 2>&1; sleep 0.15; done ) & SHOOT=$!
P1=$(xcrun simctl launch --terminate-running-process "$U" $B -demo | awk '{print $2}'); D=$(xcrun simctl get_app_container "$U" $B data)/Documents/demo.txt
end=$((SECONDS + 720)); did=""
while [ $SECONDS -lt $end ]; do
  sleep 1; [ -f "$D" ] || continue; grep -q ' END$' "$D" && break
  # アプリが固まっているとき、何を動かしているかを見る(1ミリ秒ごとに数える。結果は sample-reload.txt)
  if [ -z "${looked:-}" ] && grep -q ' SAMPLE$' "$D"; then looked=1; sudo sample "$P1" 7 1 -mayDie -file "$O/sample-reload.txt" >/dev/null 2>&1 & fi
  for n in BG1 BG2 BG3; do if grep -q " $n\$" "$D" && [[ "$did" != *$n* ]]; then did="$did $n"; sleep 1; xcrun simctl launch "$U" com.apple.Preferences >/dev/null; echo "$n 閉じました"; sleep 20; P2=$(xcrun simctl launch "$U" $B | awk '{print $2}'); [ "$P1" = "$P2" ] || echo "NG アプリが起動し直しになった($P1 → $P2)" | tee -a "$O/extra.txt"; fi; done
done
cp "${D%demo.txt}trail.txt" "$O/trail-demo.txt" 2>/dev/null; echo "== アプリの記録"; cat "$O/trail-demo.txt" 2>/dev/null
# もう一度、Xから開く。用意ができるまで、前回のXの画面が出ているかを写真で見る
mkdir -p "$O/again"; xcrun simctl launch --terminate-running-process "$U" $B -site 2 >/dev/null; for i in $(seq 1 24); do xcrun simctl io "$U" screenshot --type=jpeg "$O/again/$(printf %02d $i).jpg" >/dev/null 2>&1; sleep 0.2; done; sips -Z 700 "$O"/again/*.jpg >/dev/null 2>&1
# アカウントの追加・切り替え・取り外し(App/Deck.swift の people())
A="${D%demo.txt}accounts.txt"; xcrun simctl launch --terminate-running-process "$U" $B -accounts >/dev/null; end=$((SECONDS + 420)); while [ $SECONDS -lt $end ]; do sleep 1; grep -q ' END$' "$A" 2>/dev/null && break; done; cp "$A" "$O/accounts.txt" 2>/dev/null
touch "$W/stop"; wait $SHOOT; cp "$D" "$O/demo.txt" 2>/dev/null || echo "結果がありません"
xcrun simctl spawn "$U" log show --last 20m --style compact --predicate 'process == "Checker" AND messageType >= 16' 2>/dev/null | tail -60 > "$O/app-errors.txt"
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i checker && cp ~/Library/Logs/DiagnosticReports/*hecker* "$O/" 2>/dev/null
# 写真は多いので、小さくして残す
sips -Z 700 "$O"/shots/*.jpg >/dev/null 2>&1; echo "写真 $(ls "$O/shots" | wc -l)枚"
echo "== 結果"; cat "$O/demo.txt"; cat "$O/extra.txt" 2>/dev/null; echo "== アカウント"; cat "$O/accounts.txt"
grep -q ' END$' "$O/demo.txt" || { echo "最後まで進みませんでした"; exit 1; }
grep -q ' END$' "$O/accounts.txt" || { echo "アカウントの試験が最後まで進みませんでした"; exit 1; }
! grep -q ' NG ' "$O/demo.txt" "$O/accounts.txt" && [ ! -f "$O/extra.txt" ]
