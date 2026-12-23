#!/bin/bash
# 發佈新版到 GitHub Releases：bash release.sh "英文說明" "繁體中文說明"
# 請在有「Local Code Signing」憑證的 Mac 上執行：簽章不變，使用者更新後才不用重新給權限。
set -euo pipefail
cd "$(dirname "$0")"
fail() { echo "$1" >&2; exit 1; }
[[ $# -eq 2 ]] || fail '用法：bash release.sh "英文說明" "繁體中文說明"'
security find-certificate -c "Local Code Signing" >/dev/null 2>&1 || fail "找不到憑證 Local Code Signing"
[[ -z "$(git status --porcelain)" ]] || fail "還有沒提交的修改"
git fetch -q origin
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || fail "本機和 GitHub 的 main 不一致，請先推送"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
swift run BarvaneTests
bash scripts/check-strings.sh
bash build.sh --release
# 標籤指向剛編譯的這個 commit
gh release create "v$VERSION" --target "$(git rev-parse HEAD)" build/Barvane.dmg build/Barvane.zip \
  --title "Barvane $VERSION" --notes "$1"$'\n\n---\n\n'"$2"
