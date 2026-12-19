import Cocoa
import ImageIO
import CoreImage

// MARK: - 图片基础能力（无 UI 依赖，可单测）

enum PhotoCore {
    /// CIContext 初始化很贵（会拉起 GPU），全局复用一次
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "jpe", "jfif", "png", "heic", "heif", "tif", "tiff",
        "gif", "bmp", "webp", "avif", "ico"
    ]

    static func isImageURL(_ url: URL) -> Bool {
        imageExtensions.contains(url.pathExtension.lowercased())
    }

    /// 递归收集文件夹内的图片，可指定排序规则
    static func collectImages(in folder: URL, sort: PhotoSort = .nameAscending) -> [URL] {
        var result: [URL] = []
        guard let en = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        for case let url as URL in en {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            // 符号链接：目录跳过（避免环），文件按图片纳入
            if values?.isSymbolicLink == true {
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
                if isDirectory.boolValue {
                    en.skipDescendants()
                    continue
                }
                // 符号链接文件：判断扩展名即可
                guard isImageURL(url) else { continue }
                result.append(url)
                continue
            }
            // 普通条目：必须是 regular file（排除名为 xxx.png 的目录）
            guard values?.isRegularFile == true, isImageURL(url) else { continue }
            result.append(url)
        }
        return sort.applied(to: result)
    }

    static func sortedImageFiles(_ files: [URL], sort: PhotoSort) -> [URL] {
        sort.applied(to: files.filter { isImageURL($0) })
    }

    static func sortedByName(_ urls: [URL]) -> [URL] {
        urls.sorted {
            $0.lastPathComponent.compare(
                $1.lastPathComponent,
                options: [.numeric, .caseInsensitive, .diacriticInsensitive]
            ) == .orderedAscending
        }
    }

    /// 列表排序规则；同值时按文件名做稳定兜底，避免每次打开顺序抖动
    enum PhotoSort: String, CaseIterable {
        case nameAscending
        case nameDescending
        case dateNewest
        case dateOldest
        case sizeLarge
        case sizeSmall

        var title: String {
            switch self {
            case .nameAscending: return "名称 A → Z"
            case .nameDescending: return "名称 Z → A"
            case .dateNewest: return "修改时间 新 → 旧"
            case .dateOldest: return "修改时间 旧 → 新"
            case .sizeLarge: return "文件大小 大 → 小"
            case .sizeSmall: return "文件大小 小 → 大"
            }
        }

        func applied(to urls: [URL]) -> [URL] {
            switch self {
            case .nameAscending:
                return PhotoCore.sortedByName(urls)
            case .nameDescending:
                return Array(PhotoCore.sortedByName(urls).reversed())
            case .dateNewest:
                return urls.sorted { lhs, rhs in
                    let left = modificationDate(lhs), right = modificationDate(rhs)
                    return left == right ? nameLess(lhs, rhs) : left > right
                }
            case .dateOldest:
                return urls.sorted { lhs, rhs in
                    let left = modificationDate(lhs), right = modificationDate(rhs)
                    return left == right ? nameLess(lhs, rhs) : left < right
                }
            case .sizeLarge:
                return urls.sorted { lhs, rhs in
                    let left = fileSize(lhs), right = fileSize(rhs)
                    return left == right ? nameLess(lhs, rhs) : left > right
                }
            case .sizeSmall:
                return urls.sorted { lhs, rhs in
                    let left = fileSize(lhs), right = fileSize(rhs)
                    return left == right ? nameLess(lhs, rhs) : left < right
                }
            }
        }

        private func nameLess(_ lhs: URL, _ rhs: URL) -> Bool {
            lhs.lastPathComponent.compare(rhs.lastPathComponent,
                                          options: [.numeric, .caseInsensitive,
                                                    .diacriticInsensitive]) == .orderedAscending
        }

        private func modificationDate(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate) ?? .distantPast
        }

        private func fileSize(_ url: URL) -> Int {
            (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
    }

    /// 一组同文件夹的图片；indexes 指向传入扁平数组的位置，组内顺序继承数组当前顺序
    struct PhotoGroup {
        let folderPath: String
        let name: String
        let indexes: [Int]
    }

    /// 按父目录把扁平列表分组：组顺序按文件夹路径自然排序，组内保持数组原有的排序结果
    static func groupImages(_ urls: [URL]) -> [PhotoGroup] {
        var firstSeen: [String] = []
        var buckets: [String: [Int]] = [:]
        for (index, url) in urls.enumerated() {
            let key = url.deletingLastPathComponent().standardizedFileURL.path
            if buckets[key] == nil { firstSeen.append(key); buckets[key] = [] }
            buckets[key]?.append(index)
        }
        let sortedKeys = firstSeen.sorted {
            $0.compare($1, options: [.numeric, .caseInsensitive, .diacriticInsensitive]) == .orderedAscending
        }
        return sortedKeys.map { key in
            PhotoGroup(folderPath: key,
                       name: URL(fileURLWithPath: key).lastPathComponent,
                       indexes: buckets[key] ?? [])
        }
    }

    /// 从列表里删掉一项后应该选中哪一条：优先顺延到下一条，删的是最后一条则退回上一条；
    /// 列表被删空时返回 nil
    static func indexAfterRemoving(_ index: Int, from count: Int) -> Int? {
        guard count > 1, index >= 0, index < count else { return nil }
        return min(index, count - 2)
    }

    /// 拖拽结束后该由谁执行动作
    enum DragIntent: Equatable {
        /// 目标把 `.delete` 回传：系统只负责协商，回收必须由源应用做
        case recycle
        /// 目标（访达文件夹）自己搬文件，稍后校验原路径是否还在
        case verifyLater
        /// 目标拒收（`[]`），什么都不做
        case none
    }

    static func dragIntent(for operation: NSDragOperation) -> DragIntent {
        if operation.contains(.delete) { return .recycle }
        if !operation.isEmpty { return .verifyLater }
        return .none
    }

    // MARK: - 搜索

    /// 按文件名子串过滤，返回原始 urls 数组里的位置。空串返回全部位置。
    /// 大小写不敏感、不做分词，单纯 substring。
    static func filteredIndices(_ urls: [URL], query: String) -> [Int] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return urls.indices.map { $0 } }
        return urls.indices.filter { i in
            urls[i].lastPathComponent.localizedCaseInsensitiveContains(q)
        }
    }

    /// 分组 + 过滤组合：只保留有匹配项的组，组头 count 只算该组内匹配的，
    /// 组内 photo 行只出匹配的索引（仍是原 urls 的位置）。
    /// 返回 `(entries, totalFiltered)` —— totalFiltered 方便外层显示「找到 N 个」。
    /// 空 query 由调用方直接走常规重建（`rebuildStripEntries`），不走这里。
    static func groupedEntries(with urls: [URL],
                               query: String,
                               collapsed: Set<String>) -> (entries: [PhotoLensSearchEntry], total: Int) {
        let q = query.trimmingCharacters(in: .whitespaces)
        assert(!q.isEmpty, "空 query 应走常规重建，避免两个分支逻辑漂移")
        let matches = filteredIndices(urls, query: q)
        return groupedEntries(with: urls, matches: Set(matches), collapsed: collapsed)
    }

    /// 分组构建的唯一实现：调用方在一次按键流程里只计算一次 `filteredIndices`，
    /// 把匹配集合传入，条目构建 / 选中 / 计数共用同一份结果（N5 消除重复过滤）。
    static func groupedEntries(with urls: [URL],
                               matches allMatches: Set<Int>,
                               collapsed: Set<String>) -> (entries: [PhotoLensSearchEntry], total: Int) {
        guard !urls.isEmpty else { return ([], 0) }

        let groups = groupImages(urls)
        var out: [PhotoLensSearchEntry] = []
        for g in groups {
            let matchedInGroup = g.indexes.filter { allMatches.contains($0) }
            guard !matchedInGroup.isEmpty else { continue }
            out.append(.header(path: g.folderPath, title: g.name,
                               count: matchedInGroup.count,
                               collapsed: collapsed.contains(g.folderPath)))
            if !collapsed.contains(g.folderPath) {
                out.append(contentsOf: matchedInGroup.map { .photo($0) })
            }
        }
        return (out, allMatches.count)
    }

    /// 加载图片并按 EXIF 方向摆正；size 归一化为「1 点 = 1/backingScale 像素」，并附带画质评分
    static func loadDisplayImage(_ url: URL, backingScale: CGFloat) -> LoadedImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let raw = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }

        var cg = raw
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let orientation = props[kCGImagePropertyOrientation] as? Int32,
           orientation != 1 {
            let oriented = CIImage(cgImage: raw).oriented(forExifOrientation: orientation)
            if let fixed = ciContext.createCGImage(oriented, from: oriented.extent) {
                cg = fixed
            }
        }

        let size = NSSize(width: CGFloat(cg.width) / backingScale,
                          height: CGFloat(cg.height) / backingScale)
        return LoadedImage(image: NSImage(cgImage: cg, size: size),
                           cg: cg,
                           url: url,
                           scale: backingScale,
                           quality: assessQuality(cg))
    }

    static func thumbnailImage(for url: URL, maxPixel: CGFloat) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    static func rotateCGImage(_ cg: CGImage, clockwise: Bool) -> CGImage? {
        let width = cg.width
        let height = cg.height
        guard let ctx = CGContext(
            data: nil, width: height, height: width,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.translateBy(x: CGFloat(height) / 2, y: CGFloat(width) / 2)
        ctx.rotate(by: (clockwise ? -1.0 : 1.0) * CGFloat.pi / 2)
        ctx.draw(cg, in: CGRect(x: -CGFloat(width) / 2, y: -CGFloat(height) / 2,
                                width: CGFloat(width), height: CGFloat(height)))
        return ctx.makeImage()
    }

    static func fileSizeText(_ url: URL) -> String {
        guard let bytes = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return "" }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }

    static func metadataLines(for url: URL, pixelSize: CGSize) -> [String] {
        var lines: [String] = []
        lines.append("\(Int(pixelSize.width)) × \(Int(pixelSize.height)) 像素")
        let size = fileSizeText(url)
        if !size.isEmpty { lines.append("文件 \(size) · \(url.pathExtension.uppercased())") }

        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return lines }

        if let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            var camera = ""
            if let make = tiff[kCGImagePropertyTIFFMake] as? String { camera = make }
            if let model = tiff[kCGImagePropertyTIFFModel] as? String { camera += " " + model }
            let trimmed = camera.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { lines.append("机身 " + trimmed) }
        }
        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            var shooting: [String] = []
            if let exposure = exif[kCGImagePropertyExifExposureTime] as? Double {
                shooting.append(exposure < 1 ? "1/\(Int(round(1 / exposure)))s"
                                             : String(format: "%.1fs", exposure))
            }
            if let fnum = exif[kCGImagePropertyExifFNumber] as? Double {
                shooting.append("f/" + String(format: "%.1f", fnum))
            }
            if let iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first {
                shooting.append("ISO \(iso)")
            }
            if let focal = exif[kCGImagePropertyExifFocalLength] as? Double {
                shooting.append(String(format: "%.0fmm", focal))
            }
            if !shooting.isEmpty { lines.append(shooting.joined(separator: " · ")) }
            if let date = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
                lines.append(date)
            }
        }
        if let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate {
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyy-MM-dd HH:mm"
            lines.append("修改于 " + fmt.string(from: modified))
        }
        lines.append("路径 " + (url.path as NSString).abbreviatingWithTildeInPath)
        return lines
    }
}

