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
            return "\(g): 커널 안티치트(\(ac)) 때문에 실행할 수 없어요"
        }
        return "Steam 게임에서 커널 안티치트(\(ac))가 감지됐어요"
    }

    var diagnosis: Diagnosis {
        let offlineCapable = !antiCheats.isEmpty && antiCheats.allSatisfy { $0 == "Easy Anti-Cheat" || $0 == "BattlEye" }
        let detail = offlineCapable
            ? "온라인 멀티플레이는 Windows 커널 드라이버가 필요해 맥(Wine)에서 실행할 수 없어요. 싱글·오프라인 모드를 지원하는 게임이면 Steam 시작 옵션에 -noeac 또는 -nobattleye를 넣거나 안티치트 없는 본체 실행 파일을 직접 열어 보세요."
            : "실제 Windows 커널 드라이버가 필요해 맥(Wine) 구조에서는 실행할 수 없어요. GeForce NOW 같은 클라우드 게이밍이나 원격 Windows PC가 필요해요."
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
                        summary: "커널 안티치트(Easy Anti-Cheat)가 감지됐어요",
                        detail: "온라인 매칭은 맥(Wine)에서 불가하지만, 싱글·오프라인 모드를 지원하는 게임은 -noeac 옵션으로 실행될 수 있어요.",
                        action: .setArgs("-noeac", label: "오프라인 옵션으로 다시 실행 (-noeac)")
                    )
                }
                if !isStrictOnlineOnly && ac.name == "BattlEye" {
                    return Diagnosis(
                        summary: "커널 안티치트(BattlEye)가 감지됐어요",
                        detail: "온라인 매칭은 맥(Wine)에서 불가하지만, 싱글·오프라인 모드를 지원하는 게임은 -nobattleye 옵션으로 실행될 수 있어요.",
                        action: .setArgs("-nobattleye", label: "오프라인 옵션으로 다시 실행 (-nobattleye)")
                    )
                }
                return Diagnosis(
                    summary: "커널 안티치트/보안 모듈(\(ac.name))이 감지됐어요",
                    detail: "실제 Windows 커널 드라이버가 필요해 맥(Wine) 구조에서는 실행할 수 없어요.",
                    action: .infoOnly
                )
            }
        }

        // 1b. User-mode Wine environment detection refusal
        let wineDetectHints = ["wine is not supported", "cannot run under wine", "not supported on wine", "running under wine", "wine_get_version"]
        if wineDetectHints.contains(where: { lowLog.contains($0) }) {
            return Diagnosis(
                summary: "프로그램이 Wine 환경을 감지해 실행을 거부했어요",
                detail: "Wine 환경 숨김(WINPC_HIDE_WINE)을 켜면 일부 런처·안티탬퍼 검사를 통과할 수 있어요.",
                action: .setHideWine(true, label: "Wine 환경 숨김으로 다시 실행")
            )
        }

        // 2. Strict Japanese package DRM
        for drm in strictDRMs {
            if lowLog.contains(drm.needle) || siblings.contains(where: { $0.contains(drm.needle) }) || pathLow.contains(drm.needle) {
                return Diagnosis(
                    summary: "보호 DRM(\(drm.name)) 때문에 막혔을 가능성이 높아요",
                    detail: "Steam판이나 무DRM(DLsite 등) 버전은 잘 돌아가지만, 전용 DRM 패키지는 인증이 실패할 수 있어요.",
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
                    summary: "필수 DLL이 없어요: \(dlls.prefix(3).joined(separator: ", "))",
                    detail: "\(notes.joined(separator: ", "))을(를) 설치하면 해결돼요.",
                    action: .installVerbs(verbs, label: "필수 패치 설치 (\(verbs.joined(separator: ", ")))")
                )
            }
            return Diagnosis(
                summary: "DLL을 찾지 못했어요: \(dlls.prefix(3).joined(separator: ", "))",
                detail: "게임 폴더의 파일이 빠졌거나 추가 런타임이 필요해요.",
                action: .setGraphics(nextGraphics, label: "\(nextGraphics.uppercased())(으)로 다시 실행")
            )
        }

        // 4. Video codec / DirectShow / Media Foundation crash
        let codecHints = ["err:quartz:", "err:mfplat:", "err:wmvcore:", "clsid_filtergraph", "directshow", "mfstartup", "gstreamer"]
        if codecHints.contains(where: { lowLog.contains($0) }) {
            return Diagnosis(
                summary: "동영상 코덱(DirectShow/Media Foundation) 오류로 보여요",
                detail: "야겜 오프닝이나 게임 컷신 재생에 필요한 코덱을 설치하면 해결되는 경우가 많아요.",
                action: .installVerbs(["directshow", "lavfilters", "mf"], label: "동영상 코덱 설치 (DirectShow·LAV·MF)")
            )
        }

        // 5. Chromium / Electron / NW.js (RPG Maker MV/MZ, launchers) sandbox or GPU crash
        let chromiumLog = ["fatal:gpu_data_manager", "check failed: !sandbox", "gpu_process_host", "viz_main_impl", "sandbox_win.cc"]
        let isChromiumApp = siblings.contains(where: { $0 == "nw.dll" || $0 == "nw_elf.dll" || $0 == "chrome_elf.dll" || $0 == "libcef.dll" })
            || pathLow.hasSuffix("/nw.exe") || pathLow.hasSuffix("/electron.exe")
        if chromiumLog.contains(where: { lowLog.contains($0) }) || (isChromiumApp && (lowLog.contains("sandbox") || lowLog.contains("0x80000003"))) {
            return Diagnosis(
                summary: "Chromium/NW.js 샌드박스·GPU 충돌로 보여요",
                detail: "런처나 RPG Maker MV/MZ 게임은 안전 옵션을 붙이면 켜지는 경우가 많아요.",
                action: .setArgs("--no-sandbox --in-process-gpu --disable-gpu", label: "안전 옵션으로 다시 실행")
            )
        }

        // 5b. DirectX 12 required while running on a non-D3DMetal translator
        let dx12Hints = ["directx 12 is not supported", "dx12 is not supported", "failed to create d3d12", "d3d12createdevice"]
        if currentGraphics != "d3dmetal" && dx12Hints.contains(where: { lowLog.contains($0) }) {
            return Diagnosis(
                summary: "이 게임은 DirectX 12(D3DMetal)가 필요해요",
                detail: "현재 \(currentGraphics.uppercased())에는 DX12가 없어 D3DMetal로 바꾸면 실행돼요.",
                action: .setGraphics("d3dmetal", label: "D3DMetal(DX12)로 다시 실행")
            )
        }

        // 5c. Steam client required
        let steamHints = ["steam must be running", "unable to initialize steam", "steamapi_init() failed", "steam is not running"]
        if steamHints.contains(where: { lowLog.contains($0) }) {
            return Diagnosis(
                summary: "Steam이 실행 중이어야 켜지는 게임이에요",
                detail: "먼저 Steam을 켜고 로그인한 뒤 Steam 안에서 실행해 주세요.",
                action: .infoOnly
            )
        }

        // 5d. 0xc000007b invalid image format (32/64-bit runtime DLL mismatch)
        if lowLog.contains("c000007b") || lowLog.contains("status_invalid_image_format") {
            return Diagnosis(
                summary: "32/64비트 런타임 DLL 불일치(0xc000007b) 오류예요",
                detail: "Visual C++ 2015–2022를 설치하면 대부분 해결돼요.",
                action: .installVerbs(["vcrun2022"], label: "Visual C++ 2015–2022 설치")
            )
        }

        // 5e. XAudio / XACT sound crash
        if lowLog.contains("err:xaudio") || lowLog.contains("err:xact") {
            return Diagnosis(
                summary: "XAudio / XACT 오디오 오류로 보여요",
                detail: "XAudio/XACT 패치를 설치하면 소리 오류·크래시가 해결될 수 있어요.",
                action: .installVerbs(["xact"], label: "XAudio / XACT 설치")
            )
        }

        // 5f. .NET Framework missing / CLR crash
        if lowLog.contains("install .net") || lowLog.contains("err:mscoree") || lowLog.contains("clr.dll") {
            return Diagnosis(
                summary: ".NET Framework 런타임이 필요한 프로그램이에요",
                detail: ".NET Framework 4.8을 설치하면 실행되는 경우가 많아요 (설치 10분 이상 소요).",
                action: .installVerbs(["dotnet48"], label: ".NET Framework 4.8 설치")
            )
        }

        // 5g. OpenGL context error -> WineD3D
        if currentGraphics != "wined3d" && (lowLog.contains("wglcreatecontext") || lowLog.contains("choosepixelformat")) {
            return Diagnosis(
                summary: "OpenGL 화면 초기화 오류로 보여요",
                detail: "호환성 우선 엔진(WineD3D)으로 바꾸면 실행될 수 있어요.",
                action: .setGraphics("wined3d", label: "WineD3D로 다시 실행")
            )
        }

        // 6. Japanese locale (Shift-JIS) mismatch for JP visual novels / eroge
        let isAlreadyJP = (currentLocale ?? "").lowercased().hasPrefix("ja")
        let isJPGame = looksJapanese(path) || siblings.contains(where: { s in
            looksJapanese(s) || jpEngineHints.contains(where: { s.contains($0) })
        }) || jpEngineHints.contains(where: { pathLow.contains($0) })
        if !isAlreadyJP && isJPGame {
            return Diagnosis(
                summary: "일본어 로케일(Shift-JIS)이 필요한 게임으로 보여요",
                detail: "일본 게임은 로케일이 한국어면 경로·글자를 못 읽어 바로 꺼질 수 있어요.",
                action: .setLocale("ja_JP.UTF-8", label: "일본어 로케일로 다시 실행")
            )
        }

        // 7. Default fallback: try next graphics backend
        return Diagnosis(
            summary: "\((path as NSString).lastPathComponent) 이(가) 바로 꺼졌어요",
            detail: "현재 그래픽(\(currentGraphics.uppercased()))과 맞지 않을 수 있어요.",
            action: .setGraphics(nextGraphics, label: "\(nextGraphics.uppercased())(으)로 다시 실행")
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
