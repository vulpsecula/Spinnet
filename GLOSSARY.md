# Spinnet Glossary

Use these terms in code, documentation and interface text. See the
[Handbook](HANDBOOK.md) for procedures and [PluginAPI](PluginAPI/README.md)
for the public contract. [Simplified Chinese](#simplified-chinese) lists the
corresponding terms and interface variants.

## Language

### Host and Plugins

**Host**: The Spinnet app. It presents the Menu, runs Actions and controls access to macOS and user data.
_Avoid_: Core, main app

**Plugin**: An installable package that supplies Commands to the Host.
_Avoid_: Extension, add-on

**Official Plugin**: A Plugin maintained in SpinnetPlugins. In the Welcome Guide, selecting a recommended Plugin also grants its requested access on installation.
_Avoid_: Bundled Plugin, built-in Plugin, first-party Plugin, shipped Plugin

**Refused Plugin**: An installed Plugin the Host cannot load. Its data and Menu Items remain available for repair or removal.
_Avoid_: Unavailable Plugin, broken Plugin, disabled Plugin

**Plugin Removal**: Removing a package and forgetting its access. Its Menu Items keep their Slots, and the user can keep its settings, storage and credentials.
_Avoid_: Delete Plugin, uninstall preset, clear Plugin

**Plugin Update**: A newer version of the same Plugin that retains its settings, storage and Menu Items. Broader access requires agreement before replacement.
_Avoid_: Reinstall, upgrade

**Update Source**: The GitHub repository a Plugin declares for future updates. It grants no authority.
_Avoid_: Registry, update URL, marketplace

**Plugin Installation Source**: Where the installed package came from. It may differ from the Update Source and grants no authority.
_Avoid_: Plugin origin, publisher

**Plugin Data Clearing**: Removing a Plugin's settings, storage, credentials, user-added hosts and view preferences while keeping its package, access and Menu Items.
_Avoid_: Plugin Removal, reset menu

**Plugin Storage**: Private data a Plugin persists across invocations. User preferences belong in Plugin Settings and secrets in credential storage.
_Avoid_: LocalStorage, cache, Plugin data, Plugin Settings

**Plugin Icon**: A Plugin's picture or system symbol in the Library. Commands without a Command Icon inherit it.
_Avoid_: Logo, App icon, Plugin image

**Plugin Tag**: A category from the published vocabulary used to filter Presets in the Library. It grants no access.
_Avoid_: Category, label, keyword

### Commands and Actions

**Command**: An operation a Plugin declares. It calls a Host Service directly or runs a script.
_Avoid_: Action type, function

**Command Icon**: A picture or system symbol identifying a Command and the Actions configured from it.
_Avoid_: Action icon, button image

**Host Command**: A Plugin Command that passes the Action's configuration directly to a Host Service without running a script.
_Avoid_: Built-in Plugin, Built-in Preset, native Action

**Host Service**: An operation the Host performs under the caller's authority. It has one `namespace.verb` ID across entry points.
_Avoid_: Capability, system API, Plugin-specific service

**Action**: A Command configured with inputs for one Menu Item. The same Command can supply several Actions.
_Avoid_: Command, operation, a button in a Plugin View (that is a View Action)

**Primary Action**: The Action a Menu Item runs by default.
_Avoid_: Default command

**Alternate Action**: An additional Action the user can expose on a Menu Item in Runtime Mode.
_Avoid_: Secondary command, option

### Menus and configuration

**Menu**: A radial arrangement of Menu Slots presented by the Host.
_Avoid_: Wheel, palette

**Menu Slot**: One evenly spaced position in a Menu. A Slot holds at most one Menu Item.
_Avoid_: Empty Menu Item, sector

**Menu Item**: A Slot's configured entry, with one Primary Action and optional Alternate Actions from the same Plugin.
_Avoid_: Sector, button

**Alternate Ring**: An arc of Alternate Actions outside a Menu Item in Runtime Mode.
_Avoid_: Secondary Menu, submenu, sub-ring

**Menu Item Alias**: A display name the user gives one Menu Item. Aliases need not be unique.
_Avoid_: Action title, Plugin name

**Menu Item Icon**: The icon displayed for a single Menu Item. A user choice overrides the icon inferred from its target, Command or Plugin.
_Avoid_: Slot icon, Action icon

**Menu Item Configuration**: One Menu Item's Actions, inputs, alias, icon, colour and exposed Alternate Actions. Other Menu Items keep their own configuration.
_Avoid_: Plugin Settings, Preset defaults, instance configuration

**Menu Editor**: The Settings surface for arranging Slots and configuring Menu Items.
_Avoid_: Overview, wheel editor

**Editor Mode**: The Menu inside the Menu Editor. Users can select and edit Menu Items without executing their Actions.
_Avoid_: Preview Menu, test Menu

**Welcome Guide**: The Host's walkthrough of System Permissions, triggers, Plugin installation and using the Menu.
_Avoid_: Onboarding, setup assistant, permission guide

**Lesson**: The Welcome Guide demonstration titled More Actions. It simulates Actions on a drawn screen. Try It runs real Actions.
_Avoid_: Demo, tutorial, tour

**Starter Menu**: An optional arrangement of Ready-to-Use Presets from installed Official Plugins that the Welcome Guide places on an empty default Menu.
_Avoid_: Default Menu, preset Menu, template Menu

**Runtime Mode**: The executable Menu the user opens outside Settings.
_Avoid_: Live preview, actual Menu

**Current App**: The App in front when the Menu opens. It determines the App Override. The Insertion Target is resolved separately.
_Avoid_: Focused App, App under the pointer, active App

**App Override**: A Slot arrangement or Menu Item change that applies only while a specific App is the Current App. Other Slots can still inherit Menu Items from the default Menu.
_Avoid_: App Menu, per-app profile, app-specific Menu

**Library**: The Settings collection of installed Plugins. It shows one Preset per loaded Plugin and the reason for each Refused Plugin.
_Avoid_: Plugin list, Action list

**Marketplace**: The Settings browser for discovering and installing published Plugins from GitHub repositories. Installed Plugins appear in the Library.
_Avoid_: Library, Plugin registry

**Menu Item Preset**: A Plugin's single recipe for creating a Menu Item, including its default Primary and Alternate Commands.
_Avoid_: Plugin, template Menu Item, default Action

**Ready-to-Use Preset**: A Preset whose defaults can create a Menu Item immediately. The user can still edit it.
_Avoid_: Non-configurable Preset, simple Plugin

**Setup-Required Preset**: A Preset that needs user input before it can create a Menu Item.
_Avoid_: Broken Preset, unavailable Plugin

**Configuration Sheet**: The modal editor for one Menu Item. Save commits its changes together and Cancel discards them.
_Avoid_: Submenu, secondary window, inspector

**Plugin Settings**: User choices shared by a Plugin's Menu Items. Individual settings can allow a per-item override.
_Avoid_: Menu Item Configuration, Preset defaults

**Appearance**: Global visual settings shared by Editor Mode and Runtime Mode. Each Menu Item keeps its own configuration.
_Avoid_: Menu Item Configuration, Plugin theme

**Configuration File**: A `.spinnetconfig` export of Menus, Plugins, agreed access, settings and storage. Import replaces the configuration. Credentials, Clipboard History entries and Activation are excluded.
_Avoid_: Backup, profile, preset

**Status Item**: Spinnet's icon in the macOS menu bar.
_Avoid_: Menu, tray icon

**Host Activity**: A Host entry for a Plugin's Effect or Task, including a retained ended Task. A Plugin can list and stop only its own activities.
_Avoid_: Plugin menu-bar content, background Plugin, status widget

**Effect**: A condition the Host maintains for a Plugin beyond an Action or Plugin View, such as keeping the Mac awake. It ends on expiry, Stop or loss of authority.
_Avoid_: Task, resident helper, background script

### Plugin Views

**Plugin View**: A panel the Host renders from data supplied by a Plugin. The Host owns the native controls and interaction.
_Avoid_: Popup, plugin window, custom UI

**Pin the view**: Keep a panel open and floating when focus moves elsewhere. This changes window behaviour only.
_Avoid_: Pin Item, pin a Plugin

**View Session**: The lifetime of an open Plugin View. The Host preserves Immediate State between script invocations and forwards only the events the interface defines.
_Avoid_: Long-running helper, view process

**View Page**: A destination within a Plugin View. Reusing the page ID refreshes the same page. A new ID changes pages.
_Avoid_: Command, window, Settings page

**View Component**: A building block of a Plugin View, such as a field, Collection or layout container.
_Avoid_: Native control, custom widget, HTML element

**Component Style**: Visual attributes a View Component declares for its content. The Host retains control of native interaction and accessibility.
_Avoid_: CSS, stylesheet, theme, Plugin theme

**Image Source**: A package resource or authorized network location for a View Component's picture. It grants no access. System symbols are icons.
_Avoid_: Image URL, asset path, file path, image API

**Collection**: A List or Grid. The Plugin supplies items and their order. The Host handles selection, navigation, scrolling and presentation.
_Avoid_: Table, results list, data source

**Collection Window**: The range of Collection positions held around the visible region. Other positions show placeholders until the Plugin supplies them.
_Avoid_: Page of results, batch, cache

**Collection Selection**: Selected items tracked by ID, one focused. A Collection defaults to single selection. The Host reports changes only when requested.
_Avoid_: Highlight, checked items (an Item Mark), selected text

**Immediate State**: Editing and navigation state the Host keeps by component identity until reset, including composition, caret, focus, selection and scroll position.
_Avoid_: UI state, view state, draft

**View Event**: A message to a Plugin during a View Session, such as a submission, a range request or a completed operation. Standard actions can run entirely in the Host.
_Avoid_: Callback, UI message

**Explicit Call**: The user invoking a configured Action. The interface determines whether a call enters an open View Session or starts a replacement invocation.
_Avoid_: Re-invocation, relaunch, refresh

**View Action**: A button or menu entry in a Plugin View that invokes a Host Service or sends a View Event.
_Avoid_: Action (a Menu Item's), shortcut, command button

**Item Action**: A View Action that runs once for the whole Collection Selection. It can be a default, a toggle or restricted to one item.
_Avoid_: Primary Action (a Menu Item's), row button, shortcut

**Item Mark**: A Plugin-defined name such as `favourite` on a Collection item. It sets the checked state of the corresponding toggle Item Action.
_Avoid_: Flag, tag, checked state

**Host-Run Source**: A Host Service observation tied to a visible page. It updates bound View Components and can deliver results to the Plugin without granting new access.
_Avoid_: Subscription, timer, polling, background refresh, live query

**Host-Fetched Section**: A section the Host fetches for a Plugin View. The Plugin chooses whether the Host displays the response directly or delivers it as a View Event.
_Avoid_: Result popup, remote section

**Host Surface**: A Host-owned window outside the Plugin View vocabulary. A Plugin can request it in response to a user gesture without learning its contents.
_Avoid_: Plugin window, privileged UI

**Insertion Target**: The App that receives text from the Host. The insertion rules resolve it independently of the panel's keyboard focus.
_Avoid_: Origin App, recent App, focused App (when the panel is meant)

**Requested Host Operation**: A Host Service request committed with a script's answer to a user gesture. The Host then resolves the target, checks authority, confirms when required and delivers the outcome.
_Avoid_: Callback, deferred Host Service, async call

**Host Confirmation**: A prompt the Host controls for an operation on a Host-resolved target. A Plugin cannot word or bypass it.
_Avoid_: Confirmation dialog (for a Plugin's own view), alert, consent

**App Target**: An opaque reference scoped to one Plugin and one running App instance. Knowing the App's identity grants no control.
_Avoid_: Process ID, app handle, app token

### Authority

**System Permission**: Access macOS grants the Host, such as Accessibility or Screen Recording.
_Avoid_: Capability, plugin permission

**Capability**: A Plugin's declared scope of access to a protected Host operation or data, with a stated purpose. The user grants access to the Plugin as a whole.
_Avoid_: System Permission, entitlement, optional permission

**Privacy & Permissions**: The Settings page for System Permissions, Sensitive Data Collection and retained Plugin data. The Library shows a Plugin's Capabilities.
_Avoid_: Plugin Settings, macOS System Settings

**Sensitive Data Collection**: The user's opt-in to ongoing collection and retention by the Host. A Plugin needs separate authority to read the data.
_Avoid_: Capability, System Permission, background Plugin permission

**Clipboard History Store**: Local copies the Host retains for Clipboard History. Collection requires opt-in. Plugin access is limited by type and retention period.
_Avoid_: Clipboard History Plugin database, pasteboard

**Pin Item**: Keep a Clipboard History entry at the top of matching results and exempt it from expiry. The window can still close and the user can still clear the entry.
_Avoid_: Pin the view, favourite

**Credential Use**: A Plugin declaration telling the Host how to apply a stored credential to an outgoing request. The Plugin sees neither the credential nor its derived values.
_Avoid_: Signing oracle, credential digest, API key access

### External Apps

**External App**: An app outside Spinnet that exposes an integration such as a URL scheme or Apple Events.
_Avoid_: Plugin, dependency

**External App Adapter**: A Plugin that uses App Scripts or Deep Link Templates for a particular External App.
_Avoid_: External App, universal app integration

**External App Connection**: A Command prerequisite managed in shared Plugin Settings. It identifies a required External App and grants no access.
_Avoid_: Initializer, setup Action

**App Script**: AppleScript a Plugin supplies to control one declared External App in a confined helper under a scoped Capability.
_Avoid_: Host adapter, AppleScript bridge

**Deep Link Template**: A Plugin-declared link with bounded parameters into an External App's URL interface. It has its own Capability.
_Avoid_: URL action, custom scheme

**Reviewed Tool Profile**: The Host-reviewed operations, inputs and results for a command-line tool. Plugins can select these operations without gaining shell access.
_Avoid_: Shell access, command runner, tool integration

**Task**: A confirmed operation that changes state through a Reviewed Tool Profile. The Host manages it independently of the Plugin View. Stopping requests cancellation without rollback. Recovery reports existing work without repeating it.
_Avoid_: Job, background process, effect (an effect, such as keep-awake, has its own lifetime)

### Plugin interface

**Documented Plugin Interface**: The public contract in [PluginAPI/](PluginAPI/README.md) for manifests, protocols, Commands, Host Services and SDKs. Compatible Plugins use one current interface.
_Avoid_: Host internals, private API, ABI

**Host Compatibility**: The Host release range a Plugin declares in `engines.spinnet`. The Host checks it before registration, separately from consent.
_Avoid_: Plugin API Level, SDK version, protocol version

**Plugin API Namespace**: The first segment of a Host Service ID, such as `clipboard` in `clipboard.write`. It groups operations and grants no authority.
_Avoid_: SDK area, module, Capability

### Licensing

**Spinnet-Owned Code**: Source and other material in Spinnet's own repositories that Spinnet has the right to license. It excludes third-party Plugins, dependencies, and separately licensed assets.
_Avoid_: Entire repository, all bundled code, open-source code

**Upstream Licence**: The licence supplied by the rights holder of a third-party Plugin, dependency, or asset. It continues to govern that material when Spinnet processes or distributes it.
_Avoid_: Spinnet License, marketplace licence

**Independent Plugin**: A Plugin that interacts with the Host exclusively through the Documented Plugin Interface and uses no Spinnet-Owned Code beyond what Spinnet publishes under a permissive licence for Plugin authors. Its Upstream Licence is not replaced by the Host's GPL solely because of that interaction.
_Avoid_: GPL Plugin, bundled code, Host module

**Official Build**: A Host compiled with `SPINNET_OFFICIAL_BUILD`. This enables the Trial and Activation Code. Build configuration and signing identity are separate choices.
_Avoid_: Paid version, release build, licensed build

**Spinnet Update**: Replacement of a released Official Build from Spinnet's signed update feed, preserving saved data and System Permissions.
_Avoid_: Host upgrade, release check, Plugin Update

**Trial**: The initial period of an Official Build on a Mac. All features remain available when it ends.
_Avoid_: Demo, evaluation period, free tier

**Activation Code**: A signed code that activates Official Builds permanently. The Host verifies it offline. It contains no personal data.
_Avoid_: Licence key, serial number, licence (the GPL is the Licence)

## Simplified Chinese

[LocalizationCompletenessTests](Tests/SpinnetHostTests/LocalizationCompletenessTests.swift)
reads this table to check each definition and the wording in the Host's
[String Catalog](Sources/SpinnetHost/Resources/Localizable.xcstrings).
Lesson names the demonstration. Its screen title is More Actions (更多动作).

| Term | 简体中文 |
| --- | --- |
| Host | 宿主 |
| Plugin | 插件 |
| Official Plugin | 官方插件 |
| Refused Plugin | 被拒插件 |
| Plugin Removal | 移除插件 |
| Plugin Update | 插件更新 |
| Update Source | 更新源 |
| Plugin Installation Source | 插件安装来源 |
| Plugin Data Clearing | 清理插件数据 |
| Plugin Storage | 插件存储 |
| Plugin Icon | 插件图标 |
| Plugin Tag | 插件标签 |
| Command | 命令 |
| Command Icon | 命令图标 |
| Host Command | 宿主命令 |
| Host Service | 宿主服务 |
| Action | 动作 |
| Primary Action | 主要动作 |
| Alternate Action | 备选动作 |
| Menu | 菜单 |
| Menu Slot | 菜单槽位 |
| Slot | 槽位 |
| Menu Item | 菜单项 |
| Alternate Ring | 备选环 |
| Menu Item Alias | 菜单项别名 |
| Menu Item Icon | 菜单项图标 |
| Menu Item Configuration | 菜单项配置 |
| Menu Editor | 菜单编辑器 |
| Editor Mode | 编辑模式 |
| Welcome Guide | 欢迎指南 |
| Lesson | 演示步骤 |
| Starter Menu | 入门菜单 |
| Runtime Mode | 运行模式 |
| Current App | 当前 App |
| App Override | App 覆盖 |
| Library | 资源库 |
| Marketplace | 插件市场 |
| Menu Item Preset | 菜单项预设 |
| Preset | 预设 |
| Ready-to-Use Preset | 即用预设 |
| Setup-Required Preset | 需设置的预设 |
| Configuration Sheet | 配置表单 |
| Plugin Settings | 插件设置 |
| Appearance | 外观 |
| Configuration File | 配置文件 |
| Status Item | 菜单栏图标 |
| Host Activity | 宿主活动 |
| Effect | 效果 |
| Plugin View | 插件视图 |
| Pin the view | 固定视图 |
| View Session | 视图会话 |
| View Page | 视图页面 |
| View Component | 视图组件 |
| Component Style | 组件样式 |
| Image Source | 图像来源 |
| Collection | 集合 |
| Collection Window | 集合窗口 |
| Collection Selection | 集合选择 |
| Immediate State | 即时状态 |
| View Event | 视图事件 |
| Explicit Call | 显式调用 |
| View Action | 视图动作 |
| Item Action | 条目动作 |
| Item Mark | 条目标记 |
| Host-Run Source | 宿主运行源 |
| Host-Fetched Section | 宿主获取区块 |
| Host Surface | 宿主界面 |
| Insertion Target | 插入目标 |
| Requested Host Operation | 请求的宿主操作 |
| Host Confirmation | 宿主确认 |
| App Target | App 目标 |
| System Permission | 系统权限 |
| Capability | 能力 |
| Privacy & Permissions | 隐私与权限 |
| Sensitive Data Collection | 敏感数据收集 |
| Clipboard History Store | 剪贴板历史存储 |
| Clipboard History | 剪贴板历史 |
| Pin Item | 置顶条目 |
| Pin Items | 置顶所选条目 |
| Credential Use | 凭据使用 |
| External App | 外部 App |
| External App Adapter | 外部 App 适配器 |
| External App Connection | 外部 App 连接 |
| App Script | App 脚本 |
| Deep Link Template | 深层链接模板 |
| Reviewed Tool Profile | 已审核的工具配置 |
| Task | 任务 |
| Documented Plugin Interface | 公开插件接口 |
| Host Compatibility | 宿主兼容性 |
| Plugin API Namespace | 插件 API 命名空间 |
| Spinnet-Owned Code | Spinnet 自有代码 |
| Upstream Licence | 上游许可证 |
| Independent Plugin | 独立插件 |
| Official Build | 官方构建 |
| Spinnet Update | Spinnet 更新 |
| Trial | 试用期 |
| Activation Code | 激活码 |
