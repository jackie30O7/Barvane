#!/bin/bash
# 編譯 Barvane.app
#   bash build.sh            → 產生 build/Barvane.app
#   bash build.sh --release  → 另外做出 build/Barvane.dmg（給大家下載安裝）和 Barvane.zip（App 內更新用）
#   bash build.sh --install  → 編好後安裝到專案旁邊（BARVANE_INSTALL_DIR 可指定）並重新啟動
# 需要 macOS 27 和 Xcode 命令列工具（xcode-select --install）。
set -euo pipefail
cd "$(dirname "$0")"
APP="build/Barvane.app"
DEST_DIR="${BARVANE_INSTALL_DIR:-$(cd .. && pwd)}"
DEST="$DEST_DIR/Barvane.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

swift build -c release --product Barvane -Xlinker -exported_symbol -Xlinker __mh_execute_header
BIN="$(swift build -c release --show-bin-path)/Barvane"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Barvane"
strip -rSTx "$APP/Contents/MacOS/Barvane"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns LICENSE THIRD_PARTY_NOTICES.md CHANGELOG.md "$APP/Contents/Resources/"
cp -R Resources/*.lproj "$APP/Contents/Resources/"

# 固定用同一張憑證簽章，重新編譯後輔助使用權限才不會失效；沒有就用臨時簽章
IDENTITY="${BARVANE_SIGN_IDENTITY:-Local Code Signing}"
security find-certificate -c "$IDENTITY" >/dev/null 2>&1 || IDENTITY="-"
codesign --force --options runtime --timestamp=none -s "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
# 只讓系統認得安裝好的那一份，否則 Barvane 會判定有兩份而停止隱藏
"$LSREGISTER" -u "$APP" >/dev/null 2>&1 || true
echo "完成：${APP}（簽章：${IDENTITY}）"

if [[ "${1:-}" == "--release" ]]; then
  # 磁碟映像檔：App 加上「應用程式」的捷徑，拖一下就裝好
  VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
  DMG="build/Barvane.dmg"
  STAGE="$(mktemp -d)"
  trap 'rm -rf "$STAGE"' EXIT
  ditto --norsrc --noextattr --noqtn "$APP" "$STAGE/Barvane.app"
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -quiet -volname "Barvane $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
  codesign --force --timestamp=none -s "$IDENTITY" "$DMG"
  hdiutil verify -quiet "$DMG"
  # 給 App 內「安裝並重新啟動」用的壓縮檔
  rm -f build/Barvane.zip
  ditto -c -k --norsrc --noextattr --noqtn --keepParent "$APP" build/Barvane.zip
  echo "發佈用：${DMG}、build/Barvane.zip"
fi

[[ "${1:-}" == "--install" ]] || exit 0
if [[ -e "$DEST" && "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$DEST/Contents/Info.plist" 2>/dev/null)" != "app.barvane" ]]; then
  echo "$DEST 不是 Barvane，停止安裝" >&2; exit 1
fi
# SIGTERM 會讓 Barvane 正常結束，先把圖示還原
pkill -x Barvane 2>/dev/null || true
for _ in {1..50}; do pgrep -x Barvane >/dev/null || break; sleep 0.1; done
if pgrep -x Barvane >/dev/null; then echo "Barvane 還在執行，請先結束它" >&2; exit 1; fi
STAGE="$DEST.new.$$"
ditto "$APP" "$STAGE"
rm -rf "$DEST"
mv "$STAGE" "$DEST"
"$LSREGISTER" -f "$DEST"
# 系統忙碌時，剛換好的 App 偶爾打不開：確認真的在執行，沒有就再試
for _ in {1..6}; do
  open "$DEST" || true
  sleep 1.5
  pgrep -xq Barvane && break
done
pgrep -xq Barvane || { echo "已安裝，但沒有成功打開：$DEST" >&2; exit 1; }
echo "已安裝並啟動：$DEST"
