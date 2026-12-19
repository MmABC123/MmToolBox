<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Resources/AppIcon-Dark.svg">
    <img src="Resources/AppIcon.svg" width="96" alt="MmToolBox icon">
  </picture>
</p>

<h1 align="center">MmToolBox</h1>

<p align="center">
  <b>该安静时安静，该凉快时凉快。</b><br>
  开源的 Mac 风扇控制与温度监控工具，适用于 MacBook Pro 等 Apple Silicon Mac：<br>
  静音和散热两种风扇曲线，菜单栏实时显示 CPU/GPU 温度和风扇转速；<br>
  另带压缩工具：打开 zip、7z、rar、tar 先看里面有什么，只解压勾选的部分；也能把文件打成 zip、7z 或 tar.gz。
</p>

<p align="center">
  <code>macOS 14+</code> · <code>Apple Silicon</code> · <code>Swift · 零依赖</code> · <code>MIT</code>
</p>

<p align="center"><a href="README.md">English</a> · <b>简体中文</b></p>

<p align="center"><a href="#安装"><b>⬇ 安装（约 5 分钟）</b></a> · <a href="#卸载">卸载</a></p>

<p align="center"><sub>♥ 觉得好用？可以在<a href="https://afdian.com/a/mmstudio">爱发电</a>或 <a href="https://buymeacoffee.com/maxmininal">Buy Me a Coffee</a> 赞助</sub></p>

<p align="center">
  <img src="docs/images/social-preview-zh.png" width="880" alt="MmToolBox：浅色模式的监控与风扇视图，深色模式的压缩包窗口与压缩窗口">
</p>

| <img src="docs/images/mode-auto.svg" width="150" alt="原厂"> | <img src="docs/images/mode-cool.svg" width="150" alt="冷静"> | <img src="docs/images/mode-chill.svg" width="150" alt="清凉"> | <img src="docs/images/mode-manual.svg" width="150" alt="手动"> |
|:-:|:-:|:-:|:-:|
| **原厂**<br>交给 macOS | **冷静**<br>常驻、安静、90°C 起加速 | **清凉**<br>机身优先、85°C 起加速 | **手动**<br>固定转速 |

<p align="center"><sub>每个模式都是一条从 CPU 温度（40–105°C）到风扇转速的曲线。橙色部分是这个模式逐步加速到全速的一段；虚线是在 M3 MacBook Pro 上实测的 macOS 原厂温控。</sub></p>

