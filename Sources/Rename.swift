
// MARK: - 批次重新命名（PowerRename）

struct RenameEntry {
    var url: URL
    var isDir: Bool
    var created: Date
    var included = true
    var newName = ""
    var problem: String? = nil
    var changed: Bool { return newName != url.lastPathComponent }
}

enum RenameScope: Int { case both = 0, nameOnly, extOnly }
enum RenameCase: Int { case none = 0, lower, upper, sentence, words }

/// 從 Finder 拿目前選取的檔案
func finderSelection() -> [URL] {
    let source = """
    tell application "Finder"
        set out to ""
        repeat with f in (get selection)
            set out to out & POSIX path of (f as alias) & linefeed
        end repeat
        return out
    end tell
    """
    var error: NSDictionary?
    guard let result = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue else { return [] }
    return result.split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
}

final class RenameEngine {
    var search = ""
    var replace = ""
    var useRegex = false
    var matchAll = true
    var caseSensitive = false
    var enumerate = true
    var scope = RenameScope.both
    var textCase = RenameCase.none
    var includeFiles = true
    var includeFolders = true

    private let dateRegex = try? NSRegularExpression(
        pattern: "\\$(YYYY|YY|MMMM|MMM|MM|M|DDDD|DDD|DD|D|hh|h|mm|m|ss|s)")
    private let braceRegex = try? NSRegularExpression(pattern: "\\$\\{([^}]*)\\}")

    /// 計算每個項目的新名稱；回傳錯誤訊息（例如正規表示式寫錯）
    func compute(_ entries: inout [RenameEntry]) -> String? {
        var regex: NSRegularExpression? = nil
        if useRegex && !search.isEmpty {
            do {
                regex = try NSRegularExpression(pattern: search, options: caseSensitive ? [] : [.caseInsensitive])
            } catch {
                for i in entries.indices { entries[i].newName = entries[i].url.lastPathComponent; entries[i].problem = nil }
                return "正規表示式有誤"
            }
        }

        var counter = 0
        for i in entries.indices {
            var e = entries[i]
            let original = e.url.lastPathComponent
            e.newName = original
            e.problem = nil
            defer { entries[i] = e }

            guard e.included, (e.isDir ? includeFolders : includeFiles) else { continue }

            let ext = e.isDir ? "" : e.url.pathExtension
            let base = ext.isEmpty ? original : String(original.dropLast(ext.count + 1))
            let target: String
            switch scope {
            case .both: target = original
            case .nameOnly: target = base
            case .extOnly: target = ext
            }

            let rep = expand(replace, entry: e, counter: counter)
            var result = target
            if search.isEmpty {
                // 搜尋留空：整段換成「取代為」（沒填就只套用文字格式）
                if !replace.isEmpty { result = rep }
            } else if let re = regex {
                let range = NSRange(target.startIndex..., in: target)
                if matchAll {
                    result = re.stringByReplacingMatches(in: target, range: range, withTemplate: rep)
                } else if let m = re.firstMatch(in: target, range: range), let r = Range(m.range, in: target) {
                    let piece = re.replacementString(for: m, in: target, offset: 0, template: rep)
                    result = target.replacingCharacters(in: r, with: piece)
                }
            } else {
                let opts: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
                if matchAll {
                    result = target.replacingOccurrences(of: search, with: rep, options: opts)
                } else if let r = target.range(of: search, options: opts) {
                    result = target.replacingCharacters(in: r, with: rep)
                }
            }
            result = applyCase(result)

            switch scope {
            case .both: e.newName = result
            case .nameOnly: e.newName = ext.isEmpty ? result : "\(result).\(ext)"
            case .extOnly: e.newName = ext.isEmpty ? original : (result.isEmpty ? base : "\(base).\(result)")
            }
            if e.changed { counter += 1 }
        }

        // 檢查衝突：名稱重複、已經有同名檔案、名稱不合法
        var seen: [String: Int] = [:]
        for i in entries.indices where entries[i].changed {
            let dir = entries[i].url.deletingLastPathComponent().path
            let key = (dir + "/" + entries[i].newName).lowercased()
            seen[key, default: 0] += 1
        }
        for i in entries.indices where entries[i].changed {
            let e = entries[i]
            let name = e.newName
            let dirURL = e.url.deletingLastPathComponent()
            let newPath = dirURL.appendingPathComponent(name).path
            if name.isEmpty || name.contains("/") || name.hasPrefix(".") && !e.url.lastPathComponent.hasPrefix(".") {
                entries[i].problem = "名稱不合法"
            } else if seen[(dirURL.path + "/" + name).lowercased(), default: 0] > 1 {
                entries[i].problem = "名稱重複"
            } else if newPath.lowercased() != e.url.path.lowercased(), FileManager.default.fileExists(atPath: newPath) {
                entries[i].problem = "已有同名檔案"
            }
        }
        return nil
    }

