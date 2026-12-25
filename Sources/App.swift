// Liquor UI: each bottle (Wine prefix) is one Windows computer; its programs run as Mac windows.
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CryptoKit

struct AppItem: Identifiable, Hashable { let id: String; let name: String; let path: String; let pinned: Bool }
struct Verb: Identifiable { let id: String; let title: String; let note: String }

let verbGroups: [(String, [Verb])] = [
    ("게임 필수", [
        Verb(id: "vcrun2022", title: "Visual C++ 2015–2022", note: "대부분의 게임·프로그램이 요구"),
        Verb(id: "d3dx9", title: "DirectX 9 확장 (d3dx9)", note: "옛날 게임·야겜"),
        Verb(id: "d3dcompiler_47", title: "D3D 셰이더 컴파일러 47", note: "DX11 게임·Unity"),
        Verb(id: "xact", title: "XAudio / XACT", note: "게임 소리가 안 날 때"),
        Verb(id: "physx", title: "NVIDIA PhysX", note: "PhysX 쓰는 게임"),
    ]),
    ("동영상 코덱 (야겜·스팀 컷신)", [
        Verb(id: "directshow", title: "DirectShow 기본 (quartz 등)", note: "오프닝·컷신 검은 화면 해결"),
        Verb(id: "lavfilters", title: "LAV Filters", note: "WMV·MP4·H.264 야겜 동영상 필수"),
        Verb(id: "mf", title: "Media Foundation", note: "Unity·최신 게임 MP4/WMV"),
    ]),
    ("런타임", [
        Verb(id: "dotnet48", title: ".NET Framework 4.8", note: "런처·툴 (설치 10분 이상)"),
        Verb(id: "vcrun2013", title: "Visual C++ 2013", note: "2013~2018 게임·엔진"),
        Verb(id: "vcrun2012", title: "Visual C++ 2012", note: "구형 게임"),
        Verb(id: "vcrun2010", title: "Visual C++ 2010", note: "옛 프로그램"),
        Verb(id: "vcrun2008", title: "Visual C++ 2008", note: "옛 프로그램"),
        Verb(id: "mfc140", title: "MFC 14", note: "일부 국산 프로그램"),
    ]),
    ("글꼴·언어", [
        Verb(id: "cjkfonts", title: "한중일 글꼴", note: "한글·일본어 깨짐(□□) 해결"),
        Verb(id: "fakejapanese", title: "일본어 글꼴 별칭", note: "MS Gothic·Meiryo 추가 보완"),
        Verb(id: "corefonts", title: "MS 기본 글꼴", note: "Arial·Times 등"),
    ]),
    ("윈도우 버전", [
        Verb(id: "win11", title: "Windows 11로 표시", note: "기본값"),
        Verb(id: "win10", title: "Windows 10으로 표시", note: "11을 거부하는 프로그램"),
        Verb(id: "win7", title: "Windows 7로 표시", note: "옛 게임"),
    ]),
]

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
    @Published var usage: BottleUsage = .empty
    @Published var storage: StorageReport = .empty
    @Published var storageLoading = false
    @Published var engineReady = false
    @Published var d3dmetalReady = false
    @Published var current = pcName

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
    @Published var defaultLocale = "default"
    @Published var cmdIsCtrl = true
    @Published var optIsAlt = true
    @Published var customEnv = ""
    @Published var idleSleepMinutes: Int = {
        UserDefaults.standard.object(forKey: "idleSleepMinutes") == nil ? 10 : UserDefaults.standard.integer(forKey: "idleSleepMinutes")
    }() {
        didSet { UserDefaults.standard.set(idleSleepMinutes, forKey: "idleSleepMinutes") }
    }

    static let managedKeys: Set<String> = ["WINPC_GRAPHICS", "CX_GRAPHICS_BACKEND", "WINEMSYNC", "MTL_HUD_ENABLED", "D3DM_SUPPORT_DXR", "DXVK_ASYNC", "WINPC_METALFX", "WINPC_FPS_CAP", "ROSETTA_ADVERTISE_AVX", "WINE_LARGE_ADDRESS_AWARE", "WINPC_HIDE_WINE", "WINPC_NO_IME", "LC_ALL", "LANG"]
    var snaps: Snapshots { Snapshots() }

    private var lastActiveAt = Date()
    private var idleSleeping = false
    private var pollTick = 0
    private let steamWatcher = Locked(SteamLogWatcher())

    init() {
        reload()
        maintainAndWarm()
        // Adaptive polling: 10 s while Liquor is focused, 30 s while playing a game in the foreground (3x fewer wakeups)
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            Task { @MainActor in
                guard self.busy == nil else { return }
                if NSApp.isActive || self.pollTick % 3 == 0 { self.refreshRunning() }
                self.pollTick += 1
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in if self.busy == nil { self.scanApps(); self.refreshRunning() } }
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
        job("컴퓨터 정리") {
            try Self.maintain(prefix: prefix) { m in DispatchQueue.main.async { self.say(m) } }
            warmComputer(prefix: prefix)
        }
    }

    func say(_ s: String) { if isTestMode { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }; log.append(s); if log.count > 400 { log.removeFirst(log.count - 400) } }

    func reload() {
        engineReady = EngineManager.isEngineInstalled()
        d3dmetalReady = EngineManager.isD3DMetalInstalled()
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
        singleGamepad = hidrawDisabled(in: sysReg)
        profiles = loadProfiles()
        let wl = (try? String(contentsOfFile: "\(bottle)/winetricks.log", encoding: .utf8)) ?? ""
        installed = Set(wl.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        snapshots = snaps.list()
        freeGB = freeDiskGB()
        scanApps()
        refreshRunning()
        refreshStorage()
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
        loadIcons()
        DispatchQueue.global().async { writeCompatRules() }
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
                            self.say("유휴 \(mins)분 경과: 백그라운드 엔진을 절전해 메모리(\(ram))를 회수했어요")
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
        guard running.isEmpty else { say("✗ 실행 중인 프로그램이 있어 절전할 수 없어요"); return }
        let prefix = bottle, ram = Resources.formatRAM(usage.totalRAMMB)
        job("대기 엔진 절전") {
            guard Procs.running(prefix).isEmpty else { throw LiquorError("실행 중인 프로그램이 있어요") }
            if !stopBottle(prefix: prefix) { throw LiquorError("엔진이 시간 안에 꺼지지 않았어요") }
            DispatchQueue.main.async { self.say("백그라운드 엔진을 꺼서 메모리(\(ram))를 회수했어요") }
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
        guard running.isEmpty else { say("✗ 실행 중인 프로그램을 끈 뒤 캐시를 비우세요"); return }
        let prefix = bottle
        job("셰이더·영상 캐시 비우기") {
            guard Procs.running(prefix).isEmpty else { throw LiquorError("실행 중인 프로그램이 있어요") }
            _ = stopBottle(prefix: prefix)
            let freed = Resources.clearCache(prefix: prefix)
            DispatchQueue.main.async { self.say("캐시 \(Resources.formatBytes(freed)) 비움 (다음 실행 시 자동 재생성)") }
        }
    }

    func clearTempFiles() {
        guard running.isEmpty else { say("✗ 실행 중인 프로그램을 끈 뒤 임시 파일을 비우세요"); return }
        let prefix = bottle
        job("임시 설치 파일 비우기") {
            guard Procs.running(prefix).isEmpty else { throw LiquorError("실행 중인 프로그램이 있어요") }
            let freed = Resources.clearTemp(prefix: prefix)
            DispatchQueue.main.async { self.say("임시 파일 \(Resources.formatBytes(freed)) 비움") }
        }
    }

    func clearRunLogs() {
        job("실행 기록 비우기") {
            let freed = Resources.clearLogs()
            self.steamWatcher.with { $0.reset() }
            DispatchQueue.main.async { self.say("실행 기록 \(Resources.formatBytes(freed)) 비움") }
        }
    }

    // MARK: actions

    func launch(_ path: String) {
        guard busy == nil else { say("⏳ \(busy!) 중이라 실행하지 않았어요"); return }
        let ext = (path as NSString).pathExtension.lowercased()
        guard runnableExt.contains(ext) else { say("✗ 실행할 수 없는 파일이에요: \((path as NSString).lastPathComponent)"); return }
        let name = (path as NSString).lastPathComponent
        // the computer only sees Downloads: a file elsewhere on the Mac is copied in (APFS clone, instant)
        // unpacked game folders have sibling DLLs/archives, so offer 1-click APFS folder clone into C:\Games
        if !reachable(path) {
            if ext == "exe" && Diagnose.hasSiblingGameAssets(path) {
                let dir = (path as NSString).deletingLastPathComponent
                if isSafeGameFolder(dir) {
                    pendingFolderImport = path
                } else {
                    say("✗ 이 실행 파일 옆에 게임 데이터/DLL이 있어요. 전용 폴더로 묶어 다운로드 폴더(~/Downloads)나 C 드라이브에 옮겨서 실행하세요.")
                }
                return
            }
            let dir = "\(bottle)/drive_c/설치 파일", dest = "\(dir)/\(name)"
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(atPath: dest)
            do { try FileManager.default.copyItem(atPath: path, toPath: dest) }
            catch { say("✗ 컴퓨터 안으로 복사하지 못했어요: \(error.localizedDescription)"); return }
            say("다운로드 폴더 밖 파일이라 컴퓨터 안(C:\\설치 파일)에 복사해서 실행해요")
            return launch(dest)
        }
        let log = "\(logDir)/\((name as NSString).deletingPathExtension).log"
        // run from the program's own folder: many games load files by relative path
        let cwd = (ext == "lnk" || ext == "url") ? nil : (path as NSString).deletingLastPathComponent
        let urlTarget = ext == "url" ? parseURLShortcut(path)?.url : nil
        if ext == "url" && urlTarget == nil { say("✗ 바로가기 주소(URL)를 읽지 못했어요: \(name)"); return }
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
        let effectiveLocale = extraEnv["LC_ALL"] ?? Conf.envVars(file: confPath(prefix: prefix))["LC_ALL"]
        let locNote = extraEnv["LC_ALL"].map { autoJP ? " [자동 일본어 로케일: \($0)]" : " [로케일: \($0)]" } ?? ""
        lastActiveAt = Date()
        say("실행: \(name)\(locNote) (기록: \(log))")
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
                    self.say("✗ \(name) 이(가) 바로 꺼졌어요 (종료 코드 \(code)) — \(diag.summary)")
                    if let d = diag.detail { self.say("   안내: \(d)") }
                    tail.forEach { self.say("   \($0)") }
                    if Self.exeName(path) != nil || diag.action != .infoOnly { self.retry = (path, diag) }
                    self.refreshRunning()
                }
            }
        } catch { DispatchQueue.main.async { self.say("✗ 실행 실패: \(name) — \(error.localizedDescription)") } }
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
        guard let name = Self.exeName(path) else { say("✗ 이 바로가기의 실행 파일을 찾지 못했어요"); return nil }
        var all = (try? JSONSerialization.jsonObject(with: FileManager.default.contents(atPath: profilesFile) ?? Data())) as? [String: Any] ?? [:]
        var p = all[name] as? [String: Any] ?? [:]
        mutate(&p)
        all[name] = p.isEmpty ? nil : p
        try? FileManager.default.createDirectory(atPath: support, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: URL(fileURLWithPath: profilesFile))
        }
        profiles = loadProfiles()
        DispatchQueue.global().async { writeCompatRules() }
        return name
    }
    /// Saves (or clears with nil) the translator for one program in profiles.json; used at its next start.
    func setGraphics(_ path: String, _ g: String?) {
        guard let name = updateProfile(path, mutate: { $0["graphics"] = g }) else { return }
        say("\(name): 그래픽 엔진 \(g ?? "자동") — 다음 실행부터 적용")
    }
    /// Saves (or clears with nil) the locale (e.g. ja_JP.UTF-8 for Shift-JIS games) for one program.
    func setLocale(_ path: String, _ locale: String?) {
        guard let name = updateProfile(path, mutate: { $0["locale"] = locale }) else { return }
        say("\(name): 언어(로케일) \(locale ?? "컴퓨터 기본") — 다음 실행부터 적용")
    }
    /// APFS-clones an unpacked game folder into C:\Games\<folder> and launches the exe inside it.
    func importFolderAndLaunch(_ exePath: String) {
        pendingFolderImport = nil
        let srcDir = (exePath as NSString).deletingLastPathComponent
        let folderName = (srcDir as NSString).lastPathComponent
        let exeName = (exePath as NSString).lastPathComponent
        guard isSafeGameFolder(srcDir) else { say("✗ 이 폴더는 통째로 가져올 수 없어요"); return }
        let gamesRoot = "\(bottle)/drive_c/Games"
        var destDir = "\(gamesRoot)/\(folderName)"
        var n = 2
        while FileManager.default.fileExists(atPath: destDir) {
            destDir = "\(gamesRoot)/\(folderName)-\(n)"
            n += 1
        }
        let finalDest = destDir
        let targetExe = "\(finalDest)/\(exeName)"
        job("폴더 가져오기: \(folderName)") {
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
        say("\(name): 실행 옵션 \(args ?? "없음") — 다음 실행부터 적용")
    }
    /// Toggles per-program Wine export hiding (WINPC_HIDE_WINE=1) in profiles.json.
    func setHideWine(_ path: String, _ hide: Bool) {
        guard let name = updateProfile(path, mutate: { $0["hideWine"] = hide ? true : nil }) else { return }
        say("\(name): Wine 환경 숨김 \(hide ? "켬" : "끔") — 다음 실행부터 적용")
    }
    /// Toggles per-program game keyboard mode (WINPC_NO_IME=1: WASD/keys work in Korean input source).
    func setNoIME(_ path: String, _ disable: Bool) {
        guard let name = updateProfile(path, mutate: { $0["noIME"] = disable ? true : nil }) else { return }
        say("\(name): 게임 키보드 모드(한/영 무관) \(disable ? "켬" : "끔") — 다음 실행부터 적용")
    }
    /// Clears all per-program overrides (graphics, locale, args) for one program back to automatic defaults.
    func clearProfile(_ path: String) {
        guard let name = updateProfile(path, mutate: { $0.removeAll() }) else { return }
        say("\(name): 개별 설정을 모두 자동(기본)으로 초기화했어요")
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
        guard runnableExt.contains((path as NSString).pathExtension.lowercased()) else { say("✗ 고정할 수 없는 파일이에요"); return }
        guard reachable(path) else { say("✗ 이 컴퓨터는 맥의 다운로드 폴더만 봐요. 다운로드나 컴퓨터 안(C:)의 프로그램을 고정하세요"); return }
        var p = pins(); if !p.contains(path) { p.append(path) }; setPins(p) }
    func unpin(_ path: String) { setPins(pins().filter { $0 != path }) }

    /// One job at a time; a thrown error is shown, never reported as done.
    func job(_ title: String, _ work: @escaping @Sendable () throws -> Void, then: (@MainActor () -> Void)? = nil) {
        guard busy == nil else { say("⏳ \(busy!) 중이라 '\(title)'은(는) 건너뛰었어요"); return }
        busy = title
        say("▶ \(title)")
        DispatchQueue.global().async {
            var err: Error?
            do { try work() } catch { err = error }
            DispatchQueue.main.async {
                self.busy = nil
                if let err { self.say("✗ \(title) 실패: \(err)") } else { self.say("✓ \(title) 끝") }
                if err == nil, let then { then() } else { self.reload() }
            }
        }
    }

    func shutdown() {
        let prefix = bottle
        job("\(pcName) 끄기") {
            if !stopBottle(prefix: prefix) { throw LiquorError("시간 안에 꺼지지 않았어요") }
            try Self.maintain(prefix: prefix) { m in DispatchQueue.main.async { self.say(m) } }   // off now: good moment
        }
    }

    /// Work that needs the computer off: old-engine leftovers, Downloads-only sharing, CJK fonts, MetalFX sync.
    nonisolated static func maintain(prefix: String, say: @escaping @Sendable (String) -> Void) throws {
        if try migrateUserName(prefix: prefix) { say("윈도우 사용자 이름을 User 로 바꿨어요 (바꾸기 전 스냅샷 있음)") }
        let cleaned = cleanLegacy(prefix: prefix)
        if !cleaned.isEmpty { say("정리: \(cleaned.joined(separator: ", ")) (옛 파일은 휴지통)") }
        if isolationPending(prefix: prefix) {
            if Procs.pidsInBottle(prefix).isEmpty {
                applyIsolation(prefix: prefix)
                say("맥과 연결된 폴더: 다운로드만 (윈도우에서 C:\\users\\User\\Downloads, D:)")
            } else {
                say("맥 폴더 연결 정리는 컴퓨터를 끈 뒤에 해요")
            }
        }
        if fontsPending(prefix: prefix), Procs.pidsInBottle(prefix).isEmpty {
            try importReg(cjkFontsReg, prefix: prefix)
            say("일본어·한국어 게임 글꼴 매핑(Hiragino·AppleMyungjo)을 적용했어요")
        }
        if metalFXPending(prefix: prefix), Procs.pidsInBottle(prefix).isEmpty {
            let cf = confPath(prefix: prefix)
            var vars = Conf.envVars(file: cf)
            vars["WINPC_METALFX"] = "1"
            try Conf.setEnvVars(vars, file: cf)
            say("고해상도 컴퓨터에 MetalFX 자동 적용을 켰어요")
        }
        if gamepadPending(prefix: prefix), Procs.pidsInBottle(prefix).isEmpty {
            try importReg(winebusReg(disableHidraw: true), prefix: prefix)
            say("게임패드 중복 입력 방지(SDL2 단독)를 적용했어요")
        }
    }

    // MARK: computers (one bottle each)

    /// Switch while nothing runs in the background, so a job never acts on the wrong computer.
    func switchPC(_ name: String) {
        guard name != pcName else { return }
        guard busy == nil else { say("⏳ \(busy!) 중이라 컴퓨터를 바꾸지 않았어요"); current = pcName; return }
        // the computer we leave keeps running programs, but an idle warm server would stay on forever
        let old = bottle, idle = running.isEmpty
        if idle { DispatchQueue.global().async { if Procs.running(old).isEmpty { _ = stopBottle(prefix: old) } } }
        pcName = name
        UserDefaults.standard.set(name, forKey: "pc")
        steamWatcher.with { $0.reset() }
        retry = nil
        say("컴퓨터: \(name)")
        reload()
        maintainAndWarm()
    }

    func downloadEngine() {
        job("Liquor 엔진 다운로드") {
            try EngineManager.downloadAndInstallEngine { msg in
                DispatchQueue.main.async { self.say(msg) }
            }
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
        p.message = "Apple 공식 Game Porting Toolkit (.dmg 또는 압축 해제 폴더)을 선택하세요."
        guard p.runModal() == .OK, let path = p.url?.path else { return }
        job("Apple GPTK (D3DMetal) 가져오기") {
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
            say("✗ 쓸 수 없는 이름이에요: \(raw)"); return
        }
        guard !pcNames().contains(name) else { say("✗ 같은 이름의 컴퓨터가 있어요: \(name)"); return }
        let path = pcPath(name)
        job("새 컴퓨터 만들기: \(name)") {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            try "[EnvironmentVariables]\n\"WINEMSYNC\" = \"1\"\n"   // graphics unset = auto per program
                .write(toFile: "\(path)/winpc.conf", atomically: true, encoding: .utf8)
            let r = sh(wineExe, ["wineboot", "-i"], env: ["WINEPREFIX": path], timeout: 600)
            _ = stopBottle(prefix: path)
            if r.ok { prepareEngine(prefix: path); applyIsolation(prefix: path); try applyWinLook(prefix: path) }
            if !r.ok || !FileManager.default.fileExists(atPath: "\(path)/drive_c") { throw LiquorError("윈도우 설치 실패 (코드 \(r.code))") }
        } then: {
            if pcName == name { self.reload(); self.maintainAndWarm() }
            else { self.switchPC(name) }
        }
    }

    /// Moves the computer (and its snapshots) to the Trash. Not the current one.
    func deletePC(_ name: String) {
        guard name != pcName else { say("✗ 지금 쓰는 컴퓨터는 지울 수 없어요. 다른 컴퓨터로 바꾼 뒤 지우세요"); return }
        let path = pcPath(name)
        let snaps = name == firstPCName ? "\(support)/Snapshots" : "\(support)/PCSnapshots/\(name)"
        job("컴퓨터 지우기: \(name)") {
            guard stopBottle(prefix: path) else { throw LiquorError("\(name)이(가) 꺼지지 않았어요") }
            try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
            if FileManager.default.fileExists(atPath: snaps) { try FileManager.default.trashItem(at: URL(fileURLWithPath: snaps), resultingItemURL: nil) }
        }
    }

    func reboot() {
        job("\(pcName) 다시 시작") {
            let r = sh(wineExe, ["wineboot", "-r"], timeout: 120)
            if !r.ok { throw LiquorError("wineboot 코드 \(r.code)") }
        }
    }

    func installVerbs(_ verbs: [String]) {
        guard !verbs.isEmpty else { return }
        guard let wt = winetricksBin else { say("✗ winetricks가 없어요: brew install winetricks"); return }
        let bad = verbs.filter { $0.range(of: #"^[A-Za-z0-9_=.-]+$"#, options: .regularExpression) == nil }
        guard bad.isEmpty else { say("✗ 이상한 항목: \(bad.joined(separator: " "))"); return }
        let prefix = bottle, snap = snaps
        job("패치 설치: \(verbs.joined(separator: ", "))") {
            if freeDiskGB() > 5, FileManager.default.fileExists(atPath: "\(prefix)/drive_c") {
                let tag = "패치전-\(verbs.prefix(2).joined(separator: "+"))"
                let saved = try snap.take(label: tag)
                DispatchQueue.main.async { self.say("자동 스냅샷 저장: \(saved) (문제 시 스냅샷 탭에서 복구 가능)") }
            }
            try writeShims()
            let r = sh(wt, ["-q"] + verbs,
                       // download cache inside C: so installers run without a Mac-wide drive
                       env: ["WINEPREFIX": prefix, "WINE": "\(shimDir)/wine", "WINESERVER": "\(shimDir)/wineserver",
                             "W_CACHE": "\(prefix)/drive_c/windows/temp/winetricks-cache"],
                       timeout: 3600) { line in
                guard !line.contains("mvk-"), !line.hasPrefix("\t"), !line.hasPrefix("Executing") else { return }
                DispatchQueue.main.async { self.say(line) }
            }
            if !r.ok { throw LiquorError("winetricks 코드 \(r.code)") }
        }
    }

    func installSteam() {
        guard freeGB > 5 else { say("✗ 디스크 여유가 \(Int(freeGB))GB라 Steam 설치를 멈췄어요 (5GB 이상 필요)"); return }
        job("Steam 설치") {
            let (f, wf) = winTempFile("SteamSetup.exe")
            defer { try? FileManager.default.removeItem(atPath: f) }
            let d = sh("/usr/bin/curl", ["-fsSL", "--max-time", "300", "-o", f,
                                         "https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe"], timeout: 320)
            if !d.ok { throw LiquorError("Steam 설치 파일 받기 실패 (curl \(d.code))") }
            let r = sh(wineExe, [wf, "/S"], timeout: 900)
            if !r.ok { throw LiquorError("Steam 설치 프로그램 코드 \(r.code)") }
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
        if defaultLocale != "default" { env["LC_ALL"] = defaultLocale; env["LANG"] = defaultLocale }
        let r = retina, c = cmdIsCtrl, o = optIsAlt, gp = singleGamepad, vars = env
        job("그래픽·키보드 설정 저장") {
            try Conf.setEnvVars(vars)
            try importReg("""
            [HKEY_CURRENT_USER\\Software\\Wine\\Mac Driver]
            "RetinaMode"="\(r ? "y" : "n")"
            "LeftCommandIsCtrl"="\(c ? "y" : "n")"
            "RightCommandIsCtrl"="\(c ? "y" : "n")"
            "LeftOptionIsAlt"="\(o ? "y" : "n")"
            "RightOptionIsAlt"="\(o ? "y" : "n")"

            [HKEY_CURRENT_USER\\Control Panel\\Desktop]
            "LogPixels"=dword:\(r ? "000000c0" : "00000060")

            \(winebusReg(disableHidraw: gp))
            """)
        }
    }

    func takeSnapshot(_ label: String) {
        let s = snaps
        job("스냅샷 만들기") { let n = try s.take(label: label); DispatchQueue.main.async { self.say("저장: \(n)") } }
    }
    func restoreSnapshot(_ name: String) { let s = snaps; job("스냅샷 되돌리기: \(name)") { try s.restore(name) } }
    func deleteSnapshot(_ name: String) { let s = snaps; job("스냅샷 지우기: \(name)") { try s.delete(name) } }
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
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button { if let f = pickFile(["exe", "msi", "bat", "cmd"]) { pc.launch(f) } } label: { Label("프로그램 설치·실행", systemImage: "square.and.arrow.down") }.disabled(pc.busy != nil)
                Button { if let f = pickFile(["exe"]) { pc.pin(f) } } label: { Label("목록에 고정", systemImage: "pin") }.disabled(pc.busy != nil)
                Button { pc.installSteam() } label: { Label("Steam 설치", systemImage: "gamecontroller") }.disabled(pc.busy != nil)
                if pc.apps.count > 4 {
                    TextField("프로그램 검색", text: $query).textFieldStyle(.roundedBorder).frame(maxWidth: 160)
                }
                Spacer()
                Text("디스크 여유 \(Int(pc.freeGB))GB").font(.caption).foregroundStyle(pc.freeGB < 20 ? .orange : .secondary)
                Button { pc.reload() } label: { Image(systemName: "arrow.clockwise") }.help("새로고침").disabled(pc.busy != nil)
            }
            HStack(spacing: 8) {
                Button("C 드라이브") { NSWorkspace.shared.open(URL(fileURLWithPath: "\(bottle)/drive_c")) }
                Button("탐색기") { wine(["explorer"]) }
                Button("작업 관리자") { wine(["taskmgr"]) }
                Button("명령 프롬프트") { wine(["wineconsole", "cmd"]) }
                Button("제어판") { wine(["control"]) }
                Menu("고급") {
                    Button("레지스트리 편집기") { wine(["regedit"]) }
                    Button("호환 설정 (윈도우 버전·DLL)") { wine(["winecfg"]) }
                    Button("윈도우 11 모양 다시 적용") { pc.job("윈도우 11 모양 적용") { try applyWinLook() } }
                }.fixedSize()
                Button("실행 기록") { try? FileManager.default.createDirectory(atPath: logDir, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(URL(fileURLWithPath: logDir)) }
            }.controlSize(.small).disabled(pc.busy != nil)
            ScrollView {
                if !pc.engineReady {
                    VStack(spacing: 12) {
                        Image(systemName: "arrow.down.circle").font(.system(size: 36)).foregroundStyle(.tint)
                        Text("Liquor 엔진이 아직 설치되지 않았어요").font(.headline)
                        Text("GitHub Releases에서 오픈소스 Liquor 엔진(Wine 10 + DXMT + DXVK + GStreamer, 약 283 MB)을 자동으로 내려받아 설치해요.")
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 460)
                        Button { pc.downloadEngine() } label: { Label("Liquor 엔진 자동 다운로드·설치", systemImage: "arrow.down.circle.fill") }
                            .buttonStyle(.borderedProminent).disabled(pc.busy != nil)
                    }.frame(maxWidth: .infinity).padding(.top, 48)
                } else if pc.pcs.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "desktopcomputer").font(.system(size: 36)).foregroundStyle(.tint)
                        Text("첫 Windows PC를 만들어 시작하세요").font(.headline)
                        Text("다운로드 폴더만 공유되는 깨끗한 Windows 11 호환 보틀이 1~2분 안에 생성돼요.")
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
                        Button { pc.createPC(firstPCName) } label: { Label("첫 Windows PC 만들기", systemImage: "plus.circle.fill") }
                            .buttonStyle(.borderedProminent).disabled(pc.busy != nil)
                    }.frame(maxWidth: .infinity).padding(.top, 48)
                } else if pc.apps.isEmpty {
                    Text("설치한 프로그램이 여기 아이콘으로 나와요.\n.exe 파일을 이 창에 끌어다 놓으면 바로 실행돼요.")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 60).multilineTextAlignment(.center)
                }
                LazyVGrid(columns: cols, spacing: 18) {
                    ForEach(filteredApps) { a in
                        VStack(spacing: 6) {
                            Group {   // never the Mac file icon: .lnk files show another app's icon there
                                if let i = pc.icons[a.path] { Image(nsImage: i).resizable().interpolation(.high) }
                                else { Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary) }
                            }.frame(width: 48, height: 48)
                            Text(a.name).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                            if let exe = PC.exeName(a.path), let prof = pc.profiles[exe] {
                                let tags = [
                                    prof.graphics.map { $0.uppercased() },
                                    prof.locale.map { $0.hasPrefix("ja") ? "JP" : ($0.hasPrefix("en") ? "EN" : "KO") },
                                    (prof.hideWine == true) ? "은닉" : nil,
                                    (prof.noIME == true) ? "영문키" : nil,
                                    (prof.args?.isEmpty == false) ? "옵션" : nil
                                ].compactMap { $0 }
                                if !tags.isEmpty {
                                    Text(tags.joined(separator: "·"))
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(Capsule().fill(Color.secondary.opacity(0.14)))
                                }
                            }
                        }
                        .frame(width: 100, height: 104).contentShape(Rectangle())
                        .onTapGesture(count: 2) { pc.launch(a.path) }   // launch() refuses while busy
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(a.name)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { pc.launch(a.path) }   // VoiceOver / AXPress = double-click
                        .contextMenu {
                            Button("실행") { pc.launch(a.path) }
                            Button("Finder에서 보기") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: a.path)]) }
                            Menu("그래픽 엔진 지정") {
                                Button("자동") { pc.setGraphics(a.path, nil) }
                                Button("D3DMetal") { pc.setGraphics(a.path, "d3dmetal") }
                                Button("DXMT") { pc.setGraphics(a.path, "dxmt") }
                                Button("DXVK") { pc.setGraphics(a.path, "dxvk") }
                                Button("WineD3D") { pc.setGraphics(a.path, "wined3d") }
                            }
                            Menu("언어(로케일) 지정") {
                                Button("컴퓨터 기본") { pc.setLocale(a.path, nil) }
                                Button("일본어 (Shift-JIS · 야겜)") { pc.setLocale(a.path, "ja_JP.UTF-8") }
                                Button("한국어") { pc.setLocale(a.path, "ko_KR.UTF-8") }
                                Button("영어") { pc.setLocale(a.path, "en_US.UTF-8") }
                            }
                            Menu("호환 옵션") {
                                let hiddenNow = PC.exeName(a.path).flatMap { pc.profiles[$0]?.hideWine } == true
                                let noIMENow = PC.exeName(a.path).flatMap { pc.profiles[$0]?.noIME } == true
                                Button(noIMENow ? "게임 키보드 모드 끄기 (한글 입력 허용)" : "게임 키보드 모드 켜기 (한/영 무관 WASD)") {
                                    pc.setNoIME(a.path, !noIMENow)
                                }
                                Button(hiddenNow ? "Wine 환경 숨김 끄기" : "Wine 환경 숨김 켜기 (런처·안티탬퍼 우회)") {
                                    pc.setHideWine(a.path, !hiddenNow)
                                }
                                Divider()
                                Button("CEF/Electron 안전 모드 (--no-sandbox)") { pc.setArgs(a.path, "--no-sandbox --in-process-gpu --disable-gpu") }
                                Button("DX11 강제 (-dx11)") { pc.setArgs(a.path, "-dx11") }
                                Button("EAC 끄기 — 싱글/오프라인 (-noeac)") { pc.setArgs(a.path, "-noeac") }
                                Button("BattlEye 끄기 — 싱글/오프라인 (-nobattleye)") { pc.setArgs(a.path, "-nobattleye") }
                                Button("옵션 초기화") { pc.setArgs(a.path, nil) }
                            }
                            if let exe = PC.exeName(a.path), pc.profiles[exe] != nil {
                                Divider()
                                Button("개별 설정 모두 초기화") { pc.clearProfile(a.path) }
                            }
                            if a.pinned { Button("고정 해제") { pc.unpin(a.path) } }
                        }
                    }
                }.padding(.top, 6)
            }
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                for pr in providers {
                    _ = pr.loadObject(ofClass: URL.self) { url, _ in
                        if let u = url { DispatchQueue.main.async { pc.launch(u.path) } }
                    }
                }
                return true
            }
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
                    Button("닫기") { pc.retry = nil }
                }.font(.callout).padding(8).background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.08)))
            }
            HStack {
                Text("실행 중:").foregroundStyle(.secondary)
                Text(pc.running.isEmpty ? "없음" : pc.running.joined(separator: ", ")).lineLimit(1)
                if pc.usage.processCount == 0 {
                    Text("· 절전(꺼짐)").font(.caption).foregroundStyle(.secondary)
                } else if pc.running.isEmpty {
                    Text("· 대기 예열 (\(Resources.formatRAM(pc.usage.totalRAMMB)))").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(String(format: "· 메모리 %@ · CPU %.0f%%", Resources.formatRAM(pc.usage.totalRAMMB), pc.usage.totalCPU))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("다시 시작") { pc.reboot() }.disabled(pc.busy != nil)
                Button(role: .destructive) { confirmOff = true } label: { Label("전원 끄기", systemImage: "power") }.disabled(pc.busy != nil)
            }.font(.callout)
        }
        .padding()
        .alert("\(pc.current)을(를) 끌까요?", isPresented: $confirmOff) {
            Button("끄기", role: .destructive) { pc.shutdown() }
            Button("취소", role: .cancel) {}
        } message: { Text("실행 중인 윈도우 프로그램이 모두 저장 없이 꺼져요.") }
        .alert("게임 폴더를 컴퓨터 안으로 가져올까요?", isPresented: Binding(get: { pc.pendingFolderImport != nil }, set: { if !$0 { pc.pendingFolderImport = nil } })) {
            Button("복제해서 바로 실행") { if let p = pc.pendingFolderImport { pc.importFolderAndLaunch(p) } }
            Button("취소", role: .cancel) { pc.pendingFolderImport = nil }
        } message: {
            let folder = pc.pendingFolderImport.map { (($0 as NSString).deletingLastPathComponent as NSString).lastPathComponent } ?? ""
            Text("실행 파일 옆에 게임 데이터/DLL이 있어요.\n'\(folder)' 폴더를 C:\\Games 안으로 APFS 복제(즉시 완료·추가 용량 거의 없음)해서 실행하고 목록에 고정할까요?")
        }
    }
}

