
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

    /// 除錯：記下這次點擊底下有哪些視窗、點到的是什麼元件
    static func debugClick(at p: CGPoint, top: WinInfo?) {
        guard (UserDefaults.standard.object(forKey: "debug") as? Bool) == true else { return }
        let me = getpid()
        let under = onscreenWindows(names: false).filter { $0.pid != me && $0.bounds.contains(p) }.prefix(4)
        let desc = under.map { w -> String in
            let bid = NSRunningApplication(processIdentifier: w.pid)?.bundleIdentifier ?? "pid\(w.pid)"
            return "[\(w.id) layer=\(w.layer) \(bid) \(Int(w.bounds.minX)),\(Int(w.bounds.minY)) \(Int(w.bounds.width))x\(Int(w.bounds.height))]"
        }.joined(separator: " ")
        let sys = AXUIElementCreateSystemWide()
        var hit: AXUIElement?
        var hitDesc = "AX 讀不到"
        if AXUIElementCopyElementAtPosition(sys, Float(p.x), Float(p.y), &hit) == .success, let h = hit {
            var hpid: pid_t = 0
            AXUIElementGetPid(h, &hpid)
            let role = (axValue(h, "AXRole") as? String) ?? "-"
            let sub = (axValue(h, "AXSubrole") as? String) ?? "-"
            let hb = NSRunningApplication(processIdentifier: hpid)?.bundleIdentifier ?? "pid\(hpid)"
            hitDesc = "\(role)/\(sub) \(hb)"
            if let wv = axValue(h, "AXWindow"), CFGetTypeID(wv) == AXUIElementGetTypeID() {
                let w = wv as! AXUIElement
                let title = (axValue(w, "AXTitle") as? String) ?? "-"
                let doc = (axValue(w, "AXDocument") as? String) ?? "-"
                let wsub = (axValue(w, "AXSubrole") as? String) ?? "-"
                hitDesc += " win[\(wsub) title=\(title) doc=\(doc) frame=\(axFrame(w).map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" } ?? "-")]"
            }
        }
        let topDesc = top.map { "\($0.id) layer=\($0.layer)" } ?? "nil"
        debugLog("點擊 \(Int(p.x)),\(Int(p.y)) top=\(topDesc) 底下=\(desc) 點到=\(hitDesc)")
    }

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
        // 影片播放器、預覽影片的視窗：照系統原本的行為，按一下直接全螢幕
        if isVideoWindow(window, pid: t.pid) { debugLog("綠色按鈕：影片視窗 → 交給系統"); return false }

        let restore = flags.contains(.maskAlternate)
        DispatchQueue.main.async { act(window, restore: restore) }
        swallowNextUp = true
        return true
    }

    /// 影片播放器（QuickTime、IINA、VLC…）
    static let videoPlayers: Set<String> = [
        "com.apple.QuickTimePlayerX", "com.apple.TV", "com.colliderli.iina", "org.videolan.vlc",
        "io.mpv", "com.movist.MovistPro", "com.cocoable.Movist", "com.firecore.infuse",
        "com.Eltima.ElmediaPlayer", "com.Eltima.ElmediaPlayer.MAS", "tv.plex.desktop", "com.plexapp.plexmediaplayer",
        "com.apple.quicklook.QuickLookUIService", "com.apple.quicklook.ui.helper",
    ]
    /// Finder 空白鍵預覽視窗的標題（各語言）
    static let quickLookTitles: Set<String> = ["快速查看", "快速查看器", "Quick Look", "快速查看（Quick Look）"]
    static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mkv", "avi", "webm", "wmv", "flv", "mts", "m2ts", "ts", "mxf", "mpg", "mpeg",
        "3gp", "hevc", "prores", "braw", "r3d",
    ]

    /// 這個視窗是不是在播放／預覽影片（影片播放器，或標題、文件是影片檔，例如 Finder 空白鍵預覽）
    static func isVideoWindow(_ window: AXUIElement, pid: pid_t) -> Bool {
        if let bid = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier, videoPlayers.contains(bid) {
            return true
        }
        // Finder 空白鍵預覽：標題是「快速查看」而不是檔名，用視窗類型認
        let title = (axValue(window, "AXTitle") as? String) ?? ""
        let subrole = (axValue(window, "AXSubrole") as? String) ?? ""
        if subrole == "Quick Look" || subrole == "AXQuickLookWindow" || quickLookTitles.contains(title) {
            return true
        }
        var names: [String] = []
        if !title.isEmpty { names.append(title) }
        if let doc = axValue(window, "AXDocument") as? String { names.append(doc) }
        for n in names {
            let trimmed = n.trimmingCharacters(in: .whitespaces)
            // 「clip.mov」「clip.mov — 已編輯」都算
            let first = trimmed.components(separatedBy: " — ").first ?? trimmed
            let ext = (first as NSString).pathExtension.lowercased()
            if videoExtensions.contains(ext) { return true }
        }
        return false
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
        debugLog("綠色按鈕 act frame=\(frame) target=\(target) alreadyMax=\(alreadyMax)")
        if alreadyMax {
            // 第二下：真正的全螢幕
            _ = AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, kCFBooleanTrue)
        } else {
            // 第一下：放大到螢幕可用範圍，保留選單列和 Dock
            savedFrames[wid] = frame
            withoutEnhancedUI(window) { axSetFrame(window, target) }
            debugLog("綠色按鈕 放大後 frame=\(axFrame(window).map { "\($0)" } ?? "-")")
        }
    }
}

