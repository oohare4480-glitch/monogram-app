#!/bin/bash
# iPadの模擬機で、縦と横の画面を、指と同じ触り方で動かして写真に撮る(にせのサイトだけ)。並び方だけを見るなら tour.sh。触り方は finger/Finger.swift の Pad
PAD=1; SPA=1; source "$(dirname "$0")/setup.sh"; F="$H/finger"; mkdir -p "$O/pad"
echo "== 触る道具を用意する"
python3 "$F/make.py" "$W/finger"
xcodebuild build-for-testing -project "$W/finger/Finger.xcodeproj" -scheme Finger -destination "id=$U" -derivedDataPath "$W/fd" > "$O/finger-build.log" 2>&1 || { grep -E "error:" "$O/finger-build.log" | sort -u | head -20; tail -15 "$O/finger-build.log"; exit 1; }
run() {   # 試験の名前 長くても何秒か
  warm -ready -stall   # -stall: 画面が止まったとき、何をしていたか。最初の1回の指だけ効かないことがある(試験 #146・#186)ので、そのわけを知るため
  for n in 1 2 3; do rm -rf "$W/$1.xcresult"; TEST_RUNNER_OUT="$O/$1.txt" TEST_RUNNER_READY="$D/sync.txt" TEST_RUNNER_SHOTS="$O/pad" perl -e 'alarm shift; exec @ARGV' "$2" xcodebuild test-without-building -project "$W/finger/Finger.xcodeproj" -scheme Finger -destination "id=$U" -derivedDataPath "$W/fd" -only-testing:"Finger/Pad/$1" -resultBundlePath "$W/$1.xcresult" > "$O/$1.log" 2>&1; echo "$1 終わり $?"; grep -qE "failed to initialize for UI testing|Unable to find a device" "$O/$1.log" || break; echo "触る道具が始まらなかったので、もう一度"; tail -12 "$O/$1.log"; xcrun simctl list devices booted; sleep 15; done
  cat "$O/$1.txt"; cp "$D/touch.txt" "$O/touch-$1.txt" 2>/dev/null; cp "$D/trail.txt" "$O/trail-$1.txt" 2>/dev/null; cp "$D/stall.txt" "$O/stall.txt" 2>/dev/null; cat "$O/trail-$1.txt"; echo
}
echo "== 起動して最初に触る"; run testFirst 1100
for k in 0 1 2 3 4 5; do cmp -s "$O"/pad/*first${k}a.jpg "$O"/pad/*first${k}b.jpg && echo "NG 起動して最初の1回、送っても動かない ${k}"; done
[ "$1" = first ] && { grep -q ' END$' "$O/testFirst.txt"; exit; }
echo "== 触る"; run testFake 1000
# 途中から、どのページの通信も届かなくなったことがある(試験 #130)。止まったのが試験用のサーバーなのか、模擬機の側なのかを見分ける
echo "-- 試験用のサーバーの返事: $(curl -s -o /dev/null -w '%{http_code} %{time_total}秒' --max-time 10 --cacert "$W/ca.pem" https://m.youtube.com/) つながっている数 $(sudo lsof -nP -iTCP:443 2>/dev/null | wc -l) 最後の要求 $(tail -1 "$O/server.log")"; date +%s
perl -e 'alarm 100; exec @ARGV' xcrun simctl spawn "$U" log show --last 6m --style compact --predicate 'subsystem == "com.apple.WebKit" AND (messageType >= 16 OR category == "Process" OR category == "ProcessSuspension")' 2>/dev/null | tail -c 2500000 > "$O/webkit.log"
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i checker && { cp ~/Library/Logs/DiagnosticReports/*hecker* "$O/"; echo "NG アプリが落ちました"; exit 1; }
echo "写真 $(ls "$O/pad" | wc -l)枚"; grep -q ' END$' "$O/testFake.txt"
