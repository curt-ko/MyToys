
// MARK: - App 音量鍵：接上外接螢幕時，音量鍵改成調整目前 App 自己的音量（零延遲）
// 做法：直接請 App 調它自己的音量（YouTube 播放器、Spotify 的音量等），聲音沒有經過任何處理，所以不會延遲。

enum VolumeApp {
    case spotify, music, vlc
    case chromium(String)      // Chrome、Edge、Brave、Vivaldi
    case arc
    case safari

    static func from(_ bid: String) -> VolumeApp? {
        switch bid {
        case "com.spotify.client": return .spotify
        case "com.apple.Music": return .music
        case "org.videolan.vlc": return .vlc
        case "com.google.Chrome", "com.google.Chrome.beta", "com.microsoft.edgemac", "com.brave.Browser",
             "com.vivaldi.Vivaldi": return .chromium(bid)
        case "company.thebrowser.Browser": return .arc
        case "com.apple.Safari": return .safari
        default: return nil
        }
    }

    var isBrowser: Bool {
        switch self {
        case .chromium, .arc, .safari: return true
        default: return false
        }
    }
}

/// 在網頁裡調影片音量。YouTube 用它自己的播放器（音量條會跟著動、也會記住），其他網站直接調 video／audio
/// playingOnly：只在這個分頁「正在播放」時才調（沒在播回傳 -2），用來找出真正在放聲音的分頁
func volumeJavaScript(delta: Double, mute: Bool, playingOnly: Bool = false) -> String {
    let d = String(format: "%.4f", delta)
    let m = mute ? "true" : "false"
    let only = playingOnly ? "true" : "false"
    // 成功時回傳「音量＋Tab＋分頁標題」，提示上就能寫出是哪支影片
    return "(function(d,mute,only){var T=function(v){return v+String.fromCharCode(9)+document.title;};" +
        "var p=document.getElementById('movie_player');" +
        "if(p&&p.setVolume&&p.getVolume){" +
        "if(only&&p.getPlayerState&&p.getPlayerState()!==1){return -2;}" +
        "if(mute){if(p.isMuted()){p.unMute();}else{p.mute();}return T(p.isMuted()?0:Math.round(p.getVolume()));}" +
        "if(p.isMuted()){p.unMute();}" +
        "var nv=Math.max(0,Math.min(100,Math.round(p.getVolume()+d*100)));p.setVolume(nv);return T(nv);}" +
        "var m=Array.prototype.slice.call(document.querySelectorAll('video,audio'));" +
        "if(!m.length){return only?-2:-1;}" +
        "var pl=m.filter(function(e){return !e.paused;});" +
        "if(only&&!pl.length){return -2;}" +
        "var v=pl[0]||m[0];" +
        "if(mute){var mm=!v.muted;m.forEach(function(e){e.muted=mm;});return T(mm?0:Math.round(v.volume*100));}" +
        "var n=Math.max(0,Math.min(1,v.volume+d));" +
        "m.forEach(function(e){e.muted=false;e.volume=n;});return T(Math.round(n*100));" +
        "})(\(d),\(m),\(only))"
}

enum VolumeResult {
    case level(Int)            // 新的音量 0～100
    case mutedFrom(Int)        // 靜音了，原本是多少
    case noMedia               // 分頁裡沒有影片或音樂
    case jsDisabled            // 瀏覽器沒開「允許 Apple 事件中的 JavaScript」
    case notAuthorized         // 沒允許 MyToys 控制這個 App
    case timedOut              // App 沒回應
    case failed
}

let volumeSupportedBundles = ["com.spotify.client", "com.apple.Music", "org.videolan.vlc", "com.google.Chrome",
                              "com.google.Chrome.beta", "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi",
                              "company.thebrowser.Browser", "com.apple.Safari"]

final class AppVolume {
    static let shared = AppVolume()

    /// 這個 App 要透過哪個 App 調音量：支援的 App 就是自己；
    /// 從 Chrome／Edge／Brave「安裝成 App」的網頁（例如 Dock 上的 YouTube）交給它的瀏覽器
    static func controlBundle(for bid: String) -> String? {
        if VolumeApp.from(bid) != nil { return bid }
        for parent in ["com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi"]
            where bid.hasPrefix(parent + ".app.") {
            return parent
        }
        return nil
    }

