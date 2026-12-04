// MARK: - 視窗置頂（原 PinTop）

func borderColor() -> NSColor {
    // borderColor：例如 "#FF6A00"；沒設定就用系統強調色
    guard var hex = defaults.string(forKey: "borderColor") else { return .controlAccentColor }
    hex = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
    guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return .controlAccentColor }
    return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
                   green: CGFloat((v >> 8) & 0xFF) / 255,
                   blue: CGFloat(v & 0xFF) / 255, alpha: 1)
}

// MARK: - 視窗資訊

struct WinInfo {
    let id: CGWindowID
    let pid: pid_t
    let bounds: CGRect       // CoreGraphics 座標：原點在主螢幕左上
    let layer: Int
    let alpha: Double
    let owner: String
    let title: String
}

func parseWindows(_ raw: CFArray?, names: Bool = true) -> [WinInfo] {
    guard let list = raw as? [[String: Any]] else { return [] }
    return list.compactMap { d in
        guard let idNum = d[kCGWindowNumber as String] as? NSNumber,
              let pidNum = d[kCGWindowOwnerPID as String] as? NSNumber,
              let layerNum = d[kCGWindowLayer as String] as? NSNumber,
              let b = d[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: b as CFDictionary) else { return nil }
        let alpha = (d[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
        return WinInfo(id: CGWindowID(idNum.uint32Value), pid: pid_t(pidNum.int32Value), bounds: rect,
                       layer: layerNum.intValue, alpha: alpha,
                       owner: names ? (d[kCGWindowOwnerName as String] as? String ?? "") : "",
                       title: names ? (d[kCGWindowName as String] as? String ?? "") : "")
    }
}

func onscreenWindows(names: Bool = true) -> [WinInfo] {
    return parseWindows(CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID),
                        names: names)
}

func windowInfo(_ id: CGWindowID) -> WinInfo? {
    return parseWindows(CGWindowListCopyWindowInfo(.optionIncludingWindow, id)).first
}

/// 螢幕上最前面的一般視窗（排除選單、Dock 和 PinTop 自己的外框）
func topmostNormalWindow(in list: [WinInfo]) -> WinInfo? {
    let me = getpid()
    return list.first { $0.layer == 0 && $0.pid != me && $0.alpha > 0
        && $0.bounds.width >= 50 && $0.bounds.height >= 50 }
}

/// 目前正在用的視窗
func focusedWindow() -> (CGWindowID, pid_t)? {
    guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return nil }
    let pid = app.processIdentifier
    let axApp = AXUIElementCreateApplication(pid)
    var value: CFTypeRef?
    if AXUIElementCopyAttributeValue(axApp, "AXFocusedWindow" as CFString, &value) == .success,
       let v = value, CFGetTypeID(v) == AXUIElementGetTypeID() {
        var id: CGWindowID = 0
        if _AXUIElementGetWindow(v as! AXUIElement, &id) == .success, id != 0 { return (id, pid) }
    }
    if let w = onscreenWindows().first(where: { $0.pid == pid && $0.layer == 0 && $0.bounds.width >= 50 }) {
        return (w.id, pid)
    }
    return nil
}

func axWindow(pid: pid_t, id: CGWindowID) -> AXUIElement? {
    let axApp = AXUIElementCreateApplication(pid)
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(axApp, "AXWindows" as CFString, &value) == .success,
          let windows = value as? [AXUIElement] else { return nil }
    for w in windows {
        var wid: CGWindowID = 0
        if _AXUIElementGetWindow(w, &wid) == .success, wid == id { return w }
    }
    return nil
}

/// 切回被釘選的原視窗
func bringToFront(pid: pid_t, id: CGWindowID) {
    if let w = axWindow(pid: pid, id: id) {
        _ = AXUIElementSetAttributeValue(w, "AXMinimized" as CFString, kCFBooleanFalse)
        _ = AXUIElementPerformAction(w, "AXRaise" as CFString)
        _ = AXUIElementSetAttributeValue(w, "AXMain" as CFString, kCFBooleanTrue)
    }
    _ = AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXFrontmost" as CFString, kCFBooleanTrue)
    NSRunningApplication(processIdentifier: pid)?.activate(options: [])
}

func cocoaRect(_ cg: CGRect) -> NSRect {
    let h = NSScreen.screens.first?.frame.height ?? 0
    return NSRect(x: cg.minX, y: h - cg.maxY, width: cg.width, height: cg.height)
}

func playSound(_ name: String) {
    guard boolSetting("sound", true) else { return }
    NSSound(named: NSSound.Name(name))?.play()
}

// MARK: - 浮動外框＋即時畫面

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { return false }
    override var canBecomeMain: Bool { return false }
}

final class OverlayView: NSView {
    let mirror = CALayer()
    let border = CALayer()
    let thickness: CGFloat
    var onClick: (() -> Void)?

