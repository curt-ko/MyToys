
// MARK: - 視窗：綠色按鈕先放大再全螢幕、並排視窗一起調整大小

func axFrame(_ w: AXUIElement) -> CGRect? {
    guard let pv = axValue(w, "AXPosition"), let sv = axValue(w, "AXSize"),
          CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID() else { return nil }
    var p = CGPoint.zero, s = CGSize.zero
    AXValueGetValue(pv as! AXValue, .cgPoint, &p)
    AXValueGetValue(sv as! AXValue, .cgSize, &s)
    return CGRect(origin: p, size: s)
}

/// 設定視窗位置大小（AX 座標：原點在主螢幕左上）
func axSetFrame(_ w: AXUIElement, _ r: CGRect) {
    var pos = r.origin
    var size = r.size
    if let pv = AXValueCreate(.cgPoint, &pos) { _ = AXUIElementSetAttributeValue(w, "AXPosition" as CFString, pv) }
    if let sv = AXValueCreate(.cgSize, &size) { _ = AXUIElementSetAttributeValue(w, "AXSize" as CFString, sv) }
    // 有些 App 縮放後會把位置推回去，再設一次
    if let pv = AXValueCreate(.cgPoint, &pos) { _ = AXUIElementSetAttributeValue(w, "AXPosition" as CFString, pv) }
}

/// Chrome 等 App 開了 AXEnhancedUserInterface 時，改大小會有動畫又慢；改的時候先暫時關掉
func withoutEnhancedUI(_ w: AXUIElement, _ body: () -> Void) {
    var pid: pid_t = 0
    AXUIElementGetPid(w, &pid)
    let app = AXUIElementCreateApplication(pid)
    let enhanced = (axValue(app, "AXEnhancedUserInterface") as? Bool) ?? false
    if enhanced { _ = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse) }
    body()
    if enhanced { _ = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }
}

/// 螢幕「可用範圍」（扣掉選單列和 Dock），轉成 AX 座標
func visibleFrameAX(containing r: CGRect) -> CGRect? {
    guard let mainH = NSScreen.screens.first?.frame.height else { return nil }
    let center = NSPoint(x: r.midX, y: mainH - r.midY)
    let screen = NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) } ?? NSScreen.main
    guard let vf = screen?.visibleFrame else { return nil }
    return CGRect(x: vf.minX, y: mainH - vf.maxY, width: vf.width, height: vf.height)
}

func normalWindows() -> [WinInfo] {
    let me = getpid()
    return onscreenWindows(names: false).filter { $0.layer == 0 && $0.pid != me && $0.alpha > 0
        && $0.bounds.width >= 100 && $0.bounds.height >= 80 }
}

// MARK: 綠色按鈕

enum GreenButton {
    static var swallowNextUp = false
    static var savedFrames: [CGWindowID: CGRect] = [:]

    /// 滑鼠按下時判斷是不是點在綠色按鈕上；是的話接手處理並吞掉這次點擊
    static func handleMouseDown(at p: CGPoint, flags: CGEventFlags, top: WinInfo?) -> Bool {
        guard Tool.windowZoom.isEnabled, let t = top else { return false }
        // 只有點在視窗左上角附近才去問按鈕是什麼（省效能）
        guard p.x - t.bounds.minX < 130, p.y - t.bounds.minY < 70 else { return false }
        let sys = AXUIElementCreateSystemWide()
        _ = AXUIElementSetMessagingTimeout(sys, 0.15)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(sys, Float(p.x), Float(p.y), &hit) == .success, let button = hit else { return false }
        let sub = (axValue(button, "AXSubrole") as? String) ?? ""
        guard sub == "AXFullScreenButton" || sub == "AXZoomButton" else { return false }
        if let enabled = axValue(button, "AXEnabled") as? Bool, !enabled { return false }
        guard let wv = axValue(button, "AXWindow"), CFGetTypeID(wv) == AXUIElementGetTypeID() else { return false }
        let window = wv as! AXUIElement
        // 已經是全螢幕：照系統原本的行為（離開全螢幕）
        if (axValue(window, "AXFullScreen") as? Bool) == true { return false }

        let restore = flags.contains(.maskAlternate)
        DispatchQueue.main.async { act(window, restore: restore) }
        swallowNextUp = true
        return true
    }

    private static func act(_ window: AXUIElement, restore: Bool) {
        guard let frame = axFrame(window), let target = visibleFrameAX(containing: frame) else { return }
        var wid: CGWindowID = 0
        _ = _AXUIElementGetWindow(window, &wid)

        // ⌥＋綠色按鈕：還原成放大前的大小
        if restore {
            if let old = savedFrames[wid] {
                withoutEnhancedUI(window) { axSetFrame(window, old) }
                savedFrames.removeValue(forKey: wid)
            }
            return
        }

        let alreadyMax = abs(frame.minX - target.minX) < 12 && abs(frame.minY - target.minY) < 12
            && abs(frame.width - target.width) < 24 && abs(frame.height - target.height) < 24
        if alreadyMax {
            // 第二下：真正的全螢幕
            _ = AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, kCFBooleanTrue)
        } else {
            // 第一下：放大到螢幕可用範圍，保留選單列和 Dock
            savedFrames[wid] = frame
            withoutEnhancedUI(window) { axSetFrame(window, target) }
        }
    }
}

