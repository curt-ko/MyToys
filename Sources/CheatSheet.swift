
// MARK: - 快捷鍵一覽

struct ShortcutEntry {
    let keys: String
    let title: String
}

struct ShortcutSection {
    let title: String
    let symbolName: String
    var entries: [ShortcutEntry]
}

/// macOS 內建常用快捷鍵（🌐 = fn／地球鍵）
let builtinSections: [ShortcutSection] = [
    ShortcutSection(title: "macOS 系統", symbolName: "apple.logo", entries: [
        ShortcutEntry(keys: "⌘Space", title: "Spotlight 搜尋"),
        ShortcutEntry(keys: "⌘Tab", title: "切換 App"),
        ShortcutEntry(keys: "⌘`", title: "同一個 App 的視窗間切換"),
        ShortcutEntry(keys: "⌃Space", title: "切換輸入法"),
        ShortcutEntry(keys: "⌘H", title: "隱藏目前 App"),
        ShortcutEntry(keys: "⌥⌘H", title: "隱藏其他 App"),
        ShortcutEntry(keys: "⌘M", title: "視窗縮到 Dock"),
        ShortcutEntry(keys: "⌘W", title: "關閉視窗"),
        ShortcutEntry(keys: "⌘Q", title: "結束 App"),
        ShortcutEntry(keys: "⌥⌘Esc", title: "強制結束 App"),
        ShortcutEntry(keys: "⌃⌘Q", title: "鎖定螢幕"),
        ShortcutEntry(keys: "⌃⌘F", title: "全螢幕"),
        ShortcutEntry(keys: "⌃↑", title: "Mission Control"),
        ShortcutEntry(keys: "⌃↓", title: "顯示目前 App 的所有視窗"),
        ShortcutEntry(keys: "⌃← / ⌃→", title: "切換桌面（空間）"),
        ShortcutEntry(keys: "⌘F3", title: "顯示桌面"),
        ShortcutEntry(keys: "⌃⌘Space", title: "表情符號與符號"),
        ShortcutEntry(keys: "🌐E", title: "表情符號"),
        ShortcutEntry(keys: "🌐Q", title: "快速備忘錄"),
        ShortcutEntry(keys: "🌐C", title: "控制中心"),
        ShortcutEntry(keys: "🌐N", title: "通知中心"),
        ShortcutEntry(keys: "🌐F", title: "全螢幕切換"),
        ShortcutEntry(keys: "⌘,", title: "目前 App 的設定"),
        ShortcutEntry(keys: "⌥ 點選單列 Wi-Fi／音量", title: "顯示更多資訊"),
    ]),
    ShortcutSection(title: "截圖與錄影", symbolName: "camera.viewfinder", entries: [
        ShortcutEntry(keys: "⇧⌘3", title: "截取整個螢幕"),
        ShortcutEntry(keys: "⇧⌘4", title: "截取選取範圍"),
        ShortcutEntry(keys: "⇧⌘4 → Space", title: "截取單一視窗"),
        ShortcutEntry(keys: "⇧⌘5", title: "截圖工具／螢幕錄影"),
        ShortcutEntry(keys: "加按 ⌃", title: "截圖存到剪貼簿，不存檔"),
        ShortcutEntry(keys: "Esc", title: "取消截圖"),
    ]),
    ShortcutSection(title: "Finder", symbolName: "folder", entries: [
        ShortcutEntry(keys: "⌘N", title: "新增 Finder 視窗"),
        ShortcutEntry(keys: "⇧⌘N", title: "新增資料夾"),
        ShortcutEntry(keys: "⌘D", title: "複製一份"),
        ShortcutEntry(keys: "↩", title: "重新命名"),
        ShortcutEntry(keys: "Space", title: "快速查看"),
        ShortcutEntry(keys: "⌘I", title: "取得資訊"),
        ShortcutEntry(keys: "⌘⌫", title: "丟到垃圾桶"),
        ShortcutEntry(keys: "⇧⌘⌫", title: "清空垃圾桶"),
        ShortcutEntry(keys: "⌘↑", title: "回到上一層資料夾"),
        ShortcutEntry(keys: "⌘↓", title: "打開"),
        ShortcutEntry(keys: "⌘[ / ⌘]", title: "上一頁／下一頁"),
        ShortcutEntry(keys: "⇧⌘G", title: "前往檔案夾（貼上路徑）"),
        ShortcutEntry(keys: "⌥⌘C", title: "拷貝路徑名稱"),
        ShortcutEntry(keys: "⌥⌘V", title: "移動（剪下貼上）"),
        ShortcutEntry(keys: "⇧⌘.", title: "顯示／隱藏隱藏檔"),
        ShortcutEntry(keys: "⌘1～⌘4", title: "圖示／列表／直欄／圖庫顯示"),
        ShortcutEntry(keys: "⌥⌘P", title: "顯示路徑列"),
        ShortcutEntry(keys: "⇧⌘A", title: "應用程式"),
        ShortcutEntry(keys: "⇧⌘D", title: "桌面"),
        ShortcutEntry(keys: "⌥⌘L", title: "下載項目"),
        ShortcutEntry(keys: "⇧⌘H", title: "個人專屬資料夾"),
    ]),
    ShortcutSection(title: "文字編輯", symbolName: "text.cursor", entries: [
        ShortcutEntry(keys: "⌘← / ⌘→", title: "移到行首／行尾"),
        ShortcutEntry(keys: "⌥← / ⌥→", title: "一次移動一個字"),
        ShortcutEntry(keys: "⌘↑ / ⌘↓", title: "移到文件開頭／結尾"),
        ShortcutEntry(keys: "加按 ⇧", title: "一邊移動一邊選取"),
        ShortcutEntry(keys: "⌥⌫", title: "刪除前一個字"),
        ShortcutEntry(keys: "⌘⌫", title: "刪除到行首"),
        ShortcutEntry(keys: "🌐⌫", title: "往後刪除"),
        ShortcutEntry(keys: "⌘Z / ⇧⌘Z", title: "復原／重做"),
        ShortcutEntry(keys: "⌥⇧⌘V", title: "貼上並符合樣式（純文字）"),
        ShortcutEntry(keys: "⌘F / ⌘G", title: "尋找／找下一個"),
        ShortcutEntry(keys: "⌃⌘D", title: "查詢字典"),
        ShortcutEntry(keys: "⌘B / ⌘I / ⌘U", title: "粗體／斜體／底線"),
        ShortcutEntry(keys: "⌘K", title: "插入連結"),
    ]),
    ShortcutSection(title: "瀏覽器（Chrome／Safari）", symbolName: "globe", entries: [
        ShortcutEntry(keys: "⌘T / ⌘W", title: "新分頁／關閉分頁"),
        ShortcutEntry(keys: "⇧⌘T", title: "重新打開剛關掉的分頁"),
        ShortcutEntry(keys: "⌘L", title: "選取網址列"),
        ShortcutEntry(keys: "⌘R", title: "重新整理"),
        ShortcutEntry(keys: "⌥⌘← / ⌥⌘→", title: "切換分頁"),
        ShortcutEntry(keys: "⌘1～⌘9", title: "跳到第 N 個分頁"),
        ShortcutEntry(keys: "⇧⌘N", title: "無痕視窗"),
        ShortcutEntry(keys: "⌘+ / ⌘- / ⌘0", title: "放大／縮小／原始大小"),
        ShortcutEntry(keys: "⌥⌘I", title: "開發者工具"),
    ]),
]

