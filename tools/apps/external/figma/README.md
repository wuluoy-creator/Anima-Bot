# Anima-Bot Figma 静态设计工具

本地 Figma Design 桌面插件可导入可编辑的界面图层并导出设计修改。单个场景用 `.animabot-design.json` 交接，批量 ZIP 是多个静态场景的集合；图层不会恢复原应用的交互。

- **主题组件稿**：静态插件包附带手机／桌面、浅色／深色的可编辑组件示例，使用仓库的主题字段。示例用于设计起稿，精确页面请走运行时采集。
- **运行时页面**：采集运行中的 Android 或 Windows 应用的 Flutter 渲染树以及插件 WebView 的 DOM，可覆盖已显示的深层工具结果、Compose DSL 插件、工作区嵌入面板和弹窗。

## 安装 Figma 插件

需要 Node.js 22.18+（推荐仓库当前使用的 Node.js 24）和 Figma Design 桌面端。

```sh
cd tools/apps/external/figma
npm ci
npm run build
```

在 Figma 的 **Plugins → Development → Import plugin from manifest** 中选择本目录的 `manifest.json`，运行 **Anima-Bot · UI Design Bridge**。插件完全使用文件交接，不需要 Figma token、HTTP 服务器或额外上传服务。`dist/` 为可重建产物，不提交到版本库。

### 静态图层插件包

开发侧运行：

```sh
cd tools/apps/external/figma
npm run package
```

会生成 `dist/animabot-figma-designer.zip`，包含已编译的静态图层插件、范围说明，以及用于验证插件的主题组件示例。设计同学解压后直接在 Figma Design 桌面端导入包内的 `manifest.json`，无需安装 Node.js 或运行构建。不要只移动 manifest，需保留同目录的 `dist/`。本地也可直接导入 `dist/designer/manifest.json`。

`manifest.json` 中的开发 ID 用于在 Figma Design 桌面端本地导入。

## 设计同学的主题工作流

1. 在 Figma 插件中点击 **导入静态图层包 / 场景**，选择包内的 `examples/theme-starter.animabot-design.json` 或已有的主题设计文件。文字、容器、气泡和输入框均为原生图层；主题组件生成 Component，颜色和显式标量参数生成 Variables。
2. 在画板中编辑颜色、文字、尺寸、图片或布局。`Light`／`Dark` 使用两个单模式集合，不依赖多模式付费功能。
3. 在 **附加：主题参数（仅主题稿）** 中编辑完整主题 JSON，再点击 **更新主题参数**。主题字段可保留字体路径、气泡九宫格切片和样式枚举。
4. 选中画板或其内部图层，点击 **导出当前画板**，将 `.animabot-design.json` 交给开发人员，在 Android 或 Windows 应用中核对实际效果。

### 主题稿导出内容

| 修改                                                   | 结果                                                                |
| ------------------------------------------------------ | ------------------------------------------------------------------- |
| 配色变量                                               | 回传 `palette.light`／`palette.dark`，保留 alpha                    |
| 气泡、输入框填充及气泡文字色                           | 映射回已有主题路径；原值为 null 时未修改会保留 null                 |
| 气泡左右 padding、输入动作图标尺寸                     | 回传已有数值参数，仍受主题 schema 范围限制                          |
| 圆角开关                                               | 映射回现有 `roundedCorners` 布尔值；当前契约没有任意圆角数值        |
| 替换已绑定 PNG/JPEG/SVG 素材                           | 在设计文件中导出实际素材与路径                                      |
| 任意主题字段                                           | 通过完整参数编辑保留；样式枚举、九宫格、字体文件以 Flutter 预览为准 |
| 文字内容、自由布局、新增／删除组件、工具／插件视觉修改 | 导出 `changes`、完整图层和 `source`，供开发实施                     |

公共主题字段在多个画板中改成不同值时，插件报冲突，要求设计同学统一该字段；不会任意选择一张画板。自由布局和插件业务逻辑仍需要修改源代码，设计文件不会把这些修改伪装成已应用到运行中的程序。

## 采集深层工具与插件 UI

在 `apps/flutter/app` 目录按[构建说明](../../../../BUILDING.md)安装项目所用 Flutter SDK、获取依赖，然后以 debug 模式启动所选设备并启用采集桥接：

```powershell
# Windows
& ./.fvm/flutter_sdk/bin/flutter.bat run -d windows --dart-define=ANIMABOT_DESIGN_BRIDGE=true --vmservice-out-file=.dart_tool/animabot-design-vm.txt

# Android：用 flutter.bat devices 列出的设备 ID 替换 ANDROID_DEVICE_ID
& ./.fvm/flutter_sdk/bin/flutter.bat run -d ANDROID_DEVICE_ID --dart-define=ANIMABOT_DESIGN_BRIDGE=true --vmservice-out-file=.dart_tool/animabot-design-vm.txt
```

在 VS Code 中也可先选择 Android 或 Windows 设备，再使用 **Anima-Bot: Figma capture (Android/Windows)** 启动配置。也可以从 Flutter 输出中复制 **Dart VM Service** 地址；连接 Android 时使用 Flutter 已转发到本机的地址。

