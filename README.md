# MyToys

**Mac 版的 PowerToys**：把 Windows 上順手的小工具和使用習慣帶到 macOS。一個常駐在選單列的 App，所有功能都可以個別開關、自訂快捷鍵。

*A PowerToys-style utility suite for macOS — clipboard history, always-on-top, screen OCR, color picker, batch rename, image resizer, keep-awake, and more. UI is in Traditional Chinese.*

<p align="center"><img src="Resources/AppIcon.png" width="128" alt="MyToys icon"></p>

## 功能

| 功能 | 預設快捷鍵 | 說明 |
|---|---|---|
| 快捷鍵一覽 | `⌃⌘/` | 列出 MyToys、目前 App 選單裡、以及 macOS 內建的所有快捷鍵，可以搜尋 |
| 剪貼簿歷史 | `⇧⌘V` | 像 Windows 的 Win+V：最近 25 筆，選了直接貼上；釘選、`⇧⏎` 貼上純文字 |
| 視窗置頂 | `⌃⌘T` | 把目前視窗釘在最上層（Always On Top），再按一次取消 |
| 文字擷取 | `⇧⌘2` | 凍結整個畫面並辨識所有文字，用游標選好再按 `⌘C` 複製 |
| 取色器 | `⌃⌘C` | 放大鏡取色，HEX／RGB／HSL／HSB／CMYK，相近色與最近 20 筆紀錄 |
| 批次重新命名 | `⌃⌘R` | Finder 右鍵也可以。搜尋取代、正規表示式、編號、建立日期 |
| 圖片縮放 | `⌃⌘I` | Finder 右鍵也可以。預設尺寸、填滿／符合／延展、保留 EXIF 方向 |
| 保持清醒 | 選單列 ☕️ | 無限期／計時／直到指定時間；接上外接螢幕或電源時自動開啟；蓋上螢幕也不休眠 |
| 綠色按鈕 | — | 第一下放大（保留選單列和 Dock），第二下才全螢幕；`⌥` + 點擊還原。影片播放器和 Finder 空白鍵預覽按一下直接全螢幕 |
| 並排視窗一起調整 | — | 兩個視窗並排時，拖曳中間的邊界，兩邊一起縮放 |
| 滑鼠滾輪反向 | — | 觸控板維持自然捲動，外接滑鼠滾輪改回 Windows 方向（含 `⇧` 左右捲動） |
| Chrome 按叉叉 = ⌘Q | — | 關 Chrome 最後一個視窗時直接結束 Chrome，下次開啟分頁會回來。安裝成 App 的網頁（YouTube 等）開著時改成隱藏 Chrome，讓它們繼續跑 |
| 中/英鍵零延遲 | — | 按一下中/英鍵（Caps Lock）立刻切換輸入法；`⇧` + 中/英 = 大寫鎖定 |
| 注音半形修正 | — | 注音輸入法下，`Shift` + 英文、數字鍵盤一律輸出半形；可選擇在中文和英文之間自動加空格 |
| Finder 剪下 | `⌘X` → `⌘V` | 在 Finder 裡剪下、貼上＝移動檔案 |

所有功能都在本機執行，不連網、不收集任何資料。

## 系統需求

- macOS 14 以上（在 macOS 26 Tahoe 上開發與使用）
- Xcode Command Line Tools（安裝時如果沒有，會自動跳出安裝視窗）

## 安裝

```bash
git clone https://github.com/curt-ko/MyToys.git
cd MyToys
./install.sh
```

安裝程式會在你的 Mac 上編譯，裝到 `~/Applications/MyToys.app`，並設定登入時自動啟動（可以在設定裡關掉）。

裝好之後，到 **系統設定 › 隱私權與安全性** 打開兩個權限：

- **覆蓋系統與App防護**（macOS 27.3 之前叫「輔助使用」）：剪貼簿自動貼上、Finder 剪下、視窗置頂、半形修正、讀取 App 快捷鍵、視窗功能、滑鼠滾輪反向、Chrome 按叉叉
- **螢幕與系統錄音**：視窗置頂、文字擷取
- **自動化**（第一次使用時會詢問）：批次重新命名需要控制 Finder

macOS 27.3 以後，開啟「覆蓋系統與App防護」的步驟：

1. 選「覆蓋系統防護」。不要選「選擇App」，那樣只會開放部分 App，功能會不完整。
2. 每個項目都按「好」，全部按完，下面的按鈕才能按。
3. 按「允許覆蓋系統與App防護」，再輸入 Mac 密碼。

> 因為是在本機重新編譯（沒有 Apple 開發者簽章），每次更新後都要重新打開這兩個權限。
> 不想每次重開的話，先執行一次 `./setup-signing.sh` 建立本機憑證，再執行 `./install.sh`：這次還要再開一次權限，之後更新就會保留。安裝時系統問要不要讓 codesign 使用鑰匙，輸入 Mac 密碼後按「允許」。

更新：`git pull` 之後再執行一次 `./install.sh`。

## 移除

```bash
./install.sh uninstall
```

會一併還原中/英鍵、輸入法快捷鍵和「蓋上螢幕也不休眠」的設定。

## 實作說明

- 單一 Swift App（AppKit），沒有第三方套件。`Sources/` 裡的檔案在安裝時依序合成一個 `main.swift` 編譯。
- **視窗置頂**：macOS 不允許 App 改變其他 App 視窗的層級，所以用 ScreenCaptureKit 即時擷取該視窗，畫在最上層的浮動視窗裡；原視窗在最前面時只顯示外框。
- **中/英鍵零延遲**：用 `hidutil` 把 Caps Lock 對應成 F18，再把 F18 設成系統的「選取輸入選單中的下一個輸入方式」，繞過 macOS 的防誤觸延遲。
- **蓋上螢幕也不休眠**：使用 `pmset disablesleep`。第一次開啟需要管理員密碼，同時在 `/etc/sudoers.d/mytoys-pmset` 加上一條只允許這兩個指令免密碼的規則；移除 MyToys 時會一併刪除。
- 文字擷取使用 Apple Vision 框架，辨識完全在本機進行。

## 授權

[MIT](LICENSE)
