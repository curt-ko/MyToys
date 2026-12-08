// MARK: - 輸入法修正（原 InputFix）

// MARK: - 中/英鍵 → F18

func runHidutil(_ json: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
    p.arguments = ["property", "--set", json]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do {
        try p.run()
        p.waitUntilExit()
    } catch {}
}

func applyCapsRemap() {
    guard Tool.capsSwitch.isEnabled else { return }
    runHidutil("{\"UserKeyMapping\":[{\"HIDKeyboardModifierMappingSrc\":0x700000039,\"HIDKeyboardModifierMappingDst\":0x70000006D}]}")
    runHidutil("{\"CapsLockDelayOverride\":0}")
}

func clearCapsRemap() {
    runHidutil("{\"UserKeyMapping\":[]}")
}

/// Shift + 中/英 → 切換真正的大寫鎖定
func toggleCapsLock() {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
    guard service != 0 else { return }
    defer { IOObjectRelease(service) }
    var connect: io_connect_t = 0
    guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS else { return }
    defer { IOServiceClose(connect) }
    var state = false
    IOHIDGetModifierLockState(connect, Int32(kIOHIDCapsLockState), &state)
    IOHIDSetModifierLockState(connect, Int32(kIOHIDCapsLockState), !state)
}

// MARK: - 注音下的半形英數

// 剪貼簿面板開著時不要攔（數字鍵是拿來快速貼上的）
var winclipPanelOpen = false

let letterKeys: [Int: String] = [
    kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E",
    kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J",
    kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O",
    kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
    kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y",
    kVK_ANSI_Z: "Z",
]

let keypadKeys: [Int: String] = [
    kVK_ANSI_Keypad0: "0", kVK_ANSI_Keypad1: "1", kVK_ANSI_Keypad2: "2", kVK_ANSI_Keypad3: "3",
    kVK_ANSI_Keypad4: "4", kVK_ANSI_Keypad5: "5", kVK_ANSI_Keypad6: "6", kVK_ANSI_Keypad7: "7",
    kVK_ANSI_Keypad8: "8", kVK_ANSI_Keypad9: "9", kVK_ANSI_KeypadDecimal: ".",
    kVK_ANSI_KeypadPlus: "+", kVK_ANSI_KeypadMinus: "-", kVK_ANSI_KeypadMultiply: "*",
    kVK_ANSI_KeypadDivide: "/", kVK_ANSI_KeypadEquals: "=",
]

/// 這個按鍵在注音下會變全形、應該改成半形的話，回傳要輸出的字
func halfwidthChar(for e: CGEvent) -> String? {
    let flags = e.flags
    if flags.contains(.maskCommand) || flags.contains(.maskControl) || flags.contains(.maskAlternate) {
        return nil
    }
    let key = Int(e.getIntegerValueField(.keyboardEventKeycode))
    if let k = keypadKeys[key] { return k }
    if flags.contains(.maskShift), let l = letterKeys[key] { return l }
    return nil
}

/// 目前是不是 Apple 內建的中文輸入法（注音、拼音、倉頡…）
func chineseIMEActive() -> Bool {
    guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
          let rawID = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return false }
    let id = Unmanaged<CFString>.fromOpaque(rawID).takeUnretainedValue() as String
    guard id.hasPrefix("com.apple.inputmethod.") else { return false }
    guard let rawLangs = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages) else { return false }
    let langs = (Unmanaged<CFArray>.fromOpaque(rawLangs).takeUnretainedValue() as? [String]) ?? []
    return langs.contains { $0.hasPrefix("zh") || $0.hasPrefix("yue") }
}

// MARK: 讓 Chrome／Electron 開放輔助使用介面（不然讀不到網頁裡的輸入框）

let chromiumBrowsers: Set<String> = [
    "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
    "org.chromium.Chromium", "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi",
    "com.operasoftware.Opera", "company.thebrowser.Browser", "company.thebrowser.dia",
]

var axEnabledPIDs = Set<pid_t>()

