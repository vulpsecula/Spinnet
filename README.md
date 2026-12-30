<!-- markdownlint-disable MD013 MD033 MD041 -->
<div align="center">

<a href="https://spinnet.vulpsecula.com"><img src="Resources/IconDesign/References/AppIcon.png" alt="Spinnet app icon" width="120" height="120"></a>

# Spinnet

<!-- markdownlint-disable-next-line MD001 -->
### Everyday actions, gathered at your pointer

Open the Menu with a mouse button, trackpad, or keyboard shortcut.<br>
Keep your hand on the mouse and focus in place while running quick Actions on the Current App.

<p align="center">
  <a href="https://github.com/vulpsecula/Spinnet/releases"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/github/tag/vulpsecula/Spinnet.svg?variant=ghost&amp;font=geist-mono&amp;mode=dark&amp;label=RELEASE&amp;logo=lu:Tag&amp;valueColor=60A5FA" /><img alt="Latest release" src="https://shieldcn.dev/github/tag/vulpsecula/Spinnet.svg?variant=ghost&amp;font=geist-mono&amp;mode=light&amp;label=RELEASE&amp;logo=lu:Tag&amp;valueColor=2563EB" /></picture></a>
  <a href="https://github.com/vulpsecula/Spinnet/stargazers"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/github/stars/vulpsecula/Spinnet.svg?variant=ghost&amp;font=geist-mono&amp;mode=dark&amp;label=STARS&amp;logo=lu:Star&amp;valueColor=FBBF24" /><img alt="GitHub stars" src="https://shieldcn.dev/github/stars/vulpsecula/Spinnet.svg?variant=ghost&amp;font=geist-mono&amp;mode=light&amp;label=STARS&amp;logo=lu:Star&amp;valueColor=D97706" /></picture></a>
  <a href="https://github.com/vulpsecula/SpinnetPlugins"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/PLUGINS-SpinnetPlugins.svg?variant=ghost&amp;font=geist-mono&amp;mode=dark&amp;logo=lu:Blocks&amp;valueColor=A78BFA" /><img alt="Official Plugins" src="https://shieldcn.dev/badge/PLUGINS-SpinnetPlugins.svg?variant=ghost&amp;font=geist-mono&amp;mode=light&amp;logo=lu:Blocks&amp;valueColor=7C3AED" /></picture></a>
  <a href="https://discord.gg/sYxgXGHm"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/DISCORD-FEEDBACK.svg?variant=ghost&amp;font=geist-mono&amp;mode=dark&amp;logo=discord&amp;valueColor=818CF8" /><img alt="Discord feedback channel" src="https://shieldcn.dev/badge/DISCORD-FEEDBACK.svg?variant=ghost&amp;font=geist-mono&amp;mode=light&amp;logo=discord&amp;valueColor=5865F2" /></picture></a>
  <br>
  <picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/MACOS-13%2B.svg?variant=ghost&amp;font=geist-mono&amp;mode=dark&amp;logo=apple" /><img alt="macOS 13 or later" src="https://shieldcn.dev/badge/MACOS-13%2B.svg?variant=ghost&amp;font=geist-mono&amp;mode=light&amp;logo=apple" /></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/SWIFT-APPKIT.svg?variant=ghost&amp;font=geist-mono&amp;mode=dark&amp;logo=swift&amp;valueColor=FB923C" /><img alt="Built with Swift and AppKit" src="https://shieldcn.dev/badge/SWIFT-APPKIT.svg?variant=ghost&amp;font=geist-mono&amp;mode=light&amp;logo=swift&amp;valueColor=EA580C" /></picture>
  <a href="LICENSE"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/HOST-GPL--3.0--only.svg?variant=ghost&amp;font=geist-mono&amp;mode=dark&amp;logo=lu:Scale" /><img alt="Host licence: GPL-3.0-only" src="https://shieldcn.dev/badge/HOST-GPL--3.0--only.svg?variant=ghost&amp;font=geist-mono&amp;mode=light&amp;logo=lu:Scale" /></picture></a>
  <a href="PluginAPI/LICENSE"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/PLUGIN_API-MIT.svg?variant=ghost&amp;font=geist-mono&amp;mode=dark&amp;logo=lu:FileCode2&amp;valueColor=4ADE80" /><img alt="Plugin API licence: MIT" src="https://shieldcn.dev/badge/PLUGIN_API-MIT.svg?variant=ghost&amp;font=geist-mono&amp;mode=light&amp;logo=lu:FileCode2&amp;valueColor=16A34A" /></picture></a>
</p>