// MARK: Chrome 按叉叉 = ⌘Q

enum ChromeQuit {
    static let chromeID = "com.google.Chrome"
    static var swallowNextUp = false

    /// 預設：開了好幾個視窗時，叉叉照常只關那一個；關到最後一個視窗才結束 Chrome
    static var onlyLastWindow: Bool { boolSetting("chromeQuit.onlyLast", true) }

    /// 滑鼠按下時判斷是不是點在 Chrome 的紅色叉叉上；是的話吞掉這次點擊，改成結束 Chrome
    static func handleMouseDown(at p: CGPoint, top: WinInfo?) -> Bool {
        guard Tool.chromeQuit.isEnabled, let t = top,
              let app = NSRunningApplication(processIdentifier: t.pid),
              app.bundleIdentifier == chromeID else { return false }
        // 只有點在視窗左上角附近才去問按鈕是什麼（省效能）
        guard p.x - t.bounds.minX < 90, p.y - t.bounds.minY < 60 else { return false }
        let sys = AXUIElementCreateSystemWide()
        _ = AXUIElementSetMessagingTimeout(sys, 0.15)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(sys, Float(p.x), Float(p.y), &hit) == .success, let button = hit else { return false }
        var pid: pid_t = 0
        AXUIElementGetPid(button, &pid)
        guard pid == t.pid, (axValue(button, "AXSubrole") as? String) == "AXCloseButton" else { return false }
        // 還有其他一般視窗（包含縮到 Dock、在其他桌面）就照常只關這個。
        // 安裝成 App 的網頁（YouTube、Google 雲端硬碟…）不算一般視窗
        if onlyLastWindow && chromeWindowCount(pid: pid) != 1 { return false }

        // 網頁 App 要靠 Chrome 才能跑：它們開著時改成隱藏 Chrome，點 Dock 圖示視窗和分頁就原樣回來
        let keepRunning = !chromeWindowIDs(pid: pid).webApp.isEmpty
        let window = axValue(button, "AXWindow").flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
        swallowNextUp = true
        DispatchQueue.main.async {
            if keepRunning { hide(app, window: window) } else { app.terminate() }   // 正常結束，跟 ⌘Q 一樣
        }
        return true
    }

    /// 安裝成 App 的網頁，每個都是獨立的程式，代號是 com.google.Chrome.app.<一串英文>
    static let webAppPrefix = "com.google.Chrome.app."

