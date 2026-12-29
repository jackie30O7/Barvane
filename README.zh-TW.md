# Barvane

[English](README.md) | **繁體中文**

Barvane 是 macOS 27 的選單列圖示管理工具，把 App 和系統圖示分成三層：永久顯示在選單列、收進 Barvane 圖示下方的長條，或永久隱藏。

[運作方式（英文）](docs/HOW_IT_WORKS.md) | [更新紀錄](CHANGELOG.md#更新紀錄) | [問題回報](https://github.com/jackie30O7/Barvane/issues)

> 本專案使用 [Claude Code](https://claude.com/claude-code) 開發與維護，詳見 [AI_DISCLOSURE.md](AI_DISCLOSURE.md#ai-使用聲明)。

## 功能

- 在設定視窗中拖曳 App，決定它屬於哪一層
- 也能隱藏 macOS 自己的圖示，例如 Wi-Fi、電池、藍牙、聲音和 Spotlight
- 連接外接螢幕時，讓長條中的圖示顯示在選單列（可選）
- 使用電池電力、電量過低或指定的 App 打開時，自動顯示某個隱藏的圖示（可選）
- 從長條打開圖示的選單
- 打開長條後直接打字搜尋，按 Return 打開；也可以讓搜尋包含永久隱藏的圖示
- 按 ⌘1 到 ⌘9，打開長條中前九個圖示之一；按住 ⌘ 會顯示編號
- 選擇新安裝的 App 圖示要放在哪一層
- Barvane 圖示固定在控制中心旁邊，不會被 macOS 收起來
- 把目前的分層存成設定檔，手動切換，或在接上、拔掉螢幕或電源時，以及指定的 App 打開期間自動切換
- 選擇長條中的圖示大小，也可以顯示 App 名稱（可選）
- 「顯示所有圖示」30 秒後自動重新隱藏（可選）
- 滑鼠停在 Barvane 圖示上就打開長條（可選）
- 更換 Barvane 圖示的樣式，或使用自己的圖片
- 把所有設定輸出成檔案，或從檔案輸入
- 用 `barvane://` 網址，從「捷徑」、指令稿或啟動器控制 Barvane
- 可自訂全域快速鍵：打開長條，以及顯示或隱藏所有圖示
- 支援 20 種語言，跟隨 macOS 的語言設定

Barvane 不錄製螢幕。只有檢查和下載新版本時才會連線到 GitHub：按下「檢查更新…」時，或你打開「每天檢查一次」之後。「登入時打開」和「自動隱藏新的 App」預設關閉。

## 系統需求

- macOS 27.0 或以上
- 配備 Apple 晶片的 Mac

目前只在一台 Apple 晶片的 Mac 上測試過。

## 安裝

使用 [Homebrew](https://brew.sh)：

```bash
brew install --cask jackie30O7/tap/barvane
```

或不使用 Homebrew：

1. 從[最新版本](https://github.com/jackie30O7/Barvane/releases/latest)下載 `Barvane.dmg`。
2. 開啟磁碟映像檔，將 Barvane 拖曳到「應用程式」。

兩種方式都一樣：本程式使用自簽憑證且未經 Apple 公證，因此 macOS 會阻擋首次開啟。請先打開一次 Barvane，再到 **系統設定 > 隱私權與安全性**，按 **強制打開**。

Barvane 必須放在 `/Applications` 或其子檔案夾。更新時，右鍵點 Barvane 圖示，選「檢查更新…」就能安裝；新版本的簽章必須和你手上這一份相同才會安裝。也可以到[發佈頁面](https://github.com/jackie30O7/Barvane/releases)。

用 Homebrew 安裝的，執行 `brew uninstall --cask barvane` 即可移除，加上 `--zap` 會一併刪除設定。移除前，所有隱藏的圖示都會先恢復。

### 權限

第一次打開時，權限視窗會列出以下兩項並依序索取。之後可以從 Barvane 圖示的選單選「權限…」再次打開。

| 權限 | 用途 |
|---|---|
| 輔助使用 | 尋找選單列圖示並打開選單 |
| 取用 `group.com.apple.controlcenter.plist` | 切換「系統設定 › 選單列 › 在選單列中允許」的開關。檔案已經選好，按「允許」即可。 |

## 使用方式

- 點 Barvane 圖示，打開長條。
- 右鍵點圖示，選「設定⋯」，為 App 分層。
- 按住 Option 點圖示，顯示所有圖示或重新隱藏。
- 結束 Barvane，所有隱藏的圖示都會恢復。

### 網址指令

在「捷徑」App 使用「打開 URL」動作；在指令稿中使用 `open "barvane://show"`。

| 網址 | 作用 |
|---|---|
| `barvane://show` | 打開長條 |
| `barvane://toggle` | 打開或關閉長條 |
| `barvane://show-all` | 暫時顯示所有圖示 |
| `barvane://hide-again` | 重新隱藏圖示 |
| `barvane://settings` | 打開設定視窗 |
| `barvane://permissions`、`barvane://updates`、`barvane://about` | 打開對應的視窗 |
| `barvane://profile?name=Work` | 切換到名為「Work」的設定檔 |

## 已知限制

- 同一個 App 的多個圖示會一起隱藏。
- 時鐘和控制中心無法隱藏，macOS 沒有提供開關。
- 打開隱藏的系統圖示時，它會暫時出現在選單列，選單關閉後再隱藏。
- 使用 Apple 未公開的設定，macOS 更新後可能改變；屆時 Barvane 會停止隱藏圖示。
- 若當機，圖示會保持隱藏，直到重新打開 Barvane，或到「系統設定 › 選單列」手動打開。

## 從原始碼建置

需要 Xcode Command Line Tools。

```bash
git clone https://github.com/jackie30O7/Barvane.git
cd Barvane
BARVANE_INSTALL_DIR=/Applications bash build.sh --install
```

如果鑰匙圈裡有名為「Local Code Signing」的憑證，編譯腳本會用它簽章，否則使用臨時簽章。使用臨時簽章時，重新編譯後 macOS 可能會再次要求權限。

```bash
swift run BarvaneTests      # 執行測試
scripts/check-strings.sh    # 檢查翻譯是否完整
```

## 授權

以 [MIT 授權](LICENSE)釋出，不提供任何保證。Barvane 以 stepn1k 的 [CapyBar](https://github.com/stepn1k/CapyBar) 為基礎，詳見 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

Barvane 與 Apple Inc. 及 Anthropic 無關。macOS 是 Apple Inc. 的商標。