    init(thickness: CGFloat, radius: CGFloat, color: NSColor, showBorder: Bool) {
        self.thickness = thickness
        super.init(frame: .zero)
        wantsLayer = true
        mirror.contentsGravity = .resize
        mirror.cornerRadius = radius
        mirror.masksToBounds = true
        mirror.isHidden = true
        border.borderWidth = thickness
        border.borderColor = color.cgColor
        border.cornerRadius = radius + thickness
        border.isHidden = !showBorder
        layer?.addSublayer(mirror)
        layer?.addSublayer(border)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        border.frame = bounds
        mirror.frame = bounds.insetBy(dx: thickness, dy: thickness)
        CATransaction.commit()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }
    override func mouseDown(with event: NSEvent) { onClick?() }
}

// MARK: - 一個被釘選的視窗

final class Pin: NSObject, SCStreamOutput, SCStreamDelegate {
    let windowID: CGWindowID
    let pid: pid_t
    let panel: OverlayPanel
    let view: OverlayView
    let thickness: CGFloat
    var stream: SCStream?
    var lastSize: CGSize = .zero
    var fps: Int32 = 2            // 省電：原視窗在最前面（看不到即時畫面）時只擷取 2 fps
    var label = ""
    var onStopped: ((Pin) -> Void)?
    private let captureQueue = DispatchQueue(label: "pintop.capture")

    init(windowID: CGWindowID, pid: pid_t) {
        self.windowID = windowID
        self.pid = pid
        let showBorder = boolSetting("showBorder", true)
        thickness = showBorder ? numberSetting("borderWidth", 4) : 0
        view = OverlayView(thickness: thickness, radius: numberSetting("cornerRadius", 12),
                           color: borderColor(), showBorder: showBorder)
        panel = OverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        super.init()
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.contentView = view
        view.onClick = { [weak self] in
            guard let self = self else { return }
            bringToFront(pid: self.pid, id: self.windowID)
        }
    }

    func start() {
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                guard let scWindow = content.windows.first(where: { $0.windowID == self.windowID }) else {
                    DispatchQueue.main.async { self.onStopped?(self) }
                    return
                }
                let filter = SCContentFilter(desktopIndependentWindow: scWindow)
                let s = SCStream(filter: filter, configuration: self.makeConfig(scWindow.frame.size), delegate: self)
                try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.captureQueue)
                try await s.startCapture()
                self.stream = s
            } catch {
                NSLog("PinTop: capture failed: \(error)")
                DispatchQueue.main.async { self.onStopped?(self) }
            }
        }
    }

    func stop() {
        stream?.stopCapture { _ in }
        stream = nil
        panel.orderOut(nil)
    }

    private func makeConfig(_ size: CGSize) -> SCStreamConfiguration {
        let c = SCStreamConfiguration()
        // 省電：解析度最多 2 倍、寬度最多 2560 px，夠清楚又不會吃太多效能
        var scale = min(NSScreen.main?.backingScaleFactor ?? 2, 2)
        if size.width * scale > 2560 { scale = 2560 / max(size.width, 1) }
        c.width = max(2, Int(size.width * scale))
        c.height = max(2, Int(size.height * scale))
        c.minimumFrameInterval = CMTime(value: 1, timescale: fps)
        c.showsCursor = false
        c.pixelFormat = kCVPixelFormatType_32BGRA
        c.queueDepth = 4
        return c
    }

    /// 每 0.05 秒呼叫一次：跟著原視窗移動、縮放，決定要不要顯示即時畫面
    func update(info: WinInfo, isFront: Bool) {
        // 一般更新不讀視窗標題（省效能），有標題資料時才更新選單裡顯示的名稱
        if !info.owner.isEmpty {
            label = info.title.isEmpty ? info.owner : "\(info.owner) — \(info.title)"
        }
        updateFrame(info.bounds)
        if info.bounds.size != lastSize {
            lastSize = info.bounds.size
            stream?.updateConfiguration(makeConfig(info.bounds.size)) { _ in }
        }
        // 原視窗在最前面：只留外框、滑鼠穿透；不在最前面：顯示即時畫面浮在最上層
        let showMirror = !isFront
        if view.mirror.isHidden == showMirror {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            view.mirror.isHidden = !showMirror
            CATransaction.commit()
            panel.ignoresMouseEvents = !showMirror
            panel.hasShadow = showMirror
            fps = showMirror ? 30 : 2
            stream?.updateConfiguration(makeConfig(lastSize)) { _ in }
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// 拖曳中只移動外框，不重設擷取（重設擷取很耗效能，等停下來再做）
    func updateFrame(_ bounds: CGRect) {
        let frame = cocoaRect(bounds).insetBy(dx: -thickness, dy: -thickness)
        if panel.frame != frame { panel.setFrame(frame, display: false) }
    }

    // ScreenCaptureKit 送來的畫面
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let statusRaw = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: statusRaw), status == .complete,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let surface = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue() else { return }
        DispatchQueue.main.async {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.view.mirror.contents = surface
            CATransaction.commit()
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.onStopped?(self) }
    }
}

