#!/bin/bash
# MyToys：Mac 版的 PowerToys
#   安裝／更新：./install.sh
#   移除：      ./install.sh uninstall
# 會在你的 Mac 上用 Xcode Command Line Tools 編譯 Sources/ 裡的程式碼，
# 安裝到 ~/Applications/MyToys.app，並設定登入時自動啟動。
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"

APP_NAME="MyToys"
BUNDLE_ID="com.curt.mytoys"
APP_DIR="$HOME/Applications/$APP_NAME.app"
SUPPORT_DIR="$HOME/Library/Application Support/$APP_NAME"
AGENT="$HOME/Library/LaunchAgents/$BUNDLE_ID.plist"
UID_NUM="$(id -u)"

stop_running() {
  launchctl bootout "gui/$UID_NUM/$BUNDLE_ID" 2>/dev/null || true
  pkill -x "$APP_NAME" 2>/dev/null || true
  sleep 0.5
}

if [[ "$(uname)" != "Darwin" ]]; then
  echo "這個腳本只能在 macOS 上執行。"; exit 1
fi

if [[ "${1:-}" == "uninstall" ]]; then
  stop_running
  rm -f "$AGENT"
  rm -rf "$APP_DIR"
  tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1 || true
  tccutil reset ScreenCapture "$BUNDLE_ID" >/dev/null 2>&1 || true
  hidutil property --set '{"UserKeyMapping":[]}' >/dev/null 2>&1 || true
  # 「下一個輸入方式」還原成預設的 ⌃⌥Space
  defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 61 \
    '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>32</integer><integer>49</integer><integer>786432</integer></array><key>type</key><string>standard</string></dict></dict>'
  ACTIVATE="/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"
  [[ -x "$ACTIVATE" ]] && "$ACTIVATE" -u >/dev/null 2>&1 || true
  echo "   中/英鍵已還原成系統原本的行為。"
  # 「蓋上螢幕也不休眠」：先關掉，再移除免密碼規則
  if [[ -f /etc/sudoers.d/mytoys-pmset ]]; then
    sudo -n /usr/bin/pmset -a disablesleep 0 >/dev/null 2>&1 || true
    echo "   移除「蓋上螢幕也不休眠」的免密碼設定（需要輸入一次 Mac 密碼）："
    sudo rm -f /etc/sudoers.d/mytoys-pmset && echo "   已移除"
  fi
  tccutil reset AppleEvents "$BUNDLE_ID" >/dev/null 2>&1 || true
  echo "   剪貼簿釘選內容還留在：$SUPPORT_DIR（不要的話可以手動刪掉）"

  echo "✅ 已移除 $APP_NAME。"
  exit 0
fi

if ! xcode-select -p >/dev/null 2>&1; then
  echo "需要先安裝 Xcode Command Line Tools（Apple 官方編譯工具，約幾分鐘）。"
  xcode-select --install || true
  echo "裝好之後，再執行一次同樣的指令就可以了。"
  exit 1
fi

echo "▶ 準備檔案…"
stop_running
mkdir -p "$SUPPORT_DIR/src" "$APP_DIR/Contents/MacOS" "$HOME/Library/LaunchAgents"

# App 圖示
mkdir -p "$APP_DIR/Contents/Resources"
cp "$REPO/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"

# 把原始碼依序合成一個 main.swift 再編譯（App.swift 一定要放最後，裡面有程式進入點）
SOURCES=(Common Clipboard PinWindow Tools Rename CheatSheet InputFix ColorEditor TextExtractor ImageResizer Windows App)
: > "$SUPPORT_DIR/src/main.swift"
for f in "${SOURCES[@]}"; do
  cat "$REPO/Sources/$f.swift" >> "$SUPPORT_DIR/src/main.swift"
done

cat > "$APP_DIR/Contents/Info.plist" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>NSAppleEventsUsageDescription</key><string>批次重新命名需要讀取 Finder 裡選取的檔案。</string>
  <key>NSServices</key>
  <array>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>用 MyToys 批次重新命名</string></dict>
      <key>NSMessage</key><string>renameFiles</string>
      <key>NSPortName</key><string>MyToys</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendFileTypes</key><array><string>public.item</string></array>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>用 MyToys 調整圖片大小</string></dict>
      <key>NSMessage</key><string>resizeImages</string>
      <key>NSPortName</key><string>MyToys</string>
      <key>NSRequiredContext</key><dict/>
      <key>NSSendFileTypes</key><array><string>public.image</string></array>
    </dict>
  </array>
</dict></plist>
PLIST_EOF

# App 的簽章身分（系統用它認權限）
app_requirement() { codesign -d -r- "$APP_DIR" 2>/dev/null | sed -n 's/^#* *designated => //p' || true; }
OLD_REQ="$(app_requirement)"

echo "▶ 編譯中（約 30 秒）…"
swiftc -O -swift-version 5 -suppress-warnings \
  "$SUPPORT_DIR/src/main.swift" \
  -o "$APP_DIR/Contents/MacOS/$APP_NAME" \
  -framework AppKit -framework Carbon -framework ApplicationServices -framework IOKit \
  -framework ScreenCaptureKit -framework CoreMedia -framework CoreVideo -framework Vision -framework ImageIO -framework UniformTypeIdentifiers

# 有用 setup-signing.sh 建立過憑證就用它簽章（更新後權限不會失效），沒有就用臨時簽章
SIGN_ID="$(security find-identity -p codesigning 2>/dev/null | awk '/"MyToys Local Signing"/ && !n++ {print $2}' || true)"
[[ -n "$SIGN_ID" ]] && echo "▶ 簽章中（系統問要不要讓 codesign 使用鑰匙時，輸入 Mac 密碼後按「允許」）…"
if ! codesign --force --sign "${SIGN_ID:--}" --identifier "$BUNDLE_ID" "$APP_DIR" >/dev/null 2>&1; then
  echo "❌ 簽章失敗，沒有啟動 MyToys。請再執行一次，系統詢問時按「允許」。"; exit 1
