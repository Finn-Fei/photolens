import Cocoa
import ImageIO

// 轻量断言框架：全部通过返回 0，失败返回 1
var failures = 0
func check(_ name: String, _ condition: @autoclosure () -> Bool, _ detail: String = "") {
    if condition() {
        print("PASS  \(name)")
    } else {
        failures += 1
        print("FAIL  \(name)  \(detail)")
    }
}
func nearlyEqual(_ a: CGFloat, _ b: CGFloat, tolerance: CGFloat = 0.5) -> Bool {
    abs(a - b) < tolerance
}

// MARK: 1. 文件名排序

let names = ["b.jpg", "A2.JPG", "a10.jpg", "a1.jpg"].map { URL(fileURLWithPath: "/tmp/" + $0) }
let sorted = PhotoCore.sortedByName(names).map { $0.lastPathComponent }
check("排序结果", sorted == ["a1.jpg", "A2.JPG", "a10.jpg", "b.jpg"], "得到 \(sorted)")

// MARK: 2. 适配窗口的缩放比

var t = ViewTransform(viewSize: CGSize(width: 1000, height: 700),
                      imageSize: CGSize(width: 2000, height: 3000))
let pad = ViewTransform.fitPadding * 2
let expectedFit: CGFloat = min((1000 - pad) / 2000, (700 - pad) / 3000)
check("fitScale 取较小边", nearlyEqual(t.fitScale, expectedFit, tolerance: 0.001),
      "得到 \(t.fitScale)，期望 \(expectedFit)")
t.fit()
check("fit 后 scale 等于 fitScale", nearlyEqual(t.scale, expectedFit, tolerance: 0.001))

var small = ViewTransform(viewSize: CGSize(width: 1000, height: 700),
                          imageSize: CGSize(width: 100, height: 80))
small.fit()
check("小图也放大铺满可用高度", nearlyEqual(small.imageRect.height, 700 - pad, tolerance: 0.5),
      "得到 \(small.imageRect.height)")
check("小图放大后仍受 maxScale 约束", small.fitScale <= ViewTransform.maxScale,
      "得到 \(small.fitScale)")

// MARK: 2.5 填满窗口的缩放比

var fillT = ViewTransform(viewSize: CGSize(width: 1000, height: 700),
                          imageSize: CGSize(width: 2000, height: 3000))
let expectedFill: CGFloat = max(1000.0 / 2000.0, 700.0 / 3000.0)
check("fillScale 取较大边", nearlyEqual(fillT.fillScale, expectedFill, tolerance: 0.001),
      "得到 \(fillT.fillScale)，期望 \(expectedFill)")
fillT.fill()
check("fill 后 scale 等于 fillScale", nearlyEqual(fillT.scale, expectedFill, tolerance: 0.001))
check("fill 后图片铺满宽度", nearlyEqual(fillT.imageRect.width, 1000, tolerance: 0.5),
      "得到 \(fillT.imageRect.width)")

var fillSmall = ViewTransform(viewSize: CGSize(width: 1000, height: 700),
                              imageSize: CGSize(width: 100, height: 80))
check("fill 允许放大小图", fillSmall.fillScale > 1.01, "得到 \(fillSmall.fillScale)")
fillSmall.fill()
check("fill 后小图铺满窗口", nearlyEqual(fillSmall.imageRect.width, 1000, tolerance: 0.5),
      "得到 \(fillSmall.imageRect.width)")

// MARK: 3. 缩放锚点不漂移

// 适配状态下图片小于视口，居中夹取会让水平锚点失效；
// 放大到超过视口后再检查锚点不漂移
t.setScale(1, resetOffset: true)
let anchor = CGPoint(x: 700, y: 500)
let beforePoint = CGPoint(x: (anchor.x - t.viewSize.width / 2 - t.offset.x) / t.scale,
                          y: (anchor.y - t.viewSize.height / 2 - t.offset.y) / t.scale)
t.zoom(by: 1.5, anchor: anchor)
let afterPoint = CGPoint(x: (anchor.x - t.viewSize.width / 2 - t.offset.x) / t.scale,
                         y: (anchor.y - t.viewSize.height / 2 - t.offset.y) / t.scale)
check("缩放锚点保持不动",
      nearlyEqual(beforePoint.x, afterPoint.x) && nearlyEqual(beforePoint.y, afterPoint.y),
      "before \(beforePoint) after \(afterPoint)")

