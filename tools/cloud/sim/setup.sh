# run.sh・finger.sh・pad.sh・tour.sh の共通の用意: にせのサイト・模擬のiPhone・アプリ。どちらも、はじめに source で読み込む。GitHubの使い捨てのMacの中だけで動かす。
# 3つのサイトの名前を、同じMacの中のにせのサーバーへ向けるので、本物のサイトにはつながらない
set -uo pipefail
# アプリを先に開き、3つのSNSがそろうまで待つ(アプリが sync.txt を書く)。録画や触る道具と重ねると、Intel の Mac はそれだけで手いっぱいになり、ページが開けないまま落ちる(試験 #109 #117)
warm() {   # アプリへの頼み。変数のすぐ後ろに日本語を書くときは ${n} とかっこを付ける(Macの古いbashは、日本語まで名前だと思う)
  D=$(xcrun simctl get_app_container "$U" $B data)/Documents
  for n in 1 2 3; do rm -f "$D/sync.txt"; xcrun simctl launch --terminate-running-process "$U" $B "$@" >/dev/null; s=$SECONDS
    while [ $((SECONDS - s)) -lt 240 ]; do [ -f "$D/sync.txt" ] && { echo "アプリの用意ができた(${n}回目・$((SECONDS - s))秒)"; return 0; }; sleep 1; done; echo "そろわないので、開き直す"; done
  echo "アプリの用意を待ちきれなかった"; cat "$D/trail.txt"; return 1
}
[ -n "${GITHUB_ACTIONS:-}" ] || { echo "GitHubのMacの中だけで動かしてください(/etc/hosts を書き換えるため)"; exit 2; }
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."; H="$PWD/tools/cloud/sim"; W="$PWD/build/sim"; O="$W/out"; B=com.yoshihama.checkerapp; rm -rf "$W"; mkdir -p "$O/shots"
python3 tools/build_ext.py
# 絵や動画を受け持つWebKitの裏方が落ちても、アプリは動き続け、動画だけが止まって見える(試験 #368)。落ちた記録があれば、どの試験でも残す
trap 'for f in "$HOME"/Library/Logs/DiagnosticReports/*WebKit*; do [ -f "$f" ] && { cp "$f" "$O/"; echo "-- WebKitの裏方が落ちた記録: ${f##*/}"; }; done' EXIT

echo "== にせのサイト"
NAMES="www.instagram.com instagram.com i.instagram.com accountscenter.instagram.com m.youtube.com www.youtube.com youtube.com x.com www.x.com i.ytimg.com pbs.twimg.com scontent.cdninstagram.com accounts.google.com"
( cd "$W"
  printf '[req]\ndistinguished_name=dn\nx509_extensions=ca\nprompt=no\n[dn]\nCN=Monogram Test CA\n[ca]\nbasicConstraints=critical,CA:TRUE\nkeyUsage=critical,keyCertSign\nsubjectKeyIdentifier=hash\n' > ca.cnf   # -addext で足すと、macos-15 の openssl では同じ項目が2つになり、信用されない証明書ができた(試験 #60)
  openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 30 -config ca.cnf 2>/dev/null
  openssl req -newkey rsa:2048 -nodes -keyout key.pem -out leaf.csr -subj "/CN=www.instagram.com" 2>/dev/null
  printf 'subjectAltName=%s\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' "$(for n in $NAMES; do printf 'DNS:%s,' "$n"; done | sed 's/,$//')" > ext.cnf
  openssl x509 -req -in leaf.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out cert.pem -days 30 -extfile ext.cnf 2>/dev/null )
printf '127.0.0.1 %s\n::1 %s\n' "$NAMES" "$NAMES" | sudo tee -a /etc/hosts >/dev/null
for R in 157.240.0.0/16 31.13.24.0/21 31.13.64.0/18 57.144.0.0/14 163.70.128.0/17 179.60.192.0/22 185.60.216.0/22; do sudo route -n add -net "$R" 127.0.0.1 -reject >/dev/null 2>&1 || true; done   # 念のため、本物のインスタの場所への道をふさぐ
sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder || true
swift "$H/clip.swift" "$W/clip.mp4" || exit 1
touch "$O/server.log"; sudo nohup env IG_SOFT="${IG_SOFT:-}" XNEW="${XNEW:-}" SPA="${SPA:-}" SWEEP="${SWEEP:-}" LATE="${LATE:-}" FUDE="${FUDE:-}" TAPS="${PAD:-}" python3 "$H/server.py" "$W/cert.pem" "$W/key.pem" "$W/clip.mp4" "$O/server.log" > "$O/server-err.txt" 2>&1 &
sleep 2; curl -s --cacert "$W/ca.pem" https://www.instagram.com/ | grep -q '駅前のパン屋' || { echo "にせのサイトにつながりません"; openssl version; openssl x509 -in "$W/ca.pem" -noout -text | grep -A1 -i -e basic -e "key usage"; curl -sv --cacert "$W/ca.pem" https://www.instagram.com/ 2>&1 >/dev/null | grep -i -e ssl -e tls -e cert | head; tail -5 "$O/server-err.txt"; exit 1; }

echo "== 模擬機とアプリを用意する"
KIND=iPhone; LIKE="iPhone 17"; [ -z "${PAD:-}" ] || { KIND=iPad; LIKE="iPad (A"; }   # PAD=1 なら、いちばん多い大きさのiPad(820x1180)
U=$(xcrun simctl list devices available -j | python3 -c "
import json,re,sys
d=json.load(sys.stdin)['devices']; c=[(m[1].split('-'),v['name'],v['udid']) for k,l in d.items() for m in [re.search(r'\.iOS-([0-9-]+)$', k)] if m for v in l if v['name'].startswith('$KIND')]   # iOS-27-2-iPhone19-4 のような、1つの機種だけのものは使わない
best=max([int(x) for x in a[0]] for a in c); c=[a for a in c if [int(x) for x in a[0]]==best]
c.sort(key=lambda a:(not a[1].startswith('$LIKE'),'Pro' in a[1],a[1])); print(c[0][1],best,file=sys.stderr); print(c[0][2])")
[ -n "$U" ] || { echo "模擬機がありません"; exit 1; }
( xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b >/dev/null ) & BOOT=$!
if ! xcodebuild -project Checker.xcodeproj -scheme Checker -configuration Debug -sdk iphonesimulator -destination "id=$U" -derivedDataPath "$W/dd" CODE_SIGNING_ALLOWED=NO build > "$O/build.log" 2>&1; then
  grep -E "error:" "$O/build.log" | sort -u | head -40; exit 1; fi
APP="$W/dd/Build/Products/Debug-iphonesimulator/Checker.app"
# iOS 27 の部品で作ると、アプリの決まりも新しくなる(画面の作りを UIScene に替えていないアプリは、起動できない)。配っている分は iOS 26 の部品で作っているので、同じ「26で作った」という印に付け替えてから試す
SDK=$(xcrun --sdk iphonesimulator --show-sdk-version); if [ "${SDK%%.*}" -gt 26 ]; then
  for f in "$APP/Checker" "$APP"/*.dylib; do [ -f "$f" ] && { xcrun vtool -set-build-version iossim 18.4 26.5 -replace -output "$f" "$f" && codesign -f -s - "$f"; } 2>&1 | tail -2; done; codesign -f -s - "$APP"; echo "作った部品 $SDK → $(xcrun vtool -show-build "$APP/Checker" | grep sdk | xargs)"; fi
wait $BOOT; echo "用意できました"
xcrun simctl keychain "$U" add-root-cert "$W/ca.pem"; xcrun simctl install "$U" "$APP" || exit 1
