// Core: paths, process runner, PC config (env vars) editing.
import Foundation

let home = FileManager.default.homeDirectoryForCurrentUser.path
// Liquor Engine 1.0 (engine/): Wine 10 core built from source + open-source graphics translators (DXMT, DXVK, optional D3DMetal).
let support = ProcessInfo.processInfo.environment["LIQUOR_SUPPORT_DIR"]
    ?? ProcessInfo.processInfo.environment["WINPC_SUPPORT_DIR"]
    ?? "\(home)/Library/Application Support/Liquor"
let runtime = ProcessInfo.processInfo.environment["LIQUOR_ENGINE_DIR"]
    ?? ProcessInfo.processInfo.environment["WINPC_ENGINE_DIR"]
    ?? "\(support)/LiquorEngine"
let wineExe = "\(runtime)/bin/wine"
let wineserverExe = "\(runtime)/bin/wineserver"
let iconxExe = Bundle.main.path(forResource: "iconx", ofType: "exe") ?? ""
// One bottle (Wine prefix) = one computer. Programs run inside the chosen computer as Mac windows.
let firstPCName = "Main"
/// The first computer lives where it was created; test mode swaps it for a throwaway bottle.
let firstPCPath = ProcessInfo.processInfo.environment["LIQUOR_BOTTLE_DIR"]
    ?? ProcessInfo.processInfo.environment["WINPC_BOTTLE_DIR"]
    ?? "\(support)/PCs/\(firstPCName)"
let pcsDir = "\(support)/PCs"
func pcPath(_ name: String) -> String { name == firstPCName ? firstPCPath : "\(pcsDir)/\(name)" }
func pcNames() -> [String] {
    let fm = FileManager.default
    let more = ((try? fm.contentsOfDirectory(atPath: pcsDir)) ?? []).filter { $0 != firstPCName && fm.fileExists(atPath: "\(pcsDir)/\($0)/drive_c") }.sorted()
    return (fm.fileExists(atPath: firstPCPath) ? [firstPCName] : []) + more
}
/// The current computer. Changed only by PC.switchPC while no job runs.
var pcName = UserDefaults.standard.string(forKey: "pc").flatMap { pcNames().contains($0) ? $0 : nil } ?? pcNames().first ?? firstPCName
var bottle: String { pcPath(pcName) }
let isTestMode = ProcessInfo.processInfo.environment["LIQUOR_BOTTLE_DIR"] != nil
    || ProcessInfo.processInfo.environment["LIQUOR_SUPPORT_DIR"] != nil
    || ProcessInfo.processInfo.environment["WINPC_BOTTLE_DIR"] != nil
    || ProcessInfo.processInfo.environment["WINPC_SUPPORT_DIR"] != nil
var snapDir: String { pcName == firstPCName ? "\(support)/Snapshots" : "\(support)/PCSnapshots/\(pcName)" }
let shimDir = "\(support)/bin"
let logDir = "\(support)/logs"
var pinsFile: String { pcName == firstPCName ? "\(support)/pins.json" : "\(support)/pins-\(pcName).json" }
/// Computer settings ([EnvironmentVariables]); the first computer keeps its original file name.
var confFile: String { confPath(prefix: bottle) }
/// Checks Liquor's managed bin dir first, then Homebrew paths (no Homebrew required once auto-fetched).
func findWinetricksBin() -> String? {
    ["\(shimDir)/winetricks", "/opt/homebrew/bin/winetricks", "/usr/local/bin/winetricks"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }
}
var cabextractBin: String? {
    ["\(shimDir)/cabextract", "/opt/homebrew/bin/cabextract", "/usr/local/bin/cabextract"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }
}

struct LiquorError: Error, CustomStringConvertible {
    let description: String
    init(_ s: String) { description = s }
}

// MARK: - process runner

struct ShellResult { let code: Int32; let out: String; var ok: Bool { code == 0 } }

/// DLL dirs (under graphics/) for a translator. wined3d = the engine's own.
func graphicsDirs(_ g: String) -> [String] {
    switch g {   // base dirs: the loader adds x86_64-windows / i386-windows / x86_64-unix itself
    case "d3dmetal", "dxmt", "dxvk": return [g]
    default: return []
    }
}

private let ensuredCacheDirs = Locked(Set<String>())

func baseEnv(_ extra: [String: String]) -> [String: String] {
    // settings and caches of the computer this command is for, not just the selected one
    let pfx = extra["WINEPREFIX"] ?? bottle
    var e = ProcessInfo.processInfo.environment
    e["PATH"] = "\(shimDir):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    // what the loader needs to find its server, DLLs and D3DMetal
    e["WINEPREFIX"] = pfx
    e["WINELOADER"] = wineExe
    e["WINESERVER"] = wineserverExe
    e["WINEDLLPATH"] = ["x86_64-windows", "i386-windows", ""].map { "\(runtime)/lib/wine/\($0)" }.joined(separator: ":")
    e["DYLD_FALLBACK_LIBRARY_PATH"] = "\(runtime)/lib:/usr/lib"   // freetype, gnutls, MoltenVK (dlopen by name)
    let hasD3DMetal = EngineManager.isD3DMetalInstalled(at: runtime)
    if hasD3DMetal {
        e["CX_APPLEGPTK_LIBD3DSHARED_PATH"] = "\(runtime)/graphics/external/libd3dshared.dylib"
    } else {
        e["CX_APPLEGPTK_LIBD3DSHARED_PATH"] = nil
    }
    e["WINEDEBUG"] = "fixme-all,warn-all"   // keep err: lines so crash logs show the cause
    e["MVK_CONFIG_LOG_LEVEL"] = "0"
    e["WINPC_NO_HOST_DRIVES"] = "1"   // engine patch: Mac USB/DMG disks never become Windows drives
    // video playback (winegstreamer): only the engine's own GStreamer plugins, registry cached per computer
    let gst = "\(runtime)/lib/gstreamer"
    e["GST_PLUGIN_SYSTEM_PATH_1_0"] = "\(gst)/lib/gstreamer-1.0"
    e["GST_PLUGIN_SCANNER_1_0"] = "\(gst)/libexec/gstreamer-1.0/gst-plugin-scanner"
    e["GST_REGISTRY_1_0"] = "\(support)/Caches/\((pfx as NSString).lastPathComponent)/gstreamer-registry.bin"
    // real VC++ 2015–2022 first when installed (winetricks vcrun2022 overrides); builtin if absent.
    // env, not registry: works while the computer is on, and children (Steam -> game) inherit it.
    Conf.envVars(file: confPath(prefix: pfx)).forEach { e[$0] = $1 }
    // Rosetta 2 AVX/AVX2/FMA (macOS 15+) and 32-bit 4 GB address space: default ON for modern games & anti-tamper,
    // overridable to "0" in winpc.conf or extra env.
    if e["ROSETTA_ADVERTISE_AVX"] == nil { e["ROSETTA_ADVERTISE_AVX"] = "1" }
    if e["WINE_LARGE_ADDRESS_AWARE"] == nil { e["WINE_LARGE_ADDRESS_AWARE"] = "1" }
    e["WINEDLLOVERRIDES"] = mergedOverrides(user: e["WINEDLLOVERRIDES"])
    extra.forEach { e[$0] = $1 }
    // graphics router: the chosen translator's DLL dirs are searched before the engine's own (engine patch).
    // "auto" (or unset): per-program choice from this computer's winpc-compat.txt, D3DMetal for the rest.
    var g = e["WINPC_GRAPHICS"] ?? e["CX_GRAPHICS_BACKEND"] ?? "auto"
    if !["d3dmetal", "dxmt", "dxvk", "wined3d"].contains(g) { g = "auto" }
    if g == "d3dmetal" && !hasD3DMetal { g = "dxmt" }
    e["WINPC_GRAPHICS"] = g
    e["CX_GRAPHICS_BACKEND"] = nil
    e["WINPC_GRAPHICS_ROOT"] = "\(runtime)/graphics"
    if g == "auto" { g = hasD3DMetal ? "d3dmetal" : "dxmt" }
    // shader caches live outside the computer, so snapshots stay small
    let cache = "\(support)/Caches/\((pfx as NSString).lastPathComponent)"
    if ensuredCacheDirs.with({ $0.insert(cache).inserted }) {
        for d in ["dxvk", "dxmt"] { try? FileManager.default.createDirectory(atPath: "\(cache)/\(d)", withIntermediateDirectories: true) }
    }
    e["DXVK_STATE_CACHE_PATH"] = "\(cache)/dxvk"
    e["DXMT_SHADER_CACHE_PATH"] = "\(cache)/dxmt"
    e["WINPC_CACHE_ROOT"] = cache   // engine: per-program folders under it (dxvk/<exe>, dxmt/<exe>)
    // optional FPS cap (power/heat control): applies cleanly to DXMT (d3d11.preferredMaxFrameRate) and DXVK
    if let raw = e["WINPC_FPS_CAP"], let cap = Int(raw), cap > 0 {
        if let merged = mergeDXMTConfig(e["DXMT_CONFIG"], fpsCap: cap) { e["DXMT_CONFIG"] = merged }
        if e["DXVK_FRAME_RATE"] == nil { e["DXVK_FRAME_RATE"] = String(cap) }
    }
    e["WINPC_GRAPHICS_DLLPATH"] = graphicsDirs(g).map { "\(runtime)/graphics/\($0)" }.joined(separator: ":")
    if e["WINPC_GRAPHICS_DLLPATH"] == "" { e["WINPC_GRAPHICS_DLLPATH"] = nil }
    return e
}

