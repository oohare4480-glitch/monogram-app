#!/bin/bash
# iPhoneの模擬機(シミュレータ)で、切り替え・読み直し・バックグラウンド再生を自動で試す。GitHubの使い捨てのMacの中だけで動かす。
# 3つのサイトの名前を、同じMacの中のにせのサーバーへ向けるので、本物のサイトにはつながらない。中身の試験は App/Deck.swift の demo()
set -uo pipefail
[ -n "${GITHUB_ACTIONS:-}" ] || { echo "GitHubのMacの中だけで動かしてください(/etc/hosts を書き換えるため)"; exit 2; }
cd "$(dirname "$0")/../../.."; H="$PWD/tools/cloud/sim"; W="$PWD/build/sim"; O="$W/out"; B=com.yoshihama.checkerapp; rm -rf "$W"; mkdir -p "$O/shots"
python3 tools/build_ext.py

echo "== にせのサイト"
NAMES="www.instagram.com instagram.com i.instagram.com m.youtube.com www.youtube.com youtube.com x.com www.x.com i.ytimg.com pbs.twimg.com accounts.google.com"
( cd "$W"
  openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 30 -subj "/CN=Monogram Test CA" -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign" 2>/dev/null
  openssl req -newkey rsa:2048 -nodes -keyout key.pem -out leaf.csr -subj "/CN=www.instagram.com" 2>/dev/null
  printf 'subjectAltName=%s\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' "$(for n in $NAMES; do printf 'DNS:%s,' "$n"; done | sed 's/,$//')" > ext.cnf
  openssl x509 -req -in leaf.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out cert.pem -days 30 -extfile ext.cnf 2>/dev/null )
printf '127.0.0.1 %s\n::1 %s\n' "$NAMES" "$NAMES" | sudo tee -a /etc/hosts >/dev/null
for R in 157.240.0.0/16 31.13.24.0/21 31.13.64.0/18 57.144.0.0/14 163.70.128.0/17 179.60.192.0/22 185.60.216.0/22; do sudo route -n add -net "$R" 127.0.0.1 -reject >/dev/null 2>&1 || true; done   # 念のため、本物のインスタの場所への道をふさぐ
sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder || true
swift "$H/clip.swift" "$W/clip.mp4" || exit 1
touch "$O/server.log"; sudo nohup python3 "$H/server.py" "$W/cert.pem" "$W/key.pem" "$W/clip.mp4" "$O/server.log" > "$O/server-err.txt" 2>&1 &
sleep 2; curl -s --cacert "$W/ca.pem" https://www.instagram.com/ | grep -q '駅前のパン屋' || { echo "にせのサイトにつながりません"; cat "$O/server-err.txt"; exit 1; }

echo "== 模擬機とアプリを用意する"
U=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']; c=[(k.split('iOS-')[1].split('-'),v['name'],v['udid']) for k,l in d.items() if 'iOS-' in k for v in l if v['name'].startswith('iPhone')]
best=max([int(x) for x in a[0]] for a in c); c=[a for a in c if [int(x) for x in a[0]]==best]
c.sort(key=lambda a:(not a[1].startswith('iPhone 17'),'Pro' in a[1],a[1])); print(c[0][1],best,file=sys.stderr); print(c[0][2])")
[ -n "$U" ] || { echo "模擬機がありません"; exit 1; }
( xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b >/dev/null ) & BOOT=$!
if ! xcodebuild -project Checker.xcodeproj -scheme Checker -configuration Debug -sdk iphonesimulator -destination "id=$U" -derivedDataPath "$W/dd" CODE_SIGNING_ALLOWED=NO build > "$O/build.log" 2>&1; then
  grep -E "error:" "$O/build.log" | sort -u | head -40; exit 1; fi
wait $BOOT; echo "用意できました"
xcrun simctl keychain "$U" add-root-cert "$W/ca.pem"; xcrun simctl install "$U" "$W/dd/Build/Products/Debug-iphonesimulator/Checker.app" || exit 1

echo "== 動かす"
( while [ ! -f "$W/stop" ]; do xcrun simctl io "$U" screenshot --type=jpeg "$O/shots/$(python3 -c 'import time;print("%.2f"%time.time())').jpg" >/dev/null 2>&1; sleep 0.15; done ) & SHOOT=$!
P1=$(xcrun simctl launch --terminate-running-process "$U" $B -demo | awk '{print $2}'); D=$(xcrun simctl get_app_container "$U" $B data)/Documents/demo.txt
end=$((SECONDS + 720)); did=""
while [ $SECONDS -lt $end ]; do
  sleep 1; [ -f "$D" ] || continue; grep -q ' END$' "$D" && break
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
