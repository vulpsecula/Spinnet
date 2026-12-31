# Spinnet

Spinnet is a mouse-first macOS action environment centered on a radial menu. This glossary defines the language used to describe what the host and plugins offer, what users configure, and how authority is granted.

## Language

### Host and Plugins

**Host**:
The trusted Spinnet application that presents menus, coordinates execution, and provides controlled access to operating-system facilities.
_Avoid_: Core, main app

**Plugin**:
An installable provider of Commands that extends Spinnet without becoming part of the Host.
_Avoid_: Extension, add-on

**Official Plugin**:
A Plugin maintained in SpinnetPlugins and offered by the Welcome Guide. Installing a recommended one there agrees to its access without asking; it has no other standing. Once installed, it is updated and removed like any other Plugin.
_Avoid_: Bundled Plugin, built-in Plugin, first-party Plugin, shipped Plugin

**Refused Plugin**:
An installed Plugin whose package or interface declaration the Host cannot load. Its configuration and data remain available for replacement or removal, and its Menu Items report why it is unavailable.
_Avoid_: Unavailable Plugin, broken Plugin, disabled Plugin

**Plugin Removal**:
Removing a Plugin from the Library while retaining its Menu Items as unavailable. When it has Plugin Settings, Plugin Storage or credentials, the user chooses whether to keep them; what they agreed to is always forgotten. A removal can be undone for a few seconds, which brings all of it back.
_Avoid_: Delete Plugin, uninstall preset, clear Plugin

**Plugin Update**:
Replacing an installed Plugin's package with a newer version of the same Plugin, keeping its Plugin Storage, Plugin Settings and Menu Items. When the newer version's Capabilities reach further, the installed version stays until the user agrees to them.
_Avoid_: Reinstall, upgrade

**Update Source**:
The GitHub repository a Plugin declares as where newer versions of it are published. The Host accepts a Plugin Update from it only for the same Plugin identity, and it grants no authority.
_Avoid_: Registry, update URL, marketplace

**Plugin Installation Source**:
Where the installed Plugin package was obtained, such as a local package or a GitHub repository. It is independent of the Plugin's Update Source and grants no authority.
_Avoid_: Plugin origin, publisher

**Plugin Data Clearing**:
Forgetting the Plugin Settings, Plugin Storage, credentials, hosts the user added and Host view preferences of a Plugin while keeping its Menu Items, any installed package and what the user agreed to for it.
_Avoid_: Plugin Removal, reset menu

**Plugin Storage**:
Data a Plugin keeps for itself between invocations and launches, which only that Plugin can reach. It holds the Plugin's own data, never the user's choices or a secret.
_Avoid_: LocalStorage, cache, Plugin data, Plugin Settings

**Plugin Icon**:
The picture or system symbol a Plugin declares to identify itself in the Library and for any of its Commands that declare none.
_Avoid_: Logo, App icon, Plugin image

**Plugin Tag**:
A category from the published vocabulary that a Plugin declares to file its Menu Item Preset in the Library. It grants nothing and is distinct from an Item Mark.
_Avoid_: Category, label, keyword

### Commands and Actions

**Command**:
A callable operation a Plugin declares, before user-specific configuration is applied. A Command either runs one Host Service directly, which makes it a Host Command, or runs the Plugin's script, which may call Host Services.
_Avoid_: Action type, function

**Command Icon**:
The picture or system symbol a Command declares to identify the Actions configured from it.
_Avoid_: Action icon, button image

**Host Command**:
A Command that directly names a Host Service and uses the Action’s configuration as its input, without running a script. It is supplied by a Plugin and follows that Plugin’s declared interface vocabulary.
_Avoid_: Built-in Plugin, Built-in Preset, native Action

**Host Service**:
A controlled, Plugin-independent operation the Host performs under the caller’s authority. The current interface identifies it by one `namespace.verb` ID across supported entry points.
_Avoid_: Capability, system API, Plugin-specific service

**Action**:
A configured instance of a Command, ready to execute: the Command together with the user's input for it, held by a Menu Item. Multiple Actions may be configured from the same Command.
_Avoid_: Command, operation, a button in a Plugin View (that is a View Action)

**Primary Action**:
The Action executed by the Menu Item's default gesture or left-click.
_Avoid_: Default command

**Alternate Action**:
An additional Action associated with a Menu Item that its configuration may expose in Runtime Mode rather than execute by the default gesture.
_Avoid_: Secondary command, option

