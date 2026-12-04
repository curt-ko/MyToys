
// MARK: - 視窗置頂：管理所有釘選

final class PinManager: NSObject {
    var pins: [CGWindowID: Pin] = [:]
    var timer: Timer?
    var onChange: (() -> Void)?

    // 拖曳／縮放視窗時切到每秒 120 次，外框才跟得上；停下來 0.4 秒後回到省電模式
    private var fastTimer: Timer?
    private var fastUntil: CFAbsoluteTime = 0
    private var dragMonitor: Any?
    private var lastBounds: [CGWindowID: CGRect] = [:]

    private func startDragWatch() {
        guard dragMonitor == nil else { return }
        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged]) { [weak self] _ in
            self?.kickFast()
        }
    }

    private func stopDragWatch() {
        if let m = dragMonitor { NSEvent.removeMonitor(m) }
        dragMonitor = nil
        fastTimer?.invalidate()
        fastTimer = nil
    }

    func kickFast() {
        guard !pins.isEmpty else { return }
        fastUntil = CFAbsoluteTimeGetCurrent() + 0.4
        guard fastTimer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in self?.fastTick() }
        RunLoop.main.add(t, forMode: .common)
        fastTimer = t
        fastTick()
    }

    private func fastTick() {
        if CFAbsoluteTimeGetCurrent() > fastUntil {
            fastTimer?.invalidate()
            fastTimer = nil
            tick()          // 停下來了：完整更新一次（含擷取解析度）
            return
        }
        // 只查被釘選的視窗位置，比查全部視窗快很多
        for (id, pin) in pins {
            guard let info = windowInfo(id) else { continue }
            if lastBounds[id] != info.bounds {
                lastBounds[id] = info.bounds
                pin.updateFrame(info.bounds)
                fastUntil = CFAbsoluteTimeGetCurrent() + 0.4
            }
        }
    }

    func toggleFocused() {
        guard Tool.pin.isEnabled else { return }
        guard let focused = focusedWindow() else { NSSound.beep(); return }
        let id = focused.0
        let pid = focused.1
        if pins[id] != nil {
            unpin(id)
            return
        }
        guard ensureScreenCapture() else { return }
        let pin = Pin(windowID: id, pid: pid)
        pin.onStopped = { [weak self] p in self?.unpin(p.windowID, silent: true) }
        pins[id] = pin
        if let info = windowInfo(id) {
            pin.label = info.title.isEmpty ? info.owner : "\(info.owner) — \(info.title)"
        }
        pin.start()
        playSound("Pop")
        tick()
        startTimerIfNeeded()
        startDragWatch()
        onChange?()
    }

    func unpin(_ id: CGWindowID, silent: Bool = false) {
        guard let pin = pins.removeValue(forKey: id) else { return }
        pin.stop()
        if !silent { playSound("Bottle") }
        lastBounds.removeValue(forKey: id)
        if pins.isEmpty {
            timer?.invalidate()
            timer = nil
            stopDragWatch()
        }
        onChange?()
    }

    func unpinAll() {
        guard !pins.isEmpty else { return }
        for id in Array(pins.keys) { unpin(id, silent: true) }
        playSound("Bottle")
    }

    private func startTimerIfNeeded() {
        guard timer == nil else { return }
        // 省電：每秒 10 次（原本 20 次），並允許系統合併喚醒
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.03
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// 切換 App 時馬上更新，不用等下一次計時
    func observeAppSwitch() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.tick()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self?.tick() }
        }
    }

    func tick() {
        guard !pins.isEmpty else { return }
        if fastTimer != nil { return }      // 拖曳中交給高頻更新
        let onscreen = onscreenWindows(names: false)
        let topmost = topmostNormalWindow(in: onscreen)
        for (id, pin) in pins {
            // 原視窗關掉了 → 自動取消釘選
            guard let info = onscreen.first(where: { $0.id == id }) ?? windowInfo(id) else {
                unpin(id, silent: true)
                continue
            }
            // 用鍵盤快捷鍵（例如視窗管理工具）移動時，也切到高頻跟上
            if let old = lastBounds[id], old != info.bounds { kickFast() }
            lastBounds[id] = info.bounds
            pin.update(info: info, isFront: topmost?.id == id)
        }
    }
}

// MARK: - 文字擷取（Text Extractor）

enum OCRLanguage: String, CaseIterable {
    case zhHant, zhHans, ja, ko, en

    var title: String {
        switch self {
        case .zhHant: return "繁體中文＋英文"
        case .zhHans: return "簡體中文＋英文"
        case .ja: return "日文＋英文"
        case .ko: return "韓文＋英文"
        case .en: return "英文"
        }
    }

