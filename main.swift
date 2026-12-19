import Cocoa
import UniformTypeIdentifiers

// MARK: - 已解码图片缓存（供邻图预取复用）

final class ImageCache {
    private final class Box {
        let value: LoadedImage
        init(_ value: LoadedImage) { self.value = value }
    }

    private let cache = NSCache<NSString, Box>()

    init() {
        cache.countLimit = 3
        cache.totalCostLimit = 240 * 1024 * 1024
    }

    private func key(_ url: URL, _ scale: CGFloat) -> NSString {
        // path + scale 不够：同路径文件被外部覆写后缓存仍是旧图
        let attrs = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let mtime = Int64((attrs?.contentModificationDate?.timeIntervalSince1970 ?? 0) * 1000)
        let size = attrs?.fileSize ?? 0
        return "\(url.path)|\(Int(scale * 100))|\(mtime)|\(size)" as NSString
    }

    func image(for url: URL, scale: CGFloat) -> LoadedImage? {
        cache.object(forKey: key(url, scale))?.value
    }

    func store(_ loaded: LoadedImage) {
        cache.setObject(Box(loaded), forKey: key(loaded.url, loaded.scale), cost: loaded.byteCost)
    }
}

// MARK: - 缩略图缓存（异步生成 + 有上限，避免大目录吃内存）

final class ThumbnailStore {
    private let cache = NSCache<NSURL, NSImage>()
    /// 同一个 URL 可能被预取和绘制同时请求：把等待中的回调攒起来，完成后一起通知，
    /// 否则后到的请求会拿不到回调，缩略图生成完了也没人重绘
    private var pending: [URL: [() -> Void]] = [:]
    private var failed = Set<URL>()
    /// 每个 URL 的世代：invalidate 时递增，后台任务完成后校验，防止旧任务写回 invalidate 后的缓存。
    /// 纯数据语义在 Core.KeyedGenerations，竞态时序由 Tests 第 9.2 组锁定。
    private var generations = KeyedGenerations<URL>()
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.photolens.thumbnails",
                                      qos: .utility,
                                      attributes: .concurrent)

    init() {
        // 缩略图只是列表预览：120pt 宽的卡片用 220px 已足够，超出即淘汰
        cache.countLimit = 300
        cache.totalCostLimit = 48 * 1024 * 1024
    }

    /// 文件恢复/覆写后调用，让缓存和 failed 标记失效，下次重新生成
    func invalidate(url: URL) {
        lock.lock()
        generations.bump(url)
        failed.remove(url)
        let waiters = pending.removeValue(forKey: url) ?? []
        lock.unlock()
        cache.removeObject(forKey: url as NSURL)
        // 等待者可能包括已取消的，但空回调安全
        DispatchQueue.main.async { waiters.forEach { $0() } }
    }

    /// 切换图库时清空所有状态
    func reset() {
        lock.lock()
        generations.bumpAll()
        failed.removeAll()
        let waiters = pending.values.flatMap { $0 }
        pending.removeAll()
        lock.unlock()
        cache.removeAllObjects()
        DispatchQueue.main.async { waiters.forEach { $0() } }
    }

    /// 命中则同步返回；未命中返回 nil，并在后台生成完成后回调
    @discardableResult
    func image(for url: URL, onReady: @escaping () -> Void) -> NSImage? {
        let key = url as NSURL
        if let hit = cache.object(forKey: key) { return hit }

        lock.lock()
        if failed.contains(url) {
            lock.unlock()
            return nil
        }
        if pending[url] != nil {
            pending[url]?.append(onReady)
            lock.unlock()
            return nil
        }
        pending[url] = [onReady]
        let generation = generations.generation(url)
        lock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            let thumb = PhotoCore.thumbnailImage(for: url, maxPixel: 220)
            self.lock.lock()
            // invalidate/reset 已递增过世代：旧结果丢弃，waiters 交给 invalidate 已通知过
            guard self.generations.isCurrent(url, generation: generation) else {
                let staleWaiters = self.pending.removeValue(forKey: url) ?? []
                self.lock.unlock()
                DispatchQueue.main.async { staleWaiters.forEach { $0() } }
                return
            }
            if let thumb {
                self.cache.setObject(thumb, forKey: key,
                                     cost: Int(thumb.size.width * thumb.size.height) * 4)
            } else {
                self.failed.insert(url)
            }
            let waiters = self.pending.removeValue(forKey: url) ?? []
            self.lock.unlock()
            DispatchQueue.main.async { waiters.forEach { $0() } }
        }
        return nil
    }

    /// 预先在后台生成前若干张，滚动时不必等
    func prefetch(_ urls: ArraySlice<URL>) {
        for url in urls { image(for: url, onReady: {}) }
    }
}

// MARK: - 玻璃箭头

final class GlassArrowButton: NSVisualEffectView {
    var onTap: (() -> Void)?
    var isActive = true { didSet { isHidden = !isActive } }

    private let iconView = NSImageView()
    private var trackingAreaRef: NSTrackingArea?

    init(symbolName: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 36, height: 36))
        material = .hudWindow
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 18
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor(calibratedWhite: 0.05, alpha: 0.34).cgColor
        layer?.borderWidth = 1
        layer?.borderColor = NSColor(calibratedWhite: 1, alpha: 0.16).cgColor

        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        iconView.contentTintColor = NSColor(calibratedWhite: 0.96, alpha: 0.92)
        iconView.imageScaling = .scaleProportionallyDown
        iconView.frame = bounds.insetBy(dx: 10, dy: 10)
        iconView.autoresizingMask = [.width, .height]
        addSubview(iconView)
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef { removeTrackingArea(trackingAreaRef) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseEnteredAndExited, .activeInKeyWindow],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = NSColor(calibratedWhite: 0.05, alpha: 0.52).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = NSColor(calibratedWhite: 0.05, alpha: 0.34).cgColor
    }

    // 吃掉按下事件，避免落到画布上触发拖拽
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onTap?()
    }
}

#if DEBUG
// MARK: - 拖拽诊断日志

/// 无法在本机合成鼠标事件时，靠它取证：用户拖一次，日志里能看到会话是否启动、
/// 系统问的掩码上下文、结束时的 operation（`[]` 通常是目标拒收）
enum DragLog {
    private static let url = URL(fileURLWithPath: "/tmp/photolens-drag.log")

    static func write(_ message: String) {
        let line = "\(Date()) \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    static func reset() {
        try? "".write(to: url, atomically: true, encoding: .utf8)
    }
}

// MARK: - 拖拽内容自检（--dump-drag <图片路径>）

/// 不依赖鼠标：把「将要写进剪贴板的内容」真实写一遍再读回，证明 Finder 看到的是什么。
/// 用法：/Applications/PhotoLens.app/Contents/MacOS/PhotoLens --dump-drag /path/to/a.jpg
enum DragDump {
    static func run(path: String) {
        let url = URL(fileURLWithPath: path)
        print("dump-drag 文件：\(url.path)")
        print("文件存在：\(FileManager.default.fileExists(atPath: url.path))")

        let mask = FilmstripView.outsideOperationMask
        let bits = [("copy", NSDragOperation.copy), ("link", .link), ("generic", .generic),
                    ("private", .private), ("move", .move), ("delete", .delete)]
            .filter { mask.contains($0.1) }.map { $0.0 }.joined(separator: "|")
        print("应用外掩码：rawValue=\(mask.rawValue) 位=\(bits)")
        print("废纸篓协商：掩码必须含 delete —— 系统把 .delete 回传给我们，由本应用执行回收")

        dump(名称: "A. NSURL 直写", writers: [url as NSURL], expected: url)
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        item.setString(url.lastPathComponent, forType: NSPasteboard.PasteboardType("public.url-name"))
        dump(名称: "B. 当前实现（public.file-url 字符串）", writers: [item], expected: url)
    }

    private static func dump(名称: String, writers: [NSPasteboardWriting], expected: URL) {
        let board = NSPasteboard.withUniqueName()
        board.clearContents()
        let ok = board.writeObjects(writers)
        let types = board.types ?? []
        print("\n--- \(名称) 写入成功=\(ok) 类型数=\(types.count) 含 public.file-url=\(types.contains(.fileURL))")
        for type in types {
            let value = board.string(forType: type) ?? "<二进制/非字符串>"
            print("    \(type.rawValue) = \(value)")
        }
        let back = board.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] ?? []
        print("    读回 NSURL（\(back.count) 个）：\(back.map { $0.path })")
        print("    目标侧可用性：\(back.first?.path == expected.path ? "按文件可识别" : "不可识别")")
        board.releaseGlobally()
    }
}
#endif

// MARK: - 列表 / 主图之间的拖拽分隔条

final class StripDivider: NSView {
    var onDrag: ((CGFloat) -> Void)?
    var onEnd: (() -> Void)?
    private var lastX: CGFloat = 0

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func mouseDown(with event: NSEvent) {
        lastX = event.locationInWindow.x
    }

    override func mouseDragged(with event: NSEvent) {
        let dx = event.locationInWindow.x - lastX
        guard dx != 0 else { return }
        lastX = event.locationInWindow.x
        onDrag?(dx)
    }

    override func mouseUp(with event: NSEvent) {
        onEnd?()
    }
}

// MARK: - 左侧胶片栏

protocol FilmstripDelegate: AnyObject {
    func filmstrip(_ strip: FilmstripView, didSelect index: Int)
    func filmstrip(_ strip: FilmstripView, didToggleGroup path: String)
    func filmstrip(_ strip: FilmstripView, didRequestTrash index: Int)
    /// 拖拽结束：`operation` 是目标最终协商出的操作。废纸篓只把 `.delete` 回传，
    /// 真正的回收要由源应用执行；`.move` 由目标自己搬文件
    func filmstrip(_ strip: FilmstripView, didFinishDragging url: URL, operation: NSDragOperation)
}

/// 列表行：要么是分组标题，要么是一张图片（值为扁平 urls 的索引）
enum FilmstripEntry {
    case header(path: String, title: String, count: Int, collapsed: Bool)
    case photo(Int)
}

final class FilmstripView: NSView, NSDraggingSource {
    weak var delegate: FilmstripDelegate?
    var urls: [URL] = [] {
        didSet {
            store.prefetch(urls.prefix(24))
            relayout()
        }
    }
    /// 分组模式下的行模型；nil 表示扁平列表，行为与早期版本完全一致
    var entries: [FilmstripEntry]? {
        didSet { relayout() }
    }
    var selectedIndex: Int = -1 { didSet { needsDisplay = true } }

    private let store = ThumbnailStore()
    private let inset: CGFloat = 10

    func invalidateThumbnail(url: URL) { store.invalidate(url: url) }
    func resetStore() { store.reset() }
    private let itemHeight: CGFloat = 92
    private let headerHeight: CGFloat = 24
    private let spacing: CGFloat = 10
    /// 按下时只记位置，拖动超过阈值才开始拖并取消选中
    private var pressIndex = -1
    private var pressHeader: String?
    private var pressPoint: NSPoint = .zero
    private let dragThreshold: CGFloat = 4
    private var draggingSession: NSDraggingSession?
    /// 正在拖出的文件，拖拽结束后用于校验它是否还在原路径
    private var draggingURL: URL?
    /// 本次拖拽是否已经记过「拖出窗口」，避免每次移动都写日志
    private var loggedOutside = false
    /// 右键点中的行（扁平索引），菜单动作靠它定位
    private var contextIndex = -1
    private var rows: [FilmstripEntry] = []
    private var rowOffsets: [CGFloat] = []
    private var contentHeight: CGFloat = 0

    override var isFlipped: Bool { true }

    /// 重排行布局：分组开启时按 entries，否则全部图片平铺
    private func relayout() {
        rows = entries ?? urls.indices.map { .photo($0) }
        rowOffsets = []
        var y = inset
        for row in rows {
            rowOffsets.append(y)
            y += rowHeight(row) + spacing
        }
        contentHeight = rows.isEmpty ? 0 : y - spacing + inset
        needsDisplay = true
    }

    private func rowHeight(_ row: FilmstripEntry) -> CGFloat {
        switch row {
        case .header: return headerHeight
        case .photo: return itemHeight
        }
    }

    func requiredHeight() -> CGFloat { contentHeight }

    private func rowRect(at row: Int) -> NSRect {
        NSRect(x: inset, y: rowOffsets[row], width: bounds.width - inset * 2,
               height: rowHeight(rows[row]))
    }

    private func rowIndex(at point: NSPoint) -> Int? {
        for (index, top) in rowOffsets.enumerated()
        where point.y >= top && point.y < top + rowHeight(rows[index]) {
            return index
        }
        return nil
    }

