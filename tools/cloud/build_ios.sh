#!/bin/bash
# iPhoneアプリを GitHub の Mac で作る。Windows では動かない。
#   build_ios.sh build  … 署名なしで作れるかだけ試す(Apple の鍵は要らない)
#   build_ios.sh upload … 上に加えて、署名して中身を確かめ、App Store Connect(TestFlight)に上げる
# 作り方は「アルゴリズムチェッカー」の iPhone 版で通ったものに合わせた。
# upload のときに要る環境変数: ASC_KEY_ID / ASC_ISSUER_ID / ASC_KEY_PATH(.p8 の場所)
set -euo pipefail

MODE="${1:-build}"
case "$MODE" in build|upload) ;; *) echo "使い方: build_ios.sh build|upload"; exit 2;; esac
cd "$(dirname "$0")/../.."
WORK="$PWD/build/ios"; LOGS="$WORK/logs"
BUNDLE_ID="com.yoshihama.checkerapp"   # 変えない(変えると別のアプリになり、ログインや設定が消える)
TEAM_ID="42U2S5J3MT"
BUILD_NUMBER=$(( ${GITHUB_RUN_NUMBER:-0} + 100 ))   # 上げるたびに大きくなる番号
rm -rf "$WORK"; mkdir -p "$LOGS"

