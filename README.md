<p align="center">
  <img src="Resources/AppIconPreview.png" width="128" height="128" alt="Liquor app icon" />
</p>

<h1 align="center">Liquor</h1>

<p align="center">
  <strong>Native macOS Windows PC Manager for Apple Silicon</strong> — powered by a custom-patched Wine 10 engine, automatic per-executable graphics routing, instant APFS snapshots, and CJK/Korean IME polish.
</p>

<p align="center">
  <a href="https://github.com/Hgoing/Liquor/actions/workflows/ci.yml"><img src="https://github.com/Hgoing/Liquor/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="https://github.com/Hgoing/Liquor/releases"><img src="https://img.shields.io/badge/macOS-14%2B%20Apple%20Silicon-black?logo=apple" alt="macOS 14+ Apple Silicon" /></a>
  <a href="./engine-patches"><img src="https://img.shields.io/badge/Engine-Wine%2010%20%2B%20DXMT%20%2B%20DXVK-blue" alt="Wine 10 + DXMT + DXVK" /></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT%20%2F%20LGPL--2.1--or--later-green" alt="License" /></a>
</p>

---

## Why Liquor?

Liquor treats each Wine prefix as an isolated **Windows PC** whose programs run directly as native macOS windows:

- **Zero-Friction First Run (Bilingual EN / KO & Built-In Winetricks)**: Download `Liquor.app` from [Releases](https://github.com/Hgoing/Liquor/releases). The UI automatically follows your macOS language (**English** or **Korean**, live-switchable from the sidebar footer), auto-downloads and SHA-256-verifies the open-source `LiquorEngine` (Wine 10 + DXMT + DXVK + MoltenVK + SDL2 + GStreamer + Wine Mono/Gecko), auto-fetches official `winetricks` with zero Homebrew requirement, and checks GitHub Releases for app/engine updates.
- **Per-Executable Graphics Routing & Live PE Preflight Inspector**: Custom `ntdll` patches inspect PE imports at process launch—including child games spawned by Steam—and pick the right translator (`DX10/11 → DXMT`, `DX9 → WineD3D`, optional `DX12 → D3DMetal`, 32-bit guarded, `-dx11` honored). Liquor's built-in **PE32/PE32+ Preflight Inspector** mirrors these exact engine rules directly in the UI, showing each app's architecture, detected DirectX/CEF imports, auto-routed backend, and anti-cheat/DRM compatibility *before* launch.
- **Instant APFS Snapshots**: Copy-on-write (`cp -c`) bottle snapshots in under a second with safe rollback before risky installs or runtime patches.
- **Downloads-Only Isolation**: By default, each Windows PC only sees `C:` (its own drive) and `D:` (`~/Downloads`)—no `Z:` host filesystem exposure or unexpected Mac USB/DMG mounts.
- **CJK & Korean Input Polish**: Built-in macOS Korean/Japanese font replacements, auto-CP932 locale detection for Japanese visual novels (without interfering with Korean-patched games), immediate IME composition caret tracking, Ctrl/Alt shortcut & 3D cursor-lock IME bypass, plus per-game **Game Keyboard Mode** (`no_ime=1`).
- **Screens (VNC) & AirPlay Remote Gaming Mode**: Custom `winemac.drv` and `ntdll` patches automatically detect AirPlay, Sidecar, iPad, and mirrored displays to prevent exclusive display capture (`CGCaptureAllDisplays`) blackouts and destructive resolution switches, automatically refit running borderless fullscreen games when switching displays or resolutions, enforce shareable macOS window capture (`NSWindowSharingReadOnly`), unlock VNC cursor confinement (`WINPC_SCREEN_SHARE=1`), and synthesize relative 3D camera mouse deltas from zero-delta remote pointer events—paired with an optional one-click **Virtual Desktop** (`1280×720` / `1600×900` / `1920×1080`).
- **Modern Game Compatibility Defaults**: `ROSETTA_ADVERTISE_AVX=1` (AVX/AVX2/FMA on macOS 15+), `WINE_LARGE_ADDRESS_AWARE=1`, MSync, GStreamer H.264/YUV video playback, SDL2 single-input gamepad mode, Steam `.url` desktop shortcut & icon integration, and smart crash diagnostics (missing DLLs, codecs, CEF sandbox, Steam kernel anti-cheat detection).
- **Optional Apple GPTK (`D3DMetal`) Import**: Liquor ships **100% open-source** with zero proprietary Apple binaries. Need DirectX 12? Download Apple's official Game Porting Toolkit `.dmg` from Apple Developer and import it in one click under **Graphics → Apple GPTK (D3DMetal)**.

---

## Installation

### Option 1: Homebrew Cask (Recommended)
```sh
brew tap Hgoing/liquor https://github.com/Hgoing/Liquor
brew install --cask --no-quarantine Hgoing/liquor/liquor
```

### Option 2: Prebuilt App (Direct Download)
1. Download `Liquor-1.5.1-macos-arm64.zip` from the [Latest Release](https://github.com/Hgoing/Liquor/releases/latest).
2. Unzip and move `Liquor.app` to `/Applications` (or `~/Applications`).
3. If macOS Gatekeeper warns on an ad-hoc signed open-source build:
   ```sh
   xattr -cr /Applications/Liquor.app
   ```
4. Open **Liquor** and click **Download & Install Liquor Engine** to fetch the open-source engine automatically. Future app updates install in one click right inside Liquor (SHA-256 & code-signature verified).

### Option 3: Build from Source
Requirements: Apple Silicon Mac, macOS 14+, Xcode Command Line Tools (`swiftc`), and optionally [`zig`](https://ziglang.org) (to cross-compile `tools/iconx.c` for Windows `.exe`/`.lnk` icon extraction).

```sh
git clone https://github.com/Hgoing/Liquor.git
cd Liquor
./build.sh
open ~/Applications/Liquor.app
```

To run the built-in self-test suite:
```sh
~/Applications/Liquor.app/Contents/MacOS/Liquor --selftest
```

---

## Optional: Adding Apple D3DMetal (DirectX 12)

Because Apple's Game Porting Toolkit EULA prohibits binary redistribution, Liquor does **not** include `D3DMetal.framework`.

1. Download the official **Game Porting Toolkit** `.dmg` from [Apple Developer](https://developer.apple.com/download/all/).
2. Open Liquor → **Graphics** tab → click **Import Apple GPTK (D3DMetal) DMG**.
3. Select the downloaded `.dmg` (or extracted folder). Liquor validates and copies `D3DMetal.framework`, `libd3dshared.dylib`, and the Wine D3D12 bridge into your local `LiquorEngine`.

---

## Architecture

```text
Liquor.app (SwiftUI, ARM64)
├── Sources/
│   ├── App.swift            # PC state controller, NavigationSplitView shell, toolbar & Menu Bar commands
│   ├── Views.swift          # Native macOS 14+ views (sidebar, app grid, inspector, gauges, log drawer)
│   ├── L10n.swift           # Bilingual English / Korean localization (system-aware + live switch)
│   ├── Core.swift           # Bottle config, env assembly (AVX2/LAA/MSync/DXMT/DXVK), APFS isolation
│   ├── EngineManager.swift  # GitHub Releases auto-downloader (SHA-256) & Apple GPTK DMG importer
│   ├── Inspector.swift      # Static PE32/PE32+ import parser, auto-routing preview & anti-cheat preflight
│   ├── Diagnose.swift       # Crash log analyzer, winetricks fixer & Steam kernel anti-cheat watcher
│   ├── Procs.swift          # Per-bottle lsof/ps process, RAM & CPU monitor
│   ├── Resources.swift      # Symlink-safe disk, shader cache, temp & log cleanup
│   ├── Snapshots.swift      # APFS clonefile instant bottle snapshots & atomic restore
│   └── SelfTest.swift       # Automated self-test suite (--selftest)
├── engine/                  # Wine 10 + x86_64 dependency build & packaging scripts
├── engine-patches/          # Custom Wine 10 patches (ntdll, winemac.drv, win32u, imm32, mfplat, gstreamer)
├── theme/                   # LGPL Wine light.msstyles recolored to Windows 11 light
└── tools/                   # iconx.c (Win32 icon extractor) & smoke test harness
```

---

## Compatibility & Known Limitations

- **Works well**: Single-player & co-op Steam/DRM-free games (DX9/10/11, plus DX12 with user-imported GPTK), Unity/Unreal Engine titles, indie games, Japanese visual novels (auto Shift-JIS/CP932), and user-mode / server-side anti-cheat titles.
- **Not supported (macOS Wine architectural limit)**: Online games requiring **Windows Ring-0 kernel anti-cheat drivers**—such as **PUBG** (BattlEye + Zakynthos), **EA SPORTS FC / FIFA 23+** (EA AntiCheat), **FC Online** (Nexon BlackCipher), **Valorant** (Vanguard), **Call of Duty** (RICOCHET), and online matchmaking in kernel-enforced BattlEye/EAC titles—cannot run under Wine on macOS. Liquor automatically detects kernel anti-cheat failures in Steam logs and explains why.

---

## License & Credits

- **Liquor Swift app (`Sources/`)**: [MIT License](./LICENSE).
- **Wine patches (`engine-patches/`) & Windows 11 light theme (`theme/`, `Resources/liquor.msstyles`)**: [LGPL-2.1-or-later](./theme/LICENSE).
- Full upstream credits and third-party notices: [THIRD_PARTY_LICENSES.md](./THIRD_PARTY_LICENSES.md).

Liquor is an independent open-source project and is not affiliated with CodeWeavers, WineHQ, Valve, Apple, or Microsoft.
