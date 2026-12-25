// Liquor UI: each bottle (Wine prefix) is one Windows computer; its programs run as Mac windows.
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CryptoKit

struct AppItem: Identifiable, Hashable { let id: String; let name: String; let path: String; let pinned: Bool }
struct Verb: Identifiable { let id: String; let title: String; let note: String }

var verbGroups: [(String, [Verb])] {
    [
        (L("Game Essentials", "게임 필수"), [
            Verb(id: "vcrun2022", title: "Visual C++ 2015–2022", note: L("Required by most modern games and apps", "대부분의 최신 게임·프로그램 필수 런타임")),
            Verb(id: "d3dx9", title: L("DirectX 9 Extensions (d3dx9)", "DirectX 9 확장 (d3dx9)"), note: L("Classic DX9 games and visual novels", "구형 DX9 게임·비주얼 노벨")),
            Verb(id: "d3dcompiler_47", title: L("D3D Shader Compiler 47", "D3D 셰이더 컴파일러 47"), note: L("Fixes DX11 and Unity shader errors", "DX11·Unity 게임 셰이더 오류 해결")),
            Verb(id: "xact", title: "XAudio / XACT", note: L("Fixes missing game audio or sound crashes", "게임 오디오 누락·크래시 해결")),
            Verb(id: "physx", title: "NVIDIA PhysX", note: L("Games using the PhysX physics engine", "PhysX 물리 엔진 사용 게임")),
        ]),
        (L("Video Codecs (Intros & Cutscenes)", "동영상 코덱 (오프닝·컷신)"), [
            Verb(id: "directshow", title: L("DirectShow Core (quartz, etc.)", "DirectShow 기본 (quartz 등)"), note: L("Fixes black screens in intros and cutscenes", "오프닝·컷신 검은 화면 해결")),
            Verb(id: "lavfilters", title: "LAV Filters", note: L("WMV, MP4, and H.264 game video playback", "WMV·MP4·H.264 게임 동영상 재생")),
            Verb(id: "mf", title: "Media Foundation", note: L("MP4/WMV cutscenes in Unity and modern games", "Unity·최신 게임 MP4/WMV 컷신")),
        ]),
        (L("Runtimes", "런타임"), [
            Verb(id: "dotnet48", title: ".NET Framework 4.8", note: L("Launchers and tools (takes 10+ min)", "런처·유틸리티 (설치 10분 이상 소요)")),
            Verb(id: "vcrun2013", title: "Visual C++ 2013", note: L("2013–2018 games and engines", "2013~2018 게임·엔진")),
            Verb(id: "vcrun2012", title: "Visual C++ 2012", note: L("Older game runtime", "구형 게임 런타임")),
            Verb(id: "vcrun2010", title: "Visual C++ 2010", note: L("Legacy app runtime", "구형 프로그램 런타임")),
            Verb(id: "vcrun2008", title: "Visual C++ 2008", note: L("Legacy app runtime", "구형 프로그램 런타임")),
            Verb(id: "mfc140", title: "MFC 14", note: L("Legacy desktop utilities", "일부 국내 유틸리티·프로그램")),
        ]),
        (L("Fonts & Languages", "글꼴·언어"), [
            Verb(id: "cjkfonts", title: L("CJK Fonts", "한중일 글꼴"), note: L("Fixes garbled Korean/Japanese/Chinese text (□□)", "한글·일본어 글자 깨짐(□□) 해결")),
            Verb(id: "fakejapanese", title: L("Japanese Font Aliases", "일본어 글꼴 별칭"), note: L("Additional MS Gothic / Meiryo fallbacks", "MS Gothic·Meiryo 추가 보완")),
            Verb(id: "corefonts", title: L("Microsoft Core Fonts", "MS 기본 글꼴"), note: L("Arial, Times New Roman, etc.", "Arial·Times New Roman 등")),
        ]),
        (L("Windows Version", "윈도우 버전"), [
            Verb(id: "win11", title: L("Report as Windows 11", "Windows 11로 표시"), note: L("Default", "기본값")),
            Verb(id: "win10", title: L("Report as Windows 10", "Windows 10으로 표시"), note: L("For apps that reject Windows 11", "Windows 11을 거부하는 프로그램용")),
            Verb(id: "win7", title: L("Report as Windows 7", "Windows 7로 표시"), note: L("For legacy games and utilities", "구형 게임·프로그램용")),
        ]),
    ]
}

let runnableExt: Set<String> = ["exe", "msi", "lnk", "url", "bat", "cmd"]

@MainActor
final class PC: ObservableObject {
    @Published var apps: [AppItem] = []
    @Published var running: [String] = []
    @Published var log: [String] = []
    @Published var busy: String? = nil
    @Published var retry: (path: String, diagnosis: Diagnosis)? = nil   // offered after a quick crash
    @Published var pendingFolderImport: String? = nil                 // unpacked game folder outside Downloads/C:
    @Published var snapshots: [String] = []
    @Published var installed: Set<String> = []
    @Published var freeGB: Double = 0
    @Published var pcs: [String] = []
    @Published var icons: [String: NSImage] = [:]   // app path -> its Windows icon
    @Published var profiles: [String: Profile] = [:]
    @Published var preflights: [String: AppPreflight] = [:]
    @Published var selectedAppPath: String? = nil
    @Published var adhocPreflight: AppPreflight? = nil
    @Published var isolated = true
    @Published var usage: BottleUsage = .empty
    @Published var storage: StorageReport = .empty
    @Published var storageLoading = false
    @Published var engineReady = false
    @Published var d3dmetalReady = false
    @Published var engineUpdateAvailable = false
    @Published var availableAppUpdate: AppUpdate? = nil
    @Published var current = pcName
    @Published var language: AppLanguage = L10n.mode {
        didSet {
            L10n.mode = language
            refreshPreflights()
        }
    }

    // graphics; backend "auto" = key unset, runtime default (D3DMetal)
    @Published var backend = "auto"
    @Published var msync = true
    @Published var hud = false
    @Published var dxr = false
    @Published var dxvkAsync = false
    @Published var retina = false
    @Published var fpsCap = 0
    @Published var singleGamepad = true
    @Published var advertiseAVX = true
    @Published var largeAddress = true
    @Published var hideWine = false
    @Published var noIME = false
    @Published var screenShare = false
    @Published var virtualDesktop = "off"
    @Published var externalDisplayName: String? = nil
    @Published var defaultLocale = "default"
    @Published var cmdIsCtrl = true
    @Published var optIsAlt = true
    @Published var customEnv = ""
    @Published var idleSleepMinutes: Int = {
        UserDefaults.standard.object(forKey: "idleSleepMinutes") == nil ? 10 : UserDefaults.standard.integer(forKey: "idleSleepMinutes")
    }() {
        didSet { UserDefaults.standard.set(idleSleepMinutes, forKey: "idleSleepMinutes") }
    }

    static let managedKeys: Set<String> = ["WINPC_GRAPHICS", "CX_GRAPHICS_BACKEND", "WINEMSYNC", "MTL_HUD_ENABLED", "D3DM_SUPPORT_DXR", "DXVK_ASYNC", "WINPC_METALFX", "WINPC_FPS_CAP", "ROSETTA_ADVERTISE_AVX", "WINE_LARGE_ADDRESS_AWARE", "WINPC_HIDE_WINE", "WINPC_NO_IME", "WINPC_SCREEN_SHARE", "LC_ALL", "LANG"]
    var snaps: Snapshots { Snapshots() }

    private var lastActiveAt = Date()
    private var idleSleeping = false
    private var pollTick = 0
    private let steamWatcher = Locked(SteamLogWatcher())

