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
    @Published var savedScreenShare = false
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

    func reload(reloadSettings: Bool = true) {
        engineReady = EngineManager.isEngineInstalled()
        d3dmetalReady = EngineManager.isD3DMetalInstalled()
        engineUpdateAvailable = EngineManager.isEngineUpdateAvailable()
        isolated = !isolationPending(prefix: bottle)
        pcs = pcNames()
        current = pcName
        prepareEngine()
        try? FileManager.default.createDirectory(atPath: snapDir, withIntermediateDirectories: true)
        if reloadSettings {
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
            savedScreenShare = screenShare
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
        }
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
                let targetExe = isLnk ? PC.exeName(full) : (isDesktopExe ? (f as NSString).lastPathComponent : nil)
                if isClutterAppShortcut(relativePath: f, targetExe: targetExe) { continue }
                let name = ((f as NSString).lastPathComponent as NSString).deletingPathExtension
                if !seen.insert(name.lowercased()).inserted { continue }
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
                    if let d = hit.diagnosis.detail { self.say(L("   Detail: \(d)", "   안내: \(d)")) }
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
        guard !pcs.isEmpty else { say(L("✗ Create a Windows PC first.", "✗ 먼저 Windows PC를 생성하십시오.")); return }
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
        var all: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: profilesFile) {
            guard let raw = FileManager.default.contents(atPath: profilesFile),
                  let parsed = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] else {
                say(L("✗ profiles.json is invalid JSON; fix it before changing per-app overrides.", "✗ profiles.json 형식이 손상되어 개별 설정을 덮어쓰지 않았습니다."))
                return nil
            }
            all = parsed
        }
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
    func job(_ title: String, reloadSettings: Bool = false, _ work: @escaping @Sendable () throws -> Void, then: (@MainActor () -> Void)? = nil) {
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
                if err == nil, let then { then() } else { self.reload(reloadSettings: reloadSettings) }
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
            try writeShims(prefix: prefix)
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
        job(L("Save Graphics & Input Settings", "그래픽·키보드 설정 저장"), reloadSettings: true) {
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
    func restoreSnapshot(_ name: String) { let s = snaps; job(L("Restore Snapshot: \(name)", "스냅샷 복구: \(name)"), reloadSettings: true) { try s.restore(name) } }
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

extension AppPreflight: Identifiable {
    var id: String { sourcePath }
}

extension Notification.Name {
    static let liquorToggleLogDrawer = Notification.Name("io.github.hgoing.liquor.toggleLogDrawer")
}

struct Root: View {
    @EnvironmentObject var pc: PC
    @State private var section: NavSection = .programs
    @State private var searchQuery = ""
    @State private var inspectorOpen = true
    @SceneStorage("logDrawerOpen") private var logDrawerOpen = false
    @State private var pickedVerbs: Set<String> = []
    @State private var compatCustom = ""
    @State private var compatFilter = ""
    @State private var snapshotName = ""
    @State private var newName = ""
    @State private var asking: Ask? = nil
    @State private var confirmUpdate = false
    @State private var confirmShutdown = false
    @State private var confirmRestart = false
    @State private var confirmTheme = false

    enum Ask: Identifiable { case create, delete; var id: Self { self } }

    private var windowSubtitle: String {
        if !pc.engineReady { return L("Engine Not Installed", "엔진 미설치") }
        if !pc.running.isEmpty { return L("Running \(pc.running.count)", "실행 중 \(pc.running.count)개") }
        if pc.usage.processCount > 0 { return L("Warm Standby", "대기 예열") }
        return L("Sleeping", "절전")
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(
                selection: $section,
                onNewPC: { newName = ""; asking = .create },
                onDeletePC: { asking = .delete },
                onConfirmUpdate: { confirmUpdate = true },
                onConfirmRestart: { if pc.running.isEmpty { pc.reboot() } else { confirmRestart = true } },
                onConfirmShutdown: { confirmShutdown = true }
            )
            .navigationSplitViewColumnWidth(min: 196, ideal: 216, max: 256)
        } detail: {
            VStack(spacing: 0) {
                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                StatusFooterAndDrawer(logOpen: $logDrawerOpen)
            }
            .navigationTitle(isTestMode ? "\(pc.current) — Test Mode" : pc.current)
            .navigationSubtitle(windowSubtitle)
            .toolbar { toolbarItems }
            .inspector(isPresented: $inspectorOpen) {
                inspectorContent
                    .inspectorColumnWidth(min: 264, ideal: 292, max: 336)
            }
        }
        .frame(minWidth: 920, minHeight: 600)
        .sheet(item: $asking) { a in
            switch a {
            case .create:
                NewPCSheet(name: $newName) { pc.createPC($0); asking = nil } cancel: { asking = nil }
            case .delete:
                DeletePCSheet(names: pc.pcs.filter { $0 != pc.current }) { pc.deletePC($0); asking = nil } cancel: { asking = nil }
            }
        }
        .sheet(item: $pc.adhocPreflight) { pf in
            PreflightSheet(preflight: pf) {
                pc.adhocPreflight = nil
                pc.launch(pf.sourcePath)
            } close: {
                pc.adhocPreflight = nil
            }
        }
        .alert(L("Shut Down \(pc.current)?", "\(pc.current) 종료 확인"), isPresented: $confirmShutdown) {
            Button(L("Shut Down", "종료"), role: .destructive) { pc.shutdown() }
            Button(L("Cancel", "취소"), role: .cancel) {}
        } message: {
            Text(L("All running Windows programs will close without saving.", "실행 중인 모든 Windows 프로그램이 저장 없이 종료됩니다."))
        }
        .alert(L("Restart \(pc.current)?", "\(pc.current) 다시 시작 확인"), isPresented: $confirmRestart) {
            Button(L("Restart", "다시 시작"), role: .destructive) { pc.reboot() }
            Button(L("Cancel", "취소"), role: .cancel) {}
        } message: {
            Text(L("Restarting will close running programs: \(pc.running.joined(separator: ", "))", "다시 시작하면 실행 중인 프로그램이 종료됩니다: \(pc.running.joined(separator: ", "))"))
        }
        .alert(L("Reapply Windows 11 Theme?", "윈도우 11 모양 다시 적용"), isPresented: $confirmTheme) {
            Button(L("Close & Apply", "종료 후 적용"), role: .destructive) {
                pc.job(L("Apply Windows 11 Theme", "윈도우 11 모양 적용")) { try applyWinLook() }
            }
            Button(L("Cancel", "취소"), role: .cancel) {}
        } message: {
            Text(L("Applying the theme restarts the PC and closes: \(pc.running.joined(separator: ", "))", "테마 적용을 위해 다음 프로그램을 종료합니다: \(pc.running.joined(separator: ", "))"))
        }
        .alert(L("Close Running Programs?", "실행 중인 프로그램 종료 확인"), isPresented: $pc.confirmSave) {
            Button(L("Close & Save", "종료 후 저장"), role: .destructive) { pc.saveGraphics() }
            Button(L("Cancel", "취소"), role: .cancel) {}
        } message: {
            Text(L("Closing to apply settings: \(pc.running.joined(separator: ", "))", "설정 적용을 위해 다음 프로그램을 종료합니다: \(pc.running.joined(separator: ", "))"))
        }
        .alert(L("Import Game Folder?", "게임 폴더 가져오기"), isPresented: Binding(get: { pc.pendingFolderImport != nil }, set: { if !$0 { pc.pendingFolderImport = nil } })) {
            Button(L("Clone & Launch", "복제 후 실행")) { if let p = pc.pendingFolderImport { pc.importFolderAndLaunch(p) } }
            Button(L("Cancel", "취소"), role: .cancel) { pc.pendingFolderImport = nil }
        } message: {
            let folder = pc.pendingFolderImport.map { (($0 as NSString).deletingLastPathComponent as NSString).lastPathComponent } ?? ""
            Text(L("Game data/DLLs sit alongside this executable.\nAPFS-clone '\(folder)' into C:\\Games (instant, minimal extra space), pin it, and launch?",
                   "실행 파일과 같은 폴더에 게임 데이터/DLL이 있습니다.\n'\(folder)' 폴더를 C:\\Games로 APFS 복제(즉시 완료·추가 용량 거의 없음)한 뒤 실행하고 목록에 고정합니다."))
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
        .onReceive(NotificationCenter.default.publisher(for: .liquorToggleLogDrawer)) { _ in
            logDrawerOpen.toggle()
        }
        .onAppear {
            if !pc.engineReady { pc.say(L("Liquor Engine not installed — click Download & Install Engine to begin.", "Liquor 엔진 미설치 — [엔진 자동 다운로드·설치]를 눌러 시작하십시오.")) }
            else if !FileManager.default.fileExists(atPath: "\(bottle)/drive_c") { pc.say(L("No Windows PC found — click Create First Windows PC to begin.", "생성된 Windows PC가 없습니다. [첫 Windows PC 생성]을 눌러 시작하십시오.")) }
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch section {
        case .programs:
            ProgramsView(query: $searchQuery, inspectorOpen: $inspectorOpen)
                .searchable(text: $searchQuery, placement: .toolbar, prompt: L("Search programs", "프로그램 검색"))
        case .graphics:
            GraphicsTab()
        case .patches:
            CompatTab(picked: $pickedVerbs, custom: $compatCustom, filter: $compatFilter)
        case .resources:
            ResourceTab()
        case .snapshots:
            SnapTab(name: $snapshotName)
        }
    }

    @ViewBuilder
    private var inspectorContent: some View {
        if section == .programs,
           let selPath = pc.selectedAppPath,
           let selItem = pc.apps.first(where: { $0.path == selPath }) {
            AppInspectorPanel(item: selItem, preflight: pc.preflights[selPath])
        } else {
            PCInspectorView()
        }
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                if let f = pickFile(["exe", "msi", "bat", "cmd"]) { pc.launch(f) }
            } label: {
                Label(L("Run…", "실행…"), systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .help(L("Run or install a Windows .exe, .msi, or .bat file", "Windows .exe, .msi, .bat 실행 또는 설치"))
            .disabled(pc.busy != nil || !pc.engineReady)

            Menu {
                Button { pc.installSteam() } label: {
                    Label(L("Install Steam", "Steam 설치"), systemImage: "gamecontroller")
                }
                Button {
                    if let f = pickFile(["exe"]) { pc.pin(f) }
                } label: {
                    Label(L("Pin Program…", "목록에 고정…"), systemImage: "pin")
                }
                Divider()
                Button {
                    if let f = pickFile(["exe", "lnk", "url"]) { pc.inspectExternalExe(f) }
                } label: {
                    Label(L("Preflight Inspect .exe…", ".exe 사전 점검…"), systemImage: "stethoscope")
                }
            } label: {
                Label(L("Install", "설치"), systemImage: "plus.app")
            }
            .disabled(pc.busy != nil || !pc.engineReady)

            Menu {
                Group {
                    Button(L("Open C: Drive", "C 드라이브 열기")) { NSWorkspace.shared.open(URL(fileURLWithPath: "\(bottle)/drive_c")) }
                    Button(L("Windows Explorer", "탐색기")) { wine(["explorer"]) }
                    Button(L("Task Manager", "작업 관리자")) { wine(["taskmgr"]) }
                    Button(L("Command Prompt", "명령 프롬프트")) { wine(["wineconsole", "cmd"]) }
                    Button(L("Control Panel", "제어판")) { wine(["control"]) }
                    Divider()
                    Button(L("Registry Editor", "레지스트리 편집기")) { wine(["regedit"]) }
                    Button(L("Wine Configuration (winecfg)", "호환 설정 (winecfg)")) { wine(["winecfg"]) }
                    Button(L("Reapply Windows 11 Theme", "윈도우 11 모양 다시 적용")) {
                        if pc.running.isEmpty {
                            pc.job(L("Apply Windows 11 Theme", "윈도우 11 모양 적용")) { try applyWinLook() }
                        } else {
                            confirmTheme = true
                        }
                    }
                }.disabled(pc.busy != nil || !pc.engineReady || pc.pcs.isEmpty)
                Divider()
                Button(L("Open Run Logs Folder", "실행 기록 폴더 열기")) {
                    try? FileManager.default.createDirectory(atPath: logDir, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(URL(fileURLWithPath: logDir))
                }
            } label: {
                Label(L("Windows Tools", "Windows 도구"), systemImage: "wrench.and.screwdriver")
            }

            Button {
                pc.reload(reloadSettings: false)
            } label: {
                Label(L("Refresh", "새로고침"), systemImage: "arrow.clockwise")
            }
            .help(L("Refresh programs and status", "프로그램 목록·상태 새로고침"))
            .disabled(pc.busy != nil)

            Button {
                inspectorOpen.toggle()
            } label: {
                Label(L("Inspector", "인스펙터"), systemImage: "sidebar.trailing")
            }
            .help(L("Show or hide Inspector", "인스펙터 열기·닫기"))
        }
    }
}

@main
struct LiquorApp: App {
    @StateObject var pc = PC()
    init() { if CommandLine.arguments.contains("--selftest") { selfTest() } }
    var body: some Scene {
        Window(isTestMode ? "Liquor — Test Mode" : "Liquor", id: "main") {
            Root().environmentObject(pc)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1060, height: 680)
        .commands {
            CommandGroup(after: .sidebar) {
                Button(L("Toggle Activity Log", "활동 로그 열기·닫기")) {
                    NotificationCenter.default.post(name: .liquorToggleLogDrawer, object: nil)
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            }
            CommandMenu(L("Windows Tools", "Windows 도구")) {
                Button(L("Open C: Drive", "C 드라이브 열기")) { NSWorkspace.shared.open(URL(fileURLWithPath: "\(bottle)/drive_c")) }
                    .disabled(pc.busy != nil || !pc.engineReady || pc.pcs.isEmpty)
                Button(L("Windows Explorer", "탐색기")) { wine(["explorer"]) }
                    .disabled(pc.busy != nil || !pc.engineReady || pc.pcs.isEmpty)
                Button(L("Task Manager", "작업 관리자")) { wine(["taskmgr"]) }
                    .disabled(pc.busy != nil || !pc.engineReady || pc.pcs.isEmpty)
                Button(L("Command Prompt", "명령 프롬프트")) { wine(["wineconsole", "cmd"]) }
                    .disabled(pc.busy != nil || !pc.engineReady || pc.pcs.isEmpty)
                Button(L("Control Panel", "제어판")) { wine(["control"]) }
                    .disabled(pc.busy != nil || !pc.engineReady || pc.pcs.isEmpty)
                Divider()
                Button(L("Registry Editor", "레지스트리 편집기")) { wine(["regedit"]) }
                    .disabled(pc.busy != nil || !pc.engineReady || pc.pcs.isEmpty)
                Button(L("Wine Configuration (winecfg)", "호환 설정 (winecfg)")) { wine(["winecfg"]) }
                    .disabled(pc.busy != nil || !pc.engineReady || pc.pcs.isEmpty)
                Divider()
                Button(L("Open Run Logs Folder", "실행 기록 폴더 열기")) {
                    try? FileManager.default.createDirectory(atPath: logDir, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(URL(fileURLWithPath: logDir))
                }
            }
        }
    }
}
