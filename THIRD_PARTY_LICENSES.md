# Third-Party Licenses & Credits

Liquor builds on top of the open-source Wine and macOS graphics translation ecosystem.
No proprietary Apple binaries (such as Apple Game Porting Toolkit / D3DMetal) are
included in this repository or in Liquor's GitHub Releases.

| Component | License | Upstream |
|---|---|---|
| **Wine 10.0** (incl. CodeWeavers CrossOver OSS source) | LGPL-2.1-or-later | https://www.winehq.org / https://www.codeweavers.com/crossover/source |
| **DXMT** (Direct3D 10/11 to Metal) | MIT | https://github.com/3Shain/dxmt |
| **DXVK-macOS** (Direct3D 10/11 to Vulkan) | zlib | https://github.com/Gcenx/DXVK-macOS |
| **MoltenVK** (Vulkan to Metal) | Apache-2.0 | https://github.com/KhronosGroup/MoltenVK |
| **SDL2** (Gamepad input for winebus) | zlib | https://github.com/libsdl-org/SDL |
| **GStreamer** (Media Foundation / DirectShow video) | LGPL-2.1-or-later | https://gstreamer.freedesktop.org |
| **GnuTLS / Nettle / GMP** (TLS/Schannel) | LGPL-2.1-or-later / LGPL-3.0-or-later | https://www.gnutls.org |
| **FreeType** (Font rendering) | FreeType License (FTL) / GPLv2 | https://freetype.org |
| **Wine Mono** (.NET compatibility) | MIT / GPLv2 / LGPLv2 | https://github.com/madewokherd/wine-mono |
| **Wine Gecko** (MSHTML compatibility) | MPL-2.0 / GPL / LGPL | https://gitlab.winehq.org/wine/wine-gecko |
| **winetricks** (Optional runtime helper) | LGPL-2.1-or-later | https://github.com/Winetricks/winetricks |

## Optional User-Supplied Component (Not Redistributed)
- **Apple Game Porting Toolkit (`D3DMetal.framework`)**: Proprietary software subject to
  Apple's Game Porting Toolkit Evaluation License. Liquor does **not** bundle or host
  Apple GPTK. Users who want DirectX 12 translation can download the official DMG directly
  from Apple Developer and import it locally inside Liquor's Graphics tab.