func myToysSection() -> ShortcutSection {
    var entries: [ShortcutEntry] = []
    for tool in Tool.allCases where tool.isEnabled {
        if let s = tool.shortcut { entries.append(ShortcutEntry(keys: s.display, title: tool.title)) }
    }
    if Tool.clipboard.isEnabled {
        entries.append(ShortcutEntry(keys: "⇧⏎（剪貼簿面板）", title: "貼上純文字"))
        entries.append(ShortcutEntry(keys: "1～9（剪貼簿面板）", title: "快速貼上第 N 筆"))
        if boolSetting("clipboard.finderCut", true) {
            entries.append(ShortcutEntry(keys: "⌘X → ⌘V（Finder）", title: "移動檔案"))
        }
    }
    if Tool.awake.isEnabled { entries.append(ShortcutEntry(keys: "選單列 ☕️", title: "保持清醒")) }
    if Tool.windowZoom.isEnabled {
        entries.append(ShortcutEntry(keys: "點綠色按鈕", title: "放大（保留 Dock）→ 再點一次全螢幕"))
        entries.append(ShortcutEntry(keys: "⌥ 點綠色按鈕", title: "還原放大前的大小"))
    }
    if Tool.appVolume.isEnabled {
        entries.append(ShortcutEntry(keys: "音量鍵（接外接螢幕時）", title: "調整目前 App 的音量"))
        entries.append(ShortcutEntry(keys: "⌥⇧＋音量鍵", title: "小步調整 App 音量"))
    }
    if Tool.mouseScroll.isEnabled {
        entries.append(ShortcutEntry(keys: "滑鼠滾輪", title: "反向捲動（觸控板維持自然捲動）"))
    }
    if Tool.linkedResize.isEnabled {
        entries.append(ShortcutEntry(keys: "拖曳並排視窗的邊界", title: "兩個視窗一起調整大小"))
    }
    if Tool.chromeQuit.isEnabled {
        entries.append(ShortcutEntry(keys: "點 Chrome 的紅色叉叉",
                                     title: boolSetting("chromeQuit.onlyLast", true) ? "最後一個視窗時結束 Chrome（同 ⌘Q）" : "結束 Chrome（同 ⌘Q）"))
    }
    return ShortcutSection(title: "MyToys", symbolName: "gearshape", entries: entries)
}