func isChromiumFamily(_ app: NSRunningApplication) -> Bool {
    if let bid = app.bundleIdentifier, chromiumBrowsers.contains(bid) { return true }
    guard let url = app.bundleURL else { return false }
    let frameworks = url.appendingPathComponent("Contents/Frameworks")
    if FileManager.default.fileExists(atPath: frameworks.appendingPathComponent("Electron Framework.framework").path) {
        return true
    }
    let names = (try? FileManager.default.contentsOfDirectory(atPath: frameworks.path)) ?? []
    return names.contains { $0.hasSuffix(" Framework.framework") && $0 != "Electron Framework.framework" }
        && names.contains { $0.hasSuffix(" Helper.app") }
}

func enableAX(for app: NSRunningApplication) {
    let pid = app.processIdentifier
    guard !axEnabledPIDs.contains(pid) else { return }
    axEnabledPIDs.insert(pid)
    let element = AXUIElementCreateApplication(pid)
    // Electron 認 AXManualAccessibility；Chrome 系列認 AXEnhancedUserInterface
    let r1 = AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    var r2 = AXError.success
    if isChromiumFamily(app) {
        r2 = AXUIElementSetAttributeValue(element, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    }
    debugLog("enableAX \(app.bundleIdentifier ?? "?") manual=\(r1.rawValue) enhanced=\(r2.rawValue)")
}

// MARK: 除錯紀錄：defaults write com.curt.mytoys debug -bool true
// 紀錄寫在 ~/Library/Logs/MyToys.log

let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/MyToys.log")

func debugLog(_ message: String) {
    guard (UserDefaults.standard.object(forKey: "debug") as? Bool) == true else { return }
    let line = "\(Date()) \(message)\n"
    guard let data = line.data(using: .utf8) else { return }
    if let handle = try? FileHandle(forWritingTo: logURL) {
        handle.seekToEndOfFile()
        handle.write(data)
        handle.closeFile()
    } else {
        try? data.write(to: logURL)
    }
}

func chineseIMEActiveLogged() -> Bool {
    let active = chineseIMEActive()
    if !active { debugLog("目前不是中文輸入法 → 不攔") }
    return active
}

/// 游標是不是在文字輸入框裡（避免在剪輯軟體時間軸等地方誤觸 Shift 快捷鍵）
func focusedIsTextInput() -> Bool {
    let app = NSWorkspace.shared.frontmostApplication
    if let a = app { enableAX(for: a) }
    let bid = app?.bundleIdentifier ?? "?"

    var element: AXUIElement?
    var value: CFTypeRef?
    // 先問系統，問不到再直接問最前面的 App（Chrome 有時只回應後者）
    let system = AXUIElementCreateSystemWide()
    _ = AXUIElementSetMessagingTimeout(system, 0.15)
    var err = AXUIElementCopyAttributeValue(system, "AXFocusedUIElement" as CFString, &value)
    if err != .success, let a = app {
        let appElement = AXUIElementCreateApplication(a.processIdentifier)
        _ = AXUIElementSetMessagingTimeout(appElement, 0.15)
        err = AXUIElementCopyAttributeValue(appElement, "AXFocusedUIElement" as CFString, &value)
    }
    if err == .success, let v = value, CFGetTypeID(v) == AXUIElementGetTypeID() {
        element = (v as! AXUIElement)
    }
    guard let el = element else {
        debugLog("\(bid): 讀不到焦點元件 err=\(err.rawValue) → 不攔")
        return false
    }

    var role: CFTypeRef?
    AXUIElementCopyAttributeValue(el, "AXRole" as CFString, &role)
    let r = (role as? String) ?? ""
    if ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(r) {
        debugLog("\(bid): role=\(r) → 半形")
        return true
    }
    var range: CFTypeRef?
    let hasRange = AXUIElementCopyAttributeValue(el, "AXSelectedTextRange" as CFString, &range) == .success
    var editable: CFTypeRef?
    let isEditable = AXUIElementCopyAttributeValue(el, "AXEditable" as CFString, &editable) == .success
        && ((editable as? Bool) ?? false)
    debugLog("\(bid): role=\(r) range=\(hasRange) editable=\(isEditable) → \(hasRange || isEditable ? "半形" : "不攔")")
    return hasRange || isEditable
}

// 做法：把半形字放進剪貼簿 → 送 ⌘V → 再把原本的剪貼簿放回去。
// 送出期間使用者按的鍵先暫存，結束後照順序補送，字的順序不會亂。
typealias PBSnapshot = [[(NSPasteboard.PasteboardType, Data)]]

var hwFlushing = false
var hwHeld: [CGEvent] = []

func snapshotPasteboard() -> PBSnapshot {
    let pb = NSPasteboard.general
    return (pb.pasteboardItems ?? []).map { item in
        item.types.compactMap { t in item.data(forType: t).map { (t, $0) } }
    }
}

func restorePasteboard(_ snapshot: PBSnapshot) {
    let pb = NSPasteboard.general
    pb.clearContents()
    let items: [NSPasteboardItem] = snapshot.map { pairs in
        let item = NSPasteboardItem()
        for (t, d) in pairs { item.setData(d, forType: t) }
        return item
    }
    if !items.isEmpty { pb.writeObjects(items) }
}

func startHalfwidthFlush(_ text: String) {
    hwFlushing = true
    let snapshot = snapshotPasteboard()
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(text, forType: .string)
    // 標成暫時內容：剪貼簿管理工具（包含 WinClip）不會記錄
    pb.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
    sendKey(kVK_ANSI_V, [.maskCommand])
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
        restorePasteboard(snapshot)
        hwFlushing = false
        drainHeld()
    }
}