// MARK: 並排視窗一起調整大小

final class LinkedResize {
    enum Edge { case left, right, top, bottom }

    static var current: LinkedResize?

    let dragged: AXUIElement
    let neighbor: AXUIElement
    let edge: Edge
    let gap: CGFloat
    let neighborStart: CGRect
    private var lastSet = CGRect.null
    private var timer: Timer?
    private var neighborApp: AXUIElement?
    private var neighborWasEnhanced = false

    private init(dragged: AXUIElement, neighbor: AXUIElement, edge: Edge, gap: CGFloat, neighborStart: CGRect) {
        self.dragged = dragged
        self.neighbor = neighbor
        self.edge = edge
        self.gap = gap
        self.neighborStart = neighborStart
    }

    /// 滑鼠按下時：如果按在視窗邊緣、而且旁邊緊貼著另一個視窗，就開始連動
    static func begin(at p: CGPoint, windows: [WinInfo]) {
        current?.finish()
        current = nil
        guard Tool.linkedResize.isEnabled,
              let w = windows.first(where: { $0.bounds.insetBy(dx: -8, dy: -8).contains(p) }) else { return }
        let b = w.bounds
        let grab: CGFloat = 8
        var edge: Edge?
        if abs(p.x - b.maxX) <= grab && p.y > b.minY && p.y < b.maxY { edge = .right }
        else if abs(p.x - b.minX) <= grab && p.y > b.minY && p.y < b.maxY { edge = .left }
        else if abs(p.y - b.maxY) <= grab && p.x > b.minX && p.x < b.maxX { edge = .bottom }
        else if abs(p.y - b.minY) <= 4 && p.x > b.minX && p.x < b.maxX { edge = .top }
        guard let e = edge else { return }

        func overlap(_ a0: CGFloat, _ a1: CGFloat, _ b0: CGFloat, _ b1: CGFloat) -> CGFloat {
            return max(0, min(a1, b1) - max(a0, b0))
        }
        var found: (WinInfo, CGFloat)?
        for n in windows where n.id != w.id {
            let nb = n.bounds
            switch e {
            case .right where abs(nb.minX - b.maxX) <= 24
                && overlap(nb.minY, nb.maxY, b.minY, b.maxY) > min(nb.height, b.height) * 0.5:
                found = (n, nb.minX - b.maxX)
            case .left where abs(b.minX - nb.maxX) <= 24
                && overlap(nb.minY, nb.maxY, b.minY, b.maxY) > min(nb.height, b.height) * 0.5:
                found = (n, b.minX - nb.maxX)
            case .bottom where abs(nb.minY - b.maxY) <= 24
                && overlap(nb.minX, nb.maxX, b.minX, b.maxX) > min(nb.width, b.width) * 0.5:
                found = (n, nb.minY - b.maxY)
            case .top where abs(b.minY - nb.maxY) <= 24
                && overlap(nb.minX, nb.maxX, b.minX, b.maxX) > min(nb.width, b.width) * 0.5:
                found = (n, b.minY - nb.maxY)
            default:
                continue
            }
            if found != nil { break }
        }
        guard let pair = found,
              let wAX = axWindow(pid: w.pid, id: w.id),
              let nAX = axWindow(pid: pair.0.pid, id: pair.0.id),
              let nFrame = axFrame(nAX) else { return }
        let session = LinkedResize(dragged: wAX, neighbor: nAX, edge: e, gap: pair.1, neighborStart: nFrame)
        session.start()
        current = session
    }

    private func start() {
        // 拖曳期間先關掉旁邊視窗的 AXEnhancedUserInterface，縮放才不會卡
        var pid: pid_t = 0
        AXUIElementGetPid(neighbor, &pid)
        let app = AXUIElementCreateApplication(pid)
        neighborApp = app
        neighborWasEnhanced = (axValue(app, "AXEnhancedUserInterface") as? Bool) ?? false
        if neighborWasEnhanced { _ = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse) }
        _ = AXUIElementSetMessagingTimeout(dragged, 0.05)
        _ = AXUIElementSetMessagingTimeout(neighbor, 0.05)
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.update() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func update() {
        guard let wf = axFrame(dragged) else { return }
        var nf = neighborStart
        switch edge {
        case .right:
            let left = wf.maxX + gap
            nf.origin.x = left
            nf.size.width = neighborStart.maxX - left
        case .left:
            nf.size.width = (wf.minX - gap) - neighborStart.minX
        case .bottom:
            let top = wf.maxY + gap
            nf.origin.y = top
            nf.size.height = neighborStart.maxY - top
        case .top:
            nf.size.height = (wf.minY - gap) - neighborStart.minY
        }
        guard nf.width >= 160, nf.height >= 100 else { return }
        if abs(nf.minX - lastSet.minX) < 1 && abs(nf.minY - lastSet.minY) < 1
            && abs(nf.width - lastSet.width) < 1 && abs(nf.height - lastSet.height) < 1 { return }
        lastSet = nf
        axSetFrame(neighbor, nf)
    }

    func finish() {
        timer?.invalidate()
        timer = nil
        update()
        if neighborWasEnhanced, let app = neighborApp {
            _ = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
    }

    static func end() {
        current?.finish()
        current = nil
    }
}