/// Merges `d3d11.preferredMaxFrameRate=<fpsCap>` into an existing semicolon-separated `DXMT_CONFIG` string.
func mergeDXMTConfig(_ existing: String?, fpsCap: Int?) -> String? {
    var parts = (existing ?? "")
        .split(separator: ";")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty && !$0.lowercased().hasPrefix("d3d11.preferredmaxframerate=") }
    if let cap = fpsCap, cap > 0 {
        parts.append("d3d11.preferredMaxFrameRate=\(cap)")
    }
    return parts.isEmpty ? nil : parts.joined(separator: ";")
}

/// Winebus gamepad input mode: DisableHidraw=1 keeps SDL2 alone active on macOS so a controller isn't read twice.
func winebusReg(disableHidraw: Bool) -> String {
    """
    [HKEY_LOCAL_MACHINE\\System\\CurrentControlSet\\Services\\winebus]
    "Enable SDL"=dword:00000001
    "DisableHidraw"=dword:\(disableHidraw ? "00000001" : "00000000")
    """
}

/// True when `system.reg` disables IOHID hidraw in winebus (SDL2-only single gamepad input).
func hidrawDisabled(in sysReg: String) -> Bool {
    let v = regValue(sysReg, key: "System\\CurrentControlSet\\Services\\winebus", name: "DisableHidraw")
        ?? regValue(sysReg, key: "System\\ControlSet001\\Services\\winebus", name: "DisableHidraw")
    return v?.lowercased() == "dword:00000001"
}

/// True when `DisableHidraw` has never been set in `system.reg` (nil, not explicitly 0 by user).
func gamepadPending(prefix: String) -> Bool {
    guard let sysReg = try? String(contentsOfFile: "\(prefix)/system.reg", encoding: .utf8) else { return false }
    let v = regValue(sysReg, key: "System\\CurrentControlSet\\Services\\winebus", name: "DisableHidraw")
        ?? regValue(sysReg, key: "System\\ControlSet001\\Services\\winebus", name: "DisableHidraw")
    return v == nil
}

/// True when `dir` is a dedicated program folder safe to APFS-clone into C:\Games (never Home, Desktop, Downloads, etc.).
func isSafeGameFolder(_ dir: String) -> Bool {
    let std = (dir as NSString).standardizingPath
    let forbidden: Set<String> = [
        "/", "/Applications", "/Users", "/tmp", "/private/tmp",
        home, "\(home)/Desktop", "\(home)/Documents", "\(home)/Downloads",
        "\(home)/Movies", "\(home)/Music", "\(home)/Pictures", "\(home)/Applications", "\(home)/Library"
    ]
    return !std.isEmpty && !forbidden.contains(std) && !std.hasPrefix("\(support)/")
}