### Menus and configuration

**Menu**:
A radial collection of Menu Items presented by the Host.
_Avoid_: Wheel, palette

**Menu Slot**:
An evenly distributed position in a Menu that may be empty or occupied by one Menu Item.
_Avoid_: Empty Menu Item, sector

**Menu Item**:
A configured entry that occupies a Menu Slot, binds one Primary Action, and may expose Alternate Actions, all configured from the Commands of one Plugin.
_Avoid_: Sector, button

**Alternate Ring**:
An arc outside one Menu Item's wedge that presents its Alternate Actions in Runtime Mode, as the alternative to listing them in a context menu.
_Avoid_: Secondary Menu, submenu, sub-ring

**Menu Item Alias**:
A user-defined display name for one Menu Item, independent of its Preset, Plugin, and Action names and not required to be unique. Without one, the Menu Item goes by the name of the website, file, folder or App the user has its Primary Action open, else by its Plugin's name.
_Avoid_: Action title, Plugin name

**Menu Item Icon**:
The icon a Menu Item shows: the user's own choice for it, a system symbol, a Lucide icon or a picture, else the icon of the website, file, folder or App its Primary Action opens, else its Plugin Icon as the Library shows it. A Menu Item given another Primary Action than its Preset's default shows that Command's Command Icon, unless its Plugin stands for an App. One in a single colour can also take a colour the user chooses.
_Avoid_: Slot icon, Action icon

**Menu Item Configuration**:
One Menu Item's own settings: its Actions and their inputs, its alias, its own icon and icon colour, and which Alternate Actions it exposes. It is edited in the Menu Item's Configuration Sheet and is separate from the Plugin Settings it shares with other Menu Items.
_Avoid_: Plugin Settings, Preset defaults, instance configuration

**Menu Editor**:
The settings surface where a user configures a Menu by arranging Menu Items and the Actions they expose.
_Avoid_: Overview, wheel editor

**Editor Mode**:
The non-executing presentation of a Menu inside the Menu Editor.
_Avoid_: Preview Menu, test Menu

**Welcome Guide**:
The Host's first-run walkthrough of System Permissions, how to open the Menu and which Official Plugins to install. The user then installs one more Plugin from the Marketplace, drags it onto the Menu and runs Actions on the real Menu. It ends with a Lesson and opens the Menu Editor. It opens at a launch with no Plugin installed until completed or skipped, and General reopens it.
_Avoid_: Onboarding, setup assistant, permission guide

**Lesson**:
A step of the Welcome Guide that plays what Actions do on a drawn screen and runs none of them. It shows Actions for every App and Actions for one App.
_Avoid_: Demo, tutorial, tour

**Starter Menu**:
The Menu Items the Welcome Guide places in an empty default Menu before the user tries it out, if any of its Official Plugins is installed and the user did not choose an empty Menu. Each comes from a Ready-to-Use Preset, so none needs a Configuration Sheet.
_Avoid_: Default Menu, preset Menu, template Menu

**Runtime Mode**:
The executable presentation of a Menu when the user invokes it outside Settings.
_Avoid_: Live preview, actual Menu

**Current App**:
The App in front when the user invokes a Menu, which stays in front behind the Menu. It selects the App Override that applies and is distinct from an Insertion Target.
_Avoid_: Focused App, App under the pointer, active App

**App Override**:
A change to the Menu's Slots or their Menu Items that applies only while one App is the Current App. An App can add or remove Slots and still inherit Menu Items from the default Menu.
_Avoid_: App Menu, per-app profile, app-specific Menu

**Library**:
The settings collection from which the user adds Menu Items: one Menu Item Preset per Plugin, filterable by Plugin Tag, followed by any Refused Plugins with their reasons.
_Avoid_: Plugin list, Action list

**Menu Item Preset**:
A recipe exposed as one Library entry for creating a Menu Item. Each Plugin exposes one Preset that selects default Primary and Alternate Commands from those it provides.
_Avoid_: Plugin, template Menu Item, default Action

**Ready-to-Use Preset**:
A Menu Item Preset whose defaults are complete and valid, allowing it to create a Menu Item without initial configuration.
_Avoid_: Non-configurable Preset, simple Plugin

**Setup-Required Preset**:
A Menu Item Preset that needs user-specific values in a Configuration Sheet before it can create a Menu Item.
_Avoid_: Broken Preset, unavailable Plugin