// MARK: - 加载结果与画质评分

struct LoadedImage {
    let image: NSImage
    let cg: CGImage
    let url: URL
    let scale: CGFloat
    let quality: QualityReport

    var byteCost: Int { cg.width * cg.height * 4 }
}

struct QualityReport {
    struct Item {
        let name: String
        let score: Double
    }
    let score: Double
    let items: [Item]

    /// 信息面板里的两行摘要
    var lines: [String] {
        let total = String(format: "画质评分 %.1f / 10（按规则计算）", score)
        let parts = items.map { "\($0.name) \(String(format: "%.1f", $0.score))" }
        return [total, "  " + parts.joined(separator: " · ")]
    }
}

enum SaveFormat {
    case jpeg
    case png

    var uttype: String { self == .jpeg ? "public.jpeg" : "public.png" }
    var fileExtension: String { self == .jpeg ? "jpg" : "png" }
}

extension PhotoCore {
    /// 把图片另存为 JPEG / PNG；返回是否写成功
    @discardableResult
    static func save(_ cg: CGImage, to url: URL, format: SaveFormat, quality: CGFloat = 0.92) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, format.uttype as CFString, 1, nil) else { return false }
        var properties: [CFString: Any] = [:]
        if format == .jpeg {
            properties[kCGImageDestinationLossyCompressionQuality] = quality
        }
        CGImageDestinationAddImage(destination, cg, properties as CFDictionary)
        return CGImageDestinationFinalize(destination)
    }

    /// 规则型画质评分：分辨率 / 锐度 / 曝光 / 对比 / 色彩，全部由像素统计得出
    static func assessQuality(_ cg: CGImage) -> QualityReport {
        let minSide = min(cg.width, cg.height)
        let resolutionScore = min(10.0, Double(minSide) / 1600.0 * 10.0)

        var contrastScore = 5.0
        var exposureScore = 5.0
        var sharpnessScore = 5.0
        var colorScore = 5.0

        if let stats = pixelStatistics(cg) {
            let std = stats.std
            // 夜景图整体偏暗是正常表现，用「高光溢出 / 暗部死黑」而不是平均亮度来判曝光；
            // 高光侧封顶 4 分：白底产品图、文档扫描、雪景的大面积高光不该把曝光直接判成 0
            exposureScore = max(0, min(10,
                10 - min(4.0, max(0, stats.clippedHigh - 0.02) * 40)
                   - max(0, stats.clippedLow - 0.08) * 40))
            contrastScore = max(0, min(10, 10 - abs(std - 50) / 6))
            sharpnessScore = max(0, min(10, stats.laplacianVariance / 1000 * 10))
            colorScore = max(0, min(10, 10 - abs(stats.saturation - 0.30) / 0.08))
        }

        let total = 0.30 * sharpnessScore + 0.20 * exposureScore + 0.20 * contrastScore
            + 0.18 * resolutionScore + 0.12 * colorScore
        let items: [QualityReport.Item] = [
            .init(name: "分辨率", score: resolutionScore),
            .init(name: "锐度", score: sharpnessScore),
            .init(name: "曝光", score: exposureScore),
            .init(name: "对比", score: contrastScore),
            .init(name: "色彩", score: colorScore)
        ]
        return QualityReport(score: total, items: items)
    }

    private struct PixelStats {
        let std: Double
        let clippedHigh: Double
        let clippedLow: Double
        let laplacianVariance: Double
        let saturation: Double
    }

    /// 缩到最长边 320px 后统计亮度/对比/锐度/饱和度，避免在大图上做全量计算
    private static func pixelStatistics(_ cg: CGImage) -> PixelStats? {
        let maxSide = 320.0
        let ratio = min(1.0, maxSide / Double(max(cg.width, cg.height)))
        let width = max(16, Int(Double(cg.width) * ratio))
        let height = max(16, Int(Double(cg.height) * ratio))
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let buffer = ctx.data else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = buffer.assumingMemoryBound(to: UInt8.self)

        var luminance = [Double](repeating: 0, count: width * height)
        var visible = [Bool](repeating: false, count: width * height)
        var visibleCount = 0
        var saturationSum = 0.0
        var clipped = 0
        var crushed = 0
        for y in 0..<height {
            for x in 0..<width {
                let offset = ((y * width) + x) * 4
                // 透明像素不参与任何统计：去背人像、图标的透明区不是「死黑」
                if pixels[offset + 3] < 26 { continue }
                let r = Double(pixels[offset])
                let g = Double(pixels[offset + 1])
                let b = Double(pixels[offset + 2])
                let luma = 0.299 * r + 0.587 * g + 0.114 * b
                let index = y * width + x
                luminance[index] = luma
                visible[index] = true
                visibleCount += 1
                let maxChannel = max(r, g, b)
                let minChannel = min(r, g, b)
                if maxChannel > 10 { saturationSum += (maxChannel - minChannel) / maxChannel }
                if luma > 250 { clipped += 1 }
                if luma < 8 { crushed += 1 }
            }
        }
        guard visibleCount > 0 else { return nil }
        let count = Double(visibleCount)

        var lumaSum = 0.0
        for index in 0..<luminance.count where visible[index] { lumaSum += luminance[index] }
        let mean = lumaSum / count
        var variance = 0.0
        for index in 0..<luminance.count where visible[index] {
            variance += (luminance[index] - mean) * (luminance[index] - mean)
        }
        variance /= count

        var laplacianSum = 0.0
        var laplacianSquareSum = 0.0
        var laplacianCount = 0.0
        if width > 2, height > 2 {
            for y in 1..<(height - 1) {
                for x in 1..<(width - 1) {
                    let index = y * width + x
                    // 只有中心与四邻都不透明时才参与锐度统计，避免透明边界被当成边缘
                    guard visible[index], visible[index - 1], visible[index + 1],
                          visible[index - width], visible[index + width] else { continue }
                    let value = 4 * luminance[index]
                        - luminance[index - 1] - luminance[index + 1]
                        - luminance[index - width] - luminance[index + width]
                    laplacianSum += value
                    laplacianSquareSum += value * value
                    laplacianCount += 1
                }
            }
        }
        let laplacianMean = laplacianCount > 0 ? laplacianSum / laplacianCount : 0
        let laplacianVariance = laplacianCount > 0
            ? laplacianSquareSum / laplacianCount - laplacianMean * laplacianMean : 0

        return PixelStats(std: sqrt(max(0, variance)),
                          clippedHigh: Double(clipped) / count,
                          clippedLow: Double(crushed) / count,
                          laplacianVariance: laplacianVariance,
                          saturation: saturationSum / count)
    }
}

