// Diagnose: inspects run logs and game folders to explain quick crashes and suggest 1-click fixes.
import Foundation

enum FixAction: Equatable {
    case installVerbs([String], label: String)
    case setLocale(String, label: String)
    case setArgs(String, label: String)
    case setGraphics(String, label: String)
    case setHideWine(Bool, label: String)
    case infoOnly
}

struct Diagnosis: Equatable {
    let summary: String
    let detail: String?
    let action: FixAction
}

struct SteamAntiCheatHit: Equatable {
    let gameName: String?
    let antiCheats: [String]

    var summary: String {
        let ac = antiCheats.joined(separator: " · ")
        if let g = gameName, !g.isEmpty {
            return L("\(g): blocked by kernel anti-cheat (\(ac))", "\(g): 커널 안티치트(\(ac))로 인해 실행 불가")
        }
        return L("Kernel anti-cheat detected in Steam game (\(ac))", "Steam 게임에서 커널 안티치트(\(ac)) 감지됨")
    }

    var diagnosis: Diagnosis {
        let offlineCapable = !antiCheats.isEmpty && antiCheats.allSatisfy { $0 == "Easy Anti-Cheat" || $0 == "BattlEye" }
        let detail = offlineCapable
            ? L("Online multiplayer requires a Windows kernel driver and cannot run under Wine on macOS. For single-player/offline modes, add -noeac or -nobattleye in Steam launch options or launch the non-anti-cheat binary directly.",
                "온라인 멀티플레이는 Windows 커널 드라이버가 필요해 macOS(Wine)에서 지원되지 않습니다. 싱글·오프라인 모드를 지원하는 경우 Steam 시작 옵션에 -noeac 또는 -nobattleye를 추가하거나 안티치트 없는 본체 실행 파일을 직접 실행하십시오.")
            : L("Requires a Windows Ring-0 kernel driver and cannot run under Wine on macOS. Use cloud gaming (e.g., GeForce NOW) or a remote Windows PC.",
                "Windows Ring-0 커널 드라이버가 필요해 macOS(Wine) 환경에서는 실행할 수 없습니다. 클라우드 게이밍(GeForce NOW 등) 또는 원격 Windows PC가 필요합니다.")
        return Diagnosis(summary: summary, detail: detail, action: .infoOnly)
    }
}

enum Diagnose {
    /// Known Windows DLL prefixes/names -> winetricks verb that provides them.
    private static let dllVerbs: [(match: String, verb: String, note: String)] = [
        ("d3dx9_", "d3dx9", "DirectX 9 확장"),
        ("d3dcompiler_47", "d3dcompiler_47", "D3D 셰이더 컴파일러 47"),
        ("d3dcompiler_43", "d3dcompiler_43", "D3D 셰이더 컴파일러 43"),
        ("d3dx11_", "d3dx11_43", "DirectX 11 확장"),
        ("vcruntime140", "vcrun2022", "Visual C++ 2015–2022"),
        ("msvcp140", "vcrun2022", "Visual C++ 2015–2022"),
        ("concrt140", "vcrun2022", "Visual C++ 2015–2022"),
        ("vcomp140", "vcrun2022", "Visual C++ 2015–2022"),
        ("msvcr120", "vcrun2013", "Visual C++ 2013"),
        ("msvcp120", "vcrun2013", "Visual C++ 2013"),
        ("msvcr110", "vcrun2012", "Visual C++ 2012"),
        ("msvcp110", "vcrun2012", "Visual C++ 2012"),
        ("msvcr100", "vcrun2010", "Visual C++ 2010"),
        ("msvcp100", "vcrun2010", "Visual C++ 2010"),
        ("msvcr90", "vcrun2008", "Visual C++ 2008"),
        ("msvcp90", "vcrun2008", "Visual C++ 2008"),
        ("mfc140", "mfc140", "MFC 14"),
        ("xaudio2_", "xact", "XAudio / XACT"),
        ("x3daudio", "xact", "XAudio / XACT"),
        ("xapofx", "xact", "XAudio / XACT"),
        ("xactengine", "xact", "XAudio / XACT"),
        ("mfplat", "mf", "Media Foundation 동영상 코덱"),
        ("mfreadwrite", "mf", "Media Foundation 동영상 코덱"),
        ("mf.dll", "mf", "Media Foundation 동영상 코덱"),
        ("evr.dll", "mf", "Media Foundation 동영상 코덱"),
        ("wmvcore", "mf", "Media Foundation 동영상 코덱"),
        ("quartz", "directshow", "DirectShow 동영상"),
        ("amstream", "directshow", "DirectShow 동영상"),
        ("qasf", "directshow", "DirectShow 동영상"),
        ("qedit", "directshow", "DirectShow 동영상"),
        ("physx", "physx", "NVIDIA PhysX"),
        ("mscoree", "dotnet48", ".NET Framework 4.8"),
    ]

