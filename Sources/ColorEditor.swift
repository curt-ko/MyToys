
// MARK: - 取色器編輯視窗（參考 PowerToys Color Picker 的版面，macOS 視覺風格）

final class EditorPanel: NSPanel {
    override var canBecomeKey: Bool { return true }
    override func cancelOperation(_ sender: Any?) { close() }
}

/// 圓形色票按鈕（最近取過的顏色）
final class SwatchButton: NSButton {
    let color: NSColor
    let hex: String
    var isCurrent = false { didSet { needsDisplay = true } }

    init(color: NSColor, hex: String) {
        self.color = color
        self.hex = hex
        super.init(frame: NSRect(x: 0, y: 0, width: 26, height: 26))
        isBordered = false
        title = ""
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 26).isActive = true
        heightAnchor.constraint(equalToConstant: 26).isActive = true
        toolTip = hex
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        let inset: CGFloat = isCurrent ? 4 : 2
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: inset, dy: inset))
        color.setFill()
        circle.fill()
        NSColor.black.withAlphaComponent(0.18).setStroke()
        circle.lineWidth = 1
        circle.stroke()
        if isCurrent {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
            NSColor.controlAccentColor.setStroke()
            ring.lineWidth = 2
            ring.stroke()
        }
    }
}

/// 左側色條的一格（點了就選那個相近色）
final class ShadeButton: NSButton {
    let color: NSColor

    init(color: NSColor) {
        self.color = color
        super.init(frame: .zero)
        isBordered = false
        title = ""
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        toolTip = ColorFormat.hex.string(color)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var wantsUpdateLayer: Bool { return true }
    override func updateLayer() { layer?.backgroundColor = color.cgColor }
}

final class ColorEditorController: NSObject, NSWindowDelegate {
    let tool: ColorPickerTool
    var onOpenSettings: (() -> Void)?
    private(set) var current = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

    private var panel: EditorPanel!
    private let swatchRow = NSStackView()
    private let strip = NSStackView()
    private let preview = NSView()
    private var valueFields: [ColorFormat: NSTextField] = [:]
    private var copyButtons: [ColorFormat: NSButton] = [:]

    init(tool: ColorPickerTool) {
        self.tool = tool
        super.init()
        build()
    }

    // MARK: 版面

    private func build() {
        let p = EditorPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 360),
                            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        p.title = "取色器"
        p.titlebarAppearsTransparent = true
        p.isFloatingPanel = true
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.isMovableByWindowBackground = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.delegate = self
        panel = p

        let bg = NSVisualEffectView()
        bg.material = .popover
        bg.state = .active
        bg.blendingMode = .behindWindow
        p.contentView = bg