// MARK: - 视图变换（缩放 / 平移的纯数学模型，可单测）

struct ViewTransform {
    static let minScale: CGFloat = 0.02
    static let maxScale: CGFloat = 20
    /// 适配窗口时四周留白
    static let fitPadding: CGFloat = 6

    var viewSize: CGSize = .zero
    var imageSize: CGSize = .zero
    private(set) var scale: CGFloat = 1
    private(set) var offset: CGPoint = .zero

    init(viewSize: CGSize = .zero, imageSize: CGSize = .zero) {
        self.viewSize = viewSize
        self.imageSize = imageSize
    }

    /// 适合窗口的缩放比：小图也放大铺满可用区域，窗口变大时图片跟着变大（与系统预览一致）
    var fitScale: CGFloat {
        guard imageSize.width > 0, imageSize.height > 0,
              viewSize.width > 2, viewSize.height > 2 else { return 1 }
        let available = CGSize(width: max(1, viewSize.width - Self.fitPadding * 2),
                               height: max(1, viewSize.height - Self.fitPadding * 2))
        let scale = min(available.width / imageSize.width, available.height / imageSize.height)
        return min(max(Self.minScale, scale), Self.maxScale)
    }

    mutating func fit() {
        scale = fitScale
        offset = .zero
    }

    /// 铺满窗口的缩放比：取较大边，铺满画布，超出部分由画布裁切；允许放大
    var fillScale: CGFloat {
        guard imageSize.width > 0, imageSize.height > 0,
              viewSize.width > 2, viewSize.height > 2 else { return 1 }
        let scale = max(viewSize.width / imageSize.width,
                        viewSize.height / imageSize.height)
        return min(max(Self.minScale, scale), Self.maxScale)
    }