    private static let kernelAntiCheats: [(needle: String, name: String)] = [
        ("easyanticheat", "Easy Anti-Cheat"),
        ("battleye", "BattlEye"),
        ("bedaisy", "BattlEye"),
        ("beservice", "BattlEye"),
        ("navagio", "Krafton Zakynthos"),
        ("zakynthos", "Krafton Zakynthos"),
        ("zksvc", "Krafton Zakynthos"),
        ("vgk.sys", "Riot Vanguard"),
        ("vanguard", "Riot Vanguard"),
        ("gameguard", "nProtect GameGuard"),
        ("npgg", "nProtect GameGuard"),
        ("xigncode", "XignCode3"),
        ("xhunter1", "XignCode3"),
        ("wellbia", "XignCode3"),
        ("eaanticheat", "EA AntiCheat"),
        ("faceit", "FACEIT Anti-Cheat"),
        ("mhyprot", "miHoYo 커널 안티치트"),
        ("hoyokprotect", "HoYoKProtect"),
        ("anticheatexpert", "ACE (Anti-Cheat Expert)"),
        ("ace-base", "ACE (Anti-Cheat Expert)"),
        ("sguard64", "ACE (Anti-Cheat Expert)"),
        ("blackcipher", "Nexon Game Security"),
        ("randgrid.sys", "RICOCHET Anti-Cheat"),
        ("ahnlab", "AhnLab 보안 모듈"),
        ("astx", "AhnLab Safe Transaction"),
    ]

    private static let steamLogFailureHints = [
        "zwloaddriver", "failed to start", "failed to create driver",
        "err:service:", "err:ntoskrnl:", "err:module:", "err:seh:",
        "page fault", "c0000001", "c0000135",
    ]

    private static let strictDRMs: [(needle: String, name: String)] = [
        ("alpharom", "AlphaROM"),
        ("softdenchi", "SoftDenchi"),
        ("dmmgameplayer", "DMM Game Player"),
        ("securom", "SecuROM"),
        ("safedisc", "SafeDisc"),
    ]

    private static let jpEngineHints = [
        "bgi.exe", "siglusengine", "krkr", "kirikiri", "advhd", "reallive",
        "cmvs", "ethornell", "malie", "majiro", "qlie", "yuris", "artemis",
        "softpal", "pal.dll", "arc.nsa", "data.xp3", "game.xp3", "rio.arc",
    ]

    private static let assetExts: Set<String> = [
        "dll", "xp3", "pck", "arc", "pak", "nsa", "sar", "wolf",
        "rgssad", "rgss2a", "rgss3a", "rpa", "dat", "bin", "obb", "unity3d",
    ]

    /// True if a standalone copy of this exe would leave game DLLs or data archives behind.
    static func hasSiblingGameAssets(_ exePath: String) -> Bool {
        let fm = FileManager.default
        let dir = (exePath as NSString).deletingLastPathComponent
        let exeName = (exePath as NSString).lastPathComponent.lowercased()
        guard let items = try? fm.contentsOfDirectory(atPath: dir) else { return false }
        for item in items {
            let low = item.lowercased()
            if low == exeName || low.hasPrefix(".") { continue }
            let ext = (low as NSString).pathExtension
            if assetExts.contains(ext) { return true }
            if low.hasSuffix("_data") { return true }
        }
        return false
    }

    /// True if text contains Hiragana or Katakana commonly found in Japanese game paths.
    static func looksJapanese(_ text: String) -> Bool {
        text.unicodeScalars.contains { s in
            (0x3040...0x30FF).contains(s.value) || (0x31F0...0x31FF).contains(s.value)
        }
    }