    var codes: [String] {
        switch self {
        case .zhHant: return ["zh-Hant", "en-US"]
        case .zhHans: return ["zh-Hans", "en-US"]
        case .ja: return ["ja-JP", "en-US"]
        case .ko: return ["ko-KR", "en-US"]
        case .en: return ["en-US"]
        }
    }

    static var current: OCRLanguage {
        get { return OCRLanguage(rawValue: defaults.string(forKey: "ocr.language") ?? "") ?? .zhHant }
        set { defaults.set(newValue.rawValue, forKey: "ocr.language") }
    }
}

// MARK: - 取色器（Color Picker）

enum ColorFormat: String, CaseIterable {
    case hex, rgb, hsl, hsb, cmyk

    var title: String {
        switch self {
        case .hex: return "HEX"
        case .rgb: return "RGB"
        case .hsl: return "HSL"
        case .hsb: return "HSB / HSV"
        case .cmyk: return "CMYK"
        }
    }

    static var current: ColorFormat {
        get { return ColorFormat(rawValue: defaults.string(forKey: "color.format") ?? "") ?? .hex }
        set { defaults.set(newValue.rawValue, forKey: "color.format") }
    }

    func string(_ c: NSColor) -> String {
        let r = c.redComponent, g = c.greenComponent, b = c.blueComponent
        let R = Int((r * 255).rounded()), G = Int((g * 255).rounded()), B = Int((b * 255).rounded())
        switch self {
        case .hex:
            return String(format: "#%02lX%02lX%02lX", R, G, B)
        case .rgb:
            return "rgb(\(R), \(G), \(B))"
        case .hsl:
            let maxV = max(r, g, b), minV = min(r, g, b)
            let l = (maxV + minV) / 2
            let d = maxV - minV
            let s = d == 0 ? 0 : d / (1 - abs(2 * l - 1))
            return "hsl(\(Int((c.hueComponent * 360).rounded()) % 360), \(Int((s * 100).rounded()))%, \(Int((l * 100).rounded()))%)"
        case .hsb:
            return "hsb(\(Int((c.hueComponent * 360).rounded()) % 360), \(Int((c.saturationComponent * 100).rounded()))%, \(Int((c.brightnessComponent * 100).rounded()))%)"
        case .cmyk:
            let k = 1 - max(r, g, b)
            if k >= 1 { return "cmyk(0%, 0%, 0%, 100%)" }
            let cc = (1 - r - k) / (1 - k), m = (1 - g - k) / (1 - k), y = (1 - b - k) / (1 - k)
            return "cmyk(\(Int((cc * 100).rounded()))%, \(Int((m * 100).rounded()))%, \(Int((y * 100).rounded()))%, \(Int((k * 100).rounded()))%)"
        }
    }
}

func colorFromHex(_ hex: String) -> NSColor? {
    let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
    guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
    return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                   blue: CGFloat(v & 0xFF) / 255, alpha: 1)
}

func swatchImage(_ color: NSColor, size: CGFloat = 14) -> NSImage {
    let img = NSImage(size: NSSize(width: size, height: size))
    img.lockFocus()
    let path = NSBezierPath(roundedRect: NSRect(x: 0.5, y: 0.5, width: size - 1, height: size - 1), xRadius: 3, yRadius: 3)
    color.setFill()
    path.fill()
    NSColor.black.withAlphaComponent(0.25).setStroke()
    path.lineWidth = 1
    path.stroke()
    img.unlockFocus()
    return img
}

final class ColorPickerTool {
    private var sampler: NSColorSampler?
    var onChange: (() -> Void)?
    var onPicked: ((NSColor) -> Void)?     // 取完顏色後打開編輯視窗

    /// 最近 20 筆（跟 PowerToys 一樣）
    var history: [String] {
        get { return defaults.stringArray(forKey: "color.history") ?? [] }
        set { defaults.set(Array(newValue.prefix(20)), forKey: "color.history") }
    }

    /// 系統內建的放大鏡取色：移動滑鼠、點一下取色，Esc 取消
    func start() {
        guard Tool.color.isEnabled else { return }
        let s = NSColorSampler()
        sampler = s
        s.show { [weak self] picked in
            guard let self = self else { return }
            self.sampler = nil
            guard let c = picked?.usingColorSpace(.sRGB) else { return }
            let hex = ColorFormat.hex.string(c)
            var h = self.history.filter { $0 != hex }
            h.insert(hex, at: 0)
            self.history = h
            let text = ColorFormat.current.string(c)
            copyToPasteboard(text)
            if boolSetting("color.openEditor", true), let show = self.onPicked {
                show(c)
            } else {
                Toast.show("已複製 \(text)", color: c)
            }
            self.onChange?()
        }
    }

