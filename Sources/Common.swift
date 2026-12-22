// MyToys — Curt 的 Mac 版 PowerToys
//   剪貼簿歷史（Win+V）  ⇧⌘V
//   視窗置頂（Always On Top）  ⌃⌘T
//   文字擷取（Text Extractor）  ⇧⌘2
//   取色器（Color Picker）  ⌃⌘C
//   批次重新命名（PowerRename）  ⌃⌘R
//   保持清醒（Awake）  選單列獨立圖示，可接外接螢幕自動開啟
//   快捷鍵一覽  ⌃⌘/
//   中/英鍵零延遲切換、注音半形修正（原 InputFix）
//   圖片縮放（Image Resizer）  Finder 右鍵 或 ⌃⌘I
//   Chrome 按紅色叉叉 = ⌘Q（下次開啟分頁會回來）
//   滑鼠滾輪反向（觸控板維持自然捲動）、開機自動啟動
// 所有快捷鍵、開關都可以在「設定」裡改。

import AppKit
import Carbon
import ApplicationServices
import ScreenCaptureKit
import CoreMedia
import CoreVideo
import Vision
import IOKit.pwr_mgt
import IOKit.ps
import UniformTypeIdentifiers
import ImageIO
import IOKit.hidsystem

// MARK: - 共用

let kBundleID = "com.curt.mytoys"
let kSyntheticMark: Int64 = 0x57434C50   // 標記自己送出的按鍵，避免被自己攔下
let defaults = UserDefaults.standard

/// 「輔助使用」權限在系統設定裡的名稱：macOS 27.3 起改叫「覆蓋系統與App防護」
let accessibilityPermissionName: String = {
    let renamed = OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)
    return ProcessInfo.processInfo.isOperatingSystemAtLeast(renamed) ? "覆蓋系統與App防護" : "輔助使用"
}()

func boolSetting(_ key: String, _ fallback: Bool) -> Bool {
    return (defaults.object(forKey: key) as? Bool) ?? fallback
}

func numberSetting(_ key: String, _ fallback: Double) -> CGFloat {
    return CGFloat((defaults.object(forKey: key) as? Double) ?? fallback)
}

@_silgen_name("CGSMainConnectionID")
func CGSMainConnectionID() -> Int32
/// 視窗屬於哪些桌面空間（mask 7 = 全部種類的空間）
@_silgen_name("CGSCopySpacesForWindows")
func CGSCopySpacesForWindows(_ connection: Int32, _ mask: Int32, _ windows: CFArray) -> Unmanaged<CFArray>?

@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// 把 MyToys 的視窗叫到眼前：開在「目前所在的桌面」（包含全螢幕 App 的桌面），
/// 不會跳去視窗上次所在的桌面，也不會被前一個 App 擋住
func presentWindow(_ w: NSWindow, center: Bool = false) {
    w.collectionBehavior.remove(.canJoinAllSpaces)
    w.collectionBehavior.insert([.moveToActiveSpace, .fullScreenAuxiliary])
    if w.isMiniaturized { w.deminiaturize(nil) }
    if center { w.center() }
    w.orderFrontRegardless()
    activateMyToys()
    w.makeKeyAndOrderFront(nil)
    // macOS 14 起切換焦點是「協商」的，前一個 App 有時不讓出焦點；沒拿到就再要一次
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
        guard w.isVisible, !w.isKeyWindow else { return }
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        w.orderFrontRegardless()
        w.makeKeyAndOrderFront(nil)
    }
}

func activateMyToys() {
    if #available(macOS 14.0, *) {
        NSApp.activate()
    } else {
        NSApp.activate(ignoringOtherApps: true)
    }
}

func copyToPasteboard(_ text: String) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(text, forType: .string)
}

func openPrivacyPane(_ anchor: String) {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
        NSWorkspace.shared.open(url)
    }
}

/// 螢幕錄製權限（視窗置頂、文字擷取需要）
func ensureScreenCapture() -> Bool {
    if CGPreflightScreenCaptureAccess() { return true }
    CGRequestScreenCaptureAccess()
    Toast.show("請到「螢幕與系統錄音」打開 MyToys")
    openPrivacyPane("Privacy_ScreenCapture")
    return false
}