func drainHeld() {
    var postedAny = false
    while !hwHeld.isEmpty {
        let e = hwHeld.removeFirst()
        if let ch = halfwidthChar(for: e) {
            var text = ch
            while let next = hwHeld.first, let c = halfwidthChar(for: next) {
                text += c
                hwHeld.removeFirst()
            }
            hwFlushing = true
            let delay = postedAny ? 0.06 : 0.0
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { startHalfwidthFlush(text) }
            return
        }
        e.setIntegerValueField(.eventSourceUserData, value: kSyntheticMark)
        e.post(tap: .cgSessionEventTap)
        postedAny = true
    }
}


// MARK: - 中文和英文之間自動加空格（半形修正的選項）
// 例：「我買了iPhone很好用」打成「我買了 iPhone 很好用」
// 做法：在「中文字後面打第一個英數」或「英數後面開始打注音」的那一刻，先送出一個半形空格再打字。
// 平常打字只記下「上一個鍵是什麼」，只有在交界的那一下才去讀游標前的字，不會拖慢打字。

enum TypedKind { case ascii, space, chinese, other }
var lastTyped: TypedKind = .other
var lastTypedAt: CFAbsoluteTime = 0
var autoSpaceOn = boolSetting("halfwidth.autoSpace", false)

var autoSpaceEnabled: Bool { autoSpaceOn && Tool.halfwidth.isEnabled }

func isCJK(_ c: Character) -> Bool {
    return c.unicodeScalars.contains { s in
        switch s.value {
        case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0xF900...0xFAFF, 0x20000...0x2FA1F,   // 漢字
             0x3040...0x30FF,                                                    // 日文假名
             0xAC00...0xD7AF:                                                    // 韓文
            return true
        default:
            return false
        }
    }
}

func isASCIIAlnum(_ c: Character) -> Bool {
    return c.isASCII && (c.isLetter || c.isNumber)
}

/// 中文輸入法下會「開始組字」的鍵（注音的字母、數字、, . / ; -）
let composingKeys: Set<Int> = Set(letterKeys.keys).union([
    kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4,
    kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
    kVK_ANSI_Comma, kVK_ANSI_Period, kVK_ANSI_Slash, kVK_ANSI_Semicolon, kVK_ANSI_Minus,
])