    func clearHistory() {
        history = []
        onChange?()
    }

    func remove(_ hex: String) {
        history = history.filter { $0 != hex }
        onChange?()
    }

    func add(_ color: NSColor) {
        let hex = ColorFormat.hex.string(color)
        var h = history.filter { $0 != hex }
        h.insert(hex, at: 0)
        history = h
        onChange?()
    }
}

// MARK: - 保持清醒（Awake）

final class AwakeTool {
    enum Mode: Equatable {
        case off
        case indefinite
        case until(Date)
        case auto            // 接上外接螢幕或電源時自動保持清醒
    }

    private(set) var mode: Mode = .off
    private var sleepAssertion: IOPMAssertionID = 0
    private var displayAssertion: IOPMAssertionID = 0
    private var timer: Timer?
    var onChange: (() -> Void)?

    var keepScreenOn: Bool {
        get { return boolSetting("awake.keepScreenOn", false) }
        set {
            defaults.set(newValue, forKey: "awake.keepScreenOn")
            if mode != .off { releaseAssertions(); acquire() }
            onChange?()
        }
    }

    var isActive: Bool { return mode != .off }

    // MARK: 自動保持清醒：接上外接螢幕／接上電源

    private var wasAutoMet = false
    private var autoWork: DispatchWorkItem?
    private var powerSource: CFRunLoopSource?

    var autoExternal: Bool {
        get { return boolSetting("awake.autoExternal", false) }
        set {
            defaults.set(newValue, forKey: "awake.autoExternal")
            applyAutoSettingChange()
        }
    }

    var autoPower: Bool {
        get { return boolSetting("awake.autoPower", false) }
        set {
            defaults.set(newValue, forKey: "awake.autoPower")
            applyAutoSettingChange()
        }
    }

    func externalDisplayConnected() -> Bool {
        return NSScreen.screens.contains { screen in
            guard let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayIsBuiltin(CGDirectDisplayID(n.uint32Value)) == 0
        }
    }