// MARK: - 工具清單

enum Tool: String, CaseIterable {
    case clipboard, pin, ocr, color, rename, awake, shortcuts, capsSwitch, halfwidth, resize, windowZoom, linkedResize,
         mouseScroll, chromeQuit

    var title: String {
        switch self {
        case .clipboard: return "剪貼簿歷史"
        case .pin: return "視窗置頂"
        case .ocr: return "文字擷取"
        case .color: return "取色器"
        case .rename: return "批次重新命名"
        case .awake: return "保持清醒"
        case .shortcuts: return "快捷鍵一覽"
        case .capsSwitch: return "中/英鍵零延遲"
        case .halfwidth: return "注音半形修正"
        case .resize: return "圖片縮放"
        case .windowZoom: return "綠色按鈕：先放大再全螢幕"
        case .linkedResize: return "並排視窗一起調整大小"
        case .mouseScroll: return "滑鼠滾輪反向"
        case .chromeQuit: return "Chrome 按叉叉 = ⌘Q"
        }
    }

    var subtitle: String {
        switch self {
        case .clipboard: return "像 Windows 的 Win+V：叫出最近複製的 25 筆，選了直接貼上"
        case .pin: return "把目前視窗釘在最上層，再按一次取消"
        case .ocr: return "凍結整個畫面並辨識所有文字，用游標選好要的部分再按 ⌘C 複製（圖片、影片裡的字也可以）"
        case .color: return "吸取螢幕上任何顏色，複製色碼"
        case .rename: return "在 Finder 選好檔案後按快捷鍵：搜尋取代、正規表示式、編號、日期"
        case .awake: return "讓 Mac 不進入睡眠。選單列有獨立的 ☕️ 圖示可以切換"
        case .shortcuts: return "列出 MyToys、目前 App 選單裡、以及 macOS 內建的所有快捷鍵，可以搜尋"
        case .capsSwitch: return "按一下中/英鍵（Caps Lock）立刻切換輸入法，跳過 macOS 的防誤觸延遲；⇧＋中/英 = 大寫鎖定"
        case .halfwidth: return "注音下 Shift＋英文、數字鍵盤一律輸出半形（只在文字輸入框裡生效）"
        case .resize: return "一次調整多張圖片的尺寸：Finder 選好圖片按右鍵 →「用 MyToys 調整圖片大小」，或按快捷鍵"
        case .windowZoom: return "點綠色按鈕：第一下放大到整個螢幕（保留選單列和 Dock），第二下才進入全螢幕；⌥＋點綠色按鈕還原大小。影片播放器和預覽影片的視窗按一下直接全螢幕"
        case .linkedResize: return "兩個視窗左右（或上下）並排時，拖曳中間的邊界，兩邊一起調整大小"
        case .mouseScroll: return "觸控板維持「自然捲動」，外接滑鼠的滾輪改回 Windows 的方向（往下滾＝頁面往下）"
        case .chromeQuit: return "點 Chrome 視窗的紅色叉叉時，直接結束 Chrome（跟 ⌘Q 一樣），下次打開分頁會全部回來"
        }
    }

    var symbolName: String {
        switch self {
        case .clipboard: return "doc.on.clipboard"
        case .pin: return "pin"
        case .ocr: return "text.viewfinder"
        case .color: return "eyedropper"
        case .rename: return "character.cursor.ibeam"
        case .awake: return "cup.and.saucer"
        case .shortcuts: return "keyboard"
        case .capsSwitch: return "globe"
        case .halfwidth: return "character"
        case .resize: return "photo.on.rectangle.angled"
        case .windowZoom: return "arrow.up.left.and.arrow.down.right"
        case .linkedResize: return "rectangle.split.2x1"
        case .mouseScroll: return "computermouse"
        case .chromeQuit: return "xmark.circle"
        }
    }

    var hotkeyID: UInt32 { return UInt32((Tool.allCases.firstIndex(of: self) ?? 0) + 1) }