func inputFixSection() -> ShortcutSection? {
    var entries: [ShortcutEntry] = []
    if Tool.capsSwitch.isEnabled {
        entries.append(ShortcutEntry(keys: "中/英", title: "切換輸入法（零延遲）"))
        entries.append(ShortcutEntry(keys: "⇧ + 中/英", title: "大寫鎖定"))
    }
    if Tool.halfwidth.isEnabled {
        entries.append(ShortcutEntry(keys: "⇧ + 英文（注音）", title: "輸出半形大寫英文"))
        entries.append(ShortcutEntry(keys: "數字鍵盤（注音）", title: "輸出半形數字"))
    }
    guard !entries.isEmpty else { return nil }
    return ShortcutSection(title: "輸入法", symbolName: "globe", entries: entries)
}

// MARK: 讀取目前 App 選單列裡的快捷鍵

func axValue(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success ? v : nil
}

private func axChildren(_ el: AXUIElement) -> [AXUIElement] {
    return (axValue(el, "AXChildren") as? [AXUIElement]) ?? []
}

private let glyphNames: [Int: String] = [
    0x02: "⇥", 0x04: "⌅", 0x09: "Space", 0x0A: "⌦", 0x0B: "↩", 0x17: "⌫", 0x1B: "⎋", 0x1C: "⌧",
    0x62: "⇞", 0x64: "←", 0x65: "→", 0x66: "↖", 0x68: "↑", 0x69: "↘", 0x6A: "↓", 0x6B: "⇟",
    0x6F: "F1", 0x70: "F2", 0x71: "F3", 0x72: "F4", 0x73: "F5", 0x74: "F6", 0x75: "F7", 0x76: "F8",
    0x77: "F9", 0x78: "F10", 0x79: "F11", 0x7A: "F12", 0x87: "F13", 0x88: "F14", 0x89: "F15",
]

private func menuItemShortcut(_ item: AXUIElement) -> String? {
    var key = (axValue(item, "AXMenuItemCmdChar") as? String) ?? ""
    key = key.trimmingCharacters(in: .whitespacesAndNewlines)
    if key.isEmpty, let g = (axValue(item, "AXMenuItemCmdGlyph") as? NSNumber)?.intValue, let name = glyphNames[g] {
        key = name
    }
    guard !key.isEmpty else { return nil }
    let mods = (axValue(item, "AXMenuItemCmdModifiers") as? NSNumber)?.intValue ?? 0
    var s = ""
    if mods & 4 != 0 { s += "⌃" }
    if mods & 2 != 0 { s += "⌥" }
    if mods & 1 != 0 { s += "⇧" }
    if mods & 8 == 0 { s += "⌘" }
    return s + key.uppercased()
}

private func walkMenu(_ menu: AXUIElement, path: String, depth: Int, into out: inout [ShortcutEntry]) {
    guard out.count < 600 else { return }
    for item in axChildren(menu) {
        let title = ((axValue(item, "AXTitle") as? String) ?? "").trimmingCharacters(in: .whitespaces)
        if title.isEmpty { continue }
        let full = path.isEmpty ? title : "\(path) › \(title)"
        if let keys = menuItemShortcut(item) { out.append(ShortcutEntry(keys: keys, title: full)) }
        if depth < 2 {
            for sub in axChildren(item) { walkMenu(sub, path: full, depth: depth + 1, into: &out) }
        }
    }
}

