# Photo Lens

> 手写的 macOS 图片查看器 · Swift 5 + AppKit · 指针缩放 · 拖动平移 · 并排对比 · 画质评分

[![Platform](https://img.shields.io/badge/macOS-13%2B-silver)](https://support.apple.com/HT201232)
[![Architecture](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-ARM64%20%2F%20X86_64-black)](#)
[![License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Release](https://img.shields.io/badge/release-PhotoLens--1.1.2-green.svg)](https://gitee.com/Finn-Wangfei/photolens/releases/tag/PhotoLens-1.1.2)

一个用 Swift 从零写的 macOS 图片查看器，专治「系统预览用不顺手」。没有花里胡哨的功能，就是把看图这件事做对：滚轮对准你鼠标指的那个点缩放、按住左键拖动平移、左右并排对比两张图、按规则给画质打分。

**快速下载 → [Releases](https://gitee.com/Finn-Wangfei/photolens/releases/tag/PhotoLens-1.1.2)**

![界面截图](docs/screenshot.png)

## ✨ 核心特性

- 🎯 **指针为中心缩放** — 滚轮 / 触控板双指，鼠标指着哪里就缩放哪里，那个点始终不动
- 🖐 **自然拖动平移** — 放大后按住左键拖，方向和你预期一致（屏幕坐标直接换算）
- 🔍 **并排对比模式** — 下拉任选两张，或直接从左侧列表拖一张到对比栏替换
- 📊 **规则型画质评分** — 分辨率 / 锐度 / 曝光 / 对比 / 色彩 五项加权，显示在信息面板
- 🎨 **玻璃风格两侧箭头** — 主视图两侧半透明按钮，鼠标悬停才高亮
- 🔎 **放大镜** — 按住 `Z` 跟随鼠标，2 倍放大看细节

## 🧠 技术栈

| 层 | 技术 |
|---|---|
| 语言 | Swift 5 |
| UI | AppKit（纯手写，无 Storyboard） |
| 图片解码 | ImageIO + CoreImage + CIContext 全局复用 |
| 缩放/平移数学 | 纯数学模型 `ViewTransform`（无 UI 依赖，可单测） |
| 缓存 | NSCache 图片 3 张 / 240MB + 缩略图 300 张 / 48MB |
| 预取 | GCD utility 队列后台解码前后邻图 |
| 签名 | ad-hoc（本地编译即签） |
| 构建 | `xcrun swiftc` + `lipo` 合成通用二进制 |

## 📦 功能清单

- **指针为中心的缩放**：滚轮 / 触控板双指滚动，缩放时鼠标下的那个点保持不动；捏合手势同样支持
- **拖动平移**：放大后按住左键拖拽；未放大时不做无意义拖动
- **左右玻璃箭头**：主视图两侧半透明按钮，点击切换上一张/下一张
- **左侧缩略图列表**：可开关（`L`），异步生成缩略图，支持六种排序（名称、修改时间、文件大小，各双向），记忆上次选择；含子文件夹时可按文件夹分组显示，组标题可折叠
- **并排对比**：点「对比」进入双栏模式，下拉框任选一张；也可以直接从左侧列表拖一张到右侧对比栏更换对比图（列表外的图片同样可以直接拖入）
- **拖拽打开**：把图片或文件夹拖进窗口即可查看；拖拽位移超过 4pt 才算拖拽，不会误触发选中
- **放大镜**：按住 `Z` 跟随鼠标 2 倍放大，看细节用
- **画质评分**：分辨率、锐度、曝光、对比、色彩五项加权（0.30 / 0.20 / 0.20 / 0.18 / 0.12），显示在信息面板
- **信息面板**：像素尺寸、文件大小、机身/快门/光圈/ISO/焦距、拍摄时间、修改时间、完整路径
- **右键菜单**：复制图片、复制文件路径、在访达中复制文件、另存为 JPEG / PNG、打开文件所在位置
- **100% 真实像素**：按屏幕 backingScale 换算，100% 时 1 个图像像素 = 1 个物理像素
- **性能**：NSCache 图片缓存 + 前后邻图后台预取，翻图无需等待；缩略图独立缓存且有上限
- **会话恢复**：重新打开软件自动回到上次浏览的文件夹，并定位到上次正在看的那张图

## 📝 更新记录

版本号遵循软件正式名称，形如 `PhotoLens-1.1.2`。完整版本演进见 [CHANGELOG.md](CHANGELOG.md)，以下是最新条目。

### PhotoLens-1.1.2 — 2026-11-06

**调整**
- 版本号从底栏挪到窗口标题栏（`Photo Lens 1.1.2`），底栏恢复为纯操作提示；信息面板（按 `I`）版本行保留

### PhotoLens-1.1.1 — 2026-11-06

**新增**
- 界面显示版本号：底栏常驻显示 + 信息面板末尾版本行，读自 Info.plist 随构建自动更新

### PhotoLens-1.1 — 2026-11-06

**新增**
- 列表支持**按文件夹分组显示**：顶栏「分组」按钮切换（默认关闭），组标题显示「文件夹名 · 数量」，点击组标题可折叠/展开该组，每组的折叠状态单独记忆，重启保留
- **会话恢复升级**：除恢复上次打开的文件夹外，启动后自动定位到上次正在看的那张图

**修复**
- 恢复上次选中图片时路径比较未解析符号链接（`/tmp` 等软链路径下的图片永远匹配失败，总是回到列表第一张）

### PhotoLens-1.0 — 2026-11-06（首个正式发布版）

**修复与打磨**
- 列表缩略图首次打开时卡片是空的，直到点一下才整列显示（后台生成完成的回调只通知了预取那一侧，真正负责绘制的请求被当成"已在处理中"丢掉了回调）
- 单图时点「对比」会把当前显示清成一句提示（改为底部临时提示条，保持画面不变）
- 从列表外拖图进对比栏后，下拉框仍高亮一个不对应的旧条目（载入外部图片时清空选中）
- 列表拖拽结束后可能被当成一次点击（拖拽会话结束时显式清除按下索引）

**发布工程**
- 通用二进制：arm64 + x86_64 分别编译后 `lipo` 合并，Apple 芯片和 Intel 都能跑
- `build.sh` 一键构建 + 可选打包 `dist/PhotoLens-<版本>-universal.zip`
- 34 项单元测试覆盖缩放/平移/夹紧数学、Retina 像素语义、元信息、缩略图上限、画质评分、另存写盘、六种排序规则
- 完整文档：README、MIT LICENSE、.gitignore、项目截图

### 内部版本（Photo Lens 0.x，未对外发布）

按时间线记录从原型到 1.0 的完整演进：

#### v0.1 — 初始原型（Cocoa + NSImageView）
- 基础窗口显示图片
- 滚轮以窗口中心缩放（不是指针中心）
- 左键拖动只取单次事件位移，不能持续平移
- 红绿灯与工具栏重叠（fullSizeContentView 使内容延伸到标题栏）
- 无缩略图列表、无预取、无缓存

#### v0.2 — 交互核心重做
- 滚轮/触控板以**鼠标指针位置**为锚点缩放（缩放时鼠标下的点不动）
- 拖动平移改为逐次累加（`transform.pan(dx:dy:)`），放大后持续拖动流畅
- 布局修复：去掉 `fullSizeContentView`
- 新增左侧缩略图列表（**阻塞解码、无缓存上限**——大目录打开会卡几秒，列表滚到底系统开始吃内存）
- 主视图两侧玻璃箭头按钮

#### v0.3 — 信息面板与右键菜单
- 信息面板被画布盖住（画布 addSubview 顺序反了，调整 add 顺序 + NSTextView 实际排版高度计算）
- 右键菜单：复制图片、复制文件路径、打开文件所在路径
- 100% 缩放换算说明（Retina backingScale）
- 信息面板增加完整文件路径

#### v0.4 — 性能、对比、评分
- **邻图预取**：前后各一张在 utility 队列后台解码，翻图无需等待
- **缩略图异步生成**：后台队列 + NSCache 300 张/48MB 上限
- **图片 NSCache**：3 张 / 240MB，复用刚翻过去那张
- 放大镜：按住 `Z` 跟随鼠标 2 倍放大
- 对比模式按钮（下拉选择任意两张并排）
- 画质评分（启发式：分辨率/锐度/曝光/对比/色彩，权重 0.30/0.20/0.20/0.18/0.12）
- 另存 JPEG / PNG
- **评分初版把夜景判差**：曝光用「亮度均值接近 125」→ 改为按过曝/死黑比例判定，校准后分布 7.0–9.2

#### v0.5 — 拖拽语义重写
- **从列表拖到对比栏完全没反应**（CanvasView 从未 `registerForDraggedTypes([.fileURL])`，拖放处理从没被调用过）
- **拖拽逻辑死锁**（用户敏锐指出：`mouseDown` 立刻触发选中 → 主图已变成目标图 → 同图保护拒绝 → 永远无法通过拖动实现对比）→ 彻底重写：
  - `mouseDown` 只记录位置，不触发选中
  - 位移超过 4pt 阈值才进入拖拽
  - `mouseUp` 且无拖拽会话才算点击
  - 同图保护仅在主图自动切换时生效
- 拖拽结束后主动清空按下索引，防止后续 `mouseUp` 误触发
- **列表排序按钮**：6 种规则（名称 A→Z/Z→A、修改时间新→旧/旧→新、文件大小大→小/小→大），UserDefaults 持久化

#### v0.6 — 代码审查与缺陷修复
代码审查阶段系统性检查画布、控制器、全局键盘监听：
- 单图时点「对比」会把主图清成一句提示（`canvas.showMessage` 清空画面 → 改为底部临时提示条）
- 空文件夹打开时同样清空画面（同上处理）
- 从列表外拖图进对比栏后，下拉框仍高亮一个不对应的旧条目（载入外部图片时清空选中）
- 列表拖拽结束后 mouseUp 可能误触发选中（拖拽会话结束回调里显式清除按下索引）
- 清理死代码：未被读取的字段、从未触发的访问路径

#### v0.7 — 缩略图回调丢失根因修复
用户报告：打开软件，列表卡片都在但**卡片内缩略图是空的**；随便点击任意一张后，**整列缩略图同时出现**。

根因：`ThumbnailStore.pending` 是 `Set<URL>`，只记录「已在处理中」。软件启动时预取请求先登记成功，紧随其后的绘制请求被当成「已在处理中」**回调直接丢失**。后台解码完成只触发了空回调，没人重绘 → 空卡片卡住。

修复：`pending` 从 `Set<URL>` 改为 `[URL: [() -> Void]]`，所有等待回调方都登记，解码完成后一次性通知。

#### v0.8 — 发布工程、单元测试与通用二进制
从「开发调试」转向「可分发」：
- **通用二进制构建链**：`build.sh` 分别编译 arm64/x86_64，`lipo` 合成，图标自动生成，最后 ad-hoc 签名
- **Info.plist 规范化**：版本号 1.0、Bundle ID、最小系统 macOS 13.0
- **单元测试覆盖到 34 项**：缩放/平移/夹紧数学、Retina 像素语义、元信息、缩略图上限、画质评分、另存写盘、六种排序规则
- **快照验证机制**：环境变量 `PHOTOLENS_SNAPSHOT=<path>` 让 AppDelegate 将窗口内容离屏渲染为 PNG 后退出（回归测试用）
- 清理 `.build/` 中间产物、临时 debug print，构建零告警

#### v0.9 — 开源仓库准备
- **源码仓库**：git init、README（初版）、MIT LICENSE、.gitignore
- **项目截图**：中性渐变测试图 + 快照机制截取软件主界面
- **图标生成脚本独立化**：`make_icon.swift` 抽离，单独生成 AppIcon.icns
- **发布包**：首次打包 `dist/PhotoLens-1.0-universal.zip`（1.26 MB），解压直接运行验证
- **Gitee 仓库元数据**：description、license=MIT、default_branch=main、homepage 指向 Release
- **Gitee Release**：创建 v1.0、上传通用二进制附件、填写 Release Note

## 💻 系统要求

- **macOS 13 或更高**
- 发布包是通用二进制，Apple 芯片（M 系列）和 Intel Mac 都能跑

## 🚀 安装

1. 下载 [Releases](https://gitee.com/Finn-Wangfei/photolens/releases/tag/PhotoLens-1.0) 里的 `PhotoLens-1.0-universal.zip`
2. 解压，把 `PhotoLens.app` 拖进「应用程序」
3. **首次打开请右键 → 打开**（本程序没有 Apple 开发者签名，直接双击会被 Gatekeeper 拦下）

如果提示「已损坏」或「无法验证开发者」，在终端执行：

```bash
xattr -dr com.apple.quarantine /Applications/PhotoLens.app
```

## 🛠 从源码构建

需要 Xcode Command Line Tools（`xcode-select --install`）。

```bash
./build.sh            # 生成 PhotoLens.app（arm64 + x86_64 通用）
./build.sh --release  # 另外打包 dist/PhotoLens-<版本>-universal.zip
```

构建过程全部在本机完成：两套架构分别编译后 `lipo` 合并，图标由 `PhotoLens/make_icon.swift` 生成，最后 ad-hoc 签名。

## 🧪 运行单元测试

34 项断言覆盖缩放/平移/夹紧数学、Retina 像素语义、元信息、缩略图上限、画质评分、另存写盘、六种排序规则：

```bash
xcrun swiftc -swift-version 5 -target arm64-apple-macos13.0 \
  -o /tmp/photolens-tests PhotoLens/Core.swift PhotoLens/Tests/main.swift \
  -framework Cocoa -framework ImageIO -framework CoreImage
/tmp/photolens-tests
```

## ⌨️ 快捷键

| 按键 | 作用 |
| --- | --- |
| `←` `→` | 上一张 / 下一张 |
| `空格` | 适合窗口 ↔ 实际大小 |
| `F` / `9` | 适合窗口 |
| `0` / `1` | 实际大小（100%） |
| `+` / `-` | 放大 / 缩小 |
| `R` | 顺时针旋转 90° |
| `I` | 显示 / 隐藏信息面板 |
| `L` | 显示 / 隐藏左侧列表 |
| 按住 `Z` | 放大镜 |
| `Esc` | 退出全屏 |
| `⌘O` / `⇧⌘O` | 打开文件夹 / 打开图片 |

## ⚠️ 已知限制

- 旋转只对当前画面生效，不写回文件，也不进缓存，切走再回来会恢复原方向
- 画质评分是按像素统计的启发式规则，适合横向比较，不等同专业评测
- 未签名、未公证，首次打开需要右键或在终端去掉隔离属性
- 依赖系统沙盒能力，未经过 Developer ID 公证

## 📁 目录结构

```
PhotoLens/
  Core.swift        核心模型：加载、排序、元信息、画质评分、另存、视图变换数学（无 UI 依赖，可单测）
  main.swift        AppKit 界面层：缩略图栏、画布、对比模式、控制器、菜单
  Tests/main.swift  单元测试
  make_icon.swift   图标生成脚本
  Info.plist        Bundle 配置
docs/
  screenshot.png    README 配图
build.sh            一键构建 / 发布
```

## 📄 许可

MIT，见 [LICENSE](LICENSE)。

---

Photo Lens · 手写 · 用得顺心