/// Runs and waits. Output is read on its own thread until EOF and split on whole lines,
/// so multi-byte UTF-8 never breaks across chunks. code -1 = could not start, -2 = timed out.
@discardableResult
func sh(_ exe: String, _ args: [String], env: [String: String] = [:], cwd: String? = nil,
        timeout: TimeInterval = 900, onLine: ((String) -> Void)? = nil) -> ShellResult {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    // Wine env (reads the computer's settings) only for Wine and winetricks; ps/lsof/cp/curl get the plain env
    let wineish = exe == wineExe || exe == wineserverExe || exe.hasSuffix("/winetricks")
    p.environment = wineish ? baseEnv(env) : ProcessInfo.processInfo.environment.merging(env) { $1 }
    if let cwd { p.currentDirectoryURL = URL(fileURLWithPath: cwd) }
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch { return ShellResult(code: -1, out: "\(exe): \(error.localizedDescription)") }

    let buf = Locked(Data()), timedOut = Locked(false)
    let reader = DispatchGroup()
    reader.enter()
    Thread.detachNewThread {
        var pending = Data()
        let h = pipe.fileHandleForReading
        while true {
            // read(upToCount:) throws instead of raising an ObjC exception
            guard let d = try? h.read(upToCount: 65536), !d.isEmpty else { break } // EOF or error
            buf.with { $0.append(d) }
            guard let onLine else { continue }
            pending.append(d)
            while let nl = pending.firstIndex(of: 0x0A) {
                onLine(String(decoding: pending[pending.startIndex..<nl], as: UTF8.self))
                pending.removeSubrange(pending.startIndex...nl)
            }
        }
        if let onLine, !pending.isEmpty { onLine(String(decoding: pending, as: UTF8.self)) }
        reader.leave()
    }
    let killer = DispatchWorkItem {
        guard p.isRunning else { return }
        timedOut.with { $0 = true }
        p.terminate()                                             // SIGTERM, then SIGKILL after 5 s
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
    p.waitUntilExit()
    killer.cancel()
    // a grandchild may keep the pipe open: give up waiting after 5 s and return what we have (reader ends on its own later)
    _ = reader.wait(timeout: .now() + 5)
    let out = buf.with { String(decoding: $0, as: UTF8.self) }
    return ShellResult(code: timedOut.with { $0 } ? -2 : p.terminationStatus, out: out)
}

/// Value guarded by a lock; a class so closures that outlive the call never touch freed memory.
final class Locked<T>: @unchecked Sendable {
    private var v: T
    private let l = NSLock()
    init(_ v: T) { self.v = v }
    func with<R>(_ f: (inout T) -> R) -> R { l.lock(); defer { l.unlock() }; return f(&v) }
}

/// Starts without waiting (GUI programs). Output goes to a log file for diagnosis.
@discardableResult
func spawn(_ exe: String, _ args: [String], cwd: String? = nil, log: String? = nil, prefix: String = bottle,
           extraEnv: [String: String] = [:], onExit: ((Int32) -> Void)? = nil) throws -> Process {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    var env = extraEnv
    env["WINEPREFIX"] = prefix
    p.environment = baseEnv(env)
    if let cwd { p.currentDirectoryURL = URL(fileURLWithPath: cwd) }
    if let log {
        try? FileManager.default.createDirectory(atPath: logDir, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: log, contents: nil)
        let h = FileHandle(forWritingAtPath: log)
        p.standardOutput = h
        p.standardError = h
    } else {
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
    }
    if let onExit { p.terminationHandler = { onExit($0.terminationStatus) } }
    try p.run()
    return p
}

func wine(_ args: [String], wait: Bool = false, cwd: String? = nil) {
    if wait { sh(wineExe, args, cwd: cwd) }
    else { _ = try? spawn(wineExe, args, cwd: cwd) }
}

private func shQuote(_ s: String) -> String {
    "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

/// winetricks calls plain `wine`/`wineserver`: route them to the Liquor runtime and this PC (test mode included).
/// Re-exports DYLD_FALLBACK_LIBRARY_PATH inside the shim because macOS SIP strips DYLD_* whenever /bin/sh runs.
func writeShims(prefix: String = bottle) throws {
    try FileManager.default.createDirectory(atPath: shimDir, withIntermediateDirectories: true)
    let pfx = shQuote(prefix)
    let wExe = shQuote(wineExe)
    let sExe = shQuote(wineserverExe)
    let libPath = shQuote("\(runtime)/lib:/usr/lib")
    let dllPath = shQuote(["x86_64-windows", "i386-windows", ""].map { "\(runtime)/lib/wine/\($0)" }.joined(separator: ":"))
    let w = "#!/bin/sh\nWINEPREFIX=\(pfx) WINELOADER=\(wExe) WINESERVER=\(sExe) WINEDLLPATH=\(dllPath) DYLD_FALLBACK_LIBRARY_PATH=\(libPath) exec \(wExe) \"$@\"\n"
    let s = "#!/bin/sh\nWINEPREFIX=\(pfx) DYLD_FALLBACK_LIBRARY_PATH=\(libPath) exec \(sExe) \"$@\"\n"
    for (n, body) in [("wine", w), ("wine64", w), ("wineserver", s)] {
        let p = "\(shimDir)/\(n)"
        try body.write(toFile: p, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: p)
    }
}

/// wineserver dir of a prefix: /tmp/.wine-<uid>/server-<dev hex>-<inode hex>. Every process of that
/// bottle maps files from it, whatever its working dir is.
func serverDir(prefix: String = bottle) -> String? {
    var st = stat()
    guard stat(prefix, &st) == 0 else { return nil }
    return "/tmp/.wine-\(getuid())/server-\(String(UInt32(bitPattern: st.st_dev), radix: 16))-\(String(UInt64(st.st_ino), radix: 16))"
}

/// Stops every process of this bottle and confirms the server is gone.
func stopBottle(prefix: String = bottle) -> Bool {
    sh(wineserverExe, ["-k"], env: ["WINEPREFIX": prefix], timeout: 30) // exit 1 just means "was not running"
    return sh(wineserverExe, ["-w"], env: ["WINEPREFIX": prefix], timeout: 60).ok // 0 also when already off (checked)
}

// MARK: - PC settings file [EnvironmentVariables]
// Lines look like: "KEY" = "VALUE". Lines we cannot parse are kept as-is, never dropped.

enum Conf {
    static let section = "[EnvironmentVariables]"
    static let kv = try! NSRegularExpression(pattern: #"^\s*"([^"]*)"\s*=\s*"(.*)"\s*$"#)

    static func parse(_ line: String) -> (String, String)? {
        let l = line.hasSuffix("\r") ? String(line.dropLast()) : line
        let r = NSRange(l.startIndex..., in: l)
        guard let m = kv.firstMatch(in: l, range: r),
              let k = Range(m.range(at: 1), in: l), let v = Range(m.range(at: 2), in: l) else { return nil }
        return (String(l[k]), String(l[v]))
    }

    static func validate(_ vars: [String: String]) throws {
        for (k, v) in vars {
            if k.isEmpty || k.contains(where: { "\"\r\n= ".contains($0) }) { throw LiquorError(L("Invalid environment variable name: \(k)", "유효하지 않은 환경 변수 이름입니다: \(k)")) }
            if v.contains(where: { "\"\r\n".contains($0) }) { throw LiquorError(L("Value cannot contain quotes or newlines: \(k)", "환경 변수 값에 따옴표 또는 줄바꿈을 포함할 수 없습니다: \(k)")) }
        }
    }

    static func envVars(file: String = confFile) -> [String: String] {
        guard let s = try? String(contentsOfFile: file, encoding: .utf8) else { return [:] }
        var inSec = false, r: [String: String] = [:]
        for line in s.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.hasPrefix("[") { inSec = t == section; continue }
            if inSec, let (k, v) = parse(line) { r[k] = v }
        }
        return r
    }

    /// Replaces all parsed key/value lines of the section with `vars`; keeps comments and unparsed lines.
    static func setEnvVars(_ vars: [String: String], file: String = confFile) throws {
        try validate(vars)
        let s = try String(contentsOfFile: file, encoding: .utf8)
        let crlf = s.contains("\r\n")
        let eol = crlf ? "\r" : ""
        let newLines = vars.keys.sorted().map { "\"\($0)\" = \"\(vars[$0]!)\"\(eol)" }
        var out: [String] = [], inSec = false, found = false
        for line in s.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.hasPrefix("[") {
                inSec = t == section
                out.append(line)
                if inSec { found = true; out += newLines }
                continue
            }
            if inSec, parse(line) != nil { continue }
            out.append(line)
        }
        if !found {
            if let last = out.last, last.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { out.removeLast() }
            out += ["\(section)\(eol)"] + newLines + [""]
        }
        try out.joined(separator: "\n").write(toFile: file, atomically: true, encoding: .utf8)
    }
}

/// Japanese & Korean game font replacements using verified built-in macOS CJK font families.
let cjkFontsReg = """
[HKEY_CURRENT_USER\\Software\\Wine\\Fonts\\Replacements]
"MS Shell Dlg"="Apple SD Gothic Neo"
"MS Shell Dlg 2"="Apple SD Gothic Neo"
"Tahoma"="Apple SD Gothic Neo"
"Segoe UI"="Apple SD Gothic Neo"
"Malgun Gothic"="Apple SD Gothic Neo"
"맑은 고딕"="Apple SD Gothic Neo"
"Gulim"="Apple SD Gothic Neo"
"굴림"="Apple SD Gothic Neo"
"Dotum"="Apple SD Gothic Neo"
"돋움"="Apple SD Gothic Neo"
"Batang"="AppleMyungjo"
"바탕"="AppleMyungjo"
"Gungsuh"="AppleMyungjo"
"궁서"="AppleMyungjo"
"MS Gothic"="Hiragino Sans"
"MS PGothic"="Hiragino Sans"
"MS UI Gothic"="Hiragino Sans"
"ＭＳ ゴシック"="Hiragino Sans"
"ＭＳ Ｐゴシック"="Hiragino Sans"
"Meiryo"="Hiragino Sans"
"Meiryo UI"="Hiragino Sans"
"メイリオ"="Hiragino Sans"
"Yu Gothic"="Hiragino Sans"
"Yu Gothic UI"="Hiragino Sans"
"游ゴシック"="Hiragino Sans"
"MS Mincho"="Hiragino Mincho ProN"
"MS PMincho"="Hiragino Mincho ProN"
"ＭＳ 明朝"="Hiragino Mincho ProN"
"ＭＳ Ｐ明朝"="Hiragino Mincho ProN"
"Yu Mincho"="Hiragino Mincho ProN"
"游明朝"="Hiragino Mincho ProN"
"""

/// True when an existing computer lacks the Japanese/Korean game font replacements in user.reg.
func fontsPending(prefix: String) -> Bool {
    guard let reg = try? String(contentsOfFile: "\(prefix)/user.reg", encoding: .utf8) else { return false }
    return regValue(reg, key: "Software\\Wine\\Fonts\\Replacements", name: "MS Gothic") == nil
}

/// Microsoft runtimes that installers (Steam redist, VC_redist, DirectX June 2010) put in system32.
/// Wine has builtin copies of all of them and would load those first; a real one, when present, wins
/// (as on Windows), else the builtin. Not here on purpose: xaudio2/xact (FAudio builtin is better on
/// macOS), xinput (winebus), mscoree (Wine Mono), ucrtbase (Wine internals).
let vcrunDlls: [String] = {
    var l: [String] = ["concrt140", "msvcp140", "msvcp140_1", "msvcp140_2", "msvcp140_atomic_wait",
                       "msvcp140_codecvt_ids", "vcamp140", "vccorlib140", "vcomp140", "vcruntime140", "vcruntime140_1"]
    for v in [80, 90, 100, 110, 120] { l += ["msvcr\(v)", "msvcp\(v)", "vcomp\(v)"] }
    l += ["atl80", "atl90", "atl100", "atl110", "d3dx11_42", "d3dx11_43"]
    for v in 33...47 { l.append("d3dcompiler_\(v)") }
    for v in 24...43 { l.append("d3dx9_\(v)") }
    for v in 33...43 { l.append("d3dx10_\(v)") }
    return l
}()

/// Runtime overrides + the user's own (winpc.conf); the user's entry for a DLL wins.
func mergedOverrides(user: String?) -> String {
    let mine = (user ?? "").split(separator: ";").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    let named = Set(mine.flatMap { $0.split(separator: "=").first.map { $0.split(separator: ",").map { n -> String in
        let t = n.trimmingCharacters(in: .whitespaces).lowercased()
        return t.hasSuffix(".dll") ? String(t.dropLast(4)) : t } } ?? [] })
    let ours = vcrunDlls.filter { !named.contains($0) }
    return (mine + (ours.isEmpty ? [] : [ours.joined(separator: ",") + "=n,b"])).joined(separator: ";")
}

/// Detects installed winetricks verbs from `winetricks.log`, native MSI/version entries in `system.reg`,
/// DLL overrides/font mappings in `user.reg`, and non-builtin native files on `drive_c`.
func detectInstalledVerbs(prefix: String = bottle) -> Set<String> {
    let fm = FileManager.default
    let wl = (try? String(contentsOfFile: "\(prefix)/winetricks.log", encoding: .utf8)) ?? ""
    var set = Set(wl.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })

    let sysRegRaw = (try? String(contentsOfFile: "\(prefix)/system.reg", encoding: .utf8)) ?? ""
    let sysReg = sysRegRaw.lowercased()
    let userRegRaw = (try? String(contentsOfFile: "\(prefix)/user.reg", encoding: .utf8)) ?? ""
    let userReg = userRegRaw.lowercased()

    // 1. Visual C++ & MFC runtimes (installed via Steam/games or winetricks)
    if !sysReg.isEmpty {
        if (sysReg.contains("vcruntimeminimum") && (sysReg.contains("}v14.") || sysReg.contains("displayversion\"=\"14.")))
            || sysReg.contains("microsoft visual c++ 2022") || sysReg.contains("microsoft visual c++ v14") {
            set.insert("vcrun2022")
        }
        if (sysReg.contains("vcruntimeminimum") && (sysReg.contains("}v12.") || sysReg.contains("displayversion\"=\"12.")))
            || sysReg.contains("microsoft visual c++ 2013") {
            set.insert("vcrun2013")
        }
        if (sysReg.contains("vcruntimeminimum") && (sysReg.contains("}v11.") || sysReg.contains("displayversion\"=\"11.")))
            || sysReg.contains("microsoft visual c++ 2012") {
            set.insert("vcrun2012")
        }
        if sysReg.contains("microsoft visual c++ 2010") { set.insert("vcrun2010") }
        if sysReg.contains("microsoft visual c++ 2008") { set.insert("vcrun2008") }
        if sysReg.contains("nvidia physx") { set.insert("physx") }
        if sysReg.contains("lav filters") { set.insert("lavfilters") }
        if sysReg.contains("microsoft .net framework 4.8")
            || regValue(sysRegRaw, key: "Software\\Microsoft\\NET Framework Setup\\NDP\\v4\\Full", name: "Version")?.hasPrefix("4.8") == true {
            set.insert("dotnet48")
        }
    }

    // 2. Non-builtin native files on drive_c (Wine 10 does not ship these as builtins)
    if fm.fileExists(atPath: "\(prefix)/drive_c/windows/system32/mfc140.dll")
        || fm.fileExists(atPath: "\(prefix)/drive_c/windows/syswow64/mfc140.dll") {
        set.insert("mfc140")
    }
    if fm.fileExists(atPath: "\(prefix)/drive_c/Program Files (x86)/NVIDIA Corporation/PhysX")
        || fm.fileExists(atPath: "\(prefix)/drive_c/Program Files/NVIDIA Corporation/PhysX") {
        set.insert("physx")
    }
    if fm.fileExists(atPath: "\(prefix)/drive_c/Program Files (x86)/LAV Filters")
        || fm.fileExists(atPath: "\(prefix)/drive_c/Program Files/LAV Filters") {
        set.insert("lavfilters")
    }
    if fm.fileExists(atPath: "\(prefix)/drive_c/windows/Fonts/sourcehansans.ttc") { set.insert("cjkfonts") }
    if fm.fileExists(atPath: "\(prefix)/drive_c/windows/Fonts/arial.ttf")
        || fm.fileExists(atPath: "\(prefix)/drive_c/windows/Fonts/times.ttf") {
        set.insert("corefonts")
    }

    // 3. Winetricks native DLL overrides & CJK font replacements in user.reg
    if !userReg.isEmpty {
        if userReg.contains("\"*d3dx9_43\"=\"native") { set.insert("d3dx9") }
        if userReg.contains("\"*d3dcompiler_47\"=\"native") { set.insert("d3dcompiler_47") }
        if userReg.contains("\"*xactengine2_0\"=\"native") || userReg.contains("\"*xaudio2_7\"=\"native") { set.insert("xact") }
        if userReg.contains("\"*quartz\"=\"native") { set.insert("directshow") }
        if userReg.contains("\"*mfplat\"=\"native") { set.insert("mf") }
        if regValue(userRegRaw, key: "Software\\Wine\\Fonts\\Replacements", name: "MS Gothic") != nil {
            set.insert("fakejapanese")
        }
    }

    // 4. Active Windows version (reflects current bottle state, replacing stale win11/win10/win7 entries)
    var activeWinVer: String? = nil
    if let v = regValue(userRegRaw, key: "Software\\Wine", name: "Version")?.lowercased(),
       ["win11", "win10", "win7"].contains(v) {
        activeWinVer = v
    } else if !sysRegRaw.isEmpty {
        let cvKey = "Software\\Microsoft\\Windows NT\\CurrentVersion"
        let build = Int(regValue(sysRegRaw, key: cvKey, name: "CurrentBuildNumber")
                        ?? regValue(sysRegRaw, key: cvKey, name: "CurrentBuild") ?? "") ?? 0
        let major = regValue(sysRegRaw, key: cvKey, name: "CurrentMajorVersionNumber")?.lowercased()
        let curVer = regValue(sysRegRaw, key: cvKey, name: "CurrentVersion")
        if build >= 22000 { activeWinVer = "win11" }
        else if build >= 10240 || major == "dword:0000000a" { activeWinVer = "win10" }
        else if build == 7601 || curVer == "6.1" { activeWinVer = "win7" }
    }
    if let activeWinVer {
        set.subtract(["win11", "win10", "win7"])
        set.insert(activeWinVer)
    }

    return set
}

