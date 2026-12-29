# 代码规范

这份文档说明 Flutify 的代码怎么分层、怎么写、怎么检查。规则大多有自动检查兜底，
本地跑一遍下面「检查方式」里的命令，CI 就不会因为规范问题挂掉。

## 分层与依赖方向

`lib/` 下每个顶层目录是一层。每一层只能引用自己和下表里列出的层，不能反过来引用上层。
`test/architecture/layering_test.dart` 会逐个文件检查 import，违反时测试失败。

| 层 | 目录 | 放什么 | 可以引用 |
|---|---|---|---|
| 生成代码 | `lib/src/` | flutter_rust_bridge 生成的绑定，勿手改 | 无 |
| 基础 | `lib/core/` | 平台判断、Rust 核心入口、常量、与业务无关的小工具 | src |
| 模型 | `lib/models/` | 数据类型与解析，不含界面文案 | core、src |
| 本地化 | `lib/l10n/` | ARB 文案、`context.l10n`、模型字段到文案的映射、本地化格式化（时长、日期、数字） | models、core |
| 主题 | `lib/theme/` | 颜色、形状、字体、ThemeData、系统栏 | models、core |
| 服务 | `lib/services/` | 网络、存储、音频、平台通道、协议 | l10n、models、core、src |
| 状态 | `lib/providers/` | ChangeNotifier 状态，基于服务 | services 及以下 |
| 界面 | `lib/ui/` | 页面与组件 | providers 及以下 |
| 装配 | `lib/app/` | 组合根：创建 Provider、把各功能接起来（`FlutifyApp` + `wiring/`） | ui 及以下 |
| 自测 | `lib/self_test/` | 自测版的模拟服务与 E2E 运行器 | app 及以下 |
| 启动 | `lib/bootstrap/` | 构建真实或模拟服务并启动应用 | self_test 及以下 |

几条约定：

* 跨功能的接线（A 的状态变化要通知 B）放在 `lib/app/wiring/`，每个文件只管一件事，
  写成普通函数或小类，`FlutifyApp` 只负责按顺序调用。不要把接线逻辑塞回 Provider 或界面。
* 界面层不知道自测的存在。自测需要挂到界面上的能力通过 `lib/ui/app_automation.dart` 的
  `AppAutomation` 接口注入，`E2ERunner` 实现它。
* 联网请求一律从 `appHttpClient()`（`lib/services/network/http2_client.dart`）发出，它优先协商 HTTP/2，
  服务器或代理不支持时退回 HTTP/1.1。不要直接用 `http.Client()`、`HttpClient()`、`Image.network` 或让
  播放器自己去读网址，这些只会说 HTTP/1.1。`test/architecture/http_client_test.dart` 会检查，例外也登记在那里。
* 需要跨层共用的工具，先想清楚它属于哪一层：和界面语言有关的放 `l10n`，和主题有关的放 `theme`，
  完全通用的才放 `core`。
* 新增顶层目录时，先在 `layering_test.dart` 的 `allowedImports` 里登记它的位置。

## 注释

* 代码注释一律用英文，包括 Dart、Rust、Kotlin、Swift、C++、脚本和 CI 配置。
  `test/architecture/comment_language_test.dart` 会检查所有受 git 管理的源文件（生成代码除外）。
* 需要在注释里原样引用中文（歌词样例、界面文案、服务端返回的文字）时，用反引号包起来：
  `` `正在播放` ``。反引号里的内容不参与检查。
* 字符串字面量（日志、测试名、界面文案）不受这条约束，界面文案统一走 ARB。
* 公开的类、方法和不直观的字段写 `///` 文档注释，第一句说清它是什么或做什么。
  注释解释「为什么」，代码本身已经说明的「做了什么」不用重复。
* 文档注释里的尖括号会被当成 HTML，写成 `` `Explore <artist>` `` 这样的代码样式。
* 注释每行尽量不超过 80 列。

## 代码风格

* 统一用 `dart format` 的默认格式（80 列）。CI 用 `--set-exit-if-changed` 检查，没格式化会失败。
* `analysis_options.yaml` 在 flutter_lints 之上额外开启：
  * `directives_ordering`、`prefer_relative_imports`：`lib/` 内部用相对路径引用，import 分组并排序。
  * `prefer_single_quotes`：字符串用单引号。
  * `prefer_final_locals`：不会重新赋值的局部变量用 `final`。
  * `unawaited_futures`：有意不等待的 Future 必须用 `unawaited(...)` 包起来，表明是故意的。
  * `always_declare_return_types`、`use_super_parameters`。
* `lib` 和 `test` 的分析结果必须是零问题（info 也算）。确实需要例外时，在出问题的那一行用
  `// ignore: 规则名` 并在上一行写明原因；整个文件忽略只用于有充分理由的场景（例如 E2E 运行器）。
* 生成代码（`lib/src/rust/`、`lib/l10n/app_localizations*.dart`）由生成器维护，不手改、不纳入分析。

## 行尾与编码

* 源文件用 UTF-8。`lib/`、`test/`、`tool/` 下的 Dart 文件统一 LF 行尾，`.gitattributes` 已固定。
* Windows 专用脚本（`.ps1`、`.bat`）和原生工程文件保持它们原有的行尾。

## 检查方式

```bash
dart format --output=none --set-exit-if-changed lib test   # 格式
flutter analyze lib test                                   # 静态分析，必须零问题
flutter test                                               # 全部测试，含分层与注释语言检查
cd rust/flutify_core && cargo test                         # Rust 核心
```

只想单独跑架构检查：

```bash
flutter test test/architecture
```