func readMenuShortcuts(pid: pid_t) -> [ShortcutEntry] {
    let app = AXUIElementCreateApplication(pid)
    _ = AXUIElementSetMessagingTimeout(app, 0.3)
    guard let bar = axValue(app, "AXMenuBar"), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
    var out: [ShortcutEntry] = []
    // 第一個是 Apple 選單，跳過
    for top in axChildren(bar as! AXUIElement).dropFirst() {
        let title = (axValue(top, "AXTitle") as? String) ?? ""
        for menu in axChildren(top) { walkMenu(menu, path: title, depth: 0, into: &out) }
    }
    return out
}

// MARK: 面板

final class CheatSheetController: NSObject, NSWindowDelegate, NSSearchFieldDelegate {
    let panel: KeyPanel
    let searchField = NSSearchField()
    let stack = NSStackView()
    let scroll = NSScrollView()
    var appSection: ShortcutSection?
    var appLoading = false
    private var cache: [pid_t: (Date, [ShortcutEntry])] = [:]

    var isVisible: Bool { return panel.isVisible }

    override init() {
        panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 740),
                         styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        super.init()
        build()
    }

    private func build() {
        panel.level = .popUpMenu
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.delegate = self

        let bg = NSVisualEffectView()
        bg.material = .popover
        bg.state = .active
        bg.blendingMode = .behindWindow
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 16
        bg.layer?.masksToBounds = true
        panel.contentView = bg
        bg.widthAnchor.constraint(equalToConstant: 1000).isActive = true
        bg.heightAnchor.constraint(equalToConstant: 740).isActive = true

        let title = NSTextField(labelWithString: "快捷鍵一覽")
        title.font = .systemFont(ofSize: 21, weight: .semibold)
        searchField.placeholderString = "搜尋快捷鍵或功能"
        searchField.font = .systemFont(ofSize: 15)
        searchField.controlSize = .large
        searchField.delegate = self
        searchField.sendsSearchStringImmediately = true
        let close = iconButton("xmark", "關閉（Esc）", self, #selector(closePanel))

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 24
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 26, bottom: 26, right: 26)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(stack)
        scroll.documentView = doc
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        for v in [title, searchField, close, scroll] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            bg.addSubview(v)
        }
        let clip = scroll.contentView
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: bg.topAnchor, constant: 18),
            title.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 22),
            close.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            close.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -16),
            close.widthAnchor.constraint(equalToConstant: 24),
            searchField.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            searchField.trailingAnchor.constraint(equalTo: close.leadingAnchor, constant: -10),
            searchField.widthAnchor.constraint(equalToConstant: 320),
            scroll.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 14),
            scroll.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
            doc.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            doc.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            doc.topAnchor.constraint(equalTo: clip.topAnchor),
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            stack.topAnchor.constraint(equalTo: doc.topAnchor),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
        ])
    }

    func toggle() {
        guard Tool.shortcuts.isEnabled else { return }
        if panel.isVisible { hide() } else { show() }
    }

    func show() {
        searchField.stringValue = ""
        loadFrontApp()
        rebuild()
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: vf.midX - panel.frame.width / 2, y: vf.midY - panel.frame.height / 2))
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(searchField)
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    func hide() { panel.orderOut(nil) }
    @objc func closePanel() { hide() }
    func windowDidResignKey(_ notification: Notification) { hide() }

    /// 在背景讀目前 App 的選單（大型 App 可能要 1～2 秒），同一個 App 一分鐘內用快取
    private func loadFrontApp() {
        guard let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid() else {
            appSection = nil
            return
        }
        let name = front.localizedName ?? "目前 App"
        let pid = front.processIdentifier
        if let c = cache[pid], Date().timeIntervalSince(c.0) < 60 {
            appSection = ShortcutSection(title: "\(name)（目前 App 選單）", symbolName: "macwindow", entries: c.1)
            appLoading = false
            return
        }
        appSection = ShortcutSection(title: "\(name)（目前 App 選單）", symbolName: "macwindow", entries: [])
        appLoading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let entries = readMenuShortcuts(pid: pid)
            DispatchQueue.main.async {
                self.cache[pid] = (Date(), entries)
                self.appSection = ShortcutSection(title: "\(name)（目前 App 選單）", symbolName: "macwindow", entries: entries)
                self.appLoading = false
                if self.panel.isVisible { self.rebuild() }
            }
        }
    }

    func controlTextDidChange(_ obj: Notification) { rebuild() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            if searchField.stringValue.isEmpty { hide() } else { searchField.stringValue = ""; rebuild() }
            return true
        }
        return false
    }

    private func rebuild() {
        for v in stack.arrangedSubviews { stack.removeView(v) }
        let query = searchField.stringValue.trimmingCharacters(in: .whitespaces).lowercased()
        var sections: [ShortcutSection] = [myToysSection()]
        if let s = inputFixSection() { sections.append(s) }
        if let a = appSection { sections.append(a) }
        sections += builtinSections

        var shownAny = false
        for var section in sections {
            if !query.isEmpty {
                section.entries = section.entries.filter {
                    $0.title.lowercased().contains(query) || $0.keys.lowercased().contains(query)
                }
            }
            let isApp = section.symbolName == "macwindow"
            if section.entries.isEmpty && !(isApp && query.isEmpty) { continue }
            shownAny = true
            let view = sectionView(section, loading: isApp && appLoading)
            stack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -52).isActive = true
        }
        if !shownAny {
            let none = NSTextField(labelWithString: "找不到「\(searchField.stringValue)」")
            none.textColor = .secondaryLabelColor
            stack.addArrangedSubview(none)
        }
    }

    private func sectionView(_ section: ShortcutSection, loading: Bool) -> NSView {
        let icon = NSImageView(image: symbol(section.symbolName, 17, .medium) ?? NSImage())
        icon.contentTintColor = .controlAccentColor
        let title = NSTextField(labelWithString: section.title)
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        let header = NSStackView(views: [icon, title])
        header.orientation = .horizontal
        header.spacing = 6

        let container = NSStackView()
        container.orientation = .vertical
        container.alignment = .leading
        container.spacing = 10
        container.addArrangedSubview(header)

        if section.entries.isEmpty {
            let msg = NSTextField(labelWithString: loading ? "讀取中…" : "這個 App 的選單沒有快捷鍵（或還沒開輔助使用權限）")
            msg.textColor = .tertiaryLabelColor
            msg.font = .systemFont(ofSize: 14)
            container.addArrangedSubview(msg)
            return container
        }

        // 兩欄排列：快捷鍵｜功能｜快捷鍵｜功能
        let half = (section.entries.count + 1) / 2
        var rows: [[NSView]] = []
        for i in 0..<half {
            var row: [NSView] = cells(section.entries[i])
            if i + half < section.entries.count {
                row += cells(section.entries[i + half])
            } else {
                row += [NSGridCell.emptyContentView, NSGridCell.emptyContentView]
            }
            rows.append(row)
        }
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 8
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 2).xPlacement = .trailing
        grid.column(at: 2).leadingPadding = 28
        grid.column(at: 1).width = 300
        grid.column(at: 3).width = 300
        container.addArrangedSubview(grid)
        return container
    }

    private func cells(_ e: ShortcutEntry) -> [NSView] {
        let keys = NSTextField(labelWithString: "")
        keys.attributedStringValue = spacedKeys(e.keys, font: .monospacedSystemFont(ofSize: 15, weight: .medium),
                                                alignment: .right)
        let title = NSTextField(labelWithString: e.title)
        title.font = .systemFont(ofSize: 15)
        title.textColor = .secondaryLabelColor
        title.lineBreakMode = .byTruncatingMiddle
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return [keys, title]
    }
}

