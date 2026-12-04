
// MARK: - 圖片縮放（Image Resizer）

struct ResizePreset {
    var name: String
    var width: Int      // 0 = 依比例自動
    var height: Int
}

enum ResizeFit: Int { case fit = 0, fill, stretch }
enum ResizeUnit: Int { case pixel = 0, percent, cm, inch }

let defaultPresetsText = "小, 854, 480\n中, 1366, 768\n大, 1920, 1080\n手機, 320, 568\nIG 方形, 1080, 1080\nIG 直式, 1080, 1350"

/// 預設尺寸：設定裡一行一個「名稱, 寬, 高」（寬或高填 0 就依比例）
func loadPresets() -> [ResizePreset] {
    let text = defaults.string(forKey: "resize.presets") ?? defaultPresetsText
    var out: [ResizePreset] = []
    for line in text.split(whereSeparator: \.isNewline) {
        let parts = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 3, let w = Int(parts[1]), let h = Int(parts[2]), w > 0 || h > 0 else { continue }
        out.append(ResizePreset(name: parts[0], width: w, height: h))
    }
    return out.isEmpty ? [ResizePreset(name: "中", width: 1366, height: 768)] : out
}

func isImageFile(_ url: URL) -> Bool {
    guard let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType else { return false }
    return type.conforms(to: .image)
}

struct ResizeJob {
    var presetName: String
    var width: Double
    var height: Double
    var unit: ResizeUnit
    var fit: ResizeFit
    var shrinkOnly: Bool
    var ignoreOrientation: Bool
    var replaceOriginal: Bool
    var removeMetadata: Bool
    var nameFormat: String
    var quality: Double
    var keepDate: Bool
}

enum ImageResizer {
    /// 回傳 (成功數, 失敗數)
    static func run(_ urls: [URL], job: ResizeJob, progress: (Int) -> Void) -> (Int, Int) {
        var ok = 0, failed = 0
        for (i, url) in urls.enumerated() {
            if resizeOne(url, job: job) { ok += 1 } else { failed += 1 }
            progress(i + 1)
        }
        return (ok, failed)
    }

    private static func resizeOne(_ url: URL, job: ResizeJob) -> Bool {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let pw = props[kCGImagePropertyPixelWidth] as? Int,
              let ph = props[kCGImagePropertyPixelHeight] as? Int else { return false }

        // 先依 EXIF 方向轉正
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        let rotated = orientation >= 5 && orientation <= 8
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(pw, ph),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return false }
        let w = Double(rotated ? ph : pw), h = Double(rotated ? pw : ph)

        // 目標尺寸（換算成像素）
        let dpi = (props[kCGImagePropertyDPIWidth] as? Double) ?? 72
        func toPixels(_ v: Double, original: Double) -> Double {
            switch job.unit {
            case .pixel: return v
            case .percent: return original * v / 100
            case .cm: return v / 2.54 * dpi
            case .inch: return v * dpi
            }
        }
        var tw = job.width > 0 ? toPixels(job.width, original: w) : 0
        var th = job.height > 0 ? toPixels(job.height, original: h) : 0
        if tw <= 0 && th <= 0 { return false }
        if tw <= 0 { tw = w * th / h }
        if th <= 0 { th = h * tw / w }
        // 忽略方向：直式圖片配橫式尺寸時，寬高對調
        if job.ignoreOrientation && job.unit != .percent && (w < h) != (tw < th) && tw != th { swap(&tw, &th) }

        var canvas = CGSize(width: tw, height: th)
        var drawRect = CGRect(origin: .zero, size: canvas)
        switch job.fit {
        case .fit:
            let s = min(tw / w, th / h)
            canvas = CGSize(width: w * s, height: h * s)
            drawRect = CGRect(origin: .zero, size: canvas)
        case .fill:
            let s = max(tw / w, th / h)
            let size = CGSize(width: w * s, height: h * s)
            drawRect = CGRect(x: (tw - size.width) / 2, y: (th - size.height) / 2, width: size.width, height: size.height)
        case .stretch:
            break
        }
        // 只縮小不放大
        if job.shrinkOnly && (canvas.width > w || canvas.height > h) {
            canvas = CGSize(width: w, height: h)
            drawRect = CGRect(origin: .zero, size: canvas)
        }
        let outW = max(1, Int(canvas.width.rounded())), outH = max(1, Int(canvas.height.rounded()))
        let scaleX = CGFloat(outW) / canvas.width, scaleY = CGFloat(outH) / canvas.height
        drawRect = CGRect(x: drawRect.minX * scaleX, y: drawRect.minY * scaleY,
                          width: drawRect.width * scaleX, height: drawRect.height * scaleY)

