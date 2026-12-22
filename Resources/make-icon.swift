// 產生 MyToys 的 App 圖示：黑白立體六角螺帽，光從左上方來
//   swift Resources/make-icon.swift     → 更新同資料夾的 AppIcon.icns 和 AppIcon.png
import AppKit

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
func gray(_ v: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: v, green: v, blue: v, alpha: a) }

/// 圓角多邊形
func rounded(_ pts: [CGPoint], _ r: CGFloat) -> CGPath {
    let p = CGMutablePath(), n = pts.count
    p.move(to: CGPoint(x: (pts[n-1].x + pts[0].x) / 2, y: (pts[n-1].y + pts[0].y) / 2))
    for i in 0..<n { p.addArc(tangent1End: pts[i], tangent2End: pts[(i + 1) % n], radius: r) }
    p.closeSubpath()
    return p
}

/// 由上到下的灰階漸層
func fill(_ c: CGContext, _ path: CGPath, _ top: CGFloat, _ bottom: CGFloat) {
    let box = path.boundingBox
    let g = CGGradient(colorsSpace: sRGB, colors: [gray(top), gray(bottom)] as CFArray, locations: [0, 1])!
    c.saveGState()
    c.addPath(path)
    c.clip()
    c.drawLinearGradient(g, start: CGPoint(x: 0, y: box.minY), end: CGPoint(x: 0, y: box.maxY), options: [])
    c.restoreGState()
}

/// 畫在 1024×1024、原點在左上的座標
func draw(_ c: CGContext) {
    // 白色底板（macOS 圖示格線：底板 824，外圍留給陰影）
    let plate = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10 * c.ctm.a), blur: 24 * c.ctm.a, color: gray(0, 0.30))
    c.addPath(plate)
    c.setFillColor(gray(1))
    c.fillPath()
    c.restoreGState()
    fill(c, plate, 1, 0.955)

    let R: CGFloat = 300            // 螺帽半徑
    let squash: CGFloat = 0.52      // 頂面壓扁的程度（視角）
    let T: CGFloat = 222            // 厚度
    let line: CGFloat = 30          // 側面之間的黑線
    let h = R * 0.866 * squash, cy = 512 - T / 2
    func v(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 512 + x, y: cy + y) }

    fill(c, rounded([v(-R, 0), v(-R/2, -h), v(R/2, -h), v(R, 0), v(R, T), v(R/2, h + T), v(-R/2, h + T), v(-R, T)], 92), 0.20, 0.03)

    // 三個側面：左淺灰、正面白、右深灰
    let front: [(x: CGFloat, y: CGFloat)] = [(-R, 0), (-R/2, h), (R/2, h), (R, 0)]
    let shade: [(CGFloat, CGFloat)] = [(0.93, 0.80), (1.0, 0.93), (0.76, 0.58)]
    for i in 0..<3 {
        let a = front[i], b = front[i + 1], slope = (b.y - a.y) / (b.x - a.x)
        let x0 = a.x + (i == 0 ? line : line / 2), x1 = b.x - (i == 2 ? line : line / 2)
        let gap = line * sqrt(1 + slope * slope)      // 斜邊的黑線看起來才會一樣粗
        func y(_ x: CGFloat) -> CGFloat { a.y + (x - a.x) * slope }
        fill(c, rounded([v(x0, y(x0) + gap * 0.85), v(x1, y(x1) + gap * 0.85), v(x1, y(x1) + T - gap), v(x0, y(x0) + T - gap)], 26),
             shade[i].0, shade[i].1)
    }

    // 圓孔
    let rx: CGFloat = 118, ry = rx * squash
    c.setFillColor(gray(0.985))
    c.fillEllipse(in: CGRect(x: 512 - rx, y: cy - ry, width: rx * 2, height: ry * 2))
}

func png(_ px: Int) -> Data {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: CGFloat(px))
    c.scaleBy(x: CGFloat(px) / 1024, y: -CGFloat(px) / 1024)
    draw(c)
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appendingPathComponent("MyToys-\(getpid()).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    try png(s).write(to: set.appendingPathComponent("icon_\(s)x\(s).png"))
    try png(s * 2).write(to: set.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
}
try png(256).write(to: dir.appendingPathComponent("AppIcon.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", dir.appendingPathComponent("AppIcon.icns").path]
try p.run()
p.waitUntilExit()
try? FileManager.default.removeItem(at: set)
print(p.terminationStatus == 0 ? "✅ 圖示已更新" : "❌ iconutil 失敗")
exit(p.terminationStatus)
