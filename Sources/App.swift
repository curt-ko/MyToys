
// MARK: - 設定視窗

/// 點一下開始錄製，按下新的快捷鍵組合
final class ShortcutRecorder: NSButton {
    let tool: Tool
    var onChange: (() -> Void)?
    private var monitor: Any?

    init(tool: Tool) {
        self.tool = tool
        super.init(frame: .zero)
        bezelStyle = .rounded
        target = self
        action = #selector(startRecording)
        updateTitle()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func updateTitle() {
        if let s = tool.shortcut {
            attributedTitle = spacedKeys(s.display, font: .monospacedSystemFont(ofSize: 13, weight: .medium),
                                         alignment: .center, kern: 2.5)
        } else {
            title = "未設定"
        }
    }

    @objc private func startRecording() {
        if monitor != nil { stopRecording(); return }
        title = "請按下快捷鍵…（Esc 取消）"
        HotKeys.unregisterAll()      // 錄製時先放開，免得觸發到舊的
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            let code = Int(event.keyCode)
            if code == kVK_Escape { self.stopRecording(); return nil }
            if code == kVK_Delete || code == kVK_ForwardDelete {
                self.tool.shortcut = nil
                self.stopRecording()
                return nil
            }
            let mods = Shortcut.carbonMods(event.modifierFlags)
            let isFKey = (Shortcut.keyNames[code] ?? "").hasPrefix("F")
            // 需要至少一個 ⌘ ⌃ ⌥（功能鍵除外），避免搶走一般打字
            guard isFKey || mods & (cmdKey | controlKey | optionKey) != 0 else { NSSound.beep(); return nil }
            self.tool.shortcut = Shortcut(keyCode: code, mods: mods)
            self.stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        updateTitle()
        HotKeys.registerAll()
        onChange?()
    }
}

final class SettingsWindowController: NSObject, NSWindowDelegate, NSTextViewDelegate {
    lazy var window: NSWindow = makeWindow()
    var onChange: (() -> Void)?
    weak var awake: AwakeTool?
    private var permissionLabels: [String: NSTextField] = [:]

    func show() {
        updatePermissions()
        presentWindow(window)
    }

    func windowDidBecomeKey(_ notification: Notification) { updatePermissions() }