**Configuration Sheet**:
A modal settings surface for editing one Menu Item's Menu Item Configuration before saving or cancelling the changes.
_Avoid_: Submenu, secondary window, inspector

**Plugin Settings**:
User configuration shared by a Plugin’s Menu Items, distinct from one Menu Item’s own configuration and from Plugin-owned data. A setting may allow a Menu Item override.
_Avoid_: Menu Item Configuration, Preset defaults

**Appearance**:
The global visual configuration shared by a Menu's Editor Mode and Runtime Mode, excluding anything in a Menu Item Configuration.
_Avoid_: Menu Item Configuration, Plugin theme

**Configuration File**:
A file the user exports in General that holds everything needed to set Spinnet up the same way: the Menu with its App Overrides, the installed Plugins with their settings, data and agreed access, and Spinnet's own settings. It never holds Plugin credentials, Clipboard History entries or the activation. Importing one replaces the present configuration.
_Avoid_: Backup, profile, preset

**Status Item**:
Spinnet's icon in the macOS menu bar, distinct from the radial Menu.
_Avoid_: Menu, tray icon

**Host Activity**:
A Host-generated entry for a resource owned by a Plugin, such as a keep-awake Effect or a Task, including an ended Task retained according to the user’s General setting or until the user clears it. The Status Item names its owner and state and offers the resource's Stop control; a Plugin can list and stop only its own entries. Retained ended Tasks are bounded and may be evicted to admit new Host Activities.
_Avoid_: Plugin menu-bar content, background Plugin, status widget

**Effect**:
A Host-owned system condition intentionally held for a Plugin after its Action ends, such as keeping the Mac and display awake while idle. It survives Plugin View closure, has an explicit lifetime and releases its resource when stopped or its owner becomes invalid. It is separate from a Task's mutating work.
_Avoid_: Task, resident helper, background script

### Plugin Views

**Plugin View**:
The interface a Plugin describes as data and the Host renders in a panel while one of its Actions runs. It never contains the Plugin's own markup or native UI.
_Avoid_: Popup, plugin window, custom UI

**View Session**:
The span from a Plugin View appearing until it closes, during which the Host keeps each View Component's Immediate State and hands each user interaction to the Plugin as a View Event.
_Avoid_: Long-running helper, view process

**View Page**:
A destination within a Plugin View's interaction flow, such as a search, detail or editing step, identified by an ID the Plugin chooses: answering with the same ID again refreshes the page, and another ID changes page.
_Avoid_: Command, window, Settings page

**View Component**:
A supported element of a Plugin View, such as a field, collection or layout container, which a Plugin combines to express its interface.
_Avoid_: Native control, custom widget, HTML element

**Component Style**:
Visual attributes a View Component declares for its own content, such as colour, typography or background. The public contract determines their scope while the Host retains native interaction and accessibility.
_Avoid_: CSS, stylesheet, theme, Plugin theme

**Image Source**:
The package resource or authorized network location supplying a View Component’s picture. It grants no file or network authority of its own; system symbols are icons.
_Avoid_: Image URL, asset path, file path, image API

**Collection**:
A View Component presenting Plugin-owned items as a List or Grid. The Plugin owns data and ordering; the Host owns native selection, navigation, scrolling and bounded presentation.
_Avoid_: Table, results list, data source

**Collection Window**:
The positions of a Collection currently held by the Host around the visible region. Unheld positions appear as placeholders until the Plugin supplies the requested range.
_Avoid_: Page of results, batch, cache

**Collection Selection**:
The items of a Collection the user has selected, one of them focused, kept by item ID across answers as part of the Collection's Immediate State. A Collection selects one item unless it declares multiple selection; the Host owns how gestures change it and tells the Plugin where it settled only when the Collection asks.
_Avoid_: Highlight, checked items (an Item Mark), selected text

**Immediate State**:
The Host-held editing and navigation state of a View Component, including composition, caret, focus, selection and scroll. It is distinct from Plugin business state and follows component identity and explicit reset.
_Avoid_: UI state, view state, draft

**View Event**:
One user interaction in a Plugin View, such as editing a field, submitting, or choosing a View Action, delivered to the Plugin, which answers with its next description of the view and its own state.
_Avoid_: Callback, UI message

**Explicit Call**:
The user executing a configured Action, including while its Plugin’s View Session is already open. The Plugin’s declared interface determines whether it enters that session or starts a replacement invocation.
_Avoid_: Re-invocation, relaunch, refresh