/// 游標前面的那個字（有選取文字、游標在最前面、讀不到時回傳 nil）
func charBeforeCursor() -> Character? {
    let app = NSWorkspace.shared.frontmostApplication
    if let a = app { enableAX(for: a) }
    var value: CFTypeRef?
    let system = AXUIElementCreateSystemWide()
    _ = AXUIElementSetMessagingTimeout(system, 0.08)
    var err = AXUIElementCopyAttributeValue(system, "AXFocusedUIElement" as CFString, &value)
    if err != .success, let a = app {
        let appElement = AXUIElementCreateApplication(a.processIdentifier)
        _ = AXUIElementSetMessagingTimeout(appElement, 0.08)
        err = AXUIElementCopyAttributeValue(appElement, "AXFocusedUIElement" as CFString, &value)
    }
    guard err == .success, let v = value, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    let el = v as! AXUIElement
    _ = AXUIElementSetMessagingTimeout(el, 0.08)

    var rv: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, "AXSelectedTextRange" as CFString, &rv) == .success,
          let r = rv, CFGetTypeID(r) == AXValueGetTypeID() else { return nil }
    var range = CFRange()
    guard AXValueGetValue(r as! AXValue, .cfRange, &range), range.length == 0, range.location > 0 else { return nil }

    // 讀游標前 2 個單位（emoji、罕用字可能佔 2 個），取最後一個字
    let n = min(2, range.location)
    var q = CFRange(location: range.location - n, length: n)
    if let qv = AXValueCreate(.cfRange, &q) {
        var sv: CFTypeRef?
        if AXUIElementCopyParameterizedAttributeValue(el, "AXStringForRange" as CFString, qv, &sv) == .success,
           let str = sv as? String, let c = str.last {
            return c
        }
    }
    // 有些 App 不支援依範圍讀字：改讀整段文字
    var vv: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, "AXValue" as CFString, &vv) == .success,
          let full = vv as? String else { return nil }
    let u = full.utf16
    guard range.location <= u.count else { return nil }
    let end = u.index(u.startIndex, offsetBy: range.location)
    let start = u.index(end, offsetBy: -n)
    return String(u[start..<end]).flatMap { $0.last }
}

/// 每個按鍵都會經過這裡：記下打了什麼；需要先補一個空格時回傳 true
/// （注音下的 Shift＋英文、數字鍵盤交給半形修正那段處理）
func autoSpaceBefore(_ e: CGEvent) -> Bool {
    let now = CFAbsoluteTimeGetCurrent()
    let prev: TypedKind = now - lastTypedAt > 5 ? .other : lastTyped   // 停很久可能已經移動過游標（英文那邊用）
    lastTypedAt = now
    let flags = e.flags
    if flags.contains(.maskCommand) || flags.contains(.maskControl) || flags.contains(.maskAlternate) {
        lastTyped = .other
        return false
    }
    let key = Int(e.getIntegerValueField(.keyboardEventKeycode))
    let chinese = chineseIMEActive()

    if chinese {
        if halfwidthChar(for: e) != nil { return false }
        let before = lastTyped
        lastTyped = .chinese
        // 英數後面開始打中文：第一個注音鍵之前先補空格
        // （只在「上一個鍵就是英數」時才補，避免在組字到一半時插進空格）
        guard composingKeys.contains(key), !flags.contains(.maskShift),
              before == .ascii,
              let c = charBeforeCursor() else { return false }
        return isASCIIAlnum(c)
    }

    guard let chars = NSEvent(cgEvent: e)?.characters, chars.count == 1, let c = chars.first else {
        lastTyped = .other
        return false
    }
    if c == " " || c == "\t" || c == "\r" || c == "\n" {
        lastTyped = .space
        return false
    }
    guard isASCIIAlnum(c) else {
        lastTyped = .other
        return false
    }
    lastTyped = .ascii
    // 中文後面打第一個英數：先補空格
    guard prev == .chinese || prev == .other, let b = charBeforeCursor() else { return false }
    return isCJK(b)
}

/// 注音下用 Shift／數字鍵盤打出的半形英數，前面要不要補空格
func autoSpaceForHalfwidth(_ ch: String) -> Bool {
    let now = CFAbsoluteTimeGetCurrent()
    let prev: TypedKind = now - lastTypedAt > 5 ? .other : lastTyped
    lastTypedAt = now
    guard let first = ch.first, isASCIIAlnum(first) else {
        lastTyped = .other
        return false
    }
    lastTyped = .ascii
    guard autoSpaceEnabled, prev != .ascii, prev != .space, let b = charBeforeCursor() else { return false }
    return isCJK(b)
}