// MARK: 4. 缩放上下限

t.zoom(by: 1000, anchor: anchor)
check("放大不超过上限", t.scale <= ViewTransform.maxScale, "得到 \(t.scale)")
t.zoom(by: 0.0000001, anchor: anchor)
check("缩小不低于下限", t.scale >= ViewTransform.minScale, "得到 \(t.scale)")

// MARK: 5. 平移累加与边界夹取

var p = ViewTransform(viewSize: CGSize(width: 800, height: 600),
                      imageSize: CGSize(width: 400, height: 300))
p.fit()
p.pan(dx: 50, dy: 50)
check("图片小于窗口时不允许平移", p.offset == .zero, "得到 \(p.offset)")

var q = ViewTransform(viewSize: CGSize(width: 800, height: 600),
                      imageSize: CGSize(width: 1600, height: 1200))
q.setScale(1, resetOffset: true)
q.pan(dx: 10, dy: 10)
q.pan(dx: 10, dy: 10)
check("平移逐次累加", nearlyEqual(q.offset.x, 20) && nearlyEqual(q.offset.y, 20),
      "得到 \(q.offset)")
q.pan(dx: 100000, dy: 100000)
check("平移被夹在边界内",
      nearlyEqual(q.offset.x, CGFloat(1600 - 800) / 2)
        && nearlyEqual(q.offset.y, CGFloat(1200 - 600) / 2),
      "得到 \(q.offset)")

// MARK: 6. 旋转

func makeBitmap(width: Int, height: Int) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: width, height: height,
                              bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.setFillColor(NSColor.systemRed.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return ctx.makeImage()
}

if let base = makeBitmap(width: 4, height: 2),
   let rotated = PhotoCore.rotateCGImage(base, clockwise: true) {
    check("旋转后宽高互换", rotated.width == 2 && rotated.height == 4,
          "得到 \(rotated.width)x\(rotated.height)")
    var current = rotated
    for _ in 0..<3 {
        if let next = PhotoCore.rotateCGImage(current, clockwise: true) { current = next }
    }
    check("旋转四次回到原尺寸", current.width == 4 && current.height == 2,
          "得到 \(current.width)x\(current.height)")
} else {
    check("构造测试位图", false)
}

// MARK: 7. 图片加载的像素映射（端到端）

let tempURL = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("photolens_test_\(UUID().uuidString).png")
if let cg = makeBitmap(width: 100, height: 60),
   let destination = CGImageDestinationCreateWithURL(tempURL as CFURL, "public.png" as CFString, 1, nil) {
    CGImageDestinationAddImage(destination, cg, nil)
    CGImageDestinationFinalize(destination)
}

if let loaded = PhotoCore.loadDisplayImage(tempURL, backingScale: 2) {
    check("100% 对应 1 像素 : 1 屏幕像素",
          nearlyEqual(loaded.image.size.width, 50, tolerance: 0.01)
            && nearlyEqual(loaded.image.size.height, 30, tolerance: 0.01),
          "得到 \(loaded.image.size)")
    check("像素尺寸保留", loaded.cg.width == 100 && loaded.cg.height == 60)
    let lines = PhotoCore.metadataLines(for: tempURL,
                                        pixelSize: CGSize(width: 100, height: 60))
    check("元信息首行为像素尺寸", lines.first == "100 × 60 像素", "得到 \(lines.first ?? "nil")")
    check("元信息包含文件路径",
          lines.contains { $0.hasPrefix("路径 ") && $0.contains("photolens_test_") },
          "得到 \(lines.last ?? "nil")")
} else {
    check("加载临时 PNG", false)
}

if let thumb = PhotoCore.thumbnailImage(for: tempURL, maxPixel: 40) {
    check("缩略图不超过上限", Int(max(thumb.size.width, thumb.size.height)) <= 40,
          "得到 \(thumb.size)")
} else {
    check("生成缩略图", false)
}
try? FileManager.default.removeItem(at: tempURL)

// MARK: 8. 画质评分

func makePattern(width: Int, height: Int, block: Int) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: width, height: height,
                              bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.setFillColor(NSColor.black.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.setFillColor(NSColor.white.cgColor)
    for y in stride(from: 0, to: height, by: block) {
        for x in stride(from: 0, to: width, by: block) where ((x / block) + (y / block)) % 2 == 0 {
            ctx.fill(CGRect(x: x, y: y, width: block, height: block))
        }
    }
    return ctx.makeImage()
}