    /// 扁平索引对应的可见行矩形；所在组被折叠时返回 .zero
    private func photoRect(flatIndex: Int) -> NSRect {
        guard let row = rows.firstIndex(where: {
            if case .photo(let index) = $0 { return index == flatIndex }
            return false
        }) else { return .zero }
        return rowRect(at: row)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedWhite: 0.075, alpha: 1).setFill()
        dirtyRect.fill()

        for (row, entry) in rows.enumerated() {
            let rect = rowRect(at: row)
            guard rect.intersects(dirtyRect) else { continue }
            switch entry {
            case .header(_, let title, let count, let collapsed):
                drawHeader(rect, title: title, count: count, collapsed: collapsed)
            case .photo(let flatIndex):
                drawPhoto(rect, flatIndex: flatIndex)
            }
        }
    }

    /// 组标题：折叠三角 + 「文件夹名 · 数量」，底部一条细分隔线
    /// 字号策略：比工具栏按钮（13pt）小一号 → 12pt，三角指示符适配 10pt
    private func drawHeader(_ rect: NSRect, title: String, count: Int, collapsed: Bool) {
        let dim = NSColor(calibratedWhite: 0.58, alpha: 1)
        let triangle = collapsed ? "▸" : "▾"
        (triangle as NSString).draw(
            at: NSPoint(x: rect.minX + 4, y: rect.minY + 5),
            withAttributes: [.font: NSFont.systemFont(ofSize: 10, weight: .bold),
                             .foregroundColor: dim])

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        let text = "\(title) · \(count)"
        (text as NSString).draw(
            with: NSRect(x: rect.minX + 18, y: rect.minY + 4,
                         width: rect.width - 22, height: rect.height - 6),
            options: [.usesLineFragmentOrigin],
            attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium),
                         .foregroundColor: dim,
                         .paragraphStyle: paragraph],
            context: nil)

        NSColor(calibratedWhite: 1, alpha: 0.08).setFill()
        NSRect(x: rect.minX + 2, y: rect.maxY - 0.5, width: rect.width - 4, height: 1).fill()
    }

    private func drawPhoto(_ rect: NSRect, flatIndex: Int) {
        guard urls.indices.contains(flatIndex) else { return }

        let isSelected = flatIndex == selectedIndex
        let card = rect.insetBy(dx: 0, dy: 0.5)
        let path = NSBezierPath(roundedRect: card, xRadius: 8, yRadius: 8)
        (isSelected ? NSColor(calibratedRed: 0.31, green: 0.55, blue: 0.98, alpha: 0.20)
                    : NSColor(calibratedWhite: 0.13, alpha: 1)).setFill()
        path.fill()

        let thumb = store.image(for: urls[flatIndex]) { [weak self] in
            self?.needsDisplay = true
        }
        if let thumb {
            let box = card.insetBy(dx: 4, dy: 4)
            let target = aspectFit(of: thumb.size, in: box)
            thumb.draw(in: target, from: .zero, operation: .sourceOver,
                       fraction: 1, respectFlipped: true, hints: [
                        .interpolation: NSImageInterpolation.high.rawValue
                       ])
        }

        if isSelected {
            NSColor(calibratedRed: 0.36, green: 0.60, blue: 1.0, alpha: 1).setStroke()
            let border = NSBezierPath(roundedRect: card.insetBy(dx: 2, dy: 2.5),
                                      xRadius: 7, yRadius: 7)
            border.lineWidth = 2
            border.stroke()
        }
    }

    private func aspectFit(of size: NSSize, in box: NSRect) -> NSRect {
        guard size.width > 0, size.height > 0 else { return box }
        let ratio = min(box.width / size.width, box.height / size.height)
        let width = size.width * ratio
        let height = size.height * ratio
        return NSRect(x: box.midX - width / 2, y: box.midY - height / 2,
                      width: width, height: height)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        pressIndex = -1
        pressHeader = nil
        guard let row = rowIndex(at: point) else { return }
        switch rows[row] {
        case .header(let path, _, _, _):
            // 组头只参与点击折叠，不进入拖拽、不触发选中
            pressHeader = path
        case .photo(let flatIndex):
            // 只记录按下位置，不立刻触发选中，给拖拽留下尝试空间
            pressIndex = flatIndex
        }
        pressPoint = point
        #if DEBUG
        DragLog.write("mouseDown pressIndex=\(pressIndex) rows=\(rows.count)")
        #endif
    }

    override func mouseDragged(with event: NSEvent) {
        guard pressIndex >= 0, draggingSession == nil,
              urls.indices.contains(pressIndex) else { return }
        let point = convert(event.locationInWindow, from: nil)
        let dx = point.x - pressPoint.x, dy = point.y - pressPoint.y
        let distance = hypot(dx, dy)
        guard distance > dragThreshold else { return }

        // 位移超过阈值：进入拖拽，且不触发选中
        let url = urls[pressIndex]
        #if DEBUG
        DragLog.write("mouseDragged 进入拖拽 url=\(url.lastPathComponent) 距离=\(Int(distance))")
        #endif
        let draggingImage = store.image(for: url, onReady: { [weak self] in
            self?.needsDisplay = true
        }) ?? placeholderDragImage()
        // 显式写 public.file-url 字符串（NSURL 写法会附带文本类型，Finder 侧可能按文本处理）
        let boardItem = NSPasteboardItem()
        boardItem.setString(url.absoluteString, forType: .fileURL)
        boardItem.setString(url.lastPathComponent,
                            forType: NSPasteboard.PasteboardType("public.url-name"))
        let item = NSDraggingItem(pasteboardWriter: boardItem)
        let frame = photoRect(flatIndex: pressIndex)
        item.setDraggingFrame(frame, contents: draggingImage)
        #if DEBUG
        DragLog.write("拖拽载荷 url=\(url.absoluteString) 帧=\(frame) 缩略图=\(draggingImage.size)")
        #endif
        let session = beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        draggingSession = session
        draggingURL = url
        loggedOutside = false
    }

    /// 会话确实建立（能到这里就证明拖拽启动了，而不是被点击/滚动手势吃掉）
    func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
        #if DEBUG
        DragLog.write("willBeginAt 屏幕点=\(screenPoint) 项数=\(session.draggingPasteboard.pasteboardItems?.count ?? 0)")
        #endif
    }

    /// 鼠标移动中记一行：只记第一次拖出窗口，用来区分「拖到废纸篓」与「没拖」
    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        guard !loggedOutside, let window, !window.frame.contains(screenPoint) else { return }
        loggedOutside = true
        #if DEBUG
        DragLog.write("movedTo 已拖出窗口 屏幕点=\(screenPoint)")
        #endif
    }

    override func mouseUp(with event: NSEvent) {
        if draggingSession == nil {
            if let header = pressHeader {
                // 点在组头上：折叠/展开该组，不触发选中
                let point = convert(event.locationInWindow, from: nil)
                if let row = rowIndex(at: point),
                   case .header(let path, _, _, _) = rows[row], path == header {
                    delegate?.filmstrip(self, didToggleGroup: header)
                }
            } else if pressIndex >= 0, urls.indices.contains(pressIndex) {
                // 没有进入拖拽会话，且按下了有效的条目：算点击
                delegate?.filmstrip(self, didSelect: pressIndex)
            }
        }
        pressIndex = -1
        pressHeader = nil
        draggingSession = nil
    }

    /// 拖拽结束（系统调用，不管成功还是取消），清理会话状态
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                         operation: NSDragOperation) {
        draggingSession = nil
        // 拖拽已经发生过，后续即使收到 mouseUp 也不能再算点击
        pressIndex = -1
        pressHeader = nil
        #if DEBUG
        DragLog.write("endedAt operation=\(operation.rawValue)"
            + " 含 move=\(operation.contains(.move)) 含 delete=\(operation.contains(.delete))"
            + " 文件是否还在=\(draggingURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)")
        #endif
        if let url = draggingURL {
            draggingURL = nil
            delegate?.filmstrip(self, didFinishDragging: url, operation: operation)
        }
    }

    /// 缩略图还没生成时也要能拖，否则首次拖出会静默失败
    private func placeholderDragImage() -> NSImage {
        let size = NSSize(width: 120, height: 78)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor(calibratedWhite: 0.18, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(origin: .zero, size: size), xRadius: 8, yRadius: 8).fill()
        NSColor(calibratedWhite: 0.55, alpha: 1).setStroke()
        let border = NSBezierPath(roundedRect: NSRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1),
                                  xRadius: 8, yRadius: 8)
        border.lineWidth = 1
        border.stroke()
        image.unlockFocus()
        return image
    }

    /// 右键菜单：只对图片行生效，组头不弹
    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard let row = rowIndex(at: point), case .photo(let flatIndex) = rows[row],
              urls.indices.contains(flatIndex) else { return nil }
        contextIndex = flatIndex
        let menu = NSMenu()
        let item = NSMenuItem(title: "移到废纸篓", action: #selector(trashClicked), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return menu
    }

    @objc private func trashClicked() {
        guard urls.indices.contains(contextIndex) else { return }
        delegate?.filmstrip(self, didRequestTrash: contextIndex)
    }

    func scrollToVisible(index: Int) {
        guard urls.indices.contains(index), let scroll = enclosingScrollView else { return }
        let rect = photoRect(flatIndex: index)
        // 所在组被折叠时 rect 为 .zero，直接跳过，不强行滚动
        guard rect != .zero else { return }
        // 向上多露 28pt：组首图定位时组标题（24pt）也能进入视野
        scroll.contentView.scrollToVisible(rect.insetBy(dx: 0, dy: -28))
    }

    /// 应用外（访达窗口 / 废纸篓）写的是文件 URL：允许移动与 delete，废纸篓才收
    static let outsideOperationMask: NSDragOperation = [.copy, .move, .delete]

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        let mask: NSDragOperation = context == .outsideApplication
            ? FilmstripView.outsideOperationMask : .copy
        #if DEBUG
        DragLog.write("sourceOperationMaskFor context=\(context == .outsideApplication ? "outside" : "inside") mask=\(mask.rawValue)")
        #endif
        return mask
    }
}

// MARK: - 画布

final class CanvasView: NSView {
    var onScaleChange: ((CGFloat) -> Void)?
    var onDropFiles: (([URL]) -> Void)?
    var onKeyEvent: ((NSEvent) -> Bool)?

    private(set) var image: NSImage?
    private(set) var cgImage: CGImage?
    /// 当前像素真正属于哪张图（与 currentURL 解耦：currentURL 可能是"正在加载"的目标，
    /// decodedURL 只有像素确实就绪后才设）
    var decodedURL: URL?
    private(set) var isFitted = true

    private var transform = ViewTransform()
    private var isDragging = false
    private var lastBackingScale: CGFloat = NSScreen.main?.backingScaleFactor ?? 2
    private var loupeActive = false
    private var mouseLocation: NSPoint = .zero
    private var mouseTracking: NSTrackingArea?
    private var dropHighlight = false
    private var message = "把图片或文件夹拖到这里\n或者按 ⌘O 打开"

    var scale: CGFloat { transform.scale }
    var fitScale: CGFloat { transform.fitScale }
    var imageLogicalSize: CGSize? { image?.size }

    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?
    var onBackingScaleChanged: ((CGFloat) -> Void)?
    var currentURL: URL?
    var canGoPrevious = false { didSet { prevArrow.isActive = canGoPrevious } }
    var canGoNext = false { didSet { nextArrow.isActive = canGoNext } }