    mutating func fill() {
        scale = fillScale
        offset = .zero
        clamp()
    }

    mutating func setScale(_ newScale: CGFloat, resetOffset: Bool) {
        scale = min(max(newScale, Self.minScale), Self.maxScale)
        if resetOffset { offset = .zero }
        clamp()
    }

    /// 以视图中某个点为中心缩放：缩放前后该点下方的图像位置保持不动
    mutating func zoom(to newScale: CGFloat, anchor: CGPoint) {
        let target = min(max(newScale, Self.minScale), Self.maxScale)
        guard target != scale, scale > 0 else { return }
        let rel = CGPoint(x: anchor.x - viewSize.width / 2, y: anchor.y - viewSize.height / 2)
        let imagePoint = CGPoint(x: (rel.x - offset.x) / scale, y: (rel.y - offset.y) / scale)
        scale = target
        offset = CGPoint(x: rel.x - imagePoint.x * scale, y: rel.y - imagePoint.y * scale)
        clamp()
    }

    mutating func zoom(by factor: CGFloat, anchor: CGPoint) {
        zoom(to: scale * factor, anchor: anchor)
    }

    /// 拖动平移：位移累加，而不是每次从起点重置
    mutating func pan(dx: CGFloat, dy: CGFloat) {
        offset.x += dx
        offset.y += dy
        clamp()
    }