    /// 現在「真的在出聲」的 App（macOS 14 以上可以問系統哪些程式正在輸出聲音；不影響聲音、不會延遲）
    static func playingBundles() -> Set<String> { return audioActivity().supported }

    /// supported：正在出聲、而且 MyToys 能調音量的 App；other：有沒有其他（不支援的）App 正在出聲
    static func audioActivity() -> (supported: Set<String>, other: Bool) {
        guard #available(macOS 14.2, *) else { return ([], false) }
        let system = AudioObjectID(kAudioObjectSystemObject)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return ([], false) }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return ([], false) }

        var result = Set<String>()
        var other = false
        let me = Bundle.main.bundleIdentifier ?? "com.curt.mytoys"
        for id in ids {
            var running: UInt32 = 0
            var rsize = UInt32(MemoryLayout<UInt32>.size)
            var raddr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningOutput,
                                                   mScope: kAudioObjectPropertyScopeGlobal,
                                                   mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(id, &raddr, 0, nil, &rsize, &running) == noErr, running != 0 else { continue }
            var bundleRef: Unmanaged<CFString>?
            var bsize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var baddr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID,
                                                   mScope: kAudioObjectPropertyScopeGlobal,
                                                   mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(id, &baddr, 0, nil, &bsize, &bundleRef) == noErr,
                  let bundle = bundleRef?.takeRetainedValue() else { continue }
            var raw = bundle as String
            // Chrome 等瀏覽器的聲音是由「Helper」程式發出的；Safari 是 WebKit
            if let r = raw.range(of: ".helper", options: .caseInsensitive) { raw = String(raw[..<r.lowerBound]) }
            if raw.lowercased().hasPrefix("com.apple.webkit") { raw = "com.apple.Safari" }
            if let match = volumeSupportedBundles.first(where: { $0.lowercased() == raw.lowercased() }) {
                result.insert(match)
            } else if raw != me, NSRunningApplication.runningApplications(withBundleIdentifier: raw)
                        .contains(where: { $0.activationPolicy == .regular }) {
                other = true      // 例如 Premiere、LINE 通話、Discord：沒辦法單獨調，交給系統音量
            }
        }
        return (result, other)
    }

    private let queue = DispatchQueue(label: "mytoys.appvolume")
    private var pending: (bid: String, delta: Double, mute: Bool)?
    private var busy = false
    private var lastTarget: String?
    private var lastDisplay: String?
    private var mutedFrom: [String: Int] = [:]
    private var swallowUps = false
    private var externalConnected = false
    private var lastHint: [String: Date] = [:]
    private var knownLevel: [String: Int] = [:]   // 每個 App 最後已知的音量，按下時先預測顯示，不用等 App 回應
    private var knownTitle: [String: String] = [:] // 正在播的影片／歌曲名稱
    private var lastUsed = Date.distantPast
    private var playStart: [String: Date] = [:]   // 每個 App 開始出聲的時間（找「最新開始播」的那個）
    private var watchedProcesses = Set<AudioObjectID>()

    var onlyWithExternal: Bool {
        get { return boolSetting("appVolume.onlyExternal", true) }
        set { defaults.set(newValue, forKey: "appVolume.onlyExternal") }
    }

    func start() {
        startAudioWatch()
        externalConnected = AppVolume.hasExternalDisplay()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.externalConnected = AppVolume.hasExternalDisplay()
        }
    }

    private func startAudioWatch() {
        guard #available(macOS 14.2, *) else { return }
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { [weak self] _, _ in
            self?.watchProcesses()
        }
        watchProcesses()
    }

    /// 每個發聲程式「開始／停止出聲」時通知我們，記下開始的時間
    private func watchProcesses() {
        guard #available(macOS 14.2, *) else { return }
        let system = AudioObjectID(kAudioObjectSystemObject)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return }
        watchedProcesses.formIntersection(ids)
        for id in ids where !watchedProcesses.contains(id) {
            var raddr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningOutput,
                                                   mScope: kAudioObjectPropertyScopeGlobal,
                                                   mElement: kAudioObjectPropertyElementMain)
            if AudioObjectAddPropertyListenerBlock(id, &raddr, .main, { [weak self] _, _ in self?.updatePlaying() }) == noErr {
                watchedProcesses.insert(id)
            }
        }
        updatePlaying()
    }

    private func updatePlaying() {
        let now = AppVolume.playingBundles()
        for b in now where playStart[b] == nil { playStart[b] = Date() }
        for b in Array(playStart.keys) where !now.contains(b) { playStart.removeValue(forKey: b) }
    }

    static func hasExternalDisplay() -> Bool {
        return NSScreen.screens.contains { screen in
            guard let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayIsBuiltin(CGDirectDisplayID(n.uint32Value)) == 0
        }
    }

    enum Target {
        case app(control: String, display: String)
        case system        // 交給系統音量（沒有 App 在出聲，或出聲的 App 不支援）
    }

    /// 要調哪個 App：以「現在電腦裡真的在出聲的 App」為準
    /// 1. 正在出聲的支援 App：最前面那個 → 最新開始播的 → 上一次調過的
    /// 2. 只有不支援的 App 在出聲（例如 Premiere、通話）：調系統音量
    /// 3. 都沒聲音（例如剛按暫停）：2 分鐘內調過的 App 繼續調它，不然調系統音量
    private func target() -> Target {
        let running = NSWorkspace.shared.runningApplications
        let isRunning = { (bid: String) in running.contains { $0.bundleIdentifier == bid } }
        let frontBid = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let frontControl = frontBid.flatMap { AppVolume.controlBundle(for: $0) }
        let activity = AppVolume.audioActivity()
        let playing = activity.supported.filter(isRunning)

        // 提示上顯示的 App：瀏覽器「安裝成 App」的網頁（例如 YouTube）在最前面時顯示它
        func display(_ control: String) -> String {
            if let fb = frontBid, frontControl == control { return fb }
            if control == lastTarget, let d = lastDisplay { return d }
            return control
        }

        if !playing.isEmpty {
            if let fc = frontControl, playing.contains(fc) { return .app(control: fc, display: display(fc)) }
            if playing.count > 1 {
                for b in playing { if playStart[b] == nil { playStart[b] = Date() } }
                if let newest = playing.max(by: { (playStart[$0] ?? .distantPast) < (playStart[$1] ?? .distantPast) }) {
                    return .app(control: newest, display: display(newest))
                }
            }
            if let last = lastTarget, playing.contains(last) { return .app(control: last, display: display(last)) }
            let p = playing.first!
            return .app(control: p, display: display(p))
        }
        if activity.other { return .system }
        if let last = lastTarget, isRunning(last), Date().timeIntervalSince(lastUsed) < 120 {
            return .app(control: last, display: display(last))
        }
        return .system
    }

    /// 鍵盤攔截層呼叫：是音量鍵而且要接手就回傳 true（系統就不會再處理這個按鍵）
    func handle(_ cg: CGEvent) -> Bool {
        guard let ev = NSEvent(cgEvent: cg), ev.type == .systemDefined, ev.subtype.rawValue == 8 else { return false }
        let key = (ev.data1 & 0xFFFF0000) >> 16
        guard key == 0 || key == 1 || key == 7 else { return false }      // 音量＋、音量－、靜音
        let state = (ev.data1 & 0xFF00) >> 8                                 // 0xA 按下、0xB 放開
        if state == 0xB {
            let swallow = swallowUps
            if key == 7 { swallowUps = false }
            return swallow
        }
        guard state == 0xA else { return false }
        guard !onlyWithExternal || externalConnected else { swallowUps = false; return false }

        guard case let .app(control, display) = target() else {
            swallowUps = false
            return false          // 交給系統調整整體音量
        }
        let t = (control: control, display: display)
        let bid = t.control
        lastDisplay = t.display
        lastUsed = Date()
        swallowUps = true
        // ⌥⇧＋音量鍵：小步調整（跟 macOS 一樣）
        let fine = ev.modifierFlags.contains(.option) && ev.modifierFlags.contains(.shift)
        let step = fine ? 0.015 : 0.0625
        switch key {
        case 0: predict(bid, display: t.display, delta: step, mute: false); enqueue(bid, delta: step, mute: false)
        case 1: predict(bid, display: t.display, delta: -step, mute: false); enqueue(bid, delta: -step, mute: false)
        default: predict(bid, display: t.display, delta: 0, mute: true); enqueue(bid, delta: 0, mute: true)
        }
        return true
    }

    /// 按下的瞬間就用上次的音量推算新音量並顯示（App 回應通常要 0.1～0.3 秒，等它回來手感會鈍）；
    /// App 回應後再用實際值校正
    private func predict(_ bid: String, display: String, delta: Double, mute: Bool) {
        guard let cur = knownLevel[bid] else { return }      // 第一次調還不知道音量，等 App 回應
        let next: Int
        if mute {
            next = cur > 0 ? 0 : (mutedFrom[bid] ?? 50)
            if cur > 0 { mutedFrom[bid] = cur }
        } else {
            next = max(0, min(100, Int((Double(cur) + delta * 100).rounded())))
        }
        knownLevel[bid] = next
        let info = appInfo(bid: bid, display: display)
        VolumeHUD.show(app: info.app, name: info.name, title: knownTitle[bid], level: next, muted: mute && next == 0)
    }

    private func appInfo(bid: String, display: String) -> (app: NSRunningApplication?, name: String) {
        // 提示顯示使用者看到的 App（例如 Dock 上的 YouTube），沒有就顯示實際控制的瀏覽器
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: display).first
            ?? NSRunningApplication.runningApplications(withBundleIdentifier: bid).first
        return (app, app?.localizedName ?? "App")
    }

    /// 連續按或按住時合併成一次，避免排隊卡住
    private func enqueue(_ bid: String, delta: Double, mute: Bool) {
        if let p = pending, p.bid == bid, !p.mute, !mute {
            pending = (bid, p.delta + delta, false)
        } else {
            pending = (bid, delta, mute)
        }
        pump()
    }

    private func pump() {
        guard !busy, let job = pending else { return }
        pending = nil
        busy = true
        lastTarget = job.bid
        let restore = mutedFrom[job.bid] ?? 50
        let display = lastDisplay ?? job.bid
        queue.async {
            let (result, title) = AppVolume.run(bid: job.bid, delta: job.delta, mute: job.mute, restore: restore)
            DispatchQueue.main.async {
                self.busy = false
                if let t = title { self.knownTitle[job.bid] = t.isEmpty ? nil : AppVolume.cleanTitle(t) }
                self.show(result, bid: job.bid, display: display)
                self.pump()
            }
        }
    }

    private func show(_ result: VolumeResult, bid: String, display: String) {
        // 提示顯示使用者看到的 App（例如 Dock 上的 YouTube），沒有就顯示實際控制的瀏覽器
        let info = appInfo(bid: bid, display: display)
        let app = info.app, name = info.name
        // 後面還有按鍵在排隊時，畫面上已經是預測的新值，舊結果不要蓋回去（不然音量條會往回跳）
        let stale = pending?.bid == bid
        switch result {
        case .level(let v):
            if v > 0 { mutedFrom.removeValue(forKey: bid) }
            if stale, let p = pending, !p.mute {
                knownLevel[bid] = max(0, min(100, Int((Double(v) + p.delta * 100).rounded())))
            } else if !stale {
                knownLevel[bid] = v
                VolumeHUD.show(app: app, name: name, title: knownTitle[bid], level: v, muted: false)
            }
        case .mutedFrom(let old):
            mutedFrom[bid] = old
            if !stale {
                knownLevel[bid] = 0
                VolumeHUD.show(app: app, name: name, title: knownTitle[bid], level: 0, muted: true)
            }
        case .noMedia:
            knownLevel.removeValue(forKey: bid)
            VolumeHUD.hide()
            hint(bid + ".nomedia", "\(name)：這個分頁沒有影片或音樂")
        case .jsDisabled:
            if case .safari? = VolumeApp.from(bid) {
                hint(bid + ".js", "請在 Safari 選單列 ›「開發」› 勾選「允許來自 Apple 事件的 JavaScript」（沒有「開發」選單的話，先到 設定 › 進階 打開）", force: true)
            } else {
                hint(bid + ".js", "請在 \(name) 選單列 ›「顯示方式」›「開發人員選項」› 勾選「允許 Apple 事件的 JavaScript」", force: true)
            }
        case .notAuthorized:
            hint(bid + ".auth", "請到 系統設定 › 隱私權與安全性 › 自動化，允許 MyToys 控制 \(name)", force: true)
        case .timedOut:
            knownLevel.removeValue(forKey: bid)
            hint(bid + ".timeout", "\(name) 沒有回應，這次沒調到音量")
        case .failed:
            knownLevel.removeValue(forKey: bid)
            VolumeHUD.hide()
            hint(bid + ".fail", "\(name) 的音量調整失敗（\(name) 沒有開著視窗？）")
        }
    }

    /// 同一個提示 3 秒內不重複跳
    private func hint(_ key: String, _ text: String, force: Bool = false) {
        if !force, let t = lastHint[key], Date().timeIntervalSince(t) < 3 { return }
        lastHint[key] = Date()
        Toast.show(text)
    }

    // MARK: 實際調音量（在背景執行，透過 osascript 請 App 自己調）

    /// 「(3) 影片名稱 - YouTube」→「影片名稱」
    static func cleanTitle(_ t: String) -> String {
        var s = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = s.range(of: #"^\(\d+\)\s*"#, options: .regularExpression) { s.removeSubrange(r) }
        for suffix in [" - YouTube", " - YouTube Music", " | Netflix", " - Twitch", " - 嗶哩嗶哩"] where s.hasSuffix(suffix) {
            s = String(s.dropLast(suffix.count))
        }
        return s
    }

    private static func run(bid: String, delta: Double, mute: Bool, restore: Int) -> (VolumeResult, String?) {
        guard let kind = VolumeApp.from(bid) else { return (.failed, nil) }
        let script: String
        if kind.isBrowser {
            let only = volumeJavaScript(delta: delta, mute: mute, playingOnly: true)
            let any = volumeJavaScript(delta: delta, mute: mute)
            // 依序試：各視窗目前的分頁 → 所有分頁，只調「正在播放」的；都沒在播才調最前面的分頁
            func runIn(_ tab: String, _ js: String) -> String {
                switch kind {
                case .safari: return "do JavaScript \"\(js)\" in \(tab)"
                case .arc: return "tell \(tab) to execute javascript \"\(js)\""
                default: return "execute \(tab) javascript \"\(js)\""
                }
            }
            let activeTab = { (w: String) -> String in
                if case .safari = kind { return "(current tab of \(w))" }
                return "(active tab of \(w))"
            }
            // 只在各視窗「目前的分頁」執行，不碰背景分頁：背景分頁可能被 Chrome 休眠，對它執行 JavaScript 會卡住
            script = """
            tell application id "\(bid)"
              repeat with w in windows
                try
                  with timeout of 1 seconds
                    set r to \(runIn(activeTab("w"), only))
                  end timeout
                  if r is not missing value and r is not -2 then return r
                end try
              end repeat
              with timeout of 1 seconds
                return \(runIn(activeTab("front window"), any))
              end timeout
            end tell
            """
        } else {
            // VLC 的音量是 0～512（256＝100%），其他是 0～100
            let isVLC: Bool
            if case .vlc = kind { isVLC = true } else { isVLC = false }
            let prop = isVLC ? "audio volume" : "sound volume"
            let full = isVLC ? 256 : 100
            if mute {
                let back = max(1, restore) * full / 100
                script = """
                tell application id "\(bid)"
                  set v to \(prop)
                  if v > 0 then
                    set \(prop) to 0
                    return "M" & (round (v * 100 / \(full)))
                  else
                    set \(prop) to \(back)
                    return \(restore)
                  end if
                end tell
                """
            } else {
                let d = Int((delta * Double(full)).rounded())
                let titleExpr = isVLC ? "name of current item" : "name of current track"
                script = """
                tell application id "\(bid)"
                  set v to (\(prop)) + (\(d))
                  if v < 0 then set v to 0
                  if v > \(full) then set v to \(full)
                  set \(prop) to v
                  set t to ""
                  try
                    set t to \(titleExpr)
                  end try
                  return ((round (v * 100 / \(full))) as text) & tab & t
                end tell
                """
            }
        }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        do {
            try p.run()
        } catch {
            return (.failed, nil)
        }
        // 最多等 3 秒：App 沒回應就放棄這次，不讓後面的按鍵一直排隊
        if done.wait(timeout: .now() + 3) == .timedOut {
            p.terminate()
            _ = done.wait(timeout: .now() + 1)
            return (.timedOut, nil)
        }
        let text = (String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let errText = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        if p.terminationStatus != 0 {
            if errText.contains("-1743") || errText.lowercased().contains("not authorized") { return (.notAuthorized, nil) }
            if errText.contains("JavaScript") { return (.jsDisabled, nil) }
            return (.failed, nil)
        }
        if text.hasPrefix("M"), let old = Double(text.dropFirst()), old >= 0 { return (.mutedFrom(Int(old.rounded())), nil) }
        // 「音量<Tab>標題」或只有音量
        let parts = text.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
        guard let first = parts.first, let v = Double(first.trimmingCharacters(in: .whitespaces)) else { return (.failed, nil) }
        if v < 0 { return (.noMedia, nil) }
        let title = parts.count > 1 ? String(parts[1]) : nil
        return (.level(Int(v.rounded())), title)
    }
}

// MARK: 音量提示（照 macOS 26 系統音量提示：螢幕上方正中央、選單列下方的玻璃膠囊，分段音量條）

/// 分段音量條：16 格（音量鍵一下剛好一格），細的圓角小段；⌥⇧ 小步調整時最後一格會部分填滿
final class VolumeSegments: NSView {
    static let count = 16
    private var cells: [CALayer] = []
    private var fills: [CALayer] = []
    private(set) var fraction: CGFloat = 0
    var dimmed = false { didSet { updateColors() } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for _ in 0..<VolumeSegments.count {
            let cell = CALayer()
            cell.masksToBounds = true
            let fill = CALayer()
            fill.anchorPoint = .zero
            cell.addSublayer(fill)
            layer?.addSublayer(cell)
            cells.append(cell)
            fills.append(fill)
        }
        updateColors()
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 4) }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let empty = NSColor.labelColor.withAlphaComponent(0.18).cgColor
            let full = NSColor.labelColor.withAlphaComponent(dimmed ? 0.3 : 0.95).cgColor
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for c in cells { c.backgroundColor = empty }
            for f in fills { f.backgroundColor = full }
            CATransaction.commit()
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let gap: CGFloat = 2.5
        let n = CGFloat(VolumeSegments.count)
        let w = (bounds.width - gap * (n - 1)) / n
        for (i, c) in cells.enumerated() {
            c.frame = CGRect(x: CGFloat(i) * (w + gap), y: 0, width: w, height: bounds.height)
            c.cornerRadius = bounds.height / 2
        }
        applyFraction()
        CATransaction.commit()
    }

    private func applyFraction() {
        let filled = fraction * CGFloat(VolumeSegments.count)
        for (i, f) in fills.enumerated() {
            let part = max(0, min(1, filled - CGFloat(i)))
            let cell = cells[i].bounds
            f.frame = CGRect(x: 0, y: 0, width: cell.width * part, height: cell.height)
        }
    }

    func set(_ value: CGFloat, animated: Bool) {
        fraction = max(0, min(1, value))
        CATransaction.begin()
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            CATransaction.setAnimationDuration(0.1)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        } else {
            CATransaction.setDisableActions(true)
        }
        applyFraction()
        CATransaction.commit()
    }
}

