#!/bin/bash
# iPhoneの模擬機で、本物のX(ログインなし)を開き、アプリが落ちないかを見る。本物のYouTube(ログインなし)では、ページごとの計算の時間とメモリ、送ったときのコマを、フィルターあり・なしで測る。GitHubの使い捨てのMacの中だけで動かす。
# インスタへの通信は -noig で全部止める。いいね・投稿・ログインはしない。開いて、送って、切り替えるだけ
# real.sh shorts : 本物のYouTube(ログインなし)で、ショートを25本続けて払えるかだけを見る
set -uo pipefail
[ -n "${GITHUB_ACTIONS:-}" ] || { echo "GitHubのMacの中だけで動かしてください"; exit 2; }
cd "$(dirname "$0")/../../.."; W="$PWD/build/sim"; O="$W/out"; B=com.yoshihama.checkerapp; rm -rf "$W"; mkdir -p "$O/shots"
printf '127.0.0.1 %s\n' "www.instagram.com instagram.com i.instagram.com" | sudo tee -a /etc/hosts >/dev/null   # 念のため、本物のインスタへの道をふさぐ
python3 tools/build_ext.py --probe   # フィルターが何に時間を使ったかも測る
U=$(xcrun simctl list devices available -j | python3 -c "
import json,re,sys
d=json.load(sys.stdin)['devices']; c=[(m[1].split('-'),v['name'],v['udid']) for k,l in d.items() for m in [re.search(r'\.iOS-([0-9-]+)$', k)] if m for v in l if v['name'].startswith('iPhone')]
best=max([int(x) for x in a[0]] for a in c); c=[a for a in c if [int(x) for x in a[0]]==best]
c.sort(key=lambda a:(not a[1].startswith('iPhone 17'),'Pro' in a[1],a[1])); print(c[0][1],best,file=sys.stderr); print(c[0][2])")
( xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b >/dev/null ) & BOOT=$!
xcodebuild -project Checker.xcodeproj -scheme Checker -configuration Debug -sdk iphonesimulator -destination "id=$U" -derivedDataPath "$W/dd" CODE_SIGNING_ALLOWED=NO build > "$O/build.log" 2>&1 || { grep -E "error:" "$O/build.log" | sort -u | head -40; exit 1; }
wait $BOOT; xcrun simctl install "$U" "$W/dd/Build/Products/Debug-iphonesimulator/Checker.app" || exit 1
if [ "${1:-}" = shorts ]; then
  for N in 1 2; do
    xcrun simctl launch --terminate-running-process "$U" $B -noig -noread -site 0 -reelfar >/dev/null; D=$(xcrun simctl get_app_container "$U" $B data)/Documents; sleep 3; rm -f "$D/site.txt"
    for k in $(seq 1 330); do sleep 2; [ $((k % 10)) = 0 ] && xcrun simctl io "$U" screenshot --type=jpeg "$O/shots/s$N-$(printf %03d $((k*2))).jpg" >/dev/null 2>&1; grep -qE '^(OK|NG) ' "$D/site.txt" 2>/dev/null && break; done
    cp "$D/site.txt" "$O/site$N.txt"; cp "$D/trail.txt" "$O/trail$N.txt"; echo "=== ${N}回目"; cat "$O/site$N.txt"; echo; grep ショート "$O/trail$N.txt"
  done; sips -Z 700 "$O"/shots/*.jpg >/dev/null 2>&1; [ "$(cat "$O"/site?.txt | grep -c '^OK ')" = 2 ]; exit
fi
BAD=0; N=0
for A in "-noig -site 2" "-noig -lockdown -site 2"; do
  N=$((N+1)); P=$(xcrun simctl launch --terminate-running-process "$U" $B $A | awk '{print $2}'); echo "$N 始め: $A (番号 $P)"
  for k in $(seq 1 22); do sleep 2; xcrun simctl io "$U" screenshot --type=jpeg "$O/shots/$N-$(printf %02d $((k*2))).jpg" >/dev/null 2>&1
    kill -0 "$P" 2>/dev/null || { echo "NG $((k*2))秒で落ちました: $A"; BAD=1; break; }; done
  [ $BAD = 1 ] || echo "OK 44秒動いていた: $A"
done | tee "$O/real.txt"
# 本物のYouTube(ログインなしのホームには一覧が出ないので、「天気」を探した画面): 開いて、送って、ショートを払う(tools/dev/perf.js)。最初の1回は、模擬機そのものの用意で遅くなるので捨てる(0)。そのあと、あり・なし・なし・ありの順に測り、順番のせいの差を消す。文字は読ませない(-noread。模擬機の文字認識はとても重く、数字がそれだけで埋まるため)
D=$(xcrun simctl get_app_container "$U" $B data)/Documents; N=-1
for A in "" "" "-nofilter" "-nofilter" ""; do
  N=$((N+1)); rm -f "$D/site.txt" "$D/pages.txt" "$D/trail.txt"; python3 tools/cloud/sim/ps.py "$O/ps$N.txt" 75 & PS=$!
  xcrun simctl launch --terminate-running-process "$U" $B -noig -noread -site 0 -pages $A -sitejs "https://m.youtube.com/results?search_query=%E5%A4%A9%E6%B0%97" 20 "$PWD/tools/dev/perf.js" >/dev/null
  for k in 1 2 3 4 5 6; do sleep 11; xcrun simctl io "$U" screenshot --type=jpeg "$O/shots/yt$N-$k.jpg" >/dev/null 2>&1; done; wait $PS; for f in site pages trail; do cp "$D/$f.txt" "$O/$f$N.txt" 2>/dev/null; done
  echo "=== YouTube ${A:-フィルターあり}"; cat "$O/site$N.txt"; echo; python3 tools/cloud/sim/ps.py --sum "$O/ps$N.txt" "$O/pages$N.txt"
done 2>&1 | tee "$O/youtube.txt"
xcrun simctl spawn "$U" log show --last 4m --style compact --predicate 'process == "Checker" AND messageType >= 16' 2>/dev/null | tail -150 > "$O/app-errors.txt"
sleep 8; cp ~/Library/Logs/DiagnosticReports/*hecker* ~/Library/Logs/DiagnosticReports/*WebKit* "$O/" 2>/dev/null; ls ~/Library/Logs/DiagnosticReports 2>/dev/null
sips -Z 700 "$O"/shots/*.jpg >/dev/null 2>&1; ! grep -q NG "$O/real.txt"