    private let prevArrow = GlassArrowButton(symbolName: "chevron.left")
    private let nextArrow = GlassArrowButton(symbolName: "chevron.right")

    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // 不注册这一行，系统不会把任何拖拽送到画布，拖放处理代码永远不会被调用
        registerForDraggedTypes([.fileURL])
        prevArrow.isActive = false
        nextArrow.isActive = false
        prevArrow.onTap = { [weak self] in self?.onPrevious?() }
        nextArrow.onTap = { [weak self] in self?.onNext?() }
        addSubview(prevArrow)
        addSubview(nextArrow)
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }

    func present(image newImage: NSImage, cg: CGImage?, decodedURL: URL?) {
        image = newImage
        cgImage = cg
        self.decodedURL = decodedURL
        transform.imageSize = newImage.size
        fitToWindow()
    }

    func replaceImage(_ newImage: NSImage, cg: CGImage?) {
        image = newImage
        cgImage = cg
        transform.imageSize = newImage.size
        // 尺寸变了：原本适配显示就按新尺寸重新适配，放大状态只做边界夹取
        transform.afterImageSizeChange(wasFitted: isFitted, fillMode: fillMode)
        needsDisplay = true
        onScaleChange?(transform.scale)
    }

    func showMessage(_ text: String) {
        image = nil
        cgImage = nil
        decodedURL = nil
        currentURL = nil
        message = text
        canGoPrevious = false
        canGoNext = false
        needsDisplay = true
    }

    func fitToWindow() {
        isFitted = true
        if fillMode { transform.fill() } else { transform.fit() }
        needsDisplay = true
        onScaleChange?(transform.scale)
    }

    /// 适配 / 填满窗口：切换后立即重新排布
    var fillMode = false {
        didSet {
            guard fillMode != oldValue else { return }
            if isFitted { fitToWindow() } else { needsDisplay = true }
        }
    }

    func setActualSize() {
        isFitted = false
        transform.setScale(1, resetOffset: true)
        needsDisplay = true
        onScaleChange?(transform.scale)
    }

    func zoom(by factor: CGFloat, around point: NSPoint? = nil) {
        guard image != nil else { return }
        isFitted = false
        let anchor = point ?? NSPoint(x: bounds.midX, y: bounds.midY)
        transform.zoom(by: factor, anchor: anchor)
        needsDisplay = true
        onScaleChange?(transform.scale)
    }

    // MARK: 绘制

    /// 拖动分隔条时临时降低插值质量：图片跟着连续重排，先保证跟手，松手后再出高清
    var liveResize = false

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(NSColor(calibratedWhite: 0.055, alpha: 1).cgColor)
        ctx.fill(bounds)

        // AppKit 不会把绘制裁剪到视图边界：填满模式下图片矩形大于画布，
        // 不在这里裁剪就会画到底栏和列表栏上
        ctx.saveGState()
        ctx.clip(to: bounds)
        defer { ctx.restoreGState() }

        guard let image else {
            drawMessage()
            return
        }
        let quality: NSImageInterpolation = liveResize
            ? .low
            : (transform.scale >= 1 ? .high : .medium)
        ctx.interpolationQuality = liveResize
            ? .low
            : (transform.scale >= 1 ? .high : .medium)
        image.draw(in: transform.imageRect, from: .zero, operation: .sourceOver, fraction: 1,
                   respectFlipped: true,
                   hints: [.interpolation: quality.rawValue])

        if loupeActive, bounds.contains(mouseLocation) {
            drawLoupe(in: ctx, image: image)
        }

        if dropHighlight {
            NSColor(calibratedRed: 0.36, green: 0.60, blue: 1.0, alpha: 0.95).setStroke()
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 8),
                                    xRadius: 10, yRadius: 10)
            path.lineWidth = 2
            path.stroke()
        }
    }

    /// 按住 Z 时跟随鼠标的圆形放大镜：在指针处再放大 2 倍，便于看手指、鞋跟、眼神等细节
    private func drawLoupe(in ctx: CGContext, image: NSImage) {
        let radius: CGFloat = 88
        let center = mouseLocation
        let circle = CGRect(x: center.x - radius, y: center.y - radius,
                            width: radius * 2, height: radius * 2)
        let zoomScale = min(ViewTransform.maxScale, transform.scale * 2.0)
        guard transform.scale > 0 else { return }

        let imagePoint = CGPoint(
            x: (center.x - bounds.midX - transform.offset.x) / transform.scale,
            y: (center.y - bounds.midY - transform.offset.y) / transform.scale)
        let offsetX = center.x - bounds.midX - imagePoint.x * zoomScale
        let offsetY = center.y - bounds.midY - imagePoint.y * zoomScale
        let width = image.size.width * zoomScale
        let height = image.size.height * zoomScale
        let drawRect = CGRect(x: bounds.midX - width / 2 + offsetX,
                              y: bounds.midY - height / 2 + offsetY,
                              width: width, height: height)

        ctx.saveGState()
        ctx.addEllipse(in: circle)
        ctx.clip()
        ctx.interpolationQuality = .high
        image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1,
                   respectFlipped: true,
                   hints: [.interpolation: NSImageInterpolation.high.rawValue])
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.55).cgColor)
        ctx.setLineWidth(2)
        ctx.strokeEllipse(in: circle.insetBy(dx: 1, dy: 1))
        ctx.setStrokeColor(NSColor(calibratedWhite: 0, alpha: 0.5).cgColor)
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: circle.insetBy(dx: -1, dy: -1))
        ctx.restoreGState()
    }

    private func drawMessage() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineSpacing = 6
        let text = NSAttributedString(string: message, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .regular),
            .foregroundColor: NSColor(calibratedWhite: 0.52, alpha: 1),
            .paragraphStyle: style
        ])
        let size = text.size()
        text.draw(in: NSRect(x: bounds.midX - size.width / 2,
                             y: bounds.midY - size.height / 2,
                             width: size.width, height: size.height))
    }

    // MARK: 交互

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    override func layout() {
        super.layout()
        transform.viewSize = bounds.size
        if isFitted {
            if fillMode { transform.fill() } else { transform.fit() }
        } else {
            transform.clamp()
        }
        onScaleChange?(transform.scale)
        needsDisplay = true

        let arrowSize: CGFloat = 36
        prevArrow.frame = NSRect(x: 14, y: bounds.midY - arrowSize / 2,
                                 width: arrowSize, height: arrowSize)
        nextArrow.frame = NSRect(x: bounds.width - 14 - arrowSize,
                                 y: bounds.midY - arrowSize / 2,
                                 width: arrowSize, height: arrowSize)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard image != nil else { return }
        if event.clickCount == 2 {
            if isFitted { setActualSize() } else { fitToWindow() }
            return
        }
        isDragging = true
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging else { return }
        // 累加每次事件的位移，否则每帧只走一两像素，看起来「拖不动」
        transform.pan(dx: event.deltaX, dy: -event.deltaY)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard isDragging else { return }
        isDragging = false
        NSCursor.pop()
        resetCursorRects()
    }

    /// 滚轮 / 触控板两指滑动：以指针为中心缩放
    override func scrollWheel(with event: NSEvent) {
        guard image != nil else { return }
        let delta = event.scrollingDeltaY != 0 ? event.scrollingDeltaY : event.scrollingDeltaX
        guard abs(delta) > 0.001 else { return }
        let factor = event.hasPreciseScrollingDeltas
            ? pow(1.0022, delta)
            : pow(1.12, delta)
        zoom(by: factor, around: convert(event.locationInWindow, from: nil))
    }

    override func magnify(with event: NSEvent) {
        guard image != nil else { return }
        zoom(by: 1 + event.magnification, around: convert(event.locationInWindow, from: nil))
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: image == nil ? .arrow : .openHand)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let mouseTracking { removeTrackingArea(mouseTracking) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseMoved, .mouseEnteredAndExited,
                                            .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        mouseTracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        mouseLocation = convert(event.locationInWindow, from: nil)
        if loupeActive { needsDisplay = true }
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
           event.charactersIgnoringModifiers?.lowercased() == "z" {
            if !loupeActive {
                loupeActive = true
                needsDisplay = true
            }
            return
        }
        if onKeyEvent?(event) == true { return }
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if event.charactersIgnoringModifiers?.lowercased() == "z", loupeActive {
            loupeActive = false
            needsDisplay = true
            return
        }
        super.keyUp(with: event)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingPasteboard.canReadObject(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) else { return [] }
        if !dropHighlight {
            dropHighlight = true
            needsDisplay = true
        }
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        clearDropHighlight()
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        clearDropHighlight()
    }

    private func clearDropHighlight() {
        guard dropHighlight else { return }
        dropHighlight = false
        needsDisplay = true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let items = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !items.isEmpty else { return false }
        onDropFiles?(items)
        return true
    }

    // MARK: 右键菜单

    override func menu(for event: NSEvent) -> NSMenu? {
        guard image != nil else { return nil }
        window?.makeFirstResponder(self)
        return makeContextMenu()
    }

    func makeContextMenu() -> NSMenu? {
        guard currentURL != nil else { return nil }
        let menu = NSMenu()
        let copyItem = NSMenuItem(title: "复制", action: #selector(copyImage), keyEquivalent: "")
        copyItem.target = self
        let copyPathItem = NSMenuItem(title: "复制文件路径",
                                      action: #selector(copyFilePath), keyEquivalent: "")
        copyPathItem.target = self
        let copyNameItem = NSMenuItem(title: "复制文件名",
                                      action: #selector(copyFileName), keyEquivalent: "")
        copyNameItem.target = self
        let revealItem = NSMenuItem(title: "打开文件所在位置",
                                    action: #selector(revealInFinder), keyEquivalent: "")
        revealItem.target = self
        let copyFileItem = NSMenuItem(title: "在访达中复制文件",
                                      action: #selector(copyFileToPasteboard),
                                      keyEquivalent: "")
        copyFileItem.target = self
        let saveJpegItem = NSMenuItem(title: "另存为 JPEG…", action: #selector(saveAsJPEG),
                                      keyEquivalent: "")
        saveJpegItem.target = self
        let savePngItem = NSMenuItem(title: "另存为 PNG…", action: #selector(saveAsPNG),
                                     keyEquivalent: "")
        savePngItem.target = self

        menu.addItem(copyItem)
        menu.addItem(copyPathItem)
        menu.addItem(copyNameItem)
        menu.addItem(copyFileItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(saveJpegItem)
        menu.addItem(savePngItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(revealItem)
        return menu
    }

    @objc private func copyFileToPasteboard() {
        guard let url = currentURL else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
    }

    @objc private func saveAsJPEG() { saveAs(format: .jpeg) }

    @objc private func saveAsPNG() { saveAs(format: .png) }

    private func saveAs(format: SaveFormat) {
        guard let cg = cgImage,
              let decoded = decodedURL,
              currentURL == decoded,   // 确保像素和文件名是同一张（异步加载窗口期 guard）
              let window else { return }
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [format == .jpeg ? UTType.jpeg : UTType.png]
        let base = decoded.deletingPathExtension().lastPathComponent
        panel.nameFieldStringValue = "\(base)（另存）.\(format.fileExtension)"
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let target = panel.url else { return }
            DispatchQueue.global(qos: .utility).async {
                let ok = PhotoCore.save(cg, to: target, format: format)
                DispatchQueue.main.async {
                    let alert = NSAlert()
                    alert.messageText = ok ? "已保存" : "保存失败"
                    alert.informativeText = target.lastPathComponent
                    alert.alertStyle = ok ? .informational : .critical
                    alert.runModal()
                }
            }
        }
    }

    @objc private func copyImage() {
        guard let image else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
    }

    @objc private func copyFilePath() {
        guard let url = currentURL else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(url.path, forType: .string)
    }

    @objc private func copyFileName() {
        guard let url = currentURL else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(url.lastPathComponent, forType: .string)
    }

    @objc private func revealInFinder() {
        guard let url = currentURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: 屏幕缩放变化（跨屏拖动时重新按新倍率解码）

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        guard let scale = window?.backingScaleFactor, scale != lastBackingScale else { return }
        lastBackingScale = scale
        onBackingScaleChanged?(scale)
    }
}

// MARK: - 主控制器

final class ViewerController: NSViewController, FilmstripDelegate, NSSearchFieldDelegate {

    private let topBar = NSView()
    private let bottomBar = NSView()
    /// 顶栏按钮排，用来量「窗口最窄能到多少」——贴合竖图时不把按钮裁掉
    private var toolbarStack: NSStackView?
    private let stripScroll = NSScrollView()
    private let strip = FilmstripView()
    private let canvas = CanvasView(frame: .zero)
    private let compareCanvas = CanvasView(frame: .zero)
    private let compareLabel = NSTextField(labelWithString: "")
    private let comparePicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private lazy var compareToggle = makeButton("对比", action: #selector(toggleCompare))
    private lazy var sortButton: NSButton = {
        let symbol = NSImage(systemSymbolName: "arrow.up.arrow.down",
                             accessibilityDescription: "排序") ?? NSImage()
        let button = NSButton(image: symbol, target: self, action: #selector(showSortMenu(_:)))
        button.bezelStyle = .texturedRounded
        button.controlSize = .small
        return button
    }()
    private lazy var groupToggle = makeButton("分组", action: #selector(toggleGrouping(_:)),
                                              tip: "按文件夹分组显示列表，点组标题可折叠")
    /// 一键展开/折叠所有分组，仅在分组模式下可用
    private lazy var collapseAllToggle = makeButton("折叠全部", action: #selector(toggleCollapseAll(_:)),
                                                    tip: "展开 / 折叠所有分组")
    /// 适配（整图可见、按比例留边）/ 填满（铺满画布、超出裁切）切换
    private lazy var fillToggle = makeButton("适配", action: #selector(toggleFillMode),
                                             tip: "整图适配窗口 / 填满窗口（超出部分裁切）")
    private let infoPanel = NSVisualEffectView()
    private let infoText = NSTextView()

    private let nameLabel = NSTextField(labelWithString: "没有打开图片")
    private let indexLabel = NSTextField(labelWithString: "")
    private let zoomLabel = NSTextField(labelWithString: "")
    private static let appVersion: String =
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "未知版本"
    private static let defaultHint = "滚轮缩放 · 拖动平移 · 按住 Z 放大镜 · ← → 切换"
    private let hintLabel = NSTextField(labelWithString: ViewerController.defaultHint)
    private var hintResetWork: DispatchWorkItem?

    private lazy var stripToggle = makeButton("列表", action: #selector(toggleFilmstrip))
    private let searchBar = NSView()
    private let searchField = NSSearchField(frame: .zero)
    private lazy var searchToggle: NSButton = {
        let symbol = NSImage(systemSymbolName: "magnifyingglass",
                             accessibilityDescription: "搜索") ?? NSImage()
        let b = NSButton(image: symbol, target: self, action: #selector(toggleSearch))
        b.bezelStyle = .texturedRounded; b.controlSize = .small
        b.toolTip = "按文件名搜索当前文件夹图片（⌘F）"
        return b
    }()
    private var searchQuery: String = ""
    private let searchBarHeight: CGFloat = 32

    private var urls: [URL] = []
    private var currentIndex = -1
    private var loadToken = UUID()
    /// 图库/列表世代：setImages 与 removeFromList 时递增，异步图片回调据此识别过期回填。
    /// 纯数据语义在 Core.GenerationCounter，竞态时序由 Tests 第 9.1 组锁定。
    private var galleryGeneration = GenerationCounter()
    private let loadQueue = DispatchQueue(label: "com.photolens.load", qos: .userInitiated)
    /// 文件夹枚举（collectImages 可能遍历上万文件）移到后台，避免打开大目录时卡死主线程
    private let enumerationQueue = DispatchQueue(label: "com.photolens.enumerate", qos: .userInitiated)
    /// 枚举世代：每次发起文件夹枚举、以及任何 setImages 落地时递增；
    /// 连续打开 A/B 或启动恢复与外部打开竞争时，只接受最新一代的枚举结果。
    private var folderEnumGeneration = GenerationCounter()
    private let prefetchQueue = DispatchQueue(label: "com.photolens.prefetch",
                                              qos: .utility, attributes: .concurrent)
    private let imageCache = ImageCache()
    private var backingScale: CGFloat = 2
    private var stripVisible = true
    private var compareOn = false
    private var compareIndex = -1
    private var compareToken = UUID()
    private var currentSort: PhotoCore.PhotoSort =
        PhotoCore.PhotoSort(rawValue: UserDefaults.standard.string(forKey: "sortRule") ?? "")
        ?? .nameAscending
    /// 分组开关与每组的折叠状态，都持久化，重启后恢复
    private var groupByFolder = UserDefaults.standard.bool(forKey: "groupByFolder")
    private var fillWindow = UserDefaults.standard.bool(forKey: "fillWindow")
    private var collapsedGroups: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: "collapsedGroups") ?? [])

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 1280, height: 920))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(calibratedWhite: 0.055, alpha: 1).cgColor
        view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        backingScale = view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        stripVisible = UserDefaults.standard.object(forKey: "showFilmstrip") as? Bool ?? true
        stripToggle.setButtonType(.toggle)
        stripToggle.state = stripVisible ? .on : .off
        groupToggle.setButtonType(.toggle)
        groupToggle.state = groupByFolder ? .on : .off
        collapseAllToggle.isEnabled = groupByFolder
        // 扁平列表下这个按钮点了也没作用，隐藏它给顶栏腾出宽度（窗口能贴得更窄）
        collapseAllToggle.isHidden = !groupByFolder
        fillToggle.setButtonType(.toggle)
        fillToggle.state = fillWindow ? .on : .off
        updateFillToggleTitle()

        buildTopBar()
        buildBottomBar()
        buildSearchBar()
        buildFilmstrip()
        buildCanvas()
        view.addSubview(canvas)
        buildCompareCanvas()
        // 信息面板要盖在画布之上：画布自己会填满整个区域，后加才不会被盖住
        buildInfoPanel()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        backingScale = view.window?.backingScaleFactor ?? backingScale
        view.window?.makeFirstResponder(canvas)
        // 启动恢复：上次的文件夹 + 上次看到的那张图。枚举在后台进行，不阻塞首帧与外部打开事件
        if urls.isEmpty,
           let last = UserDefaults.standard.string(forKey: "lastFolder"),
           FileManager.default.fileExists(atPath: last) {
            enumerateImages(in: URL(fileURLWithPath: last)) { [weak self] list in
                guard let self, !list.isEmpty else { return }
                var start = 0
                if let lastImage = UserDefaults.standard.string(forKey: "lastImage") {
                    // /tmp 这类软链路径在收集时会被解析成 /private/tmp，比较前两边都先解析符号链接
                    let target = URL(fileURLWithPath: lastImage).resolvingSymlinksInPath().path
                    if let index = list.firstIndex(where: {
                        $0.resolvingSymlinksInPath().path == target
                    }) {
                        start = index
                    }
                }
                self.setImages(list, startAt: start)
            }
        }
    }

    /// 布局常量：窗口贴合图片比例时要用到同一套数值
    private static let topBarHeight: CGFloat = 46
    private static let bottomBarHeight: CGFloat = 30
    private static let stripPanelWidth: CGFloat = 148
    /// 列表栏宽度：可拖分隔条调整，重启保留
    private lazy var stripWidth: CGFloat = {
        let saved = UserDefaults.standard.double(forKey: "stripWidth")
        return saved > 0 ? CGFloat(saved) : Self.stripPanelWidth
    }()
    private let divider = StripDivider()
    private var pendingStripWidth: CGFloat?
    private var stripResizeScheduled = false

    override func viewDidLayout() {
        super.viewDidLayout()
        let bounds = view.bounds
        let topHeight = Self.topBarHeight
        let bottomHeight = Self.bottomBarHeight
        let stripW: CGFloat = stripVisible ? stripWidth : 0
        let stripContentH = bounds.height - topHeight - bottomHeight
        let searchOn = stripVisible && !searchBar.isHidden
        let listH = stripContentH - (searchOn ? searchBarHeight : 0)

        topBar.frame = NSRect(x: 0, y: bounds.height - topHeight, width: bounds.width, height: topHeight)
        bottomBar.frame = NSRect(x: 0, y: 0, width: bounds.width, height: bottomHeight)
        searchBar.frame = NSRect(x: 0, y: bottomHeight + listH,
                                 width: stripW, height: searchBarHeight)
        searchBar.isHidden = !searchOn
        stripScroll.frame = NSRect(x: 0, y: bottomHeight,
                                   width: stripW, height: listH)
        stripScroll.isHidden = !stripVisible
        let contentX: CGFloat = stripVisible ? stripW + 1 : 0
        let contentWidth = bounds.width - contentX
        let contentHeight = bounds.height - topHeight - bottomHeight
        divider.frame = NSRect(x: stripW - 2, y: bottomHeight,
                               width: 5, height: contentHeight)
        divider.isHidden = !stripVisible

        if compareOn {
            let leftWidth = floor((contentWidth - 1) / 2)
            canvas.frame = NSRect(x: contentX, y: bottomHeight,
                                  width: leftWidth, height: contentHeight)
            compareCanvas.frame = NSRect(x: contentX + leftWidth + 1, y: bottomHeight,
                                         width: contentWidth - leftWidth - 1,
                                         height: contentHeight)
            compareLabel.frame = NSRect(x: compareCanvas.frame.minX + 14,
                                        y: compareCanvas.frame.maxY - 26,
                                        width: max(0, compareCanvas.frame.width - 28),
                                        height: 16)
        } else {
            canvas.frame = NSRect(x: contentX, y: bottomHeight,
                                  width: contentWidth, height: contentHeight)
        }
        compareCanvas.isHidden = !compareOn
        compareLabel.isHidden = !compareOn

        if stripVisible {
            strip.frame = NSRect(x: 0, y: 0, width: stripWidth, height: strip.requiredHeight())
        }

        // 冷启动时 setImages 可能先于布局完成，滚动定位在这里兜底执行
        if let scrollIndex = pendingScrollIndex {
            pendingScrollIndex = nil
            strip.scrollToVisible(index: scrollIndex)
        }

        guard !infoPanel.isHidden else { return }
        let infoWidth: CGFloat = min(300, max(200, contentWidth - 40))
        let innerWidth = infoWidth - 28
        // 让文本按实际宽度排版，再取排版高度；路径很长时也能正确换行而不是被截断
        infoText.frame = NSRect(x: 14, y: 12, width: innerWidth, height: 400)
        infoText.textContainer?.containerSize = NSSize(width: innerWidth,
                                                       height: .greatestFiniteMagnitude)
        infoText.layoutManager?.ensureLayout(for: infoText.textContainer!)
        let usedHeight = infoText.layoutManager?.usedRect(for: infoText.textContainer!).height ?? 20
        let labelHeight = ceil(usedHeight)
        let infoHeight = labelHeight + 24
        infoPanel.frame = NSRect(x: bounds.width - infoWidth - 18,
                                 y: bounds.height - topHeight - infoHeight - 18,
                                 width: infoWidth, height: infoHeight)
        infoText.frame = NSRect(x: 14, y: 12, width: innerWidth, height: labelHeight)
    }

    // MARK: 界面搭建

    private func buildTopBar() {
        topBar.wantsLayer = true
        topBar.layer?.backgroundColor = NSColor(calibratedWhite: 0.085, alpha: 1).cgColor
        view.addSubview(topBar)
        sortButton.toolTip = "排序：\(currentSort.title)"

        compareToggle.setButtonType(.toggle)
        compareToggle.toolTip = "并排对比两张图"
        comparePicker.controlSize = .small
        comparePicker.font = .systemFont(ofSize: 11)
        comparePicker.target = self
        comparePicker.action = #selector(compareSelectionChanged)
        comparePicker.isHidden = true
        comparePicker.toolTip = "选择右侧要对比的图片"
        comparePicker.setContentHuggingPriority(.init(1), for: .horizontal)
        comparePicker.widthAnchor.constraint(lessThanOrEqualToConstant: 190).isActive = true

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)

        let stack = NSStackView(views: [
            stripToggle,
            sortButton,
            groupToggle,
            collapseAllToggle,
            searchToggle,
            makeButton("打开文件夹", action: #selector(chooseFolder)),
            makeButton("打开图片", action: #selector(chooseFiles)),
            spacer,
            makeButton("适合窗口", action: #selector(fitWindow),
                       tip: "整张图缩放到窗口内显示"),
            fillToggle,
            makeButton("100%", action: #selector(actualSize),
                       tip: "原图 1 个像素 = 屏幕 1 个物理像素"),
            makeButton("＋", action: #selector(zoomIn)),
            makeButton("－", action: #selector(zoomOut)),
            makeButton("旋转", action: #selector(rotateClockwise)),
            makeButton("信息", action: #selector(toggleInfo)),
            compareToggle,
            comparePicker,
            makeButton("全屏", action: #selector(toggleFullScreen))
        ])
        stack.orientation = .horizontal
        stack.spacing = 2
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        toolbarStack = stack
        topBar.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: topBar.trailingAnchor, constant: -14),
            stack.centerYAnchor.constraint(equalTo: topBar.centerYAnchor)
        ])
    }

    private func makeButton(_ title: String, action: Selector, tip: String? = nil) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = .systemFont(ofSize: 11)
        button.toolTip = tip
        button.setContentHuggingPriority(.init(50), for: .horizontal)
        return button
    }

    private func buildBottomBar() {
        bottomBar.wantsLayer = true
        bottomBar.layer?.backgroundColor = NSColor(calibratedWhite: 0.085, alpha: 1).cgColor
        view.addSubview(bottomBar)

        for label in [nameLabel, indexLabel, zoomLabel, hintLabel] {
            label.font = .systemFont(ofSize: 11)
            label.textColor = NSColor(calibratedWhite: 0.62, alpha: 1)
            label.lineBreakMode = .byTruncatingMiddle
            label.cell?.lineBreakMode = .byTruncatingMiddle
            label.translatesAutoresizingMaskIntoConstraints = false
            bottomBar.addSubview(label)
        }
        nameLabel.textColor = NSColor(calibratedWhite: 0.86, alpha: 1)
        hintLabel.textColor = NSColor(calibratedWhite: 0.38, alpha: 1)
        hintLabel.setContentCompressionResistancePriority(.init(40), for: .horizontal)
        nameLabel.setContentCompressionResistancePriority(.init(60), for: .horizontal)

        NSLayoutConstraint.activate([
            nameLabel.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 14),
            nameLabel.centerYAnchor.constraint(equalTo: bottomBar.centerYAnchor),
            nameLabel.widthAnchor.constraint(lessThanOrEqualTo: bottomBar.widthAnchor, multiplier: 0.34),

            hintLabel.centerXAnchor.constraint(equalTo: bottomBar.centerXAnchor),
            hintLabel.centerYAnchor.constraint(equalTo: bottomBar.centerYAnchor),
            hintLabel.widthAnchor.constraint(lessThanOrEqualTo: bottomBar.widthAnchor, multiplier: 0.42),

            zoomLabel.trailingAnchor.constraint(equalTo: indexLabel.leadingAnchor, constant: -16),
            zoomLabel.centerYAnchor.constraint(equalTo: bottomBar.centerYAnchor),
            zoomLabel.widthAnchor.constraint(equalToConstant: 92),

            indexLabel.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -14),
            indexLabel.centerYAnchor.constraint(equalTo: bottomBar.centerYAnchor),
            indexLabel.widthAnchor.constraint(equalToConstant: 84)
        ])
    }

    private func buildSearchBar() {
        searchBar.wantsLayer = true
        searchBar.layer?.backgroundColor = NSColor(calibratedWhite: 0.10, alpha: 1).cgColor

        searchField.placeholderString = "按文件名搜索（⌘F）"
        searchField.isBordered = true
        searchField.isBezeled = true
        searchField.bezelStyle = .roundedBezel
        searchField.drawsBackground = true
        searchField.focusRingType = .none
        searchField.delegate = self

        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchBar.addSubview(searchField)
        NSLayoutConstraint.activate([
            searchField.leadingAnchor.constraint(equalTo: searchBar.leadingAnchor, constant: 6),
            searchField.trailingAnchor.constraint(equalTo: searchBar.trailingAnchor, constant: -6),
            searchField.centerYAnchor.constraint(equalTo: searchBar.centerYAnchor),
            searchField.heightAnchor.constraint(equalToConstant: 22)
        ])

        searchBar.isHidden = true
        view.addSubview(searchBar)
    }

    private func buildFilmstrip() {
        stripScroll.hasVerticalScroller = true
        stripScroll.drawsBackground = true
        stripScroll.backgroundColor = NSColor(calibratedWhite: 0.075, alpha: 1)
        stripScroll.borderType = .noBorder
        stripScroll.scrollerStyle = .overlay
        strip.delegate = self
        stripScroll.documentView = strip
        view.addSubview(stripScroll)

        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor(calibratedWhite: 0.16, alpha: 1).cgColor
        divider.onDrag = { [weak self] dx in self?.resizeStrip(by: dx) }
        divider.onEnd = { [weak self] in
            guard let self else { return }
            // 松手：落到最终宽度并恢复高插值，出一帧清晰画面
            if let target = self.pendingStripWidth {
                self.pendingStripWidth = nil
                self.stripWidth = target
                self.viewDidLayout()
                self.strip.needsDisplay = true
            }
            self.canvas.liveResize = false
            self.canvas.needsDisplay = true
            UserDefaults.standard.set(self.stripWidth, forKey: "stripWidth")
        }
        view.addSubview(divider)
    }

    /// 拖动分隔条调整列表栏宽度：96pt 起，且主图至少保留 320pt
    private func resizeStrip(by delta: CGFloat) {
        guard stripVisible else { return }
        let maxWidth = min(420, max(96, view.bounds.width - 320))
        pendingStripWidth = min(max((pendingStripWidth ?? stripWidth) + delta, 96), maxWidth)
        // 拖动时先降插值保证跟手，松手再出一帧高清
        canvas.liveResize = true
        guard !stripResizeScheduled else { return }
        stripResizeScheduled = true
        // 触控板拖动事件密度高于屏幕刷新：每帧只应用一次，避免重复整窗重排
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.stripResizeScheduled = false
            guard let target = self.pendingStripWidth else { return }
            self.pendingStripWidth = nil
            self.stripWidth = target
            self.viewDidLayout()
            self.strip.needsDisplay = true
        }
    }

    private func buildCanvas() {
        canvas.fillMode = fillWindow
        canvas.onPrevious = { [weak self] in self?.previousImage() }
        canvas.onNext = { [weak self] in self?.nextImage() }
        canvas.onBackingScaleChanged = { [weak self] scale in
            guard let self else { return }
            self.backingScale = scale
            if self.currentIndex >= 0 { self.showImage(at: self.currentIndex) }
        }
        canvas.onScaleChange = { [weak self] scale in
            guard let self else { return }
            self.zoomLabel.stringValue = self.canvasScaleText(scale)
        }
        canvas.onDropFiles = { [weak self] items in
            self?.openDropped(items)
        }
        canvas.onKeyEvent = { [weak self] event in
            self?.handleKey(event) ?? false
        }
    }

    private func buildCompareCanvas() {
        compareCanvas.fillMode = fillWindow
        compareCanvas.isHidden = true
        compareCanvas.onPrevious = { [weak self] in self?.stepCompare(-1) }
        compareCanvas.onNext = { [weak self] in self?.stepCompare(1) }
        compareCanvas.onBackingScaleChanged = { [weak self] scale in
            guard let self else { return }
            self.backingScale = scale
            if self.compareOn, self.compareIndex >= 0 { showCompare(at: self.compareIndex) }
        }
        compareCanvas.onKeyEvent = { [weak self] event in
            self?.handleKey(event) ?? false
        }
        compareCanvas.onDropFiles = { [weak self] items in
            self?.handleCompareDrop(items)
        }
        view.addSubview(compareCanvas)

        compareLabel.isHidden = true
        compareLabel.font = .systemFont(ofSize: 11)
        compareLabel.textColor = NSColor(calibratedWhite: 0.7, alpha: 1)
        compareLabel.lineBreakMode = .byTruncatingMiddle
        compareLabel.cell?.lineBreakMode = .byTruncatingMiddle
        view.addSubview(compareLabel)
    }

    private func buildInfoPanel() {
        infoPanel.material = .hudWindow
        infoPanel.blendingMode = .withinWindow
        infoPanel.state = .active
        infoPanel.wantsLayer = true
        infoPanel.layer?.cornerRadius = 10
        infoPanel.layer?.masksToBounds = true
        infoPanel.isHidden = true
        infoText.isEditable = false
        infoText.isSelectable = true
        infoText.drawsBackground = false
        infoText.textContainerInset = NSSize(width: 0, height: 0)
        infoText.isVerticallyResizable = true
        infoText.isHorizontallyResizable = false
        infoText.font = .systemFont(ofSize: 11.5)
        infoText.textColor = NSColor(calibratedWhite: 0.9, alpha: 1)
        infoText.textContainer?.lineFragmentPadding = 0
        infoText.textContainer?.widthTracksTextView = false
        infoPanel.addSubview(infoText)
        view.addSubview(infoPanel)
    }

    // MARK: 打开文件

    private var lastDirectory: URL {
        if let folder = urls.first?.deletingLastPathComponent() { return folder }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    @objc func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "选择一个图片文件夹"
        panel.directoryURL = lastDirectory
        guard let window = view.window else { return }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.loadFolder(url)
        }
    }

    @objc func chooseFiles() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]
        panel.message = "选择一张或多张图片"
        panel.directoryURL = lastDirectory
        guard let window = view.window else { return }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, !panel.urls.isEmpty else { return }
            self?.loadFiles(panel.urls)
        }
    }

    /// 在后台枚举文件夹中的可显示图片，回主线程回调。每次发起都推进枚举世代，
    /// 过期回调（用户已打开别的文件夹/文件）在落地前作废。
    private func enumerateImages(in folder: URL, completion: @escaping ([URL]) -> Void) {
        folderEnumGeneration.bump()
        let generation = folderEnumGeneration.current
        let sort = currentSort
        enumerationQueue.async { [weak self] in
            let list = PhotoCore.collectImages(in: folder, sort: sort)
            DispatchQueue.main.async {
                guard let self, self.folderEnumGeneration.isCurrent(generation) else { return }
                completion(list)
            }
        }
    }

    func loadFolder(_ folder: URL) {
        enumerateImages(in: folder) { [weak self] list in
            guard let self else { return }
            guard !list.isEmpty else {
                // 空文件夹只是提示，不打断当前正在看的图
                self.showTransientHint("这个文件夹里没有可显示的图片")
                return
            }
            UserDefaults.standard.set(folder.path, forKey: "lastFolder")
            self.setImages(list, startAt: 0)
        }
    }

    func loadFiles(_ files: [URL]) {
        if files.count == 1, let first = files.first, PhotoCore.isImageURL(first) {
            let folder = first.deletingLastPathComponent()
            enumerateImages(in: folder) { [weak self] list in
                guard let self else { return }
                if let index = list.firstIndex(of: first) {
                    UserDefaults.standard.set(folder.path, forKey: "lastFolder")
                    self.setImages(list, startAt: index)
                    return
                }
                let fallback = PhotoCore.sortedImageFiles(files, sort: self.currentSort)
                guard !fallback.isEmpty else { return }
                self.setImages(fallback, startAt: 0)
            }
            return
        }
        let list = PhotoCore.sortedImageFiles(files, sort: currentSort)
        guard !list.isEmpty else { return }
        setImages(list, startAt: 0)
    }

    private func openDropped(_ items: [URL]) {
        if items.count == 1, let only = items.first {
            // 拖进来的就是列表里的某张图：直接跳转，不要重置整个列表
            if let index = urls.firstIndex(where: {
                $0.standardizedFileURL == only.standardizedFileURL
            }) {
                showImage(at: index)
                return
            }
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: only.path, isDirectory: &isDirectory),
               isDirectory.boolValue {
                loadFolder(only)
                return
            }
        }
        loadFiles(items)
    }

    /// 冷启动时窗口布局可能未完成，先记下要定位的图，布局完成后兜底滚动
    private var pendingScrollIndex: Int?
    /// 新图库载入后只自动贴合一次窗口
    private var pendingWindowFit = false

    private func setImages(_ list: [URL], startAt index: Int) {
        galleryGeneration.bump()
        // 任何新图库落地都作废在途的文件夹枚举（多文件打开、排序重排等入口不经过 enumerateImages）
        folderEnumGeneration.bump()
        loadToken = UUID()
        galleryID = UUID()
        trashStack.removeAll()
        strip.resetStore()
        urls = list
        strip.urls = list
        rebuildStripEntries()

        comparePicker.removeAllItems()
        comparePicker.addItems(withTitles: list.map { $0.lastPathComponent })
        compareIndex = -1
        // 必须在 showImage 之前置位：缓存命中的图片会同步走完 applyMain，晚置位就永远贴合不了
        pendingWindowFit = true
        showImage(at: index)
        pendingScrollIndex = index
        if compareOn, urls.count > 1 {
            compareIndex = index + 1 < urls.count ? index + 1 : max(0, index - 1)
            comparePicker.selectItem(at: compareIndex)
            showCompare(at: compareIndex)
        }
    }

    // MARK: 展示

    private func showImage(at index: Int) {
        guard urls.indices.contains(index) else { return }
        let targetURL = urls[index]

        currentIndex = index
        strip.selectedIndex = index
        strip.scrollToVisible(index: index)

        UserDefaults.standard.set(targetURL.path, forKey: "lastImage")
        canvas.currentURL = targetURL   // 仅表示"正在加载哪张"
        canvas.decodedURL = nil         // 像素尚未就绪，decodedURL 先清
        nameLabel.stringValue = targetURL.lastPathComponent
        indexLabel.stringValue = "\(index + 1) / \(urls.count)"
        canvas.canGoPrevious = index > 0
        canvas.canGoNext = index < urls.count - 1

        // 对比模式下让主图和对比图始终不是同一张
        if compareOn, compareIndex == index, urls.count > 1 {
            let candidate = index + 1 < urls.count ? index + 1 : 0
            comparePicker.selectItem(at: candidate)
            showCompare(at: candidate)
        }

        let token = UUID()
        let generation = galleryGeneration.current
        loadToken = token
        let scale = backingScale

        if let cached = imageCache.image(for: targetURL, scale: scale) {
            applyMain(cached, url: targetURL)
            prefetchNeighbors(around: index)
            return
        }

        loadQueue.async { [weak self] in
            autoreleasepool {
                let loaded = PhotoCore.loadDisplayImage(targetURL, backingScale: scale)
                DispatchQueue.main.async {
                    guard let self else { return }
                    // 三重校验：世代未变 + 索引仍指向同一 URL + token 未被后续 showImage 覆盖
                    guard self.galleryGeneration.isCurrent(generation),
                          self.urls.indices.contains(index),
                          self.urls[index] == targetURL,
                          self.loadToken == token else { return }
                    guard let loaded else {
                        self.canvas.showMessage("这张图片无法解码：\(targetURL.lastPathComponent)")
                        self.zoomLabel.stringValue = ""
                        return
                    }
                    self.imageCache.store(loaded)
                    self.applyMain(loaded, url: targetURL)
                    self.prefetchNeighbors(around: index)
                }
            }
        }
    }

    private func applyMain(_ loaded: LoadedImage, url: URL) {
        canvas.present(image: loaded.image, cg: loaded.cg, decodedURL: url)
        var lines = loaded.quality.lines
        lines.append("")
        lines.append(contentsOf: PhotoCore.metadataLines(
            for: url, pixelSize: CGSize(width: loaded.cg.width, height: loaded.cg.height)))
        lines.append("版本 Photo Lens \(Self.appVersion)")
        infoText.string = lines.joined(separator: "\n")
        if !infoPanel.isHidden { viewDidLayout() }
        if pendingWindowFit {
            pendingWindowFit = false
            // 画面可能先于窗口布局就绪（冷启动/刚显示），等下一拍再量尺寸才可靠
            DispatchQueue.main.async { [weak self] in self?.fitWindowToImage() }
        }
    }

    /// 载入新图库时让窗口贴合图片：哪一侧有多余空间就收哪一侧，另一侧不动。
    /// 竖图只收窄宽度、保留高度（图片才够大），且不窄于顶栏按钮所需；横图只收高度。
    private func fitWindowToImage() {
        guard !fillWindow, let window = view.window,
              !window.styleMask.contains(.fullScreen),
              let size = canvas.imageLogicalSize,
              size.width > 0, size.height > 0,
              let screen = window.screen ?? NSScreen.main else { return }

        let padding: CGFloat = ViewTransform.fitPadding * 2
        let strip = stripVisible ? stripWidth : 0
        let visible = screen.visibleFrame
        let content = window.contentLayoutRect
        let canvasWidth = content.width - strip
        let canvasHeight = content.height - Self.topBarHeight - Self.bottomBarHeight
        guard canvasWidth > padding, canvasHeight > padding else { return }

        let imageAspect = size.width / size.height
        var width = content.width
        var height = content.height

        if imageAspect < canvasWidth / canvasHeight {
            // 左右有黑边：宽度收到图片 + 内边距，最窄保留顶栏所需宽度
            let displayedWidth = (canvasHeight - padding) * imageAspect
            width = min(max(toolbarMinimumWidth, displayedWidth + padding + strip),
                        visible.width * 0.94)
        } else {
            // 上下有黑边：高度收到图片 + 内边距
            let displayedHeight = (canvasWidth - padding) / imageAspect
            height = min(max(520, displayedHeight + padding + Self.topBarHeight + Self.bottomBarHeight),
                         visible.height * 0.92)
        }
        guard abs(content.width - width) > 2 || abs(content.height - height) > 2 else { return }

        let center = NSPoint(x: window.frame.midX, y: window.frame.midY)
        window.setContentSize(NSSize(width: width, height: height))
        window.setFrameOrigin(NSPoint(x: center.x - window.frame.width / 2,
                                      y: center.y - window.frame.height / 2))

        // 调整后若超出可视区，拉回屏幕内
        var frame = window.frame
        frame.origin.x = min(max(frame.origin.x, visible.minX),
                             visible.maxX - frame.width)
        frame.origin.y = min(max(frame.origin.y, visible.minY),
                             visible.maxY - frame.height)
        window.setFrame(frame, display: true)
    }

    /// 顶栏按钮全部排开所需的最小窗口宽度（含两侧 14pt 留白）；尚未布局时退回最小窗口宽度
    private var toolbarMinimumWidth: CGFloat {
        guard let stack = toolbarStack, stack.fittingSize.width > 0 else { return 760 }
        return stack.fittingSize.width + 28
    }

    /// 预解码前后各一张，翻图时直接从缓存取，避免等待
    private func prefetchNeighbors(around index: Int) {
        guard urls.count > 1 else { return }
        let scale = backingScale
        for offset in [1, -1] {
            let target = index + offset
            guard urls.indices.contains(target) else { continue }
            let url = urls[target]
            if imageCache.image(for: url, scale: scale) != nil { continue }
            prefetchQueue.async { [weak self] in
                guard let self else { return }
                autoreleasepool {
                    if let loaded = PhotoCore.loadDisplayImage(url, backingScale: scale) {
                        self.imageCache.store(loaded)
                    }
                }
            }
        }
    }

    // MARK: 对比模式

    /// 从左侧列表（或访达）拖一张图到对比栏。主动拖入时允许同图
    /// （比如想看同图放大两个局部做对比），主图自动切换时才强制不同。
    private func handleCompareDrop(_ items: [URL]) {
        guard let url = items.first else { return }
        if !compareOn {
            compareOn = true
            compareToggle.state = .on
            comparePicker.isHidden = false
        }
        viewDidLayout()

        if let index = urls.firstIndex(where: { $0.standardizedFileURL == url.standardizedFileURL }) {
            comparePicker.selectItem(at: index)
            showCompare(at: index)
            return
        }

        // 列表外的图片：直接装进对比栏，不加入图片列表
        compareIndex = -1
        // 清掉下拉框里的高亮，否则会显示一个跟画面对不上的选中项
        comparePicker.select(nil)
        compareCanvas.currentURL = url
        compareCanvas.canGoPrevious = false
        compareCanvas.canGoNext = false
        compareLabel.stringValue = "对比：\(url.lastPathComponent)"

        let token = UUID()
        compareToken = token
        let scale = backingScale
        if let cached = imageCache.image(for: url, scale: scale) {
            compareCanvas.present(image: cached.image, cg: cached.cg, decodedURL: url)
            return
        }
        prefetchQueue.async { [weak self] in
            autoreleasepool {
                let loaded = PhotoCore.loadDisplayImage(url, backingScale: scale)
                DispatchQueue.main.async {
                    guard let self, self.compareToken == token else { return }
                    guard let loaded else {
                        self.compareCanvas.showMessage("无法解码这张图片")
                        return
                    }
                    self.imageCache.store(loaded)
                    self.compareCanvas.present(image: loaded.image, cg: loaded.cg, decodedURL: url)
                }
            }
        }
    }

    /// 底部提示条临时显示一条信息，几秒后自动恢复默认文案（不打断当前画面）
    private func showTransientHint(_ text: String) {
        hintResetWork?.cancel()
        hintLabel.textColor = NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.28, alpha: 1)
        hintLabel.stringValue = text
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hintLabel.textColor = NSColor(calibratedWhite: 0.38, alpha: 1)
            self.hintLabel.stringValue = ViewerController.defaultHint
        }
        hintResetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    @objc func toggleCompare() {
        compareOn = compareToggle.state == .on
        comparePicker.isHidden = !compareOn
        if compareOn {
            guard urls.count > 1 else {
                compareOn = false
                compareToggle.state = .off
                comparePicker.isHidden = true
                viewDidLayout()
                showTransientHint("至少需要两张图片才能对比")
                return
            }
            if compareIndex < 0 || compareIndex == currentIndex || compareIndex >= urls.count {
                compareIndex = urls.indices.contains(currentIndex + 1)
                    ? currentIndex + 1 : max(0, currentIndex - 1)
            }
            comparePicker.selectItem(at: compareIndex)
            showCompare(at: compareIndex)
        }
        viewDidLayout()
        view.window?.makeFirstResponder(canvas)
    }

    @objc private func compareSelectionChanged() {
        let index = comparePicker.indexOfSelectedItem
        guard index >= 0 else {
            if compareIndex >= 0 { comparePicker.selectItem(at: compareIndex) }
            return
        }
        showCompare(at: index)
    }

    /// 右侧画布切换对比图；步进时直接照目标走，允许和主图同一张
    private func stepCompare(_ delta: Int) {
        let target = compareIndex + delta
        guard urls.indices.contains(target) else { return }
        comparePicker.selectItem(at: target)
        showCompare(at: target)
    }

    private func showCompare(at index: Int) {
        guard urls.indices.contains(index) else { return }
        compareIndex = index
        let url = urls[index]
        compareCanvas.currentURL = url
        compareCanvas.canGoPrevious = index > 0
        compareCanvas.canGoNext = index < urls.count - 1
        compareLabel.stringValue = "对比：\(url.lastPathComponent)"

        let token = UUID()
        compareToken = token
        let scale = backingScale
        if let cached = imageCache.image(for: url, scale: scale) {
            compareCanvas.present(image: cached.image, cg: cached.cg, decodedURL: url)
            return
        }
        prefetchQueue.async { [weak self] in
            autoreleasepool {
                let loaded = PhotoCore.loadDisplayImage(url, backingScale: scale)
                DispatchQueue.main.async {
                    guard let self, self.compareToken == token, let loaded else { return }
                    self.imageCache.store(loaded)
                    self.compareCanvas.present(image: loaded.image, cg: loaded.cg, decodedURL: url)
                }
            }
        }
    }

    private func canvasScaleText(_ scale: CGFloat) -> String {
        if canvas.image == nil { return "" }
        let percent = Int(round(scale * 100))
        if canvas.isFitted {
            return "\(canvas.fillMode ? "填满窗口" : "适合窗口") \(percent)%"
        }
        return "\(percent)%"
    }

    // MARK: 动作

    /// 排序按钮弹出的规则菜单
    @objc private func showSortMenu(_ sender: NSButton) {
        let menu = NSMenu()
        for rule in PhotoCore.PhotoSort.allCases {
            let item = NSMenuItem(title: rule.title,
                                  action: #selector(applySortRule(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = rule.rawValue
            item.state = rule == currentSort ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
    }

    @objc private func applySortRule(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String,
              let rule = PhotoCore.PhotoSort(rawValue: raw) else { return }
        currentSort = rule
        UserDefaults.standard.set(rule.rawValue, forKey: "sortRule")
        sortButton.toolTip = "排序：\(rule.title)"
        guard !urls.isEmpty else { return }
        let currentURL = urls.indices.contains(currentIndex) ? urls[currentIndex] : nil
        let sorted = rule.applied(to: urls)
        let start = currentURL.flatMap { target in sorted.firstIndex { $0 == target } } ?? 0
        setImages(sorted, startAt: start)
    }

    @objc func toggleFilmstrip() {
        stripVisible.toggle()
        UserDefaults.standard.set(stripVisible, forKey: "showFilmstrip")
        stripToggle.state = stripVisible ? .on : .off
        viewDidLayout()
    }

    @objc private func toggleGrouping(_ sender: NSButton) {
        groupByFolder = sender.state == .on
        UserDefaults.standard.set(groupByFolder, forKey: "groupByFolder")
        collapseAllToggle.isEnabled = groupByFolder
        collapseAllToggle.isHidden = !groupByFolder
        rebuildStripEntries()
    }

    /// 一键全部展开/折叠：全折叠了就展开，否则全部折叠
    @objc private func toggleCollapseAll(_ sender: NSButton) {
        guard groupByFolder else { return }
        let allPaths = Set(PhotoCore.groupImages(urls).map { $0.folderPath })
        if collapsedGroups.isSuperset(of: allPaths) {
            collapsedGroups.subtract(allPaths)
        } else {
            collapsedGroups.formUnion(allPaths)
        }
        UserDefaults.standard.set(Array(collapsedGroups), forKey: "collapsedGroups")
        rebuildStripEntries()
        strip.selectedIndex = currentIndex
        strip.scrollToVisible(index: currentIndex)
    }

    /// 按当前分组开关 + 搜索词重建列表行模型，并重设列表文档高度
    /// 有搜索词时走 Core.filteredIndices / groupedEntries，entries 里的索引仍是原 urls 的位置，
    /// 所以选图/删除/撤销都不需要动。
    @discardableResult
    private func rebuildStripEntries() -> [Int]? {
        let q = searchQuery.trimmingCharacters(in: .whitespaces)
        // N5：一次按键路径只过滤一次，条目构建、选中、计数共用这份 matches
        let matches: [Int]? = q.isEmpty ? nil : PhotoCore.filteredIndices(urls, query: q)
        var newEntries: [FilmstripEntry]? = nil

        if let matches {
            if groupByFolder {
                let (se, _) = PhotoCore.groupedEntries(with: urls, matches: Set(matches), collapsed: collapsedGroups)
                newEntries = se.map { e in
                    switch e {
                    case .header(let path, let title, let count, let collapsed):
                        return .header(path: path, title: title, count: count, collapsed: collapsed)
                    case .photo(let i): return .photo(i)
                    }
                }
            } else {
                newEntries = matches.map { .photo($0) }
            }
        }

        if let filtered = newEntries {
            strip.entries = filtered
        } else if groupByFolder, !urls.isEmpty {
            // 原始分组逻辑保持不变（无过滤）
            var entries: [FilmstripEntry] = []
            for group in PhotoCore.groupImages(urls) {
                let collapsed = collapsedGroups.contains(group.folderPath)
                entries.append(.header(path: group.folderPath, title: group.name,
                                       count: group.indexes.count, collapsed: collapsed))
                if !collapsed {
                    entries.append(contentsOf: group.indexes.map { .photo($0) })
                }
            }
            strip.entries = entries
        } else {
            strip.entries = nil
        }
        strip.frame = NSRect(x: 0, y: 0, width: stripScroll.frame.width,
                             height: strip.requiredHeight())

        // 选中位置可能被过滤掉了：跳到过滤集里的第一个；空匹配则保留主图 + 底栏提示
        applySearchSelection(matches: matches)
        return matches
    }

    /// 搜索后选中正确的图：当前图在过滤集里就保留，否则跳到过滤集第一个，空匹配则保留主图 + 底栏提示
    private func applySearchSelection(matches: [Int]?) {
        guard !urls.isEmpty else { return }
        guard let filtered = matches else {
            // 空搜索：恢复选中（如果原来就有）
            if currentIndex >= 0, urls.indices.contains(currentIndex) {
                strip.selectedIndex = currentIndex
                strip.scrollToVisible(index: currentIndex)
            }
            return
        }
        let q = searchQuery.trimmingCharacters(in: .whitespaces)
        guard !filtered.isEmpty else {
            strip.selectedIndex = -1
            strip.needsDisplay = true
            showEmptySearchHint(q)
            return
        }
        if !filtered.contains(currentIndex) {
            let target = filtered.first ?? currentIndex
            if let delegate = strip.delegate,
               searchField.currentEditor() == nil {
                delegate.filmstrip(strip, didSelect: target)
            } else {
                // 搜索字段持有 first responder 时，直接改选中不触发 didSelect，避免抢焦点
                strip.selectedIndex = target
                strip.scrollToVisible(index: target)
            }
        } else {
            strip.selectedIndex = currentIndex
            strip.scrollToVisible(index: currentIndex)
        }
    }

    private func showEmptySearchHint(_ query: String) {
        hintLabel.stringValue = "没有匹配「\(query)」的图片"
        hintLabel.textColor = NSColor(calibratedWhite: 0.82, alpha: 1)
        hintResetWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hintLabel.stringValue = Self.defaultHint
            self.hintLabel.textColor = NSColor(calibratedWhite: 0.38, alpha: 1)
        }
        hintResetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: work)
    }

    // MARK: - 搜索

    @objc private func toggleSearch() {
        if searchBar.isHidden {
            openSearch()
        } else {
            closeSearch()
        }
    }

    private func openSearch() {
        // 搜索行挂在列表栏上：列表隐藏时先恢复，否则 searchOn = stripVisible && !searchBar.isHidden = false，
        // 布局再次把搜索栏强制隐藏，聚焦就给了一个看不见的控件
        if !stripVisible {
            stripVisible = true
            UserDefaults.standard.set(true, forKey: "showFilmstrip")
            stripToggle.state = .on
        }
        searchBar.isHidden = false
        searchToggle.state = .on
        viewDidLayout()
        DispatchQueue.main.async { [weak self] in
            self?.view.window?.makeFirstResponder(self?.searchField)
            self?.searchField.selectText(nil)
        }
    }

    private func closeSearch() {
        searchBar.isHidden = true
        searchToggle.state = .off
        searchField.stringValue = ""
        searchQuery = ""
        // Esc/取消收起搜索时同步复位底栏，否则「搜索「q」— N 个结果」会一直残留（GUI 实测）
        hintLabel.stringValue = Self.defaultHint
        hintLabel.textColor = NSColor(calibratedWhite: 0.38, alpha: 1)
        viewDidLayout()
        rebuildStripEntries()
        view.window?.makeFirstResponder(canvas)
    }

    /// 其他地方想唤起搜索（⌘F / keyDown 全局处理）走这个，不走 toggleSearch
    private func activateSearch() {
        if searchBar.isHidden { openSearch() }
        view.window?.makeFirstResponder(searchField)
        searchField.selectText(nil)
    }

    /// NSSearchField 每次按键会触发
    func controlTextDidChange(_ obj: Notification) {
        guard obj.object as AnyObject === searchField else { return }
        let new = searchField.stringValue
        if new == searchQuery { return }
        searchQuery = new
        // N5：计数直接用本次重建返回的过滤结果，不再重复过滤
        let matches = rebuildStripEntries()
        // 底栏提示「找到 N 个」（空搜索就清掉）
        let trimmed = new.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            let total = matches?.count ?? 0
            hintLabel.stringValue = "搜索「\(trimmed)」— \(total) 个结果"
            hintLabel.textColor = NSColor(calibratedWhite: 0.55, alpha: 1)
        } else {
            hintLabel.stringValue = Self.defaultHint
            hintLabel.textColor = NSColor(calibratedWhite: 0.38, alpha: 1)
        }
    }

    /// Esc 收起、Enter 让 first responder 回到画布（开始看图）
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            closeSearch(); return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            view.window?.makeFirstResponder(canvas); return true
        }
        return false
    }

    @objc func fitWindow() { canvas.fitToWindow() }

    /// 切换「适配 / 填满」：填满时铺满画布、超出裁切，可拖动查看
    @objc func toggleFillMode() {
        fillWindow.toggle()
        UserDefaults.standard.set(fillWindow, forKey: "fillWindow")
        fillToggle.state = fillWindow ? .on : .off
        updateFillToggleTitle()
        canvas.fillMode = fillWindow
        compareCanvas.fillMode = fillWindow
        canvas.fitToWindow()
        if compareOn { compareCanvas.fitToWindow() }
    }

    private func updateFillToggleTitle() {
        fillToggle.title = fillWindow ? "填满" : "适配"
    }

    @objc func actualSize() { canvas.setActualSize() }

    @objc func zoomIn() { canvas.zoom(by: 1.25) }

    @objc func zoomOut() { canvas.zoom(by: 0.8) }

    @objc func rotateClockwise() {
        guard let cg = canvas.cgImage,
              let rotated = PhotoCore.rotateCGImage(cg, clockwise: true) else { return }
        let size = NSSize(width: CGFloat(rotated.width) / backingScale,
                          height: CGFloat(rotated.height) / backingScale)
        canvas.replaceImage(NSImage(cgImage: rotated, size: size), cg: rotated)
    }

    @objc func toggleInfo() {
        infoPanel.isHidden.toggle()
        viewDidLayout()
    }

    @objc func toggleFullScreen() {
        view.window?.toggleFullScreen(nil)
    }

    @objc func nextImage() {
        guard !urls.isEmpty else { return }
        showImage(at: min(currentIndex + 1, urls.count - 1))
    }

    @objc func previousImage() {
        guard !urls.isEmpty else { return }
        showImage(at: max(currentIndex - 1, 0))
    }

    func filmstrip(_ strip: FilmstripView, didSelect index: Int) {
        showImage(at: index)
    }

    func filmstrip(_ strip: FilmstripView, didToggleGroup path: String) {
        if collapsedGroups.contains(path) {
            collapsedGroups.remove(path)
        } else {
            collapsedGroups.insert(path)
        }
        UserDefaults.standard.set(Array(collapsedGroups), forKey: "collapsedGroups")
        rebuildStripEntries()
    }

    // MARK: 删除（废纸篓）

    /// 图库身份：每次 setImages 切换时换一个，异步回收回调靠它判断结果属于哪一代
    private var galleryID = UUID()

    /// 撤销栈：同一图库内多步 LIFO；失败时记录保留（解决冲突后可重试）。
    /// 记录类型与栈语义在 Core.TrashStack，竞态时序由 Tests 第 9.3 组锁定。
    private var trashStack = TrashStack()

    /// ⌫ / 菜单入口：删除当前显示的图片（与右键同一套确认框）
    @objc func trashCurrentImage() {
        guard urls.indices.contains(currentIndex) else {
            showTransientHint("没有可删除的图片")
            return
        }
        filmstrip(strip, didRequestTrash: currentIndex)
    }

    func filmstrip(_ strip: FilmstripView, didRequestTrash index: Int) {
        guard urls.indices.contains(index), let window = view.window else { return }
        let url = urls[index]
        let alert = NSAlert()
        alert.messageText = "将「\(url.lastPathComponent)」移到废纸篓？"
        alert.informativeText = "文件进入废纸篓，可在访达中恢复。"
        alert.addButton(withTitle: "移到废纸篓")
        alert.addButton(withTitle: "取消")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            self?.trash(url: url, index: index)
        }
    }

    /// 走系统回收站接口（可恢复），不用 unlink
    private func trash(url: URL, index: Int) {
        let sourceGalleryID = galleryID
        NSWorkspace.shared.recycle([url]) { [weak self] recycled, error in
            DispatchQueue.main.async {
                guard let self else { return }
                // 图库已切换：旧结果不再写入当前状态
                guard self.galleryID == sourceGalleryID else { return }
                if let error {
                    self.present(error, what: "移到废纸篓失败")
                    return
                }
                guard let trashURL = recycled[url] else {
                    self.showTransientHint("移到废纸篓失败：系统未返回废纸篓位置")
                    return
                }
                let record = TrashRecord(original: url, trash: trashURL,
                                         index: index, galleryID: sourceGalleryID)
                self.trashStack.append(record)
                #if DEBUG
                DragLog.write("回收完成 原路径=\(url.path) 废纸篓位置=\(trashURL.path)")
                #endif
                self.removeFromList(url: url,
                                    hint: "已移到废纸篓：\(url.lastPathComponent)（⌘Z 可撤销）")
            }
        }
    }

    @objc func undoTrash(_ sender: Any?) {
        // 只撤销当前图库的记录（栈可能被旧图库遗留项填满）
        guard let position = trashStack.latestPosition(in: galleryID) else {
            showTransientHint("没有可撤销的删除")
            return
        }
        let record = trashStack.record(at: position)
        guard FileManager.default.fileExists(atPath: record.trash.path) else {
            // 文件不在废纸篓：记录已不可恢复，此时才移除
            trashStack.remove(at: position)
            showTransientHint("撤销失败：废纸篓里已找不到该文件")
            return
        }
        do {
            try FileManager.default.moveItem(at: record.trash, to: record.original)
        } catch {
            present(error, what: "撤销失败")
            return   // 关键：失败时保留记录，用户解决冲突后可重试
        }
        trashStack.remove(at: position)
        strip.invalidateThumbnail(url: record.original)
        let at = min(record.index, urls.count)
        urls.insert(record.original, at: at)
        reloadLists()
        showImage(at: at)
        showTransientHint("已撤销：\(record.original.lastPathComponent) 已放回原处")
    }

    /// 文件被外部移走/删除后，从列表剔除，避免留下打不开的条目
    func filmstrip(_ strip: FilmstripView, didFinishDragging url: URL, operation: NSDragOperation) {
        switch PhotoCore.dragIntent(for: operation) {
        case .recycle:
            // 废纸篓只把 .delete 回传：真正的回收必须由源应用执行（1.8 丢到这里导致「拖进废纸篓没反应」）
            #if DEBUG
            DragLog.write("收到 .delete：由本应用执行回收 \(url.lastPathComponent)")
            #endif
            guard let index = urls.firstIndex(of: url) else { return }
            guard FileManager.default.fileExists(atPath: url.path) else {
                // 目标已把文件搬走：只清理列表
                removeFromList(url: url, hint: "文件已不在原位置：\(url.lastPathComponent)")
                return
            }
            trash(url: url, index: index)
        case .verifyLater:
            // 拖到访达文件夹是异步搬移：稍等再校验原路径
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self else { return }
                guard self.urls.contains(url) else { return }
                guard !FileManager.default.fileExists(atPath: url.path) else { return }
                self.removeFromList(url: url, hint: "文件已不在原位置：\(url.lastPathComponent)")
            }
        case .none:
            break
        }
    }

    /// 回到前台时全量校验一次：外部移动/删除的照片不再留在列表里
    func pruneMissingImages() {
        let missing = urls.filter { !FileManager.default.fileExists(atPath: $0.path) }
        guard !missing.isEmpty else { return }
        for url in missing { urls.removeAll { $0 == url } }
        reloadLists()
        if urls.isEmpty {
            currentIndex = 0
            strip.selectedIndex = -1
            nameLabel.stringValue = ""
            indexLabel.stringValue = "0 / 0"
            canvas.showMessage("列表已空")
        } else {
            showImage(at: min(currentIndex, urls.count - 1))
        }
        let names = missing.map { $0.lastPathComponent }.joined(separator: "、")
        showTransientHint("已移出列表（文件不存在）：\(names)")
    }

    /// 列表结构变化后同步胶片栏、分组、对比下拉与窗口状态
    private func reloadLists() {
        // N7：先记下对比栏当前身份，重建后按 URL 归位，避免删一张图就把右栏重置
        let oldCompareIndex = compareIndex
        let previousCompareURL = compareCanvas.currentURL
        strip.urls = urls
        rebuildStripEntries()
        comparePicker.removeAllItems()
        comparePicker.addItems(withTitles: urls.map { $0.lastPathComponent })

        guard let newCompareIndex = compareIndexAfterMutation(
            oldIndex: oldCompareIndex,
            previousURL: previousCompareURL,
            updatedURLs: urls
        ) else {
            // oldIndex < 0：对比栏是列表外拖入的图片（或从未开启），保持画布不动
            compareIndex = -1
            comparePicker.select(nil)
            return
        }
        compareIndex = newCompareIndex
        if newCompareIndex >= 0 {
            comparePicker.selectItem(at: newCompareIndex)
            // 按身份找回时右栏仍是同一张图，不重载以免闪烁；仅旧图消失、夹取到邻图时才刷新
            let newURL = urls[newCompareIndex]
            if previousCompareURL?.standardizedFileURL != newURL.standardizedFileURL {
                showCompare(at: newCompareIndex)
            }
        } else {
            comparePicker.select(nil)
            // -1 只可能来自「原对比图在列表内 + 新列表为空」（oldIndex < 0 的外部对比走上面的 nil 分支保留画面）。
            // 此时对比对象已随最后一张图删除，退出对比模式并收起右栏，避免画布与标题残留已删图片（GUI 实测确认）
            if urls.isEmpty { teardownCompareForEmptyLibrary() }
        }
    }

    /// 空库时的对比模式收尾：复位开关/下拉/标题并隐藏右栏；下次开启对比时按新图库重新初始化
    private func teardownCompareForEmptyLibrary() {
        compareOn = false
        compareIndex = -1
        compareToggle.state = .off
        comparePicker.select(nil)
        comparePicker.isHidden = true
        compareLabel.stringValue = ""
        viewDidLayout()
    }

    private func removeFromList(url: URL, hint: String) {
        guard let index = urls.firstIndex(of: url) else { return }
        let before = urls.count
        galleryGeneration.bump()
        loadToken = UUID()
        urls.remove(at: index)
        reloadLists()
        showTransientHint(hint)
        guard !urls.isEmpty else {
            currentIndex = -1
            strip.selectedIndex = -1
            nameLabel.stringValue = ""
            indexLabel.stringValue = "0 / 0"
            canvas.showMessage("列表已空")
            return
        }
        showImage(at: PhotoCore.indexAfterRemoving(index, from: before) ?? 0)
    }

    private func present(_ error: Error, what: String) {
        let alert = NSAlert()
        alert.messageText = what
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "好")
        if let window = view.window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    // MARK: 键盘

    func handleGlobalKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else {
            return false
        }
        // 文本视图拿到焦点时把按键让回去（信息面板可选中复制，⌫ 不该变成删除图片）
        if view.window?.firstResponder is NSText { return false }
        return handleKey(event)
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        // 搜索展开时 Esc 优先收起搜索，再全屏退出
        if event.keyCode == 53, !searchBar.isHidden {
            closeSearch(); return true
        }
        // ⌘F：唤起搜索（与单键 F「适配窗口」区分）
        if event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "f" {
            activateSearch(); return true
        }
        switch event.keyCode {
        case 123: previousImage(); return true
        case 124: nextImage(); return true
        // ⌫（51）/ 笔记本键盘的 Forward Delete（117）
        case 51, 117:
            trashCurrentImage()
            return true
        case 53:
            if view.window?.styleMask.contains(.fullScreen) == true {
                view.window?.toggleFullScreen(nil)
                return true
            }
            return false
        default: break
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case " ":
            if canvas.isFitted { canvas.setActualSize() } else { canvas.fitToWindow() }
            return true
        case "f", "9": canvas.fitToWindow(); return true
        case "0", "1": canvas.setActualSize(); return true
        case "+", "=": canvas.zoom(by: 1.25); return true
        case "-", "_": canvas.zoom(by: 0.8); return true
        case "r": rotateClockwise(); return true
        case "i": toggleInfo(); return true
        case "l": toggleFilmstrip(); return true
        default: return false
        }
    }
}

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    let viewer = ViewerController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 拖拽内容自检：只打印、不开窗口
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--dump-drag"),
           index + 1 < CommandLine.arguments.count {
            DragDump.run(path: CommandLine.arguments[index + 1])
            NSApp.terminate(nil)
            return
        }
        DragLog.reset()
        #endif
        buildMenu()

        // 不再使用 fullSizeContentView，内容区自动避开左上角红绿灯按钮
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 920),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        window.title = appVersion.isEmpty ? "Photo Lens" : "Photo Lens \(appVersion)"
        // 系统标题是统一字号，做不到「应用名大、版本号小」——隐藏系统标题，
        // 在标题栏放自绘富文本标签：应用名 13pt 粗体 + 版本号 11pt 灰色
        window.titleVisibility = .hidden
        if let titlebar = window.standardWindowButton(.closeButton)?.superview {
            let titleText = NSMutableAttributedString(string: "Photo Lens ", attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: NSColor.labelColor
            ])
            if !appVersion.isEmpty {
                titleText.append(NSAttributedString(string: appVersion, attributes: [
                    .font: NSFont.systemFont(ofSize: 11, weight: .regular),
                    .foregroundColor: NSColor.secondaryLabelColor
                ]))
            }
            let titleLabel = NSTextField(labelWithAttributedString: titleText)
            titleLabel.sizeToFit()
            titleLabel.frame.origin = NSPoint(
                x: (titlebar.bounds.width - titleLabel.frame.width) / 2,
                y: (titlebar.bounds.height - titleLabel.frame.height) / 2)
            titleLabel.autoresizingMask = [.minXMargin, .maxXMargin]
            titlebar.addSubview(titleLabel)
        }
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(calibratedWhite: 0.055, alpha: 1)
        window.appearance = NSAppearance(named: .darkAqua)
        window.minSize = NSSize(width: 760, height: 540)
        window.contentViewController = viewer
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // 拖到访达/废纸篓或外部改名后，回到本应用时把失效条目剔掉
            self?.viewer.pruneMissingImages()
        }

        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, NSApp.keyWindow === self.window else { return event }
            return self.viewer.handleGlobalKey(event) ? nil : event
        }

        let args = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-") }
        if !args.isEmpty {
            openPaths(Array(args))
        }

        // 自检用：把窗口内容渲染成 PNG 后退出（不参与日常使用）
        #if DEBUG
        if let snapshotPath = ProcessInfo.processInfo.environment["PHOTOLENS_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                self.writeSnapshot(to: snapshotPath)
                NSApp.terminate(nil)
            }
        }
        #endif
    }

    #if DEBUG
    private func writeSnapshot(to path: String) {
        guard let contentView = window.contentView,
              let rep = contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds) else { return }
        contentView.cacheDisplay(in: contentView.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: path))
    }
    #endif

    func application(_ application: NSApplication, open urls: [URL]) {
        openPaths(urls.map { $0.path })
    }

    private func openPaths(_ paths: [String]) {
        var folders: [URL] = []
        var files: [URL] = []
        for path in paths {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { continue }
            let url = URL(fileURLWithPath: path)
            if isDirectory.boolValue { folders.append(url) } else { files.append(url) }
        }
        if let folder = folders.first {
            viewer.loadFolder(folder)
        } else if !files.isEmpty {
            viewer.loadFiles(files)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // MARK: - 设为默认图片查看器

    /// 与 Info.plist 的 CFBundleDocumentTypes 保持一致；avif 在部分 SDK 里没有静态成员，按标识符兜底
    private static let documentTypes: [UTType] = {
        var types: [UTType] = [.jpeg, .png, .heic, .heif, .tiff, .gif, .bmp, .webP]
        if let avif = UTType("public.avif") ?? UTType(filenameExtension: "avif") { types.append(avif) }
        return types
    }()

    /// macOS 12+ 的官方通道是 NSWorkspace.setDefaultApplication；
    /// 旧的 LSSetDefaultRoleHandlerForContentType 在 macOS 27 上返回 noErr 却不生效，别用
    @objc private func setAsDefaultViewer() {
        let appURL = Bundle.main.bundleURL
        let bundleID = Bundle.main.bundleIdentifier
        let types = Self.documentTypes
        Task { @MainActor in
            for type in types {
                // 单个类型设置失败不中断；macOS 还可能静默拒绝（不 throw 但不生效），
                // 因此最终结果一律以下方读回的 handler 为准（N4）
                try? await NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: type)
            }
            // 以实际读回的 handler 为准，不以 API 返回值/抛错为准
            let applied = types.filter {
                LSCopyDefaultRoleHandlerForContentType($0.identifier as CFString, LSRolesMask.all)?
                    .takeRetainedValue() as String? == bundleID
            }
            self.reportDefaultViewerResult(applied: applied, total: types.count)
        }
    }

    private func reportDefaultViewerResult(applied: [UTType], total: Int) {
        let appliedIDs = Set(applied.map { $0.identifier })
        let names = applied.compactMap { $0.preferredFilenameExtension?.uppercased() }
        let alert = NSAlert()
        if applied.count == total {
            alert.messageText = "已设为默认看图工具"
            alert.informativeText = "现在双击 \(names.joined(separator: "、")) 文件会直接用 Photo Lens 打开。"
            alert.alertStyle = .informational
        } else {
            alert.messageText = "系统没有接受全部修改"
            // 缺失明细与标题分支用同一套读回判据，不会再出现「未生效：无」却判失败的矛盾（N4）
            let missingIDs = missingDefaultTypeIDs(
                allIDs: Self.documentTypes.map { $0.identifier }, appliedIDs: appliedIDs)
            let missing = Self.documentTypes
                .filter { missingIDs.contains($0.identifier) }
                .compactMap { $0.preferredFilenameExtension?.uppercased() }
            alert.informativeText = """
            已生效：\(names.isEmpty ? "无" : names.joined(separator: "、"))
            未生效：\(missing.isEmpty ? "无" : missing.joined(separator: "、"))

            可以手动设置：在访达里右键任一图片 →「显示简介」→「打开方式」选 Photo Lens → 点「全部更改」。
            """
            alert.alertStyle = .warning
        }
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    private func buildMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        let about = NSMenuItem(title: "关于 Photo Lens",
                               action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                               keyEquivalent: "")
        about.target = NSApp
        appMenu.addItem(about)
        appMenu.addItem(NSMenuItem.separator())
        let setDefault = NSMenuItem(title: "设为默认看图工具",
                                    action: #selector(setAsDefaultViewer),
                                    keyEquivalent: "")
        setDefault.target = self
        appMenu.addItem(setDefault)
        appMenu.addItem(NSMenuItem.separator())
        let hide = NSMenuItem(title: "隐藏 Photo Lens", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        hide.target = NSApp
        appMenu.addItem(hide)
        let quit = NSMenuItem(title: "退出 Photo Lens", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        appMenu.addItem(quit)
        appItem.submenu = appMenu

        let fileItem = NSMenuItem()
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "文件")
        add(to: fileMenu, title: "打开文件夹…", action: #selector(ViewerController.chooseFolder), key: "o")
        add(to: fileMenu, title: "打开图片…", action: #selector(ViewerController.chooseFiles), key: "O")
        add(to: fileMenu, title: "移到废纸篓…", action: #selector(ViewerController.trashCurrentImage), key: "\u{8}")
        add(to: fileMenu, title: "撤销移到废纸篓", action: #selector(ViewerController.undoTrash(_:)), key: "z")
        fileItem.submenu = fileMenu

        let viewItem = NSMenuItem()
        mainMenu.addItem(viewItem)
        let viewMenu = NSMenu(title: "视图")
        add(to: viewMenu, title: "显示/隐藏列表", action: #selector(ViewerController.toggleFilmstrip), key: "l")
        add(to: viewMenu, title: "适合窗口", action: #selector(ViewerController.fitWindow), key: "9")
        add(to: viewMenu, title: "实际大小", action: #selector(ViewerController.actualSize), key: "0")
        add(to: viewMenu, title: "放大", action: #selector(ViewerController.zoomIn), key: "+")
        add(to: viewMenu, title: "缩小", action: #selector(ViewerController.zoomOut), key: "-")
        add(to: viewMenu, title: "顺时针旋转", action: #selector(ViewerController.rotateClockwise), key: "r")
        add(to: viewMenu, title: "图片信息", action: #selector(ViewerController.toggleInfo), key: "i")
        viewMenu.addItem(NSMenuItem.separator())
        add(to: viewMenu, title: "进入全屏", action: #selector(ViewerController.toggleFullScreen), key: "f", modifiers: [.command, .control])
        add(to: viewMenu, title: "上一张", action: #selector(ViewerController.previousImage), key: "[")
        add(to: viewMenu, title: "下一张", action: #selector(ViewerController.nextImage), key: "]")
        viewItem.submenu = viewMenu

        NSApp.mainMenu = mainMenu
    }

    private func add(to menu: NSMenu, title: String, action: Selector, key: String, modifiers: NSEvent.ModifierFlags = []) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers.isEmpty ? [.command] : modifiers
        item.target = viewer
        menu.addItem(item)
    }
}

// MARK: - 启动

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
