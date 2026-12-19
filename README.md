<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Resources/AppIcon-Dark.svg">
    <img src="Resources/AppIcon.svg" width="96" alt="MmToolBox icon">
  </picture>
</p>

<h1 align="center">MmToolBox</h1>

<p align="center">
  <b>Quiet when you want it, cool when you need it.</b><br>
  Open-source fan control &amp; temperature monitor for Apple Silicon Macs such as the MacBook Pro:<br>
  quiet and cool fan curves, live CPU/GPU temperatures and fan speed in the menu bar,<br>
  plus an archive tool: look inside a zip, 7z, rar or tar and extract only what you tick, or pack files into a zip, 7z or tar.gz.
</p>

<p align="center">
  <code>macOS 14+</code> · <code>Apple Silicon</code> · <code>Swift, no dependencies</code> · <code>MIT</code>
</p>

<p align="center"><b>English</b> · <a href="README.zh-CN.md">简体中文</a></p>

<p align="center"><a href="#install"><b>⬇ Install (about 5 minutes)</b></a> · <a href="#uninstall">Uninstall</a></p>

<p align="center"><sub>♥ Like MmToolBox? Sponsor it on <a href="https://buymeacoffee.com/maxmininal">Buy Me a Coffee</a> or <a href="https://afdian.com/a/mmstudio">Afdian (爱发电)</a></sub></p>

<p align="center">
  <img src="docs/images/social-preview.png" width="880" alt="MmToolBox: the monitor and fan views in light mode, and the archive and compress windows in dark mode">
</p>

| <img src="docs/images/mode-auto.svg" width="150" alt="Auto"> | <img src="docs/images/mode-cool.svg" width="150" alt="Cool"> | <img src="docs/images/mode-chill.svg" width="150" alt="Chill"> | <img src="docs/images/mode-manual.svg" width="150" alt="Manual"> |
|:-:|:-:|:-:|:-:|
| **Auto**<br>macOS decides | **Cool**<br>always on, quiet, climbs from 90°C | **Chill**<br>case first, climbs from 85°C | **Manual**<br>fixed speed |

<p align="center"><sub>Each mode is a curve from CPU temperature (40–105°C) to fan speed. The orange part is where the mode climbs toward full speed; the dashed line is macOS Auto as measured on an M3 MacBook Pro.</sub></p>