    /// 是不是接著電源（桌機永遠是）
    func onACPower() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return true }
        return (type as String) == kIOPMACPowerKey
    }

    /// 目前符合哪些自動條件
    private var autoReasons: (external: Bool, power: Bool) {
        return (autoExternal && externalDisplayConnected(), autoPower && onACPower())
    }

    private var autoMet: Bool {
        let r = autoReasons
        return Tool.awake.isEnabled && (r.external || r.power)
    }

    private func applyAutoSettingChange() {
        let met = autoMet
        if met, mode == .off { self.set(.auto) }
        if !met, mode == .auto { self.set(.off) }
        wasAutoMet = met
        onChange?()
    }

    /// 開始監看螢幕和電源（App 啟動時呼叫一次）
    func startWatching() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.scheduleEvaluate()
        }
        // 電源變化：系統主動通知，不用一直檢查
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx = ctx else { return }
            let me = Unmanaged<AwakeTool>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async { me.scheduleEvaluate() }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            powerSource = src
        }
        evaluateAuto()
    }

    /// 接螢幕／插電時通知會連續來好幾次，等 1 秒穩定再判斷
    private func scheduleEvaluate() {
        autoWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.evaluateAuto() }
        autoWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func evaluateAuto() {
        let met = autoMet
        if met && !wasAutoMet {
            // 剛接上：如果目前沒有手動開啟，就自動保持清醒
            if mode == .off { set(.auto) }
        } else if !met && wasAutoMet {
            // 拔掉：只關掉「自動」開的，手動開的不動
            if mode == .auto { set(.off) }
        }
        wasAutoMet = met
        if mode == .auto { onChange?() }    // 更新狀態文字（例如原因從螢幕變成電源）
    }

    /// 自動模式目前是因為什麼而開
    var autoReasonText: String {
        let r = autoReasons
        switch (r.external, r.power) {
        case (true, true): return "接著外接螢幕和電源"
        case (true, false): return "接著外接螢幕"
        case (false, true): return "接著電源"
        default: return "自動"
        }
    }

    var autoReasonIsExternal: Bool { return autoReasons.external }

    var statusText: String {
        switch mode {
        case .off: return "關閉（依系統電源設定）"
        case .indefinite: return "保持清醒中（直到關閉）"
        case .until(let d):
            let f = DateFormatter()
            f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : "M/d HH:mm"
            return "保持清醒到 \(f.string(from: d))"
        case .auto: return "\(autoReasonText)，保持清醒中"
        }
    }

    func set(_ newMode: Mode) {
        if newMode == .off, mode != .off, lidSleepDisabled {
            Toast.show("提醒：「蓋上螢幕也不休眠」還開著，不用的話記得從 ☕️ 選單關掉")
        }
        releaseAssertions()
        timer?.invalidate()
        timer = nil
        mode = newMode
        switch newMode {
        case .off:
            break
        case .indefinite, .auto:
            acquire()
        case .until(let date):
            acquire()
            let t = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in self?.set(.off) }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        onChange?()
    }

    // MARK: 蓋上螢幕也不休眠（系統層級設定，需要管理員密碼）

    /// 目前系統是不是設定成「完全不休眠」（pmset 的 SleepDisabled）
    private(set) var lidSleepDisabled = false

    func refreshLidState() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["-g"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
        } catch {
            return
        }
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        lidSleepDisabled = out.split(separator: "\n").contains { line in
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            return parts.first == "SleepDisabled" && parts.last == "1"
        }
    }

    /// 開關「蓋上螢幕也不休眠」
    /// 第一次會跳出密碼視窗，同時加一條只允許這兩個指令免密碼的系統規則
    /// （/etc/sudoers.d/mytoys-pmset），之後切換就不用再輸入密碼
    static let sudoersPath = "/etc/sudoers.d/mytoys-pmset"

    func setLidSleepDisabled(_ on: Bool) {
        let value = on ? "1" : "0"
        var ok = runSilently("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", value])
        if !ok {
            ok = setupPasswordlessAndRun(value)
        }
        refreshLidState()
        if ok {
            Toast.show(on ? "已開啟：蓋上螢幕也不會休眠，用完記得關掉" : "已關閉：蓋上螢幕會照常休眠")
        }
        onChange?()
    }

    private func runSilently(_ path: String, _ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
            return p.terminationStatus == 0
        } catch {
            return false
        }
    }

    /// 用一次管理員密碼：加上免密碼規則，並執行這次的切換
    /// 指令直接交給系統執行、不經過暫存檔，避免在輸入密碼前被其他程式偷換內容
    private func setupPasswordlessAndRun(_ value: String) -> Bool {
        let user = NSUserName()
        // macOS 帳號名稱只會有英數字和 . _ -；不符合就不做，避免指令被插入奇怪字元
        guard user.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil,
              value == "0" || value == "1" else { return false }
        let rule = "\(user) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"
        let shell = "set -e; T=$(/usr/bin/mktemp /tmp/mytoys-sudoers.XXXXXX); " +
            "/bin/echo '\(rule)' > \"$T\"; " +
            "if /usr/sbin/visudo -cf \"$T\" >/dev/null; then " +
            "/usr/bin/install -m 0440 -o root -g wheel \"$T\" \(AwakeTool.sudoersPath); fi; " +
            "/bin/rm -f \"$T\"; /usr/bin/pmset -a disablesleep \(value)"
        // 放進 AppleScript 字串前，跳脫反斜線和雙引號
        let escaped = shell.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        activateMyToys()
        let source = "do shell script \"\(escaped)\" with administrator privileges " +
            "with prompt \"MyToys 要設定「蓋上螢幕也不休眠」。只需要輸入這一次，之後切換就不用再輸入密碼。\""
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil
    }

    func keepAwake(minutes: Int) {
        set(.until(Date().addingTimeInterval(TimeInterval(minutes * 60))))
    }

    /// 「直到指定時間…」
    func askUntil() {
        activateMyToys()
        let alert = NSAlert()
        alert.messageText = "保持清醒到什麼時候？"
        let picker = NSDatePicker(frame: NSRect(x: 0, y: 0, width: 220, height: 28))
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = [.yearMonthDay, .hourMinute]
        picker.dateValue = Date().addingTimeInterval(3600)
        picker.minDate = Date()
        alert.accessoryView = picker
        alert.addButton(withTitle: "開始")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn, picker.dateValue > Date() {
            set(.until(picker.dateValue))
        }
    }

    private func acquire() {
        let reason = "MyToys 保持清醒" as CFString
        IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                    IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &sleepAssertion)
        if keepScreenOn {
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &displayAssertion)
        }
    }

    private func releaseAssertions() {
        if sleepAssertion != 0 { IOPMAssertionRelease(sleepAssertion); sleepAssertion = 0 }
        if displayAssertion != 0 { IOPMAssertionRelease(displayAssertion); displayAssertion = 0 }
    }
}

