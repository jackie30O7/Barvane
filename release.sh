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
# Homebrew 套件庫（github.com/jackie30O7/homebrew-tap）放在專案旁邊，和其他 App 共用
TAP="$(cd .. && pwd)/homebrew-tap"
CASK="$TAP/Casks/barvane.rb"
[[ -f "$CASK" ]] || fail "找不到 $CASK"
[[ -z "$(git -C "$TAP" status --porcelain)" ]] || fail "homebrew-tap 還有沒提交的修改"
git -C "$TAP" pull -q --ff-only
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
swift run BarvaneTests
bash scripts/check-strings.sh
bash build.sh --release
# 標籤指向剛編譯的這個 commit
gh release create "v$VERSION" --target "$(git rev-parse HEAD)" build/Barvane.dmg build/Barvane.zip \
  --title "Barvane $VERSION" --notes "$1"$'\n\n---\n\n'"$2"

# 發佈之後再更新 Homebrew，檢查碼才會和下載的檔案一致
SHA="$(shasum -a 256 build/Barvane.dmg | cut -d' ' -f1)"
sed -i '' -E "s/^  version \".*\"/  version \"$VERSION\"/; s/^  sha256 \".*\"/  sha256 \"$SHA\"/" "$CASK"
git -C "$TAP" commit -qm "Update Barvane to $VERSION" -- Casks/barvane.rb
git -C "$TAP" push -q
echo "Homebrew 已更新到 $VERSION"