    var defaultShortcut: Shortcut? {
        switch self {
        case .clipboard: return Shortcut(keyCode: kVK_ANSI_V, mods: cmdKey | shiftKey)
        case .pin: return Shortcut(keyCode: kVK_ANSI_T, mods: cmdKey | controlKey)
        case .ocr: return Shortcut(keyCode: kVK_ANSI_2, mods: cmdKey | shiftKey)
        case .color: return Shortcut(keyCode: kVK_ANSI_C, mods: cmdKey | controlKey)
        case .rename: return Shortcut(keyCode: kVK_ANSI_R, mods: cmdKey | controlKey)
        case .awake: return nil
        case .shortcuts: return Shortcut(keyCode: kVK_ANSI_Slash, mods: cmdKey | controlKey)
        case .resize: return Shortcut(keyCode: kVK_ANSI_I, mods: cmdKey | controlKey)
        case .capsSwitch, .halfwidth, .windowZoom, .linkedResize, .mouseScroll, .chromeQuit: return nil
        }
    }

    /// 這個功能有沒有自己的快捷鍵可以設定
    var usesHotkey: Bool {
        switch self {
        case .awake, .capsSwitch, .halfwidth, .windowZoom, .linkedResize, .mouseScroll, .chromeQuit: return false
        default: return true
        }
    }

    /// 開關狀態存在記憶體裡（鍵盤、滑鼠攔截每個事件都會讀，不能每次都去讀設定檔）
    static var enabledCache: [String: Bool] = [:]

    var isEnabled: Bool {
        get {
            if let v = Tool.enabledCache[rawValue] { return v }
            let v = boolSetting("enabled.\(rawValue)", true)
            Tool.enabledCache[rawValue] = v
            return v
        }
        nonmutating set {
            defaults.set(newValue, forKey: "enabled.\(rawValue)")
            Tool.enabledCache[rawValue] = newValue
        }
    }

    var shortcut: Shortcut? {
        get {
            if boolSetting("hotkeyNone.\(rawValue)", false) { return nil }
            if let d = defaults.dictionary(forKey: "hotkey.\(rawValue)"),
               let k = d["key"] as? Int, let m = d["mods"] as? Int {
                return Shortcut(keyCode: k, mods: m)
            }
            return defaultShortcut
        }
        nonmutating set {
            if let s = newValue {
                defaults.set(["key": s.keyCode, "mods": s.mods], forKey: "hotkey.\(rawValue)")
                defaults.set(false, forKey: "hotkeyNone.\(rawValue)")
            } else {
                defaults.set(true, forKey: "hotkeyNone.\(rawValue)")
            }
        }
    }
}

// MARK: - 快捷鍵

struct Shortcut: Equatable {
    var keyCode: Int
    var mods: Int   // Carbon 修飾鍵

