# 更新记录

版本号遵循软件正式名称，形如 `PhotoLens-1.6`。本文件是更新记录的唯一来源，README 的「更新记录」章节只留一行指向这里，不再复制内容。

## 版本 ↔ Git tag / 发布

| 版本 | Git tag | Gitee Release | 功能提交 | 日期 |
| --- | --- | --- | --- | --- |
| 1.8.7 | `PhotoLens-1.8.7` | [已发布](https://gitee.com/Finn-Wangfei/photolens/releases/tag/PhotoLens-1.8.7)，附 `PhotoLens-1.8.7-universal.zip`；[GitHub Release](https://github.com/Finn-Fei/photolens/releases/tag/PhotoLens-1.8.7) | `c38e5f0` | 2026-12-19 |
| 1.8.6 | `PhotoLens-1.8.6` | 待发布 | `b1c6c3d` | 2026-12-08 |
| 1.8.5 | `PhotoLens-1.8.5` | [已发布](https://gitee.com/Finn-Wangfei/photolens/releases/tag/PhotoLens-1.8.5)，附 `PhotoLens-1.8.5-universal.zip` | `6d92f2b` | 2026-12-01 |
| 1.8.4 | `PhotoLens-1.8.4` | [已发布](https://gitee.com/Finn-Wangfei/photolens/releases/tag/PhotoLens-1.8.4)，附 `PhotoLens-1.8.4-universal.zip` | `23b78d5` | 2026-11-23 |
| 1.8.3 | `PhotoLens-1.8.3` | [已发布](https://gitee.com/Finn-Wangfei/photolens/releases/tag/PhotoLens-1.8.3)，附 `PhotoLens-1.8.3-universal.zip` | `68dc6bf` | 2026-11-10 |
| 1.8.2 | `PhotoLens-1.8.2` | [已发布](https://gitee.com/Finn-Wangfei/photolens/releases/tag/PhotoLens-1.8.2)，附 `PhotoLens-1.8.2-universal.zip` | `7b168bf` | 2026-11-07 |
| 1.8 / 1.7 | 无 tag | 无独立 Release | `7b168bf` | 2026-11-07 |
| 1.6 | `PhotoLens-1.6` | 已发布，附 `PhotoLens-1.6-universal.zip` | `75013d5` | 2026-11-06 |
| 1.5 | `PhotoLens-1.5` | 已发布，附 `PhotoLens-1.5-universal.zip` | `382a336` | 2026-11-06 |
| 1.4 | `PhotoLens-1.4` | 已发布，附 `PhotoLens-1.4-universal.zip` | `740fdde` | 2026-11-06 |
| 1.3 | `PhotoLens-1.3` | 已发布，附 `PhotoLens-1.3-universal.zip` | `2270774` | 2026-11-06 |
| 1.2 | `PhotoLens-1.2` | 已发布，附 `PhotoLens-1.2-universal.zip` | `6e4c1f3` | 2026-11-06 |
| 1.1.3 | `PhotoLens-1.1.3` | 已发布，附 `PhotoLens-1.1.3-universal.zip` | `bfadd1d` | 2026-11-06 |
| 1.1.2 | `PhotoLens-1.1.2` | 已发布，附 `PhotoLens-1.1.2-universal.zip` | `36dfcbb` | 2026-11-06 |
| 1.1.1 | `PhotoLens-1.1.1` | 已发布，附 `PhotoLens-1.1.1-universal.zip` | `a32c261` | 2026-11-06 |
| 1.1 | `PhotoLens-1.1` | 已发布，附 `PhotoLens-1.1-universal.zip` | `9c2b9d9` | 2026-11-06 |
| 1.0 | `PhotoLens-1.0` | **无 Release**（Gitee Release 从 1.1 起，共 11 个） | `e94013d` | 2026-11-06 |

> 1.7 / 1.8 的改动从未单独提交，全部并入 `7b168bf`（1.8.2）；因此没有独立 tag 与 Release。
> 1.0 有 tag 与发布说明，但当时未在 Gitee 建 Release，是唯一「有 tag 无 Release」的版本。

防漂移：`./check-release.sh` 校验 Info.plist / CHANGELOG 首条 / README / 最新 tag 四者版本一致，不一致则以非零码退出。

## PhotoLens-1.8.7 — 2026-12-19

**状态**：已发布（2026-12-19）。159 项单测、universal release 构建与针对 N5 / N7 / N8 的 GUI 抽查（含一轮「发现问题 → 修复 → 重建 → GUI 复验」）全部通过；提交 `c38e5f0` 与附注 tag `PhotoLens-1.8.7` 已推送 Gitee / GitHub，两平台 Release 均已上传同一个 universal.zip 并校验下载字节一致，本机 `/Applications` 已覆盖安装 1.8.7 并启动核对。发布落地证据见本节末「发布落地记录」。

**触发**：收口 1.8.6 复审延后的 N4 / N5 / N7 / N8 四项，并把世代与撤销身份模型从 UI 层下沉为 Core 纯类型。

### 修复
- **N4 · 默认看图工具结果自相矛盾（失败标题搭配「未生效：无」）**
  - 删除按 `setDefaultApplication` 抛错收集 `refused` 的判定路径：系统可能静默拒绝（不 throw，但读回的 handler 仍不是本应用），旧路径在静默拒绝时拿不到任何错误项。
  - 新增 Core 纯函数 `missingDefaultTypeIDs(allIDs:appliedIDs:)`：以 `LSCopyDefaultRoleHandlerForContentType` 读回的实际 handler 集合为唯一判据做差集，未生效类型按候选顺序完整列出；逐个类型的设置调用统一为 `try?`，单项失败不中断后续类型。
- **N5 · 搜索一次按键重复过滤**
  - Core 新增 `groupedEntries(with:matches:collapsed:)` 作为分组构建唯一实现，原 query 入口只计算一次匹配集合后转发；`PhotoLensSearchEntry` 增加 `Equatable` 供等价性断言。
  - `rebuildStripEntries()` 改为返回本次过滤的 `[Int]?`，条目构建、选中归位、底栏「N 个结果」计数共用同一份 matches，删掉 `applySearchSelection` 与搜索回调里的二次 `filteredIndices`。
  - GUI 抽查补修：Esc / 取消按钮关闭搜索时 `closeSearch()` 未复位底栏，「搜索「q」— N 个结果」会一直残留；关闭路径现在恢复默认提示文案与颜色（2026-12-19 GUI 复现并复验通过）。
- **N7 · 列表增删后对比栏被重置为无选中**
  - 新增 Core 纯函数 `compareIndexAfterMutation(oldIndex:previousURL:updatedURLs:)`：对比列表内图片时按 URL 身份在新列表找回（其他图片增删导致索引位移时对比对象不漂移）；对比图自身被删则夹取到邻图；列表删空返回 -1；列表外拖入的对比图（oldIndex < 0）返回 nil，调用方保持外部画面与下拉无选中状态。
  - `reloadLists()` 接入该决策；按身份找回同一文件时不重载右栏以免闪烁，只有落到不同图片时才调用 `showCompare` 刷新。
  - GUI 抽查补修空态收尾：对比模式下把列表删空时，旧实现只清空对比下拉选中，右栏画布与「对比：xxx」标题残留最后一张已删图片（GUI 实测确认）；现在 `reloadLists()` 在 `newCompareIndex == -1`（原对比图在列表内且新列表为空）时调用新增的 `teardownCompareForEmptyLibrary()`，关闭对比开关、隐藏下拉与右栏并清空标题。`oldIndex < 0` 的列表外拖入对比图仍走 `nil` 分支保留画面，既有语义不变。
- **N8 · 打开含上万文件的大目录时主线程同步枚举卡顿**
  - 新增 `enumerationQueue`（userInitiated）与 `folderEnumGeneration` 枚举世代，`PhotoCore.collectImages` 移到后台执行，回主线程经世代校验后落地。
  - 启动会话恢复、`loadFolder`、单图 `loadFiles` 三条入口统一改走 `enumerateImages`；连续打开 A/B、或启动恢复与外部打开事件竞争时，过期枚举结果在落地前作废；`setImages` 落地同时推进枚举世代，作废所有在途枚举。

### 架构改进（行为等价重构 + 竞态语义可测）
- `GenerationCounter`、`KeyedGenerations<Key>`、`TrashRecord`、`TrashStack` 从 main.swift 的内联 `UInt64` 字典与控制器内嵌 struct 提取到 Core.swift，世代与撤销栈语义可做确定性单测；`galleryGeneration`、`ThumbnailStore.generations`、`trashStack` 改为持有这些类型，调用点行为不变。

### 验证（2026-12-19 新鲜取证）
- `./test.sh` 退出码 0：**PASS 159 / FAIL 0**（GUI 补修前后各跑一次；临时日志与 /tmp 夹具已于发布后清理）。第 9 组（世代计数器、按 URL 隔离的 KeyedGenerations、TrashStack 多步 LIFO 与 galleryID 跨图库隔离、撤销失败保留记录契约）与第 15 组（N4 静默拒绝差集；N5 双入口在 5 个查询 × 4 种折叠集合下 entries/total 完全等价共 40 条断言；N7 身份跟随 / 被删夹取 / 删空 / 外部图 / 越界 / 撤销恢复六种情形）全绿。
- `./build.sh --release` 退出码 0：arm64 + x86_64 编译、lipo 合成通用二进制、生成图标、ad-hoc 签名全部成功，编译输出未见 warning。`dist/PhotoLens-1.8.7-universal.zip`（1,393,430 字节，19:32 随补修重建）`unzip -t` 无错误；用 `ditto -x -k` 解压后 `codesign -vvv --deep --strict` 校验 valid、无字面 `._*` 残留（Info-ZIP `unzip` 会解出 AppleDouble 文件触发 strict 封印告警，属解压工具差异；本包与 1.8.5 / 1.8.6 同为 `ditto -c -k` 产物）。包内 `CFBundleShortVersionString` 读回为 `1.8.7`，通用二进制含 x86_64 / arm64，sha256 `f16fb62c0da3d8a40146070ab74fe5cddfc3d13de2616722de4eebe737cf09c2`。
- GUI 运行时抽查（临时夹具 `/tmp/pl_guitest`：8 张 JPG / PNG / HEIC，含中文文件名与子目录；补修前实例 PID 54859 / windowId 1027，补修后实例 PID 61410 / windowId 1375，均直接执行包内二进制锁定构建版本）：
  - **N8 已实测**：启动即完成枚举，左侧 8 张缩略图全部渲染，JPG / PNG / HEIC、中文文件名与子目录混合加载正常（仅 8 张规模；万级文件目录的耗时与取消竞争未做压力实测）。
  - **N5 已实测**：搜索 `cherry` 实时显示「搜索「cherry」— 2 个结果」且胶片栏只剩 2 张；`樱花` 显示「1 个结果」；真实退格删空后底栏恢复默认提示。补修后实测 Esc 关闭搜索时底栏立即恢复默认文案，不再残留计数。
  - **N7 已实测**：对比目标选为末尾 `樱花-01.jpg`（下拉 index 6）后删除其前方图片，下拉选中与「对比：樱花-01.jpg」标签按 URL 身份保持（索引随删除位移至 5），截图可见左主图（cherry-01）/ 右对比图（樱花）双栏；连续删除过程中对比目标持续跟随直至 `1 / 1`。删空路径在补修前复现右栏僵尸残留（截图取证），补修后删空自动退出对比模式：对比 checkbox 归 0、对比下拉与「对比：」标签消失、主区单独显示「列表已空」（截图复验）。随后经「文件 → 撤销移到废纸篓」8 次 LIFO 撤销，8 个文件全部还原（磁盘 Glob 逐一核实），计数恢复 `1 / 8`，对比模式可重新开启并正常选择。
  - **N4 仅入口实测**：Photo Lens 应用菜单中「设为默认看图工具」菜单项存在且可打开；未代点最终执行（会真实改写系统 UTI 处理器），判定逻辑由第 15 组 `missingDefaultTypeIDs` 单测覆盖。

### 已知限制 / 未覆盖边界
- **搜索的键盘闭环不完整（1.8.6 既有行为，经与 `HEAD` 逐行比对确认非 1.8.7 回归，本次不改）**：搜索输入中按回车只把焦点移回画布，不提交当前高亮的匹配项；随后 ← / → 经 `handleGlobalKey` 在**未过滤的完整 `urls`** 上移动，而胶片栏仍只显示 matches，主画面与胶片栏会暂时脱节（清空或关闭搜索后恢复一致）。鼠标点选匹配缩略图的主路径正常。建议后续版本实现「回车提交高亮匹配 + 方向键在 matches 内导航」并补纯函数测试。
- N8 仅验证 8 张夹具的端到端冒烟，万级文件目录的后台枚举耗时、内存与世代取消竞争未做压力实测。
- N7 列表外拖入对比图（`oldIndex < 0`）的画面保留语义、N4 系统是否接受全部 UTI 写入，仅由单测与静态走查保证，未做对应 GUI / 系统设置实测。
- 静态走查另发现一处相邻边界（未运行时复现）：对比模式开启时经「打开图片」切换到仅含 1 张图片的新图库，`setImages` 不重置对比栏，右栏可能保留旧图库画面；同一图库内删到剩 1 张时 N7 夹取正常（已 GUI 实测）。

### 发布落地记录（2026-12-19，逐项授权后执行）

- Git：`git push origin main PhotoLens-1.8.7` 直连 Gitee 成功（`b1c6c3d..c38e5f0`，新 tag）；GitHub 直连超时，经 `https://gh-proxy.com/` 前缀配合钥匙串 github.com 凭据推送成功，两远端 `main` 与 tag 均在 `c38e5f0`。
- Gitee Release：id 1479822，[发布页](https://gitee.com/Finn-Wangfei/photolens/releases/tag/PhotoLens-1.8.7)，附件 `PhotoLens-1.8.7-universal.zip` 经 attach_files API 上传（HTTP 201，1,393,430 字节）。
- GitHub Release：id 489048857，[发布页](https://github.com/Finn-Fei/photolens/releases/tag/PhotoLens-1.8.7)，附件同名同大小（HTTP 201；公开 API 可见，非 draft / prerelease）。
- 制品下载校验：Gitee 发布链接实际下载回的 zip 计算 sha256 与本地一致（`f16fb62c0da3d8a40146070ab74fe5cddfc3d13de2616722de4eebe737cf09c2`），`cmp` 与 dist 原包字节相同；GitHub 发布链接范围请求返回 206 且头四字节为 `PK\x03\x04`。
- 安装：旧 `/Applications/PhotoLens.app`（1.8.3，2026-11-10）先移至废纸篓 `~/.Trash/PhotoLens-1.8.3-20261219-195459.app`（可恢复），再 `ditto -x -k` 安装 1.8.7；安装后 `codesign --verify --deep --strict` 通过，运行进程路径为 `/Applications/PhotoLens.app/Contents/MacOS/PhotoLens`，AX 窗口标题为「Photo Lens 1.8.7」（windowId 1598，空库态显示「没有打开图片」）。

## PhotoLens-1.8.6 — 2026-12-08

**触发**：完整复审报告（4 严重 8 一般 6 建议），首次引入图库世代与 URL 身份不变量。

### 修复
- **S1 · P0：异步加载回填错图库/空列表 + 另存写错图**
  - 新增 `galleryGeneration`：`setImages` / `removeFromList` 时递增，异步回调三重校验（世代 + 索引 + URL + token）全部成立才写回
  - CanvasView 加 `decodedURL` 属性：像素就绪前为 nil，只有 `present` 成功才设；`saveAs` 必须 `decodedURL != nil && currentURL == decodedURL`（异步窗口期 guard）
  - `removeFromList` 删空时 `currentIndex = -1` + `canvas.showMessage("列表已空")`，确保旧回调即使绕过世代校验也没地方写
- **S2 · P0：隐藏列表后 ⌘F 抢焦点给隐藏控件**：`openSearch()` 前置检查 `!stripVisible`，自动恢复 `stripVisible = true` + 保存状态 + 按钮状态 + `viewDidLayout()`，再开搜索栏 + 聚焦
- **S3 · P0：撤销失败丢记录 + 异步回收回调跨图库写错索引**
  - 新增 `galleryID: UUID`：每次 `setImages` 换一个；`trash()` 里先 capture `sourceGalleryID`，异步回收回调 guard `self.galleryID == sourceGalleryID`，不成立就静默丢弃
  - `TrashRecord` struct 带 `galleryID` 字段；`undoTrash` 用 `lastIndex(where: galleryID == galleryID)` 找当前图库最新记录
  - 失败保留：`undoTrash` 在 `moveItem` 失败时 **return 但不移除记录**，用户解决冲突后可重试
  - 不可恢复才移除：废纸篓文件不存在时（用户手动删了）才 remove 记录
- **N1 · P1：ThumbnailStore invalidate 后旧任务仍写回**
  - 新增 `generations: [URL: UInt64]`：`invalidate(url:)` 递增对应 URL 的世代；后台任务完成前 guard `self.generations[url] == generation`，不成立则丢弃结果 + 通知等待者重绘
  - `reset()` 也遍历所有键递增，让全量清空后旧任务自然失效
  - invalidate/reset 现在主动通知 pending waiters（原来 waiters 会卡住直到超时）
- **N3 · P1：collectImages 过度跳过所有符号链接**
  - 撤回上一轮「所有符号链接 skipDescendants」的过度修复
  - 修正为：只对**符号链接目录** skipDescendants（避免环）；**符号链接文件**纳入图库按扩展名判断
  - 普通条目加 `isRegularFile == true` guard（排除名为 `xxx.png` 的目录）
  - Foundation 默认枚举本就不会追随目录软链成环；本轮修复解决了软链图片丢失的同时保留了环防护
- **N2 · P2：ImageCache key 只含 path+scale，同路径覆写显示旧图**：key 加入 `contentModificationDate` (ms) + `fileSize`；外部覆写后 mtime 变 → 旧 key 自动失效 → 重新加载
- **N9 · P2：搜索 firstResponder 判断用 NSSearchField 类型**：AppKit 实际 firstResponder 是 field editor（NSTextView），`searchField.currentEditor() != nil` 更准确

### 架构改进
- 异步状态统一加世代模型：ViewerController 有 `galleryGeneration`（视图身份）+ `galleryID`（撤销栈身份）；ThumbnailStore 有 `generations`（URL 级身份）。三个独立世代分别防错，不交叉污染

### 延后项
- S4 UI 层零测试覆盖（结构性，量大）
- N4 "未生效：无"提示矛盾（触发概率极低）
- N5/N7/N8 重复过滤 / reloadLists 清空对比 / 主线程同步枚举（可后续优化）
- M1-M6 控制器拆分 / 硬编码常量集中 / Swift 6 并发（版本目标）

### 验证
- 单测 71/71；构建零告警；check-release 全绿
- 探针复核（对比上一轮）：`symlinkImageFile included=true`（已修正）；`emptyAfterLoad 空列表不再显示旧图`（世代校验生效）；`openSearch 在 stripVisible=false 时自动恢复`

## PhotoLens-1.8.5 — 2026-12-01

**提交与发布**：审查修复批次；tag `PhotoLens-1.8.5`；Release 附 `PhotoLens-1.8.5-universal.zip`。

**触发**：代码审查（审查报告结论 B+，2 严重 10 一般 6 建议）

### 修复
- **P0 · ⌘F 被「进入全屏」抢占**：菜单项 `key:"f"` 默认 modifierMask = `.command`（即 ⌘F），AppKit 菜单先于事件分发消费快捷键；全屏改 `⌃⌘F` 腾出 ⌘F 独占给搜索
- **P2 · 另存为竞态 + 失败静默**：面板打开前快照 `cgImage`，闭包里用快照而非重新取当前图；`PhotoCore.save` 返回 Bool 检查后用 `NSAlert` 反馈
- **P2 · 撤销只一步 + 跨图库语义错乱**：`lastTrashed` 单槽 → `trashStack` 数组（支持多步 LIFO 撤销）；切换图库时 `trashStack.removeAll()` 清空身份错位
- **P2 · ThumbnailStore.failed 永不清除**：新增 `invalidate(url:)` 方法，`undoTrash` 恢复图片后调用让缩略图重新生成；`reset()` 方法供切换图库时清全部状态
- **P2 · 对比画布缩放变化误重载主图**：删除 `buildCompareCanvas` 回调里从主画布复制过来的 `showImage(at:)` 行
- **P2 · 调试日志进入发布版**：`DragLog` / `DragDump` / `--dump-drag` / `PHOTOLENS_SNAPSHOT` 全部包 `#if DEBUG`；发布版产物零 /tmp 写操作、全零调试入口
- **P3 · 搜索 O(n²) 性能**：`allMatches` 从 `[Int]` 改 `Set<Int>`，`contains` 从 O(n) 降到 O(1)
- **P3 · collectImages 递归无防护**：`FileManager.enumerator` 遍历中遇到符号链接目录时 `skipDescendants()`，避免 symlink loop 卡死
- **N1 · 空匹配注释与实现矛盾**：注释和 CHANGELOG 之前误写「空匹配清空主图」，实际是刻意保留（搜索是视图层过滤器，清空会破坏 currentIndex 解耦设计）；修正文档承认保留主图语义

### 已纳入审查但延后
- 缓存 key 加 `contentModificationDate`（N9）：动 ImageCache 结构，量较大，下一轮单独做
- UI 层零测试覆盖（S2）：属于架构级重构，不在本次修复范围内

### 验证
- 单测 **71/71**（Core.swift 纯函数层，全部通过）
- 构建零告警；快照回归正常；check-release 全绿
- 项目根目录扁平化：PhotoLens/ 中间层文件夹移除，源码+脚本+文档全部平铺在 git 仓库根

## PhotoLens-1.8.4 — 2026-11-23

**提交与发布**：功能提交 `23b78d5`；tag `PhotoLens-1.8.4`；Release 附 `PhotoLens-1.8.4-universal.zip`。

### 新增
- **顶栏搜索按钮 + ⌘F 快捷键**：放大镜图标（`NSImage("magnifyingglass")`）点按切换，列表栏正上方 32pt 搜索行展开/收起；Esc 收起、Enter 让 first responder 回到画布
- **按文件名实时过滤**：大小写不敏感 substring，`urls` 数组本身不动，过滤只改 `entries`（选图/删除/撤销零改动）
- **分组模式保留组头只露匹配项**：无匹配的组完全隐藏，组头 count 只算组内命中的
- **空匹配保留主图 + 底栏提示**「没有匹配『xxx』」，3 秒后恢复默认

### 修复
- **Esc 与全屏冲突**：搜索展开时 Esc 优先收起搜索，收起后再进全屏退出逻辑

### 新增（测试）
- 10 条搜索纯函数单测：大小写不敏感子串、空 query 返回全部、空白 trim、分组+过滤、折叠组、空匹配、空 urls

### 验证
- 单测 **71/71**（原 61 + 新增 10）
- 构建零告警；快照回归正常

## PhotoLens-1.8.3 — 2026-11-10

**提交与发布**：功能提交 `68dc6bf`；tag `PhotoLens-1.8.3`；Release 附 `PhotoLens-1.8.3-universal.zip`。

### 修复
- **高调图曝光被判死**：白底产品图、文档扫描、雪景等大面积高光本是有意为之，原算法把高光占比 > 0.5% 直接顶到 0 分。现在高光侧封顶 4 分、触发阈值提到 2%，不再因白色背景扣光
- **透明像素当成死黑**：去背人像、PNG 图标等 alpha < 26 的像素会被计入暗部占比，把曝光和对比一并拉低；锐度统计还会把透明边界当成边缘。现在透明像素不参与任何统计
- **旋转后画面尺寸变了但只做边界夹取**：顺时针/逆时针旋转后画布宽高互换，原 `transform.clamp()` 用旧尺寸夹取可能保留错误缩放比。改为 `transform.afterImageSizeChange(wasFitted:fillMode:)`——适配状态按新尺寸重新适配，放大状态只做夹取

### 新增（测试）
- 5 条边界回归：高调图曝光不被判死、透明区不计死黑、旋转往返尺寸回归、旋转往返无插值损失、旋转后重新适配不越出视口

### 验证
- 单测 **61/61**（原 56 + 新增 5）
- 构建零告警；快照回归正常

## PhotoLens-1.8.2 — 2026-11-07

**提交与发布**：功能提交 `7b168bf`；tag `PhotoLens-1.8.2`；Release 附 `PhotoLens-1.8.2-universal.zip`。

### 修复
- **拖到废纸篓没有删除（1.8 遗留）**：源应用把 `.delete` 列进允许的操作，系统（废纸篓）协商后回传 `.delete`，但 `draggingSession(_:endedAt:operation:)` 只清理状态、没有执行回收——按 AppKit 的约定，`.delete` 只是"目标同意这次删除"，实际搬运必须由源应用自己做。现在收到 `.delete` 就调用 `NSWorkspace.recycle`（可 ⌘Z 撤销），并从列表顺延选中

### 新增
- **⌫ 删除当前图片**：文件菜单「移到废纸篓…」（⌫ / Forward Delete），与右键同一套确认框；信息面板获得焦点时不拦截按键
- **拖拽诊断日志**：`/tmp/photolens-drag.log` 记录 `mouseDown`、`mouseDragged`（含载荷与拖拽帧）、`willBeginAt`、`movedTo`、`sourceOperationMaskFor`（上下文 + 掩码）、`endedAt`（operation 原始值、含 move/delete、文件是否还在）、回收结果
- **`--dump-drag <图片>` 自检**：不依赖鼠标，把两种写法真实写入独立剪贴板，逐 type 打印值与读回结果

### 验证
- `--dump-drag` 实测：两种写法的类型集合都是 6–8 个原生类型（`public.file-url`、`furl`、`NSFilenamesPboardType`、`Apple URL pasteboard type`、dyn 组），`readObjects(forClasses: [NSURL.self])` 都只读回 1 个原路径 → **载荷不是根因**
- 应用外掩码 `rawValue=49`（copy|move|delete）→ 废纸篓不会显示禁止光标，**掩码不是根因**
- 单测 56/56（新增 5 项：`.delete` → 回收、`.delete+move` → 回收、`.move`/`.copy` → 事后校验、空操作 → 不动作）
- 构建零告警；快照回归正常

## PhotoLens-1.8 — 2026-11-07

**提交与发布**：与 1.7 一起并入功能提交 `7b168bf`（1.8.2），未单独提交；无独立 tag 与 Release。

### 新增
- **列表右键删除**：图片行右键弹出「移到废纸篓」，先弹确认框写明文件名与「文件进入废纸篓，可在访达中恢复」，确认后走系统 `NSWorkspace.recycle`（可恢复，不用 unlink）；删除后刷新列表、分组计数、对比下拉，删的若是当前主图则顺延到下一条（删最后一条退回上一条），列表删空显示「列表已空」
- **删除后撤销**：文件菜单「撤销移到废纸篓」（⌘Z），用回收站返回的真实路径搬回原处并恢复选中；废纸篓里已被清空/改名则明确提示失败，不静默
- **列表项可拖到访达 / 废纸篓**：拖拽源写入文件 URL（Finder 会按移动处理），拖动时显示卡片缩略图预览；应用外允许 `.copy / .move`，应用内仍为 `.copy`（拖进对比栏行为不变）
- **失效条目清理**：拖拽结束 1 秒后校验原路径，文件已被移走则从列表剔除并在底栏提示「文件已不在原位置：xxx」；窗口重新激活时再全量校验一次

### 说明
- 拖到**普通文件夹**等于把文件移出本目录：本软件不替用户搬文件，而是事后校验并剔除条目 + 明确提示，理由是不做事前假设（用户可能只是想复制，系统操作结果由 Finder 决定）
- 删除/移动失败（无权限、只读卷等）弹出系统错误原文，不静默失败

### 验证
- `NSWorkspace.recycle` 实测：`/tmp/pl_trash_probe.png` → 废纸篓 `~/.Trash/pl_trash_probe.png 04-37-01-458.png`，再用返回路径搬回，原路径恢复存在
- 单测 51/51（新增 5 项：删除后选中索引顺延/回退/删空/越界）

## PhotoLens-1.7 — 2026-11-07

**提交与发布**：与 1.8 一起并入功能提交 `7b168bf`（1.8.2），未单独提交；无独立 tag 与 Release。

### 新增
- **列表栏宽度可拖动调整**：列表与主图之间加了一条分隔条，左右拖动即可改列表栏宽度（96–420pt，且主图至少保留 320pt），松手记入 `UserDefaults`，重启保留；列表栏隐藏时不显示分隔条

### 修复
- **冷启动贴合时序**：窗口尚未完成布局就量画布，贴合被跳过（实测出现过 1270×952 未贴合）。改为等下一拍再贴合
- **首次载入图片时窗口不贴合**：`pendingWindowFit` 置位晚于 `showImage`，缓存命中的图片同步走完渲染，首次（含启动恢复会话）永远贴不上；标志还会留到下次翻图才触发，造成翻图时窗口跳动。改为先置位再展示
- **竖图左右黑边过大**：贴合从「按图片点尺寸整窗收放」改为「哪一侧有多余空间就收哪一侧」——竖图只收宽度、保留高度，宽度下限取顶栏按钮实际排开宽度（`fittingSize` 实测 754pt）；横图只收高度；全屏状态不触发

### 调整
- 适配内边距 `ViewTransform.fitPadding` 24 → **6pt**，四周留白减半两次；窗口贴合公式改为复用该常量，不再各写一份
- 顶栏为腾出宽度：按钮间距 6 → 2pt、字号 11.5 → 11pt；「折叠全部」在扁平列表（未分组）时隐藏（此时点击本来就无作用）
- 默认窗口内容区 1180×860 → **1280×920**；窗口贴合按实际列表栏宽度计算

### 验证
- 3328×4992 竖图：左右黑边 201pt → **26 / 26pt**，上下 24pt → **6 / 6pt**；贴合后窗口 **754×952**（快照逐像素实测）
- 拖动验证：`stripWidth = 220` 时快照里分隔条落在 x=218–220，列表栏止于 217，窗口随之变成 787×952
- 顶栏最右按钮止于 728pt，窗口 754pt，无裁切
- 单测 46/46 通过；`fitScale` 与「小图铺满高度」两项断言改为从 `fitPadding` 推导，不再写死 952/652

## PhotoLens-1.6 — 2026-11-06

**提交与发布**：功能提交 `75013d5`；tag `PhotoLens-1.6`；Release 附 `PhotoLens-1.6-universal.zip`。

### 新增
- **「设为默认看图工具」**（应用菜单）：一次把 JPG / JPEG / PNG / HEIC / HEIF / TIFF / GIF / BMP / WEBP / AVIF 的默认打开方式改为 Photo Lens；结果以读回的实际 handler 判定，未全部生效时在提示里给出 Finder 手动设置步骤
- **Info.plist 补齐 `CFBundleDocumentTypes`**：由只声明 `public.image` 扩展为 10 个具体图片类型（`CFBundleTypeRole = Viewer`，`LSHandlerRank = Alternate`），Finder「打开方式」列表稳定出现 Photo Lens，「显示简介」里可选「始终以此方式打开」

### 实测结论（macOS 27.2，Build 26B123）
- `LSSetDefaultRoleHandlerForContentType` **返回 `noErr` 但不生效**：对 8 个类型调用后，新进程读回仍是原 handler，落盘也没有对应记录 → 弃用
- `NSWorkspace.setDefaultApplication(at:toOpen:)`（macOS 12+）**生效**：9 个类型全部改为 `local.photolens.viewer`，`LSCopyDefaultRoleHandlerForContentType` 读回一致，过程中没有弹用户确认框
- 注册取证：改动前 `lsregister -dump` 里该应用的 `claimed UTIs` 只有 `public.image`；改动后为 `public.image, public.jpeg, public.png, public.heic, public.heif, public.tiff, org.webmproject.webp, com.compuserve.gif, com.microsoft.bmp, public.avif`
- 没有加 `UTImportedTypeDeclarations`：这批类型都由系统预声明，应用只是声明自己支持它们

### 说明
- 系统允许应用自己设默认，但用户随时可以在 Finder「显示简介 → 打开方式 → 全部更改」覆盖回来，最后一次修改生效
- Windows 版（Avalonia）未打包成安装器，没有 `AppxManifest` / 注册表文件关联，暂不支持设为默认

## PhotoLens-1.5 — 2026-11-06

**提交与发布**：功能提交 `382a336`；tag `PhotoLens-1.5`；Release 附 `PhotoLens-1.5-universal.zip`。

### 修复
- **窗口变大后图片不再跟着变大，只有黑边变大**：`fitScale` 的 100% 硬上限使图片到达 1:1 后锁定，继续拉大窗口只增加四周黑边。适配模式改为允许放大（上限 `maxScale`），小图也会铺满画布，和系统预览一致
- 验证：300px 小图在 1000×900 窗口下由「100%」变为「适合窗口 259%」，画布内无多余黑边

### 说明
- 需要 1:1 查看时仍用「100%」按钮 / `0` / `1`

## PhotoLens-1.4 — 2026-11-06

**提交与发布**：功能提交 `740fdde`；tag `PhotoLens-1.4`；Release 附 `PhotoLens-1.4-universal.zip`。

### 新增
- **窗口贴合图片比例**：打开文件夹 / 图片时按图片长宽比调整窗口尺寸（预留工具栏 46pt、底栏 30pt、列表栏 148pt 与 24pt 内边距），方图不再左右留大片黑边，行为接近系统预览
- 尺寸按屏幕可用区域 94% × 92% 封顶，窗口保持原中心点并夹取在屏幕内

### 说明与边界
- 只在新图库载入时贴合一次；切换图片、旋转、缩放不再改窗口尺寸，避免窗口来回跳动
- 「填满」模式下不调整窗口（填满本身已无黑边）
- 小于最小窗口（760×540）的图片仍会留边——工具栏需要这个宽度

## PhotoLens-1.3 — 2026-11-06

**提交与发布**：功能提交 `2270774`；tag `PhotoLens-1.3`；Release 附 `PhotoLens-1.3-universal.zip`。

### 新增
- 「适配 / 填满」切换按钮（默认适配）：填满时图片等比放大铺满画布、超出部分裁切，可拖动查看；状态记忆，重启保留
- 底栏缩放标签区分「适合窗口 xx%」与「填满窗口 xx%」

### 修复
- 填满模式下图片绘制矩形大于画布，未裁剪导致图片盖住底栏与列表栏；画布绘制增加边界裁剪
- 切换模式后倍率标签仍按旧规则显示「适合窗口」

## PhotoLens-1.2 — 2026-11-06

**提交与发布**：功能提交 `6e4c1f3`；tag `PhotoLens-1.2`；Release 附 `PhotoLens-1.2-universal.zip`。

### 新增
- 「折叠全部」按钮：一键展开/折叠所有分组，仅分组模式下可用；全已折叠时点击则全部展开
- 双击单张图片冷启动时，列表在窗口布局完成后兜底滚动定位到该图（此前滚动发生在布局完成前，定位无效）

### 调整
- 定位到组内第一张图时，所在组的组标题保持可见（滚动向上多留 28pt）

## PhotoLens-1.1.3 — 2026-11-06

**提交与发布**：功能提交 `bfadd1d`；tag `PhotoLens-1.1.3`；Release 附 `PhotoLens-1.1.3-universal.zip`。

### 调整
- 分组模式组标题字体 10pt → **12pt**（比工具栏按钮小一号），折叠三角指示符 9pt → 10pt 适配
- 版本号显示改为标题栏自绘富文本：「Photo Lens」13pt 粗体 + 版本号 11pt 灰色（系统标题是统一字号，做不到两种大小）

## PhotoLens-1.1.2 — 2026-11-06

**提交与发布**：功能提交 `36dfcbb`；tag `PhotoLens-1.1.2`；Release 附 `PhotoLens-1.1.2-universal.zip`。

### 调整
- 版本号从底栏挪到**窗口标题栏**：`Photo Lens 1.1.2`，底栏恢复为纯操作提示
- 信息面板（按 `I`）的版本行保留

## PhotoLens-1.1.1 — 2026-11-06

**提交与发布**：功能提交 `a32c261`；tag `PhotoLens-1.1.1`；Release 附 `PhotoLens-1.1.1-universal.zip`。

### 新增
- 界面显示版本号：底栏常驻 `Photo Lens 1.1.1 · …`，信息面板末尾「版本 Photo Lens 1.1.1」；读自 Bundle 的 Info.plist，随构建自动更新

## PhotoLens-1.1 — 2026-11-06

**提交与发布**：功能提交 `9c2b9d9`；tag `PhotoLens-1.1`；Release 附 `PhotoLens-1.1-universal.zip`。

### 新增
- 列表支持**按文件夹分组显示**：顶栏「分组」按钮切换（默认关闭，保持扁平列表），组标题显示「文件夹名 · 数量」，点击组标题可折叠/展开该组；每组的折叠状态单独持久化，重启保留
- **会话恢复升级**：除恢复上次打开的文件夹外，启动后自动定位到上次正在看的那张图（`lastImage` 持久化）

### 修复
- 恢复上次选中图片时路径比较未解析符号链接（`/tmp` 等软链路径在收集时被解析为 `/private/tmp`，字符串比较永远失败，总是回到列表第一张）

### 内部变化
- 列表渲染改为行模型（`FilmstripEntry`：组头 / 图片），扁平模式与旧版行为一致
- 新增 `PhotoCore.groupImages` 纯函数（按父目录分组，组内继承当前排序，组间按路径自然排序），单测从 34 项扩到 41 项

## PhotoLens-1.0 — 2026-11-06

**提交与发布**：功能提交 `e94013d`；tag `PhotoLens-1.0`；**未创建 Gitee Release**（首个 Release 是 1.1）。

首个正式发布版。通用二进制（arm64 + x86_64），Apple 芯片与 Intel 均可运行。

### 修复与打磨
- 列表缩略图首次打开时卡片是空的，直到点一下才整列显示（后台生成完成的回调只通知了预取那一侧，真正负责绘制的请求被当成"已在处理中"丢掉了回调）
- 单图时点「对比」会把当前显示清成一句提示（改为底部临时提示条，保持画面不变）
- 从列表外拖图进对比栏后，下拉框仍高亮一个不对应的旧条目（载入外部图片时清空选中）
- 列表拖拽结束后可能被当成一次点击（拖拽会话结束时显式清除按下索引）

### 发布工程
- 通用二进制：arm64 + x86_64 分别编译后 `lipo` 合并
- `build.sh` 一键构建 + 可选打包 `dist/PhotoLens-<版本>-universal.zip`
- 34 项单元测试覆盖缩放/平移/夹紧数学、Retina 像素语义、元信息、缩略图上限、画质评分、另存写盘、六种排序规则
- 完整文档：README、MIT LICENSE、.gitignore、项目截图

---

## 内部版本（Photo Lens 0.x，未对外发布）

按时间线记录从原型到 1.0 的完整演进。

### v0.1 — 初始原型（Cocoa + NSImageView）
- 基础窗口显示图片
- 滚轮以窗口中心缩放（不是指针中心）
- 左键拖动只取单次事件位移，不能持续平移
- 红绿灯与工具栏重叠（fullSizeContentView 使内容延伸到标题栏）
- 无缩略图列表、无预取、无缓存

### v0.2 — 交互核心重做
- 滚轮/触控板以**鼠标指针位置**为锚点缩放（缩放时鼠标下的点不动）
- 拖动平移改为逐次累加（`transform.pan(dx:dy:)`），放大后持续拖动流畅
- 布局修复：去掉 `fullSizeContentView`
- 新增左侧缩略图列表（**阻塞解码、无缓存上限**——大目录打开会卡几秒，列表滚到底系统开始吃内存）
- 主视图两侧玻璃箭头按钮

### v0.3 — 信息面板与右键菜单
- 信息面板被画布盖住（画布 addSubview 顺序反了，调整 add 顺序 + NSTextView 实际排版高度计算）
- 右键菜单：复制图片、复制文件路径、打开文件所在路径
- 100% 缩放换算说明（Retina backingScale）
- 信息面板增加完整文件路径

### v0.4 — 性能、对比、评分
- **邻图预取**：前后各一张在 utility 队列后台解码，翻图无需等待
- **缩略图异步生成**：后台队列 + NSCache 300 张/48MB 上限
- **图片 NSCache**：3 张 / 240MB，复用刚翻过去那张
- 放大镜：按住 `Z` 跟随鼠标 2 倍放大
- 对比模式按钮（下拉选择任意两张并排）
- 画质评分（启发式：分辨率/锐度/曝光/对比/色彩，权重 0.30/0.20/0.20/0.18/0.12）
- 另存 JPEG / PNG
- **评分初版把夜景判差**：曝光用「亮度均值接近 125」→ 改为按过曝/死黑比例判定，校准后分布 7.0–9.2

### v0.5 — 拖拽语义重写
- **从列表拖到对比栏完全没反应**（CanvasView 从未 `registerForDraggedTypes([.fileURL])`，拖放处理从没被调用过）
- **拖拽逻辑死锁**（用户敏锐指出：`mouseDown` 立刻触发选中 → 主图已变成目标图 → 同图保护拒绝 → 永远无法通过拖动实现对比）→ 彻底重写：
  - `mouseDown` 只记录位置，不触发选中
  - 位移超过 4pt 阈值才进入拖拽
  - `mouseUp` 且无拖拽会话才算点击
  - 同图保护仅在主图自动切换时生效
- 拖拽结束后主动清空按下索引，防止后续 `mouseUp` 误触发
- **列表排序按钮**：6 种规则（名称 A→Z/Z→A、修改时间新→旧/旧→新、文件大小大→小/小→大），UserDefaults 持久化

### v0.6 — 代码审查与缺陷修复
代码审查阶段系统性检查画布、控制器、全局键盘监听，发现并修复：
- 单图时点「对比」会把主图清成一句提示（`canvas.showMessage` 清空当前画面 → 改为底部临时提示条，保持画面不变）
- 空文件夹打开时同样清空画面（同上处理）
- 从列表外拖图进对比栏后，下拉框仍高亮一个并不对应的旧条目（载入外部图片时 `comparePicker.select(nil)` 清空选中）
- 列表拖拽结束后 mouseUp 可能误触发选中（拖拽会话结束回调里显式清除 `pressIndex = -1`）
- 清理死代码：未被读取的 `ByteStats` 字段、从未触发的 `QualityReport.detailLine` 访问路径

### v0.7 — 缩略图回调丢失根因修复
用户报告：打开软件，列表里的卡片都在，但**卡片内缩略图内容是空的**；随便点击任意一张后，**整列缩略图同时出现**。

根因定位：
- 软件启动时列表 setter 调用 `store.prefetch(urls.prefix(24))`，后台解码前 24 张（空回调）
- 紧接着 `draw(_:)` 也要为每张图注册一次回调做重绘
- 原始 `ThumbnailStore.pending` 是一个 `Set<URL>`，只记录「这个 URL 是否已在处理中」——预取请求先登记成功，绘制请求随后到达却被判定为「已在处理中」，**回调被直接丢弃**
- 后台解码完成后只触发了预取那次请求的空回调，绘制那次没人重绘，于是列表停在空卡片状态
- 用户点一下卡片 → 选中态变化触发 `needsDisplay` → 此时缓存已有图 → 整列一起显示

修复：
- `pending` 从 `Set<URL>` 改为 `[URL: [() -> Void]]` 字典
- 同一个 URL 的所有回调方（预取、绘制、滚动追加）都会登记
- 解码完成后一次性通知全部等待者
- 新增 `failed` 集合，确认解码失败的图片只重绘一次，不无限重试

### v0.8 — 发布工程、单元测试与通用二进制
从「开发调试」转向「可分发」：
- **通用二进制构建链**：新增 `build.sh`，分别编译 arm64 和 x86_64，`lipo` 合成，图标由 `PhotoLens/make_icon.swift` 自动生成，最后 ad-hoc 签名
- **Info.plist 规范化**：版本号 `1.0`、Bundle ID `local.photolens.viewer`、最小系统 macOS 13.0
- **单元测试覆盖到 34 项**：ViewTransform fitScale、锚点缩放、缩放上下限夹紧、小图不平移、平移累加与夹紧、旋转、100% Retina 像素语义、像素尺寸换算、元信息首行、路径显示、缩略图缓存上限、画质评分（全黑/纯灰/棋盘/大图）、另存 JPEG/PNG 写盘回读、六种排序规则
- **快照验证机制**：环境变量 `PHOTOLENS_SNAPSHOT=<path>` 让 AppDelegate 将窗口内容离屏渲染为 PNG 后退出——用于回归测试时对比布局是否正确
- 清理 `.build/` 中间产物、临时 debug print 语句，保持构建零告警

### v0.9 — 开源仓库准备
- **源码仓库**：git init、README.md（初版：功能清单 + 快捷键 + 构建说明 + 目录结构）、MIT LICENSE、.gitignore（排除 `.build/`、`PhotoLens.app/`、`dist/`）
- **项目截图**：用中性渐变图生成脚本产出 3 张无版权测试图，通过快照机制截取软件主界面作为 README 配图
- **图标生成脚本独立化**：`make_icon.swift` 从调试逻辑中抽离，单独构建 `AppIcon.iconset` → `iconutil` 生成 `.icns`
- **发布包**：首次打包 `dist/PhotoLens-1.0-universal.zip`（1.26 MB），解压后直接运行验证
- **Gitee 仓库元数据**：description 设置为项目简介、license=MIT、default_branch=main（修正了 Gitee 默认的 master 分支）、homepage 指向 Release 页
- **Gitee Release v1.0（后改名为 PhotoLens-1.0）**：创建 Release、上传通用二进制附件、填写完整 Release Note
