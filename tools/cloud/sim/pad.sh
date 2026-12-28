#!/bin/bash
# iPadの模擬機で、縦と横の画面を、指と同じ触り方で動かして写真に撮る(にせのサイトだけ)。並び方だけを見るなら tour.sh。触り方は finger/Finger.swift の Pad
PAD=1; source "$(dirname "$0")/setup.sh"; F="$H/finger"; mkdir -p "$O/pad"
echo "== 触る道具を用意する"
python3 "$F/make.py" "$W/finger"
xcodebuild build-for-testing -project "$W/finger/Finger.xcodeproj" -scheme Finger -destination "id=$U" -derivedDataPath "$W/fd" > "$O/finger-build.log" 2>&1 || { grep -E "error:" "$O/finger-build.log" | sort -u | head -20; tail -15 "$O/finger-build.log"; exit 1; }
run() {   # 試験の名前 長くても何秒か
  D=$(xcrun simctl get_app_container "$U" $B data)/Documents; rm -f "$D/sync.txt"
  for n in 1 2 3; do rm -rf "$W/$1.xcresult"; TEST_RUNNER_OUT="$O/$1.txt" TEST_RUNNER_READY="$D/sync.txt" TEST_RUNNER_SHOTS="$O/pad" perl -e 'alarm shift; exec @ARGV' "$2" xcodebuild test-without-building -project "$W/finger/Finger.xcodeproj" -scheme Finger -destination "id=$U" -derivedDataPath "$W/fd" -only-testing:"Finger/Pad/$1" -resultBundlePath "$W/$1.xcresult" > "$O/$1.log" 2>&1; echo "$1 終わり $?"; grep -q "failed to initialize for UI testing" "$O/$1.log" || break; echo "触る道具が始まらなかったので、もう一度"; done
  cat "$O/$1.txt"; cp "$D/trail.txt" "$O/trail-$1.txt" 2>/dev/null; cat "$O/trail-$1.txt"; echo
}
echo "== 触る"; run testFake 1000
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i checker && { cp ~/Library/Logs/DiagnosticReports/*hecker* "$O/"; echo "NG アプリが落ちました"; exit 1; }
echo "写真 $(ls "$O/pad" | wc -l)枚"; grep -q ' END$' "$O/testFake.txt"