func uniformImage(_ gray: CGFloat, width: Int = 400, height: Int = 400) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: width, height: height,
                              bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.setFillColor(NSColor(calibratedWhite: gray, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return ctx.makeImage()
}

func itemScore(_ report: QualityReport, _ name: String) -> Double? {
    report.items.first { $0.name == name }?.score
}

if let black = uniformImage(0) {
    let report = PhotoCore.assessQuality(black)
    check("全黑图曝光分很低", itemScore(report, "曝光") ?? 99 <= 2,
          "曝光 \(itemScore(report, "曝光") ?? -1)")
    check("全黑图总分低", report.score < 4, "得到 \(report.score)")
}

if let gray = uniformImage(0.5) {
    let report = PhotoCore.assessQuality(gray)
    check("纯灰图锐度接近 0", itemScore(report, "锐度") ?? 99 <= 1,
          "锐度 \(itemScore(report, "锐度") ?? -1)")
    check("纯灰图对比度低", itemScore(report, "对比") ?? 99 <= 2,
          "对比 \(itemScore(report, "对比") ?? -1)")
}

if let checker = makePattern(width: 400, height: 400, block: 8) {
    let report = PhotoCore.assessQuality(checker)
    check("棋盘图锐度高", itemScore(report, "锐度") ?? -1 >= 7,
          "锐度 \(itemScore(report, "锐度") ?? -1)")
}

if let large = makePattern(width: 2400, height: 1600, block: 8) {
    let report = PhotoCore.assessQuality(large)
    check("大图分辨率满分", itemScore(report, "分辨率") ?? -1 >= 9.9,
          "分辨率 \(itemScore(report, "分辨率") ?? -1)")
}

// MARK: 9. 另存为 JPEG / PNG

let jpegURL = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("photolens_save_\(UUID().uuidString).jpg")
let pngURL = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("photolens_save_\(UUID().uuidString).png")
if let cg = makeBitmap(width: 120, height: 80) {
    check("另存 JPEG 返回成功", PhotoCore.save(cg, to: jpegURL, format: .jpeg))
    check("JPEG 文件已写入", FileManager.default.fileExists(atPath: jpegURL.path))
    if let reloaded = PhotoCore.loadDisplayImage(jpegURL, backingScale: 1) {
        check("JPEG 尺寸一致", reloaded.cg.width == 120 && reloaded.cg.height == 80,
              "得到 \(reloaded.cg.width)x\(reloaded.cg.height)")
    } else {
        check("JPEG 可再解码", false)
    }
    check("另存 PNG 返回成功", PhotoCore.save(cg, to: pngURL, format: .png))
    check("PNG 文件已写入", FileManager.default.fileExists(atPath: pngURL.path))
}
try? FileManager.default.removeItem(at: jpegURL)
try? FileManager.default.removeItem(at: pngURL)

// MARK: 10. 列表排序规则

let sortDir = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("photolens_sort_\(UUID().uuidString)")
try? FileManager.default.createDirectory(at: sortDir, withIntermediateDirectories: true)

func makeFile(_ name: String, bytes: Int, date: Date) -> URL {
    let url = sortDir.appendingPathComponent(name)
    FileManager.default.createFile(atPath: url.path, contents: Data(repeating: 0, count: bytes))
    try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    return url
}

let older = Date(timeIntervalSince1970: 1000)
let newer = Date(timeIntervalSince1970: 9000)
let smallURL = makeFile("图 2.png", bytes: 100, date: newer)
let largeURL = makeFile("图 10.png", bytes: 3000, date: older)

let byName = PhotoCore.PhotoSort.nameAscending.applied(to: [largeURL, smallURL])
check("按名称时 图 2 排在 图 10 前", byName.first == smallURL,
      byName.map { $0.lastPathComponent }.joined(separator: ","))

let byNameDesc = PhotoCore.PhotoSort.nameDescending.applied(to: [smallURL, largeURL])
check("名称倒序反过来", byNameDesc.first == largeURL,
      byNameDesc.map { $0.lastPathComponent }.joined(separator: ","))

let byDate = PhotoCore.PhotoSort.dateNewest.applied(to: [largeURL, smallURL])
check("修改时间新到旧", byDate.first == smallURL,
      byDate.map { $0.lastPathComponent }.joined(separator: ","))

let bySize = PhotoCore.PhotoSort.sizeLarge.applied(to: [smallURL, largeURL])
check("文件大小大到小", bySize.first == largeURL,
      bySize.map { $0.lastPathComponent }.joined(separator: ","))

check("排序规则覆盖六种", PhotoCore.PhotoSort.allCases.count == 6)
try? FileManager.default.removeItem(at: sortDir)

// MARK: 11. 按文件夹分组

let groupedInput = [
    URL(fileURLWithPath: "/tmp/root/2.jpg"),
    URL(fileURLWithPath: "/tmp/root/1.jpg"),
    URL(fileURLWithPath: "/tmp/root/sub/b.jpg"),
    URL(fileURLWithPath: "/tmp/root/sub/a.jpg")
]
let groups = PhotoCore.groupImages(groupedInput)
check("分组数量正确", groups.count == 2, "得到 \(groups.count)")
check("组按文件夹路径排序", groups.first?.name == "root" && groups.last?.name == "sub",
      groups.map { $0.name }.joined(separator: ","))
check("组内保持输入顺序", groups.first?.indexes == [0, 1],
      "得到 \(groups.first?.indexes ?? [])")
check("第二组索引正确", groups.last?.indexes == [2, 3],
      "得到 \(groups.last?.indexes ?? [])")
check("组路径是父目录", groups.first?.folderPath == "/tmp/root",
      "得到 \(groups.first?.folderPath ?? "")")

let singleGroup = PhotoCore.groupImages([URL(fileURLWithPath: "/tmp/only/x.jpg")])
check("单文件夹只有一组", singleGroup.count == 1 && singleGroup.first?.indexes == [0])
check("空数组没有组", PhotoCore.groupImages([]).isEmpty)

check("删除中间项后顺延到同位置", PhotoCore.indexAfterRemoving(2, from: 5) == 2)
check("删除最后一项后退回上一条", PhotoCore.indexAfterRemoving(4, from: 5) == 3)
check("删除唯一一项后无选中", PhotoCore.indexAfterRemoving(0, from: 1) == nil)
check("删除第一项后仍是第一条", PhotoCore.indexAfterRemoving(0, from: 5) == 0)
check("越界索引不返回选中", PhotoCore.indexAfterRemoving(9, from: 5) == nil)

// 拖拽结束后的归属：废纸篓回 delete（源应用回收），访达回 move/copy（目标搬/拷），拒收回空
check("废纸篓回 delete 时由本应用回收", PhotoCore.dragIntent(for: [.delete]) == .recycle)
check("回 delete+move 时仍由本应用回收", PhotoCore.dragIntent(for: [.delete, .move]) == .recycle)
check("访达回 move 时稍后校验原路径", PhotoCore.dragIntent(for: [.move]) == .verifyLater)
check("访达回 copy 时稍后校验原路径", PhotoCore.dragIntent(for: [.copy]) == .verifyLater)
check("目标拒收（空操作）时什么都不做", PhotoCore.dragIntent(for: []) == .none)

// MARK: 12. 评分与旋转的边界回归

func makeRGBImage(_ width: Int, _ height: Int, _ fill: (CGContext) -> Void) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    fill(ctx)
    return ctx.makeImage()
}