// MARK: - 保持清醒的獨立選單列圖示

final class AwakeStatusController: NSObject, NSMenuDelegate {
    var statusItem: NSStatusItem?
    let awake: AwakeTool

    init(awake: AwakeTool) {
        self.awake = awake
        super.init()
        refresh()
    }

    /// 依照開關顯示或移除圖示，並更新狀態
    func refresh() {
        if !Tool.awake.isEnabled {
            if let s = statusItem { NSStatusBar.system.removeStatusItem(s) }
            statusItem = nil
            return
        }
        if statusItem == nil {
            let s = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            let menu = NSMenu()
            menu.delegate = self
            s.menu = menu
            statusItem = s
        }
        let name: String
        if awake.lidSleepDisabled {
            name = "laptopcomputer"          // 蓋上也不休眠：用筆電圖示提醒
        } else {
            switch awake.mode {
            case .off: name = "cup.and.saucer"
            case .auto: name = awake.autoReasonIsExternal ? "display" : "powerplug"
            default: name = "cup.and.saucer.fill"
            }
        }
        statusItem?.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "保持清醒")
        statusItem?.button?.toolTip = awake.statusText + (awake.lidSleepDisabled ? "（蓋上螢幕也不休眠）" : "")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        awake.refreshLidState()
        let status = NSMenuItem(title: awake.statusText, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        if awake.lidSleepDisabled {
            let warn = NSMenuItem(title: "⚠️ 蓋上螢幕也不會休眠（會持續耗電、發熱）", action: nil, keyEquivalent: "")
            warn.isEnabled = false
            menu.addItem(warn)
        }
        menu.addItem(.separator())

        let off = NSMenuItem(title: "關閉", action: #selector(setOff), keyEquivalent: "")
        off.state = awake.isActive ? .off : .on
        let forever = NSMenuItem(title: "無限期（直到關閉）", action: #selector(setForever), keyEquivalent: "")
        forever.state = awake.mode == .indefinite ? .on : .off
        for m in [off, forever] { m.target = self; menu.addItem(m) }
        for (title, minutes) in [("30 分鐘", 30), ("1 小時", 60), ("2 小時", 120), ("4 小時", 240), ("8 小時", 480)] {
            let m = NSMenuItem(title: title, action: #selector(setMinutes(_:)), keyEquivalent: "")
            m.target = self
            m.tag = minutes
            menu.addItem(m)
        }
        let until = NSMenuItem(title: "直到指定時間…", action: #selector(setUntil), keyEquivalent: "")
        until.target = self
        menu.addItem(until)
        menu.addItem(.separator())

        let autoTitle = NSMenuItem(title: "自動保持清醒", action: nil, keyEquivalent: "")
        autoTitle.isEnabled = false
        menu.addItem(autoTitle)
        let external = NSMenuItem(title: "接上外接螢幕時", action: #selector(toggleExternal), keyEquivalent: "")
        external.target = self
        external.state = awake.autoExternal ? .on : .off
        external.indentationLevel = 1
        menu.addItem(external)
        let power = NSMenuItem(title: "接上電源時", action: #selector(togglePower), keyEquivalent: "")
        power.target = self
        power.state = awake.autoPower ? .on : .off
        power.indentationLevel = 1
        menu.addItem(power)
        menu.addItem(.separator())
        let screen = NSMenuItem(title: "保持螢幕開啟", action: #selector(toggleScreen), keyEquivalent: "")
        screen.target = self
        screen.state = awake.keepScreenOn ? .on : .off
        menu.addItem(screen)

        menu.addItem(.separator())
        let firstTime = !FileManager.default.fileExists(atPath: AwakeTool.sudoersPath)
        let lid = NSMenuItem(title: firstTime ? "蓋上螢幕也不休眠（第一次需要密碼）" : "蓋上螢幕也不休眠",
                             action: #selector(toggleLid), keyEquivalent: "")
        lid.target = self
        lid.state = awake.lidSleepDisabled ? .on : .off
        lid.toolTip = "系統層級設定，關掉前會一直有效（重新開機也一樣）。筆電蓋著放進包包會持續發熱、耗電。"
        menu.addItem(lid)
    }

    @objc func setOff() { awake.set(.off) }
    @objc func setForever() { awake.set(.indefinite) }
    @objc func setMinutes(_ sender: NSMenuItem) { awake.keepAwake(minutes: sender.tag) }
    @objc func setUntil() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.awake.askUntil() } }
    @objc func toggleExternal() { awake.autoExternal.toggle() }
    @objc func togglePower() { awake.autoPower.toggle() }
    @objc func toggleScreen() { awake.keepScreenOn.toggle() }
    @objc func toggleLid() {
        let target = !awake.lidSleepDisabled
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.awake.setLidSleepDisabled(target) }
    }
}

