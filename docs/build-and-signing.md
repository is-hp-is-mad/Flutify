# 构建与固定签名

工作流：`.github/workflows/build.yml`。推送 `main` 或手动运行默认触发 `self-test` 通道：在全平台编译并通过 [action-gh-release](https://github.com/softprops/action-gh-release) 发布带 `Pre-release` 标注的 `vX.Y.<run>-selftest` 后，自动基于同批产物执行 Windows / Linux / macOS / InstaBox Android 全端 Mock E2E（0.3s 截图与性能曲线），其中复用的 InstaBox Android box 不销毁也不卸载 Flutify，先通过设置原地升级到刚发布的最新 `self-test` 版本再测试。手动提升并确认后可发 `beta` 或 `release` 正式版。

InstaBox 云手机出问题时先看这几条，逻辑都在 `tool/instabox_android_e2e.py`：

- 云手机多次暂停再恢复后，几个 CPU 的时间可能对不上，时钟会往回跳。表现是画面随机停住、安卓系统自己重启、adb 离线，重启安卓没有用。脚本每次恢复后先查时钟，倒走就用 [`instabox restart`](https://instabox.sh/docs/machines/lifecycle) 整机重启，磁盘、Flutify 和它的数据都保留。日志里搜 `Clock of` 能看到结果。
- 安卓是系统服务 `instabox-android`，要重启就用 `sudo systemctl restart instabox-android`，不要 `docker restart`，否则 systemd 会当成崩溃再拉起一次。
- `adb devices` 已经列出 `emulator-5554` 时[不要再 `adb connect`](https://instabox.sh/docs/use-cases/android)，不然同一台会出现两次。
- GitHub 到 InstaBox 的连接偶尔会断，传安装包时最常见。脚本对可以重复的命令限时，断开或一直不返回就重试，日志里会有 `trying again` 警告。

## 更新说明（发 beta 前必须写）

每个要发 beta 的版本都要有自己的说明文件，放在 `main` 的 `docs/releases/` 下，文件名是三段版本号，不带 `-selftest` / `-beta`：把 `v0.19.521-selftest` 提升为 beta，就写 `docs/releases/v0.19.521.md`。逻辑和测试在 `tool/release_notes.cjs`、`tool/test_release_notes.cjs`。

1. 自测版发布并确认要提升后，按它的版本号新建说明文件，合并到 `main`。自测版的提交里没有这个文件也没关系，流程读的是运行时 `main` 上的内容。只改 `docs/` 不会触发新的自测版。
2. 正文从 `## 新功能` 这样的小标题开始写。通道横幅、`## 安装包` 和版本对比链接由流程加，不用写。没在真机上验证过的内容要写明。
3. 手动运行 Build 发 beta。缺文件、文件是空的、或者和别的版本一模一样，`Validate build and release target` 会在打包前直接失败，并写明缺哪个文件。补上以后要新开一次 Build，不能点 Re-run，重跑用的还是旧提交。
4. 正式版自动沿用同一份文件，不用再写。文件不能用时照常发布，换成自动生成的说明，不会拿别的版本的说明顶上。

`docs/releases/vX.Y-notice.md` 是整个系列共用的重要提示，三个通道都会放在最前面，不需要时删掉。旧的 `vX.Y.md` 系列文件只作存档，流程不再读取。自测版的说明是自动列出的提交，不用写。

## Fork 与功能分支自测

`.github/workflows/self-test.yml` 是独立的 **Self-test** 工作流，不读取任何仓库签名 Secrets，不写标签或发布 Release。它仅服务于非 `main` 分支与 PR 门禁，避免推送 `main` 时与 `build.yml` 重复编译四端；在 fork 中手动运行原 `Build`，仍然需要正式签名配置。

- 非 `main` 分支推送自动触发（纯文档变更除外），目标为 `main` 的 PR 也会触发；标签推送与 `main` 推送不触发。工作流进入默认分支后，可在 Actions 页面手动选择分支运行。
- 首先分析 `lib/`、`test/`，执行全部 Flutter、Node 和 Python 测试。既有 info 级 lint 会展示但不阻断，error 和 warning 仍阻断；`tool/` 下的独立 Dart 探针不属于应用静态分析范围。没有禁用测试或放行测试失败。
- 质量检查通过后，并行构建 Android、macOS、Windows x64 / ARM64 与 Linux x64。SDK 与正式流程一致：Mac 3.44.9，其他平台 3.44.0；Mac 再执行一次该平台的 Flutter 测试。
- 独立的 **macOS native titlebar hit testing** 只在涉及 `macos/`、原生 Swift 测试、CI 工作流/复用 action 或路径判断器时随 PR/功能分支运行。只修改 Android 或共享 Dart 代码不会触发这项独立 Swift 测试，但上面的完整 Flutter 测试和各平台构建仍运行。
- `main`、仓库默认分支及手动运行始终保留原生标题栏检查。PR 比较整个 merge-base 差异，功能分支推送比较全部推送提交，删除和重命名也计算在内；新分支、历史不足或判断出错时保守地执行，不把检测失败当作无关改动。修改 CI 自身的这一轮也会运行原生检查。这是触发范围优化，不代表修复了原生全屏测试的偶发挂起。
- Android 在 runner 临时目录生成一次性 PKCS12 密钥，使用随机密码并屏蔽日志；以 **release 编译模式**生成通用包与三个 ABI 拆分包，按本次证书指纹检查签名、versionCode 和媒体图标。任务完成后删除临时私钥，不上传密钥或密码。
- Mac 输出未做 Developer ID 签名、公证的 `.app` ZIP；Windows 输出经过架构及运行库校验的便携 ZIP，不生成正式安装程序；Linux 输出 `.deb` 与发行版中立的 `tar.gz`。
- 产物名称均包含 `self-test`，在该次 Actions 运行的 Artifacts 中保留 7 天；缺少产物会使任务失败。令牌仅有 `contents: read` 权限，checkout 不持久保存凭据。

**不要把 Android 自测包当成升级包。** 每次运行的签名都不同，基础 versionCode 固定为 1，不能直接覆盖正式版本、现有本机签名版本或上次 CI 自测版本。建议在独立测试设备/模拟器使用，不要为安装自测包卸载当前日常使用版本而丢失应用数据。CI 不自动安装到用户设备，自动化通过也不能替代真机登录和播放验证。

工作流边界和一次性签名的回归测试：

```sh
node --test tool/test_self_test_workflow.cjs tool/test_self_test_scope.cjs tool/test_self_test_signing.cjs
```

签名测试在临时目录使用 Bash、OpenSSL 与 JDK 17 的 `keytool`，验证可用证书、每次重新生成以及拒绝覆盖现有密钥；不使用本地正式签名文件。

## Android

正式发布的 release APK 必须使用同一把 beta 密钥；缺失配置时直接失败，不回退到 debug 或自测签名。调试构建不需要 release 密钥。

正式发布仓库需要配置下列 Actions Secrets（不会随 fork 复制）：

| Secret | 用途 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | JKS 文件的 Base64 内容 |
| `ANDROID_KEYSTORE_PASSWORD` | JKS 密码 |
| `ANDROID_KEY_ALIAS` | 签名别名 |
| `ANDROID_KEY_PASSWORD` | 私钥密码 |
| `ANDROID_SIGNING_CERT_SHA256` | 构建后验证的证书指纹 |

固定 beta 证书 SHA-256：

```text
f342b46d13f500863b6ed4987ae78e5e57d6f8f53690e6e79fa33f17871f2715
```

此次创建的本机备份是仓库目录下的 `.signing/flutify-beta.jks` 和 `.signing/signing.json`。后者包含密码；两者均被 Git 忽略，必须一起保存到可靠的私密备份中。GitHub Secrets 不能导出原值。不要重新生成或轮换密钥来处理普通构建故障。

此前 beta 的旧密钥没有备份，因此旧签名不同的安装需要卸载后安装一次。从这把固定密钥签署的版本开始，后续版本可覆盖升级。

本地 release 构建可以配置环境变量 `ANDROID_KEYSTORE_PATH`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`；也可以在已被忽略的 `android/key.properties` 中设置 `storeFile`、`storePassword`、`keyAlias`、`keyPassword`。`storeFile` 相对 `android/` 解析，或使用绝对路径；Windows 属性文件中的路径建议使用 `/`。

工作流临时解码密钥，完成后无论成功失败均删除临时文件。每次构建输出通用包及 armeabi-v7a、arm64-v8a、x86_64 三个拆分包。`tool/verify_android_apks.py` 用 `apksigner` 验证全部四个包的签名和固定指纹，用 `aapt` 检查 versionCode、最低安卓版本、电视桌面入口和媒体通知图标资源，并输出 APK SHA-256。

armeabi-v7a 包单独构建，带 `ORG_GRADLE_PROJECT_flutifyMinSdk=23`，最低支持安卓 6；Flutter 的 64 位引擎要安卓 7（API 24），所以 arm64-v8a、x86_64 和通用包仍是安卓 7。

基础 versionCode 为 `(100 + GITHUB_RUN_NUMBER) * 10000 + GITHUB_RUN_ATTEMPT`。Flutter 为三个拆分包分别增加 1000、2000、4000；批次间隔确保下一批通用包的版本号也高于上一批拆分包。同一运行重试增加 attempt；重跑较早运行不会成为较新发布版本的升级包。

## Windows x64 与 ARM64

工作流分别使用 `windows-latest` 和 `windows-11-arm` runner，生成 `windows-x64`、`windows-arm64` 两份独立产物。打包前使用 `tool/verify_windows_arch.py` 检查所有 EXE/DLL 的 PE 架构，包括 libmpv，防止把 x64 依赖装入 ARM64 包。

Flutter 固定为 3.44.0。官方发布清单没有该版本的整套 Windows ARM64 SDK ZIP，所以 ARM64 runner 从官方 Flutter 仓库的 3.44.0 标签启动，校验提交 `559ffa3f75e7402d65a8def9c28389a9b2e6fe42`，再由官方启动脚本下载原生 ARM64 Dart。工作流同时验证 runner 和 Dart 架构；Flutter 根据宿主 Dart 架构选择 Windows 构建目标。

上游 `media_kit_libs_windows_audio` 包只提供 x64 下载配置，因此 `packages/media_kit_libs_windows_audio/` 保留一份 MIT 授权的 CMake 适配，分别下载并校验 x64／ARM64 libmpv。来源、版本、许可证见该目录 README 和根目录 `THIRD_PARTY_NOTICES.md`。Windows ZIP 附带项目许可证和第三方声明。

本地 x64 构建成功不能替代 ARM64 runner 或 Android CI 验证；CI 构建成功也不能替代真机登录、DRM 播放、媒体键和 WebView 检查。

## iOS

`ios` job 在三个通道都打包（PR 上也构建，不发布），产出 `Flutify-<label>-ios-unsigned.ipa`。仓库没有 Apple 签名证书，所以这个包没有签名，安装的人要用自己的 Apple 帐户签名，步骤见 [IOS.md](IOS.md)。

提升的旧提交可能还没有 iOS 工程，`prepare` 会先看那个提交里有没有（输出 `has_ios`）。没有的话，这个 job 照常成功但跳过所有步骤，也不占用 macOS runner，发布校验和更新说明的「安装包」一节都不提 `.ipa`；有的话，beta 和正式版缺了 `.ipa` 就不发布。

`tool/verify_ios_ipa.py` 检查包名、版本号、最低系统、后台播放声明和 arm64 架构。

## HarmonyOS

`ohos` job 在三个通道都打包，产出 `Flutify-<label>-ohos-arm64-unsigned.hap`，规则和 iOS 一样，看的是 `has_ohos`。这个包也没有签名，安装的人要自己签名，说明见 [HARMONYOS.md](HARMONYOS.md)。

## Linux x64

`linux` job 在 `ubuntu-latest` 上构建实验性的 Linux x64 版本，并同时产出两种发行格式：

- `tool/package_linux_deb.sh` → `Flutify-<label>-linux-x64.deb`：安装到 `/opt/flutify`，附带启动器、desktop 入口与图标，依赖名面向 Debian 系；
- `tool/package_linux_tarball.sh` → `Flutify-<label>-linux-x64.tar.gz`：解压即用，供 Fedora、Arch 等不使用 `.deb` 的发行版使用。

发布校验要求两份产物都存在。二进制只需 glibc 2.34+、GTK3 与运行期 `libmpv`；全曲播放使用系统 Chrome / Chromium（Widevine），不绑定发行版。各发行版的依赖包名与浏览器官网安装方式见 `docs/LINUX.md`。Arch 打包模板在 `tool/arch/PKGBUILD`（AUR `flutify-bin`），复用 Release 的 `.deb`：每次发布只更新 `_tag`、`pkgver` 和 `SHA256SUMS.txt` 里的校验和，再用 `makepkg --printsrcinfo > .SRCINFO` 重新生成 AUR 元数据。