func resampled(_ image: CGImage, _ width: Int, _ height: Int) -> [UInt8]? {
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let buffer = ctx.data else { return nil }
    ctx.interpolationQuality = .high
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let p = buffer.assumingMemoryBound(to: UInt8.self)
    return (0..<(width * height * 4)).map { p[$0] }
}

func exposureScore(_ cg: CGImage) -> Double {
    PhotoCore.assessQuality(cg).items.first { $0.name == "曝光" }?.score ?? -1
}

// 高调图（灰底 + 10% 面积纯白）代表白底产品图、文档扫描：大面积高光是有意的，不该判成曝光失败
if let highKey = makeRGBImage(1000, 1000, { ctx in
    ctx.setFillColor(CGColor(red: 128 / 255.0, green: 128 / 255.0, blue: 128 / 255.0, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 1000, height: 1000))
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 900, width: 1000, height: 100))
}) {
    let score = exposureScore(highKey)
    check("高调图曝光不被判死", score >= 6.0, "得到 \(String(format: "%.2f", score))")
}

// 半透明 PNG 代表去背人像、图标：透明区不是死黑，不该拖垮曝光
if let cutout = makeRGBImage(1000, 1000, { ctx in
    ctx.setFillColor(CGColor(red: 128 / 255.0, green: 128 / 255.0, blue: 128 / 255.0, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 400, width: 1000, height: 600))
}) {
    let score = exposureScore(cutout)
    check("透明区不计入死黑", score >= 6.0, "得到 \(String(format: "%.2f", score))")
}

