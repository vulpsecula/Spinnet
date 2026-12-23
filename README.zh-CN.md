<!-- markdownlint-disable MD013 MD033 MD041 -->
<div align="center">

<a href="https://spinnet.vulpsecula.com"><img src="Resources/IconDesign/References/AppIcon.png" alt="Spinnet 应用图标" width="120" height="120"></a>

# Spinnet

<!-- markdownlint-disable-next-line MD001 -->
### 将日常操作收拢到指针处

鼠标按键、触控板或键盘快捷键唤出菜单。<br>
手不离鼠标、不切焦点，随时随地对当前 App 执行快捷动作。

<p align="center">
  <a href="https://github.com/vulpsecula/Spinnet/releases"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/github/tag/vulpsecula/Spinnet.svg?variant=ghost&amp;font=geist-mono&amp;mode=dark&amp;label=RELEASE&amp;logo=lu:Tag&amp;valueColor=60A5FA" /><img alt="最新版本" src="https://shieldcn.dev/github/tag/vulpsecula/Spinnet.svg?variant=ghost&amp;font=geist-mono&amp;mode=light&amp;label=RELEASE&amp;logo=lu:Tag&amp;valueColor=2563EB" /></picture></a>
  <a href="https://github.com/vulpsecula/Spinnet/stargazers"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/github/stars/vulpsecula/Spinnet.svg?variant=ghost&amp;font=geist-mono&amp;mode=dark&amp;label=STARS&amp;logo=lu:Star&amp;valueColor=FBBF24" /><img alt="GitHub Stars" src="https://shieldcn.dev/github/stars/vulpsecula/Spinnet.svg?variant=ghost&amp;font=geist-mono&amp;mode=light&amp;label=STARS&amp;logo=lu:Star&amp;valueColor=D97706" /></picture></a>
  <a href="https://github.com/vulpsecula/SpinnetPlugins"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/PLUGINS-SpinnetPlugins.svg?variant=ghost&amp;font=geist-mono&amp;mode=dark&amp;logo=lu:Blocks&amp;valueColor=A78BFA" /><img alt="官方插件" src="https://shieldcn.dev/badge/PLUGINS-SpinnetPlugins.svg?variant=ghost&amp;font=geist-mono&amp;mode=light&amp;logo=lu:Blocks&amp;valueColor=7C3AED" /></picture></a>
  <br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/MACOS-13%2B.svg?variant=ghost&amp;font=geist-mono&amp;mode=dark&amp;logo=apple" /><img alt="支持 macOS 13 及以上" src="https://shieldcn.dev/badge/MACOS-13%2B.svg?variant=ghost&amp;font=geist-mono&amp;mode=light&amp;logo=apple" /></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/SWIFT-APPKIT.svg?variant=ghost&amp;font=geist-mono&amp;mode=dark&amp;logo=swift&amp;valueColor=FB923C" /><img alt="基于 Swift 与 AppKit 构建" src="https://shieldcn.dev/badge/SWIFT-APPKIT.svg?variant=ghost&amp;font=geist-mono&amp;mode=light&amp;logo=swift&amp;valueColor=EA580C" /></picture>
  <a href="LICENSE"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/HOST-GPL--3.0--only.svg?variant=ghost&amp;font=geist-mono&amp;mode=dark&amp;logo=lu:Scale" /><img alt="宿主许可证：GPL-3.0-only" src="https://shieldcn.dev/badge/HOST-GPL--3.0--only.svg?variant=ghost&amp;font=geist-mono&amp;mode=light&amp;logo=lu:Scale" /></picture></a>
  <a href="PluginAPI/LICENSE"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/PLUGIN_API-MIT.svg?variant=ghost&amp;font=geist-mono&amp;mode=dark&amp;logo=lu:FileCode2&amp;valueColor=4ADE80" /><img alt="插件接口许可证：MIT" src="https://shieldcn.dev/badge/PLUGIN_API-MIT.svg?variant=ghost&amp;font=geist-mono&amp;mode=light&amp;logo=lu:FileCode2&amp;valueColor=16A34A" /></picture></a>
</p>

