#!/bin/bash
# アプリを閉じたとき、YouTubeの動画が小さな窓に移って流れ続けるか、戻ると元の場所で続くかを見る(App/Deck.swift の pip)。にせのサイトだけ。
# iPhoneの模擬機では小さな窓が使えないことがあるので、iPadの模擬機でも動かす(python tools/cloud/ios.py --run pip --ipad)
# pip.sh sound は、小さな窓を使わずに、20秒閉じても音が続くか(iPhoneの模擬機で動かす)。音が続いたかは、ページ自身が書き留めた動画の進みで決める。アプリから聞くと、閉じているあいだは返事が遅れ、止まったように見える(試験 #372)
source "$(dirname "$0")/setup.sh"; mkdir -p "$O/pip"
[ "${1:-}" = lock ] && touch "$W/shoot"   # 写真は、離れているあいだだけ撮る(撮り続けると、模擬機がそれだけで忙しくなり、窓を頼むやりとりが遅くなる)
( while [ ! -f "$W/stop" ]; do [ -f "$W/shoot" ] && xcrun simctl io "$U" screenshot --type=jpeg "$O/pip/$(python3 -c 'import time;print("%.2f"%time.time())').jpg" >/dev/null 2>&1; sleep 0.6; done ) & SHOOT=$!
D=$(xcrun simctl get_app_container "$U" $B data)/Documents
# 窓が始まるまでの記録。何行にも分かれたものは1行につなぎ、アプリの覚え書き(nf.pip)も同じ時刻の並びに入れる
logs() { perl -e 'alarm 120; exec @ARGV' xcrun simctl spawn "$U" log show --last 14m --style compact --predicate 'subsystem == "nf.pip" OR (process == "Checker" AND subsystem == "com.apple.FrontBoard") OR eventMessage CONTAINS[c] "picture in picture" OR eventMessage CONTAINS[c] "PictureInPicture" OR subsystem CONTAINS[c] "pegasus" OR (subsystem == "com.apple.WebKit" AND category == "Fullscreen")' 2>/dev/null \
  | awk '/^20[0-9][0-9]-/ { if (l != "") print l; l = $0; next } { gsub(/^[ \t]+/, ""); if (length(l) < 900) l = l " " $0 } END { print l }' | cut -c12-760 | grep -vE "_delegateRespondsTo|viewFrameForInteractive|windowSceneForInteractive|updateAutoPIPSettings" | tail -9000 > "$O/pip.log"; }
if [ "${1:-}" = lock ]; then   # 画面を消したとき(pip.sh lock)。消すボタンは、指の試験の道具から押す
  F="$H/finger"; python3 "$F/make.py" "$W/finger"; xcodebuild build-for-testing -project "$W/finger/Finger.xcodeproj" -scheme Finger -destination "id=$U" -derivedDataPath "$W/fd" > "$O/finger-build.log" 2>&1 || { grep -E "error:" "$O/finger-build.log" | sort -u | head -20; touch "$W/stop"; exit 1; }
  for n in 1 2 3; do rm -f "$D/pip.txt"; TEST_RUNNER_OUT="$O/lock.txt" TEST_RUNNER_READY="$D/pip.txt" perl -e 'alarm 780; exec @ARGV' xcodebuild test-without-building -project "$W/finger/Finger.xcodeproj" -scheme Finger -destination "id=$U" -derivedDataPath "$W/fd" -only-testing:Finger/Finger/testLock > "$O/finger-run.log" 2>&1; echo "触り終わり $?"; grep -qE "failed to initialize for UI testing|Unable to find a device" "$O/finger-run.log" || break; done
  touch "$W/stop"; wait $SHOOT; cp "$D/pip.txt" "$O/pip.txt"; cp "$D/trail.txt" "$O/trail.txt" 2>/dev/null; logs; sips -Z 700 "$O"/pip/*.jpg >/dev/null 2>&1; echo "写真 $(ls "$O/pip" | wc -l)枚"; echo "== 触った記録"; cat "$O/lock.txt"; echo "== 結果"; cat "$O/pip.txt"; echo; cat "$O/trail.txt"
  ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i checker && { cp ~/Library/Logs/DiagnosticReports/*hecker* "$O/"; echo "NG アプリが落ちました"; exit 1; }
  grep -q '^END$' "$O/pip.txt" && ! grep '^NG' "$O/pip.txt" && ! grep ' NG ' "$O/lock.txt"; exit
fi
REST=9; MORE=""; [ "${1:-}" = sound ] && { REST=20; MORE="-sound"; }
P1=$(xcrun simctl launch --terminate-running-process "$U" $B -pip -noread $MORE | awk '{print $2}'); end=$((SECONDS + 780)); did=""
while [ $SECONDS -lt $end ]; do
  sleep 0.5; [ -f "$D/pip.txt" ] || continue; grep -q '^END$' "$D/pip.txt" && break
  for n in $(grep -oE '^BG[0-9A-Z]+$' "$D/pip.txt"); do if [[ "$did " != *" $n "* ]]; then did="$did $n"; sleep 1; echo "$n $(date +%s)"; xcrun simctl launch "$U" com.apple.Preferences >/dev/null; touch "$W/shoot"; sleep $REST; rm -f "$W/shoot"; P2=$(xcrun simctl launch "$U" $B | awk '{print $2}'); [ "$P1" = "$P2" ] || echo "NG アプリが起動し直しになった" | tee -a "$O/extra.txt"; sleep 1.5; xcrun simctl io "$U" screenshot --type=jpeg "$O/pip/$(python3 -c 'import time;print("%.2f"%time.time())')-$n-back.jpg" >/dev/null 2>&1; fi; done
done
touch "$W/stop"; wait $SHOOT; cp "$D/pip.txt" "$O/pip.txt"; cp "$D/trail.txt" "$O/trail.txt" 2>/dev/null
logs
# だれがアプリを止めたのか: WebKitが「音を流している」と届け出た記録と、止める係(runningboardd)の記録
[ -z "$MORE" ] || perl -e 'alarm 200; exec @ARGV' xcrun simctl spawn "$U" log show --last 8m --style compact --predicate '(subsystem == "com.apple.WebKit" AND (category == "ProcessSuspension" OR category == "MediaSession" OR category == "Media" OR category == "Process")) OR (process == "runningboardd" AND eventMessage CONTAINS "yoshihama") OR (process == "Checker" AND subsystem == "com.apple.runningboard") OR (process == "Checker" AND eventMessage CONTAINS[c] "audible")' 2>/dev/null | cut -c12-520 | tail -30000 > "$O/bg.log"
sips -Z 700 "$O"/pip/*.jpg >/dev/null 2>&1; echo "写真 $(ls "$O/pip" | wc -l)枚"; echo "== 結果"; cat "$O/pip.txt"; echo; echo "-- アプリの記録"; cat "$O/trail.txt"
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i checker && { cp ~/Library/Logs/DiagnosticReports/*hecker* "$O/"; echo "NG アプリが落ちました"; exit 1; }
grep -q '^END$' "$O/pip.txt" && ! grep '^NG' "$O/pip.txt" && [ ! -f "$O/extra.txt" ]