/// True when a native Microsoft VC++ runtime is already installed in `system.reg` (outside winetricks).
func isNativeVCRuntimeInstalled(_ verb: String, prefix: String = bottle) -> Bool {
    guard ["vcrun2022", "vcrun2013", "vcrun2012", "vcrun2010", "vcrun2008"].contains(verb) else { return false }
    let wl = (try? String(contentsOfFile: "\(prefix)/winetricks.log", encoding: .utf8)) ?? ""
    let logSet = Set(wl.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
    return !logSet.contains(verb) && detectInstalledVerbs(prefix: prefix).contains(verb)
}

/// Appends a verb to `winetricks.log` if not already recorded.
func recordWinetricksVerb(_ verb: String, prefix: String = bottle) {
    let path = "\(prefix)/winetricks.log"
    let cur = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
    let lines = cur.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    guard !lines.contains(verb) else { return }
    let sep = cur.isEmpty || cur.hasSuffix("\n") ? "" : "\n"
    try? (cur + sep + verb + "\n").write(toFile: path, atomically: true, encoding: .utf8)
}

/// True when Microsoft installer failed with ERROR_PRODUCT_VERSION (0x666 = 1638, low byte 102):
/// a newer version of the same runtime is already installed.
func isWinetricksNewerVersionError(_ output: String) -> Bool {
    let low = output.lowercased()
    return low.contains("returned status 102")
        || low.contains("0x80070666")
        || low.contains("exit code: 0x666")
        || low.contains("newer version is installed")
}

/// True when an existing Retina computer hasn't enabled WINPC_METALFX in its config yet.
func metalFXPending(prefix: String) -> Bool {
    guard let reg = try? String(contentsOfFile: "\(prefix)/user.reg", encoding: .utf8),
          regValue(reg, key: "Software\\Wine\\Mac Driver", name: "RetinaMode") == "y" else { return false }
    let env = Conf.envVars(file: confPath(prefix: prefix))
    return env["WINPC_METALFX"] == nil
}

/// Windows 11 look (Resources/winui.reg): light theme, colors, ClearType, CJK UI/game fonts; drops CrossOver app defaults.
let winLookReg = """
; Liquor look: Wine light theme + Windows 11 light colors, ClearType, Korean/Japanese/Latin UI & game font replacements.
[HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\ThemeManager]
\"ThemeActive\"=\"1\"
\"DllName\"=\"C:\\\\windows\\\\resources\\\\themes\\\\liquor\\\\liquor.msstyles\"
\"ColorName\"=\"Blue\"
\"SizeName\"=\"NormalSize\"

[HKEY_CURRENT_USER\\Control Panel\\Desktop]
\"FontSmoothing\"=\"2\"
\"FontSmoothingType\"=dword:00000002
\"FontSmoothingGamma\"=dword:00000578
\"FontSmoothingOrientation\"=dword:00000001

[HKEY_CURRENT_USER\\Control Panel\\Colors]
\"ActiveBorder\"=\"180 180 180\"
\"ActiveTitle\"=\"255 255 255\"
\"AppWorkSpace\"=\"171 171 171\"
\"Background\"=\"0 103 192\"
\"ButtonAlternateFace\"=\"0 0 0\"
\"ButtonDkShadow\"=\"160 160 160\"
\"ButtonFace\"=\"243 243 243\"
\"ButtonHilight\"=\"255 255 255\"
\"ButtonLight\"=\"243 243 243\"
\"ButtonShadow\"=\"204 204 204\"
\"ButtonText\"=\"0 0 0\"
\"GradientActiveTitle\"=\"255 255 255\"
\"GradientInactiveTitle\"=\"243 243 243\"
\"GrayText\"=\"109 109 109\"
\"Hilight\"=\"0 103 192\"
\"HilightText\"=\"255 255 255\"
\"HotTrackingColor\"=\"0 103 192\"
\"InactiveBorder\"=\"243 243 243\"
\"InactiveTitle\"=\"243 243 243\"
\"InactiveTitleText\"=\"109 109 109\"
\"InfoText\"=\"0 0 0\"
\"InfoWindow\"=\"255 255 255\"
\"Menu\"=\"249 249 249\"
\"MenuBar\"=\"243 243 243\"
\"MenuHilight\"=\"0 103 192\"
\"MenuText\"=\"0 0 0\"
\"Scrollbar\"=\"240 240 240\"
\"TitleText\"=\"0 0 0\"
\"Window\"=\"255 255 255\"
\"WindowFrame\"=\"160 160 160\"
\"WindowText\"=\"0 0 0\"

[HKEY_CURRENT_USER\\Software\\Wine]
\"Version\"=\"win11\"

\(cjkFontsReg)

; CrossOver leftovers shown in the engine settings
[-HKEY_CURRENT_USER\\Software\\Wine\\AppDefaults\\cxcplinfo.exe]
[-HKEY_CURRENT_USER\\Software\\Wine\\AppDefaults\\cxmklnk.exe]
[-HKEY_CURRENT_USER\\Software\\Wine\\AppDefaults\\cxwget.exe]
[-HKEY_CURRENT_USER\\Software\\Wine\\AppDefaults\\winewrapper.exe]
[-HKEY_CURRENT_USER\\Software\\CrossOver]
[-HKEY_LOCAL_MACHINE\\Software\\CodeWeavers]
; Liquor lists programs itself: no Mac menu/launcher files from installers
[HKEY_CURRENT_USER\\Software\\Wine\\DllOverrides]
"winemenubuilder.exe"=""
; Gamepad single-input on macOS: keep SDL2 active and disable raw IOHID to prevent double inputs
[HKEY_LOCAL_MACHINE\\System\\CurrentControlSet\\Services\\winebus]
"Enable SDL"=dword:00000001
"DisableHidraw"=dword:00000001
"""

/// Leftovers in computers first made by CrossOver: its "open with Mac app" class (needs its closed cxnative.exe),
/// its keys, and the IE start page pointing at codeweavers.com.
let legacyReg = """
[-HKEY_LOCAL_MACHINE\\Software\\Classes\\CrossOverFallback]
[-HKEY_LOCAL_MACHINE\\Software\\CodeWeavers]
[-HKEY_CURRENT_USER\\Software\\CrossOver]
[HKEY_LOCAL_MACHINE\\Software\\Microsoft\\Internet Explorer\\Main]
"Start Page"="about:blank"
[HKEY_LOCAL_MACHINE\\Software\\Wow6432Node\\Microsoft\\Internet Explorer\\Main]
"Start Page"="about:blank"
[HKEY_CURRENT_USER\\Software\\Wine\\DllOverrides]
"winemenubuilder.exe"=""
"""

/// Removes CrossOver leftovers from a computer it made (only while off). Old files go to the Trash, not deleted.
/// Returns what was cleaned, empty if nothing.
func cleanLegacy(prefix: String = bottle, isOff: (() -> Bool)? = nil, reg: ((String) throws -> Void)? = nil) -> [String] {
    let fm = FileManager.default
    var done: [String] = []
    let conf = confPath(prefix: prefix)
    let confText = (try? String(contentsOfFile: conf, encoding: .utf8)) ?? ""
    let cx = ["system32", "syswow64"].flatMap { sys in
        ((try? fm.contentsOfDirectory(atPath: "\(prefix)/drive_c/windows/\(sys)")) ?? [])
            .filter { $0.lowercased().hasPrefix("cx") && $0.lowercased().hasSuffix(".exe") }.map { "\(sys)/\($0)" }
    }
    let sysReg = (try? String(contentsOfFile: "\(prefix)/system.reg", encoding: .utf8)) ?? ""
    let regDirty = legacyRegDirty(sysReg)
    guard confText.contains("[Bottle]") || !cx.isEmpty || regDirty else { return [] }
    guard (isOff ?? { Procs.pidsInBottle(prefix).isEmpty })() else { return [] }
    let trash = "\(home)/.Trash/Liquor-CrossOver-leftovers-\((prefix as NSString).lastPathComponent)-\(Int(Date().timeIntervalSince1970))"
    if confText.contains("[Bottle]") {
        // keep only this computer's settings section; the rest is CrossOver's bottle manager config
        try? fm.createDirectory(atPath: trash, withIntermediateDirectories: true)
        try? fm.copyItem(atPath: conf, toPath: "\(trash)/\((conf as NSString).lastPathComponent)")
        var keep: [String] = [], inSec = false
        for l in confText.components(separatedBy: "\n") {
            let t = l.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("[") { inSec = t == Conf.section }
            if inSec && !t.hasPrefix(";") { keep.append(l) }
        }
        if (try? (keep.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n")
            .write(toFile: conf, atomically: true, encoding: .utf8)) != nil { done.append("설정 파일") }
    }
    if !cx.isEmpty {
        var moved = 0
        for f in cx {
            try? fm.createDirectory(atPath: "\(trash)/\((f as NSString).deletingLastPathComponent)", withIntermediateDirectories: true)
            if (try? fm.moveItem(atPath: "\(prefix)/drive_c/windows/\(f)", toPath: "\(trash)/\(f)")) != nil { moved += 1 }
        }
        if moved > 0 { done.append("예전 도구 \(moved)개") }
    }
    if regDirty, (try? (reg ?? { try importReg($0, prefix: prefix) })(legacyReg)) != nil { done.append("레지스트리") }
    return done
}


/// Engine files a computer needs in its own system dirs: the DXMT bridge is imported by name, so it must exist there
/// (64-bit in system32, 32-bit in syswow64).
func prepareEngine(prefix: String = bottle) {
    let fm = FileManager.default
    for (arch, sys) in [("x86_64-windows", "system32"), ("i386-windows", "syswow64")] {
        let src = "\(runtime)/graphics/dxmt/\(arch)/winemetal.dll", dst = "\(prefix)/drive_c/windows/\(sys)/winemetal.dll"
        guard fm.fileExists(atPath: "\(prefix)/drive_c/windows/\(sys)"), fm.fileExists(atPath: src) else { continue }
        if (try? fm.attributesOfItem(atPath: dst)[.size] as? Int) != (try? fm.attributesOfItem(atPath: src)[.size] as? Int) {
            try? fm.removeItem(atPath: dst); try? fm.copyItem(atPath: src, toPath: dst)
        }
    }
}

/// Keys cleanLegacy removes (system.reg text, backslashes doubled). Only these, so a stray mention never loops.
func legacyRegDirty(_ sysReg: String) -> Bool {
    sysReg.contains("[Software\\\\Classes\\\\CrossOverFallback]") || sysReg.contains("[Software\\\\CodeWeavers")
        || sysReg.contains("\"Start Page\"=\"http://www.codeweavers.com\"")
}

/// Settings file of any computer (the first one may still have the old name).
func confPath(prefix: String) -> String {
    let fm = FileManager.default
    return fm.fileExists(atPath: "\(prefix)/winpc.conf") || !fm.fileExists(atPath: "\(prefix)/cxbottle.conf")
        ? "\(prefix)/winpc.conf" : "\(prefix)/cxbottle.conf"
}

/// Computers made before WinPC Engine 1.0 have the Windows user "crossover"; the engine now uses "User".
/// Renames the profile and its registry paths. Only while the computer is off; snapshot first. Returns true if done.
@discardableResult
func migrateUserName(prefix: String = bottle, isOff: (() -> Bool)? = nil, snapshot: (() throws -> Void)? = nil) throws -> Bool {
    let fm = FileManager.default, users = "\(prefix)/drive_c/users"
    guard fm.fileExists(atPath: "\(users)/crossover") else { return false }
    guard (isOff ?? { Procs.pidsInBottle(prefix).isEmpty })() else { return false }
    try (snapshot ?? { _ = try Snapshots(bottlePath: prefix).take(label: "사용자 이름 바꾸기 전") })()
    if fm.fileExists(atPath: "\(users)/User") {
        // the new engine already made a User profile: old data wins, User's clashing items go to a side folder.
        // A retry after a half merge just continues: what is left in crossover moves on, a new side folder each run.
        let aside = "\(users)/User-새엔진이만든것-\(Int(Date().timeIntervalSince1970))"
        try mergeDir("\(users)/crossover", into: "\(users)/User", aside: aside)
        try? fm.removeItem(atPath: "\(users)/crossover")   // empty after the merge
    } else {
        try fm.moveItem(atPath: "\(users)/crossover", toPath: "\(users)/User")
    }
    for f in ["user.reg", "system.reg", "userdef.reg"] {
        let p = "\(prefix)/\(f)"
        guard var s = try? String(contentsOfFile: p, encoding: .utf8) else { continue }
        s = s.replacingOccurrences(of: "\\\\users\\\\crossover", with: "\\\\users\\\\User", options: .caseInsensitive)
        s = s.replacingOccurrences(of: "\"CrossOver HTML engine\"", with: "\"Liquor HTML engine\"")
        try s.write(toFile: p, atomically: true, encoding: .utf8)
    }
    return true
}

/// Program name as the engine compares it: NFC, ASCII letters lowercased (engine patch does the same).
func ruleName(_ path: String) -> String {
    String(String.UnicodeScalarView((path as NSString).lastPathComponent.precomposedStringWithCanonicalMapping.unicodeScalars.map {
        ("A"..."Z").contains($0) ? Unicode.Scalar($0.value + 32)! : $0 }))
}

/// Moves everything in src into dst. On a clash dst's item moves to aside (same relative path), src's takes its place.
func mergeDir(_ src: String, into dst: String, aside: String) throws {
    let fm = FileManager.default
    for n in try fm.contentsOfDirectory(atPath: src) {
        let s = "\(src)/\(n)", d = "\(dst)/\(n)"
        var sd: ObjCBool = false, dd: ObjCBool = false
        let sIsDir = fm.fileExists(atPath: s, isDirectory: &sd) && sd.boolValue
            && (try? fm.destinationOfSymbolicLink(atPath: s)) == nil
        let exists = (try? fm.attributesOfItem(atPath: d)) != nil   // also dangling links
        if exists, sIsDir, fm.fileExists(atPath: d, isDirectory: &dd), dd.boolValue, (try? fm.destinationOfSymbolicLink(atPath: d)) == nil {
            try mergeDir(s, into: d, aside: "\(aside)/\(n)")
            try? fm.removeItem(atPath: s)
            continue
        }
        if exists {
            try fm.createDirectory(atPath: aside, withIntermediateDirectories: true)
            try fm.moveItem(atPath: d, toPath: "\(aside)/\(n)")
        }
        try fm.moveItem(atPath: s, toPath: d)
    }
}

/// Per-program overrides, support/profiles.json:
/// {"game.exe": {"graphics": "dxvk", "args": "-dx11", "locale": "ja_JP.UTF-8", "hideWine": true, "noIME": true, "screenShare": true}} (names lowercase).
struct Profile: Codable {
    var graphics: String? = nil
    var args: String? = nil
    var locale: String? = nil
    var hideWine: Bool? = nil
    var noIME: Bool? = nil
    var screenShare: Bool? = nil
}
var profilesFile: String { "\(support)/profiles.json" }
func loadProfiles() -> [String: Profile] {
    guard let d = FileManager.default.contents(atPath: profilesFile),
          let p = try? JSONDecoder().decode([String: Profile].self, from: d) else { return [:] }
    return Dictionary(p.map { (ruleName($0.key), $0.value) }, uniquingKeysWith: { a, _ in a })
}

/// This computer's rule file for the engine (<prefix>/winpc-compat.txt): only what the user chose per program.
/// Everything else the engine decides itself when a program starts (Engine 2.0: PE imports, CEF, caches).
func compatRules(profiles: [String: Profile]) -> String {
    var lines = ["# written by Liquor: <exe><TAB>graphics=<translator> | locale=<LC_ALL> | hide_wine=1 | no_ime=1 | screen_share=1 | <args appended>"]
    for (name, prof) in profiles.sorted(by: { $0.key < $1.key }) {
        if let g = prof.graphics { lines.append("\(name)\tgraphics=\(g)") }
        if let l = prof.locale, !l.isEmpty { lines.append("\(name)\tlocale=\(l)") }   // also when Steam starts it
        if prof.hideWine == true { lines.append("\(name)\thide_wine=1") }
        if prof.noIME == true { lines.append("\(name)\tno_ime=1") }
        if prof.screenShare == true { lines.append("\(name)\tscreen_share=1") }
        if let a = prof.args, !a.isEmpty { lines.append("\(name)\t\(a)") }
    }
    return lines.joined(separator: "\n") + "\n"
}

/// Registry block to enable or disable Wine's Virtual Desktop (ideal for stubborn fullscreen games over Screens/AirPlay).
func virtualDesktopReg(resolution: String) -> String {
    let valid = ["1280x720", "1600x900", "1920x1080"]
    guard valid.contains(resolution) else {
        return """
        [HKEY_CURRENT_USER\\Software\\Wine\\Explorer]
        "Desktop"=-
        """
    }
    return """
    [HKEY_CURRENT_USER\\Software\\Wine\\Explorer]
    "Desktop"="Default"

    [HKEY_CURRENT_USER\\Software\\Wine\\Explorer\\Desktops]
    "Default"="\(resolution)"
    """
}

/// Reads the configured Virtual Desktop resolution from `user.reg`, or `"off"` if disabled.
func readVirtualDesktop(in userReg: String) -> String {
    guard let name = regValue(userReg, key: "Software\\Wine\\Explorer", name: "Desktop"), !name.isEmpty else {
        return "off"
    }
    guard let res = regValue(userReg, key: "Software\\Wine\\Explorer\\Desktops", name: name),
          ["1280x720", "1600x900", "1920x1080"].contains(res) else { return "off" }
    return res
}

private let rulesQueue = DispatchQueue(label: "liquor.rules")   // one writer at a time

func writeCompatRules(prefix: String = bottle) {
    rulesQueue.sync {
        try? compatRules(profiles: loadProfiles()).write(toFile: "\(prefix)/winpc-compat.txt", atomically: true, encoding: .utf8)
    }
}

// MARK: - what the Mac shares with a computer: only the Downloads folder (user decision 2026-12-17)

let macDownloads = "\(home)/Downloads"
private let localFolders = ["Documents", "Music", "Pictures", "Videos", "Desktop"]

/// Can a program at this Mac path run inside the computer? (its own C: drive, or the shared Downloads = D:)
func reachable(_ path: String, prefix: String = bottle) -> Bool { winPath(path, prefix: prefix) != nil }

/// Windows path of a Mac path the computer can see (C: = its drive_c, D: = Mac Downloads); nil otherwise.
func winPath(_ path: String, prefix: String = bottle) -> String? {
    let c = "\(prefix)/drive_c/", d = macDownloads + "/"
    let rest = path.hasPrefix(c) ? "C:\\" + path.dropFirst(c.count) : path.hasPrefix(d) ? "D:\\" + path.dropFirst(d.count) : nil
    return rest?.replacingOccurrences(of: "/", with: "\\")
}

/// Inverse of winPath: converts a Windows path (C:\... or D:\...) to its Mac path inside this computer.
func macPath(fromWinPath win: String, prefix: String = bottle) -> String? {
    let trimmed = win.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    guard trimmed.count >= 3 else { return nil }
    let drive = trimmed.prefix(1).uppercased()
    let sep = trimmed.dropFirst(1).prefix(2)
    guard sep == ":\\" || sep == ":/" else { return nil }
    let rel = String(trimmed.dropFirst(3)).replacingOccurrences(of: "\\", with: "/")
    switch drive {
    case "C": return "\(prefix)/drive_c/\(rel)"
    case "D": return "\(macDownloads)/\(rel)"
    default: return nil
    }
}

struct URLShortcut: Equatable {
    let url: String
    let iconFile: String?
}

/// Parses a Windows `.url` ([InternetShortcut]) file (CRLF or LF).
func parseURLShortcut(_ path: String) -> URLShortcut? {
    guard let text = (try? String(contentsOfFile: path, encoding: .utf8))
            ?? (try? String(contentsOfFile: path, encoding: .isoLatin1)) else { return nil }
    var url: String? = nil, iconFile: String? = nil
    for raw in text.components(separatedBy: .newlines) {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let eq = line.firstIndex(of: "=") else { continue }
        let key = line[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
        let val = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
        guard !val.isEmpty else { continue }
        if key == "url", url == nil { url = val }
        else if key == "iconfile", iconFile == nil { iconFile = val }
    }
    guard let u = url else { return nil }
    return URLShortcut(url: u, iconFile: iconFile)
}

/// True for launcher/app `.url` shortcuts (steam://, epic, uplay, etc.), false for plain web/mail links.
func isAppURLShortcut(_ shortcut: URLShortcut) -> Bool {
    let low = shortcut.url.lowercased()
    guard low.contains("://") else { return false }
    return !low.hasPrefix("http://") && !low.hasPrefix("https://") && !low.hasPrefix("mailto:")
}

/// True for Start Menu / Desktop shortcuts belonging to runtime codecs, uninstallers, manuals, or Windows system helpers
/// (e.g., LAV Filters Configuration -> rundll32.exe) that should not clutter the user's app grid.
func isClutterAppShortcut(relativePath: String, targetExe: String?) -> Bool {
    let lowRel = relativePath.lowercased().replacingOccurrences(of: "\\", with: "/")
    let name = ((lowRel as NSString).lastPathComponent as NSString).deletingPathExtension
    let skipNames = ["uninstall", "제거", "readme", "help", "manual", "website", "웹사이트",
                     "changelog", "release notes", "license"]
    if skipNames.contains(where: { name.contains($0) }) { return true }

    let dirs = lowRel.split(separator: "/").dropLast().map(String.init)
    let skipDirs = ["lav filters", "microsoft visual c++", "nvidia physx", "openal",
                    "administrative tools", "system tools"]
    if dirs.contains(where: { dir in skipDirs.contains(where: { dir.contains($0) }) }) { return true }

    if let exe = targetExe?.lowercased() {
        let skipExes: Set<String> = [
            "rundll32.exe", "msiexec.exe", "regsvr32.exe", "hh.exe",
            "unins000.exe", "uninst.exe", "uninstall.exe", "control.exe"
        ]
        if skipExes.contains(exe) { return true }
    }
    return false
}

/// Resolves a `steam://rungameid/<appid>` shortcut to the full Mac path of its primary game executable via appmanifest_<appid>.acf.
func steamURLMainExePath(_ url: String, prefix: String = bottle) -> String? {
    let low = url.lowercased()
    var appID: String? = nil
    for marker in ["steam://rungameid/", "steam://launch/"] {
        if let r = low.range(of: marker) {
            let digits = low[r.upperBound...].prefix { $0.isNumber }
            if !digits.isEmpty { appID = String(digits); break }
        }
    }
    guard let id = appID else { return nil }
    let steamapps = "\(prefix)/drive_c/Program Files (x86)/Steam/steamapps"
    guard let acf = try? String(contentsOfFile: "\(steamapps)/appmanifest_\(id).acf", encoding: .utf8) else { return nil }
    var installDir: String? = nil
    for line in acf.components(separatedBy: .newlines) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let parts = trimmed.split(separator: "\"", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if parts.count >= 2 && parts[0].lowercased() == "installdir" {
            installDir = parts[1]
            break
        }
    }
    guard let dirName = installDir, !dirName.isEmpty else { return nil }
    let gameRoot = "\(steamapps)/common/\(dirName)"
    let fm = FileManager.default
    guard let en = fm.enumerator(atPath: gameRoot) else { return nil }
    let skip = ["crash", "unins", "setup", "redist", "helper", "prereq", "battleye", "beservice", "easyanticheat", "dxsetup"]
    var candidates: [(path: String, size: Int64, shipping: Bool)] = []
    for case let rel as String in en {
        if rel.split(separator: "/").count > 4 { en.skipDescendants(); continue }
        let base = (rel as NSString).lastPathComponent
        let baseLow = base.lowercased()
        guard baseLow.hasSuffix(".exe") else { continue }
        if baseLow.hasSuffix("_be.exe") || baseLow.hasSuffix("_zk.exe") || skip.contains(where: { baseLow.contains($0) }) { continue }
        let full = "\(gameRoot)/\(rel)"
        let sz = (try? fm.attributesOfItem(atPath: full)[.size] as? Int64) ?? 0
        let shipping = baseLow.hasSuffix("-win64-shipping.exe") || baseLow.hasSuffix("-win32-shipping.exe")
        candidates.append((full, sz, shipping))
    }
    if let ship = candidates.filter(\.shipping).max(by: { $0.size < $1.size }) { return ship.path }
    return candidates.max(by: { $0.size < $1.size })?.path
}

/// Resolves a `steam://rungameid/<appid>` shortcut to its primary game executable rule name via appmanifest_<appid>.acf.
func steamURLMainExe(_ url: String, prefix: String = bottle) -> String? {
    steamURLMainExePath(url, prefix: prefix).map(ruleName)
}

/// A fresh file path in the computer's C:\windows\temp (Mac path, Windows path). Wine programs can't see Mac temp.
func winTempFile(_ name: String, prefix: String = bottle) -> (mac: String, win: String) {
    let dir = "\(prefix)/drive_c/windows/temp"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let n = "\(UUID().uuidString.prefix(8))-\(name)"
    return ("\(dir)/\(n)", "C:\\windows\\temp\\\(n)")
}

/// Cheap checks: a Mac folder linked other than Downloads, or a drive other than C: and D: (= Downloads).
func isolationPending(prefix: String) -> Bool {
    let fm = FileManager.default, u = "\(prefix)/drive_c/users/User"
    guard fm.fileExists(atPath: u) else { return false }
    if localFolders.contains(where: { (try? fm.destinationOfSymbolicLink(atPath: "\(u)/\($0)")) != nil }) { return true }
    if (try? fm.destinationOfSymbolicLink(atPath: "\(u)/Downloads")) != macDownloads { return true }
    let drives = ((try? fm.contentsOfDirectory(atPath: "\(prefix)/dosdevices")) ?? []).filter { $0.hasSuffix(":") || $0.hasSuffix("::") }
    return Set(drives) != ["c:", "d:"] || (try? fm.destinationOfSymbolicLink(atPath: "\(prefix)/dosdevices/d:")) != macDownloads
}

/// Makes the computer see only the Mac Downloads folder: user folders become its own, drives = C: and D:.
/// Only removes links, never files. Call while the computer is off.
func applyIsolation(prefix: String) {
    let fm = FileManager.default, u = "\(prefix)/drive_c/users/User"
    guard fm.fileExists(atPath: u) else { return }
    for n in localFolders {
        let p = "\(u)/\(n)"
        if (try? fm.destinationOfSymbolicLink(atPath: p)) != nil { try? fm.removeItem(atPath: p) }   // the link only
        try? fm.createDirectory(atPath: p, withIntermediateDirectories: true)
        // non-empty (hidden dot file), so the engine's setup never turns it back into a Mac link
        if !fm.fileExists(atPath: "\(p)/.winpc") { fm.createFile(atPath: "\(p)/.winpc", contents: Data()) }
    }
    func link(_ p: String) {
        guard (try? fm.destinationOfSymbolicLink(atPath: p)) != macDownloads else { return }
        if (try? fm.destinationOfSymbolicLink(atPath: p)) != nil || ((try? fm.contentsOfDirectory(atPath: p))?.isEmpty ?? false) {
            try? fm.removeItem(atPath: p)   // a wrong link or an empty folder; a folder with files is left alone
        }
        try? fm.createSymbolicLink(atPath: p, withDestinationPath: macDownloads)
    }
    link("\(u)/Downloads")
    let dd = "\(prefix)/dosdevices"
    for n in (try? fm.contentsOfDirectory(atPath: dd)) ?? [] where (n.hasSuffix(":") || n.hasSuffix("::")) && n != "c:" && n != "d:" {
        try? fm.removeItem(atPath: "\(dd)/\(n)")   // y: (Mac home), z: (whole Mac), old disk letters: links only
    }
    link("\(dd)/d:")
}

/// Cheap file checks: does this computer still carry the old engine's user name or CrossOver leftovers?
func legacyPending(prefix: String) -> Bool {
    let fm = FileManager.default
    if fm.fileExists(atPath: "\(prefix)/drive_c/users/crossover") { return true }
    if ((try? String(contentsOfFile: confPath(prefix: prefix), encoding: .utf8)) ?? "").contains("[Bottle]") { return true }
    for sys in ["system32", "syswow64"] {
        let names = (try? fm.contentsOfDirectory(atPath: "\(prefix)/drive_c/windows/\(sys)")) ?? []
        if names.contains(where: { $0.lowercased().hasPrefix("cx") && $0.lowercased().hasSuffix(".exe") }) { return true }
    }
    let reg = (try? String(contentsOfFile: "\(prefix)/system.reg", encoding: .utf8)) ?? ""
    return legacyRegDirty(reg)
}

/// Server plus Windows services up, so the next program starts fast. Harmless if already on.
func warmComputer(prefix: String) {
    guard FileManager.default.fileExists(atPath: "\(prefix)/drive_c") else { return }
    warmServer(prefix: prefix)
    sh(wineExe, ["cmd", "/c", "exit"], env: ["WINEPREFIX": prefix], timeout: 60)
}

/// Keeps this computer's wineserver alive between programs (faster starts). Power off still stops it.
func warmServer(prefix: String = bottle) {
    let env = baseEnv(["WINEPREFIX": prefix])
    let p = Process()
    p.executableURL = URL(fileURLWithPath: wineserverExe)
    p.arguments = ["-p"]
    p.environment = env
    p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    try? p.run()
}

/// Installs the Liquor theme file into the computer, then the Windows 11 look registry values.
func applyWinLook(prefix: String = bottle) throws {
    let dir = "\(prefix)/drive_c/windows/resources/themes/liquor"
    guard let src = Bundle.main.path(forResource: "liquor", ofType: "msstyles"),
          FileManager.default.fileExists(atPath: src) else { throw LiquorError(L("Theme file (liquor.msstyles) missing from app bundle.", "앱 번들에 테마 파일(liquor.msstyles)이 없습니다.")) }
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    try? FileManager.default.removeItem(atPath: "\(dir)/liquor.msstyles")
    try FileManager.default.copyItem(atPath: src, toPath: "\(dir)/liquor.msstyles")
    try importReg(winLookReg, prefix: prefix)
}

/// Imports registry values through regedit, then waits for wineserver to flush them to user.reg.
func importReg(_ body: String, prefix: String = bottle) throws {
    let (f, wf) = winTempFile("winpc.reg", prefix: prefix)
    defer { try? FileManager.default.removeItem(atPath: f) }
    // REGEDIT5 = UTF-16 file, safe for non-ASCII values
    let text = "Windows Registry Editor Version 5.00\r\n\r\n" + body.replacingOccurrences(of: "\n", with: "\r\n") + "\r\n"
    var data = Data([0xFF, 0xFE])
    data.append(text.data(using: .utf16LittleEndian)!)
    try data.write(to: URL(fileURLWithPath: f))
    let r = sh(wineExe, ["regedit", "/S", wf], env: ["WINEPREFIX": prefix], timeout: 120)
    if !r.ok { throw LiquorError(L("Registry write failed (exit \(r.code)).", "레지스트리 쓰기 실패 (코드 \(r.code))")) }
    if !stopBottle(prefix: prefix) { throw LiquorError(L("Timed out stopping PC to flush registry.", "레지스트리 저장을 위한 종료 시간 초과")) } // flush user.reg
}

/// Value of `"name"="..."` inside one registry key block of user.reg.
func regValue(_ reg: String, key: String, name: String) -> String? {
    let header = "\n[" + key.replacingOccurrences(of: "\\", with: "\\\\") + "]"
    guard let start = ("\n" + reg).range(of: header, options: .caseInsensitive) else { return nil }
    let full = "\n" + reg
    let rest = full[start.upperBound...]
    let block = rest.range(of: "\n[").map { rest[..<$0.lowerBound] } ?? rest
    for line in block.components(separatedBy: "\n") where line.hasPrefix("\"\(name)\"=") { // not split(): "\r\n" is one Character
        return String(line.dropFirst(name.count + 3)).trimmingCharacters(in: CharacterSet(charactersIn: "\"\r"))
    }
    return nil
}

func freeDiskGB(_ path: String = home) -> Double {
    let v = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityKey]) // real free, no purgeable
    return Double(v?.volumeAvailableCapacity ?? 0) / 1_073_741_824
}

func totalDiskGB(_ path: String = home) -> Double {
    let v = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeTotalCapacityKey])
    return Double(v?.volumeTotalCapacity ?? 0) / 1_073_741_824
}
