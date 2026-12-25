// Inspector: static PE32/PE32+ import & compatibility preflight mirroring ntdll/unix/env.c.
// Surfaces Liquor's engine-level auto-routing, anti-cheat/DRM preflight, and CJK locale detection before launch.
import Foundation

struct PEInspection: Equatable {
    let is32Bit: Bool
    let importsD3D12: Bool
    let importsD3D11: Bool
    let importsD3D9: Bool
    let importsOpenGL: Bool
    let importsVulkan: Bool
    let importsCEF: Bool

    var architectureLabel: String { is32Bit ? "32-bit (PE32)" : "64-bit (PE32+)" }

    var detectedAPIs: [String] {
        var out: [String] = []
        if importsD3D12 { out.append("DirectX 12") }
        if importsD3D11 { out.append("DirectX 10/11") }
        if importsD3D9 { out.append("DirectX 9") }
        if importsVulkan { out.append("Vulkan") }
        if importsOpenGL { out.append("OpenGL") }
        if importsCEF { out.append("Chromium/CEF") }
        return out
    }
}

enum AntiCheatPreflight: Equatable {
    case clear
    case offlineOnly(name: String, suggestedArg: String)
    case unsupportedKernel(name: String)
    case strictDRM(name: String)
}

struct AppPreflight: Equatable {
    let sourcePath: String
    let resolvedExePath: String?
    let exeName: String?
    let pe: PEInspection?
    let resolvedBackend: String
    let routingReason: String
    let isAutoRouted: Bool
    let needsD3DMetalWarning: Bool
    let autoCEFArgs: Bool
    let antiCheat: AntiCheatPreflight
    let autoJapaneseLocale: Bool
    let effectiveLocale: String
    let gameKeyboardMode: Bool
    let hideWine: Bool

    /// Short compact pill shown on the program icon grid.
    var gridBadge: (text: String, isWarning: Bool) {
        switch antiCheat {
        case .unsupportedKernel: return (L("Kernel AC", "커널 AC"), true)
        case .strictDRM: return (L("DRM Warn", "DRM 주의"), true)
        case .offlineOnly: return (L("Offline", "오프라인"), true)
        case .clear: break
        }
        if needsD3DMetalWarning { return (L("Needs DX12", "DX12 필요"), true) }
        switch resolvedBackend {
        case "d3dmetal": return ("D3DMetal", false)
        case "dxmt": return ("DXMT", false)
        case "dxvk": return ("DXVK", false)
        case "wined3d": return ("WineD3D", false)
        default: return (resolvedBackend.uppercased(), false)
        }
    }
}