        let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let usableSpace = (space.model == .rgb || space.model == .monochrome) ? space : CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: usableSpace.model == .monochrome ? CGColorSpace(name: CGColorSpace.sRGB)! : usableSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: drawRect)
        guard let result = ctx.makeImage() else { return false }

        // 輸出格式：跟原檔一樣，不支援寫入的改存 PNG
        let srcType = (CGImageSourceGetType(src) as String?) ?? "public.png"
        let writable = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        let outType = writable.contains(srcType) ? srcType : "public.png"
        let outExt = outType == srcType ? url.pathExtension : "png"

        // 檔名：%1 原檔名、%2 尺寸名稱、%3 指定寬、%4 指定高、%5 實際高、%6 實際寬
        let target: URL
        if job.replaceOriginal && outType == srcType {
            target = url
        } else {
            let base = url.deletingPathExtension().lastPathComponent
            var name = job.nameFormat.isEmpty ? "%1 (%2)" : job.nameFormat
            for (k, v) in [("%1", base), ("%2", job.presetName), ("%3", fmt(job.width)), ("%4", fmt(job.height)),
                           ("%5", "\(outH)"), ("%6", "\(outW)")] {
                name = name.replacingOccurrences(of: k, with: v)
            }
            name = name.replacingOccurrences(of: ":", with: "_").replacingOccurrences(of: "\\", with: "/")
            var dest = url.deletingLastPathComponent().appendingPathComponent(name).appendingPathExtension(outExt)
            try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            var n = 2
            while FileManager.default.fileExists(atPath: dest.path) {
                dest = url.deletingLastPathComponent().appendingPathComponent("\(name) \(n)").appendingPathExtension(outExt)
                n += 1
            }
            target = dest
        }

        var outProps: [CFString: Any] = [:]
        if !job.removeMetadata {
            outProps = props
            outProps.removeValue(forKey: kCGImagePropertyPixelWidth)
            outProps.removeValue(forKey: kCGImagePropertyPixelHeight)
            outProps[kCGImagePropertyOrientation] = 1          // 已經轉正
            if var tiff = outProps[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                tiff[kCGImagePropertyTIFFOrientation] = 1
                outProps[kCGImagePropertyTIFFDictionary] = tiff
            }
        }
        outProps[kCGImageDestinationLossyCompressionQuality] = job.quality

        let tmp = target.deletingLastPathComponent()
            .appendingPathComponent(".mytoys-\(UUID().uuidString)").appendingPathExtension(outExt)
        guard let dest = CGImageDestinationCreateWithURL(tmp as CFURL, outType as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, result, outProps as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: tmp)
            return false
        }
        do {
            if FileManager.default.fileExists(atPath: target.path) {
                _ = try FileManager.default.replaceItemAt(target, withItemAt: tmp)
            } else {
                try FileManager.default.moveItem(at: tmp, to: target)
            }
            if job.keepDate, let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
                try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: target.path)
            }
            return true
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            return false
        }
    }

    private static func fmt(_ v: Double) -> String {
        return v == v.rounded() ? "\(Int(v))" : String(format: "%.1f", v)
    }
}

final class DropView: NSView {
    var onDrop: (([URL]) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { return .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                        options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        onDrop?(urls)
        return !urls.isEmpty
    }
}

final class ImageResizerWindowController: NSObject, NSWindowDelegate {
    lazy var window: NSWindow = makeWindow()
    private var files: [URL] = []
    private var presets: [ResizePreset] = []
    private var radios: [NSButton] = []
    private let customRadio = NSButton(radioButtonWithTitle: "自訂", target: nil, action: nil)
    private let widthField = NSTextField()
    private let heightField = NSTextField()
    private let unitPopup = NSPopUpButton()
    private let fitPopup = NSPopUpButton()
    private let shrinkBox = NSButton(checkboxWithTitle: "只縮小，不放大", target: nil, action: nil)
    private let orientBox = NSButton(checkboxWithTitle: "忽略方向（直式圖片自動對調寬高）", target: nil, action: nil)
    private let replaceBox = NSButton(checkboxWithTitle: "直接覆蓋原始檔案（不另存新檔）", target: nil, action: nil)
    private let metaBox = NSButton(checkboxWithTitle: "移除中繼資料（EXIF、拍攝地點等）", target: nil, action: nil)
    private let titleLabel = NSTextField(labelWithString: "")
    private let fileLabel = NSTextField(labelWithString: "")
    private let presetStack = NSStackView()
    private let progress = NSProgressIndicator()
    private let goButton = NSButton(title: "調整大小", target: nil, action: nil)