    /// 視窗清單：所有桌面的視窗，只算夠大的一般層視窗（排除提示框、選單、下拉等小視窗）
    private static func bigWindows(of pids: Set<pid_t>, in list: [[String: Any]]) -> [CGWindowID] {
        return list.compactMap { w in
            guard let pid = w[kCGWindowOwnerPID as String] as? Int, pids.contains(pid_t(pid)),
                  let id = w[kCGWindowNumber as String] as? Int,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let d = w[kCGWindowBounds as String] as? NSDictionary,
                  let b = CGRect(dictionaryRepresentation: d),
                  b.width >= 300, b.height >= 200 else { return nil }
            if let alpha = w[kCGWindowAlpha as String] as? Double, alpha <= 0 { return nil }
            return CGWindowID(id)
        }
    }

    /// 隱藏 Chrome；系統不讓隱藏的話，退而求其次縮到 Dock
    private static func hide(_ app: NSRunningApplication, window: AXUIElement?) {
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        let r = AXUIElementSetAttributeValue(axApp, "AXHidden" as CFString, kCFBooleanTrue)
        if r == .success {
            debugLog("Chrome 叉叉：網頁 App 開著 → 隱藏 Chrome")
            return
        }
        let m = window.map { AXUIElementSetAttributeValue($0, "AXMinimized" as CFString, kCFBooleanTrue) }
        debugLog("Chrome 叉叉：隱藏失敗 \(r.rawValue) → 縮到 Dock \(m.map { "\($0.rawValue)" } ?? "沒有視窗")")
    }

    /// 真的視窗一定屬於某個桌面空間（縮到 Dock 的也是）。網頁 App 在 Chrome 裡的分身、
    /// Chrome 內部用的空殼、剛關掉的視窗都不屬於任何空間。問不出來時當成真的（寧可不結束 Chrome）
    private static func isRealWindow(_ id: CGWindowID) -> Bool {
        guard let spaces = CGSCopySpacesForWindows(CGSMainConnectionID(), 7, [Int(id)] as CFArray)?.takeRetainedValue() else { return true }
        return CFArrayGetCount(spaces) > 0
    }

    /// normal：Chrome 的一般視窗；webApp：開著的網頁 App 視窗；ghost：不該算的隱形視窗
    static func chromeWindowIDs(pid: pid_t) -> (normal: Set<CGWindowID>, webApp: Set<CGWindowID>, ghost: Set<CGWindowID>) {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return ([], [], []) }
        let appPIDs = Set(NSWorkspace.shared.runningApplications
            .filter { ($0.bundleIdentifier ?? "").hasPrefix(webAppPrefix) }.map { $0.processIdentifier })
        let chrome = bigWindows(of: [pid], in: list)
        let normal = Set(chrome.filter { isRealWindow($0) })
        let webApp = Set(bigWindows(of: appPIDs, in: list).filter { isRealWindow($0) })
        return (normal, webApp, Set(chrome).subtracting(normal))
    }

    /// Chrome 有幾個一般視窗（不含網頁 App）。數不出來回傳 0（當成「不確定」，不結束 Chrome）
    private static func chromeWindowCount(pid: pid_t) -> Int {
        // 輔助使用：一般視窗（含縮到 Dock 的），但通常只看得到目前桌面，所以跟視窗清單合起來算
        let axApp = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(axApp, 0.15)
        guard let v = axValue(axApp, "AXWindows"), let windows = v as? [AXUIElement] else { return 0 }
        let found = chromeWindowIDs(pid: pid)
        var ids = found.normal
        var unknown = 0
        for w in windows where (axValue(w, "AXSubrole") as? String) == "AXStandardWindow" {
            var id: CGWindowID = 0
            if _AXUIElementGetWindow(w, &id) == .success, id != 0 {
                if !found.webApp.contains(id) && !found.ghost.contains(id) { ids.insert(id) }
            } else {
                unknown += 1
            }
        }
        debugLog("Chrome 叉叉：一般視窗=\(ids.sorted()) 不明=\(unknown) 網頁 App=\(found.webApp.sorted()) 隱形=\(found.ghost.sorted()) AX=\(windows.count)")
        return ids.count + unknown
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

