# Changelog

*[繁體中文版在下方](#更新紀錄)*

## 1.5.0

- A profile can be in use while an app is open; the groups from before come back when the app quits
- Rename profiles
- Hold ⌘ in the bar to see the numbers that open the first nine icons
- Searching finds Chinese, Japanese, Russian and other names by their sound in Latin letters
- Choose the size of the icons in the bar
- Optional: the bar starts with the icons you open most
- Option-click the Barvane icon to show all icons, or hide them again
- Show a hidden icon, such as Battery, once 20% battery or less is left
- Optional second shortcut that shows all icons, or hides them again
- Icons that switch something on or off, such as KeepingYouAwake, are done sooner
- The bar opens sooner: what can wait is done after it shows
- The bar reads app names and icons once instead of twice with every opening, and keeps small copies to use less memory
- Fixed: after an icon's menu was closed by clicking the Barvane icon, the next click on it did nothing
- Fixed: Install and Relaunch could hang after installing. If that happens while updating from 1.4.0, force quit Barvane; the new version is already installed and opens by itself

## 1.4.0

- Profiles: save the current groups under a name and switch between them, by hand or automatically when a display or the power adapter is connected or removed
- Optional: show app names in the bar
- Press ⌘1 to ⌘9 in the bar to open one of the first nine icons
- Icons of new apps can go to any of the three groups
- Optional: searching also finds always hidden icons
- Optional: hide the icons again 30 seconds after Show All Icons
- Export and import all settings as a file
- `barvane://` links for Shortcuts, scripts and launchers
- Optional: open the bar by resting the pointer on the Barvane icon
- Choose another look for the Barvane icon, or use your own image
- Permissions window: every permission with its state and a button; the first launch walks through it by itself
- Updates window: check for a new version, see what it brings, install it with one click, and read the version history. Checking once a day is optional and off by default
- About window with the author, licences and projects whose code Barvane includes
- Less work in the background: apps starting and quitting cost about a tenth of before
- Icons that open only while shown, such as Proton VPN, open in about 0.4 s instead of 1.6 s from the second time on
- Icons that switch something on or off with a click, such as KeepingYouAwake, are no longer pressed twice

## 1.3.0

- macOS's own icons (Wi-Fi, Battery, Bluetooth, Sound, Focus, Spotlight and others) can be moved between the three groups
- Optional: show the bar's icons while an external display is connected
- Optional: show a hidden icon on battery power or while a chosen app is open

## 1.2.0

First public version.

- Localized in 20 languages, with right-to-left layout for Arabic, Hebrew and Persian
- Long titles and buttons are no longer cut off

## 1.1.3

- Three groups for app icons: always shown, Barvane's bar, always hidden
- Barvane's icon stays next to Control Center
- Permissions are requested automatically on first launch
- The "menu bar stopped updating" warning needs two checks in a row and clears by itself

---

# 更新紀錄

## 1.5.0

- 設定檔可以在指定的 App 打開期間使用，App 結束後換回原本的分層
- 設定檔可以重新命名
- 在長條中按住 ⌘，會顯示前九個圖示的編號
- 可以用拼音或羅馬字搜尋中文、日文、俄文等名稱
- 可以選擇長條中的圖示大小
- 可選：長條先顯示最常用的圖示
- 按住 Option 點 Barvane 圖示，顯示所有圖示或重新隱藏
- 電量剩 20% 以下時，自動顯示電池等隱藏的圖示
- 可另外設定一組快速鍵，用來顯示或重新隱藏所有圖示
- KeepingYouAwake 這類點一下就切換的圖示，會更快完成
- 長條更快打開：可以晚點做的工作，等長條出現後才做
- 打開長條時不再重複讀取 App 名稱和圖示，並只保留小尺寸圖示以節省記憶體
- 修正：點 Barvane 圖示關掉某個圖示的選單後，下一次點擊沒有反應
- 修正：「安裝並重新啟動」安裝後可能卡住。從 1.4.0 更新時如果遇到，請強制結束 Barvane，新版已經裝好，會自動打開

## 1.4.0

- 設定檔：把目前的分層存成一個名稱，手動切換，或在接上、拔掉螢幕或電源時自動切換
- 可選：在長條中顯示 App 名稱
- 在長條中按 ⌘1 到 ⌘9，打開前九個圖示之一
- 新 App 的圖示可以放到三層中的任何一層
- 可選：搜尋時也尋找永久隱藏的圖示
- 可選：「顯示所有圖示」30 秒後自動重新隱藏
- 把所有設定輸出成檔案，或從檔案輸入
- `barvane://` 網址，可從「捷徑」、指令稿和啟動器控制
- 可選：滑鼠停在 Barvane 圖示上就打開長條
- 更換 Barvane 圖示的樣式，或使用自己的圖片
- 權限精靈：列出每一項權限的狀態和按鈕，第一次打開時會自動帶著完成
- 版本更新視窗：檢查新版本、查看更新內容、一鍵安裝，也能看歷次版本；「每天檢查一次」是選用功能，預設關閉
- 關於視窗：作者、授權，以及 Barvane 使用了哪些專案的程式碼
- 減少背景工作：其他程式啟動和結束時的耗電約為原本的十分之一
- Proton VPN 這類必須先顯示才能打開的圖示，從第二次起約 0.4 秒就能打開，原本要 1.6 秒
- KeepingYouAwake 這類點一下就切換的圖示，不會再被按兩次

## 1.3.0

- macOS 自己的圖示（Wi-Fi、電池、藍牙、聲音、專注模式、Spotlight 等）也能分到三層
- 可選：連接外接螢幕時，顯示長條中的圖示
- 可選：使用電池電力或指定的 App 打開時，顯示某個隱藏的圖示

## 1.2.0

第一個公開版本。

- 支援 20 種語言，阿拉伯文、希伯來文和波斯文採由右至左排版
- 較長的標題和按鈕不再被截斷

## 1.1.3

- App 圖示分成三層：永久顯示、Barvane 長條、永久隱藏
- Barvane 圖示固定在控制中心旁邊
- 第一次打開時自動索取權限
- 「選單列卡住」要連續兩次確認才警告，恢復後自動撤掉