**View Action**:
A button or menu entry in a Plugin View that performs a Host Service or sends the Plugin a semantic View Event.
_Avoid_: Action (a Menu Item's), shortcut, command button

**Item Action**:
A View Action offered on the selected items of a Collection, run once for all of them, with an optional default, toggle or single-item meaning.
_Avoid_: Primary Action (a Menu Item's), row button, shortcut

**Item Mark**:
A short name an item of a Collection carries, such as `favourite`, which the toggle Item Action naming it shows as checked. The Plugin decides which items carry it.
_Avoid_: Flag, tag, checked state

**Host-Run Source**:
A page-owned Host Service observation whose results update bound View Components and may be delivered to the Plugin. Its lifetime follows page visibility and it grants no authority of its own.
_Avoid_: Subscription, timer, polling, background refresh, live query

**Host-Fetched Section**:
A part of a Plugin View whose request the Host sends and whose answer the Host shows, so the Plugin need not see the answer; the Plugin declares whether the answer is also delivered to it.
_Avoid_: Result popup, remote section

**Host Surface**:
A window the Host owns and presents on behalf of a Plugin, because the public view vocabulary cannot express it. Any Plugin may request it in answer to the user, and learns nothing of what it shows; where the Plugin came from grants nothing.
_Avoid_: Plugin window, privileged UI

**Insertion Target**:
The App receiving text inserted by the Host for a Plugin. Its identity and resolution time follow the Plugin’s declared contract and differ from the App owning the panel’s keyboard focus.
_Avoid_: Origin App, recent App, focused App (when the panel is meant)

**Requested Host Operation**:
A Host Service request committed with a script’s answer to a user gesture and executed outside that bounded invocation. The Host owns authorization, target resolution, required confirmation and outcome delivery.
_Avoid_: Callback, deferred Host Service, async call

**Host Confirmation**:
Trusted UI generated by the Host for an operation that requires confirmation, naming the Host-resolved target. It is distinct from a Plugin’s business confirmation and cannot be skipped or worded by the Plugin.
_Avoid_: Confirmation dialog (for a Plugin's own view), alert, consent

**App Target**:
A Plugin-scoped opaque reference to one running App, whose lifetime prevents it from silently referring to a replacement process. Reading an App’s identity and acting on it are separate authorities.
_Avoid_: Process ID, app handle, app token

### Authority

**System Permission**:
Authority macOS grants to the Host, such as Accessibility, Input Monitoring, or Screen Recording.
_Avoid_: Capability, plugin permission

**Capability**:
Authority over one protected category of Host functionality or data, which a Plugin declares together with what it uses it for. The user agrees to all of a Plugin's Capabilities as they install it, or to what an update adds, and takes them back by removing the Plugin.
_Avoid_: System Permission, entitlement, optional permission

**Privacy & Permissions**:
The settings page where users manage Host System Permissions, Sensitive Data Collection and the data Plugins keep. A Plugin's Capabilities are shown as it is installed and in its details in the Library.
_Avoid_: Plugin Settings, macOS System Settings

**Sensitive Data Collection**:
An explicit Host-level opt-in that permits Spinnet to continuously collect and retain a named category of sensitive system data, such as clipboard history. It is separate from a Plugin's Capability to read collected data.
_Avoid_: Capability, System Permission, background Plugin permission

**Clipboard History Store**:
The Host-owned collection of retained clipboard entries, populated only while its Sensitive Data Collection setting is enabled and exposed to a Plugin only through its Capabilities and Host Services.
_Avoid_: Clipboard History Plugin database, pasteboard

**Credential Use**:
A Plugin-declared way for the Host to place a stored credential into a request, or sign a request with it, as the request is sent. The Plugin never sees the credential or any value derived from it.
_Avoid_: Signing oracle, credential digest, API key access

### External Apps

**External App**:
An application installed outside Spinnet that exposes an app-owned integration interface, such as a URL scheme or Apple Events API.
_Avoid_: Plugin, dependency

**External App Adapter**:
A Plugin that maps its Commands to a specific External App through App Scripts or Deep Link Templates, without gaining general control over installed applications.
_Avoid_: External App, universal app integration

**External App Connection**:
A Plugin-declared prerequisite that certain Commands need an External App, checked and repaired through Host-owned Plugin Settings and shared by their Menu Items. It is separate from the authority granted by a Capability or System Permission and from each Action's configured input.
_Avoid_: Initializer, setup Action

**App Script**:
AppleScript source supplied by a Plugin and run in a confined helper to control one declared External App under the Plugin's scoped Capability.
_Avoid_: Host adapter, AppleScript bridge

**Deep Link Template**:
A link into an External App's documented URL interface, declared by a Plugin with bounded parameters under a Capability of its own, apart from controlling the App.
_Avoid_: URL action, custom scheme

**Reviewed Tool Profile**:
The Host-reviewed set of typed operations and bounded inputs/results offered for one external command-line tool. A Plugin selects among them without gaining arbitrary command execution.
_Avoid_: Shell access, command runner, tool integration

**Task**:
A Host-owned run of a confirmed mutating Reviewed Tool Profile operation, independent of its Plugin View and controllable through Host Activity. Stopping attempts cancellation without rollback; recovery reports existing work without repeating it.
_Avoid_: Job, background process, effect (an effect, such as keep-awake, has its own lifetime)

### Plugin interface

**Documented Plugin Interface**:
The public manifest schemas, message protocols, Command interfaces, Host Services, and Plugin APIs expressly supported for third-party Plugin interoperability, evolving with Host releases. Compatible Plugins use one current interface.
_Avoid_: Host internals, private API, ABI

**Host Compatibility**:
A Plugin's declared range of Host releases it can run on. The Host checks its own release against this range before registration; what the user agreed to remains separate.
_Avoid_: Plugin API Level, SDK version, protocol version

**Plugin API Namespace**:
The domain area forming the first segment of a catalogue Host Service ID, such as `clipboard` in `clipboard.write`. It organizes operations and grants no authority itself.
_Avoid_: SDK area, module, Capability

### Licensing

**Spinnet-Owned Code**:
Source and other material in Spinnet's own repositories that Spinnet has the right to license. It excludes third-party Plugins, dependencies, and separately licensed assets.
_Avoid_: Entire repository, all bundled code, open-source code

**Upstream Licence**:
The licence supplied by the rights holder of a third-party Plugin, dependency, or asset. It continues to govern that material when Spinnet processes or distributes it.
_Avoid_: Spinnet License, marketplace licence

**Independent Plugin**:
A Plugin that interacts with the Host exclusively through the Documented Plugin Interface and uses no Spinnet-Owned Code beyond what Spinnet publishes under a permissive licence for Plugin authors. Its Upstream Licence is not replaced by the Host's GPL solely because of that interaction.
_Avoid_: GPL Plugin, bundled code, Host module

**Official Build**:
A Host built with `SPINNET_OFFICIAL_BUILD` and signed with the Vulpsecula Software certificate, as the released DMG and Homebrew builds are. Only an Official Build has a Trial and takes an Activation Code; any other build is a source build and is never limited. Either way the recipient keeps every GPL right.
_Avoid_: Paid version, release build, licensed build

**Spinnet Update**:
Replacing a released Official Build with a newer one from Spinnet's signed update feed, keeping saved data and System Permissions. A source build never receives one.
_Avoid_: Host upgrade, release check, Plugin Update

**Trial**:
The 30 days from an Official Build's first launch on a Mac, with every feature. After it every feature keeps working, and the Host shows its state and a reminder at most once a day at launch.
_Avoid_: Demo, evaluation period, free tier

**Activation Code**:
Text signed offline with Spinnet's private key, beginning `SPN1-`, that a buyer enters once to activate every Official Build for good. The Host verifies it with the public key alone and sends nothing anywhere. It carries a random serial, its issue day and its edition, and no personal data.
_Avoid_: Licence key, serial number, licence (the GPL is the Licence)

## Simplified Chinese

The Chinese for each term, chosen once for the interface's 简体中文. Host-owned text in `Sources/SpinnetHost/Resources/Localizable.xcstrings` uses these words; `LocalizationCompletenessTests` checks every catalog entry that names a term. The interface's short forms follow the term they shorten.

| Term | 简体中文 |
| --- | --- |
| Host | 宿主 |
| Plugin | 插件 |
| Official Plugin | 官方插件 |
| Refused Plugin | 被拒插件 |
| Plugin Removal | 移除插件 |
| Plugin Update | 插件更新 |
| Spinnet Update | Spinnet 更新 |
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
| Starter Menu | 入门菜单 |
| Runtime Mode | 运行模式 |
| Current App | 当前 App |
| App Override | App 覆盖 |
| Library | 资源库 |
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
| Trial | 试用期 |
| Activation Code | 激活码 |