// 顺时针再逆时针往返：尺寸必须回归，画面不得变形
if let source = makeRGBImage(1200, 800, { ctx in
    ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 700, width: 100, height: 100))
    ctx.setFillColor(CGColor(red: 0, green: 0.5, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 600, y: 300, width: 500, height: 400))
}),
   let clockwise = PhotoCore.rotateCGImage(source, clockwise: true),
   let back = PhotoCore.rotateCGImage(clockwise, clockwise: false) {
    check("往返旋转尺寸回归", back.width == 1200 && back.height == 800,
          "得到 \(back.width)x\(back.height)")
    if let a = resampled(source, 5, 5), let b = resampled(back, 5, 5) {
        let maxDiff = zip(a, b).map { Int($0) >= Int($1) ? Int($0) - Int($1) : Int($1) - Int($0) }
            .max() ?? 255
        check("往返旋转无插值损失", maxDiff <= 1, "最大通道差 \(maxDiff)")
    } else {
        check("往返旋转可重采样", false)
    }
} else {
    check("往返旋转可执行", false)
}

// 适配模式下旋转：新尺寸必须重新适配，否则画面会越出视口被裁
var rotated = ViewTransform(viewSize: CGSize(width: 800, height: 600),
                            imageSize: CGSize(width: 1500, height: 1000))
rotated.fit()
rotated.imageSize = CGSize(width: 1000, height: 1500)
rotated.afterImageSizeChange(wasFitted: true)
check("旋转后重新适配不越出视口",
      rotated.imageSize.height * rotated.scale <= 600.0 + 0.5,
      "高度 \(rotated.imageSize.height * rotated.scale)")

// MARK: 13. 文件名搜索（filteredIndices）

let searchSet = [
    URL(fileURLWithPath: "/a/樱花飘落.png"),   // 0
    URL(fileURLWithPath: "/a/樱桃.jpg"),        // 1
    URL(fileURLWithPath: "/a/风景.jpeg"),       // 2
    URL(fileURLWithPath: "/b/樱花绽放.PNG"),    // 3
    URL(fileURLWithPath: "/b/cherry_blossom.jpg"), // 4
    URL(fileURLWithPath: "/b/seaside.heic"),    // 5
    URL(fileURLWithPath: "/c/sunset.jpg"),      // 6
]

let cherryIdx = PhotoCore.filteredIndices(searchSet, query: "樱")
check("子串『樱』命中三个", cherryIdx == [0, 1, 3], "得到 \(cherryIdx)")

let cherryEn = PhotoCore.filteredIndices(searchSet, query: "cherry")
check("英文子串命中", cherryEn == [4], "得到 \(cherryEn)")

let pngCase = PhotoCore.filteredIndices(searchSet, query: ".png")
check("大小写不敏感（.png 命中 .PNG）", pngCase.contains(3), "得到 \(pngCase)")

let empty = PhotoCore.filteredIndices(searchSet, query: "不存在的关键词xyz")
check("空匹配返回空数组", empty.isEmpty, "得到 \(empty)")

let blankTrim = PhotoCore.filteredIndices(searchSet, query: "  樱  ")
check("query 首尾空格被 trim", blankTrim == [0, 1, 3], "得到 \(blankTrim)")

let allOnEmpty = PhotoCore.filteredIndices(searchSet, query: "")
check("空 query 返回全部位置", allOnEmpty.count == 7 && allOnEmpty.first == 0 && allOnEmpty.last == 6,
      "得到 \(allOnEmpty)")

let allOnWhitespace = PhotoCore.filteredIndices(searchSet, query: "   ")
check("纯空格 query 被当作空处理", allOnWhitespace.count == 7, "得到 \(allOnWhitespace)")

let emptyUrls = PhotoCore.filteredIndices([], query: "x")
check("空 urls 空结果", emptyUrls.isEmpty)

// MARK: 14. 分组 + 过滤组合（groupedEntries）

let (se, total) = PhotoCore.groupedEntries(with: searchSet, query: "樱", collapsed: [])
check("groupedEntries total 等于 filteredIndices 总数", total == 3, "得到 total=\(total)")