    /// True if text contains Korean Hangul syllables or Jamo (used to avoid forcing JP locale on Korean-patched games).
    static func looksKorean(_ text: String) -> Bool {
        text.unicodeScalars.contains { s in
            (0xAC00...0xD7A3).contains(s.value) || (0x1100...0x11FF).contains(s.value) || (0x3130...0x318F).contains(s.value)
        }
    }

    /// Conservative pre-launch check: auto-run in ja_JP.UTF-8 (CP932) only for clearly Japanese-only VN/eroge
    /// executables with zero Korean characters in their filename or immediate folder.
    static func shouldAutoJapaneseLocale(_ path: String, siblingNames: [String]? = nil) -> Bool {
        let dir = (path as NSString).deletingLastPathComponent
        let exeName = (path as NSString).lastPathComponent
        let folderName = (dir as NSString).lastPathComponent
        if looksKorean(exeName) || looksKorean(folderName) { return false }
        let rawSiblings = siblingNames ?? ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [])
        if rawSiblings.contains(where: { looksKorean($0) }) { return false }
        let lowExe = exeName.lowercased()
        let lowSiblings = rawSiblings.map { $0.lowercased() }
        if jpEngineHints.contains(where: { lowExe.contains($0) }) { return true }
        if lowSiblings.contains(where: { s in jpEngineHints.contains(where: { s.contains($0) }) }) { return true }
        let hasAssets = lowSiblings.contains { assetExts.contains(($0 as NSString).pathExtension) || $0.hasSuffix("_data") }
        return (looksJapanese(exeName) || looksJapanese(folderName)) && hasAssets
    }

    /// Extracts missing DLL basenames from Wine `err:module:import_dll` lines.
    static func missingDLLs(in logText: String) -> [String] {
        var found: [String] = []
        var seen = Set<String>()
        for line in logText.components(separatedBy: "\n") {
            let low = line.lowercased()
            guard low.contains("import_dll") && low.contains("not found") else { continue }
            guard let libRange = low.range(of: "library ") else { continue }
            let rest = low[libRange.upperBound...]
            let token = rest.split(whereSeparator: { $0 == " " || $0 == "(" || $0 == "\r" || $0 == "\t" }).first.map(String.init) ?? ""
            let base = (token.replacingOccurrences(of: "\\", with: "/") as NSString).lastPathComponent
            if base.hasSuffix(".dll"), seen.insert(base).inserted { found.append(base) }
        }
        return found
    }

    /// Classifies a quick failure from log text, target path, sibling files, active locale, and current graphics engine.
    static func analyze(logText: String, path: String, siblingNames: [String]? = nil,
                        currentLocale: String?, currentGraphics: String,
                        nextGraphics: String) -> Diagnosis {
        let lowLog = logText.lowercased()
        let dir = (path as NSString).deletingLastPathComponent
        let siblings = (siblingNames ?? ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []))
            .map { $0.lowercased() }
        let pathLow = path.lowercased()

        // 1. Kernel anti-cheat or Korean security driver (cannot run online under Wine)
        let strictOnlyHints = ["navagio", "zakynthos", "zksvc", "tslgame_be"]
        let isStrictOnlineOnly = strictOnlyHints.contains { lowLog.contains($0) || pathLow.contains($0) }
        for ac in kernelAntiCheats {
            if lowLog.contains(ac.needle) || siblings.contains(where: { $0.contains(ac.needle) }) || pathLow.contains(ac.needle) {
                if !isStrictOnlineOnly && ac.name == "Easy Anti-Cheat" {
                    return Diagnosis(
                        summary: L("Kernel anti-cheat detected (Easy Anti-Cheat)", "커널 안티치트(Easy Anti-Cheat) 감지됨"),
                        detail: L("Online matchmaking is unsupported under Wine on macOS. Titles with offline/single-player support may run with -noeac.",
                                  "온라인 매칭은 macOS(Wine)에서 지원되지 않습니다. 싱글·오프라인 모드를 지원하는 경우 -noeac 옵션으로 실행할 수 있습니다."),
                        action: .setArgs("-noeac", label: L("Relaunch offline (-noeac)", "오프라인 옵션으로 다시 실행 (-noeac)"))
                    )
                }
                if !isStrictOnlineOnly && ac.name == "BattlEye" {
                    return Diagnosis(
                        summary: L("Kernel anti-cheat detected (BattlEye)", "커널 안티치트(BattlEye) 감지됨"),
                        detail: L("Online matchmaking is unsupported under Wine on macOS. Titles with offline/single-player support may run with -nobattleye.",
                                  "온라인 매칭은 macOS(Wine)에서 지원되지 않습니다. 싱글·오프라인 모드를 지원하는 경우 -nobattleye 옵션으로 실행할 수 있습니다."),
                        action: .setArgs("-nobattleye", label: L("Relaunch offline (-nobattleye)", "오프라인 옵션으로 다시 실행 (-nobattleye)"))
                    )
                }
                return Diagnosis(
                    summary: L("Kernel anti-cheat / security driver detected (\(ac.name))", "커널 안티치트/보안 모듈(\(ac.name)) 감지됨"),
                    detail: L("Requires a Windows kernel driver and cannot run under Wine on macOS.",
                              "Windows 커널 드라이버가 필요해 macOS(Wine) 환경에서는 실행할 수 없습니다."),
                    action: .infoOnly
                )
            }
        }

        // 1b. User-mode Wine environment detection refusal
        let wineDetectHints = ["wine is not supported", "cannot run under wine", "not supported on wine", "running under wine", "wine_get_version"]
        if wineDetectHints.contains(where: { lowLog.contains($0) }) {
            return Diagnosis(
                summary: L("Application refused to run after detecting Wine", "Wine 환경 감지로 인해 실행 거부됨"),
                detail: L("Enabling Hide Wine Environment (WINPC_HIDE_WINE) can bypass some user-mode launcher and anti-tamper checks.",
                          "Wine 환경 숨김(WINPC_HIDE_WINE)을 활성화하면 일부 런처·유저모드 안티탬퍼 검사를 통과할 수 있습니다."),
                action: .setHideWine(true, label: L("Relaunch with Hide Wine", "Wine 환경 숨김으로 다시 실행"))
            )
        }

        // 2. Strict Japanese package DRM
        for drm in strictDRMs {
            if lowLog.contains(drm.needle) || siblings.contains(where: { $0.contains(drm.needle) }) || pathLow.contains(drm.needle) {
                return Diagnosis(
                    summary: L("Blocked by strict DRM (\(drm.name))", "보호 DRM(\(drm.name))으로 인해 실행 차단됨"),
                    detail: L("Proprietary DRM packages often fail activation under Wine. Use a Steam or DRM-free release if available.",
                              "전용 DRM 패키지는 인증에 실패할 수 있습니다. Steam 또는 무DRM 버전 사용을 권장합니다."),
                    action: .infoOnly
                )
            }
        }

        // 3. Missing DLLs mapped to concrete winetricks verbs
        let dlls = missingDLLs(in: logText)
        if !dlls.isEmpty {
            var verbs: [String] = []
            var notes: [String] = []
            for dll in dlls {
                if let hit = dllVerbs.first(where: { dll.hasPrefix($0.match) || dll == $0.match }) {
                    if !verbs.contains(hit.verb) { verbs.append(hit.verb) }
                    if !notes.contains(hit.note) { notes.append(hit.note) }
                }
            }
            if verbs.contains("directshow") && !verbs.contains("lavfilters") {
                verbs.append("lavfilters")
            }
            if !verbs.isEmpty {
                return Diagnosis(
                    summary: L("Missing required DLL: \(dlls.prefix(3).joined(separator: ", "))", "필수 DLL 누락: \(dlls.prefix(3).joined(separator: ", "))"),
                    detail: L("Install: \(notes.joined(separator: ", ")).", "\(notes.joined(separator: ", ")) 설치가 필요합니다."),
                    action: .installVerbs(verbs, label: L("Install required patches (\(verbs.joined(separator: ", ")))", "필수 패치 설치 (\(verbs.joined(separator: ", ")))"))
                )
            }
            return Diagnosis(
                summary: L("Failed to load DLL: \(dlls.prefix(3).joined(separator: ", "))", "DLL 로드 실패: \(dlls.prefix(3).joined(separator: ", "))"),
                detail: L("A file may be missing from the application folder or an additional runtime is required.",
                          "프로그램 폴더의 일부 파일이 누락되었거나 추가 런타임이 필요합니다."),
                action: .setGraphics(nextGraphics, label: L("Relaunch with \(nextGraphics.uppercased())", "\(nextGraphics.uppercased())(으)로 다시 실행"))
            )
        }

        // 4. Video codec / DirectShow / Media Foundation crash
        let codecHints = ["err:quartz:", "err:mfplat:", "err:wmvcore:", "clsid_filtergraph", "directshow", "mfstartup", "gstreamer"]
        if codecHints.contains(where: { lowLog.contains($0) }) {
            return Diagnosis(
                summary: L("Video codec error (DirectShow / Media Foundation)", "동영상 코덱(DirectShow/Media Foundation) 오류"),
                detail: L("Installing DirectShow, LAV Filters, and Media Foundation codecs usually resolves opening/cutscene crashes.",
                          "오프닝 및 컷신 재생에 필요한 코덱 설치를 권장합니다."),
                action: .installVerbs(["directshow", "lavfilters", "mf"], label: L("Install video codecs (DirectShow·LAV·MF)", "동영상 코덱 설치 (DirectShow·LAV·MF)"))
            )
        }

        // 5. Chromium / Electron / NW.js (RPG Maker MV/MZ, launchers) sandbox or GPU crash
        let chromiumLog = ["fatal:gpu_data_manager", "check failed: !sandbox", "gpu_process_host", "viz_main_impl", "sandbox_win.cc"]
        let isChromiumApp = siblings.contains(where: { $0 == "nw.dll" || $0 == "nw_elf.dll" || $0 == "chrome_elf.dll" || $0 == "libcef.dll" })
            || pathLow.hasSuffix("/nw.exe") || pathLow.hasSuffix("/electron.exe")
        if chromiumLog.contains(where: { lowLog.contains($0) }) || (isChromiumApp && (lowLog.contains("sandbox") || lowLog.contains("0x80000003"))) {
            return Diagnosis(
                summary: L("Chromium/NW.js sandbox or GPU crash", "Chromium/NW.js 샌드박스·GPU 충돌"),
                detail: L("Launchers and RPG Maker MV/MZ games typically start normally with safe sandbox flags.",
                          "런처 및 RPG Maker MV/MZ 게임은 안전 옵션을 추가하면 정상 실행되는 경우가 많습니다."),
                action: .setArgs("--no-sandbox --in-process-gpu --disable-gpu", label: L("Relaunch with safe flags", "안전 옵션으로 다시 실행"))
            )
        }

        // 5b. DirectX 12 required while running on a non-D3DMetal translator
        let dx12Hints = ["directx 12 is not supported", "dx12 is not supported", "failed to create d3d12", "d3d12createdevice"]
        if currentGraphics != "d3dmetal" && dx12Hints.contains(where: { lowLog.contains($0) }) {
            return Diagnosis(
                summary: L("DirectX 12 (D3DMetal) required", "DirectX 12(D3DMetal) 필요"),
                detail: L("\(currentGraphics.uppercased()) does not support DirectX 12. Switch to D3DMetal (requires Apple GPTK).",
                          "현재 \(currentGraphics.uppercased()) 백엔드는 DirectX 12를 지원하지 않습니다. D3DMetal로 전환하십시오."),
                action: .setGraphics("d3dmetal", label: L("Relaunch with D3DMetal (DX12)", "D3DMetal(DX12)로 다시 실행"))
            )
        }

        // 5c. Steam client required
        let steamHints = ["steam must be running", "unable to initialize steam", "steamapi_init() failed", "steam is not running"]
        if steamHints.contains(where: { lowLog.contains($0) }) {
            return Diagnosis(
                summary: L("Steam client must be running", "Steam 실행 필요"),
                detail: L("Start Steam, sign in, and launch this game from your Steam library.",
                          "Steam을 먼저 실행하고 로그인한 뒤 Steam 라이브러리에서 실행하십시오."),
                action: .infoOnly
            )
        }

        // 5d. 0xc000007b invalid image format (32/64-bit runtime DLL mismatch)
        if lowLog.contains("c000007b") || lowLog.contains("status_invalid_image_format") {
            return Diagnosis(
                summary: L("32/64-bit runtime DLL mismatch (0xc000007b)", "32/64비트 런타임 DLL 불일치(0xc000007b)"),
                detail: L("Installing Visual C++ 2015–2022 usually resolves this error.",
                          "Visual C++ 2015–2022 런타임 설치가 필요합니다."),
                action: .installVerbs(["vcrun2022"], label: L("Install Visual C++ 2015–2022", "Visual C++ 2015–2022 설치"))
            )
        }

        // 5e. XAudio / XACT sound crash
        if lowLog.contains("err:xaudio") || lowLog.contains("err:xact") {
            return Diagnosis(
                summary: L("XAudio / XACT audio error", "XAudio / XACT 오디오 오류"),
                detail: L("Installing the XAudio / XACT patch may resolve audio crashes.",
                          "XAudio/XACT 패치를 설치하면 오디오 오류 및 크래시가 해결될 수 있습니다."),
                action: .installVerbs(["xact"], label: L("Install XAudio / XACT", "XAudio / XACT 설치"))
            )
        }

        // 5f. .NET Framework missing / CLR crash
        if lowLog.contains("install .net") || lowLog.contains("err:mscoree") || lowLog.contains("clr.dll") {
            return Diagnosis(
                summary: L(".NET Framework runtime required", ".NET Framework 런타임 필요"),
                detail: L("Installing .NET Framework 4.8 is required (takes 10+ minutes).",
                          ".NET Framework 4.8 설치가 필요합니다(설치에 10분 이상 소요)."),
                action: .installVerbs(["dotnet48"], label: L("Install .NET Framework 4.8", ".NET Framework 4.8 설치"))
            )
        }

        // 5g. OpenGL context error -> WineD3D
        if currentGraphics != "wined3d" && (lowLog.contains("wglcreatecontext") || lowLog.contains("choosepixelformat")) {
            return Diagnosis(
                summary: L("OpenGL context initialization error", "OpenGL 화면 초기화 오류"),
                detail: L("Switching to WineD3D (compatibility backend) may resolve OpenGL initialization errors.",
                          "호환성 우선 백엔드(WineD3D)로 전환해 다시 시도할 수 있습니다."),
                action: .setGraphics("wined3d", label: L("Relaunch with WineD3D", "WineD3D로 다시 실행"))
            )
        }

        // 6. Japanese locale (Shift-JIS) mismatch for JP visual novels / eroge
        let isAlreadyJP = (currentLocale ?? "").lowercased().hasPrefix("ja")
        let isJPGame = looksJapanese(path) || siblings.contains(where: { s in
            looksJapanese(s) || jpEngineHints.contains(where: { s.contains($0) })
        }) || jpEngineHints.contains(where: { pathLow.contains($0) })
        if !isAlreadyJP && isJPGame {
            return Diagnosis(
                summary: L("Japanese locale (Shift-JIS / CP932) required", "일본어 로케일(Shift-JIS) 필요"),
                detail: L("Non-Japanese locales can cause immediate exit when reading Shift-JIS file paths or text.",
                          "한국어 로케일에서는 일본어 경로·문자열을 해석하지 못해 즉시 종료될 수 있습니다."),
                action: .setLocale("ja_JP.UTF-8", label: L("Relaunch with Japanese locale", "일본어 로케일로 다시 실행"))
            )
        }

        // 7. Default fallback: try next graphics backend
        return Diagnosis(
            summary: L("\((path as NSString).lastPathComponent) exited unexpectedly", "\((path as NSString).lastPathComponent) 비정상 종료"),
            detail: L("May be incompatible with the current graphics backend (\(currentGraphics.uppercased())).",
                      "현재 그래픽 백엔드(\(currentGraphics.uppercased()))와의 호환성 문제일 수 있습니다."),
            action: .setGraphics(nextGraphics, label: L("Relaunch with \(nextGraphics.uppercased())", "\(nextGraphics.uppercased())(으)로 다시 실행"))
        )
    }

    /// Extracts the last non-shared game folder name from `steamapps\common\<Game>\...` (including Wine `\\`-escaped logs).
    static func steamGameName(in logText: String) -> String? {
        var found: String? = nil
        let markers = ["steamapps\\common\\", "steamapps/common/"]
        for line in logText.components(separatedBy: "\n") {
            let norm = line.replacingOccurrences(of: "\\\\", with: "\\")
            for marker in markers {
                guard let r = norm.range(of: marker, options: .caseInsensitive) else { continue }
                let rest = norm[r.upperBound...]
                let name = rest.split(whereSeparator: { $0 == "\\" || $0 == "/" || $0 == "\"" || $0 == "\r" }).first.map(String.init) ?? ""
                if !name.isEmpty && name.lowercased() != "steamworks shared" {
                    found = name
                }
            }
        }
        return found
    }

    /// Detects kernel anti-cheat driver/service failures inside a Steam Wine log chunk.
    static func detectSteamAntiCheat(in logText: String, lastKnownGame: String? = nil) -> SteamAntiCheatHit? {
        var currentGame = lastKnownGame
        var matchedGame: String? = nil
        var detected: [String] = []

        for line in logText.components(separatedBy: "\n") {
            if let g = steamGameName(in: line) { currentGame = g }
            let low = line.lowercased()
            guard steamLogFailureHints.contains(where: { low.contains($0) }) else { continue }
            for ac in kernelAntiCheats where low.contains(ac.needle) {
                if !detected.contains(ac.name) { detected.append(ac.name) }
                if let g = currentGame { matchedGame = g }
            }
        }
        guard !detected.isEmpty else { return nil }
        return SteamAntiCheatHit(
            gameName: matchedGame ?? currentGame ?? steamGameName(in: logText),
            antiCheats: detected
        )
    }
}

