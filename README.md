# Barvane

macOS 27 選單列圖示管理工具。把圖示分成三層：永久顯示、收進 Barvane 長條、永久隱藏。

## 功能

- 在設定視窗中拖曳 App，決定它屬於哪一層。右鍵點 Barvane 圖示，選「設定⋯」即可打開。
- 點 Barvane 圖示，下方會出現長條，列出第二層的 App。按一下圖示就打開它的選單。
- 打開長條後直接打字搜尋，按 Return 打開。
- Barvane 圖示固定在控制中心旁邊，不會被 macOS 的「«」收起來。
- 可自訂全域快速鍵（預設沒有設定）。
- 拖曳調整長條中的順序。
- 介面支援繁體中文與英文。

Barvane 不連網、不錄製螢幕。登入時打開、自動隱藏新的 App 預設都是關閉的。

## 系統需求與權限

- macOS 27.0 或以上。
- 輔助使用：尋找圖示並打開選單。
- 一個系統檔案（`group.com.apple.controlcenter.plist`）：切換「系統設定 › 選單列 › 在選單列中允許」的開關。

第一次打開時，Barvane 會自動索取這兩項權限。系統檔案已經選好，只要按「允許」。

App 必須放在 `/Applications` 或其子檔案夾中。

## 編譯

```bash
bash build.sh --install       # 編譯、安裝並啟動
swift run BarvaneTests        # 測試
scripts/check-strings.sh      # 檢查翻譯是否完整
```

## 已知限制

- 同一個 App 的多個圖示會一起隱藏。
- 使用 Apple 未公開的設定格式，macOS 更新後可能失效；格式不符時 Barvane 會停止隱藏。
- 正常結束時會還原所有圖示。若當機，圖示會保持隱藏，直到重新打開 Barvane，或到「系統設定 › 選單列」手動打開。

運作方式見 [docs/HOW_IT_WORKS.md](docs/HOW_IT_WORKS.md)。

## 授權

MIT。以 [CapyBar](https://github.com/stepn1k/CapyBar) 為基礎，見 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