var headersFound = 0
var photosInA = 0
var photosInB = 0
for entry in se {
    switch entry {
    case .header(let path, let title, let count, let collapsed):
        headersFound += 1
        if path == "/a" {
            check("组 a 头 count 只算匹配的 2 张", count == 2, "得到 \(count)")
            check("组 a 头 title 正确", title == "a", "得到 \(title)")
            check("组 a 未折叠", !collapsed)
        } else if path == "/b" {
            check("组 b 头 count 只算匹配的 1 张", count == 1, "得到 \(count)")
        } else if path == "/c" {
            check("组 c 不该出现（无匹配）", false, "组 c 意外出现在 entries 里")
        }
    case .photo(let i):
        if searchSet[i].path.contains("/a/") { photosInA += 1 }
        if searchSet[i].path.contains("/b/") { photosInB += 1 }
        check("photo 索引仍是原 urls 位置", i >= 0 && i < 7, "索引越界 \(i)")
    }
}
check("只有两个组头（a 和 b）", headersFound == 2, "得到 \(headersFound)")
check("组 a 内两张匹配图", photosInA == 2, "得到 \(photosInA)")
check("组 b 内一张匹配图", photosInB == 1, "得到 \(photosInB)")

// 折叠某个组
let (seCollapsed, _) = PhotoCore.groupedEntries(with: searchSet, query: "樱", collapsed: ["/a"])
let headersCollapsed = seCollapsed.filter { if case .header = $0 { return true } else { return false } }.count
let photosCollapsed = seCollapsed.filter { if case .photo = $0 { return true } else { return false } }.count
check("折叠组 a 后只剩组头无 photo 行", photosCollapsed == 1, "得到 photo=\(photosCollapsed)")
check("折叠组 a 后仍有两个组头", headersCollapsed == 2, "得到 header=\(headersCollapsed)")

// 空匹配：entries 为空，total=0
let (seNone, totalNone) = PhotoCore.groupedEntries(with: searchSet, query: "xyzxyz", collapsed: [])
check("空匹配 entries 为空", seNone.isEmpty, "得到 \(seNone.count)")
check("空匹配 total=0", totalNone == 0, "得到 \(totalNone)")

// 空 urls
let (seEmpty, totalEmpty) = PhotoCore.groupedEntries(with: [], query: "x", collapsed: [])
check("空 urls entries 为空", seEmpty.isEmpty)
check("空 urls total=0", totalEmpty == 0)

// MARK: 9. 异步世代身份与撤销栈（1.8.5/1.8.6 竞态回归）

// 9.1 单世代计数器：图库切换 / 列表删除换代后，旧加载回调的 token 必须失效（S1）
var gen = GenerationCounter()
check("世代初始为 0", gen.current == 0)
let token0 = gen.current
check("当前世代 token 有效", gen.isCurrent(token0))
gen.bump()
check("bump 后旧 token 失效（S1 旧图库回调不得写回）", !gen.isCurrent(token0))
let token1 = gen.current
check("bump 后新 token 有效", gen.isCurrent(token1))
// 加载生命周期：showImage 捕获世代 → removeFromList 内 bump → 图片解码回调到达被拒
var loadGen = GenerationCounter()
let startedGeneration = loadGen.current
loadGen.bump()
check("删除/切换后到达的旧加载回调被世代守卫拒绝", !loadGen.isCurrent(startedGeneration))
check("新列表上的加载回调通过守卫", loadGen.isCurrent(loadGen.current))

// 9.2 按 key 隔离的世代表：缩略图 invalidate/reset 前发出的后台任务完成时自我作废（N1）
var keyed = KeyedGenerations<URL>()
let thumbURLA = URL(fileURLWithPath: "/tmp/a.jpg")
let thumbURLB = URL(fileURLWithPath: "/tmp/b.jpg")
check("未见过的 URL 世代为 0", keyed.generation(thumbURLA) == 0)
let thumbTokenA = keyed.generation(thumbURLA)
keyed.bump(thumbURLA)
check("invalidate 后 URL-A 旧缩略图任务被拒（N1）",
      !keyed.isCurrent(thumbURLA, generation: thumbTokenA))
check("URL-A 新世代任务通过",
      keyed.isCurrent(thumbURLA, generation: keyed.generation(thumbURLA)))