    mutating func clamp() {
        guard imageSize.width > 0, imageSize.height > 0 else { offset = .zero; return }
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        let limitX = max(0, (width - viewSize.width) / 2)
        let limitY = max(0, (height - viewSize.height) / 2)
        offset.x = min(max(offset.x, -limitX), limitX)
        offset.y = min(max(offset.y, -limitY), limitY)
    }

    /// 图像尺寸变化（旋转）后的视口策略：原本是适配显示就按新尺寸重新适配，否则只做边界夹取
    mutating func afterImageSizeChange(wasFitted: Bool, fillMode: Bool = false) {
        if wasFitted {
            if fillMode { fill() } else { fit() }
        } else {
            clamp()
        }
    }

    /// 图像在视图坐标系中的绘制矩形
    var imageRect: CGRect {
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        return CGRect(x: viewSize.width / 2 - width / 2 + offset.x,
                      y: viewSize.height / 2 - height / 2 + offset.y,
                      width: width, height: height)
    }
}

// MARK: - 搜索条目（与 FilmstripEntry 同构但定义在 Core 方便纯函数测试）

/// 搜索 / 分组后仍保留「原 urls 的位置」这个语义，避免改完 urls 把索引体系打乱。
enum PhotoLensSearchEntry: Equatable {
    case header(path: String, title: String, count: Int, collapsed: Bool)
    case photo(Int)
}