在应用中打开需要设计的页面，展开工具结果或进入插件子页面。然后从仓库根目录执行：

```powershell
node tools/apps/external/figma/capture.mjs `
  --vm-service-file apps/flutter/app/.dart_tool/animabot-design-vm.txt `
  --name '插件设置 · 工具结果展开' `
  --out apps/flutter/app/.dart_tool/plugin-settings.animabot-design.json
```

也支持直接传地址：

```powershell
node tools/apps/external/figma/capture.mjs --vm-url 'http://127.0.0.1:12345/your-auth-code=/' --list
```

`--list` 列出已挂载的采集根；`--scope` 选择根。主应用、独立聊天窗口、桌面小组件及救援／启动错误窗口均已接入；独立窗口可能属于另一个 VM Service，需使用对应进程地址。

把采集文件交给设计同学在同一个 Figma 插件中导入。每次采集生成一份可编辑图层，以及一张锁定的真实渲染参考图。请为不同页面、展开／折叠状态、滚动位置和插件路由分别采集、分别导入；采集不会触发业务操作或自动遍历未知插件。

### 深层 UI 的处理

- **工具结果**：遍历实际渲染树，保留已展开的文本、容器和图片；附带 `kind: tool-result`、工具名称和展开状态。
- **Compose DSL 插件**：使用生产渲染器采集实际原生控件；附带包名、路由、节点类型、稳定的逻辑 `composeId` 与当前挂载路径。
- **WebView 插件**：通过已挂载 WebView controller 执行只读 DOM 采集，提取可见容器、文字、输入框、SVG 和可读图片。支持同源嵌套 iframe 和 shadow DOM；插件可加 `data-animabot-design-id` 提供稳定的设计标识。
- **自定义绘制**：装饰／CustomPaint 独立采集成图片，继续递归其内容子树，避免一个卡片边框使整张卡片的文字失去可编辑性。Canvas／视频、图标字体和部分平台视图保留为可替换图片。
- **边界**：懒加载、未展开及视口外内容需要先显示再采集；跨域 iframe、受限图片、CSS 伪元素等会在导出文件和插件中显示明确说明。平台 WebView 不一定出现在 Flutter 的参考截图中，DOM 图层仍可单独编辑。

桥接默认关闭，release 构建不会注册采集入口。采集保存用户当前实际可见的内容，请使用适合交给设计同学的测试数据。密码输入导出遮罩文字。

## 文件和代码入口

- `src/bridge.ts`：文件契约、主题 schema 校验、来源与图层变更。
- `src/plugin.ts`：Figma 原生节点、组件、变量、素材导入与修改回传。
- `src/theme_scene.ts`：主题组件起点。
- `capture.mjs`：VM Service 只读采集命令。
- `../../../../apps/flutter/packages/animabot_ui/lib/src/design/`：Flutter 渲染树和 WebView DOM 采集。
- `software.mjs`：将多个采集场景打包为 ZIP，运行 `node tools/apps/external/figma/software.mjs --help` 查看选项。

## 验证

```sh
cd tools/apps/external/figma
npm run typecheck
npm test
npm run build
```

在 Windows 上，从仓库根目录分别运行两项 Flutter 采集测试：

```powershell
Set-Location apps/flutter/packages/animabot_ui
& ..\..\app\.fvm\flutter_sdk\bin\flutter.bat test test/design_capture_test.dart
```

```powershell
Set-Location apps/flutter/app
& ./.fvm/flutter_sdk/bin/flutter.bat test test/figma_deep_capture_test.dart --dart-define=ANIMABOT_DESIGN_BRIDGE=true
```

最后一项使用真实工具结果组件和真实 Compose DSL 渲染器，验证深层文字导出及所属包／工具标识，并生成 `.dart_tool/figma-deep-capture.animabot-design.json` 供检查。

TypeScript 的插件逻辑通过官方 `@figma/plugin-typings` 类型检查，并通过 API 模拟宿主验证导入、变量回传、冲突检测、素材和交接。它不能替代 Figma 桌面端的视觉验收；发布前仍应在实际 Figma 中导入并对照 Flutter 参考图。

两套 Flutter 测试生成采集文件后，还可以运行实际文件的往返验证：

```sh
cd tools/apps/external/figma
npm run test:runtime
```

该检查将真实 Flutter 采集文件送入插件导入器，在原生文字图层上修改文字和位置，再验证导出的变更及所属插件信息。复杂填充、阴影和 Auto Layout 等设计参数保留在 `source.figmaAppearance` 中，供开发交接；主题契约之外的自由设计效果仍以 Figma 原稿实施。

交付包还可以单独执行验证：

```sh
cd tools/apps/external/figma
npm run test:package
```

该命令解压实际 ZIP，检查 manifest 引用，执行编译后的插件，在 API 模拟宿主里验证示例组件可编辑、主题颜色和文字差异可导出；仍不替代实际 Figma 的视觉验收。