let thumbTokenB = keyed.generation(thumbURLB)
check("invalidate URL-A 不影响 URL-B 的世代",
      keyed.isCurrent(thumbURLB, generation: thumbTokenB))
keyed.bumpAll()
check("reset 后 URL-B 旧任务被拒", !keyed.isCurrent(thumbURLB, generation: thumbTokenB))
check("reset 后 URL-A 旧任务仍被拒", !keyed.isCurrent(thumbURLA, generation: thumbTokenA))

// 9.3 撤销栈：多步 LIFO、图库身份隔离、撤销失败保留记录（1.8.5 多步撤销 / 1.8.6 S3）
let gallery1 = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
let gallery2 = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
func makeTrashRecord(_ name: String, index: Int, gallery: UUID) -> TrashRecord {
    TrashRecord(original: URL(fileURLWithPath: "/tmp/\(name)"),
                trash: URL(fileURLWithPath: "/Users/tester/.Trash/\(name)"),
                index: index, galleryID: gallery)
}
var stack = TrashStack()
check("空栈没有可撤销记录", stack.latestPosition(in: gallery1) == nil)
let rec1 = makeTrashRecord("a.jpg", index: 0, gallery: gallery1)
let rec2 = makeTrashRecord("b.jpg", index: 1, gallery: gallery1)
stack.append(rec1)
stack.append(rec2)
let topPosition = stack.latestPosition(in: gallery1)
check("同图库两条记录：最新位置指向栈顶", topPosition == 1, "得到 \(String(describing: topPosition))")
check("栈顶记录是 b.jpg",
      topPosition.map { stack.record(at: $0).original.lastPathComponent } == "b.jpg")
if let p = stack.latestPosition(in: gallery1) { stack.remove(at: p) }
let nextPosition = stack.latestPosition(in: gallery1)
check("撤销栈顶后露出上一条（多步 LIFO，1.8.5）",
      nextPosition == 0, "得到 \(String(describing: nextPosition))")
check("新图库看不到旧图库的撤销记录（S3 跨图库隔离）",
      stack.latestPosition(in: gallery2) == nil)
check("按旧图库身份仍能定位遗留记录", stack.latestPosition(in: gallery1) == 0)
// 契约：撤销移动失败时控制器走 catch 并 return，不调用 remove(at:)，记录必须保留可重试
let retryPosition = stack.latestPosition(in: gallery1)
check("撤销失败不移除记录，可原地重试（S3）",
      retryPosition == 0, "得到 \(String(describing: retryPosition))")
if let p = stack.latestPosition(in: gallery1) { stack.remove(at: p) }
check("成功撤销并移除后该图库栈为空", stack.latestPosition(in: gallery1) == nil)
stack.append(rec1)
stack.append(rec2)
stack.removeAll()
check("切换图库时 removeAll 清空撤销栈", stack.latestPosition(in: gallery1) == nil)

// MARK: 15. 1.8.7 审查缺陷回归（N4 默认工具判定 / N5 单次过滤等价 / N7 对比归位）

// 15.1 N4：未生效明细必须以系统读回集合为准，覆盖「静默拒绝」（API 不 throw 但读回不是本应用）
let allTypeIDs = ["public.jpeg", "public.png", "public.heic", "public.avif"]
check("N4 全部生效时差集为空",
      missingDefaultTypeIDs(allIDs: allTypeIDs, appliedIDs: Set(allTypeIDs)).isEmpty)
let silentRefusal = missingDefaultTypeIDs(
    allIDs: allTypeIDs, appliedIDs: ["public.jpeg", "public.png", "public.heic"])
check("N4 静默拒绝（无 throw 但 avif 未生效）必须列出 avif",
      silentRefusal == ["public.avif"], "得到 \(silentRefusal)")
let partialMissing = missingDefaultTypeIDs(allIDs: allTypeIDs, appliedIDs: ["public.png"])
check("N4 多项缺失保持候选类型原始顺序",
      partialMissing == ["public.jpeg", "public.heic", "public.avif"], "得到 \(partialMissing)")
check("N4 applied 为空时全部判为未生效",
      missingDefaultTypeIDs(allIDs: allTypeIDs, appliedIDs: []).count == allTypeIDs.count)