    init() {
        reload()
        maintainAndWarm()
        checkForUpdates()
        // Adaptive polling: 10 s while Liquor is focused, 30 s while playing a game in the foreground (3x fewer wakeups)
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            Task { @MainActor in
                guard self.busy == nil else { return }
                if NSApp.isActive || self.pollTick % 3 == 0 { self.refreshRunning() }
                self.pollTick += 1
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in if self.busy == nil { self.refreshDisplayInfo(); self.scanApps(); self.refreshRunning() } }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
            let pfx = bottle
            // Only stop an idle warm server; never kill active Windows games/apps when Liquor.app closes
            if Procs.running(pfx).isEmpty && !Procs.pidsInBottle(pfx).isEmpty {
                _ = sh(wineserverExe, ["-k"], env: ["WINEPREFIX": pfx], timeout: 3)
            }
        }
    }

    private var maintained = Set<String>()
    private var iconsLoading = false
    /// Once per computer per app run, off the main thread: old-engine cleanup if needed, then start the
    /// computer's services so the first program opens in ~0.4 s instead of ~1.5 s (measured).
    func maintainAndWarm() {
        let pc = pcName, prefix = bottle
        guard maintained.insert(pc).inserted, busy == nil else { return }
        guard legacyPending(prefix: prefix) || isolationPending(prefix: prefix)
              || fontsPending(prefix: prefix) || metalFXPending(prefix: prefix)
              || gamepadPending(prefix: prefix) else {
            DispatchQueue.global().async { warmComputer(prefix: prefix) }
            return
        }
        job(L("PC Maintenance", "컴퓨터 정리")) {
            try Self.maintain(prefix: prefix) { m in DispatchQueue.main.async { self.say(m) } }
            warmComputer(prefix: prefix)
        }
    }

    func checkForUpdates() {
        guard !isTestMode else { return }
        DispatchQueue.global(qos: .utility).async {
            let upd = EngineManager.checkLatestAppRelease()
            DispatchQueue.main.async {
                self.availableAppUpdate = upd
            }
        }
    }

    func installAppUpdate(_ update: AppUpdate) {
        guard EngineManager.canSelfUpdate(), update.zipURL != nil else {
            if let url = URL(string: update.releaseURL) { NSWorkspace.shared.open(url) }
            return
        }
        job(L("Update Liquor to v\(update.latestVersion)", "Liquor v\(update.latestVersion) 업데이트")) {
            let staged = try EngineManager.downloadAndStageAppUpdate(update) { msg in
                DispatchQueue.main.async {
                    if self.busy != nil { self.busy = msg }
                    self.say(msg)
                }
            }
            try EngineManager.launchSwapAndRestart(stagedApp: staged)
            DispatchQueue.main.async {
                self.say(L("Restarting into Liquor v\(update.latestVersion)...", "Liquor v\(update.latestVersion)(으)로 재시작합니다..."))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
            }
        }
    }

    func say(_ s: String) { if isTestMode { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }; log.append(s); if log.count > 400 { log.removeFirst(log.count - 400) } }

    func reload() {
        engineReady = EngineManager.isEngineInstalled()
        d3dmetalReady = EngineManager.isD3DMetalInstalled()
        engineUpdateAvailable = EngineManager.isEngineUpdateAvailable()
        isolated = !isolationPending(prefix: bottle)
        pcs = pcNames()
        current = pcName
        prepareEngine()
        try? FileManager.default.createDirectory(atPath: snapDir, withIntermediateDirectories: true)
        let env = Conf.envVars()
        backend = env["WINPC_GRAPHICS"] ?? env["CX_GRAPHICS_BACKEND"] ?? "auto"
        msync = env["WINEMSYNC"] == "1"
        hud = env["MTL_HUD_ENABLED"] == "1"
        dxr = env["D3DM_SUPPORT_DXR"] == "1"
        dxvkAsync = env["DXVK_ASYNC"] == "1"
        let cap = Int(env["WINPC_FPS_CAP"] ?? "0") ?? 0
        fpsCap = [0, 30, 60, 90, 120].contains(cap) ? cap : 0
        advertiseAVX = env["ROSETTA_ADVERTISE_AVX"] != "0"
        largeAddress = env["WINE_LARGE_ADDRESS_AWARE"] != "0"
        hideWine = env["WINPC_HIDE_WINE"] == "1"
        noIME = env["WINPC_NO_IME"] == "1"
        screenShare = env["WINPC_SCREEN_SHARE"] == "1"
        let loc = env["LC_ALL"] ?? "default"
        defaultLocale = ["default", "ja_JP.UTF-8", "ko_KR.UTF-8", "en_US.UTF-8"].contains(loc) ? loc : "default"
        customEnv = env.filter { !Self.managedKeys.contains($0.key) }.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }.joined(separator: "\n")
        let reg = (try? String(contentsOfFile: "\(bottle)/user.reg", encoding: .utf8)) ?? ""
        let sysReg = (try? String(contentsOfFile: "\(bottle)/system.reg", encoding: .utf8)) ?? ""
        let mac = "Software\\Wine\\Mac Driver"
        retina = regValue(reg, key: mac, name: "RetinaMode") == "y"
        cmdIsCtrl = regValue(reg, key: mac, name: "LeftCommandIsCtrl") != "n"
        optIsAlt = regValue(reg, key: mac, name: "LeftOptionIsAlt") != "n"
        virtualDesktop = readVirtualDesktop(in: reg)
        singleGamepad = hidrawDisabled(in: sysReg)
        refreshDisplayInfo()
        profiles = loadProfiles()
        installed = detectInstalledVerbs(prefix: bottle)
        snapshots = snaps.list()
        freeGB = freeDiskGB()
        scanApps()
        refreshRunning()
        refreshStorage()
    }

    func refreshDisplayInfo() {
        var found: String? = nil
        for s in NSScreen.screens {
            if let num = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                let id = CGDirectDisplayID(num.uint32Value)
                if CGDisplayIsBuiltin(id) == 0 {
                    found = s.localizedName
                    break
                }
            }
        }
        externalDisplayName = found
    }

    func scanApps() {
        let fm = FileManager.default
        let roots = ["drive_c/ProgramData/Microsoft/Windows/Start Menu/Programs",
                     "drive_c/users/User/AppData/Roaming/Microsoft/Windows/Start Menu/Programs",
                     "drive_c/users/User/Desktop", "drive_c/users/Public/Desktop",
                     // until migrateUserName() runs (computer still on), the old profile holds the shortcuts
                     "drive_c/users/crossover/AppData/Roaming/Microsoft/Windows/Start Menu/Programs",
                     "drive_c/users/crossover/Desktop"].map { "\(bottle)/\($0)" }
        var seen = Set<String>(), items: [AppItem] = []
        let skip = ["uninstall", "제거", "readme", "help", "manual", "website", "웹사이트"]
        for r in roots {
            guard let en = fm.enumerator(atPath: r) else { continue }
            // shortcuts (.lnk, app .url like Steam games) everywhere; direct .exe on Desktop too
            for case let f as String in en {
                let low = f.lowercased()
                let full = "\(r)/\(f)"
                let isLnk = low.hasSuffix(".lnk")
                let isDesktopExe = r.hasSuffix("Desktop") && low.hasSuffix(".exe")
                let isAppURL = low.hasSuffix(".url") && parseURLShortcut(full).map(isAppURLShortcut) == true
                guard isLnk || isDesktopExe || isAppURL else { continue }
                let name = ((f as NSString).lastPathComponent as NSString).deletingPathExtension
                if skip.contains(where: { name.lowercased().contains($0) }) || !seen.insert(name.lowercased()).inserted { continue }
                items.append(AppItem(id: full, name: name, path: full, pinned: false))
            }
        }
        for p in pins() where fm.fileExists(atPath: p) {
            items.append(AppItem(id: p, name: ((p as NSString).lastPathComponent as NSString).deletingPathExtension, path: p, pinned: true))
        }
        apps = items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if let sel = selectedAppPath, !apps.contains(where: { $0.path == sel }) { selectedAppPath = nil }
        loadIcons()
        refreshPreflights()
        DispatchQueue.global().async { writeCompatRules() }
    }

    /// Runs static PE32/PE32+ import and compatibility preflight for all listed apps off the main thread.
    func refreshPreflights() {
        let items = apps
        let prefix = bottle, pc = pcName
        let curBackend = backend, hasD3DM = d3dmetalReady, curLocale = defaultLocale
        let curHide = hideWine, curNoIME = noIME, profs = profiles
        DispatchQueue.global(qos: .utility).async {
            var out: [String: AppPreflight] = [:]
            for item in items {
                let exe = PC.exeName(item.path)
                let prof = exe.flatMap { profs[$0] }
                out[item.path] = PEInspector.preflight(
                    for: item.path, prefix: prefix, pcBackend: curBackend,
                    d3dmetalReady: hasD3DM, pcDefaultLocale: curLocale,
                    pcHideWine: curHide, pcNoIME: curNoIME, profile: prof
                )
            }
            DispatchQueue.main.async {
                guard pcName == pc else { return }
                self.preflights = out
            }
        }
    }

    /// Inspects any executable or shortcut on disk before launching it.
    func inspectExternalExe(_ path: String) {
        let prefix = bottle, curBackend = backend, hasD3DM = d3dmetalReady
        let curLocale = defaultLocale, curHide = hideWine, curNoIME = noIME, profs = profiles
        DispatchQueue.global(qos: .userInitiated).async {
            let exe = PC.exeName(path)
            let prof = exe.flatMap { profs[$0] }
            let pf = PEInspector.preflight(
                for: path, prefix: prefix, pcBackend: curBackend,
                d3dmetalReady: hasD3DM, pcDefaultLocale: curLocale,
                pcHideWine: curHide, pcNoIME: curNoIME, profile: prof
            )
            DispatchQueue.main.async { self.adhocPreflight = pf }
        }
    }

    /// Windows icons of the listed programs, read by iconx.exe inside this computer, cached as PNG.
    func loadIcons() {
        let paths = apps.map(\.path), dir = "\(support)/icons", prefix = bottle, pc = pcName
        let cache: @Sendable (String) -> String = { p in
            "\(dir)/" + Insecure.MD5.hash(data: Data((pc + p).utf8)).map { String(format: "%02x", $0) }.joined() + ".png"
        }
        var have: [String: NSImage] = [:]
        for p in paths {
            if let i = NSImage(contentsOfFile: cache(p)) { have[p] = i; continue }
            // .url shortcuts (e.g. Steam games) point directly to a .ico file on C: — load natively without Wine
            if p.lowercased().hasSuffix(".url"),
               let iconWin = parseURLShortcut(p)?.iconFile,
               let iconMac = macPath(fromWinPath: iconWin, prefix: prefix),
               let img = NSImage(contentsOfFile: iconMac) {
                have[p] = img
            }
        }
        icons = have
        let missing = paths.filter { have[$0] == nil }
        // not while old-engine cleanup is due: iconx would keep the computer "on" and the cleanup would skip
        guard !missing.isEmpty, busy == nil, !iconsLoading, !legacyPending(prefix: prefix) else { return }
        iconsLoading = true
        let tmpName = "liquor-icons-\(UUID().uuidString.prefix(8))"
        DispatchQueue.global().async {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            let tmp = "\(prefix)/drive_c/windows/temp/\(tmpName)"
            try? FileManager.default.removeItem(atPath: tmp)
            try? FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)
            let win = missing.map { p -> String in
                if p.lowercased().hasSuffix(".url"), let iconWin = parseURLShortcut(p)?.iconFile { return iconWin }
                return winPath(p, prefix: prefix) ?? ""
            }   // C: or D: (the computer sees nothing else)
            try? FileManager.default.copyItem(atPath: iconxExe, toPath: "\(tmp)/iconx.exe")   // APFS clone
            // icon reading needs no 3D: the engine's own wined3d skips D3DMetal start-up
            sh(wineExe, ["C:\\windows\\temp\\\(tmpName)\\iconx.exe", "C:\\windows\\temp\\\(tmpName)"] + win, env: ["WINEPREFIX": prefix, "WINPC_GRAPHICS": "wined3d"], timeout: 120)
            for (i, p) in missing.enumerated() {
                guard let d = FileManager.default.contents(atPath: "\(tmp)/\(i).rgba"), d.count > 8 else { continue }
                let w = Int(d.withUnsafeBytes { $0.load(fromByteOffset: 0, as: Int32.self) })
                let h = Int(d.withUnsafeBytes { $0.load(fromByteOffset: 4, as: Int32.self) })
                guard w > 0, h > 0, d.count >= 8 + w * h * 4,
                      let prov = CGDataProvider(data: d.subdata(in: 8..<(8 + w * h * 4)) as CFData),
                      let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                                        space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.first.rawValue),
                                        provider: prov, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
                      let png = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:]) else { continue }
                try? png.write(to: URL(fileURLWithPath: cache(p)))
            }
            try? FileManager.default.removeItem(atPath: tmp)
            DispatchQueue.main.async {
                self.iconsLoading = false
                guard pcName == pc else { return }
                for p in missing { if let i = NSImage(contentsOfFile: cache(p)) { self.icons[p] = i } }
            }
        }
    }

    func refreshRunning() {
        let prefix = bottle, pc = pcName
        DispatchQueue.global().async {
            let u = Procs.usage(prefix)
            let steamRunning = u.running.contains { $0.lowercased() == "steam.exe" }
            let steamLogPath = SteamLogWatcher.findLogPath(in: logDir)
            let steamHit = steamLogPath.flatMap { path in
                self.steamWatcher.with { $0.poll(logPath: path, steamRunning: steamRunning) }
            }
            DispatchQueue.main.async {
                guard pcName == pc else { return }
                self.usage = u
                self.running = u.running
                if let hit = steamHit, let path = steamLogPath {
                    self.say("✗ \(hit.diagnosis.summary)")
                    if let d = hit.diagnosis.detail { self.say("   안내: \(d)") }
                    self.retry = (path, hit.diagnosis)
                }
                if !u.running.isEmpty || self.busy != nil {
                    self.lastActiveAt = Date()
                    return
                }
                let mins = self.idleSleepMinutes
                guard mins > 0, u.processCount > 0, !self.idleSleeping,
                      Date().timeIntervalSince(self.lastActiveAt) >= Double(mins * 60) else { return }
                self.idleSleeping = true
                let ram = Resources.formatRAM(u.totalRAMMB)
                DispatchQueue.global().async {
                    let stillIdle = Procs.running(prefix).isEmpty
                    let stopped = stillIdle ? stopBottle(prefix: prefix) : false
                    DispatchQueue.main.async {
                        self.idleSleeping = false
                        if stopped {
                            self.say(L("Idle \(mins) min elapsed: engine put to sleep (\(ram) reclaimed)", "유휴 \(mins)분 경과: 백그라운드 엔진 절전 완료 (메모리 \(ram) 회수)"))
                            self.usage = .empty
                            self.running = []
                        }
                    }
                }
            }
        }
    }

    func sleepNow() {
        guard busy == nil else { return }
        guard running.isEmpty else { say(L("✗ Cannot sleep while programs are running.", "✗ 실행 중인 프로그램이 있어 절전할 수 없습니다.")); return }
        let prefix = bottle, ram = Resources.formatRAM(usage.totalRAMMB)
        job(L("Sleep Idle Engine", "대기 엔진 절전")) {
            guard Procs.running(prefix).isEmpty else { throw LiquorError(L("Programs are currently running.", "실행 중인 프로그램이 있습니다.")) }
            if !stopBottle(prefix: prefix) { throw LiquorError(L("Engine shutdown timed out.", "엔진 종료 시간 초과")) }
            DispatchQueue.main.async { self.say(L("Background engine stopped (\(ram) reclaimed)", "백그라운드 엔진 절전 완료 (메모리 \(ram) 회수)")) }
        }
    }

    func refreshStorage() {
        guard !storageLoading else { return }
        storageLoading = true
        let prefix = bottle, sd = snapDir, pc = pcName
        DispatchQueue.global().async {
            let rep = Resources.measure(prefix: prefix, snapDir: sd)
            DispatchQueue.main.async {
                self.storageLoading = false
                guard pcName == pc else { return }
                self.storage = rep
                self.freeGB = rep.freeGB
            }
        }
    }

    func clearCaches() {
        guard running.isEmpty else { say(L("✗ Close running programs before clearing caches.", "✗ 실행 중인 프로그램을 종료한 뒤 캐시를 비우십시오.")); return }
        let prefix = bottle
        job(L("Clear Shader & Video Caches", "셰이더·영상 캐시 비우기")) {
            guard Procs.running(prefix).isEmpty else { throw LiquorError(L("Programs are currently running.", "실행 중인 프로그램이 있습니다.")) }
            _ = stopBottle(prefix: prefix)
            let freed = Resources.clearCache(prefix: prefix)
            DispatchQueue.main.async { self.say(L("Cleared \(Resources.formatBytes(freed)) of caches (rebuilt automatically on next launch)", "캐시 \(Resources.formatBytes(freed)) 정리 완료 (다음 실행 시 자동 재생성)")) }
        }
    }

    func clearTempFiles() {
        guard running.isEmpty else { say(L("✗ Close running programs before clearing temp files.", "✗ 실행 중인 프로그램을 종료한 뒤 임시 파일을 비우십시오.")); return }
        let prefix = bottle
        job(L("Clear Temporary Installer Files", "임시 설치 파일 비우기")) {
            guard Procs.running(prefix).isEmpty else { throw LiquorError(L("Programs are currently running.", "실행 중인 프로그램이 있습니다.")) }
            let freed = Resources.clearTemp(prefix: prefix)
            DispatchQueue.main.async { self.say(L("Cleared \(Resources.formatBytes(freed)) of temp files", "임시 파일 \(Resources.formatBytes(freed)) 정리 완료")) }
        }
    }

    func clearRunLogs() {
        job(L("Clear Run Logs", "실행 기록 비우기")) {
            let freed = Resources.clearLogs()
            self.steamWatcher.with { $0.reset() }
            DispatchQueue.main.async { self.say(L("Cleared \(Resources.formatBytes(freed)) of logs", "실행 기록 \(Resources.formatBytes(freed)) 정리 완료")) }
        }
    }

    // MARK: actions

    func launch(_ path: String) {
        guard busy == nil else { say(L("⏳ Busy (\(busy!)); launch deferred.", "⏳ \(busy!) 진행 중이므로 실행을 보류했습니다.")); return }
        guard EngineManager.isEngineInstalled() else { say(L("✗ Liquor Engine is not installed.", "✗ Liquor 엔진이 설치되지 않았습니다.")); return }
        let ext = (path as NSString).pathExtension.lowercased()
        guard runnableExt.contains(ext) else { say(L("✗ Unsupported file type: \((path as NSString).lastPathComponent)", "✗ 지원하지 않는 파일 형식입니다: \((path as NSString).lastPathComponent)")); return }
        let name = (path as NSString).lastPathComponent
        // the computer only sees Downloads: a file elsewhere on the Mac is copied in (APFS clone, instant)
        // unpacked game folders have sibling DLLs/archives, so offer 1-click APFS folder clone into C:\Games
        if !reachable(path) {
            if ext == "exe" && Diagnose.hasSiblingGameAssets(path) {
                let dir = (path as NSString).deletingLastPathComponent
                if isSafeGameFolder(dir) {
                    pendingFolderImport = path
                } else {
                    say(L("✗ Game data/DLLs sit next to this executable. Move them into a dedicated folder under ~/Downloads or C: drive before launching.",
                          "✗ 실행 파일 옆에 게임 데이터/DLL이 있습니다. 전용 폴더로 묶어 다운로드(~/Downloads) 또는 C 드라이브로 옮긴 뒤 실행하십시오."))
                }
                return
            }
            let dir = "\(bottle)/drive_c/설치 파일", dest = "\(dir)/\(name)"
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(atPath: dest)
            do { try FileManager.default.copyItem(atPath: path, toPath: dest) }
            catch { say(L("✗ Failed to copy into C: drive: \(error.localizedDescription)", "✗ C 드라이브 복사 실패: \(error.localizedDescription)")); return }
            say(L("Outside ~/Downloads — copied to C:\\설치 파일 before launching.", "다운로드 폴더 외부 파일이므로 C:\\설치 파일로 복사 후 실행합니다."))
            return launch(dest)
        }
        let log = "\(logDir)/\((name as NSString).deletingPathExtension).log"
        // run from the program's own folder: many games load files by relative path
        let cwd = (ext == "lnk" || ext == "url") ? nil : (path as NSString).deletingLastPathComponent
        let urlTarget = ext == "url" ? parseURLShortcut(path)?.url : nil
        if ext == "url" && urlTarget == nil { say(L("✗ Could not read shortcut URL: \(name)", "✗ 바로가기 URL을 읽을 수 없습니다: \(name)")); return }
        // exe via start /wait: the program then runs from a WinPC-icon bundle link (engine), exit code still comes back
        let prefix = bottle
        let exe = Self.exeName(path)
        let prof = exe.flatMap { loadProfiles()[$0] }
        let usedGraphics = graphicsUsed(path)
        var extraEnv: [String: String] = [:]
        var autoJP = false
        if let loc = prof?.locale, !loc.isEmpty {
            extraEnv["LC_ALL"] = loc
            extraEnv["LANG"] = loc
        } else if ext == "exe", (defaultLocale == "default" || defaultLocale == "ko_KR.UTF-8"),
                  Diagnose.shouldAutoJapaneseLocale(path) {
            extraEnv["LC_ALL"] = "ja_JP.UTF-8"
            extraEnv["LANG"] = "ja_JP.UTF-8"
            autoJP = true
        }
        if prof?.hideWine == true { extraEnv["WINPC_HIDE_WINE"] = "1" }
        if prof?.noIME == true { extraEnv["WINPC_NO_IME"] = "1" }
        if prof?.screenShare == true { extraEnv["WINPC_SCREEN_SHARE"] = "1" }
        let effectiveLocale = extraEnv["LC_ALL"] ?? Conf.envVars(file: confPath(prefix: prefix))["LC_ALL"]
        let locNote = extraEnv["LC_ALL"].map { autoJP ? L(" [Auto JP Locale: \($0)]", " [자동 일본어 로케일: \($0)]") : L(" [Locale: \($0)]", " [로케일: \($0)]") } ?? ""
        lastActiveAt = Date()
        say(L("Launch: \(name)\(locNote) (log: \(log))", "실행: \(name)\(locNote) (기록: \(log))"))
        // rules scan (Steam library + PE reads) and process start stay off the main thread
        DispatchQueue.global().async {
        let wp = winPath(path, prefix: prefix)
        let args: [String]
        switch ext {
        case "exe": args = ["start", "/wait", "/unix", path]
        case "msi": args = wp.map { ["msiexec", "/i", $0] } ?? ["start", "/unix", path]
        case "bat", "cmd": args = wp.map { ["cmd", "/c", $0] } ?? ["start", "/unix", path]
        case "url": args = ["start", urlTarget!]
        default: args = ["start", "/unix", path]
        }
        writeCompatRules(prefix: prefix)   // the user's per-program choices; the engine decides the rest
        warmServer(prefix: prefix)   // persistent server from the first program on; power off still stops it
        let started = Date()
        do {
            try spawn(wineExe, args, cwd: cwd, log: log, prefix: prefix, extraEnv: extraEnv) { code in
                // a program that dies within 15 s with an error is worth explaining
                guard code != 0, Date().timeIntervalSince(started) < 15 else {
                    DispatchQueue.main.async { self.refreshRunning() }; return
                }
                let fullLog = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
                let tail = Self.logTail(log)
                let diag = Diagnose.analyze(
                    logText: fullLog, path: path, currentLocale: effectiveLocale,
                    currentGraphics: usedGraphics, nextGraphics: Self.nextGraphics(after: usedGraphics)
                )
                DispatchQueue.main.async {
                    self.say(L("✗ \(name) exited early (exit \(code)) — \(diag.summary)", "✗ \(name) 비정상 종료 (종료 코드 \(code)) — \(diag.summary)"))
                    if let d = diag.detail { self.say(L("   Detail: \(d)", "   안내: \(d)")) }
                    tail.forEach { self.say("   \($0)") }
                    if Self.exeName(path) != nil || diag.action != .infoOnly { self.retry = (path, diag) }
                    self.refreshRunning()
                }
            }
        } catch { DispatchQueue.main.async { self.say(L("✗ Launch failed: \(name) — \(error.localizedDescription)", "✗ 실행 실패: \(name) — \(error.localizedDescription)")) } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.refreshRunning() }
    }

    /// Translator the engine picks for a program right now (rules file line, else this computer's default).
    func graphicsUsed(_ path: String) -> String {
        let name = Self.exeName(path) ?? ""
        let rules = (try? String(contentsOfFile: "\(bottle)/winpc-compat.txt", encoding: .utf8)) ?? ""
        for l in rules.components(separatedBy: "\n") where l.hasPrefix(name + "\tgraphics=") {
            return String(l.dropFirst(name.count + 10))
        }
        return backend == "auto" ? "d3dmetal" : backend
    }
    nonisolated static func nextGraphics(after g: String) -> String {
        let order = ["d3dmetal", "dxmt", "dxvk", "wined3d"]
        return order[((order.firstIndex(of: g) ?? 0) + 1) % order.count]
    }
    /// Applies a 1-click recovery action suggested by Diagnose.
    func applyFix(_ path: String, _ action: FixAction) {
        retry = nil
        switch action {
        case .installVerbs(let verbs, _):
            installVerbs(verbs)
        case .setLocale(let loc, _):
            setLocale(path, loc)
            launch(path)
        case .setArgs(let args, _):
            setArgs(path, args)
            launch(path)
        case .setGraphics(let g, _):
            setGraphics(path, g)
            launch(path)
        case .setHideWine(let hide, _):
            setHideWine(path, hide)
            launch(path)
        case .infoOnly:
            break
        }
    }
    /// Program name the engine sees: the exe itself, or the target of a Windows shortcut.
    nonisolated static func exeName(_ path: String) -> String? {
        let n = (path as NSString).lastPathComponent.lowercased()
        if n.hasSuffix(".exe") { return ruleName(path) }
        if n.hasSuffix(".url") { return parseURLShortcut(path).flatMap { steamURLMainExe($0.url) } }
        // ponytail: .lnk target = last "*.exe" text run (UTF-16LE first: Korean names live only there, then ASCII);
        // full IShellLink parse if this misses
        guard n.hasSuffix(".lnk"), let d = FileManager.default.contents(atPath: path) else { return nil }
        var runs: [String] = []
        for start in 0...1 {   // UTF-16LE text may sit at odd or even offsets
            var units: [UInt16] = []
            var i = start
            while i + 1 < d.count { units.append(UInt16(d[i]) | UInt16(d[i + 1]) << 8); i += 2 }
            runs += String(decoding: units.map { $0 >= 0x20 && !(0xD800..<0xE000).contains($0) ? $0 : 0x0a }, as: UTF16.self)
                .components(separatedBy: "\n")
        }
        runs += String(decoding: d.map { $0 >= 0x20 && $0 < 0x7f ? $0 : 0x0a }, as: UTF8.self).components(separatedBy: "\n")
        guard let t = runs.last(where: { $0.lowercased().hasSuffix(".exe") && $0.count > 4 }) else { return nil }
        return ruleName(t.replacingOccurrences(of: "\\", with: "/"))
    }
    @discardableResult
    private func updateProfile(_ path: String, mutate: (inout [String: Any]) -> Void) -> String? {
        guard let name = Self.exeName(path) else { say(L("✗ Could not resolve target executable for this shortcut.", "✗ 바로가기의 대상 실행 파일을 찾을 수 없습니다.")); return nil }
        var all = (try? JSONSerialization.jsonObject(with: FileManager.default.contents(atPath: profilesFile) ?? Data())) as? [String: Any] ?? [:]
        var p = all[name] as? [String: Any] ?? [:]
        mutate(&p)
        all[name] = p.isEmpty ? nil : p
        try? FileManager.default.createDirectory(atPath: support, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: URL(fileURLWithPath: profilesFile))
        }
        profiles = loadProfiles()
        refreshPreflights()
        DispatchQueue.global().async { writeCompatRules() }
        return name
    }
    /// Saves (or clears with nil) the translator for one program in profiles.json; used at its next start.
    func setGraphics(_ path: String, _ g: String?) {
        guard let name = updateProfile(path, mutate: { $0["graphics"] = g }) else { return }
        say(L("\(name): graphics backend set to \(g ?? "auto") (takes effect on next launch)", "\(name): 그래픽 엔진 \(g ?? "자동") 지정 (다음 실행부터 적용)"))
    }
    /// Saves (or clears with nil) the locale (e.g. ja_JP.UTF-8 for Shift-JIS games) for one program.
    func setLocale(_ path: String, _ locale: String?) {
        guard let name = updateProfile(path, mutate: { $0["locale"] = locale }) else { return }
        say(L("\(name): locale set to \(locale ?? "default") (takes effect on next launch)", "\(name): 로케일 \(locale ?? "기본") 지정 (다음 실행부터 적용)"))
    }
    /// APFS-clones an unpacked game folder into C:\Games\<folder> and launches the exe inside it.
    func importFolderAndLaunch(_ exePath: String) {
        pendingFolderImport = nil
        let srcDir = (exePath as NSString).deletingLastPathComponent
        let folderName = (srcDir as NSString).lastPathComponent
        let exeName = (exePath as NSString).lastPathComponent
        guard isSafeGameFolder(srcDir) else { say(L("✗ Cannot import a system or root directory.", "✗ 시스템·루트 폴더는 통째로 가져올 수 없습니다.")); return }
        let gamesRoot = "\(bottle)/drive_c/Games"
        var destDir = "\(gamesRoot)/\(folderName)"
        var n = 2
        while FileManager.default.fileExists(atPath: destDir) {
            destDir = "\(gamesRoot)/\(folderName)-\(n)"
            n += 1
        }
        let finalDest = destDir
        let targetExe = "\(finalDest)/\(exeName)"
        job(L("Import Folder: \(folderName)", "폴더 가져오기: \(folderName)")) {
            try FileManager.default.createDirectory(atPath: gamesRoot, withIntermediateDirectories: true)
            try FileManager.default.copyItem(atPath: srcDir, toPath: finalDest)   // APFS CoW clone: instant, ~0 extra bytes
        } then: {
            self.pin(targetExe)
            self.launch(targetExe)
        }
    }

    /// Saves (or clears with nil) extra launch arguments (e.g. --no-sandbox) for one program.
    func setArgs(_ path: String, _ args: String?) {
        guard let name = updateProfile(path, mutate: { $0["args"] = args }) else { return }
        say(L("\(name): launch args set to \(args ?? "none") (takes effect on next launch)", "\(name): 실행 옵션 \(args ?? "없음") 지정 (다음 실행부터 적용)"))
    }
    /// Toggles per-program Wine export hiding (WINPC_HIDE_WINE=1) in profiles.json.
    func setHideWine(_ path: String, _ hide: Bool) {
        guard let name = updateProfile(path, mutate: { $0["hideWine"] = hide ? true : nil }) else { return }
        say(L("\(name): Hide Wine \(hide ? "enabled" : "disabled") (takes effect on next launch)", "\(name): Wine 환경 숨김 \(hide ? "켬" : "끔") (다음 실행부터 적용)"))
    }
    /// Toggles per-program game keyboard mode (WINPC_NO_IME=1: WASD/keys work in Korean input source).
    func setNoIME(_ path: String, _ disable: Bool) {
        guard let name = updateProfile(path, mutate: { $0["noIME"] = disable ? true : nil }) else { return }
        say(L("\(name): Game Keyboard Mode \(disable ? "enabled" : "disabled") (takes effect on next launch)", "\(name): 게임 키보드 모드 \(disable ? "켬" : "끔") (다음 실행부터 적용)"))
    }
    /// Toggles per-program Screen Sharing & AirPlay mode (WINPC_SCREEN_SHARE=1).
    func setScreenShare(_ path: String, _ enable: Bool) {
        guard let name = updateProfile(path, mutate: { $0["screenShare"] = enable ? true : nil }) else { return }
        say(L("\(name): Screens/AirPlay Mode \(enable ? "enabled" : "disabled") (takes effect on next launch)", "\(name): 화면 공유·AirPlay 모드 \(enable ? "켬" : "끔") (다음 실행부터 적용)"))
    }
    /// Clears all per-program overrides (graphics, locale, args) for one program back to automatic defaults.
    func clearProfile(_ path: String) {
        guard let name = updateProfile(path, mutate: { $0.removeAll() }) else { return }
        say(L("\(name): per-app overrides cleared", "\(name): 개별 설정 초기화 완료"))
    }

    /// Last meaningful lines of a run log (drops MoltenVK/Vulkan chatter).
    nonisolated static func logTail(_ path: String, _ n: Int = 4) -> [String] {
        let s = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        return Array(s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.contains("mvk-") && !$0.hasPrefix("VK_") && !$0.contains("GPU Family") }.suffix(n))
    }

    func pins() -> [String] {
        (try? JSONDecoder().decode([String].self, from: Data(contentsOf: URL(fileURLWithPath: pinsFile)))) ?? []
    }

    func setPins(_ p: [String]) {
        try? FileManager.default.createDirectory(atPath: support, withIntermediateDirectories: true)
        try? JSONEncoder().encode(p).write(to: URL(fileURLWithPath: pinsFile))
        scanApps()
    }

    func pin(_ path: String) {
        guard runnableExt.contains((path as NSString).pathExtension.lowercased()) else { say(L("✗ Unsupported file type for pinning.", "✗ 고정할 수 없는 파일 형식입니다.")); return }
        guard reachable(path) else { say(L("✗ Only programs inside ~/Downloads or C: drive can be pinned.", "✗ 다운로드 폴더(~/Downloads) 또는 C 드라이브 내부의 프로그램만 고정할 수 있습니다.")); return }
        var p = pins(); if !p.contains(path) { p.append(path) }; setPins(p) }
    func unpin(_ path: String) { setPins(pins().filter { $0 != path }) }

    /// One job at a time; a thrown error is shown, never reported as done.
    func job(_ title: String, _ work: @escaping @Sendable () throws -> Void, then: (@MainActor () -> Void)? = nil) {
        guard busy == nil else { say(L("⏳ Busy (\(busy!)); skipped '\(title)'.", "⏳ \(busy!) 진행 중이므로 '\(title)' 작업을 건너뛰었습니다.")); return }
        busy = title
        say("▶ \(title)")
        DispatchQueue.global().async {
            var err: Error?
            do { try work() } catch { err = error }
            DispatchQueue.main.async {
                self.busy = nil
                if let err { self.say(L("✗ \(title) failed: \(err)", "✗ \(title) 실패: \(err)")) }
                else { self.say(L("✓ \(title) complete", "✓ \(title) 완료")) }
                if err == nil, let then { then() } else { self.reload() }
            }
        }
    }

    func shutdown() {
        let prefix = bottle
        job(L("Shut Down \(pcName)", "\(pcName) 종료")) {
            if !stopBottle(prefix: prefix) { throw LiquorError(L("Shutdown timed out.", "종료 시간 초과")) }
            try Self.maintain(prefix: prefix) { m in DispatchQueue.main.async { self.say(m) } }   // off now: good moment
        }
    }

    /// Work that needs the computer off: old-engine leftovers, Downloads-only sharing, CJK fonts, MetalFX sync.
    nonisolated static func maintain(prefix: String, say: @escaping @Sendable (String) -> Void) throws {
        if try migrateUserName(prefix: prefix) { say(L("Migrated Windows profile to User (pre-migration snapshot saved).", "Windows 사용자 계정을 User로 마이그레이션했습니다 (변경 전 스냅샷 저장됨).")) }
        let cleaned = cleanLegacy(prefix: prefix)
        if !cleaned.isEmpty { say(L("Cleaned legacy items: \(cleaned.joined(separator: ", ")) (moved to Trash)", "정리 완료: \(cleaned.joined(separator: ", ")) (기존 파일은 휴지통으로 이동)")) }
        if isolationPending(prefix: prefix) {
            if Procs.pidsInBottle(prefix).isEmpty {
                applyIsolation(prefix: prefix)
                say(L("Applied Downloads-only isolation (C:\\users\\User\\Downloads, D:)", "공유 폴더 격리 적용: 다운로드 폴더만 연결 (C:\\users\\User\\Downloads, D:)"))
            } else {
                say(L("Folder isolation will apply after shutting down the PC.", "공유 폴더 격리는 Windows PC 종료 후 적용됩니다."))
            }
        }
        if fontsPending(prefix: prefix), Procs.pidsInBottle(prefix).isEmpty {
            try importReg(cjkFontsReg, prefix: prefix)
            say(L("Applied CJK font replacements (Hiragino & AppleMyungjo)", "한국어·일본어 글꼴 매핑(Hiragino·AppleMyungjo) 적용 완료"))
        }
        if metalFXPending(prefix: prefix), Procs.pidsInBottle(prefix).isEmpty {
            let cf = confPath(prefix: prefix)
            var vars = Conf.envVars(file: cf)
            vars["WINPC_METALFX"] = "1"
            try Conf.setEnvVars(vars, file: cf)
            say(L("Enabled MetalFX upscaling for Retina mode", "고해상도 모드에 MetalFX 자동 업스케일링 적용 완료"))
        }
        if gamepadPending(prefix: prefix), Procs.pidsInBottle(prefix).isEmpty {
            try importReg(winebusReg(disableHidraw: true), prefix: prefix)
            say(L("Enabled SDL2-only single gamepad input", "게임패드 중복 입력 방지(SDL2 단독) 적용 완료"))
        }
    }

    // MARK: computers (one bottle each)

    /// Switch while nothing runs in the background, so a job never acts on the wrong computer.
    func switchPC(_ name: String) {
        guard name != pcName else { return }
        guard busy == nil else { say(L("⏳ Busy (\(busy!)); cannot switch PC.", "⏳ \(busy!) 진행 중이므로 컴퓨터를 전환하지 않았습니다.")); current = pcName; return }
        // the computer we leave keeps running programs, but an idle warm server would stay on forever
        let old = bottle, idle = running.isEmpty
        if idle { DispatchQueue.global().async { if Procs.running(old).isEmpty { _ = stopBottle(prefix: old) } } }
        pcName = name
        UserDefaults.standard.set(name, forKey: "pc")
        steamWatcher.with { $0.reset() }
        retry = nil
        selectedAppPath = nil
        say(L("Active PC: \(name)", "컴퓨터: \(name)"))
        reload()
        maintainAndWarm()
    }

    func downloadEngine() {
        job(L("Download Liquor Engine", "Liquor 엔진 다운로드")) {
            try EngineManager.downloadAndInstallEngine(
                onStatus: { msg in
                    DispatchQueue.main.async {
                        if self.busy != nil { self.busy = msg }
                        self.say(msg)
                    }
                },
                onProgress: { progress in
                    DispatchQueue.main.async {
                        if self.busy != nil { self.busy = progress }
                    }
                }
            )
        } then: {
            self.reload()
            if self.pcs.isEmpty { self.createPC(firstPCName) }
        }
    }

    func importGPTK() {
        let p = NSOpenPanel()
        p.canChooseFiles = true
        p.canChooseDirectories = true
        p.allowedContentTypes = [.diskImage, .folder]
        p.message = L("Select Apple's official Game Porting Toolkit (.dmg or extracted folder).",
                      "Apple 공식 Game Porting Toolkit(.dmg 또는 압축 해제 폴더)을 선택하십시오.")
        guard p.runModal() == .OK, let path = p.url?.path else { return }
        job(L("Import Apple GPTK (D3DMetal)", "Apple GPTK (D3DMetal) 가져오기")) {
            try EngineManager.importGPTK(from: path) { msg in
                DispatchQueue.main.async { self.say(msg) }
            }
        } then: {
            self.reload()
        }
    }

    func createPC(_ raw: String) {
        let name = raw.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.hasPrefix(".") else {
            say(L("✗ Invalid PC name: \(raw)", "✗ 사용할 수 없는 이름입니다: \(raw)")); return
        }
        guard !pcNames().contains(name) else { say(L("✗ A PC with this name already exists: \(name)", "✗ 동일한 이름의 컴퓨터가 이미 존재합니다: \(name)")); return }
        let path = pcPath(name)
        job(L("Create PC: \(name)", "새 컴퓨터 생성: \(name)")) {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            try "[EnvironmentVariables]\n\"WINEMSYNC\" = \"1\"\n"   // graphics unset = auto per program
                .write(toFile: "\(path)/winpc.conf", atomically: true, encoding: .utf8)
            let r = sh(wineExe, ["wineboot", "-i"], env: ["WINEPREFIX": path], timeout: 600)
            _ = stopBottle(prefix: path)
            if r.ok { prepareEngine(prefix: path); applyIsolation(prefix: path); try applyWinLook(prefix: path) }
            if !r.ok || !FileManager.default.fileExists(atPath: "\(path)/drive_c") { throw LiquorError(L("Windows initialization failed (exit \(r.code)).", "Windows 환경 초기화 실패 (코드 \(r.code))")) }
        } then: {
            if pcName == name { self.reload(); self.maintainAndWarm() }
            else { self.switchPC(name) }
        }
    }

    /// Moves the computer (and its snapshots) to the Trash. Not the current one.
    func deletePC(_ name: String) {
        guard name != pcName else { say(L("✗ Cannot delete the active PC. Switch to another PC first.", "✗ 현재 선택된 컴퓨터는 삭제할 수 없습니다. 다른 컴퓨터로 전환한 뒤 삭제하십시오.")); return }
        let path = pcPath(name)
        let snaps = name == firstPCName ? "\(support)/Snapshots" : "\(support)/PCSnapshots/\(name)"
        job(L("Delete PC: \(name)", "컴퓨터 삭제: \(name)")) {
            guard stopBottle(prefix: path) else { throw LiquorError(L("Timed out stopping \(name).", "\(name) 종료 시간 초과")) }
            try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
            if FileManager.default.fileExists(atPath: snaps) { try FileManager.default.trashItem(at: URL(fileURLWithPath: snaps), resultingItemURL: nil) }
        }
    }

    func reboot() {
        job(L("Restart \(pcName)", "\(pcName) 다시 시작")) {
            let r = sh(wineExe, ["wineboot", "-r"], timeout: 120)
            if !r.ok { throw LiquorError("wineboot exit \(r.code)") }
        }
    }

    func installVerbs(_ verbs: [String]) {
        var dedup: [String] = []
        for v in verbs where !dedup.contains(v) { dedup.append(v) }
        let uniqueVerbs = dedup
        guard !uniqueVerbs.isEmpty else { return }
        let bad = uniqueVerbs.filter { $0.range(of: #"^[A-Za-z0-9_=.-]+$"#, options: .regularExpression) == nil }
        guard bad.isEmpty else { say(L("✗ Invalid verb(s): \(bad.joined(separator: " "))", "✗ 유효하지 않은 항목: \(bad.joined(separator: " "))")); return }
        let prefix = bottle, snap = snaps
        job(L("Install Patches: \(uniqueVerbs.joined(separator: ", "))", "패치 설치: \(uniqueVerbs.joined(separator: ", "))")) {
            let wt = try EngineManager.ensureWinetricks { msg in
                DispatchQueue.main.async {
                    if self.busy != nil { self.busy = msg }
                    self.say(msg)
                }
            }
            if freeDiskGB() > 5, FileManager.default.fileExists(atPath: "\(prefix)/drive_c") {
                let tag = "pre-patch-\(uniqueVerbs.prefix(2).joined(separator: "+"))"
                let saved = try snap.take(label: tag)
                DispatchQueue.main.async { self.say(L("Auto-snapshot saved: \(saved)", "자동 스냅샷 저장: \(saved) (문제 시 스냅샷 탭에서 복구 가능)")) }
            }
            try writeShims()
            try? FileManager.default.createDirectory(atPath: logDir, withIntermediateDirectories: true)
            let wtLog = "\(logDir)/winetricks.log"
            var logDump = "=== \(Date()) verbs: \(uniqueVerbs.joined(separator: " ")) ===\n"
            var failed: [String] = []

            for verb in uniqueVerbs {
                if isNativeVCRuntimeInstalled(verb, prefix: prefix) {
                    recordWinetricksVerb(verb, prefix: prefix)
                    let msg = L("✓ \(verb): newer Visual C++ runtime already installed (skipped).",
                                "✓ \(verb): 최신 Visual C++ 런타임이 이미 설치되어 있어 건너뜁니다.")
                    logDump += msg + "\n"
                    DispatchQueue.main.async { self.say(msg) }
                    continue
                }
                DispatchQueue.main.async {
                    if self.busy != nil { self.busy = L("Installing patch: \(verb)", "패치 설치 중: \(verb)") }
                }
                let r = sh(wt, ["-q", verb],
                           // download cache inside C: so installers run without a Mac-wide drive
                           env: ["WINEPREFIX": prefix, "WINE": "\(shimDir)/wine", "WINESERVER": "\(shimDir)/wineserver",
                                 "W_CACHE": "\(prefix)/drive_c/windows/temp/winetricks-cache"],
                           timeout: 3600) { line in
                    guard !line.contains("mvk-"), !line.hasPrefix("\t"), !line.hasPrefix("Executing") else { return }
                    DispatchQueue.main.async { self.say(line) }
                }
                logDump += "--- \(verb) (exit \(r.code)) ---\n\(r.out)\n"
                if r.ok {
                    continue
                } else if isWinetricksNewerVersionError(r.out) {
                    recordWinetricksVerb(verb, prefix: prefix)
                    let msg = L("✓ \(verb): newer version already installed (Windows code 0x666).",
                                "✓ \(verb): 더 최신 버전이 이미 설치되어 있습니다 (Windows 코드 0x666)")
                    logDump += msg + "\n"
                    DispatchQueue.main.async { self.say(msg) }
                } else {
                    failed.append("\(verb) (exit \(r.code))")
                }
            }

            if let existing = try? String(contentsOfFile: wtLog, encoding: .utf8) {
                let tail = existing.suffix(65536)
                try? (String(tail) + "\n" + logDump).write(toFile: wtLog, atomically: true, encoding: .utf8)
            } else {
                try? logDump.write(toFile: wtLog, atomically: true, encoding: .utf8)
            }

            if !failed.isEmpty {
                throw LiquorError(L("Patch failure: \(failed.joined(separator: ", ")) (log: \(wtLog))",
                                    "일부 패치 실패: \(failed.joined(separator: ", ")) (상세 기록: \(wtLog))"))
            }
        }
    }

    func installSteam() {
        guard freeGB > 5 else { say(L("✗ Insufficient free disk space (\(Int(freeGB)) GB) — at least 5 GB required for Steam.", "✗ 디스크 여유 공간 부족(\(Int(freeGB))GB) — Steam 설치에는 최소 5GB 필요")); return }
        job(L("Install Steam", "Steam 설치")) {
            let (f, wf) = winTempFile("SteamSetup.exe")
            defer { try? FileManager.default.removeItem(atPath: f) }
            let d = sh("/usr/bin/curl", ["-fsSL", "--max-time", "300", "-o", f,
                                         "https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe"], timeout: 320)
            if !d.ok { throw LiquorError(L("Steam installer download failed (curl \(d.code)).", "Steam 설치 파일 다운로드 실패 (curl \(d.code))")) }
            let r = sh(wineExe, [wf, "/S"], timeout: 900)
            if !r.ok { throw LiquorError(L("Steam installer exited with code \(r.code).", "Steam 설치 프로그램 오류 (코드 \(r.code))")) }
        }
    }

    @Published var confirmSave = false

    /// Saving restarts the bottle; ask only if something is running.
    func saveGraphicsAsking() {
        DispatchQueue.global().async {
            let r = Procs.running()
            DispatchQueue.main.async { self.running = r; if r.isEmpty { self.saveGraphics() } else { self.confirmSave = true } }
        }
    }

    func saveGraphics() {
        var env: [String: String] = [:]
        for l in customEnv.components(separatedBy: "\n") {
            let kv = l.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if kv.count == 2, !kv[0].isEmpty, !Self.managedKeys.contains(kv[0]) { env[kv[0]] = kv[1] }
        }
        if backend != "auto" { env["WINPC_GRAPHICS"] = backend }
        if msync { env["WINEMSYNC"] = "1" }
        if hud { env["MTL_HUD_ENABLED"] = "1" }
        if dxr && ["auto", "d3dmetal"].contains(backend) { env["D3DM_SUPPORT_DXR"] = "1" }   // D3DMetal only
        if dxvkAsync && ["auto", "dxvk"].contains(backend) { env["DXVK_ASYNC"] = "1" }       // DXVK only
        if retina { env["WINPC_METALFX"] = "1" }   // engine: DXMT games draw at 1x, MetalFX scales up
        if fpsCap > 0 { env["WINPC_FPS_CAP"] = String(fpsCap) }
        if !advertiseAVX { env["ROSETTA_ADVERTISE_AVX"] = "0" }
        if !largeAddress { env["WINE_LARGE_ADDRESS_AWARE"] = "0" }
        if hideWine { env["WINPC_HIDE_WINE"] = "1" }
        if noIME { env["WINPC_NO_IME"] = "1" }
        if screenShare { env["WINPC_SCREEN_SHARE"] = "1" }
        if defaultLocale != "default" { env["LC_ALL"] = defaultLocale; env["LANG"] = defaultLocale }
        let r = retina, c = cmdIsCtrl, o = optIsAlt, gp = singleGamepad, ss = screenShare, vd = virtualDesktop, vars = env
        job(L("Save Graphics & Input Settings", "그래픽·키보드 설정 저장")) {
            try Conf.setEnvVars(vars)
            try importReg("""
            [HKEY_CURRENT_USER\\Software\\Wine\\Mac Driver]
            "RetinaMode"="\(r ? "y" : "n")"
            "LeftCommandIsCtrl"="\(c ? "y" : "n")"
            "RightCommandIsCtrl"="\(c ? "y" : "n")"
            "LeftOptionIsAlt"="\(o ? "y" : "n")"
            "RightOptionIsAlt"="\(o ? "y" : "n")"
            "CaptureDisplaysForFullscreen"="\(ss ? "n" : "y")"

            [HKEY_CURRENT_USER\\Control Panel\\Desktop]
            "LogPixels"=dword:\(r ? "000000c0" : "00000060")

            \(virtualDesktopReg(resolution: vd))

            \(winebusReg(disableHidraw: gp))
            """)
        }
    }

    func takeSnapshot(_ label: String) {
        let s = snaps
        job(L("Create Snapshot", "스냅샷 생성")) { let n = try s.take(label: label); DispatchQueue.main.async { self.say(L("Saved snapshot: \(n)", "스냅샷 저장: \(n)")) } }
    }
    func restoreSnapshot(_ name: String) { let s = snaps; job(L("Restore Snapshot: \(name)", "스냅샷 복구: \(name)")) { try s.restore(name) } }
    func deleteSnapshot(_ name: String) { let s = snaps; job(L("Delete Snapshot: \(name)", "스냅샷 삭제: \(name)")) { try s.delete(name) } }
}

// MARK: - views

func pickFile(_ exts: [String]) -> String? {
    let p = NSOpenPanel()
    let types = exts.compactMap { UTType(filenameExtension: $0) }
    if types.count == exts.count { p.allowedContentTypes = types } // unknown types: allow any file, launch() filters
    p.allowsMultipleSelection = false
    return p.runModal() == .OK ? p.url?.path : nil
}

struct DesktopTab: View {
    @EnvironmentObject var pc: PC
    @State var confirmOff = false
    @State var query = ""
    let cols = [GridItem(.adaptive(minimum: 104), spacing: 14)]
    var filteredApps: [AppItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty ? pc.apps : pc.apps.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }
    @ViewBuilder
    private var toolbarRow: some View {
        HStack(spacing: 8) {
            Button { if let f = pickFile(["exe", "msi", "bat", "cmd"]) { pc.launch(f) } } label: { Label(L("Install & Run", "프로그램 설치·실행"), systemImage: "square.and.arrow.down") }.disabled(pc.busy != nil || !pc.engineReady)
            Button { if let f = pickFile(["exe"]) { pc.pin(f) } } label: { Label(L("Pin", "목록에 고정"), systemImage: "pin") }.disabled(pc.busy != nil || !pc.engineReady)
            Button { pc.installSteam() } label: { Label(L("Install Steam", "Steam 설치"), systemImage: "gamecontroller") }.disabled(pc.busy != nil || !pc.engineReady)
            Button { if let f = pickFile(["exe", "lnk", "url"]) { pc.inspectExternalExe(f) } } label: { Label(L("Preflight", "사전 점검"), systemImage: "stethoscope") }.help(L("Inspect .exe DirectX APIs, auto-routing, anti-cheat, and locale before launch", "실행 전 .exe의 DirectX API, 자동 라우팅, 안티치트, 로케일 분석")).disabled(pc.busy != nil)
            if pc.apps.count > 4 {
                TextField(L("Search programs", "프로그램 검색"), text: $query).textFieldStyle(.roundedBorder).frame(maxWidth: 160)
            }
            Spacer()
            Text(L("\(Int(pc.freeGB)) GB free", "디스크 여유 \(Int(pc.freeGB))GB")).font(.caption).foregroundStyle(pc.freeGB < 20 ? .orange : .secondary)
            Button { pc.reload() } label: { Image(systemName: "arrow.clockwise") }.help(L("Refresh", "새로고침")).disabled(pc.busy != nil)
        }
    }

    @ViewBuilder
    private var toolsRow: some View {
        HStack(spacing: 8) {
            Group {
                Button(L("C: Drive", "C 드라이브")) { NSWorkspace.shared.open(URL(fileURLWithPath: "\(bottle)/drive_c")) }
                Button(L("Explorer", "탐색기")) { wine(["explorer"]) }
                Button(L("Task Manager", "작업 관리자")) { wine(["taskmgr"]) }
                Button(L("Command Prompt", "명령 프롬프트")) { wine(["wineconsole", "cmd"]) }
                Button(L("Control Panel", "제어판")) { wine(["control"]) }
                Menu(L("Advanced", "고급")) {
                    Button(L("Registry Editor", "레지스트리 편집기")) { wine(["regedit"]) }
                    Button(L("Wine Configuration (winecfg)", "호환 설정 (윈도우 버전·DLL)")) { wine(["winecfg"]) }
                    Button(L("Reapply Windows 11 Theme", "윈도우 11 모양 다시 적용")) { pc.job(L("Apply Windows 11 Theme", "윈도우 11 모양 적용")) { try applyWinLook() } }
                }.fixedSize()
            }.disabled(pc.busy != nil || !pc.engineReady)
            Button(L("Logs", "실행 기록")) {
                try? FileManager.default.createDirectory(atPath: logDir, withIntermediateDirectories: true)
                NSWorkspace.shared.open(URL(fileURLWithPath: logDir))
            }.disabled(pc.busy != nil)
        }.controlSize(.small)
    }

    @ViewBuilder
    private func appTile(_ a: AppItem) -> some View {
        let isSelected = pc.selectedAppPath == a.path
        let pf = pc.preflights[a.path]
        VStack(spacing: 5) {
            Group {   // never the Mac file icon: .lnk files show another app's icon there
                if let i = pc.icons[a.path] { Image(nsImage: i).resizable().interpolation(.high) }
                else { Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary) }
            }.frame(width: 48, height: 48)
            Text(a.name).font(.caption).lineLimit(2).multilineTextAlignment(.center)
            if let pf {
                let b = pf.gridBadge
                HStack(spacing: 3) {
                    Text(b.text)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(b.isWarning ? .orange : .secondary)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(b.isWarning ? Color.orange.opacity(0.16) : Color.secondary.opacity(0.14)))
                    if pf.gameKeyboardMode {
                        Text(L("GameKB", "영문키"))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.blue)
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Capsule().fill(Color.blue.opacity(0.14)))
                    }
                }
            }
        }
        .padding(6)
        .frame(width: 108, height: 112).contentShape(Rectangle())
        .background(RoundedRectangle(cornerRadius: 8).fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? Color.accentColor.opacity(0.55) : Color.clear, lineWidth: 1))
        .onTapGesture(count: 2) { pc.launch(a.path) }   // launch() refuses while busy
        .onTapGesture(count: 1) { pc.selectedAppPath = a.path }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a.name)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { pc.launch(a.path) }
        .contextMenu { appContextMenu(a) }
    }

    @ViewBuilder
    private func appContextMenu(_ a: AppItem) -> some View {
        Button(L("Launch", "실행")) { pc.launch(a.path) }
        Button(L("Inspect Compatibility & Settings", "호환성 분석·개별 설정")) { pc.selectedAppPath = a.path }
        Button(L("Reveal in Finder", "Finder에서 보기")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: a.path)]) }
        Divider()
        Menu(L("Graphics Backend", "그래픽 엔진 지정")) {
            Button(L("Auto (PE Analysis)", "자동 (PE 분석)")) { pc.setGraphics(a.path, nil) }
            Button("D3DMetal") { pc.setGraphics(a.path, "d3dmetal") }
            Button("DXMT") { pc.setGraphics(a.path, "dxmt") }
            Button("DXVK") { pc.setGraphics(a.path, "dxvk") }
            Button("WineD3D") { pc.setGraphics(a.path, "wined3d") }
        }
        Menu(L("Locale", "언어(로케일) 지정")) {
            Button(L("PC Default", "컴퓨터 기본")) { pc.setLocale(a.path, nil) }
            Button(L("Japanese (Shift-JIS · Visual Novels)", "일본어 (Shift-JIS · 비주얼 노벨)")) { pc.setLocale(a.path, "ja_JP.UTF-8") }
            Button(L("Korean", "한국어")) { pc.setLocale(a.path, "ko_KR.UTF-8") }
            Button(L("English", "영어")) { pc.setLocale(a.path, "en_US.UTF-8") }
        }
        Menu(L("Compatibility Options", "호환 옵션")) {
            let hiddenNow = PC.exeName(a.path).flatMap { pc.profiles[$0]?.hideWine } == true
            let noIMENow = PC.exeName(a.path).flatMap { pc.profiles[$0]?.noIME } == true
            let ssNow = PC.exeName(a.path).flatMap { pc.profiles[$0]?.screenShare } == true
            Button(ssNow ? L("Disable Screens / AirPlay Mode", "화면 공유·AirPlay 모드 끄기") : L("Enable Screens / AirPlay Mode", "화면 공유·AirPlay 모드 켜기")) {
                pc.setScreenShare(a.path, !ssNow)
            }
            Button(noIMENow ? L("Disable Game Keyboard Mode", "게임 키보드 모드 끄기 (한글 입력 허용)") : L("Enable Game Keyboard Mode (IME-free WASD)", "게임 키보드 모드 켜기 (한/영 무관 WASD)")) {
                pc.setNoIME(a.path, !noIMENow)
            }
            Button(hiddenNow ? L("Disable Hide Wine Environment", "Wine 환경 숨김 끄기") : L("Enable Hide Wine Environment", "Wine 환경 숨김 켜기 (런처·안티탬퍼 우회)")) {
                pc.setHideWine(a.path, !hiddenNow)
            }
            Divider()
            Button(L("CEF/Electron Safe Mode (--no-sandbox)", "CEF/Electron 안전 모드 (--no-sandbox)")) { pc.setArgs(a.path, "--no-sandbox --in-process-gpu --disable-gpu") }
            Button(L("Force DX11 (-dx11)", "DX11 강제 (-dx11)")) { pc.setArgs(a.path, "-dx11") }
            Button(L("Disable EAC — Offline Only (-noeac)", "EAC 끄기 — 싱글/오프라인 (-noeac)")) { pc.setArgs(a.path, "-noeac") }
            Button(L("Disable BattlEye — Offline Only (-nobattleye)", "BattlEye 끄기 — 싱글/오프라인 (-nobattleye)")) { pc.setArgs(a.path, "-nobattleye") }
            Button(L("Clear Launch Args", "옵션 초기화")) { pc.setArgs(a.path, nil) }
        }
        if let exe = PC.exeName(a.path), pc.profiles[exe] != nil {
            Divider()
            Button(L("Reset All Per-App Overrides", "개별 설정 모두 초기화")) { pc.clearProfile(a.path) }
        }
        if a.pinned { Button(L("Unpin", "고정 해제")) { pc.unpin(a.path) } }
    }

    @ViewBuilder
    private var appArea: some View {
        HStack(alignment: .top, spacing: 10) {
            ScrollView {
                if !pc.engineReady {
                    VStack(spacing: 12) {
                        Image(systemName: "arrow.down.circle").font(.system(size: 36)).foregroundStyle(.tint)
                        Text(L("Liquor Engine Not Installed", "Liquor 엔진 미설치")).font(.headline)
                        Text(L("Downloads and SHA-256-verifies the open-source Liquor Engine (Wine 10 + DXMT + DXVK + GStreamer, ~284 MB) from GitHub Releases.",
                               "GitHub Releases에서 오픈소스 Liquor 엔진(Wine 10 + DXMT + DXVK + GStreamer, 약 284 MB)을 자동으로 내려받아 설치합니다."))
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 460)
                        Button { pc.downloadEngine() } label: { Label(L("Download & Install Liquor Engine", "Liquor 엔진 자동 다운로드·설치"), systemImage: "arrow.down.circle.fill") }
                            .buttonStyle(.borderedProminent).disabled(pc.busy != nil)
                    }.frame(maxWidth: .infinity).padding(.top, 48)
                } else if pc.pcs.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "desktopcomputer").font(.system(size: 36)).foregroundStyle(.tint)
                        Text(L("No Windows PC Created Yet", "생성된 Windows PC 없음")).font(.headline)
                        Text(L("Creates an isolated Windows 11-compatible bottle sharing only ~/Downloads (takes 1–2 minutes).",
                               "다운로드 폴더만 공유되는 독립된 Windows 11 호환 환경이 1~2분 내에 생성됩니다."))
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
                        Button { pc.createPC(firstPCName) } label: { Label(L("Create First Windows PC", "첫 Windows PC 생성"), systemImage: "plus.circle.fill") }
                            .buttonStyle(.borderedProminent).disabled(pc.busy != nil)
                    }.frame(maxWidth: .infinity).padding(.top, 48)
                } else if pc.apps.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "square.grid.2x2").font(.system(size: 30)).foregroundStyle(.secondary)
                        Text(L("No programs installed yet.", "설치된 프로그램이 없습니다.")).font(.headline)
                        Text(L("Click [Install & Run] above or drag and drop any .exe / .msi file here.",
                               "상단 [프로그램 설치·실행]을 누르거나 .exe / .msi 파일을 이 영역으로 끌어다 놓으십시오."))
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 460)
                    }.frame(maxWidth: .infinity).padding(.top, 56)
                } else {
                    Text(L("Click: Open PE Auto-Routing & Compatibility Inspector · Double-click: Launch",
                           "클릭: PE 자동 라우팅·안티치트 인스펙터 열기 · 더블클릭: 바로 실행"))
                        .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.top, 8)
                }
                LazyVGrid(columns: cols, spacing: 18) {
                    ForEach(filteredApps) { a in appTile(a) }
                }.padding(.horizontal, 8).padding(.vertical, 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                for pr in providers {
                    _ = pr.loadObject(ofClass: URL.self) { url, _ in
                        if let u = url { DispatchQueue.main.async { pc.launch(u.path) } }
                    }
                }
                return true
            }
            if let selPath = pc.selectedAppPath, let selItem = pc.apps.first(where: { $0.path == selPath }) {
                AppInspectorPanel(item: selItem, preflight: pc.preflights[selPath])
                    .frame(width: 288)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            toolbarRow
            toolsRow
            appArea
            if let r = pc.retry {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.diagnosis.summary).foregroundStyle(.orange).bold()
                        if let detail = r.diagnosis.detail {
                            Text(detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    switch r.diagnosis.action {
                    case .installVerbs(_, let label), .setLocale(_, let label), .setArgs(_, let label), .setGraphics(_, let label), .setHideWine(_, let label):
                        Button(label) { pc.applyFix(r.path, r.diagnosis.action) }.buttonStyle(.borderedProminent).disabled(pc.busy != nil)
                    case .infoOnly:
                        EmptyView()
                    }
                    Button(L("Dismiss", "닫기")) { pc.retry = nil }
                }.font(.callout).padding(8).background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.08)))
            }
            HStack {
                Text(L("Running:", "실행 중:")).foregroundStyle(.secondary)
                Text(pc.running.isEmpty ? L("None", "없음") : pc.running.joined(separator: ", ")).lineLimit(1)
                if pc.usage.processCount == 0 {
                    Text(L("· Sleeping", "· 절전(꺼짐)")).font(.caption).foregroundStyle(.secondary)
                } else if pc.running.isEmpty {
                    Text(L("· Warm Standby (\(Resources.formatRAM(pc.usage.totalRAMMB)))", "· 대기 예열 (\(Resources.formatRAM(pc.usage.totalRAMMB)))")).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(String(format: L("· RAM %@ · CPU %.0f%%", "· 메모리 %@ · CPU %.0f%%"), Resources.formatRAM(pc.usage.totalRAMMB), pc.usage.totalCPU))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L("Restart", "다시 시작")) { pc.reboot() }.disabled(pc.busy != nil || !pc.engineReady)
                Button(role: .destructive) { confirmOff = true } label: { Label(L("Shut Down", "전원 끄기"), systemImage: "power") }.disabled(pc.busy != nil || !pc.engineReady)
            }.font(.callout)
        }
        .padding()
        .alert(L("Shut Down \(pc.current)?", "\(pc.current) 종료 확인"), isPresented: $confirmOff) {
            Button(L("Shut Down", "종료"), role: .destructive) { pc.shutdown() }
            Button(L("Cancel", "취소"), role: .cancel) {}
        } message: { Text(L("All running Windows programs will close without saving.", "실행 중인 모든 Windows 프로그램이 저장 없이 종료됩니다.")) }
        .alert(L("Import Game Folder?", "게임 폴더 가져오기"), isPresented: Binding(get: { pc.pendingFolderImport != nil }, set: { if !$0 { pc.pendingFolderImport = nil } })) {
            Button(L("Clone & Launch", "복제 후 실행")) { if let p = pc.pendingFolderImport { pc.importFolderAndLaunch(p) } }
            Button(L("Cancel", "취소"), role: .cancel) { pc.pendingFolderImport = nil }
        } message: {
            let folder = pc.pendingFolderImport.map { (($0 as NSString).deletingLastPathComponent as NSString).lastPathComponent } ?? ""
            Text(L("Game data/DLLs sit alongside this executable.\nAPFS-clone '\(folder)' into C:\\Games (instant, minimal extra space), pin it, and launch?",
                   "실행 파일과 같은 폴더에 게임 데이터/DLL이 있습니다.\n'\(folder)' 폴더를 C:\\Games로 APFS 복제(즉시 완료·추가 용량 거의 없음)한 뒤 실행하고 목록에 고정합니다."))
        }
        .sheet(item: $pc.adhocPreflight) { pf in
            PreflightSheet(preflight: pf) {
                pc.adhocPreflight = nil
                pc.launch(pf.sourcePath)
            } close: {
                pc.adhocPreflight = nil
            }
        }
    }
}