        // 上排：吸取按鈕＋最近的顏色＋設定
        let pick = NSButton(title: "吸取", image: symbol("eyedropper", 13) ?? NSImage(),
                            target: self, action: #selector(pickAgain))
        pick.imagePosition = .imageLeading
        pick.bezelStyle = .rounded
        pick.controlSize = .large
        pick.toolTip = "再取一個顏色"
        swatchRow.orientation = .horizontal
        swatchRow.spacing = 6
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let gear = iconButton("gearshape", "取色器設定", self, #selector(openSettings))
        gear.image = symbol("gearshape", 15)
        let top = NSStackView(views: [pick, swatchRow, spacer, gear])
        top.orientation = .horizontal
        top.alignment = .centerY
        top.spacing = 12

        let divider = NSBox()
        divider.boxType = .separator

        // 左：相近色色條（上淺下深）
        strip.orientation = .vertical
        strip.spacing = 0
        strip.distribution = .fillEqually
        strip.wantsLayer = true
        strip.layer?.cornerRadius = 8
        strip.layer?.masksToBounds = true
        strip.layer?.borderWidth = 1
        strip.layer?.borderColor = NSColor.separatorColor.cgColor

        // 右：大色塊＋各種格式
        preview.wantsLayer = true
        preview.layer?.cornerRadius = 8
        preview.layer?.borderWidth = 1
        preview.layer?.borderColor = NSColor.separatorColor.cgColor
        var rows: [NSView] = [preview]
        for f in ColorFormat.allCases { rows.append(formatRow(f)) }
        let formats = NSStackView(views: rows)
        formats.orientation = .vertical
        formats.alignment = .leading
        formats.spacing = 8

        let body = NSStackView(views: [strip, formats])
        body.orientation = .horizontal
        body.alignment = .top
        body.spacing = 14

        let main = NSStackView(views: [top, divider, body])
        main.orientation = .vertical
        main.alignment = .leading
        main.spacing = 12
        main.edgeInsets = NSEdgeInsets(top: 36, left: 16, bottom: 16, right: 16)
        main.translatesAutoresizingMaskIntoConstraints = false
        bg.addSubview(main)
        NSLayoutConstraint.activate([
            main.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            main.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            main.topAnchor.constraint(equalTo: bg.topAnchor),
            main.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
            bg.widthAnchor.constraint(equalToConstant: 420),
            top.widthAnchor.constraint(equalTo: main.widthAnchor, constant: -32),
            divider.widthAnchor.constraint(equalTo: main.widthAnchor, constant: -32),
            body.widthAnchor.constraint(equalTo: main.widthAnchor, constant: -32),
            strip.widthAnchor.constraint(equalToConstant: 34),
            strip.heightAnchor.constraint(equalTo: formats.heightAnchor),
            preview.heightAnchor.constraint(equalToConstant: 40),
            preview.widthAnchor.constraint(equalTo: formats.widthAnchor),
        ])
    }

    private func formatRow(_ f: ColorFormat) -> NSView {
        let label = NSTextField(labelWithString: f == .hsb ? "HSB" : f.title)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .secondaryLabelColor
        let value = NSTextField(labelWithString: "")
        value.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        value.isSelectable = true
        valueFields[f] = value
        let copy = iconButton("doc.on.doc", "複製", self, #selector(copyFormat(_:)))
        copy.image = symbol("doc.on.doc", 14)
        copy.identifier = NSUserInterfaceItemIdentifier(f.rawValue)
        copyButtons[f] = copy

        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 8
        card.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.055).cgColor
        for v in [label, value, copy] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(v)
        }
        card.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: 40),
            card.widthAnchor.constraint(equalToConstant: 324),
            label.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            label.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            label.widthAnchor.constraint(equalToConstant: 48),
            value.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 8),
            value.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            value.trailingAnchor.constraint(lessThanOrEqualTo: copy.leadingAnchor, constant: -8),
            copy.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
            copy.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            copy.widthAnchor.constraint(equalToConstant: 28),
            copy.heightAnchor.constraint(equalToConstant: 28),
        ])
        return card
    }

    // MARK: 顯示

    /// 取完顏色後呼叫：顯示視窗，並標示已自動複製的格式
    func show(_ color: NSColor, copied: ColorFormat? = nil) {
        current = color
        refresh()
        if !panel.isVisible {
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
            let size = panel.frame.size
            var origin = NSPoint(x: mouse.x + 20, y: mouse.y - size.height - 20)
            if let vf = screen?.visibleFrame {
                origin.x = min(max(origin.x, vf.minX + 8), vf.maxX - size.width - 8)
                origin.y = min(max(origin.y, vf.minY + 8), vf.maxY - size.height - 8)
            }
            panel.setFrameOrigin(origin)
        }
        panel.makeKeyAndOrderFront(nil)
        if let f = copied { flash(f) }
    }

    func showHistory() {
        if let hex = tool.history.first, let c = colorFromHex(hex) {
            show(c)
        } else {
            tool.start()
        }
    }

    private func refresh() {
        let hex = ColorFormat.hex.string(current)
        for f in ColorFormat.allCases { valueFields[f]?.stringValue = f.string(current) }
        preview.layer?.backgroundColor = current.cgColor

        // 最近的顏色（最新的在左邊，最多 8 個）
        for v in swatchRow.arrangedSubviews { swatchRow.removeView(v) }
        for h in tool.history.prefix(8) {
            guard let c = colorFromHex(h) else { continue }
            let b = SwatchButton(color: c, hex: h)
            b.isCurrent = h == hex
            b.target = self
            b.action = #selector(selectSwatch(_:))
            let menu = NSMenu()
            let copy = NSMenuItem(title: "複製 \(h)", action: #selector(copySwatch(_:)), keyEquivalent: "")
            copy.target = self
            copy.representedObject = h
            let remove = NSMenuItem(title: "從紀錄刪除", action: #selector(removeSwatch(_:)), keyEquivalent: "")
            remove.target = self
            remove.representedObject = h
            menu.addItem(copy)
            menu.addItem(remove)
            b.menu = menu          // 右鍵：複製／刪除
            swatchRow.addArrangedSubview(b)
        }

        // 相近色：上面越來越淺、下面越來越深，中間是目前的顏色
        for v in strip.arrangedSubviews { strip.removeView(v) }
        let fractions: [(CGFloat, NSColor)] = [(0.75, .white), (0.5, .white), (0.25, .white), (0, .white),
                                              (0.25, .black), (0.5, .black), (0.75, .black)]
        for (amount, toward) in fractions {
            let c = (amount == 0 ? current : current.blended(withFraction: amount, of: toward) ?? current)
                .usingColorSpace(.sRGB) ?? current
            let b = ShadeButton(color: c)
            b.target = self
            b.action = #selector(selectShade(_:))
            strip.addArrangedSubview(b)
            b.widthAnchor.constraint(equalTo: strip.widthAnchor).isActive = true
        }
    }

    private func flash(_ f: ColorFormat) {
        guard let b = copyButtons[f] else { return }
        b.image = symbol("checkmark", 14, .semibold)
        b.contentTintColor = .systemGreen
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            b.image = symbol("doc.on.doc", 14)
            b.contentTintColor = .secondaryLabelColor
        }
    }

    // MARK: 動作

    @objc private func copyFormat(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let f = ColorFormat(rawValue: raw) else { return }
        copyToPasteboard(f.string(current))
        flash(f)
    }

    @objc private func selectSwatch(_ sender: SwatchButton) {
        current = sender.color
        refresh()
    }

    @objc private func selectShade(_ sender: ShadeButton) {
        current = sender.color
        tool.add(sender.color)     // 跟 PowerToys 一樣：選了相近色就加入紀錄
        refresh()
    }

    @objc private func copySwatch(_ sender: NSMenuItem) {
        if let h = sender.representedObject as? String { copyToPasteboard(h) }
    }

    @objc private func removeSwatch(_ sender: NSMenuItem) {
        guard let h = sender.representedObject as? String else { return }
        tool.remove(h)
        refresh()
    }

    @objc private func pickAgain() {
        tool.start()
    }

    @objc private func openSettings() {
        onOpenSettings?()
    }
}