**[Website](https://spinnet.vulpsecula.com)** &nbsp;·&nbsp; **[Support](#supporting-the-project)** &nbsp;·&nbsp; **[Philosophy](#spinnet-philosophy)** &nbsp;·&nbsp; **[Quick Start](#quick-start)** &nbsp;·&nbsp; **[Plugins](#official-plugins)** &nbsp;·&nbsp; **[Architecture](#how-it-fits-together)** &nbsp;·&nbsp; **[Plugin API](PluginAPI/README.md)** &nbsp;·&nbsp; **[FAQ](#faq)** &nbsp;·&nbsp; **[Acknowledgements](#acknowledgements)** &nbsp;·&nbsp; **English** · [简体中文](README.zh-CN.md)

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Resources/README/menu-editor-en-dark.png">
  <img src="Resources/README/menu-editor-en-light.png" width="900" alt="Spinnet Menu Editor: an eight-Slot radial Menu over the Pearl stage on the left, and the Plugin Library on the right">
</picture>

</div>

<br>

## Supporting the Project

This project is built and maintained independently. If you'd like to support it:

- Give it a ⭐ on GitHub or share it with others.
- <a href="https://github.com/sponsors/vulpsecula"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/GitHub_Sponsors.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=githubsponsors&amp;logoColor=F472B6" /><img alt="GitHub Sponsors" src="https://shieldcn.dev/badge/GitHub_Sponsors.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=githubsponsors&amp;logoColor=EA4AAA" /></picture></a> <a href="https://ko-fi.com/vulpsecula"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Ko--fi.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=kofi&amp;logoColor=FF5E5B" /><img alt="Ko-fi" src="https://shieldcn.dev/badge/Ko--fi.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=kofi&amp;logoColor=FF5E5B" /></picture></a>

<details>
<summary><strong>Donate via Crypto (EVM / Solana / BTC)</strong></summary>

<p>
  <a href="https://etherscan.io/address/0xa32c9aEBb393FE8f67De03284B76Ed1FFD716504"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/EVM-0xa32c9aEBb393FE8f67De03284B76Ed1FFD716504.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=ethereum&amp;logoColor=818CF8" /><img alt="EVM: 0xa32c9aEBb393FE8f67De03284B76Ed1FFD716504" src="https://shieldcn.dev/badge/EVM-0xa32c9aEBb393FE8f67De03284B76Ed1FFD716504.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=ethereum&amp;logoColor=627EEA" /></picture></a>
  <a href="https://solscan.io/account/E3EjNVh5Y64uoTHbxYwhb4rikM7yo1Ehu8wXuzCJoip6"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Solana-E3EjNVh5Y64uoTHbxYwhb4rikM7yo1Ehu8wXuzCJoip6.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=solana&amp;logoColor=A855F7" /><img alt="Solana: E3EjNVh5Y64uoTHbxYwhb4rikM7yo1Ehu8wXuzCJoip6" src="https://shieldcn.dev/badge/Solana-E3EjNVh5Y64uoTHbxYwhb4rikM7yo1Ehu8wXuzCJoip6.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=solana&amp;logoColor=9945FF" /></picture></a>
  <a href="https://mempool.space/address/bc1qm3947wss3w93jltfxxpkekaq9dm484mrksymay"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Bitcoin-bc1qm3947wss3w93jltfxxpkekaq9dm484mrksymay.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=bitcoin&amp;logoColor=F7931A" /><img alt="Bitcoin: bc1qm3947wss3w93jltfxxpkekaq9dm484mrksymay" src="https://shieldcn.dev/badge/Bitcoin-bc1qm3947wss3w93jltfxxpkekaq9dm484mrksymay.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=bitcoin&amp;logoColor=F7931A" /></picture></a>
</p>

</details>

## Spinnet philosophy

Mainstream command launchers often ask you to take your hand off the mouse, remember keywords or shortcuts, and rely on sprawling plugin ecosystems that try to replace every tool in your workflow. For tasks like screenshots, cleanup, and translation, great standalone apps already exist—there is no need to abandon established habits or reinvent the wheel. What you really need is a more natural way to reach them. That is the starting point of Spinnet:

- **Sweep to trigger**: The recommended way to use Spinnet—open the Menu at your pointer, glide toward an item, and release. Effortless and zero learning curve.
- **Stay in place**: The Menu floats over the Current App without stealing focus, with a translucent design that keeps visual distraction to a minimum.
- **Purely native**: The Host renders every interface and Plugin View in pure AppKit with no WebView or resident helper; script helpers launch on demand and exit when done.
- **Clear permission boundaries**: Before you install a Plugin, Spinnet lists everything it can reach and why, the most serious first; an update that asks for more waits until you agree. macOS System Permissions and Sensitive Data Collection stay separate, under **Settings → Privacy & Permissions**.

## Quick start

**1 · Get Spinnet.** Download the latest DMG from **[GitHub Releases](https://github.com/vulpsecula/Spinnet/releases)** (or **[spinnet.vulpsecula.com](https://spinnet.vulpsecula.com)**), or build and launch the packaged Host from source:

```sh
./script/build_and_run.sh
```

<sub>Source builds require macOS 13 or later, Xcode's Swift toolchain, and a stable code-signing identity in your Keychain ("Vulpsecula Software" or an Apple Development certificate) so macOS keeps Accessibility consent across rebuilds. On first open of a downloaded Official Build, allow Spinnet in **System Settings → Privacy & Security**; see the [FAQ](#faq) for signing details.</sub>

**2 · Follow the Welcome Guide.**

To install local packages from a `SpinnetPlugins` checkout during development:

```sh
./script/build_and_run.sh --install-plugins ../SpinnetPlugins --verify
```

**3 · Open the Menu.** Press **Mouse Side Button 1** (the default trigger) anywhere on screen, point at a Menu Item, and click, or enable **Click & Drag** to press, sweep, and release in one motion. You can also record another mouse button, set a keyboard shortcut, or turn on a three- or four-finger trackpad rest in **Open Menu**, at the foot of the Settings sidebar.

<p align="center">
  <img src="Resources/README/open-the-menu-en.webp" alt="Recording: the Menu opens at the pointer and one slide opens a selected link, pastes from Clipboard History, and moves a window to the left half of the screen" width="720" />
</p>

## Official Plugins

Spinnet ships empty by design. MIT-licensed Official Plugins live in **[SpinnetPlugins](https://github.com/vulpsecula/SpinnetPlugins)** and are installed, updated, and removed through the same public contract as any third-party package:

| Area | Official Plugins |
| :--- | :--- |
| **Selection & Text** | **Copy Selected Text** · **Cut** · **Paste** · **Smart Jump** (open a link, path, or search from selection) · **Translator** · **Bob** |
| **Screen & Windows** | **Screenshot** (area, window, full screen) · **Shottr** · **Window Position** (centre, maximise, half-screen tiles) · **Current App** (close window, quit App) |
| **Open & Shortcuts** | **Open Application** · **Open URL** (fetches site icons over cookie-free HTTPS) · **Open File** · **Open Folder** · **Run Keyboard Shortcut** · **Run macOS Service** · **Run Shortcut** |
| **Current App Tools** | **Finder** (paths, folders, terminal, Quick Look) · **Go to Directory** (jump an Open or Save panel to a folder) · **Safari** · **Google Chrome** · **Music** · **Spotify** |
| **Tools & System** | **Clipboard History** · **Keep Awake** · **Homebrew** (search, inspect, update, services, taps, doctor, cleanup) · **System Monitor** |

## How it fits together

Plugins never link against Host internals, open arbitrary sockets, spawn shell commands, or draw their own windows. Every boundary is explicit and checked by the Host:

| Component | Role |
| :--- | :--- |
| **`SpinnetHost`** | AppKit radial Menu, HID and trackpad triggers, Settings, Host Surfaces (Clipboard History, Task output, Host Confirmation), and Host Command execution. |
| **`SpinnetCore`** | Manifest and JSON Schema validation, Host Compatibility checks (`engines.spinnet`), Menu geometry, persistence, and the owner-only Clipboard History Store. |
| **`SpinnetPluginHelper`** | Per-Plugin JavaScriptCore runner launched on demand for scripted Commands. Idle state, Menu opening, and Host Commands launch no helper. |
| **`SpinnetReviewedTools`** | Typed, Host-confirmed operations for external tools such as Homebrew. System `sudo`/PAM owns authentication via a signed askpass helper; passwords are never saved or exposed to Plugins. |
| **[`PluginAPI/`](PluginAPI/README.md)** | MIT-licensed Documented Plugin Interface: reference docs, Draft 2020-12 schemas, embedded JS/TS SDK definitions, conformance fixtures, and `SpinnetPluginTestKit`. |

Secrets follow the same brokered rule: stored API keys stay in the macOS Keychain behind a declared **Credential Use**, where the Host injects or signs the outbound HTTPS request without ever revealing the credential to the Plugin's script.

## FAQ

<details>
<summary><strong>Why does the app contain no Plugins out of the box?</strong></summary>

<br>

Keeping every Command in an installable Plugin ensures Official Plugins have zero privileged backdoors over third-party ones. Every package in [SpinnetPlugins](https://github.com/vulpsecula/SpinnetPlugins) uses the exact [Documented Plugin Interface](PluginAPI/README.md) published in `PluginAPI/`, goes through the same Capability review, and can be removed cleanly if you don't want it on your Mac. The Welcome Guide installs a recommended starter set in one step on first launch; checking one of those agrees to its access without the review sheet, and the Library shows that access afterwards.

</details>

<details>
<summary><strong>macOS says it cannot verify the developer when opening a downloaded DMG</strong></summary>

<br>

Official Builds are signed with Spinnet's self-signed **"Vulpsecula Software"** certificate rather than an Apple Developer ID, and are not notarized. On first launch, open **System Settings → Privacy & Security** and click **Open Anyway**. Because every release uses that same signing certificate, your macOS Accessibility and Screen Recording permissions survive future Spinnet Updates via Sparkle.

</details>

<details>
<summary><strong>How do the 30-day Trial, Activation Codes, and source builds work?</strong></summary>

<br>

- **Official Builds** (released DMGs, or builds compiled with `--official`) include a 30-day Trial with every feature enabled. After 30 days, **every feature keeps working**; Spinnet only shows the Trial state in About and a small reminder window at most once a day at launch, never while opening the Menu.
- **Activation Codes** (`SPN1-…`) are bought once and verified offline using Ed25519 public keys compiled into the Host. There is no activation server, no account, no telemetry, and no device limit.
- **Source builds** (`./script/build_and_run.sh` without `--official`) have no Trial, store no activation state, and never auto-replace themselves with an Official Build. Either way, you keep every right under `GPL-3.0-only`.

</details>

<details>
<summary><strong>Does writing a Plugin require my Plugin to be GPL-licensed?</strong></summary>

<br>

No. An Independent Plugin that communicates with Spinnet solely through the MIT-licensed [Documented Plugin Interface](PluginAPI/README.md) and copies only from `PluginAPI/` keeps its own licence. Community Plugins may use any OSI-approved open-source licence.

</details>

## Development

```sh
# Build, sign, and launch the development app (com.vulpsecula.SpinnetHost.dev)
./script/build_and_run.sh

# Run the full Swift package test suite (test windows draw transparent and never steal focus)
swift test

# Validate Draft 2020-12 Plugin schemas, conformance fixtures, and packaging scripts
uv run --locked --script script/check_plugin_schemas.py
uv run --no-project python -B -m unittest discover -s Tests/Tooling -v
```

Development builds (`com.vulpsecula.SpinnetHost.dev`) keep their settings, permissions, and data under `~/Library/Application Support/Spinnet Dev`, isolated from a release installation (`Spinnet`).

### Explore the repository

- **[Handbook](HANDBOOK.md)**: complete usage guide, trigger timing, privacy model, release signing, and architecture notes.
- **[Glossary](GLOSSARY.md)**: canonical English and Simplified Chinese domain terms enforced across code and `Localizable.xcstrings`.
- **[Host Design](DESIGN.md)**: Liquid Glass visual tokens, typography, concentric corner rules, motion springs, and AppKit component specs.
- **[Documented Plugin Interface](PluginAPI/README.md)**: [Getting started](PluginAPI/getting-started.md), [reference by topic](PluginAPI/reference/README.md), [catalogue](PluginAPI/catalogue.json), [TypeScript definitions](PluginAPI/sdk/spinnet.d.ts), and conformance fixtures.
- **[Official Plugins](https://github.com/vulpsecula/SpinnetPlugins)**: installable `.spinnetplugin` packages and real-world examples.

## Acknowledgements

<p>
  <a href="https://github.com/sparkle-project/Sparkle"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Sparkle.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=lu:Sparkles" /><img alt="Sparkle" src="https://shieldcn.dev/badge/Sparkle.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=lu:Sparkles" /></picture></a>
  <a href="https://github.com/lucide-icons/lucide"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Lucide.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=dark&amp;logo=lucide" /><img alt="Lucide" src="https://shieldcn.dev/badge/Lucide.svg?variant=secondary&amp;font=geist-mono&amp;size=xs&amp;mode=light&amp;logo=lucide" /></picture></a>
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

## Licence

Copyright © 2026 Vulpsecula Software and the Spinnet contributors.

Spinnet's Host and application source are licensed under **[GPL-3.0-only](LICENSE)**. The public **[Documented Plugin Interface](PluginAPI/LICENSE)** (`PluginAPI/`) and **[Official Plugins](https://github.com/vulpsecula/SpinnetPlugins)** are licensed under **MIT**. See the [licence policy](HANDBOOK.md#licence) for binary distribution, contributions, and branding rules.