    static let keyNames: [Int: String] = {
        var m: [Int: String] = [:]
        let letters: [(Int, String)] = [
            (kVK_ANSI_A, "A"), (kVK_ANSI_B, "B"), (kVK_ANSI_C, "C"), (kVK_ANSI_D, "D"), (kVK_ANSI_E, "E"),
            (kVK_ANSI_F, "F"), (kVK_ANSI_G, "G"), (kVK_ANSI_H, "H"), (kVK_ANSI_I, "I"), (kVK_ANSI_J, "J"),
            (kVK_ANSI_K, "K"), (kVK_ANSI_L, "L"), (kVK_ANSI_M, "M"), (kVK_ANSI_N, "N"), (kVK_ANSI_O, "O"),
            (kVK_ANSI_P, "P"), (kVK_ANSI_Q, "Q"), (kVK_ANSI_R, "R"), (kVK_ANSI_S, "S"), (kVK_ANSI_T, "T"),
            (kVK_ANSI_U, "U"), (kVK_ANSI_V, "V"), (kVK_ANSI_W, "W"), (kVK_ANSI_X, "X"), (kVK_ANSI_Y, "Y"),
            (kVK_ANSI_Z, "Z"),
            (kVK_ANSI_0, "0"), (kVK_ANSI_1, "1"), (kVK_ANSI_2, "2"), (kVK_ANSI_3, "3"), (kVK_ANSI_4, "4"),
            (kVK_ANSI_5, "5"), (kVK_ANSI_6, "6"), (kVK_ANSI_7, "7"), (kVK_ANSI_8, "8"), (kVK_ANSI_9, "9"),
            (kVK_ANSI_Minus, "-"), (kVK_ANSI_Equal, "="), (kVK_ANSI_LeftBracket, "["), (kVK_ANSI_RightBracket, "]"),
            (kVK_ANSI_Semicolon, ";"), (kVK_ANSI_Quote, "'"), (kVK_ANSI_Comma, ","), (kVK_ANSI_Period, "."),
            (kVK_ANSI_Slash, "/"), (kVK_ANSI_Backslash, "\\"), (kVK_ANSI_Grave, "`"),
            (kVK_Space, "Space"), (kVK_Return, "↩"), (kVK_Tab, "⇥"), (kVK_Delete, "⌫"),
            (kVK_LeftArrow, "←"), (kVK_RightArrow, "→"), (kVK_UpArrow, "↑"), (kVK_DownArrow, "↓"),
            (kVK_F1, "F1"), (kVK_F2, "F2"), (kVK_F3, "F3"), (kVK_F4, "F4"), (kVK_F5, "F5"), (kVK_F6, "F6"),
            (kVK_F7, "F7"), (kVK_F8, "F8"), (kVK_F9, "F9"), (kVK_F10, "F10"), (kVK_F11, "F11"), (kVK_F12, "F12"),
            (kVK_F13, "F13"), (kVK_F14, "F14"), (kVK_F15, "F15"), (kVK_F16, "F16"), (kVK_F17, "F17"),
            (kVK_F19, "F19"),
        ]
        for (k, n) in letters { m[k] = n }
        return m
    }()

    var display: String {
        var s = ""
        if mods & controlKey != 0 { s += "⌃" }
        if mods & optionKey != 0 { s += "⌥" }
        if mods & shiftKey != 0 { s += "⇧" }
        if mods & cmdKey != 0 { s += "⌘" }
        return s + (Shortcut.keyNames[keyCode] ?? "#\(keyCode)")
    }

    /// 給選單顯示用
    var menuKeyEquivalent: (String, NSEvent.ModifierFlags)? {
        guard let name = Shortcut.keyNames[keyCode], name.count == 1 else { return nil }
        var flags: NSEvent.ModifierFlags = []
        if mods & controlKey != 0 { flags.insert(.control) }
        if mods & optionKey != 0 { flags.insert(.option) }
        if mods & shiftKey != 0 { flags.insert(.shift) }
        if mods & cmdKey != 0 { flags.insert(.command) }
        return (name.lowercased(), flags)
    }

    static func carbonMods(_ flags: NSEvent.ModifierFlags) -> Int {
        var m = 0
        if flags.contains(.control) { m |= controlKey }
        if flags.contains(.option) { m |= optionKey }
        if flags.contains(.shift) { m |= shiftKey }
        if flags.contains(.command) { m |= cmdKey }
        return m
    }
}

final class HotKeys {
    static var refs: [UInt32: EventHotKeyRef] = [:]
    static var handlers: [UInt32: () -> Void] = [:]
    static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hk)
            if status == noErr {
                let id = hk.id
                DispatchQueue.main.async { HotKeys.handlers[id]?() }
            }
            return noErr
        }, 1, &spec, nil, nil)
    }

    static func setHandler(_ tool: Tool, _ handler: @escaping () -> Void) {
        handlers[tool.hotkeyID] = handler
    }

    static func register(_ tool: Tool) {
        unregister(tool)
        guard tool.isEnabled, let sc = tool.shortcut else { return }
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x4D59544F), id: tool.hotkeyID)
        if RegisterEventHotKey(UInt32(sc.keyCode), UInt32(sc.mods), id, GetApplicationEventTarget(), 0, &ref) == noErr,
           let r = ref {
            refs[tool.hotkeyID] = r
        }
    }

    static func unregister(_ tool: Tool) {
        if let r = refs.removeValue(forKey: tool.hotkeyID) { UnregisterEventHotKey(r) }
    }

    static func registerAll() { for t in Tool.allCases { register(t) } }
    static func unregisterAll() { for t in Tool.allCases { unregister(t) } }
}