extension AppPreflight: Identifiable {
    var id: String { sourcePath }
}

struct CapabilityPill: View {
    let icon: String
    let text: String
    let tint: Color
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10, weight: .semibold))
            Text(text).font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Capsule().fill(tint.opacity(0.11)))
    }
}

struct AppInspectorPanel: View {
    @EnvironmentObject var pc: PC
    let item: AppItem
    let preflight: AppPreflight?
    @State private var argsDraft = ""

    private var exeKey: String? { PC.exeName(item.path) }
    private var profile: Profile? { exeKey.flatMap { pc.profiles[$0] } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 8) {
                    Group {
                        if let i = pc.icons[item.path] { Image(nsImage: i).resizable().interpolation(.high) }
                        else { Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary) }
                    }.frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.headline).lineLimit(2)
                        if let pe = preflight?.pe {
                            Text("\(preflight?.exeName ?? "") · \(pe.architectureLabel)")
                                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        } else if let exe = exeKey {
                            Text(exe).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer()
                    Button { pc.selectedAppPath = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).help(L("Close Inspector", "인스펙터 닫기"))
                }

                HStack(spacing: 8) {
                    Button { pc.launch(item.path) } label: { Label(L("Launch", "실행"), systemImage: "play.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).disabled(pc.busy != nil || !pc.engineReady)
                    Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)]) } label: {
                        Image(systemName: "folder")
                    }.help(L("Reveal in Finder", "Finder에서 보기"))
                }

                Divider()

                // 1. Engine-level PE preflight summary (Liquor's core differentiator)
                VStack(alignment: .leading, spacing: 7) {
                    Text(L("PE Preflight Analysis", "엔진 사전 분석 (PE Preflight)")).font(.caption.bold()).foregroundStyle(.secondary)
                    if let pf = preflight {
                        HStack {
                            Text(L("Detected APIs", "감지된 API")).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text(pf.pe?.detectedAPIs.isEmpty == false ? pf.pe!.detectedAPIs.joined(separator: " · ") : L("Dynamic / Default", "동적 로드 / 기본"))
                                .font(.caption.weight(.medium))
                        }
                        HStack {
                            Text(L("Resolved Backend", "실행 백엔드")).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text(pf.resolvedBackend.uppercased())
                                .font(.caption.bold())
                                .foregroundStyle(pf.needsD3DMetalWarning ? .orange : .primary)
                        }
                        Text(pf.routingReason).font(.caption2).foregroundStyle(.secondary)

                        if pf.needsD3DMetalWarning {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(L("DirectX 12 executable detected, but Apple D3DMetal is not installed (falling back to DXMT).",
                                       "DirectX 12 실행 파일이지만 Apple D3DMetal이 설치되지 않아 DXMT로 폴백됩니다."))
                                    .font(.caption2).foregroundStyle(.orange)
                                Button(L("Import Apple GPTK (D3DMetal)", "Apple GPTK (D3DMetal) 가져오기")) { pc.importGPTK() }
                                    .controlSize(.small).disabled(pc.busy != nil || !pc.engineReady)
                            }
                            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.1)))
                        }

                        if pf.autoCEFArgs {
                            Label(L("CEF detected — safe sandbox/GPU flags auto-injected", "CEF 감지 — 샌드박스·GPU 안전 옵션 자동 적용"), systemImage: "checkmark.shield")
                                .font(.caption2).foregroundStyle(.secondary)
                        }

                        switch pf.antiCheat {
                        case .clear:
                            Label(L("No kernel anti-cheat or strict DRM detected", "커널 안티치트·보호 DRM 미감지"), systemImage: "checkmark.circle.fill")
                                .font(.caption).foregroundStyle(.green)
                        case .offlineOnly(let name, let arg):
                            VStack(alignment: .leading, spacing: 5) {
                                Label(L("\(name) detected (online unsupported · offline possible)", "\(name) 감지 (온라인 불가 · 싱글 가능)"), systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption).foregroundStyle(.orange)
                                Button(L("Apply offline flag (\(arg))", "오프라인 옵션(\(arg)) 적용")) { pc.setArgs(item.path, arg) }
                                    .controlSize(.small)
                            }
                            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.orange.opacity(0.1)))
                        case .unsupportedKernel(let name):
                            Label(L("\(name) detected — unsupported under Wine on macOS", "\(name) 감지 — macOS(Wine) 실행 불가"), systemImage: "xmark.octagon.fill")
                                .font(.caption).foregroundStyle(.red)
                                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.red.opacity(0.1)))
                        case .strictDRM(let name):
                            Label(L("\(name) DRM detected — activation may fail", "\(name) 보호 DRM 감지 — 인증 실패 가능"), systemImage: "exclamationmark.shield.fill")
                                .font(.caption).foregroundStyle(.orange)
                        }

                        HStack {
                            Text(L("Locale", "로케일")).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text(pf.effectiveLocale).font(.caption2).multilineTextAlignment(.trailing)
                        }
                        HStack {
                            Text(L("Input", "입력기")).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text(pf.gameKeyboardMode ? L("Game Keyboard Mode", "게임 키보드 모드") : L("CJK IME + Auto Bypass", "한글 IME + 자동 바이패스"))
                                .font(.caption2).foregroundStyle(pf.gameKeyboardMode ? .blue : .secondary)
                        }
                    } else {
                        Text(L("Analyzing...", "분석 중...")).font(.caption).foregroundStyle(.secondary)
                    }
                }

                Divider()

                // 2. Direct per-app controls (no nested menus needed)
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Per-App Overrides", "개별 호환성 설정")).font(.caption.bold()).foregroundStyle(.secondary)

                    Picker(L("Graphics", "그래픽"), selection: Binding(
                        get: { profile?.graphics ?? "auto" },
                        set: { pc.setGraphics(item.path, $0 == "auto" ? nil : $0) }
                    )) {
                        Text(L("Auto (PE Analysis)", "자동 (PE 분석)")).tag("auto")
                        Text("D3DMetal").tag("d3dmetal")
                        Text("DXMT").tag("dxmt")
                        Text("DXVK").tag("dxvk")
                        Text("WineD3D").tag("wined3d")
                    }.controlSize(.small)

                    Picker(L("Locale", "로케일"), selection: Binding(
                        get: { profile?.locale ?? "auto" },
                        set: { pc.setLocale(item.path, $0 == "auto" ? nil : $0) }
                    )) {
                        Text(L("Auto", "자동")).tag("auto")
                        Text(L("Japanese (Shift-JIS)", "일본어 (Shift-JIS)")).tag("ja_JP.UTF-8")
                        Text(L("Korean", "한국어")).tag("ko_KR.UTF-8")
                        Text(L("English", "영어")).tag("en_US.UTF-8")
                    }.controlSize(.small)

                    Toggle(L("Game Keyboard Mode (IME-free WASD)", "게임 키보드 모드 (한/영 무관 WASD)"), isOn: Binding(
                        get: { profile?.noIME == true },
                        set: { pc.setNoIME(item.path, $0) }
                    )).controlSize(.small)

                    Toggle(L("Screens / AirPlay Remote Mode", "화면 공유·AirPlay 모드"), isOn: Binding(
                        get: { profile?.screenShare == true },
                        set: { pc.setScreenShare(item.path, $0) }
                    )).controlSize(.small)

                    Toggle(L("Hide Wine Environment (user-mode launchers)", "Wine 환경 숨김 (유저모드 런처)"), isOn: Binding(
                        get: { profile?.hideWine == true },
                        set: { pc.setHideWine(item.path, $0) }
                    )).controlSize(.small)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Launch Arguments", "실행 옵션")).font(.caption2).foregroundStyle(.secondary)
                        HStack(spacing: 4) {
                            TextField(L("e.g., -dx11 -noeac", "예: -dx11 -noeac"), text: $argsDraft)
                                .textFieldStyle(.roundedBorder).controlSize(.small)
                            Button(L("Apply", "적용")) {
                                let clean = argsDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                pc.setArgs(item.path, clean.isEmpty ? nil : clean)
                            }.controlSize(.small)
                        }
                        HStack(spacing: 4) {
                            Button("-dx11") { argsDraft = "-dx11"; pc.setArgs(item.path, "-dx11") }
                            Button("-noeac") { argsDraft = "-noeac"; pc.setArgs(item.path, "-noeac") }
                            Button("-nobattleye") { argsDraft = "-nobattleye"; pc.setArgs(item.path, "-nobattleye") }
                        }.controlSize(.mini)
                    }

                    if profile != nil {
                        Button(L("Reset Per-App Overrides", "개별 설정 초기화")) {
                            argsDraft = ""
                            pc.clearProfile(item.path)
                        }.controlSize(.small)
                    }
                }
            }
            .padding(12)
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .onAppear { argsDraft = profile?.args ?? "" }
        .onChange(of: item.path) { argsDraft = profile?.args ?? "" }
    }
}