// MARK: - 异步世代身份（纯 Foundation，无 AppKit 依赖，可单测）

/// 单调递增的世代计数器。图库切换、列表删除等「代际变化」时 bump，
/// 异步回调完成后用 isCurrent(_:) 判断回调是否仍属于当前一代。
/// 用 &+ 回绕：单次应用会话不可能达到 2^64，回绕只保证极端情况下不崩。
struct GenerationCounter {
    private(set) var current: UInt64 = 0

    @discardableResult
    mutating func bump() -> UInt64 {
        current &+= 1
        return current
    }

    func isCurrent(_ generation: UInt64) -> Bool {
        generation == current
    }
}

/// 以 Hashable key（通常是文件 URL）隔离的世代表。
/// 缩略图缓存用它让 invalidate/reset 之前发出的后台任务在完成时自我作废。
/// 线程同步（NSLock）由调用方持有；本类型只承载纯数据语义，便于确定性单测。
struct KeyedGenerations<Key: Hashable> {
    private var table: [Key: UInt64] = [:]

    /// 取当前世代作为异步任务的回调 token；首次访问时登记 key，
    /// 保证随后的 bumpAll()（reset）能作废所有已发出的 token。
    mutating func generation(_ key: Key) -> UInt64 {
        if let g = table[key] { return g }
        table[key] = 0
        return 0
    }