echo "== 1. 部品を作る"
python3 tools/build_ext.py
for f in App/pre.js App/sites.js App/ext/*.js; do node --check "$f"; done

echo "== 2. 作る(まだ署名しない)"
# ここで署名すると、毎回まっさらな GitHub の Mac では、開発用の証明書が毎回増えてしまう。署名は 3. でする
xcodebuild -version | tee "$LOGS/xcode-version.txt"
ARCHIVE="$WORK/App.xcarchive"
# 作れるか試すときだけ: 型の計算に1.5秒より長くかかった式を知らせ、90秒を超えたら、その場所を出して止める(ふつうは10分も黙って考え続け、どの式なのかも分からない)
SLOW=(); [ "$MODE" = upload ] || SLOW=('OTHER_SWIFT_FLAGS=$(inherited) -Xfrontend -warn-long-expression-type-checking=1500 -Xfrontend -solver-expression-time-threshold=90')
if ! xcodebuild archive -project Checker.xcodeproj -scheme Checker -configuration Release \
    -destination "generic/platform=iOS" -archivePath "$ARCHIVE" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" DEVELOPMENT_TEAM="$TEAM_ID" \
    INFOPLIST_KEY_ITSAppUsesNonExemptEncryption=NO ${SLOW[@]+"${SLOW[@]}"} \
    CODE_SIGNING_ALLOWED=NO > "$LOGS/archive.log" 2>&1; then
  grep -E "error:" "$LOGS/archive.log" | sort -u | head -40 || true
  tail -40 "$LOGS/archive.log"
  echo "作れませんでした(logs/archive.log)"; exit 1
fi
grep -oE "App/[A-Za-z]+\.swift:[0-9]+:[0-9]+: warning: expression took [0-9]+ms" "$LOGS/archive.log" | sort -u | head -20 || true
APP="$ARCHIVE/Products/Applications/Checker.app"
[ -d "$APP" ] || { echo "アプリができていません"; exit 1; }
for K in CFBundleIdentifier CFBundleDisplayName CFBundleShortVersionString CFBundleVersion MinimumOSVersion ITSAppUsesNonExemptEncryption; do
  printf '%s = %s\n' "$K" "$(/usr/libexec/PlistBuddy -c "Print :$K" "$APP/Info.plist" 2>/dev/null || echo '(なし)')"
done | tee "$LOGS/info.txt"
# iPhone(1)とiPad(2)の両方で使えるか。iPadは縦と横の4つの向き、iPhoneは縦だけ
for K in UIDeviceFamily UISupportedInterfaceOrientations "UISupportedInterfaceOrientations~ipad"; do printf '%s = %s\n' "$K" "$(/usr/libexec/PlistBuddy -c "Print :$K" "$APP/Info.plist" 2>/dev/null | tr -s ' \n' ' ')"; done | tee -a "$LOGS/info.txt"
grep -q '^UIDeviceFamily = .*1.*2' "$LOGS/info.txt" || { echo "iPadで使える作りになっていません"; exit 1; }
grep -qx "CFBundleIdentifier = $BUNDLE_ID" "$LOGS/info.txt" || { echo "アプリのIDが $BUNDLE_ID ではありません"; exit 1; }
for f in pre.js sites.js ext/manifest.json ext/lexicon_words.js ext/rules/ads.json Assets.car; do
  [ -s "$APP/$f" ] || { echo "アプリの中に $f がありません"; exit 1; }
done
echo "作れました(ビルド番号 ${BUILD_NUMBER})"
[ "$MODE" = upload ] || exit 0

echo "== 3. 署名する(Apple のクラウドにある配布用の証明書)"
: "${ASC_KEY_ID:?ASC_KEY_ID がありません}" "${ASC_ISSUER_ID:?ASC_ISSUER_ID がありません}" "${ASC_KEY_PATH:?ASC_KEY_PATH がありません}"
[ "$(wc -c < "$ASC_KEY_PATH")" -gt 100 ] || { echo "API キーが空です(GitHub の Secrets の ASC_KEY_P8)"; exit 1; }
export_archive() {   # $1 = export(手元に .ipa を作る) か upload(そのまま上げる)
  cat > "$WORK/$1.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>$1</string>
<key>teamID</key><string>$TEAM_ID</string>
<key>signingStyle</key><string>automatic</string>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
  if ! xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$WORK/$1.plist" -exportPath "$WORK/$1" \
      -allowProvisioningUpdates -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" \
      -authenticationKeyIssuerID "$ASC_ISSUER_ID" > "$LOGS/$1.log" 2>&1; then
    tail -100 "$LOGS/$1.log"
    grep -oE "/[^ ]+\.xcdistributionlogs" "$LOGS/$1.log" | sort -u | while IFS= read -r D; do if [ -d "$D" ]; then cp -R "$D" "$LOGS/"; fi; done
    return 1
  fi
  tail -5 "$LOGS/$1.log"
}
export_archive export || { echo "署名できませんでした(logs/export.log)"; exit 1; }
IPA=$(find "$WORK/export" -maxdepth 1 -name "*.ipa" -print -quit)
[ -n "$IPA" ] || { echo ".ipa ができていません"; exit 1; }
mkdir -p "$WORK/ipa"; ditto -x -k "$IPA" "$WORK/ipa"
SIGNED="$WORK/ipa/Payload/Checker.app"
codesign --verify --strict "$SIGNED"
codesign -d --entitlements - --xml "$SIGNED" > "$LOGS/entitlements.plist" 2>/dev/null
GOT=$(plutil -extract application-identifier raw -o - "$LOGS/entitlements.plist" 2>/dev/null || echo "(なし)")
DEV=$(plutil -extract get-task-allow raw -o - "$LOGS/entitlements.plist" 2>/dev/null || echo "(なし)")
echo "application-identifier=$GOT get-task-allow=$DEV" | tee "$LOGS/check.txt"
[ "$GOT" = "$TEAM_ID.$BUNDLE_ID" ] && [ "$DEV" != true ] || { echo "署名の中身がおかしいので、上げずに止めます"; exit 1; }

echo "== 4. App Store Connect に上げる"
# Apple の側の都合で、たまに断られる(2026-12-29の #239 は「資格の期限切れ」。直前の署名は、同じ鍵で通っていた)。少し待って、3回まで送る
for n in 1 2 3; do
  export_archive upload && break
  [ "$n" = 3 ] && { echo "上げられませんでした(logs/upload.log)"; exit 1; }
  echo "断られたので、30秒待ってもう一度送ります(${n}回目)"; sleep 30
done
echo "上げました。TestFlight に出るまで、数分から数十分かかります"