> [!TIP]
> **这四个模式只是起点，不是答案。** MmToolBox 生来就是让你改的：和 AI 编程助手（Claude Code 等）一起，告诉它你想要 Mac 什么样（安静、掌托凉、永不降频），设计一个属于你自己的风扇模式。不会写 Swift 也没关系。[怎么做 ↓](#和-ai-一起设计你自己的风扇模式)

一个极简的原生 macOS 菜单栏工具（2026 年 12 月前叫 Fanline）：**看清 Mac 在干什么**（温度、功耗、内存压力、网速、谁在发热），**决定风扇怎么转**，外加一个小工具箱：**解压缩**（打开压缩包先预览里面的内容，再只解压你要的部分）和**压缩**（把文件打成一个压缩包）。零第三方依赖，要求 macOS 14+、Apple Silicon。

> [!WARNING]
> **个人项目，风险自负。**
> - 只在 **MacBook Pro 14" M3（Mac15,3，单风扇）** 上测试过。其他机型的 SMC 传感器名可能不同，温度读数和风扇策略可能不准确。
> - 首次开启风扇控制时会以管理员权限安装一个 **setuid root 的辅助程序**（`mm-smc-helper`），之后它可以直接写 SMC 改风扇转速。使用前请先阅读源码。
> - 需要自行从源码编译（[步骤见下方](#安装)，不需要会写代码）；不提供签名或公证过的安装包，不保证维护，也不提供支持。
>
> **遇到问题，或者你的 Mac 不是同一款？** 与其等别人修，不如直接让你的 AI 编程助手（Claude Code 等）接入这个仓库帮你改。项目很小（约 8 千行）、零依赖，读取本机传感器的工具也都在仓库里。

---

## 安装

需要 Apple 芯片的 Mac（M1 及更新），系统 macOS 14 Sonoma 或更新。全程约 5 分钟：往「终端」里粘贴两条命令就行，不需要会写代码。

**1. 打开「终端」。** 按 `⌘ 空格`，输入「终端」（或 `Terminal`），按回车。

**2. 安装 Apple 命令行工具**（Apple 免费提供的编译器）。粘贴下面这行并按回车，在弹出的窗口里点「安装」，等它装完。如果提示已经安装过，直接进行第 3 步。

```bash
xcode-select --install
```

**3. 下载、编译并安装 MmToolBox。** 这条命令会把源码放到个人文件夹下的 `MmToolBox` 文件夹，编译 App 并复制到「应用程序」：

```bash
git clone https://github.com/MmABC123/MmToolBox.git ~/MmToolBox && zsh ~/MmToolBox/scripts/install.sh
```

**4. 开启风扇控制。** MmToolBox 会出现在屏幕右上角的菜单栏里。点开它，点「解锁风扇控制」并输入一次 Mac 开机密码（这一步会安装一个有权限修改风扇转速的小辅助程序），然后选一个风扇模式。

以后想**更新**到最新版：

```bash
git -C ~/MmToolBox pull && zsh ~/MmToolBox/scripts/install.sh
```

**以前装的是 Fanline？** 在原来的文件夹里照样更新：`git -C ~/Fanline pull && zsh ~/Fanline/scripts/install.sh`。安装脚本会退出并删除 `Fanline.app`，装上 `MmToolBox.app`，原来的设置会自动沿用。「开机启动」需要重新勾选一次，因为 macOS 是按 App 名字记的。

<details>
<summary><b>或者，让 AI 助手帮你装</b></summary>

如果你在用 Claude Code 等 AI 编程助手，把这段话发给它：

> 帮我在这台 Mac 上安装 https://github.com/MmABC123/MmToolBox ：先确认已安装 Apple 命令行工具，把仓库克隆到 ~/MmToolBox，读一遍 scripts/install.sh 再运行它。每一步运行前先告诉我它要做什么。

</details>

### 卸载

```bash
zsh ~/MmToolBox/scripts/uninstall.sh
```

它会先把风扇交还 macOS，然后删除 App（连同旧的 `Fanline.app`）、风扇辅助程序（需要输入密码）和 App 的设置。之后可以把 `~/MmToolBox` 文件夹也删掉。

---

## 和 AI 一起设计你自己的风扇模式

风扇该怎么转，是很个人的事。有人只要安静，不在乎掌托温热；有人把电脑放在腿上，想要机身凉；有人只在乎芯片别降频。它还取决于你的机型、桌面、房间和耳朵。没有哪组预设适合所有人，包括这个仓库里的。

MmToolBox 生来就是让你改的，而且你不需要会写 Swift。AI 编程助手能替你读代码、测你的 Mac、把模式写出来；你只要用耳朵和手去判断好不好。**这个项目想发出一个倡议：和 AI 一起，设计你自己真正想要的风扇模式。**

MmToolBox 自己的模式就是这么来的：我们读出测试机上全部的温度传感器，一边满载一边记录，找出哪些传感器代表芯片、哪些代表机内、哪些代表机身，再根据这些数据定出冷静和清凉两条曲线。你也可以这样做：

1. **说清你想要什么**：安静、掌托凉、放腿上不烫、不降频、续航……用大白话说就行。
2. **让它读你的传感器**：编译后运行 `./MmToolBox.app/Contents/MacOS/mm-smc-helper status`，再让 AI 把你这台 Mac 上所有温度传感器都读出来，判断哪些有用。
3. **实测**：让 AI 跑一段负载测试（比如满载 10 分钟），同时记录风扇转速和各处温度，然后对比。
4. **调曲线**：每个模式都是 [`FanCurveControllers.swift`](Sources/MmToolBox/Services/FanCurveControllers.swift) 里的一个 `FanModeProfile`：曲线上的点（斜坡和加速段）、起始温度、机身和机内追加、升降速快慢。改一个现有模式、在四个旁边加第五个，或者干脆写一个新的控制器。
5. **用起来**：`zsh scripts/install.sh` 会装上你改过的版本。App 里的曲线图就是用你的参数画的，实时圆点会告诉你风扇有没有照着走。用上一天，把哪里不舒服告诉 AI，再调一轮。

可以从这样一段话开始：

> 这是 MmToolBox，一个 Apple Silicon Mac 的风扇控制 App。我的电脑是 *[机型]*，我想要 *[你在乎的事]*。请先读代码，列出我这台 Mac 上的温度传感器，跑一个 10 分钟的负载测试并记录风扇转速和温度，然后为我设计一个新的风扇模式。保留 105°C 安全兜底。安装前先告诉我你改了什么。

或者从小处改起：

- *"让冷静模式更安静：92°C 之前风扇都保持在最低转速附近，掌托热一点没关系。"*
- *"加一个「放腿上」模式，让掌托和电池保持在 35°C 以下，噪音无所谓。"*
- *"加一个「开会」模式，除非触发 105°C 安全兜底，否则转速永远不超过 3000 rpm。"*
- *"我的电脑是双风扇的 MacBook Pro 16，帮我核对传感器名称，让清凉模式在它上面也能用。"*

不管怎么改，请保留安全兜底：105°C 兜底、系统降频时全速，以及退出时把风扇交还 macOS。

---

## 核心特性

- **4 档风扇策略**，每一档在 App 里画的就是它实际执行的曲线（平滑后的 CPU 平均温度 → 风扇转速），并用虚线画出 macOS 原厂温控作参照，用实时圆点显示风扇此刻的位置：
  - **原厂（Auto）**：完全交由 macOS 自动调节。在 M3 MacBook Pro 14 上实测，它像一个恒温器：低负载时风扇停转；CPU 到 90–95°C 时风扇仍接近最低转速（约 2500 rpm）；CPU 平均温度到约 100°C 才大幅加速，之后退到刚好能把温度稳在约 97°C 的转速。
  - 冷静和清凉是同样的思路，只是更早介入：每条曲线先是一段平缓的斜坡，过了这个模式的起始温度后越升越快，在 10–15°C 内逐步到全速，而不是像原厂那样突然拉满。插电时两者都常驻接管，风扇不会停转。
  - **冷静（Cool）**：常驻、安静。`60°C` 以下保持最低转速，之后缓升到 `85°C` 时的 `35%`；`90°C` 起逐步加速（`95°C` 时 `60%`、`100°C` 时 `82%`、`104°C` 全速），比原厂开始发力早约 7°C。掌托/电池超过 `35°C` 时缓慢追加，最多 `10%`。它跟随持续积热，不理会短暂的突发负载：曲线只认 CPU 在过去 90 秒里一直保持住的温度，所以某个应用把 CPU 占满一分钟就结束，风扇完全不会动；超过 90 秒后再平缓加速（升温按 60 秒平滑）。升速 ≤1%/秒、降速 ≤1%/秒（升速后保持 15 秒）。
  - **清凉（Chill）**：机身优先、静音其次。最低 `25%`，斜坡更陡，`80°C` 时到 `45%`、`85°C` 时到 `52%`，之后逐步加速（`90°C` 时 `64%`、`95°C` 时 `80%`、`100°C` 全速）。机内温度（`TH0x`，比机身早 1–2 分钟升温）或掌托超过 `32°C` 时追加，最多 `30%`；曲线图会在曲线上方用一小段竖线标出这部分。升速 ≤2%/秒、降速 ≤0.5%/秒（升速后保持 60 秒）。
  - 如果系统仍然开始降频，两个模式都会以 4 倍速升到全速。
  - 在这台 Mac 上，风扇转速对 CPU 温度的影响只有几度（持续负载下，全速和最低转速相差约 4–8°C），所以再陡的加速也换不来多少降温，只会更吵，这也是两条曲线都平缓加速的原因。风扇真正影响大的是机内和机身温度。
  - 这些升降速限制是为了不让风扇追着短暂的负载变化跑。手动切换模式时不受这些限制：风扇以每秒 5% 直接升降到新模式的转速，中间不等待（清凉切到冷静约 5 秒），到位后再按新模式自己的节奏运行。
  - **手动（Manual）**：拖动滑块固定转速。
  - 百分比指最低转速到最高转速之间的位置（0% = 最低转速，不会停转）。
- **多重安全兜底**：
  - CPU 峰值（含 `TCMz`）连续约 30 秒 ≥ `105°C`：冷静、清凉和手动都直接全速，降到 `95°C` 以下回到曲线或你设定的手动转速。手动档不会交还 macOS：原厂在约 97°C 前几乎不转，交还反而会让风扇变慢。（macOS 自己会让 CPU 平均温度停在约 97°C、峰值到 106–110°C，门槛再低或等待时间再短，平常的重负载就会触发。芯片真的过热时，macOS 也会自己降频保护。）
  - 电池供电：手动档在拔电时交还系统；冷静/清凉在电池下暂停（可照常选择），接上电源自动恢复。
  - 退出或终止 App 时交还 macOS 原生温控；无风扇机型（如 MacBook Air）自动切换为纯监控模式。
- **渐进式信息展示**：
  - 菜单栏读数自由组合：CPU、内存、CPU/GPU 温度、风扇转速、功耗、网速（`↓1.2M ↑340K`）、风扇模式任意勾选，保留 简 / 中 / 全 快速预设，主窗口里实时预览；宽度固定零抖动，太宽时提示刘海屏可能挡住。
  - **网速**：弹窗和主窗口的读数下方显示当前下载 / 上传速度，统计 Wi-Fi、以太网等物理网卡（不计 VPN 隧道和本机回环，避免重复计算），单位与「活动监视器」一致（十进制）。
  - 左键弹窗快速查看与调节；右键或点 `↗` 打开可置顶主窗口，含 **近 5 分钟温度/风扇/降频曲线**、**GPU 使用率**与 **整机实时功耗（W）**。
  - **可交互发热源**：机器空闲时自动隐藏，发热时显示头号高耗进程，点击展开 Top 3，支持一键切换、退出或强退。
- **解压缩**（工具箱）：zip、7z、rar、tar（含 .gz、.bz2、.xz、.lzma、.lz、.Z）、iso、xar / .pkg、cab、cpio、ar / .deb、lha 都能打开。可以在访达里右键「打开方式 › MmToolBox」、拖到程序坞图标上、从菜单栏弹窗打开，或拖进主窗口的「解压缩」框。
  - 压缩包以目录树展开：大小、日期，加密的文件带小锁。文件和文件夹都能单独勾选或取消；按空格或双击用**快速查看**预览，先看再决定解不解。
  - **解压**时把勾选的内容放到压缩包旁边（也可以另选位置）。路径从勾选项共同所在的最深文件夹算起；只有一项就直接放出来，多项就放进以压缩包命名的文件夹；从不覆盖已有文件（重名会变成「名字 2」）。
  - Windows 上打的、用 GBK 等旧编码存中文文件名的 zip 也能正常显示；带密码的 zip 会提示输入密码。`__MACOSX` 杂项自动隐藏，`../` 之类的路径跑不出目标文件夹；从网上下载的压缩包，解出来的文件仍带「来自互联网」标记，Gatekeeper 照常检查。
  - 只压了一个文件的（`日志.txt.gz`、`.bz2`、`.xz`、`.lzma`、`.lz`、`.Z`）会显示成里面那一个文件。
  - 暂不支持：`.zst` 和 `.lz4`（系统自带的 libarchive 要借助命令行工具才能解，从访达启动的 App 靠不上）、加密的 7z 和 RAR，以及 `.dmg`（磁盘映像，不是压缩包）。
- **压缩**（工具箱）：把文件和文件夹拖到主窗口的「压缩」框里，或点菜单栏弹窗里的压缩图标，打成一个压缩包。
  - 可选 **ZIP**、**7Z**（LZMA2，通常最小）、**TAR.GZ**、**TAR.XZ**。只有一项就用它自己的名字，多项就叫「压缩包」；默认存在第一项旁边（也可以另选位置），从不覆盖已有文件（「压缩包 2.zip」）。
  - ZIP 可以设密码：**AES-256**（加密强，但访达和 Windows 自带的解压打不开，要用 7-Zip、Keka 或 MmToolBox）或**兼容**（老式 ZipCrypto：哪里都能打开，包括访达，但很容易被破解）。
  - 文件名以 UTF-8 存储并打上标记，拿到 Windows 上中文也不会乱码。默认不包含 `.DS_Store`、`._` 文件等 Mac 杂项（可以取消勾选）。符号链接仍是链接，权限和日期都保留；读不了的文件会跳过并提示，不会让整个压缩失败。

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/archive-zh-dark.png"><img src="docs/images/archive-zh-light.png" width="456" alt="压缩包窗口：zip 以目录树展开，可逐项勾选"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/compress-zh-dark.png"><img src="docs/images/compress-zh-light.png" width="390" alt="压缩窗口：格式、文件名、保存位置和可选密码"></picture>
</p>

- 两者用的都是 macOS 自带的 libarchive，不用另装任何东西。MmToolBox 不会把自己设成压缩包的默认打开方式，双击压缩包仍然交给「归档实用工具」，除非你自己在访达里改。
- **轻量**：每 2 秒采样一次，只在需要时做耗时的事（闲置时不扫描进程、缓存 SMC 传感器信息、HID 传感器只作后备）。主窗口开着时约占单核 1–2%。
- **原生与双语**：Swift + SwiftUI + AppKit + IOKit（AppleSMC）+ Mach/libproc + libarchive，内置中/英切换；界面像一张手绘工程图：浅色是绘图纸上的铅笔线，深色是蓝图。

---

## 开发

在仓库里原地编译并运行，不复制到「应用程序」：

```bash
zsh scripts/build_app.sh
open MmToolBox.app
```

首次开启风扇控制时，点击「解锁风扇控制」输入一次管理员密码。App 会将 `mm-smc-helper` 安装为 `/Library/PrivilegedHelperTools/com.fiveamai.mm-smc-helper`（setuid root），之后所有 SMC 写入均通过该辅助工具完成。App 不会替换已安装的辅助程序；新编译的版本有变化时，由 `scripts/install.sh` 负责更新。

命令行查看传感器与风扇状态：

```bash
./MmToolBox.app/Contents/MacOS/mm-smc-helper status
```

用实时读数重新生成 README 里的图片（中/英、深/浅色的弹窗和主窗口，以及模式曲线）。不会碰风扇，也不会改你的设置；最后的数字是先收集多少秒的历史数据：

```bash
./MmToolBox.app/Contents/MacOS/MmToolBox --snapshot docs/images 300
```

### 打包 DMG（给自己的电脑用）

```bash
zsh scripts/package_dmg.sh 1.0.0
```

产物会输出到 `dist/MmToolBox-1.0.0-arm64.dmg`，并打印 SHA-256 校验值。没有 Apple 开发者签名和公证时，在另一台 Mac 上首次打开会被系统拦下，需要先执行：

```bash
xattr -cr /Applications/MmToolBox.app
```

---

## 目录结构

```text
docs/images/                 README 截图与模式曲线（自动生成）
Resources/
├── AppIcon.icns / .svg      应用图标：绘图纸上的仪表（访达、浅色模式）
├── AppIcon-Dark.icns / .svg 蓝图版本，深色模式下用于程序坞
└── MenuBarIcon.svg          菜单栏图标矢量源文件
Sources/
├── CArchive/                系统自带 libarchive 的 C 声明（macOS 不附带头文件）
├── CSMCKit/                 C：AppleSMC 读写 + IOHID 温度传感器
├── SMCKit/                  Swift：SMCClient，温度快照、功耗与风扇控制
├── mm-smc-helper/           root 辅助命令行：status / auto / set / ratio
└── MmToolBox/               菜单栏、主窗口与压缩包窗口
    ├── main.swift           状态栏图标、弹窗、窗口生命周期、「打开方式」
    ├── MenuBarReadout.swift 菜单栏显示项、文字格式与固定宽度
    ├── AppState.swift       采样循环、风扇策略、安全兜底、偏好持久化
    ├── L10n.swift           中/英文案表
    ├── Snapshot.swift       `--snapshot`：生成 README 图片
    ├── Archive/             ArchiveEngine（经 libarchive 列目录/解压）、ArchiveSession
    │                        （目录树、勾选、解压规划）、ArchiveWindows（快速查看、按键）、
    │                        CompressEngine / CompressSession（打包压缩）
    ├── Services/            FanCurveControllers（冷静/清凉参数）、FanControlService、
    │                        SystemMonitorService、NetworkMonitorService、ProcessSampler
    └── Views/               MenuBarPopoverView、MainWindowView、Components、FanCurveChart、
                             MenuBarSettingsSection、ToolboxSection、ArchiveView、
                             CompressView、MmDesignSystem
scripts/
├── build_app.sh             原生编译并生成 MmToolBox.app
├── generate_icon.swift      绘制两款应用图标（.icns 与 .svg）
├── install.sh               编译、安装到「应用程序」、更新辅助程序
├── package_dmg.sh           一键打包 DMG
└── uninstall.sh             删除 App、辅助程序和设置
```

> 构建脚本直接调用 Command Line Tools 的 `swiftc`，无 SwiftUI 宏插件依赖，因此视图内不使用 `@State`，界面状态统一由 `AppState`（压缩包窗口和压缩窗口分别是 `ArchiveSession`、`CompressSession`）管理。

---

## 赞助

MmToolBox 免费，以后也免费。如果它让你的 Mac 更安静或更凉快，想表示感谢，可以在[爱发电](https://afdian.com/a/mmstudio)或 [Buy Me a Coffee](https://buymeacoffee.com/maxmininal) 赞助。

---

## 许可证

[MIT](LICENSE)：可自由使用、修改和分发，按原样提供，不附带任何担保。
