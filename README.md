# Photo Lens

> 手写的 macOS 图片查看器 · Swift 5 + AppKit · 指针缩放 · 拖动平移 · 并排对比 · 画质评分

[![Platform](https://img.shields.io/badge/macOS-13%2B-silver)](https://support.apple.com/HT201232)
[![Architecture](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-ARM64%20%2F%20X86_64-black)](#)
[![License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Release](https://img.shields.io/badge/release-PhotoLens--1.8.5-green.svg)](https://gitee.com/Finn-Wangfei/photolens/releases/tag/PhotoLens-1.8.5)

一个用 Swift 从零写的 macOS 图片查看器，专治「系统预览用不顺手」。没有花里胡哨的功能，就是把看图这件事做对：滚轮对准你鼠标指的那个点缩放、按住左键拖动平移、左右并排对比两张图、按规则给画质打分。

**快速下载 → [Releases](https://gitee.com/Finn-Wangfei/photolens/releases/tag/PhotoLens-1.8.5)**

![界面截图](docs/screenshot.png)

## ✨ 核心特性

- 🎯 **指针为中心缩放** — 滚轮 / 触控板双指，鼠标指着哪里就缩放哪里，那个点始终不动
- 🖐 **自然拖动平移** — 放大后按住左键拖，方向和你预期一致（屏幕坐标直接换算）
- 🔍 **并排对比模式** — 下拉任选两张，或直接从左侧列表拖一张到对比栏替换
- 📊 **规则型画质评分** — 分辨率 / 锐度 / 曝光 / 对比 / 色彩 五项加权，显示在信息面板
- 🎨 **玻璃风格两侧箭头** — 主视图两侧半透明按钮，鼠标悬停才高亮
- 🔎 **放大镜** — 按住 `Z` 跟随鼠标，2 倍放大看细节
- 🗑 **列表右键移到废纸篓** — 确认后进系统回收站，⌘Z 可撤销，删除后自动选中下一条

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
- **列表删除**：左侧图片右键「移到废纸篓」（确认后进系统回收站，⌘Z 撤销）；也可选中后按 `⌫`，或把列表项拖到程序坞废纸篓（系统回传 `.delete`，由本程序执行回收）
- **100% 真实像素**：按屏幕 backingScale 换算，100% 时 1 个图像像素 = 1 个物理像素
- **性能**：NSCache 图片缓存 + 前后邻图后台预取，翻图无需等待；缩略图独立缓存且有上限
- **窗口贴合图片比例**：打开新图库时窗口按图片长宽比自动收放（类似系统预览），方图不再左右留大片黑边；切换图片不调整窗口，避免来回跳动
- **会话恢复**：重新打开软件自动回到上次浏览的文件夹，并定位到上次正在看的那张图
- **设为默认看图工具**：应用菜单里一键把 jpg / jpeg / png / heic / heif / tiff / gif / bmp / webp / avif 的默认打开方式指向 Photo Lens；也可在 Finder「显示简介 → 打开方式 → 全部更改」里设置

## 📝 更新记录

版本号形如 `PhotoLens-1.8.5`，与 Git tag、Gitee Release 同名。完整版本演进、版本 ↔ tag ↔ Release 对照表见 [CHANGELOG.md](CHANGELOG.md)。

## 💻 系统要求

- **macOS 13 或更高**
- 发布包是通用二进制，Apple 芯片（M 系列）和 Intel Mac 都能跑

## 🚀 安装

1. 下载 [Releases](https://gitee.com/Finn-Wangfei/photolens/releases/tag/PhotoLens-1.8.5) 里的 `PhotoLens-1.8.5-universal.zip`
2. 解压，把 `PhotoLens.app` 拖进「应用程序」
3. **首次打开请右键 → 打开**（本程序没有 Apple 开发者签名，直接双击会被 Gatekeeper 拦下）
4. 想把 Photo Lens 设成默认识图软件：菜单栏「Photo Lens → 设为默认看图工具」；也可以右键任一图片 →「显示简介」→「打开方式」选 Photo Lens → 点「全部更改」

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

全部断言覆盖缩放/平移/夹紧数学、Retina 像素语义、元信息、缩略图上限、画质评分、另存写盘、六种排序规则、文件夹分组、填满缩放、删除后选中索引、拖拽结束归属、评分与旋转边界（高调图 / 透明图 / 旋转往返 / 旋转后重适配）、搜索过滤（大小写不敏感子串 / 分组+过滤 / 空匹配）：

```bash
./test.sh          # 跑单测，全部通过返回 0
./check-release.sh # 校验 Info.plist / CHANGELOG / README / 最新 tag 版本一致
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
| `⌫` | 删除当前图片（确认后移到废纸篓，⌘Z 撤销） |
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
test.sh             单元测试
check-release.sh    版本一致性校验
```

## 📄 许可

MIT，见 [LICENSE](LICENSE)。

---

Photo Lens · 手写 · 用得顺心