    /// 展開 ${...} 編號／隨機字串、$YYYY 等日期
    private func expand(_ template: String, entry: RenameEntry, counter: Int) -> String {
        var s = template
        if let re = braceRegex {
            let ns = s as NSString
            var out = ""
            var last = 0
            for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                out += braceValue(ns.substring(with: m.range(at: 1)), counter: counter)
                    ?? ns.substring(with: m.range)
                last = m.range.location + m.range.length
            }
            out += ns.substring(from: last)
            s = out
        }
        if let re = dateRegex {
            let ns = s as NSString
            var out = ""
            var last = 0
            let cal = Calendar.current
            let d = entry.created
            let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday], from: d)
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                let token = ns.substring(with: m.range(at: 1))
                switch token {
                case "YYYY": out += String(format: "%04ld", c.year ?? 0)
                case "YY": out += String(format: "%02ld", (c.year ?? 0) % 100)
                case "MMMM": f.dateFormat = "MMMM"; out += f.string(from: d)
                case "MMM": f.dateFormat = "MMM"; out += f.string(from: d)
                case "MM": out += String(format: "%02ld", c.month ?? 0)
                case "M": out += "\(c.month ?? 0)"
                case "DDDD": f.dateFormat = "EEEE"; out += f.string(from: d)
                case "DDD": f.dateFormat = "EEE"; out += f.string(from: d)
                case "DD": out += String(format: "%02ld", c.day ?? 0)
                case "D": out += "\(c.day ?? 0)"
                case "hh": out += String(format: "%02ld", c.hour ?? 0)
                case "h": out += "\(c.hour ?? 0)"
                case "mm": out += String(format: "%02ld", c.minute ?? 0)
                case "m": out += "\(c.minute ?? 0)"
                case "ss": out += String(format: "%02ld", c.second ?? 0)
                case "s": out += "\(c.second ?? 0)"
                default: out += ns.substring(with: m.range)
                }
                last = m.range.location + m.range.length
            }
            out += ns.substring(from: last)
            s = out
        }
        return s
    }

    private func braceValue(_ inner: String, counter: Int) -> String? {
        var params: [String: String] = [:]
        for part in inner.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if let k = kv.first { params[k.lowercased()] = kv.count > 1 ? kv[1] : "" }
        }
        let alnum = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        func random(_ pool: ArraySlice<Character>, _ n: String?) -> String {
            let count = max(0, min(Int(n ?? "") ?? 8, 64))
            return String((0..<count).map { _ in pool.randomElement() ?? "x" })
        }
        if params["ruuidv4"] != nil { return UUID().uuidString.lowercased() }
        if let n = params["rstringalnum"] { return random(alnum[...], n) }
        if let n = params["rstringalpha"] { return random(alnum[0..<52], n) }
        if let n = params["rstringdigit"] { return random(alnum[52...], n) }
        guard enumerate else { return nil }
        let start = Int(params["start"] ?? "") ?? 0
        let step = Int(params["increment"] ?? "") ?? 1
        let pad = Int(params["padding"] ?? "") ?? 0
        let value = start + counter * step
        let digits = String(abs(value))
        let padded = digits.count < pad ? String(repeating: "0", count: pad - digits.count) + digits : digits
        return value < 0 ? "-" + padded : padded
    }

    private func applyCase(_ s: String) -> String {
        switch textCase {
        case .none: return s
        case .lower: return s.lowercased()
        case .upper: return s.uppercased()
        case .sentence:
            let lower = s.lowercased()
            guard let first = lower.first else { return lower }
            return first.uppercased() + lower.dropFirst()
        case .words: return s.capitalized
        }
    }
}