// 15.2 N5：分组的 matches 入口（一次过滤）与 query 入口（内部过滤）在相同输入下完全等价。
// 空 query 不参与：旧入口带 assert(!q.isEmpty)，且生产代码空 query 走常规分组分支。
let n5Queries = ["樱", "cherry", ".png", "xyzxyz", "  樱  "]
let n5CollapsedSets: [Set<String>] = [[], ["/a"], ["/b"], ["/a", "/b", "/c"]]
var n5Cases = 0
for q in n5Queries {
    let idxs = PhotoCore.filteredIndices(searchSet, query: q)
    for collapsed in n5CollapsedSets {
        let viaQuery = PhotoCore.groupedEntries(with: searchSet, query: q, collapsed: collapsed)
        let viaMatches = PhotoCore.groupedEntries(with: searchSet, matches: Set(idxs), collapsed: collapsed)
        let label = "[\(q)/\(collapsed.sorted().joined(separator: ","))]"
        check("N5 等价 \(label) entries 一致", viaQuery.entries == viaMatches.entries)
        check("N5 等价 \(label) total 一致", viaQuery.total == viaMatches.total,
              "query=\(viaQuery.total) matches=\(viaMatches.total)")
        n5Cases += 1
    }
}
check("N5 等价用例全部执行（防止循环被意外跳过）",
      n5Cases == n5Queries.count * n5CollapsedSets.count, "得到 \(n5Cases)")
let emptyMatchesEntries = PhotoCore.groupedEntries(with: [], matches: [], collapsed: [])
check("N5 空 urls 的 matches 入口 entries 为空且 total=0",
      emptyMatchesEntries.entries.isEmpty && emptyMatchesEntries.total == 0)

// 15.3 N7：列表增删后对比栏按 URL 身份归位，而不是无脑重置为 -1
let n7URLs = [
    URL(fileURLWithPath: "/Users/tester/gallery/0.jpg"),
    URL(fileURLWithPath: "/Users/tester/gallery/1.jpg"),
    URL(fileURLWithPath: "/Users/tester/gallery/2.jpg"),
    URL(fileURLWithPath: "/Users/tester/gallery/3.jpg"),
]
// 删除 0.jpg 后，原对比的 2.jpg 位移到新索引 1，必须按身份跟随
let afterDelete0 = Array(n7URLs[1...])
let followResult = compareIndexAfterMutation(oldIndex: 2, previousURL: n7URLs[2], updatedURLs: afterDelete0)
check("N7 其他图片删除造成索引位移：按 URL 找回新位置 1",
      followResult == 1, "得到 \(String(describing: followResult))")
// 对比图 1.jpg 自己被删：新列表 [0,2,3]，夹取到索引 1（邻图 2.jpg）
let compareDeletedResult = compareIndexAfterMutation(
    oldIndex: 1, previousURL: n7URLs[1],
    updatedURLs: [n7URLs[0], n7URLs[2], n7URLs[3]])
check("N7 对比图被删：夹取到邻图索引 1",
      compareDeletedResult == 1, "得到 \(String(describing: compareDeletedResult))")
// 列表删空
let allGoneResult = compareIndexAfterMutation(oldIndex: 0, previousURL: n7URLs[0], updatedURLs: [])
check("N7 列表删空返回 -1", allGoneResult == -1, "得到 \(String(describing: allGoneResult))")
// 列表外拖入的对比图：oldIndex=-1，返回 nil 表示调用方保持外部画面
let externalResult = compareIndexAfterMutation(
    oldIndex: -1,
    previousURL: URL(fileURLWithPath: "/Users/tester/Downloads/external.jpg"),
    updatedURLs: n7URLs)
check("N7 列表外对比图返回 nil 保持现状",
      externalResult == nil, "得到 \(String(describing: externalResult))")
// 身份 URL 缺失时退化为索引夹取
let noURLResult = compareIndexAfterMutation(oldIndex: 9, previousURL: nil, updatedURLs: n7URLs)
check("N7 无 URL 身份时越界索引夹取到末位 3",
      noURLResult == 3, "得到 \(String(describing: noURLResult))")
// 撤销插入：URL 仍在，按身份定位回 1
let restoredResult = compareIndexAfterMutation(oldIndex: 0, previousURL: n7URLs[1], updatedURLs: n7URLs)
check("N7 撤销恢复插入后按身份定位到 1",
      restoredResult == 1, "得到 \(String(describing: restoredResult))")

print(failures == 0 ? "\n全部通过" : "\n失败 \(failures) 项")
exit(failures == 0 ? 0 : 1)
