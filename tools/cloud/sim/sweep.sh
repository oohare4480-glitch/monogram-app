#!/bin/bash
# 画面のどこを横に払ってもSNSが切り替わるか、縦に送る・写真の列を送る・時間のバーを動かす・左端から戻る動きのじゃまをしないかを、指と同じ触り方で見る(にせのサイトだけ)。触り方は finger/Finger.swift の Sweep
# sweep.sh sheet : 下からせり上がる窓の一番下の行と、長押しで出るメニューを、指で押せるかを見る(同じ Sweep の testSheet)
CASE=testSweep; MIN=20; [ "${1:-}" != sheet ] || { CASE=testSheet; MIN=15; }
SPA=1; SWEEP=1; source "$(dirname "$0")/setup.sh"; F="$H/finger"; mkdir -p "$O/sweep"
echo "== 触る道具を用意する"
python3 "$F/make.py" "$W/finger"
xcodebuild build-for-testing -project "$W/finger/Finger.xcodeproj" -scheme Finger -destination "id=$U" -derivedDataPath "$W/fd" > "$O/finger-build.log" 2>&1 || { grep -E "error:" "$O/finger-build.log" | sort -u | head -20; tail -15 "$O/finger-build.log"; exit 1; }
warm -ready
echo "== 触る"; touch "$O/sweep.txt"
# 払っている途中で指を止めているあいだ(HOLD)に、写真を撮る
( n=0; tail -n +1 -F "$O/sweep.txt" 2>/dev/null | while IFS= read -r l; do case "$l" in *HOLD*) n=$((n + 1)); for k in 1 2 3; do sleep 1; xcrun simctl io "$U" screenshot --type=jpeg "$O/sweep/hold-$n-$k.jpg" >/dev/null 2>&1; done;; esac; done ) & EYE=$!
for n in 1 2 3; do rm -rf "$W/sweep.xcresult"; TEST_RUNNER_OUT="$O/sweep.txt" TEST_RUNNER_READY="$D/sync.txt" TEST_RUNNER_SHOTS="$O/sweep" perl -e 'alarm 1500; exec @ARGV' xcodebuild test-without-building -project "$W/finger/Finger.xcodeproj" -scheme Finger -destination "id=$U" -derivedDataPath "$W/fd" -only-testing:Finger/Sweep/$CASE -resultBundlePath "$W/sweep.xcresult" > "$O/sweep-run.log" 2>&1; echo "触り終わり $?"; grep -qE "failed to initialize for UI testing|Unable to find a device" "$O/sweep-run.log" || break; echo "触る道具が始まらなかったので、もう一度"; tail -12 "$O/sweep-run.log"; xcrun simctl list devices booted; sleep 15; done
kill $EYE 2>/dev/null; pkill -f "tail -n +1 -F" 2>/dev/null; for f in trail touch; do cp "$D/$f.txt" "$O/$f.txt" 2>/dev/null; done; echo "== 足あと"; cat "$O/trail.txt"; echo; echo "== 結果"; cat "$O/sweep.txt"
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i checker && { cp ~/Library/Logs/DiagnosticReports/*hecker* "$O/"; echo "NG アプリが落ちました"; exit 1; }
[ "$(grep -c ' OK ' "$O/sweep.txt")" -gt $MIN ] && ! grep -q ' NG ' "$O/sweep.txt" && grep -q ' END$' "$O/sweep.txt"
