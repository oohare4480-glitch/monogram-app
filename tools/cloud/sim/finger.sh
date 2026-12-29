#!/bin/bash
# 本物の指と同じ触り方で、引っ張って読み直すのを試す。動きは録画して、離したところと戻るところを1コマずつ並べた写真にする。
# Xは新しい作りの(xnew.html)で試す。用意は setup.sh、触り方は finger/Finger.swift、数字での確かめは finger/judge.py
IG_SOFT=1; XNEW=1; source "$(dirname "$0")/setup.sh"; F="$H/finger"
echo "== 触る道具を用意する"
python3 "$F/make.py" "$W/finger"; swiftc -O "$F/frames.swift" -o "$W/frames" 2>"$O/frames-build.txt" & T=$!
xcodebuild build-for-testing -project "$W/finger/Finger.xcodeproj" -scheme Finger -destination "id=$U" -derivedDataPath "$W/fd" > "$O/finger-build.log" 2>&1 || { grep -E "error:" "$O/finger-build.log" | sort -u | head -20; tail -15 "$O/finger-build.log"; exit 1; }
wait $T || { cat "$O/frames-build.txt"; exit 1; }
echo "== 触る"
warm -finger; python3 "$H/ps.py" "$O/ps.txt" 720 & PS=$!
xcrun simctl io "$U" recordVideo --codec=h264 --force "$W/finger.mp4" 2>"$O/rec.txt" & REC=$!; sleep 2
for n in 1 2 3; do   # 遅いMacでは、触る道具の用意が時間切れになることがある(試験 #94)。そのときだけ、もう一度
rm -rf "$W/finger.xcresult"; TEST_RUNNER_OUT="$O/finger.txt" TEST_RUNNER_READY="$D/sync.txt" perl -e 'alarm 720; exec @ARGV' xcodebuild test-without-building -project "$W/finger/Finger.xcodeproj" -scheme Finger -destination "id=$U" -derivedDataPath "$W/fd" -only-testing:Finger/Finger/testAll -resultBundlePath "$W/finger.xcresult" > "$O/finger-run.log" 2>&1; echo "触り終わり $?"; grep -qE "failed to initialize for UI testing|Unable to find a device" "$O/finger-run.log" || break; echo "触る道具が始まらなかったので、もう一度"; tail -12 "$O/finger-run.log"; xcrun simctl list devices booted; sleep 15; done
kill $PS 2>/dev/null; kill -INT $REC; wait $REC; for f in pull sync pages trail touch; do cp "$D/$f.txt" "$O/$f.txt" 2>/dev/null; done; ls -la "$W/finger.mp4"; cat "$O/finger.txt"
echo "== コマ送り"
[ -f "$O/pull.txt" ] && [ -f "$O/sync.txt" ] || { echo "アプリの記録がありません"; tail -30 "$O/finger-run.log"; exit 1; }
WANT=(); while IFS= read -r l; do WANT+=("$l"); done < <(python3 "$F/judge.py" "$O/pull.txt" --frames); mkdir -p "$O/frames"; "$W/frames" "$W/finger.mp4" "$O/frames" "$(cat "$O/sync.txt")" "${WANT[@]}" > "$O/frames.txt"; grep -v "^見た目" "$O/frames.txt"
echo "== 計算の時間"; python3 "$H/ps.py" --sum "$O/ps.txt" "$O/pages.txt" | tee "$O/ps-sum.txt"
echo "== 結果"; cat "$O/trail.txt"; echo; python3 "$F/judge.py" "$O/pull.txt" "$O/frames.txt" "$O/trail.txt" "$O/finger.txt" "$O/touch.txt" | tee "$O/judge.txt"; ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i checker && exit 1; ! grep -q ' NG ' "$O/finger.txt" && grep -q '^RESULT OK' "$O/judge.txt"
