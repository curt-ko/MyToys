
// MARK: - 文字擷取（Text Extractor）：先凍結整個畫面、辨識全部文字，再用游標選取

struct OCRChar {
    let range: Range<String.Index>
    let box: CGRect          // 正規化座標（0～1，原點在左下）
}

struct OCRLine {
    let text: String
    let box: CGRect          // 正規化座標
    let chars: [OCRChar]
}

/// 圓角不能超過寬高的一半，不然 CoreGraphics 會出錯
func addSafeRoundedRect(_ path: CGMutablePath, _ rect: CGRect, _ radius: CGFloat) {
    guard rect.width > 0, rect.height > 0 else { return }
    let r = max(0, min(radius, rect.width / 2 - 0.01, rect.height / 2 - 0.01))
    if r > 0 {
        path.addRoundedRect(in: rect, cornerWidth: r, cornerHeight: r)
    } else {
        path.addRect(rect)
    }
}

struct TextPos: Comparable {
    let line: Int
    let char: Int
    static func < (a: TextPos, b: TextPos) -> Bool {
        return a.line != b.line ? a.line < b.line : a.char < b.char
    }
}

/// 辨識整張圖，回傳每一行文字和每個字的位置
func recognizeLines(_ image: CGImage) -> [OCRLine] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    request.recognitionLanguages = OCRLanguage.current.codes
    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    do { try handler.perform([request]) } catch { return [] }

    var lines: [OCRLine] = []
    for obs in request.results ?? [] {
        guard let cand = obs.topCandidates(1).first else { continue }
        let text = cand.string
        let lineBox = obs.boundingBox
        let count = text.count
        var chars: [OCRChar] = []
        var i = text.startIndex
        var n = 0
        while i < text.endIndex {
            let next = text.index(after: i)
            let r = i..<next
            if !text[r].trimmingCharacters(in: .whitespaces).isEmpty {
                var box: CGRect
                if let b = try? cand.boundingBox(for: r)?.boundingBox, b.width > 0 {
                    box = b
                } else {
                    // 拿不到單字位置時，依字數平均分配
                    let w = lineBox.width / CGFloat(max(count, 1))
                    box = CGRect(x: lineBox.minX + w * CGFloat(n), y: lineBox.minY, width: w, height: lineBox.height)
                }
                chars.append(OCRChar(range: r, box: box))
            }
            i = next
            n += 1
        }
        if !chars.isEmpty { lines.append(OCRLine(text: text, box: lineBox, chars: chars)) }
    }
    // 閱讀順序：由上到下（同一列由左到右）
    lines.sort { a, b in
        if abs(a.box.midY - b.box.midY) > min(a.box.height, b.box.height) * 0.5 { return a.box.midY > b.box.midY }
        return a.box.minX < b.box.minX
    }
    return lines
}

final class OCROverlayView: NSView {
    var lines: [OCRLine] = [] { didSet { drawLineHints() } }
    var onFinish: ((String?) -> Void)?

    private let imageLayer = CALayer()
    private let dimLayer = CALayer()
    private let hintLayer = CAShapeLayer()
    private let selectionLayer = CAShapeLayer()
    private let rectLayer = CAShapeLayer()
    private let status = NSTextField(labelWithString: "")
    private let statusBox = NSVisualEffectView()

    private enum Mode { case none, text, rect }
    private var mode = Mode.none
    private var anchor: TextPos?
    private var head: TextPos?
    private var dragStart = NSPoint.zero
    private var moved = false
    private var rectSelection: [Int: (Int, Int)] = [:]   // 框選模式：每行選到的字（開始, 結束）