struct PreflightSheet: View {
    let preflight: AppPreflight
    let launch: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "stethoscope").font(.title2).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Compatibility Preflight Report", "호환성 사전 점검 결과")).font(.headline)
                    Text((preflight.sourcePath as NSString).lastPathComponent)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow {
                    Text(L("Architecture", "아키텍처")).foregroundStyle(.secondary)
                    Text(preflight.pe?.architectureLabel ?? L("Unable to inspect PE header", "PE 헤더 확인 불가"))
                }
                GridRow {
                    Text(L("Detected APIs", "감지된 API")).foregroundStyle(.secondary)
                    Text(preflight.pe?.detectedAPIs.isEmpty == false ? preflight.pe!.detectedAPIs.joined(separator: " · ") : L("No static graphics imports (dynamic)", "정적 임포트 없음 (동적 로드)"))
                }
                GridRow {
                    Text(L("Auto-Routing", "자동 라우팅")).foregroundStyle(.secondary)
                    Text("\(preflight.resolvedBackend.uppercased()) — \(preflight.routingReason)")
                }
                GridRow {
                    Text(L("Locale & Input", "로케일·입력기")).foregroundStyle(.secondary)
                    Text("\(preflight.effectiveLocale) · \(preflight.gameKeyboardMode ? L("Game Keyboard Mode", "게임 키보드 모드") : L("CJK IME Patch Active", "한글 IME 패치 활성"))")
                }
            }.font(.callout)

            switch preflight.antiCheat {
            case .clear:
                Label(L("No kernel anti-cheat or strict DRM detected.", "커널 안티치트 및 보호 DRM이 감지되지 않았습니다."), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green).font(.callout)
            case .offlineOnly(let name, let arg):
                Label(L("\(name) detected — online matchmaking unsupported; single-player may require \(arg).", "\(name) 감지됨 — 온라인 매칭은 불가하며, 싱글·오프라인 모드는 \(arg) 옵션이 필요할 수 있습니다."), systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.callout)
            case .unsupportedKernel(let name):
                Label(L("\(name) kernel anti-cheat detected — cannot run under Wine on macOS.", "\(name) 커널 안티치트 감지됨 — macOS(Wine) 구조에서 실행할 수 없습니다."), systemImage: "xmark.octagon.fill")
                    .foregroundStyle(.red).font(.callout)
            case .strictDRM(let name):
                Label(L("\(name) DRM detected — standalone DRM activation may fail.", "\(name) 보호 DRM 감지됨 — 전용 패키지 인증에 실패할 수 있습니다."), systemImage: "exclamationmark.shield.fill")
                    .foregroundStyle(.orange).font(.callout)
            }

            if preflight.needsD3DMetalWarning {
                Label(L("DirectX 12 executable. Without Apple GPTK (D3DMetal), Liquor falls back to DXMT.", "DirectX 12 실행 파일입니다. Apple GPTK (D3DMetal)를 가져오지 않으면 DXMT로 폴백됩니다."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).font(.caption)
            }

            HStack {
                Spacer()
                Button(L("Close", "닫기"), action: close).keyboardShortcut(.cancelAction)
                Button(L("Launch File", "이 파일 실행"), action: launch).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 480)
    }
}