fi
NEW_REQ="$(app_requirement)"

# 簽章身分變了，舊的授權就會失效，先清掉；用固定憑證更新時身分不變，授權保留
if [[ -z "$NEW_REQ" || "$NEW_REQ" == *cdhash* || "$NEW_REQ" != "$OLD_REQ" ]]; then
  tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1 || true
  tccutil reset ScreenCapture "$BUNDLE_ID" >/dev/null 2>&1 || true
else
  echo "   簽章跟上次一樣，權限不用重新打開"
fi

echo "▶ 設定中/英鍵（改成 F18 → 系統「選取輸入選單中的下一個輸入方式」）…"
defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 61 \
  '<dict><key>enabled</key><true/><key>value</key><dict><key>parameters</key><array><integer>65535</integer><integer>79</integer><integer>8388608</integer></array><key>type</key><string>standard</string></dict></dict>'
ACTIVATE="/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"
[[ -x "$ACTIVATE" ]] && "$ACTIVATE" -u >/dev/null 2>&1 || true

echo "▶ 設定開機自動啟動…"
# 沿用使用者在設定裡的選擇（預設開啟）
RUN_AT_LOAD="true"
if [[ "$(defaults read "$BUNDLE_ID" launchAtLogin 2>/dev/null)" == "0" ]]; then RUN_AT_LOAD="false"; fi
cat > "$AGENT" <<AGENT_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$BUNDLE_ID</string>
  <key>ProgramArguments</key><array><string>$APP_DIR/Contents/MacOS/$APP_NAME</string></array>
  <key>RunAtLoad</key><$RUN_AT_LOAD/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ProcessType</key><string>Interactive</string>
</dict></plist>
AGENT_EOF

launchctl bootstrap "gui/$UID_NUM" "$AGENT"
# 就算關掉了開機自動啟動，安裝完也馬上啟動這一次
launchctl kickstart "gui/$UID_NUM/$BUNDLE_ID" 2>/dev/null || true

# 刷新 App 圖示、讓 Finder 右鍵選單出現 MyToys 的項目
touch "$APP_DIR"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
[[ -x "$LSREGISTER" ]] && "$LSREGISTER" -f "$APP_DIR" >/dev/null 2>&1 || true
/System/Library/CoreServices/pbs -flush >/dev/null 2>&1 || true
/System/Library/CoreServices/pbs -update >/dev/null 2>&1 || true


cat <<'DONE'
✅ MyToys 已安裝並啟動！選單列會出現 MyToys（六角螺帽）和 ☕️（保持清醒）兩個圖示。

需要兩個權限（系統設定 › 隱私權與安全性）：
  · 覆蓋系統與App防護（macOS 27.3 之前叫「輔助使用」）→ 打開「MyToys」（剪貼簿自動貼上、Finder 剪下、視窗置頂、半形修正、讀取 App 快捷鍵）
    macOS 27.3 以後：選「覆蓋系統防護」（不要選「選擇App」，只開放部分 App 功能會不完整）
    → 每個項目都按「好」→ 按「允許覆蓋系統與App防護」→ 輸入 Mac 密碼
  · 螢幕與系統錄音 → 打開「MyToys」（視窗置頂、文字擷取）
  打開螢幕錄製後如果提示要重新啟動，執行：
    launchctl kickstart -k gui/$(id -u)/com.curt.mytoys

功能與預設快捷鍵（都可以在 選單列 MyToys › 設定 裡改或關掉）：
  ⌃⌘/  快捷鍵一覽      MyToys＋目前 App 選單＋macOS 內建，可搜尋
  ⇧⌘V  剪貼簿歷史      選了直接貼上；⇧⏎ 貼上純文字
  ⌃⌘T  視窗置頂        把目前視窗釘在最上層，再按一次取消
  ⇧⌘2  文字擷取        凍結畫面、辨識全部文字 → 游標選好再按 ⌘C 複製（空白處拖曳＝框選，⌘A 全選，Esc 取消）
  ⌃⌘C  取色器          放大鏡取色 → 複製色碼；MyToys 選單可看最近 20 筆
  ⌃⌘R  批次重新命名    Finder 選好檔案按右鍵 →「用 MyToys 批次重新命名」，或按 ⌃⌘R
  ⌃⌘I  圖片縮放        Finder 選好圖片按右鍵 →「用 MyToys 調整圖片大小」，或按 ⌃⌘I
  ☕️   保持清醒        無限期／計時／直到指定時間；可設定接上外接螢幕或電源時自動開啟
  綠色按鈕            第一下放大（保留 Dock），第二下全螢幕；⌥＋點 還原
  並排視窗            拖曳中間的邊界，兩個視窗一起調整大小
  滑鼠滾輪反向        觸控板維持自然捲動，外接滑鼠滾輪改回 Windows 方向
  Chrome 紅色叉叉      關最後一個視窗時直接結束 Chrome（同 ⌘Q）；搭配 Chrome「繼續瀏覽上次開啟的網頁」，分頁會回來
  開機自動啟動        預設開啟，可在 MyToys › 設定 › 一般 關掉
  中/英 零延遲切換輸入法；⇧＋中/英 = 大寫鎖定（沒反應請登出再登入一次）
  注音下 Shift＋英文、數字鍵盤 → 半形
DONE