> [!TIP]
> **These four modes are a starting point, not the answer.** MmToolBox is made to be changed: sit down with an AI coding assistant (Claude Code or similar), tell it how you want your Mac to feel (silent, a cool palm rest, never throttling), and design a fan mode of your own. No Swift needed. [Here's how ↓](#design-your-own-fan-mode-with-ai)

A tiny native macOS menu bar app (called Fanline until December 2026) for **seeing what your Mac is doing** (temperature, power, memory pressure, network speed, what's heating it up), **deciding how its fan behaves**, and a small toolbox: **opening archives** to preview what's inside and extract just the parts you want, and **compressing** files into one. No third-party dependencies. Requires macOS 14+ on Apple Silicon.

> [!WARNING]
> **Personal project, use at your own risk.**
> - Only tested on a **MacBook Pro 14" M3 (Mac15,3, single fan)**. Other models may use different SMC sensor names, so readings and fan behavior may be off.
> - The first time you enable fan control, it installs a **setuid-root helper** (`mm-smc-helper`) with administrator rights; from then on it can write to the SMC to change fan speed. Read the source before you use it.
> - You build it yourself from source ([steps below](#install), no coding needed). There's no signed or notarized download, no promise of maintenance, and no support.
>
> **Ran into a problem, or have a different Mac?** Instead of waiting for a fix, point an AI coding assistant (Claude Code or similar) at this repo and have it adapt the code for you. The project is small (~8k lines), dependency-free, and ships with the tooling to read your Mac's sensors.

---

## Install

You need an Apple Silicon Mac (M1 or later) on macOS 14 Sonoma or newer. It takes about 5 minutes: you paste two commands into Terminal, and no coding is involved.

**1. Open Terminal.** Press `⌘ Space`, type `Terminal`, press Return.

**2. Install Apple's Command Line Tools** (the free compiler from Apple). Paste this and press Return, then click **Install** in the window that pops up and wait for it to finish. If it says the tools are already installed, go on to step 3.

```bash
xcode-select --install
```

**3. Download, build and install MmToolBox.** This puts the source in a `MmToolBox` folder in your home folder, builds the app and copies it to Applications:

```bash
git clone https://github.com/MmABC123/MmToolBox.git ~/MmToolBox && zsh ~/MmToolBox/scripts/install.sh
```

**4. Turn on fan control.** MmToolBox opens in the menu bar at the top right of the screen. Click its icon, click **Unlock fan control** and enter your Mac login password once (that installs the small helper allowed to change fan speed), then pick a fan mode.

**Update** to the latest version later:

```bash
git -C ~/MmToolBox pull && zsh ~/MmToolBox/scripts/install.sh
```

**Installed it back when it was called Fanline?** Update the same way from your old folder: `git -C ~/Fanline pull && zsh ~/Fanline/scripts/install.sh`. The installer quits and removes `Fanline.app`, installs `MmToolBox.app` and carries your settings over. Turn **Launch at login** back on once, since macOS ties it to the app's name.

<details>
<summary><b>Or let an AI assistant install it for you</b></summary>

If you use Claude Code or a similar AI coding assistant, paste this to it:

> Install MmToolBox from https://github.com/MmABC123/MmToolBox on my Mac: make sure Apple's Command Line Tools are installed, clone the repo to ~/MmToolBox, read scripts/install.sh, then run it. Tell me what each step does before you run it.

</details>

### Uninstall

```bash
zsh ~/MmToolBox/scripts/uninstall.sh
```

It hands the fan back to macOS, then removes the app (and an old `Fanline.app`), the fan helper (asks for your password) and the app's settings. Afterwards you can delete the `~/MmToolBox` folder.

---

## Design your own fan mode with AI

How a fan should behave is personal. One person wants silence and doesn't mind a warm palm rest; another wants the case cool on their lap; another only cares about the chip never throttling. It also depends on your Mac, your desk, your room, and your ears. No preset fits everyone, including the ones in this repo.

MmToolBox is meant to be changed, and you don't need to know Swift to do it. An AI coding assistant can read the code, measure your Mac, and write the mode for you; you judge the result by ear and by touch. **This project is an invitation: work with an AI to design the fan modes you actually want.**

That's how MmToolBox's own modes came about. We read every temperature sensor on the test Mac, ran full-load tests while logging them, found which sensors track the chip, the interior, and the case, and shaped the Cool and Chill curves from that data. You can do the same:

1. **Say what you want**: quiet, a cool palm rest, a cool lap, no throttling, battery life… in plain words.
2. **Let it read your sensors**: build the app, then run `./MmToolBox.app/Contents/MacOS/mm-smc-helper status`. Ask your assistant to dump every temperature key on your Mac and work out which ones matter.
3. **Measure**: have the assistant run a load test (for example 10 minutes of full CPU load) while logging fan speed and temperatures, then compare.
4. **Shape it**: each mode is a `FanModeProfile` in [`FanCurveControllers.swift`](Sources/MmToolBox/Services/FanCurveControllers.swift): the curve points (slope and climb), the setpoint, the case and interior lift, how fast it ramps up and down. Change one, add a fifth mode next to the four, or write a new controller.
5. **Live with it**: `zsh scripts/install.sh` installs your version. The curve chart in the app is drawn from your profile, and the live dot shows the fan following it. Use it for a day, tell the assistant what felt wrong, and go again.

A prompt to start with:

> This is MmToolBox, a fan control app for Apple Silicon Macs. My Mac is a *[model]*. I want *[what you care about]*. Read the code, list the temperature sensors on my Mac, run a 10-minute load test logging fan speed and temperatures, and propose a new fan mode for me. Keep the 105°C safety fallback. Explain what you changed before I install it.

Or something smaller:

- *"Make Cool quieter: keep the fan near minimum until 92°C. I don't mind a warmer palm rest."*
- *"Add a Lap mode that keeps the palm rest and battery below 35°C. Noise doesn't matter."*
- *"Add a Meeting mode that never goes above 3000 rpm unless the 105°C safety net kicks in."*
- *"My Mac is a MacBook Pro 16 with two fans. Check the sensor names and make Chill work on it."*

Whatever you change, keep the safety nets: the 105°C fallback, full speed when macOS throttles, and handing the fan back to macOS on quit.

---

## Features

- **Four fan modes**, each drawn in the app as exactly the curve it follows (smoothed CPU average → fan speed), with macOS Auto as a dashed reference and a live dot showing where the fan is right now:
  - **Auto**: macOS manages the fan. Measured on an M3 MacBook Pro 14, it works like a thermostat: the fan stops at light load, sits near idle (~2500 rpm) even with the CPU at 90–95°C, and only ramps hard once the CPU average reaches about 100°C, then backs off to whatever holds it near 97°C.
  - Cool and Chill work the same way, only earlier. Each curve is a gentle slope that, from the mode's setpoint, climbs harder and harder to full speed over 10–15°C, instead of Auto's sudden jump. Both are always in control on AC and never stop the fan.
  - **Cool**: always on and quiet. Hardware minimum up to `60°C`, a slow slope to `35%` at `85°C`, then from `90°C` a gradual climb (`60%` at `95°C`, `82%` at `100°C`, full at `104°C`), starting ≈7°C before Auto's jump. Palm rest or battery above `35°C` slowly adds up to `10%`. It follows sustained heat, not short bursts: the curve only counts a temperature the CPU has held for the last 90 s, so an app that pegs the CPU for a minute and quits doesn't move the fan at all. After that it ramps up gently (a rising temperature is smoothed over 60 s). Ramps up ≤1%/s, down ≤1%/s (holding 15 s after a rise).
  - **Chill**: a cool case first, noise second. Never below `25%`, a steeper slope to `45%` at `80°C` and `52%` at `85°C`, then a climb (`64%` at `90°C`, `80%` at `95°C`, full at `100°C`). Interior heat (`TH0x`, which warms 1–2 minutes before the case) and a palm rest above `32°C` add up to `30%`; the chart marks that extra as a short tick above the curve. Ramps up ≤2%/s, down ≤0.5%/s (holding 60 s).
  - If macOS starts throttling anyway, either mode heads for full speed 4× faster.
  - On this Mac, fan speed moves the CPU temperature only a few degrees (full speed vs. idle is worth roughly 4–8°C under sustained load), so a steeper climb would add a lot of noise for little gain; that's why both curves ramp gradually. What the fan does move a lot is the interior and the case.
  - Those ramp limits keep the fan from chasing short load changes. Switching modes yourself skips them: the fan moves to the new mode's speed at 5%/s with no hold (Chill → Cool takes about 5 s), then the mode's own ramps take over.
  - **Manual**: pick a fixed speed with the slider.
  - Percentages are positions between minimum and maximum RPM (0% = minimum RPM, still spinning).
- **Safety nets**:
  - CPU peak (including `TCMz`) at or above `105°C` for ~30 s: every mode the app drives goes straight to full speed and returns to its curve, or to your manual level, below `95°C`. Manual stays Manual: handing the fan back to macOS would slow it down, since Auto barely spins until about 97°C. (macOS itself lets the CPU average sit near 97°C with peaks of 106–110°C, so a lower threshold or a shorter wait would trip during ordinary heavy work. If the chip really overheats, macOS throttles it regardless.)
  - On battery: Manual hands back to macOS when you unplug; Cool/Chill pause while on battery (you can still select them) and resume when you plug in.
  - Quitting or killing the app hands the fan back to macOS. Fanless Macs (e.g. MacBook Air) get monitoring only.
- **Glanceable first, details on demand**:
  - Menu bar readout you pick yourself: any mix of CPU, memory, CPU/GPU temperature, fan speed, power, network speed (`↓1.2M ↑340K`) and fan mode, with S / M / L presets and a live preview in the window. Fixed width so it never jitters, with a hint when it gets wide enough to hide behind the notch.
  - **Network speed**: current download / upload under the readouts in the popover and window, summed over Wi-Fi, Ethernet and other physical interfaces (VPN tunnels and loopback are left out so nothing is counted twice). Decimal units, like Activity Monitor.
  - Click for a popover; right-click or `↗` for a pinnable window with **5-minute temperature / fan / throttling history**, **GPU busy %** and **whole-system power (W)**.
  - **Heat source**: hidden while the Mac is idle; when it's working, shows the busiest process, expandable to the top 3 with switch to / quit / force quit.
- **Archives** (the toolbox): open a zip, 7z, rar, tar (plain, .gz, .bz2, .xz, .lzma, .lz, .Z), iso, xar / .pkg, cab, cpio, ar / .deb or lha from Finder (**Open With › MmToolBox**, or drop it on the Dock icon), from the popover, or by dropping it on the **Unarchive** box in the window.
  - The archive opens as a tree: sizes, dates, a padlock on encrypted files. Tick or untick any file or folder; Space or double-click shows a file in **Quick Look** before you extract anything.
  - **Extract** writes what you ticked next to the archive (or wherever you choose). Paths start from the deepest folder the ticked items share; one item lands as itself, several go in a folder named after the archive, and nothing is ever overwritten (`name 2`).
  - Zips made on Windows with Chinese (GBK), Japanese or other legacy file names come out readable. Password-protected zips ask for the password. `__MACOSX` clutter is hidden, `../` paths can't escape the destination, and files from a downloaded archive keep the "downloaded from the internet" mark, so Gatekeeper still checks them.
  - A lone compressed file (`notes.txt.gz`, `.bz2`, `.xz`, `.lzma`, `.lz`, `.Z`) opens as the one file inside.
  - Not supported: `.zst` and `.lz4` (the system libarchive leaves those to command-line tools a Finder-launched app can't rely on), encrypted 7z and RAR, and `.dmg` (a disk image, not an archive).
- **Compress** (the toolbox): drop files and folders on the **Compress** box in the window, or use the popover's compress icon, and they go into one archive.
  - **ZIP**, **7Z** (LZMA2, usually the smallest), **TAR.GZ** or **TAR.XZ**. One item is named after itself, several are called “Archive”; it's saved next to the first item (or wherever you choose) and never overwrites anything (`Archive 2.zip`).
  - ZIP can take a password: **AES-256** (strong, but Archive Utility and Windows' built-in unzip can't open it; 7-Zip, Keka or MmToolBox can) or **Compatible** (the old ZipCrypto scheme: opens anywhere, Finder included, but is easy to crack).
  - File names are stored as UTF-8, flagged as such, so they read correctly on Windows too. `.DS_Store`, `._` files and other Mac clutter are left out unless you untick that. Symlinks stay symlinks, permissions and dates are kept, and an unreadable file is skipped and reported rather than failing the whole archive.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/archive-en-dark.png"><img src="docs/images/archive-en-light.png" width="456" alt="The archive window: a zip opened as a tree with tick boxes"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/compress-en-dark.png"><img src="docs/images/compress-en-light.png" width="390" alt="The compress window: format, name, destination and an optional password"></picture>
</p>

- Both are built on the libarchive that ships with macOS: nothing extra to install. MmToolBox never makes itself the default app for archives; double-clicks still go to Archive Utility unless you change that in Finder.
- **Light**: samples every 2 s and only does the expensive work when it matters (no process scan while idle, SMC key lookups cached, HID sensors read only as a fallback). About 1–2% of one core with the window open.
- **Native and bilingual**: Swift + SwiftUI + AppKit + IOKit (AppleSMC) + Mach/libproc + libarchive, English/Chinese, drawn like a hand-drafted sheet: pencil on grid paper in light mode, a blueprint in dark mode.

---

## Development

Build the app in place and run it from the repo, without copying it to Applications:

```bash
zsh scripts/build_app.sh
open MmToolBox.app
```

The first time you enable fan control, click "Unlock fan control" and enter your administrator password once. The app installs `mm-smc-helper` as `/Library/PrivilegedHelperTools/com.fiveamai.mm-smc-helper` (setuid root), and all SMC writes go through it from then on. The app never replaces an installed helper; `scripts/install.sh` refreshes it when the newly built one differs.

Check sensors and fans from the command line:

```bash
./MmToolBox.app/Contents/MacOS/mm-smc-helper status
```

Regenerate the README images (popover and window in English/Chinese, light/dark, plus the mode curves) from live readings. It never touches the fan or your settings; the number is how many seconds of history to collect first:

```bash
./MmToolBox.app/Contents/MacOS/MmToolBox --snapshot docs/images 300
```

### Package a DMG (for your own machines)

```bash
zsh scripts/package_dmg.sh 1.0.0
```

The output lands in `dist/MmToolBox-1.0.0-arm64.dmg` with its SHA-256 printed. Without Apple Developer signing and notarization, macOS will refuse to open it on another Mac until you run:

```bash
xattr -cr /Applications/MmToolBox.app
```

---

## Project layout

```text
docs/images/                 README screenshots and mode curves (generated)
Resources/
├── AppIcon.icns / .svg      App icon: a gauge on drafting paper (Finder, light mode)
├── AppIcon-Dark.icns / .svg The blueprint version, used in the Dock in dark mode
└── MenuBarIcon.svg          Menu bar icon source
Sources/
├── CArchive/                C declarations for the system libarchive (macOS ships no header)
├── CSMCKit/                 C: AppleSMC read/write + IOHID temperature sensors
├── SMCKit/                  Swift: SMCClient — thermal snapshot, power, fan control
├── mm-smc-helper/           Root helper CLI: status / auto / set / ratio
└── MmToolBox/               Menu bar app, main window and archive windows
    ├── main.swift           Status item, popover, window lifecycle, Open With
    ├── MenuBarReadout.swift Menu bar items, text formatting and fixed width
    ├── AppState.swift       Sampling loop, fan modes, safety nets, preferences
    ├── L10n.swift           English/Chinese strings
    ├── Snapshot.swift       `--snapshot`: renders the README images
    ├── Archive/             ArchiveEngine (list / extract via libarchive), ArchiveSession
    │                        (tree, ticks, extraction plan), ArchiveWindows (Quick Look, keys),
    │                        CompressEngine / CompressSession (making archives)
    ├── Services/            FanCurveControllers (Cool/Chill profiles), FanControlService,
    │                        SystemMonitorService, NetworkMonitorService, ProcessSampler
    └── Views/               MenuBarPopoverView, MainWindowView, Components, FanCurveChart,
                             MenuBarSettingsSection, ToolboxSection, ArchiveView,
                             CompressView, MmDesignSystem
scripts/
├── build_app.sh             Native build that produces MmToolBox.app
├── generate_icon.swift      Draws both app icons (.icns and .svg)
├── install.sh               Builds, installs to Applications, refreshes the helper
├── package_dmg.sh           Packages a DMG
└── uninstall.sh             Removes the app, the helper and its settings
```

> The build script calls the Command Line Tools `swiftc` directly, without the SwiftUI macro plugins, so views don't use `@State`; all UI state lives in `AppState` (and `ArchiveSession` / `CompressSession` for archive and compress windows).

---

## Sponsor

MmToolBox is free and stays free. If it keeps your Mac quiet or cool and you'd like to say thanks, you can sponsor it on [Buy Me a Coffee](https://buymeacoffee.com/maxmininal) or [Afdian (爱发电)](https://afdian.com/a/mmstudio).

---

## License

[MIT](LICENSE): free to use, modify, and distribute, provided as is, without warranty.