**[官网](https://spinnet.vulpsecula.com)** &nbsp;·&nbsp; **[赞助支持](#赞助支持)** &nbsp;·&nbsp; **[开发理念](#spinnet-开发理念)** &nbsp;·&nbsp; **[快速开始](#快速开始)** &nbsp;·&nbsp; **[官方插件](#官方插件)** &nbsp;·&nbsp; **[整体架构](#整体架构)** &nbsp;·&nbsp; **[插件接口](PluginAPI/README.md)** &nbsp;·&nbsp; **[常见问题](#常见问题)** &nbsp;·&nbsp; **[开源致谢](#开源致谢)** &nbsp;·&nbsp; [English](README.md) · **简体中文**

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Resources/README/menu-editor-zh-dark.png">
  <img src="Resources/README/menu-editor-zh-light.png" width="900" alt="Spinnet 菜单编辑器：左侧为悬浮在珠光舞台上的八槽位环形菜单，右侧为插件资源库">
</picture>

</div>

<br>

## 赞助支持

<p>
  <a href="https://github.com/sponsors/vulpsecula"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/GitHub_Sponsors.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=githubsponsors&amp;logoColor=F472B6" /><img alt="GitHub Sponsors" src="https://shieldcn.dev/badge/GitHub_Sponsors.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=githubsponsors&amp;logoColor=EA4AAA" /></picture></a>
  <a href="https://ko-fi.com/vulpsecula"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Ko--fi.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=kofi&amp;logoColor=FF5E5B" /><img alt="Ko-fi" src="https://shieldcn.dev/badge/Ko--fi.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=kofi&amp;logoColor=FF5E5B" /></picture></a>
  <br>
  <a href="https://etherscan.io/address/0xa32c9aEBb393FE8f67De03284B76Ed1FFD716504"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/EVM-0xa32c9aEBb393FE8f67De03284B76Ed1FFD716504.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=ethereum&amp;logoColor=818CF8" /><img alt="EVM: 0xa32c9aEBb393FE8f67De03284B76Ed1FFD716504" src="https://shieldcn.dev/badge/EVM-0xa32c9aEBb393FE8f67De03284B76Ed1FFD716504.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=ethereum&amp;logoColor=627EEA" /></picture></a>
  <a href="https://mempool.space/address/bc1qm3947wss3w93jltfxxpkekaq9dm484mrksymay"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Bitcoin-bc1qm3947wss3w93jltfxxpkekaq9dm484mrksymay.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=bitcoin&amp;logoColor=F7931A" /><img alt="Bitcoin: bc1qm3947wss3w93jltfxxpkekaq9dm484mrksymay" src="https://shieldcn.dev/badge/Bitcoin-bc1qm3947wss3w93jltfxxpkekaq9dm484mrksymay.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=bitcoin&amp;logoColor=F7931A" /></picture></a>
  <a href="https://solscan.io/account/E3EjNVh5Y64uoTHbxYwhb4rikM7yo1Ehu8wXuzCJoip6"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Solana-E3EjNVh5Y64uoTHbxYwhb4rikM7yo1Ehu8wXuzCJoip6.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=solana&amp;logoColor=A855F7" /><img alt="Solana: E3EjNVh5Y64uoTHbxYwhb4rikM7yo1Ehu8wXuzCJoip6" src="https://shieldcn.dev/badge/Solana-E3EjNVh5Y64uoTHbxYwhb4rikM7yo1Ehu8wXuzCJoip6.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=solana&amp;logoColor=9945FF" /></picture></a>
  <a href="https://tronscan.org/#/address/TPqniE4EvT4pBfBYSh8jd92GLr5rupBaL6"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Tron-TPqniE4EvT4pBfBYSh8jd92GLr5rupBaL6.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=lu:Send&amp;logoColor=F87171" /><img alt="Tron: TPqniE4EvT4pBfBYSh8jd92GLr5rupBaL6" src="https://shieldcn.dev/badge/Tron-TPqniE4EvT4pBfBYSh8jd92GLr5rupBaL6.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=lu:Send&amp;logoColor=FF0013" /></picture></a>
</p>

## Spinnet 开发理念

键盘启动器需要离开鼠标并切走焦点，传统鼠标工具往往只能将侧键绑死单一快捷键。Spinnet 在指针处直接展开原生环形菜单，将菜单槽位与权限边界完全交还给你：

- **布局完全自主**：安装或插件更新仅向资源库添加预设，从不自动改写你的菜单项或 App 覆盖，保留肌肉记忆。
- **原地不切焦点**：菜单悬浮于当前 App 之上；点按或拖拽执行主要动作，向外滑过边缘即可从备选环选取备选动作。
- **纯原生零驻留**：宿主以纯 AppKit 渲染所有界面与插件视图，无 WebView 与常驻进程，脚本辅助进程按需拉起、用完即退。
- **三层权限隔离**：macOS 系统权限、敏感数据收集与单插件的能力授权在 **设置 → 隐私与权限** 中分层独立管控。

适合手在鼠标或触控板上、希望以手势就地触发高频操作的用户；若偏好纯键盘文本命令栏，[Raycast](https://www.raycast.com) 或 [Tinycast](https://github.com/abue-ammar/tinycast) 仍是理想选择。

## 快速开始

**1 · 获取 Spinnet**。从 **[GitHub Releases](https://github.com/vulpsecula/Spinnet/releases)**（或 **[spinnet.vulpsecula.com](https://spinnet.vulpsecula.com)**）下载最新 DMG，或者在仓库根目录从源码构建并运行打包好的宿主应用：

```sh
./script/build_and_run.sh
```

<sub>源码构建需要 macOS 13 及以上系统、Xcode 的 Swift 工具链，以及钥匙串中稳定的代码签名身份（`Vulpsecula Software` 或 `Apple Development` 证书），以便重新构建后保留 macOS 辅助功能授权。首次打开下载的官方构建 DMG 时，请在 **系统设置 → 隐私与安全性** 中点击“仍要打开”；签名原因见下方[常见问题](#常见问题)。</sub>

**2 · 完成欢迎指南**。Spinnet 应用本体不包含任何插件。首次启动且未安装插件时，**欢迎指南**会带你配置系统权限、选择触发方式、从 **[SpinnetPlugins](https://github.com/vulpsecula/SpinnetPlugins)** 一键下载勾选的官方插件、在空白默认菜单中摆好入门菜单，并让你在真实菜单上亲自试一次“拷贝所选文本”与“粘贴”，随后进入菜单编辑器。

如果在本地开发时已有 `SpinnetPlugins` 仓库检出，也可以直接通过安装路径导入全部本地插件包：

```sh
./script/build_and_run.sh --install-plugins ../SpinnetPlugins --verify
```

**3 · 打开菜单**。在屏幕任意位置按下鼠标**侧键 1**（默认触发器），指向菜单项并点按即可运行；开启**点按并拖移**后，按下、滑向目标并松开即可一气呵成。你也可以在 **设置 → 菜单** 中录制其他鼠标按键、设置键盘快捷键，或启用**三指** / **四指**触控板轻放手势。

## 官方插件

Spinnet 本体刻意不内置任何插件。采用 MIT 许可的官方插件独立维护在 **[SpinnetPlugins](https://github.com/vulpsecula/SpinnetPlugins)** 中，安装、更新与移除流程与第三方插件完全一致：

| 领域 | 官方插件 |
| :--- | :--- |
| **选区与文本** | **拷贝所选文本** · **剪切** · **粘贴** · **智能跳转**（从所选文本打开链接、路径或搜索）· **翻译** · **Bob** |
| **屏幕与窗口** | **截图**（截取区域、窗口、全屏）· **Shottr** · **窗口位置**（居中、最大化、左右分屏）· **当前 App**（关闭窗口、退出当前 App） |
| **打开与系统联动** | **打开应用程序** · **打开 URL**（通过无 Cookie 的 HTTPS 自动获取网站图标）· **打开文件** · **打开文件夹** · **运行键盘快捷键** · **运行 macOS 服务** · **运行快捷指令** |
| **工具与系统状态** | **剪贴板历史** · **保持唤醒** · **Homebrew**（搜索、查看已安装、更新、服务、软件源、诊断与清理）· **系统监视器** · **Spotify** |

## 整体架构

插件不会链接宿主内部模块，不能任意发起网络连接、执行任意 Shell 命令或自行绘制窗口。所有越界交互都经由宿主的受控边界完成：

| 模块 | 职责 |
| :--- | :--- |
| **`SpinnetHost`** | AppKit 环形菜单、HID 与触控板触发器、设置窗口、宿主界面（剪贴板历史、任务详情、宿主确认）以及宿主命令执行。 |
| **`SpinnetCore`** | 清单与 JSON Schema 校验、宿主兼容性检查（`engines.spinnet`）、菜单几何布局、持久化存储以及仅当前用户可读的剪贴板历史存储。 |
| **`SpinnetPluginHelper`** | 按插件隔离的 JavaScriptCore 执行进程，仅在运行脚本命令时按需拉起；空闲状态、打开菜单与执行宿主命令均不启动辅助进程。 |
| **`SpinnetReviewedTools`** | 面向 Homebrew 等外部工具的强类型已审核的工具配置执行层。提权认证由系统 `sudo`/PAM 通过签名 askpass 辅助程序直接处理，Spinnet 从不保存密码，也不会把密码暴露给插件。 |
| **[`PluginAPI/`](PluginAPI/README.md)** | 采用 MIT 许可发布的公开插件接口：分主题参考文档、Draft 2020-12 JSON Schemas、内置 JS/TS SDK 类型定义、一致性测试夹具与 `SpinnetPluginTestKit`。 |

密钥与凭据同样遵循宿主代理原则：API 密钥保存在 macOS 钥匙串中，插件只能声明**凭据使用**（Credential Use）方式，由宿主在发出 HTTPS 请求时注入或签名，插件脚本全程看不到密钥原文或派生值。

## 常见问题

<details>
<summary><strong>为什么 Spinnet 应用本体里不预装任何插件？</strong></summary>

<br>

将所有命令放入独立安装的插件中，意味着官方插件相比第三方插件没有任何内部特权后门。[SpinnetPlugins](https://github.com/vulpsecula/SpinnetPlugins) 中的每一个包都只调用 `PluginAPI/` 发布的[公开插件接口](PluginAPI/README.md)，经历完全相同的能力审核，不需要时也可以彻底移除。首次启动时，欢迎指南支持一键安装推荐的入门官方插件。

</details>

<details>
<summary><strong>打开下载的 DMG 时，macOS 提示“无法验证开发者”怎么办？</strong></summary>

<br>

官方构建使用 Spinnet 自签名的 **“Vulpsecula Software”** 证书而非 Apple Developer ID 签名，且未经公证。首次打开时，请前往 **系统设置 → 隐私与安全性** 点击“仍要打开”。由于每次发布都使用同一张固定证书签名，你授予的“辅助功能”与“屏幕录制”系统权限在后续通过 Sparkle 执行 Spinnet 更新后依然有效，无需重新授权。

</details>

<details>
<summary><strong>30 天试用期、激活码与源码构建有什么区别？</strong></summary>

<br>

- **官方构建**（发布的 DMG，或加 `--official` 编译的构建）在首次启动时开启包含完整功能的 30 天**试用期**。试用期结束后，**所有功能依然照常可用**；Spinnet 仅在“关于”页显示状态，并在启动时每天最多弹出一次轻量提醒窗口，绝不会在唤出菜单时打断你。
- **激活码**（`SPN1-…`）一次购买终身有效，由宿主使用内置的 Ed25519 公钥在本地离线验签，没有激活服务器、无需注册账号、零遥测上报，也不限制设备数量。
- **源码构建**（直接运行 `./script/build_and_run.sh`，不带 `--official`）没有试用期限制、不存储任何激活状态，也不会被自动更新替换为官方构建。无论哪种构建，你都完整享有 `GPL-3.0-only` 授予的全部自由软件权利。

</details>

<details>
<summary><strong>为 Spinnet 开发插件，我的插件也必须使用 GPL 协议吗？</strong></summary>

<br>

不需要。只要你的**独立插件**仅通过 MIT 许可的[公开插件接口](PluginAPI/README.md)与宿主交互，且仅引用 `PluginAPI/` 下以宽松许可发布的内容，插件就保留其自身的上游许可证。社区插件可以选择任意经 OSI 批准的开源许可证。

</details>

## 开发与验证

需要 **macOS 13+** 与 **Xcode 的 Swift 工具链**（Swift 5.9+）：

```sh
# 构建、签名并启动开发版应用（com.vulpsecula.SpinnetHost.dev）
./script/build_and_run.sh

# 运行完整的 SwiftPM 测试套件（测试窗口默认全透明且点击穿透，绝不抢占当前焦点）
swift test

# 校验 Draft 2020-12 插件 Schema、一致性夹具与打包脚本
uv run --locked --script script/check_plugin_schemas.py
uv run --no-project python -B -m unittest discover -s Tests/Tooling -v
```

开发构建（`com.vulpsecula.SpinnetHost.dev`）将其设置、系统权限与用户数据独立保存在 `~/Library/Application Support/Spinnet Dev` 中，与正式版（`Spinnet`）互不干扰，可同机共存。

### 延伸阅读

- **[使用与开发手册（HANDBOOK.md）](HANDBOOK.md)**：完整使用说明、触发延迟机制、隐私边界、发布签名与模块职责。
- **[领域术语表（GLOSSARY.md）](GLOSSARY.md)**：代码、文档与 `Localizable.xcstrings` 共同遵循的中英文标准术语表。
- **[宿主设计规范（DESIGN.md）](DESIGN.md)**：Liquid Glass 视觉令牌、字号层级、同心圆角规则、弹簧动效与 AppKit 组件尺寸。
- **[公开插件接口（PluginAPI/README.md）](PluginAPI/README.md)**：[入门指南](PluginAPI/getting-started.md)、[分主题参考](PluginAPI/reference/README.md)、[服务目录](PluginAPI/catalogue.json)、[TypeScript 类型定义](PluginAPI/sdk/spinnet.d.ts)与一致性夹具。
- **[官方插件仓库（SpinnetPlugins）](https://github.com/vulpsecula/SpinnetPlugins)**：可直接安装的 `.spinnetplugin` 插件包与完整示例。

## 开源致谢

<p>
  <a href="https://github.com/sparkle-project/Sparkle"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Sparkle.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=lu:Sparkles" /><img alt="Sparkle" src="https://shieldcn.dev/badge/Sparkle.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=lu:Sparkles" /></picture></a>
  <a href="https://github.com/phosphor-icons/core"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Phosphor_Icons.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=phosphoricons" /><img alt="Phosphor Icons" src="https://shieldcn.dev/badge/Phosphor_Icons.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=phosphoricons" /></picture></a>
  <a href="https://github.com/dmgbuild/dmgbuild"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/dmgbuild.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=lu:Disc" /><img alt="dmgbuild" src="https://shieldcn.dev/badge/dmgbuild.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=lu:Disc" /></picture></a>
  <a href="https://github.com/python-jsonschema/jsonschema"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/jsonschema.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=json" /><img alt="jsonschema" src="https://shieldcn.dev/badge/jsonschema.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=json" /></picture></a>
  <a href="https://github.com/python-jsonschema/referencing"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/referencing.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=lu:Link" /><img alt="referencing" src="https://shieldcn.dev/badge/referencing.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=lu:Link" /></picture></a>
  <a href="https://github.com/python-pillow/Pillow"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Pillow.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=python" /><img alt="Pillow" src="https://shieldcn.dev/badge/Pillow.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=python" /></picture></a>
  <a href="https://github.com/linebender/resvg"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/resvg.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=lu:PenTool" /><img alt="resvg" src="https://shieldcn.dev/badge/resvg.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=lu:PenTool" /></picture></a>
  <a href="https://github.com/baseplate-admin/resvg-py"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/resvg--py.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=python" /><img alt="resvg-py" src="https://shieldcn.dev/badge/resvg--py.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=python" /></picture></a>
  <a href="https://github.com/Duoasa/Liquid-Glass-Design-Spec"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Liquid_Glass_Design_Spec.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=lu:Layers" /><img alt="Liquid Glass Design Spec" src="https://shieldcn.dev/badge/Liquid_Glass_Design_Spec.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=lu:Layers" /></picture></a>
  <a href="https://github.com/google-labs-code/design.md"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Google_Labs_DESIGN.md.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=google" /><img alt="Google Labs DESIGN.md" src="https://shieldcn.dev/badge/Google_Labs_DESIGN.md.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=google" /></picture></a>
  <a href="https://github.com/jal-co/shieldcn"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/shieldcn.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=shieldcn" /><img alt="shieldcn" src="https://shieldcn.dev/badge/shieldcn.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=shieldcn" /></picture></a>
</p>

## 许可证

Copyright © 2026 Vulpsecula Software and the Spinnet contributors.

Spinnet 宿主及应用源码采用 **[GPL-3.0-only](LICENSE)** 许可证发布；公开的 **[公开插件接口](PluginAPI/LICENSE)**（`PluginAPI/`）与 **[官方插件](https://github.com/vulpsecula/SpinnetPlugins)** 采用 **MIT** 许可证发布。关于二进制分发、代码贡献与品牌商标政策，请参阅[手册许可证章节](HANDBOOK.md#licence)。