struct GraphicsTab: View {
    @EnvironmentObject var pc: PC
    var body: some View {
        Form {
            Section("빠른 프리셋 (고른 뒤 아래 '저장' 클릭)") {
                HStack(spacing: 8) {
                    Button("저소음·발열 억제") {
                        pc.backend = "auto"; pc.msync = true; pc.retina = false; pc.fpsCap = 60
                        pc.dxr = false; pc.hud = false; pc.singleGamepad = true; pc.idleSleepMinutes = 5
                    }
                    Button("균형 (권장)") {
                        pc.backend = "auto"; pc.msync = true; pc.retina = false; pc.fpsCap = 60
                        pc.dxr = false; pc.singleGamepad = true; pc.idleSleepMinutes = 10
                    }
                    Button("최대 성능") {
                        pc.backend = "auto"; pc.msync = true; pc.retina = false; pc.fpsCap = 0
                        pc.singleGamepad = true; pc.idleSleepMinutes = 10
                    }
                    Spacer()
                }
                Text("저소음·발열 억제는 60 FPS 상한·레티나 끔·5분 자동 절전으로 팬 소음과 배터리를 아껴요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("그래픽 엔진") {
                Picker("DirectX 변환", selection: $pc.backend) {
                    Text(pc.d3dmetalReady
                         ? "자동 — 프로그램마다 고름 (DX12→D3DMetal, DX11→DXMT, DX9→WineD3D)"
                         : "자동 — 프로그램마다 고름 (DX10~11→DXMT, DX9→WineD3D)").tag("auto")
                    Text(pc.d3dmetalReady ? "D3DMetal — DX11/12 게임 (설치됨)" : "D3DMetal — 미설치 (아래에서 공식 Apple GPTK DMG 가져오기)").tag("d3dmetal")
                    Text("DXMT — DX10/11을 Metal로 직접 변환 (기본·오픈소스)").tag("dxmt")
                    Text("DXVK — DX10~11, 호환성 대안").tag("dxvk")
                    Text("WineD3D — 옛 게임·호환성 우선").tag("wined3d")
                }.pickerStyle(.radioGroup)
                Toggle("레이 트레이싱 (DXR, D3DMetal 전용)", isOn: $pc.dxr).disabled(!pc.d3dmetalReady || !["auto", "d3dmetal"].contains(pc.backend))
                Toggle("셰이더 비동기 컴파일 (DXVK_ASYNC, DXVK 전용)", isOn: $pc.dxvkAsync).disabled(!["auto", "dxvk"].contains(pc.backend))
                Toggle("성능 표시 (Metal HUD: FPS·GPU)", isOn: $pc.hud)
                HStack(spacing: 10) {
                    Button(pc.d3dmetalReady ? "Apple GPTK (D3DMetal) 다시 가져오기" : "Apple GPTK (D3DMetal) DMG 가져오기 (선택 · DX12용)") {
                        pc.importGPTK()
                    }.disabled(pc.busy != nil || !pc.engineReady)
                    if pc.d3dmetalReady { Text("설치됨").font(.caption).foregroundStyle(.green) }
                }
                Text("Liquor는 오픈소스 DXMT·DXVK·MoltenVK만으로 바로 동작해요. DX12용 Apple D3DMetal은 라이선스상 동봉하지 않으며, Apple Developer에서 직접 받은 공식 GPTK DMG를 선택해 추가할 수 있어요.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("프로그램별 설정 파일 열기 (profiles.json)") {
                    if !FileManager.default.fileExists(atPath: profilesFile) {
                        try? "{\n  \"예시.exe\": { \"graphics\": \"dxvk\", \"args\": \"\" }\n}\n".write(toFile: profilesFile, atomically: true, encoding: .utf8)
                    }
                    NSWorkspace.shared.open(URL(fileURLWithPath: profilesFile))
                }
            }
            Section("성능·화면·언어") {
                Toggle("MSync (CPU 동기화 가속, 권장)", isOn: $pc.msync)
                Toggle("고해상도 모드 (레티나 선명, DX11 게임은 MetalFX로 가볍게 확대)", isOn: $pc.retina)
                Picker("프레임 상한 (발열·배터리 절약)", selection: $pc.fpsCap) {
                    Text("제한 없음").tag(0)
                    Text("30 FPS").tag(30)
                    Text("60 FPS (권장)").tag(60)
                    Text("90 FPS").tag(90)
                    Text("120 FPS").tag(120)
                }
                Text("프레임 상한은 DXMT·DXVK에 적용돼요 (D3DMetal 게임은 게임 안 설정 사용).")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("기본 언어 (로케일)", selection: $pc.defaultLocale) {
                    Text("기본 (맥 설정 · 한국어)").tag("default")
                    Text("일본어 (Shift-JIS · 일본 게임 전용 PC)").tag("ja_JP.UTF-8")
                    Text("한국어 (ko_KR.UTF-8)").tag("ko_KR.UTF-8")
                    Text("영어 (en_US.UTF-8)").tag("en_US.UTF-8")
                }
            }
            Section("호환성·안티탬퍼") {
                Toggle("AVX / AVX2 CPU 확장 노출 (ROSETTA_ADVERTISE_AVX, 권장)", isOn: $pc.advertiseAVX)
                Toggle("32비트 대용량 메모리 4GB 허용 (구형·모드 게임 충돌 방지)", isOn: $pc.largeAddress)
                Toggle("Wine 환경 숨김 (유저모드 안티탬퍼·런처 탐지 회피)", isOn: $pc.hideWine)
                Text("AVX/AVX2는 최신 게임·UE5·Denuvo 실행에 필요해요. Wine 환경 숨김은 wine_get_version 등 탐지 심볼을 숨기며(일부 유저모드 런처에 유효), 커널 드라이버 안티치트는 우회할 수 없어요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("키보드·게임패드") {
                Toggle("⌘ Command 를 Ctrl 로", isOn: $pc.cmdIsCtrl)
                Toggle("⌥ Option 을 Alt 로", isOn: $pc.optIsAlt)
                Toggle("게임 키보드 모드 (한/영 전환 없이 WASD·영문키 항상 동작)", isOn: $pc.noIME)
                Text("Ctrl/Alt 단축키·Esc·Tab·화살표·커서 고정 3D 게임은 한글 모드에서도 자동 동작해요. 창 모드 2D 게임에서 WASD가 한글로 막힐 때 켜거나 프로그램 우클릭 메뉴에서 개별 지정하세요.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("게임패드 중복 입력 방지 (SDL2 단독, 권장)", isOn: $pc.singleGamepad)
                Text("켜면 맥 IOHID와 SDL2가 동시에 잡혀 버튼이 두 번 눌리는 문제를 막아요. 특수 조이스틱이 안 잡히면 끄세요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("직접 설정 (환경 변수, 한 줄에 이름=값)") {
                TextEditor(text: $pc.customEnv).font(.system(.body, design: .monospaced)).frame(minHeight: 80)
            }
            HStack {
                Text("저장하면 실행 중인 윈도우 프로그램이 꺼지고, 다시 켤 때 적용돼요.").foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button("저장") { pc.saveGraphicsAsking() }.keyboardShortcut("s").buttonStyle(.borderedProminent).disabled(pc.busy != nil)
            }
        }.formStyle(.grouped)
        .alert("실행 중인 프로그램이 꺼져요", isPresented: $pc.confirmSave) {
            Button("저장하고 끄기", role: .destructive) { pc.saveGraphics() }
            Button("취소", role: .cancel) {}
        } message: { Text(pc.running.joined(separator: ", ")) }
    }
}

struct CompatTab: View {
    @EnvironmentObject var pc: PC
    @State var picked: Set<String> = []
    @State var custom = ""
    var body: some View {
        VStack(alignment: .leading) {
            List {
                ForEach(verbGroups, id: \.0) { g in
                    Section(g.0) {
                        ForEach(g.1) { v in
                            Toggle(isOn: Binding(get: { picked.contains(v.id) },
                                                 set: { if $0 { picked.insert(v.id) } else { picked.remove(v.id) } })) {
                                HStack {
                                    Text(v.title)
                                    if pc.installed.contains(v.id) { Text("설치됨").font(.caption).foregroundStyle(.green) }
                                    Spacer()
                                    Text(v.note).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            HStack {
                Button("스팀 게임 세트") { picked.formUnion(["vcrun2022", "d3dx9", "d3dcompiler_47", "xact", "cjkfonts"]) }
                Button("야겜·코덱 세트") { picked.formUnion(["vcrun2022", "d3dx9", "directshow", "lavfilters", "mf", "cjkfonts"]) }
                TextField("winetricks 항목 직접 입력 (예: vcrun2013)", text: $custom)
                Button("설치") {
                    pc.installVerbs(Array(picked).sorted() + custom.split(separator: " ").map(String.init))
                    picked = []; custom = ""
                }.buttonStyle(.borderedProminent).disabled(pc.busy != nil || (picked.isEmpty && custom.isEmpty))
            }.padding()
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
        VStack(alignment: .leading, spacing: 10) {
            Text("가상 머신처럼 지금 상태를 저장하고 언제든 되돌려요. 디스크를 거의 안 써요(APFS 복제). 만들 때 이 컴퓨터가 꺼져요.")
                .foregroundStyle(.secondary).font(.callout)
            HStack {
                TextField("이름 (예: 게임 설치 전)", text: $name)
                Button("스냅샷 만들기") { pc.takeSnapshot(name); name = "" }.disabled(pc.busy != nil)
            }
            List(pc.snapshots, id: \.self) { s in
                HStack {
                    Image(systemName: "camera.macro")
                    Text(s)
                    Spacer()
                    Button("되돌리기") { if ask == nil { ask = .restore(s) } }.disabled(pc.busy != nil || ask != nil)
                    Button(role: .destructive) { if ask == nil { ask = .delete(s) } } label: { Image(systemName: "trash") }
                        .disabled(pc.busy != nil || ask != nil)
                }
            }
        }
        .padding()
        .alert(askTitle, isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), presenting: ask) { a in
            switch a {
            case .restore(let s): Button("되돌리기", role: .destructive) { pc.restoreSnapshot(s) }
            case .delete(let s): Button("지우기", role: .destructive) { pc.deleteSnapshot(s) }
            }
            Button("취소", role: .cancel) {}.keyboardShortcut(.defaultAction) // Return must never delete
        } message: { a in
            switch a {
            case .restore(let s): Text("\(s)\n이 컴퓨터를 끄고, 지금 상태는 지워져요. 지금 상태를 남기려면 먼저 스냅샷을 만드세요.")
            case .delete(let s): Text("\(s)\n휴지통으로 옮겨요.")
            }
        }
    }
}

extension SnapTab {
    var askTitle: String {
        if case .restore = ask { return "이 스냅샷으로 되돌릴까요?" }
        return "이 스냅샷을 지울까요?"
    }
}

struct ResourceTab: View {
    @EnvironmentObject var pc: PC
    private let host = Resources.hostSummary()
    var body: some View {
        Form {
            Section("실시간 하드웨어 자원 (이 컴퓨터)") {
                HStack {
                    Text("맥 하드웨어")
                    Spacer()
                    Text("CPU \(host.cpuCores)코어 · 메모리 \(host.totalRAMGB) GB").foregroundStyle(.secondary)
                }
                HStack {
                    Text("엔진 상태")
                    Spacer()
                    if pc.usage.processCount == 0 {
                        Text("꺼짐 (절전 · 메모리 0 MB)").foregroundStyle(.green)
                    } else if pc.running.isEmpty {
                        Text("대기 예열 중 · 메모리 \(Resources.formatRAM(pc.usage.totalRAMMB)) (프로세스 \(pc.usage.processCount)개)")
                            .foregroundStyle(.secondary)
                    } else {
                        Text(String(format: "실행 중 · 메모리 %@ · CPU %.0f%% (프로세스 %d개)",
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
                    Picker("유휴 자동 절전", selection: $pc.idleSleepMinutes) {
                        Text("끔").tag(0)
                        Text("5분").tag(5)
                        Text("10분 (권장)").tag(10)
                        Text("30분").tag(30)
                    }
                    Spacer()
                    Button("지금 절전") { pc.sleepNow() }
                        .disabled(pc.busy != nil || !pc.running.isEmpty || pc.usage.processCount == 0)
                    Button { pc.refreshRunning(); pc.refreshStorage() } label: { Image(systemName: "arrow.clockwise") }
                        .help("자원 새로고침").disabled(pc.busy != nil)
                }
                Text("실행 중인 윈도우 프로그램이 없을 때 지정 시간이 지나면 백그라운드 엔진을 자동으로 꺼 메모리와 배터리를 아껴요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("디스크·캐시 정리") {
                HStack {
                    Text("맥 실제 여유 공간")
                    Spacer()
                    Text(String(format: "%.1f GB", pc.freeGB))
                        .foregroundStyle(pc.freeGB < 15 ? .orange : .secondary)
                }
                HStack {
                    Text("이 컴퓨터 (C 드라이브 · 스냅샷 \(pc.storage.snapshotCount)개)")
                    Spacer()
                    Text(pc.storageLoading ? "계산 중…" : Resources.formatBytes(pc.storage.pcBytes))
                        .foregroundStyle(.secondary)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("셰이더·영상 캐시")
                        Text("DXMT·DXVK 셰이더와 GStreamer 레지스트리 (비워도 자동 재생성)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Resources.formatBytes(pc.storage.cacheBytes)).foregroundStyle(.secondary)
                    Button("비우기") { pc.clearCaches() }
                        .disabled(pc.busy != nil || !pc.running.isEmpty || pc.storage.cacheBytes == 0)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("임시 설치 파일")
                        Text("C:\\windows\\temp (winetricks 캐시 등)와 C:\\설치 파일").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Resources.formatBytes(pc.storage.tempBytes)).foregroundStyle(.secondary)
                    Button("비우기") { pc.clearTempFiles() }
                        .disabled(pc.busy != nil || !pc.running.isEmpty || pc.storage.tempBytes == 0)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("실행 기록 (로그)")
                        Text("오류 진단에 쓴 과거 .log 파일").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Resources.formatBytes(pc.storage.logBytes)).foregroundStyle(.secondary)
                    Button("비우기") { pc.clearRunLogs() }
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
    enum Ask: Identifiable { case create, delete; var id: Self { self } }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("컴퓨터", selection: Binding(get: { pc.current }, set: { pc.switchPC($0) })) {
                    ForEach(pc.pcs, id: \.self) { Text($0).tag($0) }
                }.frame(maxWidth: 260).disabled(pc.busy != nil)
                Button { newName = ""; asking = .create } label: { Label("새 컴퓨터", systemImage: "plus") }.disabled(pc.busy != nil)
                Button(role: .destructive) { asking = .delete } label: { Label("다른 컴퓨터 지우기", systemImage: "trash") }
                    .disabled(pc.busy != nil || pc.pcs.count < 2)
                Spacer()
                Text("컴퓨터마다 윈도우·프로그램·설정·스냅샷이 따로예요").font(.caption).foregroundStyle(.secondary)
            }.padding(.horizontal).padding(.top, 10)
            TabView {
                DesktopTab().tabItem { Text("프로그램") }
                GraphicsTab().tabItem { Text("그래픽") }
                CompatTab().tabItem { Text("호환성 패치") }
                ResourceTab().tabItem { Text("자원·정리") }
                SnapTab().tabItem { Text("스냅샷") }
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
        .frame(minWidth: 760, minHeight: 560)
        .sheet(item: $asking) { a in
            switch a {
            case .create: NewPCSheet(name: $newName) { pc.createPC($0); asking = nil } cancel: { asking = nil }
            case .delete: DeletePCSheet(names: pc.pcs.filter { $0 != pc.current }) { pc.deletePC($0); asking = nil } cancel: { asking = nil }
            }
        }
        .onAppear {
            if !pc.engineReady { pc.say("Liquor 엔진이 아직 없어요 — 'Liquor 엔진 자동 다운로드·설치' 버튼을 눌러 시작하세요.") }
            else if !FileManager.default.fileExists(atPath: "\(bottle)/drive_c") { pc.say("첫 Windows PC를 만들어 시작하세요.") }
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
            Text("새 컴퓨터").font(.headline)
            Text("새 윈도우를 따로 설치해요(1~2분). 다른 컴퓨터의 프로그램·설정과 섞이지 않아요.\n한글이 □로 보이면 호환성 패치에서 '한중일 글꼴'을 설치하세요.")
                .font(.callout).foregroundStyle(.secondary)
            TextField("이름 (예: 게임용)", text: $name)
            HStack { Spacer(); Button("취소", action: cancel).keyboardShortcut(.cancelAction)
                Button("만들기") { create(name) }.keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty) }
        }.padding(20).frame(width: 420)
    }
}

struct DeletePCSheet: View {
    let names: [String]
    let delete: (String) -> Void, cancel: () -> Void
    @State var pick = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("컴퓨터 지우기").font(.headline)
            Text("고른 컴퓨터와 그 스냅샷을 휴지통으로 옮겨요. 휴지통에서 꺼내면 되살릴 수 있어요. 지금 쓰는 컴퓨터는 지울 수 없어요.")
                .font(.callout).foregroundStyle(.secondary)
            Picker("지울 컴퓨터", selection: $pick) { Text("고르세요").tag(""); ForEach(names, id: \.self) { Text($0).tag($0) } }
            HStack { Spacer(); Button("취소", action: cancel).keyboardShortcut(.defaultAction)   // Return must never delete
                Button("휴지통으로", role: .destructive) { delete(pick) }.disabled(pick.isEmpty) }
        }.padding(20).frame(width: 420)
    }
}