/// 快捷鍵文字加大字距（⇧ ⌘ V 不會黏在一起）；最後一個字後面不加，對齊才不會歪
func spacedKeys(_ s: String, font: NSFont, color: NSColor = .labelColor,
                alignment: NSTextAlignment = .left, kern: CGFloat = 3) -> NSAttributedString {
    let para = NSMutableParagraphStyle()
    para.alignment = alignment
    let out = NSMutableAttributedString(string: s, attributes: [
        .font: font, .foregroundColor: color, .paragraphStyle: para, .kern: kern,
    ])
    let ns = s as NSString
    if ns.length > 0 {
        let last = ns.rangeOfComposedCharacterSequence(at: ns.length - 1)
        out.addAttribute(.kern, value: 0, range: last)
    }
    return out
}

/// 選單列圖示：圓角六角螺帽＋中間圓孔（App 圖示的平面版），樣板圖會自動跟著淺色／深色模式變色
func nutMenuIcon(size: CGFloat = 18) -> NSImage {
    let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let R = size * 0.47                    // 中心到頂點
        let pts: [CGPoint] = (0..<6).map { i in
            let a = CGFloat(i) * .pi / 3       // 0° 開始：左右是尖角、上下是平邊
            return CGPoint(x: c.x + R * cos(a), y: c.y + R * sin(a))
        }
        let path = NSBezierPath()
        path.move(to: CGPoint(x: (pts[5].x + pts[0].x) / 2, y: (pts[5].y + pts[0].y) / 2))
        for i in 0..<6 {
            path.appendArc(from: pts[i], to: pts[(i + 1) % 6], radius: size * 0.1)
        }
        path.close()
        let holeR = R * 0.45
        path.append(NSBezierPath(ovalIn: NSRect(x: c.x - holeR, y: c.y - holeR, width: holeR * 2, height: holeR * 2)))
        path.windingRule = .evenOdd
        NSColor.black.setFill()
        path.fill()
        return true
    }
    img.isTemplate = true
    return img
}

// MARK: - 提示小視窗

final class Toast {
    static var panel: NSPanel?
    static var token = 0

    static func show(_ text: String, color: NSColor? = nil) {
        panel?.orderOut(nil)
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        let bg = NSVisualEffectView()
        bg.material = .hudWindow
        bg.state = .active
        bg.blendingMode = .behindWindow
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 12
        bg.layer?.masksToBounds = true

        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.lineBreakMode = .byTruncatingMiddle
        label.maximumNumberOfLines = 1

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 10, right: 14)
        if let c = color {
            let swatch = NSView()
            swatch.wantsLayer = true
            swatch.layer?.backgroundColor = c.cgColor
            swatch.layer?.cornerRadius = 4
            swatch.layer?.borderWidth = 1
            swatch.layer?.borderColor = NSColor.white.withAlphaComponent(0.3).cgColor
            swatch.translatesAutoresizingMaskIntoConstraints = false
            swatch.widthAnchor.constraint(equalToConstant: 18).isActive = true
            swatch.heightAnchor.constraint(equalToConstant: 18).isActive = true
            stack.addArrangedSubview(swatch)
        }
        stack.addArrangedSubview(label)
        stack.translatesAutoresizingMaskIntoConstraints = false
        bg.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            stack.topAnchor.constraint(equalTo: bg.topAnchor),
            stack.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
            label.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
        ])
        p.contentView = bg
        bg.layoutSubtreeIfNeeded()
        let size = bg.fittingSize

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
        p.setFrame(NSRect(x: vf.midX - size.width / 2, y: vf.minY + 90, width: size.width, height: size.height),
                   display: true)
        p.orderFrontRegardless()
        panel = p

        token += 1
        let mine = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            if Toast.token == mine { Toast.panel?.orderOut(nil) }
        }
    }
}