struct GraphicsTab: View {
    @EnvironmentObject var pc: PC
    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section(L("Quick Presets", "빠른 프리셋")) {
                    HStack(spacing: 8) {
                        Button(L("Quiet / Cool", "저소음·발열 억제")) {
                            pc.backend = "auto"; pc.msync = true; pc.retina = false; pc.fpsCap = 60
                            pc.dxr = false; pc.hud = false; pc.singleGamepad = true; pc.idleSleepMinutes = 5
                            pc.screenShare = false; pc.virtualDesktop = "off"
                        }
                        Button(L("Balanced (Recommended)", "균형 (권장)")) {
                            pc.backend = "auto"; pc.msync = true; pc.retina = false; pc.fpsCap = 60
                            pc.dxr = false; pc.singleGamepad = true; pc.idleSleepMinutes = 10
                            pc.screenShare = false; pc.virtualDesktop = "off"
                        }
                        Button(L("Max Performance", "최대 성능")) {
                            pc.backend = "auto"; pc.msync = true; pc.retina = false; pc.fpsCap = 0
                            pc.singleGamepad = true; pc.idleSleepMinutes = 10
                            pc.screenShare = false; pc.virtualDesktop = "off"
                        }
                        Button(L("Screens · AirPlay", "화면 공유·AirPlay")) {
                            pc.backend = "auto"; pc.msync = true; pc.retina = false; pc.fpsCap = 60
                            pc.dxr = false; pc.hud = false; pc.singleGamepad = true; pc.idleSleepMinutes = 10
                            pc.screenShare = true; pc.virtualDesktop = "1920x1080"
                        }
                        Spacer()
                    }
                    Text(L("Screens · AirPlay disables display capture, enables VNC/Screens 3D mouse delta synthesis, caps 60 FPS at 1x scale, and uses a 1080p Virtual Desktop. Click [Save Settings] below to apply.",
                           "화면 공유·AirPlay 프리셋은 디스플레이 독점 캡처 차단, Screens/VNC 원격 3D 마우스 보정, 1x 60 FPS, 1080p 가상 데스크톱을 설정합니다. 선택 후 하단 [설정 저장]을 누르십시오."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section(L("Screen Sharing & AirPlay (Screens / VNC / AirPlay)", "화면 공유 · AirPlay (Screens / VNC / AirPlay)")) {
                    Toggle(L("Screen Sharing & AirPlay Mode (WINPC_SCREEN_SHARE)", "화면 공유·AirPlay 호환 모드 (WINPC_SCREEN_SHARE)"), isOn: $pc.screenShare)
                    Picker(L("Virtual Desktop (Windowed Fullscreen)", "가상 데스크톱 (창 모드 강제)"), selection: $pc.virtualDesktop) {
                        Text(L("Off (Direct macOS Windows)", "끔 (기본 · 개별 macOS 창)")).tag("off")
                        Text(L("1280×720 (HD · Low Bandwidth)", "1280×720 (HD · 원격 저대역폭)")).tag("1280x720")
                        Text("1600×900").tag("1600x900")
                        Text(L("1920×1080 (Full HD · Recommended for AirPlay)", "1920×1080 (Full HD · AirPlay 권장)")).tag("1920x1080")
                    }
                    Text(L("Prevents exclusive display capture (black VNC screen) and destructive resolution switches (AirPlay disconnect), unlocks VNC cursor confinement, and synthesizes 3D camera mouse deltas for Screens/VNC. Virtual Desktop keeps stubborn fullscreen games inside one draggable macOS window.",
                           "독점 디스플레이 캡처(Screens 검은 화면)와 해상도 강제 변경(AirPlay 끊김)을 차단하고, VNC 원격 커서 잠금 해제 및 3D 시점 마우스 델타 자동 보정을 활성화합니다. 가상 데스크톱을 켜면 전체 화면 게임도 AirPlay·Screens로 자유롭게 옮길 수 있는 단일 창으로 실행됩니다."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section(L("Graphics Backend", "그래픽 엔진")) {
                    Picker(L("DirectX Translation", "DirectX 변환"), selection: $pc.backend) {
                        Text(pc.d3dmetalReady
                             ? L("Auto — per-executable PE routing (DX12→D3DMetal, DX11→DXMT, DX9→WineD3D)", "자동 — 실행 파일별 자동 선택 (DX12→D3DMetal, DX11→DXMT, DX9→WineD3D)")
                             : L("Auto — per-executable PE routing (DX10–11→DXMT, DX9→WineD3D)", "자동 — 실행 파일별 자동 선택 (DX10~11→DXMT, DX9→WineD3D)")).tag("auto")
                        Text(pc.d3dmetalReady
                             ? L("D3DMetal — DX11/12 games (Installed)", "D3DMetal — DX11/12 게임 (설치됨)")
                             : L("D3DMetal — Not installed (import official Apple GPTK DMG below)", "D3DMetal — 미설치 (아래에서 공식 Apple GPTK DMG 가져오기)")).tag("d3dmetal")
                        Text(L("DXMT — Direct DX10/11 to Metal (Default · Open Source)", "DXMT — DX10/11 → Metal 직접 변환 (기본·오픈소스)")).tag("dxmt")
                        Text(L("DXVK — DX10–11 compatibility alternative", "DXVK — DX10~11 호환성 대안")).tag("dxvk")
                        Text(L("WineD3D — Legacy games & compatibility first", "WineD3D — 구형 게임·호환성 우선")).tag("wined3d")
                    }.pickerStyle(.radioGroup)
                    Toggle(L("Ray Tracing (DXR, D3DMetal only)", "레이 트레이싱 (DXR, D3DMetal 전용)"), isOn: $pc.dxr).disabled(!pc.d3dmetalReady || !["auto", "d3dmetal"].contains(pc.backend))
                    Toggle(L("Async Shader Compile (DXVK_ASYNC, DXVK only)", "셰이더 비동기 컴파일 (DXVK_ASYNC, DXVK 전용)"), isOn: $pc.dxvkAsync).disabled(!["auto", "dxvk"].contains(pc.backend))
                    Toggle(L("Performance Overlay (Metal HUD: FPS & GPU)", "성능 표시 (Metal HUD: FPS·GPU)"), isOn: $pc.hud)
                    HStack(spacing: 10) {
                        Button(pc.d3dmetalReady
                               ? L("Re-import Apple GPTK (D3DMetal)", "Apple GPTK (D3DMetal) 다시 가져오기")
                               : L("Import Apple GPTK (D3DMetal) DMG (Optional · DX12)", "Apple GPTK (D3DMetal) DMG 가져오기 (선택 · DX12용)")) {
                            pc.importGPTK()
                        }.disabled(pc.busy != nil || !pc.engineReady)
                        if pc.d3dmetalReady { Text(L("Installed", "설치됨")).font(.caption).foregroundStyle(.green) }
                    }
                    Text(L("Open-source DXMT, DXVK, and MoltenVK work out of the box for DX9–11. For DirectX 12, import an official Apple Game Porting Toolkit DMG downloaded from Apple Developer.",
                           "기본 탑재된 오픈소스 DXMT·DXVK·MoltenVK만으로 DX9~11 게임이 동작합니다. DirectX 12 지원이 필요하면 Apple Developer에서 받은 공식 GPTK DMG를 선택해 추가할 수 있습니다."))
                        .font(.caption).foregroundStyle(.secondary)
                    Button(L("Open Per-App Overrides (profiles.json)", "프로그램별 설정 파일 열기 (profiles.json)")) {
                        if !FileManager.default.fileExists(atPath: profilesFile) {
                            try? "{\n  \"example.exe\": { \"graphics\": \"dxvk\", \"args\": \"\" }\n}\n".write(toFile: profilesFile, atomically: true, encoding: .utf8)
                        }
                        NSWorkspace.shared.open(URL(fileURLWithPath: profilesFile))
                    }
                }
                Section(L("Performance, Display & Locale", "성능·화면·언어")) {
                    Toggle(L("MSync (CPU sync acceleration, recommended)", "MSync (CPU 동기화 가속, 권장)"), isOn: $pc.msync)
                    Toggle(L("High-DPI Retina Mode (auto MetalFX upscaling for DX11)", "고해상도 모드 (레티나 선명, DX11 게임은 MetalFX 자동 업스케일링)"), isOn: $pc.retina)
                    Picker(L("Frame Rate Cap (thermals & battery)", "프레임 상한 (발열·배터리 절약)"), selection: $pc.fpsCap) {
                        Text(L("Unlimited", "제한 없음")).tag(0)
                        Text("30 FPS").tag(30)
                        Text(L("60 FPS (Recommended)", "60 FPS (권장)")).tag(60)
                        Text("90 FPS").tag(90)
                        Text("120 FPS").tag(120)
                    }
                    Text(L("Applies to DXMT and DXVK backends (for D3DMetal, use in-game frame limiters).",
                           "프레임 상한은 DXMT·DXVK 백엔드에 적용됩니다(D3DMetal 게임은 게임 내 설정 사용)."))
                        .font(.caption).foregroundStyle(.secondary)
                    Picker(L("Default Locale", "기본 언어 (로케일)"), selection: $pc.defaultLocale) {
                        Text(L("System Default", "기본 (macOS 설정)")).tag("default")
                        Text(L("Japanese (Shift-JIS · JP-only PC)", "일본어 (Shift-JIS · 일본 게임 전용 PC)")).tag("ja_JP.UTF-8")
                        Text(L("Korean (ko_KR.UTF-8)", "한국어 (ko_KR.UTF-8)")).tag("ko_KR.UTF-8")
                        Text(L("English (en_US.UTF-8)", "영어 (en_US.UTF-8)")).tag("en_US.UTF-8")
                    }
                }
                Section(L("Compatibility & Anti-Tamper", "호환성·안티탬퍼")) {
                    Toggle(L("Advertise AVX / AVX2 CPU Extensions (ROSETTA_ADVERTISE_AVX, recommended)", "AVX / AVX2 CPU 확장 노출 (ROSETTA_ADVERTISE_AVX, 권장)"), isOn: $pc.advertiseAVX)
                    Toggle(L("32-bit Large Address Aware 4 GB (prevents modded/legacy crashes)", "32비트 대용량 메모리 4GB 허용 (구형·모드 게임 충돌 방지)"), isOn: $pc.largeAddress)
                    Toggle(L("Hide Wine Environment (bypass user-mode launcher checks)", "Wine 환경 숨김 (유저모드 안티탬퍼·런처 탐지 회피)"), isOn: $pc.hideWine)
                    Text(L("AVX/AVX2 is required by modern titles and Unreal Engine 5. Hide Wine suppresses wine_get_version exports for some user-mode launchers; kernel anti-cheat drivers cannot be bypassed.",
                           "AVX/AVX2는 최신 게임·UE5 실행에 필요합니다. Wine 환경 숨김은 wine_get_version 등 탐지 심볼을 숨기며(일부 유저모드 런처에 유효), 커널 드라이버 안티치트는 우회할 수 없습니다."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section(L("Keyboard & Gamepad", "키보드·게임패드")) {
                    Toggle(L("Map ⌘ Command to Ctrl", "⌘ Command 를 Ctrl 로 매핑"), isOn: $pc.cmdIsCtrl)
                    Toggle(L("Map ⌥ Option to Alt", "⌥ Option 을 Alt 로 매핑"), isOn: $pc.optIsAlt)
                    Toggle(L("Game Keyboard Mode (IME-free WASD regardless of input source)", "게임 키보드 모드 (한/영 전환 없이 WASD·영문키 항상 동작)"), isOn: $pc.noIME)
                    Text(L("Ctrl/Alt shortcuts, Esc, Tab, arrow keys, and 3D cursor-locked games automatically bypass CJK IME. Enable this (or per-app in the Inspector) if windowed 2D games intercept WASD.",
                           "Ctrl/Alt 단축키·Esc·Tab·화살표·커서 고정 3D 게임은 한글 입력 상태에서도 자동 동작합니다. 창 모드 2D 게임에서 WASD가 한글로 입력될 때 켜거나 프로그램 우클릭 메뉴에서 개별 지정하십시오."))
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle(L("Single Gamepad Input (SDL2 only, prevents duplicate presses)", "게임패드 중복 입력 방지 (SDL2 단독, 권장)"), isOn: $pc.singleGamepad)
                    Text(L("Disables raw macOS IOHID to prevent double button events alongside SDL2. Disable only if a specialty flightstick/wheel is not detected.",
                           "macOS IOHID와 SDL2 중복 인식으로 인한 버튼 이중 입력을 방지합니다. 특수 조이스틱이 인식되지 않을 때만 해제하십시오."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section(L("Custom Environment Variables (NAME=VALUE per line)", "사용자 지정 환경 변수 (한 줄에 이름=값)")) {
                    TextEditor(text: $pc.customEnv).font(.system(.body, design: .monospaced)).frame(minHeight: 80)
                }
            }.formStyle(.grouped)
            Divider()
            HStack {
                Text(L("Saving restarts the PC; changes apply on the next launch.",
                       "저장 시 실행 중인 Windows 프로그램이 종료되며, 다음 실행부터 변경 사항이 적용됩니다."))
                    .foregroundStyle(.secondary).font(.caption)
                Spacer()
                Button(L("Save Settings", "설정 저장")) { pc.saveGraphicsAsking() }
                    .keyboardShortcut("s").buttonStyle(.borderedProminent).disabled(pc.busy != nil || !pc.engineReady)
            }.padding(.horizontal, 16).padding(.vertical, 10)
        }
        .alert(L("Close Running Programs?", "실행 중인 프로그램 종료 확인"), isPresented: $pc.confirmSave) {
            Button(L("Close & Save", "종료 후 저장"), role: .destructive) { pc.saveGraphics() }
            Button(L("Cancel", "취소"), role: .cancel) {}
        } message: { Text(L("Closing to apply settings: \(pc.running.joined(separator: ", "))", "설정 적용을 위해 다음 프로그램을 종료합니다: \(pc.running.joined(separator: ", "))")) }
    }
}

struct CompatTab: View {
    @EnvironmentObject var pc: PC
    @State var picked: Set<String> = []
    @State var custom = ""

    private var presets: [(title: String, note: String, verbs: [String])] {
        [
            (L("Game Essentials", "게임 기본 세트"), L("VC++ · DX9 · Shader Compiler · Audio · CJK Fonts", "VC++ · DX9 · 셰이더 · 오디오 · 한중일 글꼴"), ["vcrun2022", "d3dx9", "d3dcompiler_47", "xact", "cjkfonts"]),
            (L("Video & Cutscene Codecs", "동영상·컷신 코덱"), L("Fixes black screens in intros and cutscenes", "오프닝·컷신 검은 화면 해결"), ["directshow", "lavfilters", "mf"]),
            (L("Fix Garbled Fonts", "글꼴 깨짐 해결"), L("Fixes Korean/Japanese missing glyphs (□□)", "한글·일본어 □□ 표시 해결"), ["cjkfonts", "fakejapanese", "corefonts"]),
        ]
    }

    private var customVerbs: [String] {
        custom.split(separator: " ").map(String.init)
    }

    private var totalSelectedCount: Int {
        picked.count + customVerbs.count
    }

    private var allVerbIDs: [String] { verbGroups.flatMap { $0.1.map(\.id) } }
    private var installedListedCount: Int { allVerbIDs.filter { pc.installed.contains($0) }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(L("Install Only When Needed", "필요한 경우에만 설치")).font(.headline)
                    Text(L("Installed \(installedListedCount) / \(allVerbIDs.count)", "설치·적용됨 \(installedListedCount) / \(allVerbIDs.count)"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(Color.green.opacity(0.14)))
                    Spacer()
                    if cabextractBin == nil {
                        Text(L("winetricks built-in · cabextract optional (brew install cabextract)", "winetricks 자동 내장 · cabextract 선택(brew install cabextract)"))
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(L("Auto-snapshot created before install", "설치 시 자동 스냅샷 저장")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(L("Most programs run without extra patches. If you hit launch errors, black cutscenes, missing sound, or garbled text (□□), pick a preset or individual items below and click [Install Selected].",
                       "대부분의 프로그램은 패치 없이 바로 실행됩니다. 실행 오류, 컷신 검은 화면, 소리 누락, 글자 깨짐(□□)이 발생할 때 아래 추천 세트를 고르거나 필요한 항목만 체크한 뒤 하단 [선택 항목 설치]를 누르십시오."))
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach(presets, id: \.title) { preset in
                        let remaining = preset.verbs.filter { !pc.installed.contains($0) }
                        Button {
                            picked.formUnion(remaining.isEmpty ? preset.verbs : remaining)
                        } label: {
                            HStack(spacing: 4) {
                                Text(preset.title)
                                Text(remaining.isEmpty ? L("Installed", "설치됨") : "+\(remaining.count)")
                                    .font(.caption2)
                                    .foregroundStyle(remaining.isEmpty ? .green : .secondary)
                            }
                        }
                        .help(preset.note)
                        .disabled(pc.busy != nil || !pc.engineReady)
                    }
                    Spacer()
                    if !picked.isEmpty {
                        Button(L("Clear Selection", "선택 해제")) { picked.removeAll() }.controlSize(.small)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Color(nsColor: .controlBackgroundColor))
            Divider()
            List {
                ForEach(verbGroups, id: \.0) { g in
                    Section(g.0) {
                        ForEach(g.1) { v in
                            let isDone = pc.installed.contains(v.id)
                            let isWinVer = ["win11", "win10", "win7"].contains(v.id)
                            Toggle(isOn: Binding(get: { picked.contains(v.id) },
                                                 set: { if $0 { picked.insert(v.id) } else { picked.remove(v.id) } })) {
                                HStack(spacing: 6) {
                                    Text(v.title)
                                    if isDone {
                                        Label(isWinVer ? L("Active", "현재 적용됨") : L("Installed", "설치됨"), systemImage: "checkmark.circle.fill")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.green)
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(Capsule().fill(Color.green.opacity(0.14)))
                                    }
                                    Spacer()
                                    Text(v.note).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            Divider()
            HStack(spacing: 10) {
                Text(totalSelectedCount > 0 ? L("Selected: \(totalSelectedCount)", "선택됨: \(totalSelectedCount)개") : L("Select items to install.", "설치할 항목을 선택하십시오."))
                    .font(.caption).foregroundStyle(totalSelectedCount > 0 ? .primary : .secondary)
                TextField(L("Custom winetricks verb (e.g., vcrun2013)", "winetricks 항목 직접 입력 (예: vcrun2013)"), text: $custom)
                    .textFieldStyle(.roundedBorder)
                Button(totalSelectedCount > 0 ? L("Install Selected (\(totalSelectedCount))", "선택 항목 설치 (\(totalSelectedCount))") : L("Install Selected", "선택 항목 설치")) {
                    pc.installVerbs(Array(picked).sorted() + customVerbs)
                    picked = []; custom = ""
                }
                .buttonStyle(.borderedProminent)
                .disabled(pc.busy != nil || !pc.engineReady || totalSelectedCount == 0)
            }.padding(.horizontal, 16).padding(.vertical, 10)
        }
    }
}

struct SnapTab: View {
    @EnvironmentObject var pc: PC
    @State var name = ""
    // one dialog, bound to the snapshot it was opened for; rows are locked while it is open
    enum Ask: Identifiable { case restore(String), delete(String); var id: String { "\(self)" } }
    @State var ask: Ask? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Instant APFS Snapshots & Rollback", "시스템 상태 저장 및 복구")).font(.headline)
                Text(L("Save the current PC state before major installs or patches and roll back in seconds if anything breaks. Uses APFS copy-on-write (near-zero extra disk usage); running Windows programs close during snapshot/restore.",
                       "대규모 게임·패치 설치 전에 현재 상태를 저장해 두면 문제 발생 시 즉시 이전 상태로 복구할 수 있습니다. APFS 복제 방식으로 추가 용량을 거의 차지하지 않으며, 생성·복구 시 실행 중인 Windows 프로그램은 종료됩니다."))
                    .foregroundStyle(.secondary).font(.caption)
            }
            HStack {
                TextField(L("Snapshot name (optional, e.g., before-patch)", "스냅샷 이름 (선택, 예: 게임 설치 전)"), text: $name)
                    .textFieldStyle(.roundedBorder)
                Button(L("Create Snapshot", "스냅샷 생성")) { pc.takeSnapshot(name); name = "" }
                    .buttonStyle(.borderedProminent)
                    .disabled(pc.busy != nil || !pc.engineReady || pc.pcs.isEmpty)
            }
            if pc.snapshots.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "camera.macro").font(.system(size: 28)).foregroundStyle(.secondary)
                    Text(L("No snapshots saved yet.", "저장된 스냅샷이 없습니다.")).font(.callout).foregroundStyle(.secondary)
                    Text(L("Enter an optional label above and click [Create Snapshot] to capture the current state.",
                           "위 입력란에 이름을 적거나 비워 둔 채 [스냅샷 생성]을 누르면 현재 시점이 기록됩니다."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
            } else {
                List(pc.snapshots, id: \.self) { s in
                    HStack {
                        Image(systemName: "camera.macro")
                        Text(s)
                        Spacer()
                        Button(L("Restore", "복구")) { if ask == nil { ask = .restore(s) } }.disabled(pc.busy != nil || ask != nil)
                        Button(role: .destructive) { if ask == nil { ask = .delete(s) } } label: { Image(systemName: "trash") }
                            .disabled(pc.busy != nil || ask != nil)
                    }
                }
            }
        }
        .padding()
        .alert(askTitle, isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), presenting: ask) { a in
            switch a {
            case .restore(let s): Button(L("Restore", "복구"), role: .destructive) { pc.restoreSnapshot(s) }
            case .delete(let s): Button(L("Delete", "삭제"), role: .destructive) { pc.deleteSnapshot(s) }
            }
            Button(L("Cancel", "취소"), role: .cancel) {}.keyboardShortcut(.defaultAction) // Return must never delete
        } message: { a in
            switch a {
            case .restore(let s): Text(L("\(s)\nShuts down the current PC and replaces it with this snapshot. Create a snapshot first if you want to keep the current state.", "\(s)\n현재 Windows PC를 종료하고 선택한 스냅샷 상태로 덮어씁니다. 현재 상태를 보존하려면 먼저 새 스냅샷을 생성하십시오."))
            case .delete(let s): Text(L("\(s)\nMoves the selected snapshot to the Trash.", "\(s)\n선택한 스냅샷을 휴지통으로 이동합니다."))
            }
        }
    }
}

extension SnapTab {
    var askTitle: String {
        if case .restore = ask { return L("Restore Snapshot?", "스냅샷 복구 확인") }
        return L("Delete Snapshot?", "스냅샷 삭제 확인")
    }
}

struct ResourceTab: View {
    @EnvironmentObject var pc: PC
    private let host = Resources.hostSummary()
    var body: some View {
        Form {
            Section(L("Live Hardware Resources (Current PC)", "실시간 하드웨어 자원 (이 컴퓨터)")) {
                HStack {
                    Text(L("Mac Hardware", "맥 하드웨어"))
                    Spacer()
                    Text(L("\(host.cpuCores) CPU Cores · \(host.totalRAMGB) GB RAM", "CPU \(host.cpuCores)코어 · 메모리 \(host.totalRAMGB) GB")).foregroundStyle(.secondary)
                }
                HStack {
                    Text(L("Engine State", "엔진 상태"))
                    Spacer()
                    if pc.usage.processCount == 0 {
                        Text(L("Stopped (Sleeping · 0 MB RAM)", "꺼짐 (절전 · 메모리 0 MB)")).foregroundStyle(.green)
                    } else if pc.running.isEmpty {
                        Text(L("Warm Standby · \(Resources.formatRAM(pc.usage.totalRAMMB)) (\(pc.usage.processCount) procs)", "대기 예열 중 · 메모리 \(Resources.formatRAM(pc.usage.totalRAMMB)) (프로세스 \(pc.usage.processCount)개)"))
                            .foregroundStyle(.secondary)
                    } else {
                        Text(String(format: L("Running · %@ · CPU %.0f%% (%d procs)", "실행 중 · 메모리 %@ · CPU %.0f%% (프로세스 %d개)"),
                                    Resources.formatRAM(pc.usage.totalRAMMB), pc.usage.totalCPU, pc.usage.processCount))
                    }
                }
                if !pc.usage.apps.isEmpty {
                    ForEach(pc.usage.apps) { app in
                        HStack {
                            Text(app.name).font(.callout)
                            Spacer()
                            Text(String(format: "%@ · CPU %.0f%%", Resources.formatRAM(app.ramMB), app.cpu))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                HStack {
                    Picker(L("Auto-Sleep When Idle", "유휴 자동 절전"), selection: $pc.idleSleepMinutes) {
                        Text(L("Off", "끔")).tag(0)
                        Text(L("5 min", "5분")).tag(5)
                        Text(L("10 min (Recommended)", "10분 (권장)")).tag(10)
                        Text(L("30 min", "30분")).tag(30)
                    }
                    Spacer()
                    Button(L("Sleep Now", "지금 절전")) { pc.sleepNow() }
                        .disabled(pc.busy != nil || !pc.running.isEmpty || pc.usage.processCount == 0)
                    Button { pc.refreshRunning(); pc.refreshStorage() } label: { Image(systemName: "arrow.clockwise") }
                        .help(L("Refresh Resources", "자원 새로고침")).disabled(pc.busy != nil)
                }
                Text(L("Automatically stops background Wine services after the configured idle time to save memory and battery.",
                       "실행 중인 Windows 프로그램이 없는 상태가 지정 시간 이상 지속되면 백그라운드 엔진을 자동 종료해 메모리와 배터리를 절약합니다."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Disk & Cache Cleanup", "디스크·캐시 정리")) {
                HStack {
                    Text(L("macOS Free Space", "macOS 여유 공간"))
                    Spacer()
                    Text(String(format: "%.1f GB", pc.freeGB))
                        .foregroundStyle(pc.freeGB < 15 ? .orange : .secondary)
                }
                HStack {
                    Text(L("Current PC Usage (C: Drive · \(pc.storage.snapshotCount) snapshots)", "현재 PC 사용량 (C 드라이브 · 스냅샷 \(pc.storage.snapshotCount)개)"))
                    Spacer()
                    Text(pc.storageLoading ? L("Calculating…", "계산 중…") : Resources.formatBytes(pc.storage.pcBytes))
                        .foregroundStyle(.secondary)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Shader & Video Caches", "셰이더·영상 캐시"))
                        Text(L("DXMT/DXVK shader caches and GStreamer registry (rebuilt automatically)", "DXMT·DXVK 셰이더 및 GStreamer 레지스트리 (정리해도 다음 실행 시 자동 재생성)")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Resources.formatBytes(pc.storage.cacheBytes)).foregroundStyle(.secondary)
                    Button(L("Clear", "비우기")) { pc.clearCaches() }
                        .disabled(pc.busy != nil || !pc.running.isEmpty || pc.storage.cacheBytes == 0)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Temporary Installer Files", "임시 설치 파일"))
                        Text(L("C:\\windows\\temp (including winetricks cache) and C:\\설치 파일", "C:\\windows\\temp (winetricks 캐시 포함) 및 C:\\설치 파일")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Resources.formatBytes(pc.storage.tempBytes)).foregroundStyle(.secondary)
                    Button(L("Clear", "비우기")) { pc.clearTempFiles() }
                        .disabled(pc.busy != nil || !pc.running.isEmpty || pc.storage.tempBytes == 0)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Run Logs", "실행 기록 (로그)"))
                        Text(L("Past .log files used for crash diagnosis", "오류 진단에 사용된 과거 .log 파일")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Resources.formatBytes(pc.storage.logBytes)).foregroundStyle(.secondary)
                    Button(L("Clear", "비우기")) { pc.clearRunLogs() }
                        .disabled(pc.busy != nil || pc.storage.logBytes == 0)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { pc.refreshRunning(); pc.refreshStorage() }
    }
}

struct Root: View {
    @EnvironmentObject var pc: PC
    @State var newName = ""
    @State var asking: Ask? = nil
    @State var confirmUpdate = false
    enum Ask: Identifiable { case create, delete; var id: Self { self } }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker(L("PC", "컴퓨터"), selection: Binding(get: { pc.current }, set: { pc.switchPC($0) })) {
                    ForEach(pc.pcs, id: \.self) { Text($0).tag($0) }
                }.frame(maxWidth: 230).disabled(pc.busy != nil)
                Button { newName = ""; asking = .create } label: { Label(L("New PC", "새 컴퓨터"), systemImage: "plus") }.disabled(pc.busy != nil || !pc.engineReady)
                Button(role: .destructive) { asking = .delete } label: { Label(L("Delete PC", "다른 컴퓨터 삭제"), systemImage: "trash") }
                    .disabled(pc.busy != nil || pc.pcs.count < 2)
                Spacer()
                if let upd = pc.availableAppUpdate {
                    Button {
                        if EngineManager.canSelfUpdate() && upd.zipURL != nil { confirmUpdate = true }
                        else if let url = URL(string: upd.releaseURL) { NSWorkspace.shared.open(url) }
                    } label: {
                        Label(L("Update v\(upd.latestVersion)", "v\(upd.latestVersion) 업데이트"), systemImage: "arrow.up.circle.fill")
                    }.controlSize(.small).buttonStyle(.borderedProminent).disabled(pc.busy != nil)
                }
                Menu {
                    Button(L("System Default", "시스템 기본")) { pc.language = .system }
                    Button("English") { pc.language = .en }
                    Button("한국어") { pc.language = .ko }
                } label: {
                    Label(pc.language == .en ? "EN" : (pc.language == .ko ? "한국어" : (L10n.isKorean ? "Auto·한" : "Auto·EN")), systemImage: "globe")
                }.fixedSize().controlSize(.small).help(L("Switch UI Language (English / Korean)", "UI 언어 전환 (English / 한국어)"))
            }.padding(.horizontal).padding(.top, 10)
            HStack(spacing: 6) {
                CapabilityPill(
                    icon: "cpu",
                    text: pc.engineReady
                        ? (pc.d3dmetalReady ? L("Wine 10 · PE Auto-Routing (DXMT · D3DMetal)", "Wine 10 · PE 자동 라우팅 (DXMT · D3DMetal)") : L("Wine 10 · PE Auto-Routing (DXMT)", "Wine 10 · PE 자동 라우팅 (DXMT)"))
                        : L("Liquor Engine Not Installed", "Liquor 엔진 미설치"),
                    tint: pc.engineReady ? .accentColor : .orange
                )
                if pc.engineUpdateAvailable {
                    Button(L("Update Engine (\(EngineManager.engineVersion))", "엔진 업데이트 (\(EngineManager.engineVersion))")) {
                        pc.downloadEngine()
                    }.controlSize(.mini).buttonStyle(.bordered).disabled(pc.busy != nil)
                }
                CapabilityPill(
                    icon: pc.isolated ? "lock.shield" : "exclamationmark.shield",
                    text: pc.isolated ? L("Downloads-Only Isolation (D:)", "다운로드(D:) 전용 격리") : L("Isolation Pending", "폴더 격리 대기"),
                    tint: pc.isolated ? .green : .orange
                )
                CapabilityPill(icon: "keyboard", text: L("CJK IME · Game Keyboard", "한글 IME · 게임 키보드"), tint: .secondary)
                if pc.screenShare {
                    CapabilityPill(icon: "display.2", text: L("Screens · AirPlay Mode", "화면 공유·AirPlay 모드"), tint: .green)
                } else if let extName = pc.externalDisplayName {
                    CapabilityPill(icon: "display.2", text: extName, tint: .blue)
                }
                if pc.advertiseAVX {
                    CapabilityPill(icon: "bolt", text: "AVX2", tint: .secondary)
                }
                CapabilityPill(icon: "camera.macro", text: L("\(pc.snapshots.count) APFS Snapshots", "APFS 스냅샷 \(pc.snapshots.count)개"), tint: .secondary)
                Spacer()
            }.padding(.horizontal).padding(.top, 6)
            TabView {
                DesktopTab().tabItem { Text(L("Programs", "프로그램")) }
                GraphicsTab().tabItem { Text(L("Graphics", "그래픽")) }
                CompatTab().tabItem { Text(L("Patches", "호환성 패치")) }
                ResourceTab().tabItem { Text(L("Resources", "자원·정리")) }
                SnapTab().tabItem { Text(L("Snapshots", "스냅샷")) }
            }.padding(.top, 6)
            Divider()
            HStack(alignment: .top) {
                if let b = pc.busy { ProgressView().controlSize(.small); Text(b).font(.caption) }
                ScrollViewReader { r in
                    ScrollView {
                        Text(pc.log.suffix(200).joined(separator: "\n")).font(.system(size: 10, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled).id("end")
                    }.onChange(of: pc.log.count) { r.scrollTo("end", anchor: .bottom) }
                }
            }.frame(height: 70).padding(.horizontal, 10).padding(.vertical, 4)
        }
        .frame(minWidth: 860, minHeight: 580)
        .sheet(item: $asking) { a in
            switch a {
            case .create: NewPCSheet(name: $newName) { pc.createPC($0); asking = nil } cancel: { asking = nil }
            case .delete: DeletePCSheet(names: pc.pcs.filter { $0 != pc.current }) { pc.deletePC($0); asking = nil } cancel: { asking = nil }
            }
        }
        .alert(L("Update to Liquor v\(pc.availableAppUpdate?.latestVersion ?? "")?", "Liquor v\(pc.availableAppUpdate?.latestVersion ?? "") 업데이트"), isPresented: $confirmUpdate) {
            Button(L("Update & Restart", "업데이트 후 재시작")) {
                if let upd = pc.availableAppUpdate { pc.installAppUpdate(upd) }
            }
            Button(L("Open Release Notes", "릴리스 노트 보기")) {
                if let s = pc.availableAppUpdate?.releaseURL, let url = URL(string: s) { NSWorkspace.shared.open(url) }
            }
            Button(L("Cancel", "취소"), role: .cancel) {}
        } message: {
            Text(L("Downloads the official GitHub Release, verifies SHA-256 and code signature, replaces Liquor.app (previous version moved to Trash), and restarts automatically.",
                   "GitHub Releases에서 공식 파일을 내려받아 SHA-256·서명을 검증한 뒤 Liquor.app을 교체하고 자동으로 재시작합니다(기존 앱은 휴지통으로 이동)."))
        }
        .onAppear {
            if !pc.engineReady { pc.say(L("Liquor Engine not installed — click [Download & Install Liquor Engine] to begin.", "Liquor 엔진 미설치 — [Liquor 엔진 자동 다운로드·설치]를 눌러 시작하십시오.")) }
            else if !FileManager.default.fileExists(atPath: "\(bottle)/drive_c") { pc.say(L("No Windows PC found — click [Create First Windows PC] to begin.", "생성된 Windows PC가 없습니다. [첫 Windows PC 생성]을 눌러 시작하십시오.")) }
        }
    }
}

@main
struct LiquorApp: App {
    @StateObject var pc = PC()
    init() { if CommandLine.arguments.contains("--selftest") { selfTest() } }
    var body: some Scene {
        Window(isTestMode ? "Liquor — Test Mode" : "Liquor", id: "main") { Root().environmentObject(pc) }
    }
}

struct NewPCSheet: View {
    @Binding var name: String
    let create: (String) -> Void, cancel: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Create New PC", "새 컴퓨터 생성")).font(.headline)
            Text(L("Creates an isolated Windows environment (takes 1–2 minutes) with its own drive, settings, and snapshots.",
                   "독립된 Windows 환경을 새로 생성합니다(약 1~2분 소요). 기존 컴퓨터의 프로그램·설정과 분리되어 관리됩니다."))
                .font(.callout).foregroundStyle(.secondary)
            TextField(L("Name (e.g., Gaming)", "이름 (예: 게임용)"), text: $name)
            HStack { Spacer(); Button(L("Cancel", "취소"), action: cancel).keyboardShortcut(.cancelAction)
                Button(L("Create", "생성")) { create(name) }.keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty) }
        }.padding(20).frame(width: 420)
    }
}

struct DeletePCSheet: View {
    let names: [String]
    let delete: (String) -> Void, cancel: () -> Void
    @State var pick = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Delete PC", "컴퓨터 삭제")).font(.headline)
            Text(L("Moves the selected PC and its snapshots to the Trash. The active PC cannot be deleted.",
                   "선택한 컴퓨터와 연결된 스냅샷을 휴지통으로 이동합니다. 현재 선택된 컴퓨터는 삭제할 수 없습니다."))
                .font(.callout).foregroundStyle(.secondary)
            Picker(L("PC to Delete", "삭제 대상"), selection: $pick) { Text(L("Select", "선택")).tag(""); ForEach(names, id: \.self) { Text($0).tag($0) } }
            HStack { Spacer(); Button(L("Cancel", "취소"), action: cancel).keyboardShortcut(.defaultAction)   // Return must never delete
                Button(L("Move to Trash", "휴지통으로 이동"), role: .destructive) { delete(pick) }.disabled(pick.isEmpty) }
        }.padding(20).frame(width: 420)
    }
}