final class RenameTable: NSTableView {
    var onDropURLs: (([URL]) -> Void)?

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { return .copy }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { return .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                        options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        onDropURLs?(urls)
        return !urls.isEmpty
    }
}

final class RenameWindowController: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate,
                                    NSTextFieldDelegate {
    let engine = RenameEngine()
    var entries: [RenameEntry] = []
    var shown: [Int] = []          // 目前表格顯示的是 entries 的哪幾筆
    var lastUndo: [(from: URL, to: URL)] = []

    lazy var window: NSWindow = makeWindow()
    let searchField = NSTextField()
    let replaceField = NSTextField()
    let regexBox = NSButton(checkboxWithTitle: "使用正規表示式", target: nil, action: nil)
    let matchAllBox = NSButton(checkboxWithTitle: "全部取代", target: nil, action: nil)
    let caseBox = NSButton(checkboxWithTitle: "區分大小寫", target: nil, action: nil)
    let enumBox = NSButton(checkboxWithTitle: "啟用編號 ${}", target: nil, action: nil)
    let filesBox = NSButton(checkboxWithTitle: "檔案", target: nil, action: nil)
    let foldersBox = NSButton(checkboxWithTitle: "資料夾", target: nil, action: nil)
    let onlyChangedBox = NSButton(checkboxWithTitle: "只顯示會變更的", target: nil, action: nil)
    let scopePopup = NSPopUpButton()
    let casePopup = NSPopUpButton()
    let table = RenameTable()
    let statusLabel = NSTextField(labelWithString: "")
    let renameButton = NSButton(title: "重新命名", target: nil, action: nil)
    let undoButton = NSButton(title: "復原上次", target: nil, action: nil)

    func show(with urls: [URL]) {
        if !urls.isEmpty {
            entries = []
            add(urls)
        }
        activateMyToys()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(searchField)
        refresh()
    }

    func add(_ urls: [URL]) {
        let existing = Set(entries.map { $0.url.path })
        for u in urls where !existing.contains(u.path) {
            let values = try? u.resourceValues(forKeys: [.isDirectoryKey, .creationDateKey])
            entries.append(RenameEntry(url: u, isDir: values?.isDirectory ?? false,
                                       created: values?.creationDate ?? Date()))
        }
        entries.sort { $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending }
        refresh()
    }

    // MARK: 版面

    private func makeWindow() -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 560),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable],
                         backing: .buffered, defer: false)
        w.title = "批次重新命名"
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 640, height: 420)
        w.delegate = self
        w.center()

        searchField.placeholderString = "搜尋（留空 = 整個名稱）"
        replaceField.placeholderString = "取代為"
        for f in [searchField, replaceField] {
            f.delegate = self
            f.font = .systemFont(ofSize: 13)
        }

        for b in [regexBox, matchAllBox, caseBox, enumBox, filesBox, foldersBox, onlyChangedBox] {
            b.target = self
            b.action = #selector(optionChanged)
        }
        matchAllBox.state = .on
        enumBox.state = .on
        filesBox.state = .on
        foldersBox.state = .on

        scopePopup.addItems(withTitles: ["檔名＋副檔名", "只有檔名", "只有副檔名"])
        casePopup.addItems(withTitles: ["文字格式：不變", "全部小寫", "全部大寫", "第一個字大寫", "每個字首大寫"])
        for p in [scopePopup, casePopup] {
            p.target = self
            p.action = #selector(optionChanged)
            p.controlSize = .small
        }

        let help = NSTextField(wrappingLabelWithString:
            "可用：$1 $2（正規表示式群組）· ${start=1;increment=1;padding=3} 編號 · $YYYY $MM $DD $hh $mm $ss 建立日期 · ${rstringalnum=6} 隨機字串 · ${ruuidv4}")
        help.font = .systemFont(ofSize: 11)
        help.textColor = .secondaryLabelColor

        // 表格
        let checkCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("check"))
        checkCol.title = ""
        checkCol.width = 26
        checkCol.minWidth = 26
        checkCol.maxWidth = 26
        let oldCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("old"))
        oldCol.title = "原名稱"
        oldCol.width = 330
        let newCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("new"))
        newCol.title = "新名稱"
        newCol.width = 330
        for c in [checkCol, oldCol, newCol] { table.addTableColumn(c) }
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 22
        table.dataSource = self
        table.delegate = self
        table.registerForDraggedTypes([.fileURL])
        table.onDropURLs = { [weak self] urls in self?.add(urls) }
        if #available(macOS 11.0, *) { table.style = .inset }

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        let addButton = NSButton(title: "加入檔案…", target: self, action: #selector(addFiles))
        let clearButton = NSButton(title: "清除清單", target: self, action: #selector(clearList))
        renameButton.target = self
        renameButton.action = #selector(performRename)
        renameButton.keyEquivalent = "\r"
        undoButton.target = self
        undoButton.action = #selector(undoLast)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.font = .systemFont(ofSize: 12)

        func row(_ views: [NSView], spacing: CGFloat = 14) -> NSStackView {
            let s = NSStackView(views: views)
            s.orientation = .horizontal
            s.spacing = spacing
            s.alignment = .centerY
            return s
        }
        let fields = NSGridView(views: [
            [NSTextField(labelWithString: "搜尋"), searchField],
            [NSTextField(labelWithString: "取代為"), replaceField],
        ])
        fields.column(at: 0).xPlacement = .trailing
        fields.rowSpacing = 8
        fields.columnSpacing = 8
        let options1 = row([regexBox, matchAllBox, caseBox, enumBox])
        let options2 = row([NSTextField(labelWithString: "套用到"), scopePopup, casePopup,
                            NSTextField(labelWithString: "包含"), filesBox, foldersBox])
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bottom = row([addButton, clearButton, onlyChangedBox, statusLabel, spacer, undoButton, renameButton], spacing: 10)

        let main = NSStackView(views: [fields, options1, options2, help, scroll, bottom])
        main.orientation = .vertical
        main.alignment = .leading
        main.spacing = 10
        main.edgeInsets = NSEdgeInsets(top: 16, left: 18, bottom: 16, right: 18)
        main.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(main)
        w.contentView = content
        NSLayoutConstraint.activate([
            main.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            main.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            main.topAnchor.constraint(equalTo: content.topAnchor),
            main.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            fields.widthAnchor.constraint(equalTo: main.widthAnchor, constant: -36),
            searchField.widthAnchor.constraint(greaterThanOrEqualToConstant: 300),
            help.widthAnchor.constraint(equalTo: main.widthAnchor, constant: -36),
            scroll.widthAnchor.constraint(equalTo: main.widthAnchor, constant: -36),
            bottom.widthAnchor.constraint(equalTo: main.widthAnchor, constant: -36),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 200),
        ])
        help.preferredMaxLayoutWidth = 740
        return w
    }

    // MARK: 計算與更新

    func refresh() {
        engine.search = searchField.stringValue
        engine.replace = replaceField.stringValue
        engine.useRegex = regexBox.state == .on
        engine.matchAll = matchAllBox.state == .on
        engine.caseSensitive = caseBox.state == .on
        engine.enumerate = enumBox.state == .on
        engine.includeFiles = filesBox.state == .on
        engine.includeFolders = foldersBox.state == .on
        engine.scope = RenameScope(rawValue: scopePopup.indexOfSelectedItem) ?? .both
        engine.textCase = RenameCase(rawValue: casePopup.indexOfSelectedItem) ?? .none

        let error = engine.compute(&entries)
        let onlyChanged = onlyChangedBox.state == .on
        shown = entries.indices.filter { !onlyChanged || entries[$0].changed }
        table.reloadData()

        let ready = entries.filter { $0.changed && $0.problem == nil }.count
        let problems = entries.filter { $0.changed && $0.problem != nil }.count
        if let e = error {
            statusLabel.stringValue = e
            statusLabel.textColor = .systemRed
        } else if entries.isEmpty {
            statusLabel.stringValue = "把檔案拖進來，或在 Finder 選好檔案後按快捷鍵"
            statusLabel.textColor = .secondaryLabelColor
        } else {
            statusLabel.stringValue = "共 \(entries.count) 個，將重新命名 \(ready) 個" + (problems > 0 ? "（\(problems) 個有衝突會略過）" : "")
            statusLabel.textColor = problems > 0 ? .systemOrange : .secondaryLabelColor
        }
        renameButton.isEnabled = ready > 0
        undoButton.isEnabled = !lastUndo.isEmpty
    }

    func controlTextDidChange(_ obj: Notification) { refresh() }
    @objc func optionChanged() { refresh() }

    @objc func toggleRow(_ sender: NSButton) {
        let i = sender.tag
        guard i >= 0, i < entries.count else { return }
        entries[i].included = sender.state == .on
        refresh()
    }

    @objc func addFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.beginSheetModal(for: window) { [weak self] resp in
            if resp == .OK { self?.add(panel.urls) }
        }
    }

    @objc func clearList() {
        entries = []
        refresh()
    }

    @objc func performRename() {
        var done: [(from: URL, to: URL)] = []
        var failed = 0
        for i in entries.indices where entries[i].changed && entries[i].problem == nil {
            let from = entries[i].url
            let to = from.deletingLastPathComponent().appendingPathComponent(entries[i].newName)
            // 用 rename()：大小寫不同的改名也能成功
            if rename(from.path, to.path) == 0 {
                done.append((from: from, to: to))
                entries[i].url = to
            } else {
                failed += 1
            }
        }
        lastUndo = done
        refresh()
        Toast.show("已重新命名 \(done.count) 個" + (failed > 0 ? "，\(failed) 個失敗" : ""))
    }

    @objc func undoLast() {
        var restored = 0
        for step in lastUndo.reversed() {
            if rename(step.to.path, step.from.path) == 0 {
                restored += 1
                if let i = entries.firstIndex(where: { $0.url.path == step.to.path }) { entries[i].url = step.from }
            }
        }
        lastUndo = []
        refresh()
        Toast.show("已復原 \(restored) 個")
    }

    // MARK: 表格

    func numberOfRows(in tableView: NSTableView) -> Int { return shown.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < shown.count, let id = tableColumn?.identifier.rawValue else { return nil }
        let index = shown[row]
        let e = entries[index]
        switch id {
        case "check":
            let b = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggleRow(_:)))
            b.state = e.included ? .on : .off
            b.tag = index
            return b
        case "old":
            let t = NSTextField(labelWithString: (e.isDir ? "📁 " : "") + e.url.lastPathComponent)
            t.lineBreakMode = .byTruncatingMiddle
            return t
        default:
            let text = e.problem.map { "\(e.newName)　⚠️ \($0)" } ?? e.newName
            let t = NSTextField(labelWithString: text)
            t.lineBreakMode = .byTruncatingMiddle
            if e.problem != nil {
                t.textColor = .systemRed
            } else if e.changed {
                t.textColor = .controlAccentColor
                t.font = .systemFont(ofSize: 13, weight: .medium)
            } else {
                t.textColor = .tertiaryLabelColor
            }
            return t
        }
    }
}