    @discardableResult
    mutating func bump(_ key: Key) -> UInt64 {
        let next = table[key, default: 0] &+ 1
        table[key] = next
        return next
    }

    func isCurrent(_ key: Key, generation: UInt64) -> Bool {
        table[key, default: 0] == generation
    }

    /// 全量清空场景（reset / 切换图库）：让所有已存在 key 的旧任务失效
    mutating func bumpAll() {
        for key in table.keys {
            table[key] = table[key, default: 0] &+ 1
        }
    }
}

/// 一条已移入废纸篓、可撤销还原的删除记录。
/// galleryID 标记它产生于哪个图库会话，切换图库后不允许跨会话撤销（1.8.6 S3）。
struct TrashRecord: Equatable {
    let original: URL
    let trash: URL
    let index: Int
    let galleryID: UUID
}

/// 删除撤销栈：同一图库内支持多步 LIFO。
/// 撤销移动失败时调用方不得移除记录，记录保留即可在冲突解除后原地重试。
struct TrashStack {
    private(set) var records: [TrashRecord] = []

    mutating func append(_ record: TrashRecord) { records.append(record) }
    mutating func removeAll() { records.removeAll() }
    mutating func remove(at position: Int) { records.remove(at: position) }
    func record(at position: Int) -> TrashRecord { records[position] }

    /// 指定图库会话内最新一条记录的位置；其他图库遗留的记录对该会话不可见
    func latestPosition(in galleryID: UUID) -> Int? {
        records.lastIndex { $0.galleryID == galleryID }
    }
}

// MARK: - 1.8.7 审查缺陷回归（N4 / N7）

/// N4：默认看图工具设置结果的唯一判定口径——以系统读回的实际 handler 集合为准，
/// 按候选类型的原始顺序返回「未生效」的类型 id。
/// 不能用 setDefaultApplication 抛出的错误列表判定：系统可能静默拒绝
/// （不 throw，但读回的 handler 仍不是本应用），此时错误列表为空却确有未生效项，
/// 弹窗会出现失败标题搭配「未生效：无」的自相矛盾。
func missingDefaultTypeIDs(allIDs: [String], appliedIDs: Set<String>) -> [String] {
    allIDs.filter { !appliedIDs.contains($0) }
}

/// N7：列表增删后对比栏选中项的归位决策。
/// - 对比的是列表内图片（oldIndex >= 0）：优先按 previousURL 在新列表中找回同一文件，
///   其他图片增删导致索引位移时，对比对象保持不漂移；
/// - 原对比图已不在列表（通常它自己刚被删）：把 oldIndex 夹取到合法范围，落到邻近图片；
/// - 列表被删空：返回 -1；
/// - 对比的是从访达拖入的列表外图片（oldIndex < 0）：返回 nil，
///   调用方保持外部对比画面与下拉的无选中状态，不被列表增删清掉。
func compareIndexAfterMutation(oldIndex: Int, previousURL: URL?, updatedURLs: [URL]) -> Int? {
    guard oldIndex >= 0 else { return nil }
    if let previousURL {
        let target = previousURL.standardizedFileURL
        if let found = updatedURLs.firstIndex(where: { $0.standardizedFileURL == target }) {
            return found
        }
    }
    guard !updatedURLs.isEmpty else { return -1 }
    return min(max(oldIndex, 0), updatedURLs.count - 1)
}
