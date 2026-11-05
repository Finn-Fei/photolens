# Photo Lens

一个用 Swift + AppKit 手写的 macOS 图片查看器，专治「系统预览用不顺手」：滚轮对准指针缩放、按住拖动平移、左右并排对比两张图、按规则给画质打分。

![界面截图](docs/screenshot.png)

## 功能

- **指针为中心的缩放**：滚轮 / 触控板双指滚动，缩放时鼠标下的那个点保持不动；捏合手势同样支持
- **拖动平移**：放大后按住左键拖拽；未放大时不做无意义拖动
- **左右玻璃箭头**：主视图两侧半透明按钮，点击切换上一张/下一张
- **左侧缩略图列表**：可开关（`L`），异步生成缩略图，支持六种排序（名称、修改时间、文件大小，各双向），记忆上次选择
- **并排对比**：点「对比」进入双栏模式，下拉框任选一张；也可以直接从左侧列表拖一张到右侧对比栏更换对比图（列表外的图片同样可以直接拖入）
- **拖拽打开**：把图片或文件夹拖进窗口即可查看；拖拽位移超过 4pt 才算拖拽，不会误触发选中
- **放大镜**：按住 `Z` 跟随鼠标 2 倍放大，看细节用
- **画质评分**：分辨率、锐度、曝光、对比、色彩五项加权（0.30 / 0.20 / 0.20 / 0.18 / 0.12），显示在信息面板
- **信息面板**：像素尺寸、文件大小、机身/快门/光圈/ISO/焦距、拍摄时间、修改时间、完整路径
- **右键菜单**：复制图片、复制文件路径、在访达中复制文件、另存为 JPEG / PNG、打开文件所在位置
- **100% 真实像素**：按屏幕 backingScale 换算，100% 时 1 个图像像素 = 1 个物理像素
- **性能**：NSCache 图片缓存 + 前后邻图后台预取，翻图无需等待；缩略图独立缓存且有上限

## 系统要求

- macOS 13 或更高
- 发布包是通用二进制，Apple 芯片和 Intel Mac 都能跑

## 安装

1. 下载 Releases 里的 `PhotoLens-x.y-universal.zip`，解压
2. 把 `PhotoLens.app` 拖进「应用程序」
3. **首次打开请右键 → 打开**（本程序没有 Apple 开发者签名，直接双击会被 Gatekeeper 拦下）

如果提示「已损坏」或「无法验证开发者」，在终端执行：

```bash
xattr -dr com.apple.quarantine /Applications/PhotoLens.app
```

## 从源码构建

需要 Xcode Command Line Tools（`xcode-select --install`）。

```bash
./build.sh            # 生成 PhotoLens.app（arm64 + x86_64 通用）
./build.sh --release  # 另外打包 dist/PhotoLens-<版本>-universal.zip
```

构建过程全部在本机完成：两套架构分别编译后 `lipo` 合并，图标由 `PhotoLens/make_icon.swift` 生成，最后 ad-hoc 签名。

## 运行单元测试

34 项断言覆盖缩放/平移/夹紧数学、Retina 像素语义、元信息、缩略图上限、画质评分、另存写盘、六种排序规则：

```bash
xcrun swiftc -swift-version 5 -target arm64-apple-macos13.0 \
  -o /tmp/photolens-tests PhotoLens/Core.swift PhotoLens/Tests/main.swift \
  -framework Cocoa -framework ImageIO -framework CoreImage
/tmp/photolens-tests
```

## 快捷键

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

## 已知限制

- 旋转只对当前画面生效，不写回文件，也不进缓存，切走再回来会恢复原方向
- 画质评分是按像素统计的启发式规则，适合横向比较，不等同专业评测
- 未签名、未公证，首次打开需要右键或在终端去掉隔离属性

## 目录结构

```
PhotoLens/
  Core.swift        核心模型：加载、排序、元信息、画质评分、另存、视图变换数学（无 UI 依赖，可单测）
  main.swift        AppKit 界面层：缩略图栏、画布、对比模式、控制器、菜单
  Tests/main.swift  单元测试
  make_icon.swift   图标生成脚本
  Info.plist        Bundle 配置
build.sh            一键构建 / 发布
```

## 许可

MIT，见 [LICENSE](LICENSE)。