    private func makeWindow() -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 640),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        w.title = "MyToys 設定"
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 520, height: 400)
        w.delegate = self
        w.center()

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let general = generalSection()
        stack.addArrangedSubview(general)
        general.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36).isActive = true

        for tool in Tool.allCases {
            let card = section(for: tool)
            stack.addArrangedSubview(card)
            card.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36).isActive = true
        }
        let perms = permissionSection()
        stack.addArrangedSubview(perms)
        perms.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36).isActive = true

        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(stack)
        let scroll = NSScrollView()
        scroll.documentView = doc
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        w.contentView = scroll
        let clip = scroll.contentView
        NSLayoutConstraint.activate([
            doc.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            doc.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            doc.topAnchor.constraint(equalTo: clip.topAnchor),
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            stack.topAnchor.constraint(equalTo: doc.topAnchor),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
        ])
        return w
    }

    private func box(_ views: [NSView]) -> NSView {
        let inner = NSStackView(views: views)
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = 8
        inner.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        inner.translatesAutoresizingMaskIntoConstraints = false
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
        card.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            inner.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            inner.topAnchor.constraint(equalTo: card.topAnchor),
            inner.bottomAnchor.constraint(equalTo: card.bottomAnchor),
        ])
        return card
    }

    private func labeledRow(_ label: String, _ control: NSView) -> NSStackView {
        let l = NSTextField(labelWithString: label)
        l.textColor = .secondaryLabelColor
        let s = NSStackView(views: [l, control])
        s.orientation = .horizontal
        s.spacing = 10
        s.alignment = .centerY
        return s
    }

    private func section(for tool: Tool) -> NSView {
        let icon = NSImageView(image: symbol(tool.symbolName, 18) ?? NSImage())
        icon.contentTintColor = .controlAccentColor
        let title = NSTextField(labelWithString: tool.title)
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        let toggle = NSSwitch()
        toggle.state = tool.isEnabled ? .on : .off
        toggle.target = self
        toggle.action = #selector(toggleTool(_:))
        toggle.identifier = NSUserInterfaceItemIdentifier(tool.rawValue)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let header = NSStackView(views: [icon, title, spacer, toggle])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 8

        let sub = NSTextField(wrappingLabelWithString: tool.subtitle)
        sub.font = .systemFont(ofSize: 12)
        sub.textColor = .secondaryLabelColor
        sub.preferredMaxLayoutWidth = 500

        var rows: [NSView] = [header, sub]
        if tool.usesHotkey {
            let rec = ShortcutRecorder(tool: tool)
            rec.onChange = { [weak self] in self?.onChange?() }
            let hint = NSTextField(labelWithString: "點一下再按新組合；按 ⌫ 清除")
            hint.font = .systemFont(ofSize: 11)
            hint.textColor = .tertiaryLabelColor
            let r = labeledRow("快捷鍵", rec)
            r.addArrangedSubview(hint)
            rows.append(r)
        }

        switch tool {
        case .clipboard:
            let b = NSButton(checkboxWithTitle: "Finder 裡 ⌘X → ⌘V 移動檔案（像 Windows 剪下）", target: self,
                             action: #selector(toggleFinderCut(_:)))
            b.state = boolSetting("clipboard.finderCut", true) ? .on : .off
            rows.append(b)
        case .pin:
            let well = NSColorWell()
            well.color = borderColor()
            well.target = self
            well.action = #selector(borderColorChanged(_:))
            well.translatesAutoresizingMaskIntoConstraints = false
            well.widthAnchor.constraint(equalToConstant: 44).isActive = true
            let width = NSPopUpButton()
            let widths = [2, 3, 4, 6, 8]
            width.addItems(withTitles: widths.map { "\($0) pt" })
            width.selectItem(at: widths.firstIndex(of: Int(numberSetting("borderWidth", 4))) ?? 2)
            width.target = self
            width.action = #selector(borderWidthChanged(_:))
            let showBorder = NSButton(checkboxWithTitle: "顯示外框", target: self, action: #selector(toggleShowBorder(_:)))
            showBorder.state = boolSetting("showBorder", true) ? .on : .off
            let sound = NSButton(checkboxWithTitle: "釘選時播放音效", target: self, action: #selector(toggleSound(_:)))
            sound.state = boolSetting("sound", true) ? .on : .off
            let r = labeledRow("外框", well)
            r.addArrangedSubview(width)
            r.addArrangedSubview(showBorder)
            rows.append(r)
            rows.append(sound)
            let note = NSTextField(wrappingLabelWithString: "原視窗不在最前面時，顯示的是即時畫面，點一下就會切回原視窗操作。設定會套用到之後新釘選的視窗。")
            note.font = .systemFont(ofSize: 11)
            note.textColor = .tertiaryLabelColor
            note.preferredMaxLayoutWidth = 500
            rows.append(note)
        case .ocr:
            let p = NSPopUpButton()
            p.addItems(withTitles: OCRLanguage.allCases.map { $0.title })
            p.selectItem(at: OCRLanguage.allCases.firstIndex(of: OCRLanguage.current) ?? 0)
            p.target = self
            p.action = #selector(ocrLanguageChanged(_:))
            rows.append(labeledRow("辨識語言", p))
        case .color:
            let p = NSPopUpButton()
            p.addItems(withTitles: ColorFormat.allCases.map { $0.title })
            p.selectItem(at: ColorFormat.allCases.firstIndex(of: ColorFormat.current) ?? 0)
            p.target = self
            p.action = #selector(colorFormatChanged(_:))
            rows.append(labeledRow("預設複製格式", p))
            let editor = NSButton(checkboxWithTitle: "取完顏色後顯示取色器視窗（各種格式、相近色、最近顏色）", target: self,
                                  action: #selector(toggleColorEditor(_:)))
            editor.state = boolSetting("color.openEditor", true) ? .on : .off
            rows.append(editor)
        case .rename:
            let note = NSTextField(wrappingLabelWithString: "也可以在 Finder 選好檔案後按右鍵 →「用 MyToys 批次重新命名」，或直接把檔案拖進視窗。用快捷鍵時，macOS 第一次會詢問是否允許 MyToys 控制 Finder，請按「好」。")
            note.font = .systemFont(ofSize: 11)
            note.textColor = .tertiaryLabelColor
            note.preferredMaxLayoutWidth = 500
            rows.append(note)
        case .awake:
            let ext = NSButton(checkboxWithTitle: "接上外接螢幕時自動保持清醒（拔掉後自動恢復）", target: self,
                               action: #selector(toggleAutoExternal(_:)))
            ext.state = boolSetting("awake.autoExternal", false) ? .on : .off
            rows.append(ext)
            let pw = NSButton(checkboxWithTitle: "接上電源時自動保持清醒（改用電池後自動恢復）", target: self,
                              action: #selector(toggleAutoPower(_:)))
            pw.state = boolSetting("awake.autoPower", false) ? .on : .off
            rows.append(pw)
            let b = NSButton(checkboxWithTitle: "保持螢幕開啟", target: self, action: #selector(toggleScreenOn(_:)))
            b.state = boolSetting("awake.keepScreenOn", false) ? .on : .off
            rows.append(b)
            let lidNote = NSTextField(wrappingLabelWithString: "想要蓋上螢幕也不休眠：從選單列 ☕️ 打開「蓋上螢幕也不休眠」（第一次需要輸入密碼，之後不用；用完記得關掉）。接著電源、外接螢幕和外接鍵盤滑鼠時，蓋上本來就不會休眠。")
            lidNote.font = .systemFont(ofSize: 11)
            lidNote.textColor = .tertiaryLabelColor
            lidNote.preferredMaxLayoutWidth = 500
            rows.append(lidNote)
        case .capsSwitch:
            let note = NSTextField(wrappingLabelWithString: "按了沒反應：登出再登入一次。或到 系統設定 › 鍵盤 › 鍵盤快速鍵 › 輸入方式，確認「選取輸入選單中的下一個輸入方式」是 F18（點欄位後按中/英鍵即可設定）。")
            note.font = .systemFont(ofSize: 11)
            note.textColor = .tertiaryLabelColor
            note.preferredMaxLayoutWidth = 500
            rows.append(note)
        case .halfwidth:
            let note = NSTextField(wrappingLabelWithString: "支援 Chrome、Edge、Arc 和 Slack、Notion 等 App。剪輯軟體時間軸上的 Shift 快捷鍵不受影響。數字鍵盤不能再拿來選候選字，請用上排數字鍵。")
            note.font = .systemFont(ofSize: 11)
            note.textColor = .tertiaryLabelColor
            note.preferredMaxLayoutWidth = 500
            rows.append(note)
        case .resize:
            let format = NSTextField(string: defaults.string(forKey: "resize.nameFormat") ?? "%1 (%2)")
            format.target = self
            format.action = #selector(resizeFormatChanged(_:))
            format.translatesAutoresizingMaskIntoConstraints = false
            format.widthAnchor.constraint(equalToConstant: 160).isActive = true
            let fmtHint = NSTextField(labelWithString: "%1 原檔名 %2 尺寸名稱 %3 寬 %4 高")
            fmtHint.font = .systemFont(ofSize: 11)
            fmtHint.textColor = .tertiaryLabelColor
            let r1 = labeledRow("檔名格式", format)
            r1.addArrangedSubview(fmtHint)
            rows.append(r1)

            let quality = NSPopUpButton()
            let qs = [60, 70, 80, 85, 90, 95, 100]
            quality.addItems(withTitles: qs.map { "\($0)" })
            quality.selectItem(at: qs.firstIndex(of: defaults.object(forKey: "resize.quality") as? Int ?? 90) ?? 4)
            quality.target = self
            quality.action = #selector(resizeQualityChanged(_:))
            let keep = NSButton(checkboxWithTitle: "保留原本的修改日期", target: self, action: #selector(toggleKeepDate(_:)))
            keep.state = boolSetting("resize.keepDate", false) ? .on : .off
            let r2 = labeledRow("JPEG／HEIC 品質", quality)
            r2.addArrangedSubview(keep)
            rows.append(r2)

            let presetsLabel = NSTextField(labelWithString: "預設尺寸（一行一個：名稱, 寬, 高；寬或高填 0 就依比例）")
            presetsLabel.textColor = .secondaryLabelColor
            rows.append(presetsLabel)
            let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 110))
            textView.string = defaults.string(forKey: "resize.presets") ?? defaultPresetsText
            textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            textView.isRichText = false
            textView.isAutomaticQuoteSubstitutionEnabled = false
            textView.delegate = self
            let tvScroll = NSScrollView()
            tvScroll.documentView = textView
            tvScroll.hasVerticalScroller = true
            tvScroll.borderType = .bezelBorder
            tvScroll.translatesAutoresizingMaskIntoConstraints = false
            tvScroll.widthAnchor.constraint(equalToConstant: 500).isActive = true
            tvScroll.heightAnchor.constraint(equalToConstant: 110).isActive = true
            rows.append(tvScroll)
        case .mouseScroll:
            let v = NSButton(checkboxWithTitle: "上下反向", target: self, action: #selector(toggleScrollVertical(_:)))
            v.state = scrollReverseVertical ? .on : .off
            let h = NSButton(checkboxWithTitle: "左右反向", target: self, action: #selector(toggleScrollHorizontal(_:)))
            h.state = scrollReverseHorizontal ? .on : .off
            let r = NSStackView(views: [v, h])
            r.orientation = .horizontal
            r.spacing = 16
            rows.append(r)
            let note = NSTextField(wrappingLabelWithString: "按著 ⇧ 左右捲動（例如 Premiere 時間軸）會跟著「上下反向」的設定，方向跟平常滾輪一致。以系統的「自然捲動」開著為前提（預設就是開著）。Magic Mouse 的觸控表面跟觸控板一樣不會被反轉。羅技等滑鼠如果已經在自家軟體設定過方向，請擇一使用。需要輔助使用權限。")
            note.font = .systemFont(ofSize: 11)
            note.textColor = .tertiaryLabelColor
            note.preferredMaxLayoutWidth = 500
            rows.append(note)
        case .appVolume:
            let only = NSButton(checkboxWithTitle: "只在接上外接螢幕時（沒接螢幕時音量鍵照常調系統音量）", target: self,
                                action: #selector(toggleAppVolumeExternal(_:)))
            only.state = AppVolume.shared.onlyWithExternal ? .on : .off
            rows.append(only)
            let note = NSTextField(wrappingLabelWithString: "調的是「現在正在出聲」的 App：好幾個同時出聲時優先最前面的，再來是最新開始播的。只有不支援的 App 在出聲（例如 Premiere、通話），或都沒有聲音時，音量鍵照常調系統音量（剛按暫停的 2 分鐘內仍調剛才那個 App）。⌥⇧＋音量鍵可以小步調整。第一次使用時 macOS 會詢問是否允許 MyToys 控制該 App；瀏覽器另外要在選單列「顯示方式 › 開發人員選項」勾選「允許 Apple 事件的 JavaScript」（Safari 在「開發」選單）。")
            note.font = .systemFont(ofSize: 11)
            note.textColor = .tertiaryLabelColor
            note.preferredMaxLayoutWidth = 500
            rows.append(note)
        case .chromeQuit:
            let b = NSButton(checkboxWithTitle: "只有剩最後一個視窗時才結束（取消勾選＝不管幾個視窗都直接結束 Chrome）",
                             target: self, action: #selector(toggleChromeQuitLastOnly(_:)))
            b.state = boolSetting("chromeQuit.onlyLast", true) ? .on : .off
            rows.append(b)
            let note = NSTextField(wrappingLabelWithString: "要讓分頁回來，Chrome 的「設定 › 起始畫面」要選「繼續瀏覽上次開啟的網頁」。需要輔助使用權限。")
            note.font = .systemFont(ofSize: 11)
            note.textColor = .tertiaryLabelColor
            note.preferredMaxLayoutWidth = 500
            rows.append(note)
        case .windowZoom, .linkedResize:
            let note = NSTextField(wrappingLabelWithString: "需要輔助使用權限。")
            note.font = .systemFont(ofSize: 11)
            note.textColor = .tertiaryLabelColor
            rows.append(note)
        case .shortcuts:
            let note = NSTextField(wrappingLabelWithString: "目前 App 的快捷鍵是從它的選單列讀出來的，需要輔助使用權限。")
            note.font = .systemFont(ofSize: 11)
            note.textColor = .tertiaryLabelColor
            note.preferredMaxLayoutWidth = 500
            rows.append(note)
        }
        return box(rows)
    }

    private func generalSection() -> NSView {
        let title = NSTextField(labelWithString: "一般")
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        let login = NSButton(checkboxWithTitle: "開機（登入）時自動啟動 MyToys", target: self,
                             action: #selector(toggleLaunchAtLogin(_:)))
        login.state = launchAtLogin() ? .on : .off
        let note = NSTextField(wrappingLabelWithString: "關掉後，下次登入不會自動開啟；需要時到「應用程式」資料夾打開 MyToys 即可。")
        note.font = .systemFont(ofSize: 11)
        note.textColor = .tertiaryLabelColor
        note.preferredMaxLayoutWidth = 500
        return box([title, login, note])
    }

    private func permissionSection() -> NSView {
        let title = NSTextField(labelWithString: "權限")
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        var rows: [NSView] = [title]
        let items: [(String, String, String)] = [
            ("ax", "輔助使用（剪貼簿自動貼上、Finder 剪下、視窗置頂）", "Privacy_Accessibility"),
            ("screen", "螢幕與系統錄音（視窗置頂、文字擷取）", "Privacy_ScreenCapture"),
        ]
        for (key, text, anchor) in items {
            let status = NSTextField(labelWithString: "")
            permissionLabels[key] = status
            let label = NSTextField(labelWithString: text)
            let open = NSButton(title: "打開設定", target: self, action: #selector(openPermission(_:)))
            open.identifier = NSUserInterfaceItemIdentifier(anchor)
            open.controlSize = .small
            let r = NSStackView(views: [status, label, open])
            r.orientation = .horizontal
            r.spacing = 8
            r.alignment = .centerY
            rows.append(r)
        }
        return box(rows)
    }

    func updatePermissions() {
        permissionLabels["ax"]?.stringValue = AXIsProcessTrusted() ? "✅" : "⚠️"
        permissionLabels["screen"]?.stringValue = CGPreflightScreenCaptureAccess() ? "✅" : "⚠️"
    }

    // MARK: 動作

    @objc func toggleTool(_ sender: NSSwitch) {
        guard let raw = sender.identifier?.rawValue, let tool = Tool(rawValue: raw) else { return }
        tool.isEnabled = sender.state == .on
        HotKeys.register(tool)
        onChange?()
    }

    @objc func toggleChromeQuitLastOnly(_ sender: NSButton) {
        defaults.set(sender.state == .on, forKey: "chromeQuit.onlyLast")
    }

    @objc func toggleFinderCut(_ sender: NSButton) {
        finderCutEnabled = sender.state == .on
        defaults.set(finderCutEnabled, forKey: "clipboard.finderCut")
    }

    @objc func toggleScrollVertical(_ sender: NSButton) {
        scrollReverseVertical = sender.state == .on
        defaults.set(scrollReverseVertical, forKey: "mouseScroll.vertical")
    }

    @objc func toggleScrollHorizontal(_ sender: NSButton) {
        scrollReverseHorizontal = sender.state == .on
        defaults.set(scrollReverseHorizontal, forKey: "mouseScroll.horizontal")
    }

    @objc func toggleAppVolumeExternal(_ sender: NSButton) {
        AppVolume.shared.onlyWithExternal = sender.state == .on
    }

    @objc func toggleLaunchAtLogin(_ sender: NSButton) {
        setLaunchAtLogin(sender.state == .on)
    }
    @objc func toggleShowBorder(_ sender: NSButton) { defaults.set(sender.state == .on, forKey: "showBorder") }
    @objc func toggleSound(_ sender: NSButton) { defaults.set(sender.state == .on, forKey: "sound") }

    @objc func borderColorChanged(_ sender: NSColorWell) {
        if let c = sender.color.usingColorSpace(.sRGB) {
            defaults.set(ColorFormat.hex.string(c), forKey: "borderColor")
        }
    }

    @objc func borderWidthChanged(_ sender: NSPopUpButton) {
        let widths = [2, 3, 4, 6, 8]
        defaults.set(Double(widths[max(0, sender.indexOfSelectedItem)]), forKey: "borderWidth")
    }

    @objc func ocrLanguageChanged(_ sender: NSPopUpButton) {
        OCRLanguage.current = OCRLanguage.allCases[max(0, sender.indexOfSelectedItem)]
    }

    @objc func colorFormatChanged(_ sender: NSPopUpButton) {
        ColorFormat.current = ColorFormat.allCases[max(0, sender.indexOfSelectedItem)]
        onChange?()
    }

    @objc func resizeFormatChanged(_ sender: NSTextField) {
        defaults.set(sender.stringValue, forKey: "resize.nameFormat")
    }

    @objc func resizeQualityChanged(_ sender: NSPopUpButton) {
        let qs = [60, 70, 80, 85, 90, 95, 100]
        defaults.set(qs[max(0, sender.indexOfSelectedItem)], forKey: "resize.quality")
    }

    @objc func toggleKeepDate(_ sender: NSButton) {
        defaults.set(sender.state == .on, forKey: "resize.keepDate")
    }

    /// 預設尺寸文字框：打字時就存
    func textDidChange(_ notification: Notification) {
        if let tv = notification.object as? NSTextView {
            defaults.set(tv.string, forKey: "resize.presets")
        }
    }

    @objc func toggleColorEditor(_ sender: NSButton) {
        defaults.set(sender.state == .on, forKey: "color.openEditor")
    }

    @objc func toggleAutoExternal(_ sender: NSButton) {
        if let a = awake {
            a.autoExternal = sender.state == .on
        } else {
            defaults.set(sender.state == .on, forKey: "awake.autoExternal")
        }
    }

    @objc func toggleAutoPower(_ sender: NSButton) {
        if let a = awake {
            a.autoPower = sender.state == .on
        } else {
            defaults.set(sender.state == .on, forKey: "awake.autoPower")
        }
    }

    @objc func toggleScreenOn(_ sender: NSButton) {
        if let a = awake {
            a.keepScreenOn = sender.state == .on
        } else {
            defaults.set(sender.state == .on, forKey: "awake.keepScreenOn")
        }
    }

    @objc func openPermission(_ sender: NSButton) {
        if let anchor = sender.identifier?.rawValue {
            if anchor == "Privacy_ScreenCapture" { CGRequestScreenCaptureAccess() }
            if anchor == "Privacy_Accessibility" {
                _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            }
            openPrivacyPane(anchor)
        }
    }
}

// MARK: - 選單列

final class MenuBarController: NSObject, NSMenuDelegate {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    unowned let app: AppDelegate

    init(app: AppDelegate) {
        self.app = app
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateIcon()
    }

    func updateIcon() {
        statusItem.button?.image = nutMenuIcon()
        statusItem.button?.toolTip = app.pins.pins.isEmpty ? "MyToys" : "MyToys（\(app.pins.pins.count) 個釘選視窗）"
    }

    private func item(_ title: String, _ action: Selector?, tool: Tool? = nil, symbolName: String? = nil) -> NSMenuItem {
        let m = NSMenuItem(title: title, action: action, keyEquivalent: "")
        m.target = self
        if let s = symbolName ?? tool?.symbolName { m.image = symbol(s, 14) }
        if let t = tool {
            m.isEnabled = t.isEnabled
            if let kv = t.shortcut?.menuKeyEquivalent {
                m.keyEquivalent = kv.0
                m.keyEquivalentModifierMask = kv.1
            }
        }
        return m
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false

        menu.addItem(item("快捷鍵一覽", #selector(openShortcuts), tool: .shortcuts))
        menu.addItem(.separator())
        menu.addItem(item("剪貼簿歷史", #selector(openClipboard), tool: .clipboard))
        menu.addItem(item("文字擷取", #selector(runOCR), tool: .ocr))
        menu.addItem(item("取色器", #selector(runColor), tool: .color))

        // 取色紀錄
        let historyItem = item("取色紀錄", nil, symbolName: "swatchpalette")
        let historyMenu = NSMenu()
        historyMenu.autoenablesItems = false
        let openEditor = NSMenuItem(title: "打開取色器視窗", action: #selector(openColorEditor), keyEquivalent: "")
        openEditor.target = self
        historyMenu.addItem(openEditor)
        historyMenu.addItem(.separator())
        let history = app.color.history
        if history.isEmpty {
            let none = NSMenuItem(title: "還沒有取過顏色", action: nil, keyEquivalent: "")
            none.isEnabled = false
            historyMenu.addItem(none)
        } else {
            for hex in history {
                guard let c = colorFromHex(hex) else { continue }
                let h = NSMenuItem(title: hex, action: nil, keyEquivalent: "")
                h.image = swatchImage(c)
                let formats = NSMenu()
                for f in ColorFormat.allCases {
                    let value = f.string(c)
                    let fm = NSMenuItem(title: "複製 \(value)", action: #selector(copyText(_:)), keyEquivalent: "")
                    fm.target = self
                    fm.representedObject = value
                    formats.addItem(fm)
                }
                h.submenu = formats
                historyMenu.addItem(h)
            }
            historyMenu.addItem(.separator())
            let clear = NSMenuItem(title: "清除取色紀錄", action: #selector(clearColors), keyEquivalent: "")
            clear.target = self
            historyMenu.addItem(clear)
        }
        historyItem.submenu = historyMenu
        historyItem.isEnabled = Tool.color.isEnabled
        menu.addItem(historyItem)

        menu.addItem(item("批次重新命名…", #selector(openRename), tool: .rename))
        menu.addItem(item("調整圖片大小…", #selector(openResizer), tool: .resize))

        // 視窗置頂
        let pinItem = item("視窗置頂", nil, tool: .pin)
        pinItem.keyEquivalent = ""
        let pinMenu = NSMenu()
        pinMenu.autoenablesItems = false
        let pinNow = NSMenuItem(title: "釘選／取消目前視窗", action: #selector(togglePin), keyEquivalent: "")
        pinNow.target = self
        if let kv = Tool.pin.shortcut?.menuKeyEquivalent {
            pinNow.keyEquivalent = kv.0
            pinNow.keyEquivalentModifierMask = kv.1
        }
        pinMenu.addItem(pinNow)
        if !app.pins.pins.isEmpty {
            pinMenu.addItem(.separator())
            for (id, pin) in app.pins.pins {
                let m = NSMenuItem(title: "取消釘選：\(pin.label)", action: #selector(unpinOne(_:)), keyEquivalent: "")
                m.target = self
                m.tag = Int(id)
                pinMenu.addItem(m)
            }
            let all = NSMenuItem(title: "全部取消釘選", action: #selector(unpinAll), keyEquivalent: "")
            all.target = self
            pinMenu.addItem(all)
        }
        pinItem.submenu = pinMenu
        menu.addItem(pinItem)

        menu.addItem(.separator())
        let settings = NSMenuItem(title: "設定…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let quit = NSMenuItem(title: "結束 MyToys", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    // 選單關上後才執行，避免跟選單本身搶焦點
    private func later(_ block: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: block)
    }

    @objc func openShortcuts() { later { self.app.cheatSheet.show() } }
    @objc func openClipboard() { later { self.app.clipboard.togglePanel() } }
    @objc func runOCR() { later { self.app.ocr.start() } }
    @objc func runColor() { later { self.app.color.start() } }
    @objc func openColorEditor() { later { self.app.colorEditor.showHistory() } }
    @objc func openRename() { later { self.app.openRename() } }
    @objc func openResizer() { later { self.app.openResizer() } }
    @objc func togglePin() { later { self.app.pins.toggleFocused() } }
    @objc func unpinOne(_ sender: NSMenuItem) { app.pins.unpin(CGWindowID(sender.tag)) }
    @objc func unpinAll() { app.pins.unpinAll() }
    @objc func copyText(_ sender: NSMenuItem) {
        if let s = sender.representedObject as? String {
            copyToPasteboard(s)
            Toast.show("已複製 \(s)", color: colorFromHex(s))
        }
    }
    @objc func clearColors() { app.color.clearHistory() }
    @objc func openSettings() { later { self.app.settings.show() } }
    @objc func quit() { NSApp.terminate(nil) }
}

// MARK: - 開機自動啟動（安裝時建立的 LaunchAgent）

let launchAgentURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/LaunchAgents/\(kBundleID).plist")

func launchAtLogin() -> Bool {
    guard let data = try? Data(contentsOf: launchAgentURL),
          let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
        return boolSetting("launchAtLogin", true)
    }
    return (plist["RunAtLoad"] as? Bool) ?? true
}

/// 只改「登入時要不要啟動」，不影響現在正在執行的 MyToys；安裝程式更新時也會沿用這個選擇
func setLaunchAtLogin(_ on: Bool) {
    defaults.set(on, forKey: "launchAtLogin")
    guard let data = try? Data(contentsOf: launchAgentURL),
          var plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
        Toast.show("找不到開機啟動設定，請重新執行安裝程式")
        return
    }
    plist["RunAtLoad"] = on
    if let out = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
        try? out.write(to: launchAgentURL, options: .atomic)
        Toast.show(on ? "已開啟：登入時會自動啟動 MyToys" : "已關閉：登入時不會自動啟動")
    }
}

// MARK: - Finder 右鍵選單（macOS 服務）

/// 對應 Info.plist 的 NSServices：在 Finder 選好檔案按右鍵 →「用 MyToys 批次重新命名」
final class ServiceProvider: NSObject {
    weak var app: AppDelegate?

    @objc(renameFiles:userData:error:)
    func renameFiles(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else {
            error.pointee = "沒有選取檔案" as NSString
            return
        }
        DispatchQueue.main.async {
            guard Tool.rename.isEnabled else {
                Toast.show("批次重新命名已在設定裡關閉")
                return
            }
            self.app?.rename.show(with: urls)
        }
    }

    @objc(resizeImages:userData:error:)
    func resizeImages(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        DispatchQueue.main.async {
            guard Tool.resize.isEnabled else {
                Toast.show("圖片縮放已在設定裡關閉")
                return
            }
            self.app?.resizer.show(with: urls)
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    let clipboard = ClipboardModule()
    let pins = PinManager()
    let ocr = TextExtractor()
    let color = ColorPickerTool()
    let awake = AwakeTool()
    let rename = RenameWindowController()
    let resizer = ImageResizerWindowController()
    let settings = SettingsWindowController()
    let cheatSheet = CheatSheetController()
    lazy var colorEditor = ColorEditorController(tool: color)
    var menuBar: MenuBarController?
    var awakeStatus: AwakeStatusController?
    let serviceProvider = ServiceProvider()
    var timers: [Timer] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: kBundleID)
            .filter { $0.processIdentifier != getpid() }
        if !others.isEmpty {
            // 已經在執行（例如在「應用程式」裡又雙擊了一次）：請正在執行的那個打開設定
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("com.curt.mytoys.showSettings"), object: nil, userInfo: nil, deliverImmediately: true)
            NSApp.terminate(nil)
            return
        }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.curt.mytoys.showSettings"), object: nil, queue: .main) { [weak self] _ in
            self?.settings.show()
        }

        // 標準編輯選單：讓批次重新命名、設定視窗裡的 ⌘C ⌘V ⌘A 正常運作
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "結束 MyToys", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "編輯")
        editMenu.addItem(withTitle: "復原", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "剪下", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷貝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "貼上", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全選", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        NSApp.mainMenu = mainMenu

        clipboard.start()
        settings.awake = awake

        let mb = MenuBarController(app: self)
        menuBar = mb
        let awakeIcon = AwakeStatusController(awake: awake)
        awakeStatus = awakeIcon
        pins.onChange = { [weak mb] in mb?.updateIcon() }
        pins.observeAppSwitch()
        awake.onChange = { [weak awakeIcon] in awakeIcon?.refresh() }
        settings.onChange = { [weak mb, weak awakeIcon, weak self] in
            mb?.updateIcon()
            awakeIcon?.refresh()
            if !Tool.awake.isEnabled { self?.awake.set(.off) }
            self?.syncCapsRemap()
            refreshEventTap()
        }
        awake.startWatching()
        AppVolume.shared.start()
        awake.refreshLidState()
        awakeIcon.refresh()
        startInputFix()
        color.onPicked = { [weak self] c in self?.colorEditor.show(c, copied: ColorFormat.current) }
        colorEditor.onOpenSettings = { [weak self] in self?.settings.show() }

        // Finder 右鍵選單的「用 MyToys 批次重新命名」
        serviceProvider.app = self
        NSApp.servicesProvider = serviceProvider
        NSUpdateDynamicServices()

        HotKeys.install()
        HotKeys.setHandler(.clipboard) { [weak self] in self?.clipboard.togglePanel() }
        HotKeys.setHandler(.pin) { [weak self] in self?.pins.toggleFocused() }
        HotKeys.setHandler(.ocr) { [weak self] in self?.ocr.start() }
        HotKeys.setHandler(.color) { [weak self] in self?.color.start() }
        HotKeys.setHandler(.rename) { [weak self] in self?.openRename() }
        HotKeys.setHandler(.shortcuts) { [weak self] in self?.cheatSheet.toggle() }
        HotKeys.setHandler(.resize) { [weak self] in self?.openResizer() }
        HotKeys.registerAll()

        // 輔助使用：剪貼簿自動貼上、Finder 剪下、視窗置頂
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        if !installEventTap() {
            timers.append(Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { timer in
                if installEventTap() { timer.invalidate() }
            })
        }

        // 第一次啟動時打開設定，讓使用者看到有哪些功能
        if !boolSetting("launchedBefore", false) {
            defaults.set(true, forKey: "launchedBefore")
            settings.show()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        awake.set(.off)
        pins.unpinAll()
        if isPrimary { clearCapsRemap() }
    }

    // MARK: 輸入法修正

    var isPrimary = false
    var signalSources: [DispatchSourceSignal] = []
    private var capsRemapped = false

    func syncCapsRemap() {
        if Tool.capsSwitch.isEnabled {
            applyCapsRemap()
            capsRemapped = true
        } else if capsRemapped {
            clearCapsRemap()
            capsRemapped = false
        }
    }

    func startInputFix() {
        isPrimary = true
        syncCapsRemap()

        // 中/英鍵改成 F18 的設定，在喚醒、接上螢幕／擴充座、解鎖時重新套用；另外每 10 分鐘保底一次
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.syncCapsRemap()
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.syncCapsRemap() }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.syncCapsRemap()
        }
        let backup = Timer(timeInterval: 600, repeats: true) { [weak self] _ in self?.syncCapsRemap() }
        backup.tolerance = 120
        RunLoop.main.add(backup, forMode: .common)
        timers.append(backup)

        // 被 launchctl 停掉時也要把鍵盤還原
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler {
                clearCapsRemap()
                exit(0)
            }
            src.resume()
            signalSources.append(src)
        }

        // 切到 Chrome／Electron App 時先開好輔助使用介面，半形修正第一個字就能生效
        if let front = NSWorkspace.shared.frontmostApplication { enableAX(for: front) }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            guard Tool.halfwidth.isEnabled else { return }
            if let a = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                enableAX(for: a)
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { note in
            if let a = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                axEnabledPIDs.remove(a.processIdentifier)
            }
        }
    }

    /// Finder 在最前面就讀取選取的圖片，否則打開空白視窗（可以拖圖片進來）
    func openResizer() {
        guard Tool.resize.isEnabled else { return }
        var urls: [URL] = []
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" {
            urls = finderSelection()
        }
        resizer.show(with: urls)
    }

    /// Finder 在最前面就讀取選取的檔案，否則打開空白視窗（可以拖檔案進來）
    func openRename() {
        guard Tool.rename.isEnabled else { return }
        var urls: [URL] = []
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" {
            urls = finderSelection()
        }
        rename.show(with: urls)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