    func show(with urls: [URL]) {
        _ = window
        setFiles(urls.filter { isImageFile($0) })
        rebuildPresets()
        activateMyToys()
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    private func setFiles(_ urls: [URL]) {
        files = urls
        if files.isEmpty {
            titleLabel.stringValue = "調整圖片大小"
            fileLabel.stringValue = "把圖片拖到這個視窗，或在 Finder 選好圖片後按右鍵 →「用 MyToys 調整圖片大小」"
        } else {
            titleLabel.stringValue = "調整 \(files.count) 張圖片的大小"
            let names = files.prefix(3).map { $0.lastPathComponent }.joined(separator: "、")
            fileLabel.stringValue = files.count > 3 ? "\(names) 等 \(files.count) 個檔案" : names
        }
        goButton.isEnabled = !files.isEmpty
    }

    // MARK: 版面

    private func makeWindow() -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 520),
                         styleMask: [.titled, .closable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "圖片縮放"
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.delegate = self

        let content = DropView(frame: .zero)
        content.onDrop = { [weak self] urls in
            guard let self = self else { return }
            let images = urls.filter { isImageFile($0) }
            if !images.isEmpty { self.setFiles(images) }
        }
        w.contentView = content

        let icon = NSImageView(image: symbol("photo.on.rectangle.angled", 26) ?? NSImage())
        icon.contentTintColor = .controlAccentColor
        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        fileLabel.font = .systemFont(ofSize: 12)
        fileLabel.textColor = .secondaryLabelColor
        fileLabel.lineBreakMode = .byTruncatingMiddle
        let titles = NSStackView(views: [titleLabel, fileLabel])
        titles.orientation = .vertical
        titles.alignment = .leading
        titles.spacing = 2
        let header = NSStackView(views: [icon, titles])
        header.orientation = .horizontal
        header.spacing = 10

        presetStack.orientation = .vertical
        presetStack.alignment = .leading
        presetStack.spacing = 8

        // 自訂尺寸
        customRadio.target = self
        customRadio.action = #selector(radioChanged(_:))
        for f in [widthField, heightField] {
            f.placeholderString = "自動"
            f.alignment = .right
            f.translatesAutoresizingMaskIntoConstraints = false
            f.widthAnchor.constraint(equalToConstant: 70).isActive = true
            f.target = self
            f.action = #selector(customEdited)
        }
        widthField.stringValue = defaults.string(forKey: "resize.customW") ?? "1280"
        heightField.stringValue = defaults.string(forKey: "resize.customH") ?? ""
        unitPopup.addItems(withTitles: ["像素", "百分比", "公分", "英吋"])
        unitPopup.selectItem(at: defaults.integer(forKey: "resize.unit"))
        let customRow = NSStackView(views: [customRadio, widthField, NSTextField(labelWithString: "×"), heightField, unitPopup])
        customRow.orientation = .horizontal
        customRow.spacing = 6

        fitPopup.addItems(withTitles: ["符合：整張放進範圍內（不裁切）", "填滿：填滿範圍（會裁掉多出來的部分）", "延展：剛好等於範圍（可能變形）"])
        fitPopup.selectItem(at: defaults.integer(forKey: "resize.fit"))
        let fitRow = NSStackView(views: [NSTextField(labelWithString: "縮放方式"), fitPopup])
        fitRow.orientation = .horizontal
        fitRow.spacing = 8

        shrinkBox.state = boolSetting("resize.shrinkOnly", true) ? .on : .off
        orientBox.state = boolSetting("resize.ignoreOrientation", true) ? .on : .off
        replaceBox.state = boolSetting("resize.replace", false) ? .on : .off
        metaBox.state = boolSetting("resize.removeMeta", false) ? .on : .off

        progress.style = .bar
        progress.isIndeterminate = false
        progress.isHidden = true

        let cancel = NSButton(title: "取消", target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        goButton.target = self
        goButton.action = #selector(go)
        goButton.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [spacer, cancel, goButton])
        buttons.orientation = .horizontal
        buttons.spacing = 10

        let sep1 = NSBox(); sep1.boxType = .separator
        let sep2 = NSBox(); sep2.boxType = .separator
        let main = NSStackView(views: [header, sep1, presetStack, customRow, fitRow, sep2,
                                       shrinkBox, orientBox, replaceBox, metaBox, progress, buttons])
        main.orientation = .vertical
        main.alignment = .leading
        main.spacing = 12
        main.setCustomSpacing(16, after: header)
        main.setCustomSpacing(18, after: metaBox)
        main.edgeInsets = NSEdgeInsets(top: 40, left: 24, bottom: 20, right: 24)
        main.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(main)
        NSLayoutConstraint.activate([
            main.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            main.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            main.topAnchor.constraint(equalTo: content.topAnchor),
            main.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            content.widthAnchor.constraint(equalToConstant: 480),
            sep1.widthAnchor.constraint(equalTo: main.widthAnchor, constant: -48),
            sep2.widthAnchor.constraint(equalTo: main.widthAnchor, constant: -48),
            progress.widthAnchor.constraint(equalTo: main.widthAnchor, constant: -48),
            buttons.widthAnchor.constraint(equalTo: main.widthAnchor, constant: -48),
            fileLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 380),
        ])
        return w
    }