/// Incrementally tails Steam's Wine log so kernel anti-cheat failures in Steam-launched games surface in Liquor.
struct SteamLogWatcher {
    private var offset: UInt64 = 0
    private var initialized = false
    private var reportedKeys = Set<String>()
    private var lastGame: String? = nil

    mutating func reset() {
        offset = 0
        initialized = false
        reportedKeys.removeAll()
        lastGame = nil
    }

    static func findLogPath(in dir: String = logDir) -> String? {
        let fm = FileManager.default
        for candidate in ["steam.log", "Steam.log"] {
            let full = "\(dir)/\(candidate)"
            if fm.fileExists(atPath: full) { return full }
        }
        guard let items = try? fm.contentsOfDirectory(atPath: dir) else { return nil }
        return items.first { $0.lowercased() == "steam.log" }.map { "\(dir)/\($0)" }
    }

    mutating func poll(logPath: String, steamRunning: Bool, now: Date = Date(),
                       recentWindowSeconds: TimeInterval = 1800) -> SteamAntiCheatHit? {
        let fm = FileManager.default
        guard let attr = try? fm.attributesOfItem(atPath: logPath),
              let sizeNum = attr[.size] as? NSNumber else {
            offset = 0
            reportedKeys.removeAll()
            lastGame = nil
            initialized = true
            return nil
        }
        let size = sizeNum.uint64Value
        let maxChunk: UInt64 = 262_144

        if !initialized {
            initialized = true
            let mtime = (attr[.modificationDate] as? Date) ?? .distantPast
            if steamRunning && now.timeIntervalSince(mtime) <= recentWindowSeconds {
                offset = size > 32_768 ? size - 32_768 : 0
            } else {
                offset = size
                return nil
            }
        } else if size < offset {
            offset = 0
            reportedKeys.removeAll()
            lastGame = nil
        }

        guard size > offset else { return nil }
        let readStart = (size - offset) > maxChunk ? (size - maxChunk) : offset
        guard let fh = FileHandle(forReadingAtPath: logPath) else { return nil }
        defer { try? fh.close() }
        try? fh.seek(toOffset: readStart)
        guard let data = try? fh.read(upToCount: Int(size - readStart)), !data.isEmpty else {
            offset = size
            return nil
        }
        offset = size

        let chunk = String(decoding: data, as: UTF8.self)
        let prevGame = lastGame
        if let g = Diagnose.steamGameName(in: chunk) { lastGame = g }
        guard let hit = Diagnose.detectSteamAntiCheat(in: chunk, lastKnownGame: prevGame) else { return nil }
        let key = "\((hit.gameName ?? "").lowercased())|\(hit.antiCheats.joined(separator: ","))"
        guard reportedKeys.insert(key).inserted else { return nil }
        return hit
    }
}