    init(frame: NSRect, image: CGImage) {
        super.init(frame: frame)
        wantsLayer = true
        imageLayer.contents = image
        imageLayer.contentsGravity = .resize
        dimLayer.backgroundColor = NSColor.black.withAlphaComponent(0.22).cgColor
        hintLayer.fillColor = NSColor.white.withAlphaComponent(0.10).cgColor
        hintLayer.strokeColor = NSColor.white.withAlphaComponent(0.35).cgColor
        hintLayer.lineWidth = 1
        selectionLayer.fillColor = NSColor.controlAccentColor.withAlphaComponent(0.45).cgColor
        rectLayer.fillColor = NSColor.controlAccentColor.withAlphaComponent(0.08).cgColor
        rectLayer.strokeColor = NSColor.controlAccentColor.cgColor
        rectLayer.lineWidth = 1.5
        rectLayer.lineDashPattern = [6, 4]
        for l in [imageLayer, dimLayer, hintLayer, selectionLayer, rectLayer] { layer?.addSublayer(l) }

        statusBox.material = .hudWindow
        statusBox.state = .active
        statusBox.blendingMode = .withinWindow
        statusBox.wantsLayer = true
        statusBox.layer?.cornerRadius = 10
        status.font = .systemFont(ofSize: 13, weight: .medium)
        status.textColor = .white
        status.stringValue = "辨識文字中…"
        for v in [statusBox, status] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
        }
        addSubview(statusBox)
        statusBox.addSubview(status)
        NSLayoutConstraint.activate([
            statusBox.centerXAnchor.constraint(equalTo: centerXAnchor),
            statusBox.topAnchor.constraint(equalTo: topAnchor, constant: 48),
            status.leadingAnchor.constraint(equalTo: statusBox.leadingAnchor, constant: 14),
            status.trailingAnchor.constraint(equalTo: statusBox.trailingAnchor, constant: -14),
            status.topAnchor.constraint(equalTo: statusBox.topAnchor, constant: 8),
            status.bottomAnchor.constraint(equalTo: statusBox.bottomAnchor, constant: -8),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in [imageLayer, dimLayer, hintLayer, selectionLayer, rectLayer] { l.frame = bounds }
        CATransaction.commit()
        drawLineHints()
    }

    func setStatus(_ text: String) { status.stringValue = text }

    // MARK: 座標

    private func viewRect(_ r: CGRect) -> CGRect {
        return CGRect(x: r.minX * bounds.width, y: r.minY * bounds.height,
                      width: r.width * bounds.width, height: r.height * bounds.height)
    }

    private func lineRect(_ i: Int) -> CGRect { return viewRect(lines[i].box) }

    /// 這個點在不在文字附近
    private func lineAt(_ p: NSPoint) -> Int? {
        for i in lines.indices where lineRect(i).insetBy(dx: -6, dy: -4).contains(p) { return i }
        return nil
    }

    /// 最接近這個點的字（拖曳到行外也能選）
    private func nearestPos(_ p: NSPoint) -> TextPos? {
        guard !lines.isEmpty else { return nil }
        var best = 0
        var bestDist = CGFloat.greatestFiniteMagnitude
        for i in lines.indices {
            let r = lineRect(i)
            let dy = p.y < r.minY ? r.minY - p.y : (p.y > r.maxY ? p.y - r.maxY : 0)
            let dx = p.x < r.minX ? r.minX - p.x : (p.x > r.maxX ? p.x - r.maxX : 0)
            let d = dy * 4 + dx      // 垂直距離比較重要
            if d < bestDist { bestDist = d; best = i }
        }
        let chars = lines[best].chars
        var ci = 0
        var cd = CGFloat.greatestFiniteMagnitude
        for (j, c) in chars.enumerated() {
            let d = abs(viewRect(c.box).midX - p.x)
            if d < cd { cd = d; ci = j }
        }
        return TextPos(line: best, char: ci)
    }

    // MARK: 繪製

    private func drawLineHints() {
        let path = CGMutablePath()
        for i in lines.indices {
            addSafeRoundedRect(path, lineRect(i).insetBy(dx: -3, dy: -2), 4)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hintLayer.path = path
        CATransaction.commit()
    }

    /// 回傳每行選到的範圍（開始字, 結束字）
    private func selectedRanges() -> [(Int, Int, Int)] {
        if mode == .rect {
            return rectSelection.keys.sorted().map { ($0, rectSelection[$0]!.0, rectSelection[$0]!.1) }
        }
        guard let a = anchor, let h = head else { return [] }
        let s = min(a, h), e = max(a, h)
        var out: [(Int, Int, Int)] = []
        for line in s.line...e.line {
            let first = line == s.line ? s.char : 0
            let last = line == e.line ? e.char : lines[line].chars.count - 1
            if first <= last { out.append((line, first, last)) }
        }
        return out
    }

    private func drawSelection() {
        let path = CGMutablePath()
        for (line, first, last) in selectedRanges() {
            let chars = lines[line].chars
            let lr = lineRect(line)
            let a = viewRect(chars[first].box), b = viewRect(chars[last].box)
            addSafeRoundedRect(path, CGRect(x: min(a.minX, b.minX) - 1, y: lr.minY - 1,
                                            width: max(a.maxX, b.maxX) - min(a.minX, b.minX) + 2, height: lr.height + 2), 3)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        selectionLayer.path = path
        CATransaction.commit()
    }

    private func selectedText() -> String {
        var parts: [String] = []
        for (line, first, last) in selectedRanges() {
            let l = lines[line]
            parts.append(String(l.text[l.chars[first].range.lowerBound..<l.chars[last].range.upperBound]))
        }
        return parts.joined(separator: "\n")
    }

    // MARK: 滑鼠

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        (lineAt(p) != nil ? NSCursor.iBeam : NSCursor.crosshair).set()
    }

    override func mouseDown(with event: NSEvent) {
        guard !lines.isEmpty else { return }
        let p = convert(event.locationInWindow, from: nil)
        dragStart = p
        moved = false
        rectSelection = [:]
        if event.modifierFlags.contains(.shift), mode == .text, anchor != nil {
            // ⇧＋點：延伸目前的選取
            head = nearestPos(p)
            moved = true
        } else if lineAt(p) != nil {
            // 從文字上開始拖 → 像一般選取文字
            mode = .text
            anchor = nearestPos(p)
            head = anchor
        } else {
            // 從空白處開始拖 → 框選範圍內的所有字
            mode = .rect
            anchor = nil
            head = nil
        }
        drawSelection()
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if hypot(p.x - dragStart.x, p.y - dragStart.y) > 3 { moved = true }
        switch mode {
        case .text:
            head = nearestPos(p)
        case .rect:
            let r = CGRect(x: min(p.x, dragStart.x), y: min(p.y, dragStart.y),
                           width: abs(p.x - dragStart.x), height: abs(p.y - dragStart.y))
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            rectLayer.path = CGPath(rect: r, transform: nil)
            CATransaction.commit()
            rectSelection = [:]
            for i in lines.indices {
                var first: Int? = nil, last: Int? = nil
                for (j, c) in lines[i].chars.enumerated() {
                    let cr = viewRect(c.box)
                    if r.contains(CGPoint(x: cr.midX, y: cr.midY)) {
                        if first == nil { first = j }
                        last = j
                    }
                }
                if let f = first, let l = last { rectSelection[i] = (f, l) }
            }
        case .none:
            break
        }
        drawSelection()
    }

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if mode == .text && !moved, let line = lineAt(p) {
            // 點一下（沒拖曳）→ 選整行
            anchor = TextPos(line: line, char: 0)
            head = TextPos(line: line, char: lines[line].chars.count - 1)
            drawSelection()
        }
        rectLayer.path = nil
        if selectedText().isEmpty {
            mode = .none
            anchor = nil
            head = nil
            drawSelection()
            setStatus(readyText)
        } else {
            // 選好了：等使用者按 ⌘C（可以重新選、或按住 ⇧ 延伸）
            setStatus("已選取 \(selectedText().count) 個字 · ⌘C 複製 · 重新拖曳可改選 · ⇧＋點可延伸 · Esc 取消")
        }
    }

    let readyText = "拖曳選取文字 · 點一下選整行 · 從空白處拖曳可框選 · ⌘A 全選 · ⌘C 複製 · Esc 取消"

    override func rightMouseDown(with event: NSEvent) { onFinish?(nil) }

    /// ⌘C／⌘A／Esc：從鍵盤攔截層直接送進來，不管鍵盤焦點在哪個視窗都有效
    func handleShortcut(key: Int, command: Bool) {
        if key == kVK_Escape {
            onFinish?(nil)
        } else if command && key == kVK_ANSI_A, !lines.isEmpty {
            mode = .text
            anchor = TextPos(line: 0, char: 0)
            head = TextPos(line: lines.count - 1, char: lines[lines.count - 1].chars.count - 1)
            drawSelection()
            setStatus("已選取全部 \(selectedText().count) 個字 · ⌘C 複製 · Esc 取消")
        } else if command && key == kVK_ANSI_C {
            let text = selectedText()
            if text.isEmpty { NSSound.beep() } else { onFinish?(text) }
        }
    }

    override func keyDown(with event: NSEvent) {
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let cmd = event.modifierFlags.contains(.command)
        if Int(event.keyCode) == kVK_Escape {
            onFinish?(nil)
        } else if cmd && chars == "a", !lines.isEmpty {
            // ⌘A：選取畫面上全部的文字
            mode = .text
            anchor = TextPos(line: 0, char: 0)
            head = TextPos(line: lines.count - 1, char: lines[lines.count - 1].chars.count - 1)
            drawSelection()
            setStatus("已選取全部 \(selectedText().count) 個字 · ⌘C 複製 · Esc 取消")
        } else if cmd && chars == "c" {
            // ⌘C：複製並關閉
            let text = selectedText()
            if text.isEmpty { NSSound.beep() } else { onFinish?(text) }
        } else {
            super.keyDown(with: event)
        }
    }

    /// ⌘C、⌘A 也可能先被當成選單快捷鍵，這裡一併攔下來
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if event.modifierFlags.contains(.command) && (chars == "c" || chars == "a") {
            keyDown(with: event)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// 文字擷取畫面開著時才有值；鍵盤攔截層用它把 ⌘C 等按鍵直接送過去
weak var activeOCROverlay: OCROverlayView?

final class TextExtractor {
    private var running = false
    private var panel: KeyPanel?

    func start() {
        guard Tool.ocr.isEnabled, !running else { return }
        guard ensureScreenCapture() else { return }
        running = true

        // 滑鼠所在的螢幕
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main,
              let mainHeight = NSScreen.screens.first?.frame.height else { running = false; return }
        let f = screen.frame
        let region = "\(Int(f.minX)),\(Int(mainHeight - f.maxY)),\(Int(f.width)),\(Int(f.height))"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mytoys-ocr-\(UUID().uuidString).png")

        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-R\(region)", "-t", "png", url.path]
            do {
                try p.run()
                p.waitUntilExit()
            } catch {}
            let image = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            try? FileManager.default.removeItem(at: url)

            DispatchQueue.main.async {
                guard let img = image else {
                    self.running = false
                    Toast.show("截圖失敗，請確認「螢幕與系統錄音」權限")
                    return
                }
                let view = self.showOverlay(on: screen, image: img)
                DispatchQueue.global(qos: .userInitiated).async {
                    let lines = recognizeLines(img)
                    DispatchQueue.main.async {
                        view.lines = lines
                        view.setStatus(lines.isEmpty ? "畫面上沒有辨識到文字（Esc 離開）" : view.readyText)
                    }
                }
            }
        }
    }

    private func showOverlay(on screen: NSScreen, image: CGImage) -> OCROverlayView {
        let p = KeyPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        p.level = .screenSaver
        p.isOpaque = true
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.acceptsMouseMovedEvents = true
        let view = OCROverlayView(frame: NSRect(origin: .zero, size: screen.frame.size), image: image)
        activeOCROverlay = view
        view.onFinish = { [weak self] text in self?.finish(text) }
        p.contentView = view
        p.setFrame(screen.frame, display: true)
        p.makeKeyAndOrderFront(nil)
        p.makeFirstResponder(view)
        panel = p
        NSCursor.crosshair.set()
        return view
    }

    private func finish(_ text: String?) {
        activeOCROverlay = nil
        panel?.orderOut(nil)
        panel = nil
        running = false
        NSCursor.arrow.set()
        guard let t = text, !t.isEmpty else { return }
        copyToPasteboard(t)
        Toast.show("已複製：\(t.replacingOccurrences(of: "\n", with: " "))")
    }
}

