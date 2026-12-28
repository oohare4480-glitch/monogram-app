#!/bin/bash
# iPadの模擬機で、縦と横の画面を、指と同じ触り方で開いて写真に撮る。前半はにせのサイト、後半は本物のYouTubeとX(ログインなし。インスタへの道は、ふさいだまま)。触り方は finger/Finger.swift の Pad
PAD=1; source "$(dirname "$0")/setup.sh"; F="$H/finger"; mkdir -p "$O/pad"
echo "== 触る道具を用意する"
python3 "$F/make.py" "$W/finger"
xcodebuild build-for-testing -project "$W/finger/Finger.xcodeproj" -scheme Finger -destination "id=$U" -derivedDataPath "$W/fd" > "$O/finger-build.log" 2>&1 || { grep -E "error:" "$O/finger-build.log" | sort -u | head -20; tail -15 "$O/finger-build.log"; exit 1; }
run() {   # 試験の名前 長くても何秒か
  D=$(xcrun simctl get_app_container "$U" $B data)/Documents; rm -f "$D/sync.txt"
  for n in 1 2 3; do rm -rf "$W/$1.xcresult"; TEST_RUNNER_OUT="$O/$1.txt" TEST_RUNNER_READY="$D/sync.txt" TEST_RUNNER_DOCS="$D" TEST_RUNNER_SHOTS="$O/pad" TEST_RUNNER_JS="$PWD/tools/dev/pad.js" perl -e 'alarm shift; exec @ARGV' "$2" xcodebuild test-without-building -project "$W/finger/Finger.xcodeproj" -scheme Finger -destination "id=$U" -derivedDataPath "$W/fd" -only-testing:"Finger/Pad/$1" -resultBundlePath "$W/$1.xcresult" > "$O/$1.log" 2>&1; echo "$1 終わり $?"; grep -q "failed to initialize for UI testing" "$O/$1.log" || break; echo "触る道具が始まらなかったので、もう一度"; done
  cat "$O/$1.txt"; cp "$D/trail.txt" "$O/trail-$1.txt" 2>/dev/null; cat "$O/trail-$1.txt"; echo
}
echo "== にせのサイト"; run testFake 700; for f in "$O"/pad/*.jpg; do mv "$f" "$O/pad/fake-$(basename "$f")"; done
echo "== 本物のYouTubeとX"   # にせのサイトへの向きだけを外す。インスタは、つながらない所へ向けたままにする
sudo sed -i '' '/m\.youtube\.com/d' /etc/hosts; printf '127.0.0.1 %s\n' "www.instagram.com instagram.com i.instagram.com" | sudo tee -a /etc/hosts >/dev/null; sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder || true
xcrun simctl terminate "$U" $B; xcrun simctl uninstall "$U" $B; xcrun simctl install "$U" "$W/dd/Build/Products/Debug-iphonesimulator/Checker.app"; run testReal 700
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i checker && { cp ~/Library/Logs/DiagnosticReports/*hecker* "$O/"; echo "NG アプリが落ちました"; exit 1; }
echo "写真 $(ls "$O/pad" | wc -l)枚"; grep -q ' END$' "$O/testFake.txt" && grep -q ' END$' "$O/testReal.txt"