final class VolumeHUD {
    static var panel: NSPanel?
    static let speaker = NSImageView()
    static let appIcon = NSImageView()
    static let label = NSTextField(labelWithString: "")
    static let segments = VolumeSegments(frame: .zero)
    static var token = 0
    static var visible = false
    static var currentKey = ""

    static let width: CGFloat = 250
    static let height: CGFloat = 52

    private static func build() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        content.autoresizingMask = [.width, .height]
        speaker.imageScaling = .scaleProportionallyDown
        speaker.contentTintColor = .labelColor
        speaker.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        appIcon.imageScaling = .scaleProportionallyUpOrDown
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for v in [speaker, appIcon, label, segments] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        NSLayoutConstraint.activate([
            // 左邊：大的喇叭圖示
            speaker.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            speaker.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            speaker.widthAnchor.constraint(equalToConstant: 26),
            speaker.heightAnchor.constraint(equalToConstant: 22),
            // 右邊上：小圖示＋App／影片名稱
            appIcon.leadingAnchor.constraint(equalTo: speaker.trailingAnchor, constant: 10),
            appIcon.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            appIcon.widthAnchor.constraint(equalToConstant: 13),
            appIcon.heightAnchor.constraint(equalToConstant: 13),
            label.leadingAnchor.constraint(equalTo: appIcon.trailingAnchor, constant: 5),
            label.centerYAnchor.constraint(equalTo: appIcon.centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -22),
            // 右邊下：分段音量條
            segments.leadingAnchor.constraint(equalTo: appIcon.leadingAnchor),
            segments.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
            segments.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -15),
            segments.heightAnchor.constraint(equalToConstant: 4),
        ])

        let radius = height / 2
        // 背景：macOS 26 用系統 Liquid Glass，舊版用 HUD 毛玻璃（用名稱找類別，舊 SDK 也能編譯）
        if let glassType = NSClassFromString("NSGlassEffectView") as? NSObject.Type,
           let glass = glassType.init() as? NSView {
            glass.frame = content.frame
            glass.setValue(content, forKey: "contentView")
            glass.setValue(radius, forKey: "cornerRadius")
            p.contentView = glass
        } else {
            let bg = NSVisualEffectView(frame: content.frame)
            bg.material = .hudWindow
            bg.state = .active
            bg.blendingMode = .behindWindow
            bg.wantsLayer = true
            bg.layer?.cornerRadius = radius
            bg.layer?.cornerCurve = .continuous
            bg.layer?.masksToBounds = true
            content.frame = bg.bounds
            bg.addSubview(content)
            p.contentView = bg
        }
        return p
    }

    private static func speakerSymbol(level: Int, muted: Bool) -> String {
        if muted || level == 0 { return "speaker.slash.fill" }
        if level < 34 { return "speaker.wave.1.fill" }
        if level < 67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    static func show(app: NSRunningApplication?, name: String, title: String?, level: Int, muted: Bool) {
        let p = panel ?? build()
        panel = p
        let key = name + "|" + (title ?? "")
        let same = visible && currentKey.hasPrefix(name + "|")
        currentKey = key

        speaker.image = NSImage(systemSymbolName: speakerSymbol(level: level, muted: muted),
                                accessibilityDescription: muted ? "靜音" : "音量 \(level)")
        appIcon.image = app?.icon
        // 有影片／歌曲名稱就寫出來：「YouTube · 影片名稱」
        var text = name
        if let t = title, !t.isEmpty, t != name { text += " · " + t }
        if muted { text += "（靜音）" }
        label.stringValue = text
        segments.dimmed = muted
        p.contentView?.layoutSubtreeIfNeeded()
        segments.set(CGFloat(level) / 100, animated: same)

        if !visible {
            // 位置：滑鼠所在螢幕的上方正中央、選單列下方
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
            if let s = screen {
                let top = s.visibleFrame.maxY
                p.setFrameOrigin(NSPoint(x: s.frame.midX - width / 2, y: top - height - 8))
            }
            p.alphaValue = 0
            p.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                p.animator().alphaValue = 1
            }
            visible = true
        }

        token += 1
        let mine = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            if VolumeHUD.token == mine { VolumeHUD.hide() }
        }
    }

    static func hide() {
        guard visible, let p = panel else { return }
        visible = false
        token += 1
        let mine = token
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.3
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            p.animator().alphaValue = 0
        }, completionHandler: {
            if VolumeHUD.token == mine && !VolumeHUD.visible { p.orderOut(nil) }
        })
    }
}