enum PEInspector {
    private static func readU16(_ data: Data, at offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= data.count else { return nil }
        return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readU32(_ data: Data, at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        return UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func preadData(fd: Int32, offset: Int64, length: Int) -> Data? {
        guard offset >= 0, length > 0 else { return nil }
        var buf = Data(count: length)
        let got = buf.withUnsafeMutableBytes { raw -> ssize_t in
            guard let base = raw.baseAddress else { return -1 }
            return pread(fd, base, length, off_t(offset))
        }
        guard got > 0 else { return nil }
        buf.count = Int(got)
        return buf
    }

    /// Reads PE32/PE32+ import and delay-import DLL names via header pread, plus 1-level sibling DLLs (up to 16),
    /// matching Liquor's ntdll/unix/env.c (`winpc_pe_file`).
    static func inspect(exePath: String) -> PEInspection? {
        let fd = open(exePath, O_RDONLY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        let dir = (exePath as NSString).deletingLastPathComponent
        return inspectFD(fd: fd, dir: dir, depth: 0)
    }

    private static func inspectFD(fd: Int32, dir: String?, depth: Int) -> PEInspection? {
        guard let hdr = preadData(fd: fd, offset: 0, length: 4096), hdr.count >= 0x108 else { return nil }
        guard hdr[0] == 0x4D, hdr[1] == 0x5A else { return nil } // "MZ"
        guard let lfanewU32 = readU32(hdr, at: 0x3C) else { return nil }
        let lfanew = Int(lfanewU32)
        guard lfanew >= 0, lfanew <= hdr.count - 0x108 else { return nil }
        guard hdr[lfanew] == 0x50, hdr[lfanew + 1] == 0x45, hdr[lfanew + 2] == 0, hdr[lfanew + 3] == 0 else { return nil } // "PE\0\0"

        guard let nsecU16 = readU16(hdr, at: lfanew + 6),
              let optSizeU16 = readU16(hdr, at: lfanew + 20) else { return nil }
        let opt = lfanew + 24
        guard let magic = readU16(hdr, at: opt) else { return nil }

        let is32Bit: Bool
        let dirsOffset: Int
        switch magic {
        case 0x10B: is32Bit = true; dirsOffset = opt + 96   // PE32
        case 0x20B: is32Bit = false; dirsOffset = opt + 112 // PE32+
        default: return nil
        }
        guard dirsOffset >= 4, dirsOffset + 14 * 8 <= hdr.count,
              let numDirs = readU32(hdr, at: dirsOffset - 4) else { return nil }

        let importRVA = numDirs > 1 ? (readU32(hdr, at: dirsOffset + 1 * 8) ?? 0) : 0
        let delayRVA = numDirs > 13 ? (readU32(hdr, at: dirsOffset + 13 * 8) ?? 0) : 0

        let secBase = lfanew + 24 + Int(optSizeU16)
        guard secBase >= 0, secBase <= hdr.count else { return nil }
        let maxSec = min(Int(nsecU16), (hdr.count - secBase) / 40)

        struct Section { let va: UInt32; let span: UInt32; let raw: UInt32 }
        var sections: [Section] = []
        sections.reserveCapacity(maxSec)
        for k in 0..<maxSec {
            let s = secBase + k * 40
            guard let vs = readU32(hdr, at: s + 8),
                  let va = readU32(hdr, at: s + 12),
                  let rawSz = readU32(hdr, at: s + 16),
                  let rawPtr = readU32(hdr, at: s + 20) else { continue }
            sections.append(Section(va: va, span: vs > 0 ? vs : rawSz, raw: rawPtr))
        }

        func rvaToOffset(_ rva: UInt32) -> Int64? {
            guard rva > 0 else { return nil }
            for s in sections {
                if rva >= s.va && rva < s.va &+ s.span {
                    return Int64(rva - s.va) + Int64(s.raw)
                }
            }
            return nil
        }

        var d3d12 = false, d3d11 = false, d3d9 = false, opengl = false, vulkan = false, cef = false
        var siblingCount = 0

        for d in 0..<2 {
            let tableRVA = d == 0 ? importRVA : delayRVA
            guard let tableOff = rvaToOffset(tableRVA) else { continue }
            let descSize = d == 0 ? 20 : 32
            let nameFieldOffset = d == 0 ? 12 : 4

            for i in 0..<512 {
                guard let desc = preadData(fd: fd, offset: tableOff + Int64(i * descSize), length: descSize),
                      desc.count == descSize else { break }
                guard let nameRVA = readU32(desc, at: nameFieldOffset), nameRVA != 0 else { break }
                if d == 1 {
                    guard let attrs = readU32(desc, at: 0), (attrs & 1) != 0 else { continue } // RVA-based delay import only
                }
                guard let nameOff = rvaToOffset(nameRVA),
                      let rawName = preadData(fd: fd, offset: nameOff, length: 64) else { continue }
                let nulIdx = rawName.firstIndex(of: 0) ?? rawName.count
                let name = String(decoding: rawName[..<nulIdx], as: UTF8.self).lowercased()
                if name == "d3d12.dll" { d3d12 = true }
                else if name == "d3d11.dll" || name.hasPrefix("d3d10") { d3d11 = true }
                else if name == "d3d9.dll" { d3d9 = true }
                else if name == "opengl32.dll" { opengl = true }
                else if name == "vulkan-1.dll" { vulkan = true }
                else if name == "libcef.dll" { cef = true }
                else if depth == 0, let dir, siblingCount < 16, !name.contains("/"), !name.contains("\\"), name.hasSuffix(".dll") {
                    let sibPath = "\(dir)/\(name)"
                    let sfd = open(sibPath, O_RDONLY)
                    if sfd >= 0 {
                        siblingCount += 1
                        if let sib = inspectFD(fd: sfd, dir: nil, depth: 1) {
                            d3d12 = d3d12 || sib.importsD3D12
                            d3d11 = d3d11 || sib.importsD3D11
                            d3d9 = d3d9 || sib.importsD3D9
                            opengl = opengl || sib.importsOpenGL
                            vulkan = vulkan || sib.importsVulkan
                        }
                        close(sfd)
                    }
                }
            }
        }

        return PEInspection(
            is32Bit: is32Bit,
            importsD3D12: d3d12,
            importsD3D11: d3d11,
            importsD3D9: d3d9,
            importsOpenGL: opengl,
            importsVulkan: vulkan,
            importsCEF: cef
        )
    }

    /// Resolves a `.exe`, `.url` (Steam), or `.lnk` shortcut to the Mac path of the underlying `.exe` when available.
    static func resolveExecutablePath(_ path: String, prefix: String = bottle) -> String? {
        let low = path.lowercased()
        if low.hasSuffix(".exe") {
            return FileManager.default.fileExists(atPath: path) ? path : nil
        }
        if low.hasSuffix(".url") {
            guard let sc = parseURLShortcut(path) else { return nil }
            return steamURLMainExePath(sc.url, prefix: prefix)
        }
        if low.hasSuffix(".lnk"), let d = FileManager.default.contents(atPath: path) {
            var runs: [String] = []
            for start in 0...1 {
                var units: [UInt16] = []
                var i = start
                while i + 1 < d.count { units.append(UInt16(d[i]) | UInt16(d[i + 1]) << 8); i += 2 }
                runs += String(decoding: units.map { $0 >= 0x20 && !(0xD800..<0xE000).contains($0) ? $0 : 0x0A }, as: UTF16.self)
                    .components(separatedBy: "\n")
            }
            runs += String(decoding: d.map { $0 >= 0x20 && $0 < 0x7F ? $0 : 0x0A }, as: UTF8.self).components(separatedBy: "\n")
            for candidate in runs.reversed() where candidate.lowercased().hasSuffix(".exe") && candidate.count > 4 {
                if let resolved = macPath(fromWinPath: candidate, prefix: prefix),
                   FileManager.default.fileExists(atPath: resolved) {
                    return resolved
                }
            }
        }
        return nil
    }

    /// Checks whether extra launch args request DX11 (mirrors `winpc_arg_dx11` in env.c).
    static func argsRequestDX11(_ args: String?) -> Bool {
        guard let args, !args.isEmpty else { return false }
        let tokens = args.split(whereSeparator: { $0.isWhitespace }).map { $0.lowercased() }
        return tokens.contains("-dx11") || tokens.contains("-d3d11") || tokens.contains("-force-d3d11")
    }

    /// Scans the executable's directory (top-level + 1 level deep) for known kernel anti-cheat or strict DRM markers.
    static func detectAntiCheat(exePath: String?) -> AntiCheatPreflight {
        guard let exePath else { return .clear }
        let fm = FileManager.default
        let dir = (exePath as NSString).deletingLastPathComponent
        var names: [String] = [(exePath as NSString).lastPathComponent.lowercased()]
        if let top = try? fm.contentsOfDirectory(atPath: dir) {
            for item in top.prefix(120) {
                let low = item.lowercased()
                names.append(low)
                if low.contains("anticheat") || low.contains("battleye") || low.contains("easyanticheat") || low.contains("binaries") {
                    if let sub = try? fm.contentsOfDirectory(atPath: "\(dir)/\(item)") {
                        names.append(contentsOf: sub.prefix(60).map { $0.lowercased() })
                    }
                }
            }
        }

        let strictKernel: [(needle: String, name: String)] = [
            ("navagio", "Krafton Zakynthos"),
            ("zakynthos", "Krafton Zakynthos"),
            ("zksvc", "Krafton Zakynthos"),
            ("tslgame_be", "BattlEye + Krafton Zakynthos"),
            ("vgk.sys", "Riot Vanguard"),
            ("vanguard", "Riot Vanguard"),
            ("eaanticheat", "EA AntiCheat"),
            ("blackcipher", "Nexon Game Security"),
            ("gameguard", "nProtect GameGuard"),
            ("xigncode", "XignCode3"),
            ("xhunter1", "XignCode3"),
            ("randgrid", "RICOCHET Anti-Cheat"),
            ("mhyprot", "miHoYo Kernel Anti-Cheat"),
            ("hoyokprotect", "HoYoKProtect"),
            ("sguard64", "ACE (Anti-Cheat Expert)"),
            ("anticheatexpert", "ACE (Anti-Cheat Expert)"),
        ]
        for ac in strictKernel where names.contains(where: { $0.contains(ac.needle) }) {
            return .unsupportedKernel(name: ac.name)
        }
        if names.contains(where: { $0.contains("easyanticheat") }) {
            return .offlineOnly(name: "Easy Anti-Cheat", suggestedArg: "-noeac")
        }
        if names.contains(where: { $0.contains("battleye") || $0.contains("bedaisy") || $0.contains("beservice") }) {
            return .offlineOnly(name: "BattlEye", suggestedArg: "-nobattleye")
        }
        let drms: [(needle: String, name: String)] = [
            ("alpharom", "AlphaROM"),
            ("softdenchi", "SoftDenchi"),
            ("securom", "SecuROM"),
            ("safedisc", "SafeDisc"),
        ]
        for drm in drms where names.contains(where: { $0.contains(drm.needle) }) {
            return .strictDRM(name: drm.name)
        }
        return .clear
    }

    /// Computes a complete preflight report matching Liquor's runtime engine decisions.
    static func preflight(for sourcePath: String,
                          prefix: String = bottle,
                          pcBackend: String,
                          d3dmetalReady: Bool,
                          pcDefaultLocale: String,
                          pcHideWine: Bool,
                          pcNoIME: Bool,
                          profile: Profile?) -> AppPreflight {
        let resolvedPath = resolveExecutablePath(sourcePath, prefix: prefix)
        let exeName = resolvedPath.map(ruleName) ?? PC.exeName(sourcePath)
        let pe = resolvedPath.flatMap { inspect(exePath: $0) }
        let dx11Arg = argsRequestDX11(profile?.args)

        var chosen = ""
        var reason = ""
        var isAuto = false
        var needsD3DM = false

        if let customG = profile?.graphics, !customG.isEmpty {
            chosen = customG
            reason = L("Per-app override", "사용자 개별 지정")
        } else if pcBackend != "auto" {
            chosen = pcBackend
            reason = L("Fixed PC backend", "PC 고정 백엔드")
        } else if let pe {
            isAuto = true
            if pe.importsD3D12 && !pe.is32Bit && !dx11Arg {
                if d3dmetalReady {
                    chosen = "d3dmetal"
                    reason = L("PE import (d3d12.dll) → D3DMetal auto-routing", "PE 임포트(d3d12.dll) → D3DMetal 자동 라우팅")
                } else {
                    chosen = "dxmt"
                    reason = L("d3d12.dll detected · D3DMetal not installed, falling back to DXMT", "d3d12.dll 감지됨 · D3DMetal 미설치로 DXMT 폴백")
                    needsD3DM = true
                }
            } else if pe.importsD3D11 || pe.importsD3D12 {
                chosen = "dxmt"
                if pe.importsD3D12 && pe.is32Bit {
                    reason = L("32-bit guard → DXMT auto-routing", "32비트 보호 → DXMT 자동 라우팅")
                } else if pe.importsD3D12 && dx11Arg {
                    reason = L("-dx11 flag honored → DXMT auto-routing", "-dx11 옵션 적용 → DXMT 자동 라우팅")
                } else {
                    reason = L("PE import (DX10/11) → DXMT auto-routing", "PE 임포트(DX10/11) → DXMT 자동 라우팅")
                }
            } else if pe.importsD3D9 {
                chosen = "wined3d"
                reason = L("PE import (d3d9.dll) → WineD3D auto-routing", "PE 임포트(d3d9.dll) → WineD3D 자동 라우팅")
            } else if pe.is32Bit {
                chosen = "dxmt"
                reason = L("32-bit executable → DXMT auto-routing", "32비트 실행 파일 → DXMT 자동 라우팅")
            } else {
                chosen = d3dmetalReady ? "d3dmetal" : "dxmt"
                reason = d3dmetalReady ? L("Auto default (D3DMetal)", "자동 기본값 (D3DMetal)") : L("Auto default (DXMT)", "자동 기본값 (DXMT)")
            }
        } else {
            isAuto = true
            chosen = d3dmetalReady ? "d3dmetal" : "dxmt"
            reason = L("Engine inspects PE imports automatically at launch", "실행 시 엔진이 PE 임포트를 자동 분석")
        }

        if chosen == "d3dmetal" && !d3dmetalReady {
            chosen = "dxmt"
            needsD3DM = true
            reason = L("D3DMetal not installed → automatic DXMT fallback", "D3DMetal 미설치 → DXMT 자동 폴백")
        }

        let autoCEF = (pe?.importsCEF == true) && (profile?.args?.isEmpty ?? true)
        let antiCheat = detectAntiCheat(exePath: resolvedPath)
        let autoJP: Bool
        let effLocale: String
        if let loc = profile?.locale, !loc.isEmpty {
            autoJP = false
            effLocale = L("Override (\(loc))", "개별 지정 (\(loc))")
        } else if let rp = resolvedPath,
                  (pcDefaultLocale == "default" || pcDefaultLocale == "ko_KR.UTF-8"),
                  Diagnose.shouldAutoJapaneseLocale(rp) {
            autoJP = true
            effLocale = L("Auto Japanese (ja_JP.UTF-8 · CP932)", "자동 일본어 (ja_JP.UTF-8 · CP932)")
        } else {
            autoJP = false
            effLocale = pcDefaultLocale == "default" ? L("System Default", "기본 (macOS 설정)") : pcDefaultLocale
        }

        return AppPreflight(
            sourcePath: sourcePath,
            resolvedExePath: resolvedPath,
            exeName: exeName,
            pe: pe,
            resolvedBackend: chosen,
            routingReason: reason,
            isAutoRouted: isAuto,
            needsD3DMetalWarning: needsD3DM,
            autoCEFArgs: autoCEF,
            antiCheat: antiCheat,
            autoJapaneseLocale: autoJP,
            effectiveLocale: effLocale,
            gameKeyboardMode: (profile?.noIME == true) || pcNoIME,
            hideWine: (profile?.hideWine == true) || pcHideWine
        )
    }
}