    private func rebuildPresets() {
        presets = loadPresets()
        for v in presetStack.arrangedSubviews { presetStack.removeView(v) }
        radios = []
        for (i, p) in presets.enumerated() {
            let size: String
            if p.width > 0 && p.height > 0 { size = "\(p.width) × \(p.height)" }
            else if p.width > 0 { size = "寬 \(p.width)" }
            else { size = "高 \(p.height)" }
            let r = NSButton(radioButtonWithTitle: "\(p.name)　\(size) 像素", target: self, action: #selector(radioChanged(_:)))
            r.tag = i
            radios.append(r)
            presetStack.addArrangedSubview(r)
        }
        let last = defaults.object(forKey: "resize.preset") as? Int ?? 1
        selectRadio(last >= 0 && last < radios.count ? radios[last] : customRadio)
    }

    private func selectRadio(_ chosen: NSButton) {
        for r in radios + [customRadio] { r.state = r === chosen ? .on : .off }
    }

    @objc private func radioChanged(_ sender: NSButton) { selectRadio(sender) }
    @objc private func customEdited() { selectRadio(customRadio) }

    @objc private func cancel() { window.close() }

    @objc private func go() {
        guard !files.isEmpty else { return }
        let presetIndex = radios.firstIndex { $0.state == .on }
        var job = ResizeJob(presetName: "", width: 0, height: 0, unit: .pixel,
                            fit: ResizeFit(rawValue: fitPopup.indexOfSelectedItem) ?? .fit,
                            shrinkOnly: shrinkBox.state == .on, ignoreOrientation: orientBox.state == .on,
                            replaceOriginal: replaceBox.state == .on, removeMetadata: metaBox.state == .on,
                            nameFormat: defaults.string(forKey: "resize.nameFormat") ?? "%1 (%2)",
                            quality: Double(defaults.object(forKey: "resize.quality") as? Int ?? 90) / 100,
                            keepDate: boolSetting("resize.keepDate", false))
        if let i = presetIndex {
            let p = presets[i]
            job.presetName = p.name
            job.width = Double(p.width)
            job.height = Double(p.height)
        } else {
            job.presetName = "自訂"
            job.width = Double(widthField.stringValue) ?? 0
            job.height = Double(heightField.stringValue) ?? 0
            job.unit = ResizeUnit(rawValue: unitPopup.indexOfSelectedItem) ?? .pixel
            guard job.width > 0 || job.height > 0 else { NSSound.beep(); return }
        }

        // 記住這次的選擇
        defaults.set(presetIndex ?? -1, forKey: "resize.preset")
        defaults.set(widthField.stringValue, forKey: "resize.customW")
        defaults.set(heightField.stringValue, forKey: "resize.customH")
        defaults.set(unitPopup.indexOfSelectedItem, forKey: "resize.unit")
        defaults.set(fitPopup.indexOfSelectedItem, forKey: "resize.fit")
        defaults.set(shrinkBox.state == .on, forKey: "resize.shrinkOnly")
        defaults.set(orientBox.state == .on, forKey: "resize.ignoreOrientation")
        defaults.set(replaceBox.state == .on, forKey: "resize.replace")
        defaults.set(metaBox.state == .on, forKey: "resize.removeMeta")

        let list = files
        goButton.isEnabled = false
        progress.isHidden = false
        progress.minValue = 0
        progress.maxValue = Double(list.count)
        progress.doubleValue = 0
        DispatchQueue.global(qos: .userInitiated).async {
            let (ok, failed) = ImageResizer.run(list, job: job) { done in
                DispatchQueue.main.async { self.progress.doubleValue = Double(done) }
            }
            DispatchQueue.main.async {
                self.progress.isHidden = true
                self.goButton.isEnabled = true
                self.window.close()
                Toast.show("已調整 \(ok) 張圖片" + (failed > 0 ? "，\(failed) 張失敗" : ""))
            }
        }
    }
}

