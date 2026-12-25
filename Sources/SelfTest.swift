// `Liquor --selftest`: checks the core on temp files only (never touches the real bottle).
import Foundation

func selfTest() -> Never {
    var fails = 0
    func check(_ ok: Bool, _ what: String) { print(ok ? "✓" : "✗", what); if !ok { fails += 1 } }
    let savedLangRaw = UserDefaults.standard.object(forKey: "appLanguage")
    L10n.mode = .ko
    let fm = FileManager.default
    let t = NSTemporaryDirectory() + "liquor-selftest-\(UUID().uuidString)"
    try! fm.createDirectory(atPath: t, withIntermediateDirectories: true)
    func cleanup() {
        if let raw = savedLangRaw { UserDefaults.standard.set(raw, forKey: "appLanguage") }
        else { UserDefaults.standard.removeObject(forKey: "appLanguage") }
        try? fm.removeItem(atPath: t)
    }

    // Conf: CRLF, spaces, unparsed lines kept, missing section appended, bad input refused
    let conf = "\(t)/a.conf"
    try! "[Bottle]\r\n\"Template\" = \"win11_64\"\r\n[EnvironmentVariables]\r\n;;\"PROMPT\" = \"$p$g\"\r\n\"OLD\" = \"x\"\r\nweird line\r\n[Other]\r\n\"K\" = \"v\"\r\n"
        .write(toFile: conf, atomically: true, encoding: .utf8)
    check(Conf.envVars(file: conf) == ["OLD": "x"], "conf: CRLF 파일 읽기")
    try! Conf.setEnvVars(["CX_GRAPHICS_BACKEND": "dxvk", "DXVK_HUD": "fps, memory"], file: conf)
    check(Conf.envVars(file: conf) == ["CX_GRAPHICS_BACKEND": "dxvk", "DXVK_HUD": "fps, memory"], "conf: 공백 값 쓰고 읽기")
    let after = try! String(contentsOfFile: conf, encoding: .utf8)
    check(after.contains("weird line\r\n") && after.contains(";;\"PROMPT\"") && after.contains("\"Template\" = \"win11_64\"\r\n")
          && after.contains("[Other]\r\n\"K\" = \"v\""), "conf: 다른 줄·섹션 보존, CRLF 유지")
    check((try? Conf.setEnvVars(["A": "has \"quote\""], file: conf)) == nil, "conf: 따옴표 값 거부")
    check((try? Conf.setEnvVars(["A B": "1"], file: conf)) == nil, "conf: 공백 이름 거부")
    let noSec = "\(t)/b.conf"
    try! "[Bottle]\n\"Template\" = \"win11_64\"\n".write(toFile: noSec, atomically: true, encoding: .utf8)
    try! Conf.setEnvVars(["WINEMSYNC": "1"], file: noSec)
    check(Conf.envVars(file: noSec) == ["WINEMSYNC": "1"], "conf: 섹션 없으면 추가")

    // Registry block lookup is per key
    let reg = "[Software\\\\Wine\\\\Mac Driver] 1\n\"RetinaMode\"=\"y\"\n\n[Software\\\\Other] 2\n\"RetinaMode\"=\"n\"\n"
    check(regValue(reg, key: "Software\\Wine\\Mac Driver", name: "RetinaMode") == "y", "reg: 키 구역별 읽기")
    check(regValue(reg, key: "Software\\Wine\\Nope", name: "RetinaMode") == nil, "reg: 없는 키")
    let sub = "[Software\\\\Wine\\\\Mac Driver\\\\Sub] 1\n\"RetinaMode\"=\"n\"\n\n[software\\\\wine\\\\mac driver] 2\n\"RetinaMode\"=\"y\"\n"
    check(regValue(sub, key: "Software\\Wine\\Mac Driver", name: "RetinaMode") == "y", "reg: 하위 키 무시·대소문자 무시")

    // Process names with spaces
    check(Procs.exeName("C:\\Program Files\\My Game\\My Game.exe -dx12") == "My Game.exe", "procs: 공백 경로")
    check(Procs.exeName("C:\\windows\\notepad.EXE") == "notepad.EXE", "procs: 대문자 확장자")
    check(Procs.exeName("/usr/bin/ssh host") == nil, "procs: 맥 프로세스 제외")
    check(Procs.exeName("\"C:\\Program Files\\A B\\Run Me.exe\" -x") == "Run Me.exe", "procs: 따옴표 경로")
    check(Procs.exeName("C:\\x.exe.d\\run.exe --a") == "run.exe", "procs: 중간 .exe 문자열")
    check(Procs.exeName("Y:\\Documents\\idle.exe") == "idle.exe", "procs: 병 밖 드라이브")

    // sh(): exit code, UTF-8 lines, timeout
    var lines: [String] = []
    let r = sh("/bin/sh", ["-c", "printf '한글 줄\\n둘째'; exit 3"]) { lines.append($0) }
    check(r.code == 3 && lines == ["한글 줄", "둘째"], "sh: 종료 코드·한글 줄 나누기")
    check(sh("/bin/sleep", ["5"], timeout: 0.5).code == -2, "sh: 시간 초과")
    check(sh("/nonexistent", []).code == -1, "sh: 실행 실패")

    // wineserver dir naming matches stat() of the prefix
    let sd = serverDir(prefix: t) ?? ""
    check(sd.hasPrefix("/tmp/.wine-\(getuid())/server-") && sd.split(separator: "-").count >= 3, "procs: 서버 폴더 이름")
    let tl = "\(t)/run.log"
    try! "[mvk-info] x\r\nfoo\r\nVK_KHR_y\r\nerr: missing dll\r\n".write(toFile: tl, atomically: true, encoding: .utf8)
    check(PC.logTail(tl) == ["foo", "err: missing dll"], "실행 기록 끝부분(CRLF·잡음 제거)")

    // Snapshots on a fake bottle
    let fake = "\(t)/Bottle"
    try! fm.createDirectory(atPath: "\(fake)/drive_c", withIntermediateDirectories: true)
    try! "v1".write(toFile: "\(fake)/winpc.conf", atomically: true, encoding: .utf8)
    var s = Snapshots(bottlePath: fake, dir: "\(t)/snaps", stop: { true }, useTrash: false)
    let when = Date(timeIntervalSince1970: 1_800_000_000)
    let n1 = try! s.take(label: "첫/번째", now: when)
    let n2 = try! s.take(label: "첫/번째", now: when)
    check(n1 != n2 && !n1.contains("/") && s.list().count == 2, "snap: 같은 초 두 번 → 이름 겹침 없음")
    try! "v2".write(toFile: "\(fake)/winpc.conf", atomically: true, encoding: .utf8)
    try! s.restore(n1)
    check((try? String(contentsOfFile: "\(fake)/winpc.conf", encoding: .utf8)) == "v1", "snap: 되돌리기")
    check(((try? fm.contentsOfDirectory(atPath: t)) ?? []).filter { $0.contains("before-restore") }.isEmpty, "snap: 임시 병 정리")
    try! fm.removeItem(atPath: "\(t)/snaps/\(n2)/drive_c") // broken snapshot
    check((try? s.restore(n2)) == nil && (try? String(contentsOfFile: "\(fake)/winpc.conf", encoding: .utf8)) == "v1",
          "snap: 망가진 스냅샷은 거부, 병 그대로")
    // clone failure during restore puts the old bottle back
    try! fm.createDirectory(atPath: "\(t)/snaps/fail", withIntermediateDirectories: true)
    try! "v9".write(toFile: "\(t)/snaps/fail/winpc.conf", atomically: true, encoding: .utf8)
    try! fm.createDirectory(atPath: "\(t)/snaps/fail/drive_c", withIntermediateDirectories: true)
    try! fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: "\(t)/snaps/fail/drive_c") // cp fails on this
    check((try? s.restore("fail")) == nil && (try? String(contentsOfFile: "\(fake)/winpc.conf", encoding: .utf8)) == "v1"
          && ((try? fm.contentsOfDirectory(atPath: t)) ?? []).filter { $0.contains("before-restore") }.isEmpty,
          "snap: 복제 실패 → 원래 병 복구")
    try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: "\(t)/snaps/fail/drive_c")
    try! s.delete("fail")
    check((try? s.delete(n2)) != nil, "snap: 망가진 스냅샷도 삭제")
    s.stop = { false }
    check((try? s.take(label: "x")) == nil, "snap: 안 꺼지면 중단")
    check((try? s.delete("..")) == nil && (try? s.delete("")) == nil, "snap: 이상한 이름 삭제 거부")
    try! s.delete(n1)
    check(s.list().isEmpty, "snap: 삭제")

    // PE import reader (stage 2 graphics router)
    let r2 = compatRules(profiles: ["a.exe": Profile(graphics: "dxmt", args: "-dx11"), "c.exe": Profile(graphics: nil, args: "-x")])
    check(r2.contains("a.exe\tgraphics=dxmt") && r2.contains("a.exe\t-dx11") && r2.contains("c.exe\t-x") && !r2.contains("c.exe\tgraphics"), "rules: 사용자 지정만")
    let expectedAuto = EngineManager.isD3DMetalInstalled() ? "d3dmetal" : "dxmt"
    check(baseEnv(["WINPC_GRAPHICS": "auto"])["WINPC_GRAPHICS_DLLPATH"]?.hasSuffix("/graphics/\(expectedAuto)") == true
          && baseEnv(["WINPC_GRAPHICS": "이상한값"])["WINPC_GRAPHICS"] == "auto", "router: auto·잘못된 값은 설치된 기본 엔진(\(expectedAuto)) 선택")

    let lnk = t + "/게임.lnk"
    fm.createFile(atPath: lnk, contents: Data([0x4c, 0, 0, 0]) + Data("C:\\Games\\Foo\\Game-Win64.EXE".utf8) + Data([0, 1, 2]))
    check(PC.exeName(lnk) == "game-win64.exe" && PC.exeName("/x/A.exe") == "a.exe" && PC.exeName("/x/a.txt") == nil, "rules: 바로가기 대상 이름")

    let mp = t + "/mig"
    try? fm.createDirectory(atPath: mp + "/drive_c/users/crossover/Documents", withIntermediateDirectories: true)
    try? "\"Personal\"=\"C:\\\\users\\\\crossover\\\\Documents\"\n\"x\"=\"crossover\"\n".write(toFile: mp + "/user.reg", atomically: true, encoding: .utf8)
    check((try? migrateUserName(prefix: mp, isOff: { false }, snapshot: {})) == false, "user: 켜져 있으면 안 바꿈")
    var snapped = false
    check((try? migrateUserName(prefix: mp, isOff: { true }, snapshot: { snapped = true })) == true && snapped
          && fm.fileExists(atPath: mp + "/drive_c/users/User/Documents")
          && (try? String(contentsOfFile: mp + "/user.reg", encoding: .utf8)) == "\"Personal\"=\"C:\\\\users\\\\User\\\\Documents\"\n\"x\"=\"crossover\"\n", "user: crossover → User")
    check((try? migrateUserName(prefix: mp, isOff: { true }, snapshot: {})) == false, "user: 두 번째는 할 일 없음")

    check(ruleName("/x/My Game.EXE") == "my game.exe" && ruleName("/x/\u{1112}\u{1161}\u{11AB}.exe") == "한.exe"
          && ruleName("/x/ÄB.exe") == "Äb.exe", "rules: 이름 규칙(NFC·영문만 소문자)")

    let mq = t + "/mig2/drive_c/users"
    for d in ["crossover/AppData/Roaming/Steam", "crossover/Desktop", "User/AppData/Roaming/New", "User/Desktop"] {
        try? fm.createDirectory(atPath: "\(mq)/\(d)", withIntermediateDirectories: true)
    }
    try? "old".write(toFile: mq + "/crossover/Desktop/a.lnk", atomically: true, encoding: .utf8)
    try? "new".write(toFile: mq + "/User/Desktop/a.lnk", atomically: true, encoding: .utf8)
    check((try? migrateUserName(prefix: t + "/mig2", isOff: { true }, snapshot: {})) == true
          && !fm.fileExists(atPath: mq + "/crossover") && fm.fileExists(atPath: mq + "/User/AppData/Roaming/Steam")
          && fm.fileExists(atPath: mq + "/User/AppData/Roaming/New")
          && (try? String(contentsOfFile: mq + "/User/Desktop/a.lnk", encoding: .utf8)) == "old"
          && ((try? fm.contentsOfDirectory(atPath: mq)) ?? []).contains { $0.hasPrefix("User-새엔진이만든것-") && (try? String(contentsOfFile: "\(mq)/\($0)/Desktop/a.lnk", encoding: .utf8)) == "new" }, "user: User 이미 있으면 합치기(옛 자료 우선)")

    let lp = t + "/legacy"
    for d in ["drive_c/windows/system32", "drive_c/windows/syswow64"] { try? fm.createDirectory(atPath: "\(lp)/\(d)", withIntermediateDirectories: true) }
    for f in ["system32/cxmklnk.exe", "syswow64/cxwget.exe", "system32/notepad.exe"] { fm.createFile(atPath: "\(lp)/drive_c/windows/\(f)", contents: Data()) }
    try? "[Bottle]\n\"MenuRoot\" = \"x\"\n[EnvironmentVariables]\n;; c\n\"WINEMSYNC\" = \"1\"\n[Other]\n\"a\" = \"b\"\n".write(toFile: lp + "/winpc.conf", atomically: true, encoding: .utf8)
    try? "[Software\\\\Classes\\\\CrossOverFallback]\n".write(toFile: lp + "/system.reg", atomically: true, encoding: .utf8)
    var regBody = ""
    check(cleanLegacy(prefix: lp, isOff: { false }, reg: { _ in }).isEmpty, "legacy: 켜져 있으면 안 함")
    let cl = cleanLegacy(prefix: lp, isOff: { true }, reg: { regBody = $0 })
    check(cl.count == 3 && (try? String(contentsOfFile: lp + "/winpc.conf", encoding: .utf8)) == "[EnvironmentVariables]\n\"WINEMSYNC\" = \"1\"\n"
          && !fm.fileExists(atPath: lp + "/drive_c/windows/system32/cxmklnk.exe") && fm.fileExists(atPath: lp + "/drive_c/windows/system32/notepad.exe")
          && regBody.contains("CrossOverFallback"), "legacy: 설정·cx 도구·레지스트리 정리")
    for p in (try? fm.contentsOfDirectory(atPath: home + "/.Trash")) ?? [] where p.hasPrefix("Liquor-CrossOver-leftovers-legacy-") {
        try? fm.removeItem(atPath: home + "/.Trash/" + p)   // selftest's own dummy files
    }

    // .lnk whose target name exists only as UTF-16LE (Korean)
    let klnk = t + "/한글.lnk"
    fm.createFile(atPath: klnk, contents: Data([0x4c, 0, 0, 0, 1]) + "C:\\게임\\한글게임.exe".data(using: .utf16LittleEndian)! + Data([0, 0, 7]))
    check(PC.exeName(klnk) == "한글게임.exe", "rules: 한글 바로가기 대상(UTF-16)")
    check(legacyRegDirty("\"Start Page\"=\"http://www.codeweavers.com\"") && !legacyRegDirty("; see www.codeweavers.com"), "legacy: 정확한 키만 정리 대상")
    var env = baseEnv(["WINEPREFIX": t + "/other"])
    check(env["WINEPREFIX"] == t + "/other" && env["DXVK_STATE_CACHE_PATH"]?.hasSuffix("/Caches/other/dxvk") == true, "env: 지정한 컴퓨터 기준")
    env = [:]

    // Downloads-only sharing
    let ip = t + "/iso", iu = ip + "/drive_c/users/User"
    try? fm.createDirectory(atPath: ip + "/dosdevices", withIntermediateDirectories: true)
    try? fm.createDirectory(atPath: iu + "/Desktop", withIntermediateDirectories: true)
    fm.createFile(atPath: iu + "/Desktop/keep.txt", contents: Data("x".utf8))
    for (n, d) in [("Documents", home + "/Documents"), ("Music", home + "/Music"), ("Downloads", home + "/Downloads")] {
        try? fm.createSymbolicLink(atPath: "\(iu)/\(n)", withDestinationPath: d)
    }
    for (n, d) in [("c:", "../drive_c"), ("y:", home), ("z:", "/")] { try? fm.createSymbolicLink(atPath: "\(ip)/dosdevices/\(n)", withDestinationPath: d) }
    check(isolationPending(prefix: ip), "iso: 연결 많으면 정리 대상")
    applyIsolation(prefix: ip)
    let drives = Set(((try? fm.contentsOfDirectory(atPath: ip + "/dosdevices")) ?? []))
    check(drives == ["c:", "d:"] && (try? fm.destinationOfSymbolicLink(atPath: ip + "/dosdevices/d:")) == macDownloads
          && (try? fm.destinationOfSymbolicLink(atPath: iu + "/Documents")) == nil && fm.fileExists(atPath: iu + "/Documents/.winpc")
          && (try? fm.destinationOfSymbolicLink(atPath: iu + "/Downloads")) == macDownloads
          && fm.fileExists(atPath: iu + "/Desktop/keep.txt") && fm.fileExists(atPath: home + "/Documents"), "iso: 다운로드만 연결, 파일·맥 폴더는 그대로")
    check(!isolationPending(prefix: ip), "iso: 두 번째는 할 일 없음")
    check(reachable(macDownloads + "/a.exe", prefix: ip) && reachable(ip + "/drive_c/x.exe", prefix: ip) && !reachable(home + "/Documents/a.exe", prefix: ip), "iso: 실행 가능 위치")

    check(winPath(ip + "/drive_c/Program Files/a b.exe", prefix: ip) == "C:\\Program Files\\a b.exe"
          && winPath(macDownloads + "/설치/x.exe", prefix: ip) == "D:\\설치\\x.exe" && winPath("/tmp/x.exe", prefix: ip) == nil, "iso: 윈도우 경로 변환")
    let wt = winTempFile("a.reg", prefix: ip)
    check(wt.mac.hasPrefix(ip + "/drive_c/windows/temp/") && wt.win.hasPrefix("C:\\windows\\temp\\") && wt.win.hasSuffix("-a.reg"), "iso: 임시 파일은 C: 안")

    // Crash diagnosis: missing DLLs, kernel anticheat, Japanese DRM, video codecs, NW.js/CEF, JP Shift-JIS, fallback
    let dllLog = "0024:err:module:import_dll Library d3dx9_43.dll (which is needed by L\"C:\\\\g.exe\") not found\n0024:err:module:import_dll Library VCRUNTIME140.dll (which is needed by L\"C:\\\\g.exe\") not found\n"
    let dDll = Diagnose.analyze(logText: dllLog, path: "/x/game.exe", siblingNames: [], currentLocale: nil, currentGraphics: "dxmt", nextGraphics: "dxvk")
    check(dDll.action == .installVerbs(["d3dx9", "vcrun2022"], label: "필수 패치 설치 (d3dx9, vcrun2022)"), "diag: 누락 DLL → 정확한 winetricks 패치 제안")

    let qLog = "0024:err:module:import_dll Library quartz.dll (which is needed by L\"C:\\\\vn.exe\") not found\n"
    let dQuartz = Diagnose.analyze(logText: qLog, path: "/x/vn.exe", siblingNames: [], currentLocale: nil, currentGraphics: "wined3d", nextGraphics: "d3dmetal")
    check(dQuartz.action == .installVerbs(["directshow", "lavfilters"], label: "필수 패치 설치 (directshow, lavfilters)"), "diag: quartz 누락 → directshow + lavfilters")

    let dAC = Diagnose.analyze(logText: "err:service: failed to start EasyAntiCheat_EOS", path: "/x/mp.exe", siblingNames: [], currentLocale: nil, currentGraphics: "dxmt", nextGraphics: "dxvk")
    check(dAC.action == .setArgs("-noeac", label: "오프라인 옵션으로 다시 실행 (-noeac)") && dAC.summary.contains("Easy Anti-Cheat"), "diag: EAC 감지 → 오프라인 옵션(-noeac) 제안")

    let dBE = Diagnose.analyze(logText: "err:service: service L\"BEService\" failed to start", path: "/x/arma3_x64.exe", siblingNames: [], currentLocale: nil, currentGraphics: "dxmt", nextGraphics: "dxvk")
    check(dBE.action == .setArgs("-nobattleye", label: "오프라인 옵션으로 다시 실행 (-nobattleye)") && dBE.summary.contains("BattlEye"), "diag: BattlEye 감지 → 오프라인 옵션(-nobattleye) 제안")

    let dVG = Diagnose.analyze(logText: "err:ntoskrnl: vgk.sys failed", path: "/x/val.exe", siblingNames: [], currentLocale: nil, currentGraphics: "d3dmetal", nextGraphics: "dxmt")
    check(dVG.action == .infoOnly && dVG.summary.contains("Riot Vanguard"), "diag: 커널 전용 안티치트(Vanguard)는 infoOnly")

    let dWineHide = Diagnose.analyze(logText: "Fatal: This application cannot run under Wine", path: "/x/launcher.exe", siblingNames: [], currentLocale: nil, currentGraphics: "dxmt", nextGraphics: "dxvk")
    check(dWineHide.action == .setHideWine(true, label: "Wine 환경 숨김으로 다시 실행"), "diag: Wine 탐지 거부 → Wine 환경 숨김 제안")

    let dDRM = Diagnose.analyze(logText: "err:seh: crash", path: "/x/eroge.exe", siblingNames: ["AlphaROM.dll"], currentLocale: nil, currentGraphics: "wined3d", nextGraphics: "d3dmetal")
    check(dDRM.action == .infoOnly && dDRM.summary.contains("AlphaROM"), "diag: 일본 패키지 DRM 감지")

    let dCodec = Diagnose.analyze(logText: "0024:err:quartz:filtergraph_render failed", path: "/x/op.exe", siblingNames: [], currentLocale: nil, currentGraphics: "wined3d", nextGraphics: "d3dmetal")
    check(dCodec.action == .installVerbs(["directshow", "lavfilters", "mf"], label: "동영상 코덱 설치 (DirectShow·LAV·MF)"), "diag: 동영상 코덱 오류 감지")

    let dNW = Diagnose.analyze(logText: "Check failed: !sandbox", path: "/x/Game.exe", siblingNames: ["nw.dll", "package.json"], currentLocale: nil, currentGraphics: "dxmt", nextGraphics: "dxvk")
    check(dNW.action == .setArgs("--no-sandbox --in-process-gpu --disable-gpu", label: "안전 옵션으로 다시 실행"), "diag: NW.js/Chromium 샌드박스 충돌 감지")

    let dJP1 = Diagnose.analyze(logText: "err:file: not found", path: "/x/ゲーム/BGI.exe", siblingNames: ["data.arc"], currentLocale: "ko_KR.UTF-8", currentGraphics: "wined3d", nextGraphics: "d3dmetal")
    check(dJP1.action == .setLocale("ja_JP.UTF-8", label: "일본어 로케일로 다시 실행"), "diag: 일본 게임 로케일 제안")

    let dJP2 = Diagnose.analyze(logText: "err:file: not found", path: "/x/ゲーム/BGI.exe", siblingNames: ["data.arc"], currentLocale: "ja_JP.UTF-8", currentGraphics: "wined3d", nextGraphics: "d3dmetal")
    check(dJP2.action == .setGraphics("d3dmetal", label: "D3DMETAL(으)로 다시 실행"), "diag: 이미 일본어 로케일이면 그래픽 전환으로 폴백")

    // Unpacked game folder guard vs standalone installer
    let soloDir = "\(t)/solo", gameDir = "\(t)/eroge"
    try! fm.createDirectory(atPath: soloDir, withIntermediateDirectories: true)
    try! fm.createDirectory(atPath: gameDir, withIntermediateDirectories: true)
    fm.createFile(atPath: "\(soloDir)/Setup.exe", contents: Data())
    fm.createFile(atPath: "\(gameDir)/Game.exe", contents: Data())
    fm.createFile(atPath: "\(gameDir)/data.xp3", contents: Data())
    check(!Diagnose.hasSiblingGameAssets("\(soloDir)/Setup.exe") && Diagnose.hasSiblingGameAssets("\(gameDir)/Game.exe"), "guard: 단일 설치파일 허용 · 압축 푼 게임 폴더 단일 복사 차단")

    // CJK font & Retina MetalFX pending checks + locale env propagation
    let fp = "\(t)/fontpc"
    try! fm.createDirectory(atPath: fp, withIntermediateDirectories: true)
    try! "[Software\\\\Wine\\\\Fonts\\\\Replacements] 1\n\"Malgun Gothic\"=\"Apple SD Gothic Neo\"\n\n[Software\\\\Wine\\\\Mac Driver] 2\n\"RetinaMode\"=\"y\"\n".write(toFile: "\(fp)/user.reg", atomically: true, encoding: .utf8)
    try! "[EnvironmentVariables]\n\"WINEMSYNC\" = \"1\"\n".write(toFile: "\(fp)/winpc.conf", atomically: true, encoding: .utf8)
    check(fontsPending(prefix: fp) && metalFXPending(prefix: fp), "maintain: 일본어 글꼴·MetalFX 미적용 감지")
    try! "[Software\\\\Wine\\\\Fonts\\\\Replacements] 1\n\"MS Gothic\"=\"Hiragino Sans\"\n\n[Software\\\\Wine\\\\Mac Driver] 2\n\"RetinaMode\"=\"y\"\n".write(toFile: "\(fp)/user.reg", atomically: true, encoding: .utf8)
    try! "[EnvironmentVariables]\n\"WINPC_METALFX\" = \"1\"\n".write(toFile: "\(fp)/winpc.conf", atomically: true, encoding: .utf8)
    check(!fontsPending(prefix: fp) && !metalFXPending(prefix: fp), "maintain: 적용 완료 후 재실행 안 함")
    check(mergedOverrides(user: nil).hasPrefix("concrt140,msvcp140,") && mergedOverrides(user: nil).hasSuffix("d3dx10_43=n,b"), "vcrun: 진짜 런타임 우선(n,b)")
    let mo = mergedOverrides(user: "dinput8=n,b;d3dx9_43=b")
    check(!mergedOverrides(user: "dinput8, VCRUNTIME140.dll=b").contains(",vcruntime140,"), "vcrun: 사용자 지정의 .dll·대문자·공백도 같은 DLL로 인식")
    check(mo.hasPrefix("dinput8=n,b;d3dx9_43=b;") && !mo.contains(",d3dx9_43,") && mo.contains("msvcr120"), "vcrun: 사용자 지정 유지·우선, 겹치는 항목 제외")
    check(cjkFontsReg.contains("\"MS Gothic\"=\"Hiragino Sans\"") && cjkFontsReg.contains("\"MS Mincho\"=\"Hiragino Mincho ProN\""), "fonts: 검증된 맥 일본어 글꼴 매핑 포함")
    let locEnv = baseEnv(["WINEPREFIX": fp, "LC_ALL": "ja_JP.UTF-8", "LANG": "ja_JP.UTF-8"])
    check(locEnv["LC_ALL"] == "ja_JP.UTF-8" && locEnv["LANG"] == "ja_JP.UTF-8", "locale: 프로그램별 일본어 로케일 환경변수 전달")

    // Hardware resource monitor (ps parsing)
    let psSample = """
      101  204800  12.5 C:\\Program Files\\Steam\\steam.exe -silent
      102  512000  45.0 "C:\\Games\\Demo\\Game.exe" -dx11
      103   51200   0.5 C:\\windows\\system32\\services.exe
      104  102400   5.0 C:\\Program Files\\Steam\\steam.exe --helper
      999  999999  99.0 C:\\OtherBottle\\ignored.exe
    """
    let u = Procs.parsePs(psSample, pids: [101, 102, 103, 104], cpuCores: 1)
    let u10 = Procs.parsePs("  201  512000 150.0 C:\\Games\\A\\Game.exe\n  202  102400 1200.0 C:\\Games\\B\\Heavy.exe\n", pids: [201], cpuCores: 10)
    let uClamp = Procs.parsePs("  201  512000 1200.0 C:\\Games\\A\\Game.exe\n", pids: [201], cpuCores: 10)
    check(u.processCount == 4 && u.totalRAMMB == 850 && abs(u.totalCPU - 63.0) < 0.01
          && u.running == ["Game.exe", "steam.exe"] && u.apps.first?.name == "Game.exe"
          && u.apps.first?.ramMB == 500 && u.apps.last?.ramMB == 300
          && abs(u10.totalCPU - 15.0) < 0.01 && abs((u10.apps.first?.cpu ?? 0) - 15.0) < 0.01
          && abs(uClamp.totalCPU - 100.0) < 0.01,
          "procs: 병별 RAM·CPU 코어 정규화(0~100%)·중복 앱 집계·다른 병 제외")

    // FPS cap (DXMT_CONFIG merge + DXVK_FRAME_RATE) & winebus single gamepad registry
    check(mergeDXMTConfig(nil, fpsCap: 60) == "d3d11.preferredMaxFrameRate=60"
          && mergeDXMTConfig("dxgi.forceSDR=1;d3d11.preferredMaxFrameRate=30", fpsCap: 90) == "dxgi.forceSDR=1;d3d11.preferredMaxFrameRate=90"
          && mergeDXMTConfig("d3d11.preferredMaxFrameRate=60", fpsCap: nil) == nil,
          "fps: DXMT_CONFIG 병합·교체·해제")
    let fpsEnv = baseEnv(["WINEPREFIX": fp, "WINPC_FPS_CAP": "60", "DXMT_CONFIG": "dxgi.forceSDR=1"])
    check(fpsEnv["DXMT_CONFIG"] == "dxgi.forceSDR=1;d3d11.preferredMaxFrameRate=60" && fpsEnv["DXVK_FRAME_RATE"] == "60",
          "fps: WINPC_FPS_CAP → DXMT·DXVK 동시 적용")
    check(hidrawDisabled(in: "[System\\\\ControlSet001\\\\Services\\\\winebus] 1\n\"DisableHidraw\"=dword:00000001\n")
          && !hidrawDisabled(in: "[System\\\\ControlSet001\\\\Services\\\\winebus] 1\n\"DisableHidraw\"=dword:00000000\n"),
          "gamepad: winebus DisableHidraw 레지스트리 판별")

    // Disk & cache cleanup safety: never traverses or deletes symlinks
    let rp = "\(t)/respc", rs = "\(t)/ressup", extDir = "\(t)/external-downloads"
    try! fm.createDirectory(atPath: "\(rp)/drive_c/windows/temp/winetricks-cache", withIntermediateDirectories: true)
    try! fm.createDirectory(atPath: "\(rp)/drive_c/설치 파일", withIntermediateDirectories: true)
    try! fm.createDirectory(atPath: "\(rs)/Caches/respc/dxmt", withIntermediateDirectories: true)
    try! fm.createDirectory(atPath: extDir, withIntermediateDirectories: true)
    let blob = Data(repeating: 0x41, count: 8192)
    try! blob.write(to: URL(fileURLWithPath: "\(extDir)/keep.bin"))
    try! blob.write(to: URL(fileURLWithPath: "\(rp)/drive_c/windows/temp/winetricks-cache/a.exe"))
    try! blob.write(to: URL(fileURLWithPath: "\(rp)/drive_c/설치 파일/b.exe"))
    try! blob.write(to: URL(fileURLWithPath: "\(rs)/Caches/respc/dxmt/shader.db"))
    try! fm.createSymbolicLink(atPath: "\(rp)/drive_c/windows/temp/link-out", withDestinationPath: extDir)
    let szBefore = Resources.dirSize("\(rp)/drive_c/windows/temp")
    let extSz = Resources.dirSize(extDir)
    check(szBefore > 0 && szBefore <= extSz + 16384 && Resources.clearTemp(prefix: rp) > 0
          && fm.fileExists(atPath: "\(extDir)/keep.bin")
          && !fm.fileExists(atPath: "\(rp)/drive_c/설치 파일/b.exe"),
          "res: 임시 파일 정리 시 심볼릭 링크 외부 파일 보존")
    check(Resources.clearCache(prefix: rp, supportDir: rs) > 0
          && !fm.fileExists(atPath: "\(rs)/Caches/respc/dxmt/shader.db")
          && fm.fileExists(atPath: "\(rs)/Caches/respc/dxmt"),
          "res: 셰이더 캐시 비우기 후 폴더 복원")

    // Auto Japanese locale detection (must never override Korean-patched games)
    check(Diagnose.shouldAutoJapaneseLocale("/x/VN/BGI.exe", siblingNames: ["data.arc"])
          && Diagnose.shouldAutoJapaneseLocale("/x/ゲーム/run.exe", siblingNames: ["data.xp3"])
          && !Diagnose.shouldAutoJapaneseLocale("/x/한글패치/BGI.exe", siblingNames: ["data.arc"])
          && !Diagnose.shouldAutoJapaneseLocale("/x/VN/BGI.exe", siblingNames: ["data.arc", "한글패치.txt"])
          && !Diagnose.shouldAutoJapaneseLocale("/x/Game/Game.exe", siblingNames: ["UnityPlayer.dll"]),
          "locale: 일본어 게임 자동 감지 · 한글 패치 게임은 미간섭")

    // Expanded crash diagnosis rules
    let dDx12 = Diagnose.analyze(logText: "DirectX 12 is not supported on your system", path: "/x/ue5.exe", siblingNames: [], currentLocale: nil, currentGraphics: "dxmt", nextGraphics: "dxvk")
    check(dDx12.action == .setGraphics("d3dmetal", label: "D3DMetal(DX12)로 다시 실행"), "diag: DX12 필요 게임 → D3DMetal 제안")
    let dSteam = Diagnose.analyze(logText: "Steam must be running to play this game", path: "/x/s.exe", siblingNames: [], currentLocale: nil, currentGraphics: "dxmt", nextGraphics: "dxvk")
    check(dSteam.action == .infoOnly && dSteam.summary.contains("Steam"), "diag: Steam 미실행 안내")
    let d7b = Diagnose.analyze(logText: "exit status c000007b", path: "/x/a.exe", siblingNames: [], currentLocale: nil, currentGraphics: "dxmt", nextGraphics: "dxvk")
    check(d7b.action == .installVerbs(["vcrun2022"], label: "Visual C++ 2015–2022 설치"), "diag: 0xc000007b → vcrun2022 제안")
    let dXA = Diagnose.analyze(logText: "0024:err:xaudio: failed", path: "/x/a.exe", siblingNames: [], currentLocale: nil, currentGraphics: "dxmt", nextGraphics: "dxvk")
    check(dXA.action == .installVerbs(["xact"], label: "XAudio / XACT 설치"), "diag: XAudio 오류 → xact 제안")
    let dNet = Diagnose.analyze(logText: "0024:err:mscoree: load failed", path: "/x/a.exe", siblingNames: [], currentLocale: nil, currentGraphics: "dxmt", nextGraphics: "dxvk")
    check(dNet.action == .installVerbs(["dotnet48"], label: ".NET Framework 4.8 설치"), "diag: .NET 오류 → dotnet48 제안")
    let dGL = Diagnose.analyze(logText: "wglCreateContext failed", path: "/x/a.exe", siblingNames: [], currentLocale: nil, currentGraphics: "dxmt", nextGraphics: "dxvk")
    check(dGL.action == .setGraphics("wined3d", label: "WineD3D로 다시 실행"), "diag: OpenGL 오류 → WineD3D 제안")

    // Safe folder import guard & gamepadPending (never overrides explicit 0)
    check(!isSafeGameFolder(home) && !isSafeGameFolder("\(home)/Desktop") && !isSafeGameFolder("\(home)/Downloads")
          && isSafeGameFolder("\(home)/Desktop/MyEroge"),
          "guard: 홈·바탕화면 루트 복제 차단 · 전용 게임 폴더 허용")
    let gp = "\(t)/gppc"
    try! fm.createDirectory(atPath: gp, withIntermediateDirectories: true)
    try! "[System\\\\ControlSet001\\\\Services\\\\winebus] 1\n\"Enable SDL\"=dword:00000001\n".write(toFile: "\(gp)/system.reg", atomically: true, encoding: .utf8)
    check(gamepadPending(prefix: gp), "maintain: DisableHidraw 미설정 감지")
    try! "[System\\\\ControlSet001\\\\Services\\\\winebus] 1\n\"DisableHidraw\"=dword:00000000\n".write(toFile: "\(gp)/system.reg", atomically: true, encoding: .utf8)
    check(!gamepadPending(prefix: gp), "maintain: 사용자가 DisableHidraw=0 지정 시 덮어쓰지 않음")

    // Steam kernel anti-cheat detection & incremental SteamLogWatcher (Wine logs escape `\\` in L"...")
    let pubgLog = """
    0b84:err:environ:init_peb starting L"C:\\\\Program Files (x86)\\\\Steam\\\\steamapps\\\\common\\\\Steamworks Shared\\\\_CommonRedist\\\\DotNet\\\\3.5 Client Profile\\\\DotNetFx35Client.exe" in experimental wow64 mode
    0c10:err:ntoskrnl:ZwLoadDriver failed to create driver L"\\\\Registry\\\\Machine\\\\System\\\\CurrentControlSet\\\\Services\\\\navagio": c0000001
    0028:err:environ:init_peb starting L"C:\\\\Program Files (x86)\\\\Steam\\\\steamapps\\\\common\\\\PUBG\\\\TslGame\\\\Binaries\\\\Win64\\\\TslGame_BE.exe" in experimental wow64 mode
    0124:err:service:process_send_start_message service L"BEService" failed to start
    """
    let pubgHit = Diagnose.detectSteamAntiCheat(in: pubgLog)
    check(pubgHit?.gameName == "PUBG"
          && pubgHit?.antiCheats == ["Krafton Zakynthos", "BattlEye"]
          && pubgHit?.diagnosis.action == .infoOnly,
          "steam-ac: PUBG navagio+BEService 감지 및 Steamworks Shared 제외")
    check(Diagnose.detectSteamAntiCheat(in: "0028:err:environ:init_peb starting L\"C:\\Steam\\steamapps\\common\\Among Us\\Among Us.exe\"") == nil,
          "steam-ac: 일반 게임 로그 오탐 없음")

    let dNav = Diagnose.analyze(logText: "0c10:err:ntoskrnl:ZwLoadDriver failed to create driver L\"...\\navagio\": c0000001", path: "/x/TslGame_BE.exe", siblingNames: [], currentLocale: nil, currentGraphics: "d3dmetal", nextGraphics: "dxmt")
    check(dNav.action == .infoOnly && dNav.summary.contains("Krafton Zakynthos"), "diag: navagio 직접 실행 감지")

    let sl = "\(t)/steam.log"
    try! pubgLog.write(toFile: sl, atomically: true, encoding: .utf8)
    var wStale = SteamLogWatcher()
    check(wStale.poll(logPath: sl, steamRunning: false) == nil, "steam-watch: Steam 미실행 시 기존 로그 무시")

    var wLive = SteamLogWatcher()
    let liveHit = wLive.poll(logPath: sl, steamRunning: true)
    check(liveHit?.gameName == "PUBG" && wLive.poll(logPath: sl, steamRunning: true) == nil,
          "steam-watch: 실행 중 최근 로그 감지 및 동일 경고 중복 억제")

    // Split across two polls: game launch in chunk 1, EAC failure in chunk 2
    let chunk1 = "0028:err:environ:init_peb starting L\"C:\\Steam\\steamapps\\common\\Apex Legends\\r5apex.exe\"\n"
    let chunk2 = "0124:err:service:process_send_start_message service L\"EasyAntiCheat_EOS\" failed to start\n"
    try! chunk1.write(toFile: sl, atomically: true, encoding: .utf8) // shorter than pubgLog -> simulates truncation/restart
    check(wLive.poll(logPath: sl, steamRunning: true) == nil, "steam-watch: 로그 재시작 시 오프셋 초기화·오류 없으면 nil")
    try! (chunk1 + chunk2).write(toFile: sl, atomically: true, encoding: .utf8)
    let splitHit = wLive.poll(logPath: sl, steamRunning: true)
    check(splitHit?.gameName == "Apex Legends" && splitHit?.antiCheats == ["Easy Anti-Cheat"],
          "steam-watch: 분할 폴링 간 게임명 유지 및 EAC 감지")

    // Default AVX/LAA compatibility env vars & per-program hide_wine rule
    let compatEnv = baseEnv(["WINEPREFIX": fp])
    check(compatEnv["ROSETTA_ADVERTISE_AVX"] == "1" && compatEnv["WINE_LARGE_ADDRESS_AWARE"] == "1",
          "compat: ROSETTA_ADVERTISE_AVX·WINE_LARGE_ADDRESS_AWARE 기본 활성")
    let optOutEnv = baseEnv(["WINEPREFIX": fp, "ROSETTA_ADVERTISE_AVX": "0", "WINE_LARGE_ADDRESS_AWARE": "0"])
    check(optOutEnv["ROSETTA_ADVERTISE_AVX"] == "0" && optOutEnv["WINE_LARGE_ADDRESS_AWARE"] == "0",
          "compat: AVX·LAA 명시적 0 비활성화 존중")
    let hideRules = compatRules(profiles: ["game.exe": Profile(graphics: "dxmt", args: "-noeac", locale: nil, hideWine: true, noIME: true)])
    check(hideRules.contains("game.exe\thide_wine=1") && hideRules.contains("game.exe\tno_ime=1") && hideRules.contains("game.exe\t-noeac"),
          "compat: winpc-compat.txt hide_wine=1·no_ime=1 규칙 생성")

    // .url shortcuts (Steam games vs web links) + appmanifest main exe resolution
    let urlDir = "\(t)/urlpc"
    let steamAppsDir = "\(urlDir)/drive_c/Program Files (x86)/Steam/steamapps"
    try! fm.createDirectory(atPath: "\(steamAppsDir)/common/DemoGame/DemoGame/Binaries/Win64", withIntermediateDirectories: true)
    try! fm.createDirectory(atPath: "\(steamAppsDir)/common/AmongDemo", withIntermediateDirectories: true)
    let steamUrlFile = "\(t)/Demo.url", webUrlFile = "\(t)/Support.url"
    try! "[InternetShortcut]\r\nURL=steam://rungameid/12345\r\nICONFILE=C:\\Program Files (x86)\\Steam\\steam\\games\\demo.ico\r\n".write(toFile: steamUrlFile, atomically: true, encoding: .utf8)
    try! "[InternetShortcut]\r\nURL=https://support.steampowered.com/\r\n".write(toFile: webUrlFile, atomically: true, encoding: .utf8)
    let parsedSteam = parseURLShortcut(steamUrlFile), parsedWeb = parseURLShortcut(webUrlFile)
    check(parsedSteam?.url == "steam://rungameid/12345" && parsedSteam.map(isAppURLShortcut) == true
          && parsedWeb.map(isAppURLShortcut) == false,
          "url: Steam .url 바로가기 인식 · http/https 웹 링크 제외")
    check(macPath(fromWinPath: parsedSteam!.iconFile!, prefix: urlDir) == "\(urlDir)/drive_c/Program Files (x86)/Steam/steam/games/demo.ico",
          "url: ICONFILE 윈도우 경로 → 맥 경로 변환")
    try! "\"AppState\"\n{\n\t\"appid\"\t\t\"12345\"\n\t\"installdir\"\t\t\"DemoGame\"\n}\n".write(toFile: "\(steamAppsDir)/appmanifest_12345.acf", atomically: true, encoding: .utf8)
    try! Data(repeating: 0, count: 100).write(to: URL(fileURLWithPath: "\(steamAppsDir)/common/DemoGame/DemoGame.exe"))
    try! Data(repeating: 0, count: 200).write(to: URL(fileURLWithPath: "\(steamAppsDir)/common/DemoGame/DemoGame/Binaries/Win64/DemoGame-Win64-Shipping.exe"))
    check(steamURLMainExe("steam://rungameid/12345", prefix: urlDir) == "demogame-win64-shipping.exe",
          "url: Steam appmanifest → Unreal Shipping exe 해석")
    try! "\"AppState\"\n{\n\t\"appid\"\t\t\"99999\"\n\t\"installdir\"\t\t\"AmongDemo\"\n}\n".write(toFile: "\(steamAppsDir)/appmanifest_99999.acf", atomically: true, encoding: .utf8)
    try! Data(repeating: 0, count: 500).write(to: URL(fileURLWithPath: "\(steamAppsDir)/common/AmongDemo/UnityCrashHandler64.exe"))
    try! Data(repeating: 0, count: 300).write(to: URL(fileURLWithPath: "\(steamAppsDir)/common/AmongDemo/AmongDemo.exe"))
    check(steamURLMainExe("steam://rungameid/99999", prefix: urlDir) == "amongdemo.exe",
          "url: Steam appmanifest → CrashHandler 제외 후 본체 exe 해석")

    // EngineManager: SHA-256 verification and optional Apple GPTK folder detection
    let shaFile = "\(t)/sample.bin"
    try! "liquor".data(using: .utf8)!.write(to: URL(fileURLWithPath: shaFile))
    check((try? EngineManager.sha256(fileAt: shaFile))?.count == 64, "engine: 스트리밍 SHA-256 해시 계산")
    let fakeGPTK = "\(t)/gptk/redist/lib"
    try! fm.createDirectory(atPath: "\(fakeGPTK)/external/D3DMetal.framework", withIntermediateDirectories: true)
    try! fm.createDirectory(atPath: "\(fakeGPTK)/wine/x86_64-windows", withIntermediateDirectories: true)
    fm.createFile(atPath: "\(fakeGPTK)/external/libd3dshared.dylib", contents: Data())
    fm.createFile(atPath: "\(fakeGPTK)/wine/x86_64-windows/d3d12.dll", contents: Data())
    check(EngineManager.findGPTKLibRoot(in: "\(t)/gptk") == fakeGPTK && EngineManager.findGPTKLibRoot(in: t) == nil,
          "engine: Apple GPTK redist/lib 구조 감지")

    // Static PE32/PE32+ parser & compatibility preflight (mirrors ntdll/unix/env.c)
    func makeSyntheticPE(is32Bit: Bool, imports: [String]) -> Data {
        func putU16(_ d: inout Data, _ off: Int, _ v: UInt16) {
            d[off] = UInt8(v & 0xFF); d[off + 1] = UInt8((v >> 8) & 0xFF)
        }
        func putU32(_ d: inout Data, _ off: Int, _ v: UInt32) {
            d[off] = UInt8(v & 0xFF); d[off + 1] = UInt8((v >> 8) & 0xFF)
            d[off + 2] = UInt8((v >> 16) & 0xFF); d[off + 3] = UInt8((v >> 24) & 0xFF)
        }
        var d = Data(count: 0x600)
        d[0] = 0x4D; d[1] = 0x5A // MZ
        let lfanew = 0x80
        putU32(&d, 0x3C, UInt32(lfanew))
        d[lfanew] = 0x50; d[lfanew + 1] = 0x45 // PE\0\0
        putU16(&d, lfanew + 6, 1) // NumberOfSections = 1
        let optSize: UInt16 = is32Bit ? 0xE0 : 0xF0
        putU16(&d, lfanew + 20, optSize)
        let opt = lfanew + 24
        putU16(&d, opt, is32Bit ? 0x10B : 0x20B)
        let dirs = opt + (is32Bit ? 96 : 112)
        putU32(&d, dirs - 4, 16) // NumberOfRvaAndSizes
        putU32(&d, dirs + 8, 0x1000) // Import Directory RVA -> section .rdata at VA 0x1000, raw 0x200
        let sec = opt + Int(optSize)
        putU32(&d, sec + 8, 0x400)  // VirtualSize
        putU32(&d, sec + 12, 0x1000) // VirtualAddress
        putU32(&d, sec + 16, 0x400) // SizeOfRawData
        putU32(&d, sec + 20, 0x200) // PointerToRawData
        var nameCursor = 0x300
        for (idx, dll) in imports.enumerated() {
            let descOff = 0x200 + idx * 20
            let nameRVA = UInt32(0x1000 + (nameCursor - 0x200))
            putU32(&d, descOff + 12, nameRVA)
            let bytes = Array(dll.utf8) + [0]
            for (bIdx, b) in bytes.enumerated() { d[nameCursor + bIdx] = b }
            nameCursor += bytes.count
        }
        return d
    }

    let peDir = "\(t)/pe"
    try! fm.createDirectory(atPath: peDir, withIntermediateDirectories: true)
    let dx12Exe = "\(peDir)/dx12_64.exe"
    let dx12Exe32 = "\(peDir)/dx12_32.exe"
    let dx9Exe = "\(peDir)/old_dx9.exe"
    let cefExe = "\(peDir)/launcher.exe"
    let unityDir = "\(peDir)/unity"
    try! fm.createDirectory(atPath: unityDir, withIntermediateDirectories: true)
    let unityExe = "\(unityDir)/MyUnity.exe"
    let unityDll = "\(unityDir)/UnityPlayer.dll"
    let badExe = "\(peDir)/corrupt.exe"

    try! makeSyntheticPE(is32Bit: false, imports: ["KERNEL32.dll", "d3d12.dll"]).write(to: URL(fileURLWithPath: dx12Exe))
    try! makeSyntheticPE(is32Bit: true, imports: ["d3d12.dll"]).write(to: URL(fileURLWithPath: dx12Exe32))
    try! makeSyntheticPE(is32Bit: true, imports: ["d3d9.dll"]).write(to: URL(fileURLWithPath: dx9Exe))
    try! makeSyntheticPE(is32Bit: false, imports: ["libcef.dll"]).write(to: URL(fileURLWithPath: cefExe))
    try! makeSyntheticPE(is32Bit: false, imports: ["UnityPlayer.dll"]).write(to: URL(fileURLWithPath: unityExe))
    try! makeSyntheticPE(is32Bit: false, imports: ["d3d11.dll"]).write(to: URL(fileURLWithPath: unityDll))
    try! Data("not a PE".utf8).write(to: URL(fileURLWithPath: badExe))

    let pf12Ready = PEInspector.preflight(for: dx12Exe, prefix: t, pcBackend: "auto", d3dmetalReady: true, pcDefaultLocale: "default", pcHideWine: false, pcNoIME: false, profile: nil)
    let pf12Fallback = PEInspector.preflight(for: dx12Exe, prefix: t, pcBackend: "auto", d3dmetalReady: false, pcDefaultLocale: "default", pcHideWine: false, pcNoIME: false, profile: nil)
    let pf12Dx11Arg = PEInspector.preflight(for: dx12Exe, prefix: t, pcBackend: "auto", d3dmetalReady: false, pcDefaultLocale: "default", pcHideWine: false, pcNoIME: false, profile: Profile(graphics: nil, args: "-dx11", locale: nil, hideWine: nil, noIME: nil))
    let pf32 = PEInspector.preflight(for: dx12Exe32, prefix: t, pcBackend: "auto", d3dmetalReady: true, pcDefaultLocale: "default", pcHideWine: false, pcNoIME: false, profile: nil)
    let pf9 = PEInspector.preflight(for: dx9Exe, prefix: t, pcBackend: "auto", d3dmetalReady: true, pcDefaultLocale: "default", pcHideWine: false, pcNoIME: false, profile: nil)
    let pfCef = PEInspector.preflight(for: cefExe, prefix: t, pcBackend: "auto", d3dmetalReady: true, pcDefaultLocale: "default", pcHideWine: false, pcNoIME: false, profile: nil)
    let pfUnity = PEInspector.preflight(for: unityExe, prefix: t, pcBackend: "auto", d3dmetalReady: true, pcDefaultLocale: "default", pcHideWine: false, pcNoIME: false, profile: nil)

    check(pf12Ready.resolvedBackend == "d3dmetal" && !pf12Ready.needsD3DMetalWarning && pf12Ready.pe?.is32Bit == false,
          "pe: 64비트 d3d12.dll (D3DMetal 설치) → d3dmetal 자동 라우팅")
    check(pf12Fallback.resolvedBackend == "dxmt" && pf12Fallback.needsD3DMetalWarning,
          "pe: 64비트 d3d12.dll (D3DMetal 미설치) → dxmt 폴백 및 경고")
    check(pf12Dx11Arg.resolvedBackend == "dxmt" && !pf12Dx11Arg.needsD3DMetalWarning,
          "pe: -dx11 지정 시 d3d12.dll도 dxmt 라우팅·경고 없음")
    check(pf32.resolvedBackend == "dxmt" && pf32.pe?.is32Bit == true,
          "pe: 32비트 PE32 → D3DMetal 제외하고 dxmt 자동 라우팅")
    check(pf9.resolvedBackend == "wined3d" && pf9.pe?.importsD3D9 == true,
          "pe: d3d9.dll → wined3d 자동 라우팅")
    check(pfCef.autoCEFArgs && pfCef.pe?.importsCEF == true,
          "pe: libcef.dll → CEF 안전 옵션 자동 적용 감지")
    check(pfUnity.resolvedBackend == "dxmt" && pfUnity.pe?.importsD3D11 == true,
          "pe: 형제 DLL(UnityPlayer.dll → d3d11.dll) 1단계 재귀 탐색")
    check(PEInspector.inspect(exePath: badExe) == nil,
          "pe: 손상·비PE 파일 안전 무시")

    let acEacDir = "\(peDir)/eacgame", acPubgDir = "\(peDir)/pubggame"
    try! fm.createDirectory(atPath: acEacDir, withIntermediateDirectories: true)
    try! fm.createDirectory(atPath: acPubgDir, withIntermediateDirectories: true)
    fm.createFile(atPath: "\(acEacDir)/Game.exe", contents: Data())
    fm.createFile(atPath: "\(acEacDir)/EasyAntiCheat_EOS.exe", contents: Data())
    fm.createFile(atPath: "\(acPubgDir)/TslGame_BE.exe", contents: Data())
    check(PEInspector.detectAntiCheat(exePath: "\(acEacDir)/Game.exe") == .offlineOnly(name: "Easy Anti-Cheat", suggestedArg: "-noeac")
          && PEInspector.detectAntiCheat(exePath: "\(acPubgDir)/TslGame_BE.exe") == .unsupportedKernel(name: "BattlEye + Krafton Zakynthos")
          && PEInspector.detectAntiCheat(exePath: dx9Exe) == .clear,
          "preflight: 게임 폴더 안티치트 사전 점검(EAC 오프라인 · PUBG 커널 불가 · 일반 정상)")

    // Winetricks native VC++/MFC/PhysX/Fonts/Windows version detection & 0x666 (exit status 102) newer-version handling
    let wtDir = "\(t)/wtpc"
    try! fm.createDirectory(atPath: "\(wtDir)/drive_c/windows/system32", withIntermediateDirectories: true)
    try! fm.createDirectory(atPath: "\(wtDir)/drive_c/windows/Fonts", withIntermediateDirectories: true)
    fm.createFile(atPath: "\(wtDir)/drive_c/windows/system32/mfc140.dll", contents: Data())
    fm.createFile(atPath: "\(wtDir)/drive_c/windows/Fonts/arial.ttf", contents: Data())
    try! "d3dx9\nwin10\n".write(toFile: "\(wtDir)/winetricks.log", atomically: true, encoding: .utf8)
    try! """
    [Software\\\\Microsoft\\\\Windows NT\\\\CurrentVersion] 1
    "CurrentBuildNumber"="22000"
    "InstallSource"="C:\\\\ProgramData\\\\Package Cache\\\\{CE16724D}v14.52.37025\\\\packages\\\\vcRuntimeMinimum_amd64\\\\"
    "DisplayVersion"="12.0.21005"
    "DisplayName"="NVIDIA PhysX System Software"
    """.write(toFile: "\(wtDir)/system.reg", atomically: true, encoding: .utf8)
    try! "[Software\\\\Wine\\\\Fonts\\\\Replacements] 1\n\"MS Gothic\"=\"Hiragino Sans\"\n"
        .write(toFile: "\(wtDir)/user.reg", atomically: true, encoding: .utf8)
    let det = detectInstalledVerbs(prefix: wtDir)
    check(det.contains("d3dx9") && det.contains("vcrun2022") && det.contains("vcrun2013") && !det.contains("vcrun2012")
          && det.contains("mfc140") && det.contains("physx") && det.contains("corefonts") && det.contains("fakejapanese")
          && det.contains("win11") && !det.contains("win10")
          && isNativeVCRuntimeInstalled("vcrun2022", prefix: wtDir) && !isNativeVCRuntimeInstalled("d3dx9", prefix: wtDir),
          "winetricks: 네이티브 VC++·MFC14·PhysX·글꼴·실제 Windows 버전(win11) 감지")
    check(isWinetricksNewerVersionError("Note: command wine vc_redist.x86.exe /q returned status 102. Aborting.")
          && isWinetricksNewerVersionError("Error 0x80070666: Cannot install a product when a newer version is installed.")
          && !isWinetricksNewerVersionError("Note: command wine setup.exe returned status 1. Aborting."),
          "winetricks: 0x666(status 102) 최신 버전 이미 설치됨 오류 판별")

    // Bilingual localization (English mode) & semantic version comparison
    L10n.mode = .en
    let dEn = Diagnose.analyze(logText: "0024:err:module:import_dll Library VCRUNTIME140.dll not found", path: "/x/g.exe", siblingNames: [], currentLocale: nil, currentGraphics: "dxmt", nextGraphics: "dxvk")
    let pfEn = PEInspector.preflight(for: dx12Exe, prefix: t, pcBackend: "auto", d3dmetalReady: false, pcDefaultLocale: "default", pcHideWine: false, pcNoIME: false, profile: nil)
    check(dEn.summary.contains("Missing required DLL") && pfEn.gridBadge.text == "Needs DX12" && pfEn.routingReason.contains("DXMT"),
          "l10n: English mode diagnostics & PE preflight labels")
    L10n.mode = .ko

    let verDir = "\(t)/engver"
    try! fm.createDirectory(atPath: verDir, withIntermediateDirectories: true)
    try! "Liquor Engine 1.0.0 (Wine version 10.0)\n".write(toFile: "\(verDir)/VERSION", atomically: true, encoding: .utf8)
    check(EngineManager.installedEngineVersion(at: verDir) == "1.0.0"
          && EngineManager.isVersion("1.2.0", newerThan: "1.1.2")
          && EngineManager.isVersion("1.0.1", newerThan: "1.0.0")
          && !EngineManager.isVersion("1.1.2", newerThan: "1.2.0")
          && !EngineManager.isVersion("1.2.0", newerThan: "1.2.0"),
          "version: engine VERSION 파싱 및 semantic version 비교")

    // In-app self-updater JSON & SHA256SUMS parsing
    let relJSON = """
    {"tag_name":"v1.4.0","html_url":"https://github.com/Hgoing/Liquor/releases/tag/v1.4.0","assets":[
      {"name":"Liquor-1.4.0-macos-arm64.zip","browser_download_url":"https://example.com/Liquor-1.4.0-macos-arm64.zip"},
      {"name":"SHA256SUMS.txt","browser_download_url":"https://example.com/SHA256SUMS.txt"}
    ]}
    """.data(using: .utf8)!
    let parsedUpd = EngineManager.parseReleaseJSON(relJSON, currentVersion: "1.3.0")
    let fakeHash = String(repeating: "a", count: 64)
    let sumsText = "\(fakeHash)  Liquor-1.4.0-macos-arm64.zip\n"
    check(parsedUpd?.latestVersion == "1.4.0"
          && parsedUpd?.zipName == "Liquor-1.4.0-macos-arm64.zip"
          && parsedUpd?.sumsURL == "https://example.com/SHA256SUMS.txt"
          && EngineManager.parseReleaseJSON(relJSON, currentVersion: "1.4.0") == nil
          && EngineManager.parseSHA256Sums(sumsText, filename: "Liquor-1.4.0-macos-arm64.zip") == fakeHash
          && EngineManager.parseSHA256Sums(sumsText, filename: "other.zip") == nil,
          "updater: GitHub Release JSON 및 SHA256SUMS.txt 파싱 검증")

    // Screen Sharing / AirPlay per-app rule & Virtual Desktop registry helpers
    let ssRules = compatRules(profiles: ["remote.exe": Profile(graphics: "dxmt", screenShare: true)])
    let vdReg1080 = virtualDesktopReg(resolution: "1920x1080")
    let vdUserReg = "[Software\\\\Wine\\\\Explorer] 1\n\"Desktop\"=\"Default\"\n\n[Software\\\\Wine\\\\Explorer\\\\Desktops] 2\n\"Default\"=\"1920x1080\"\n"
    check(ssRules.contains("remote.exe\tscreen_share=1")
          && vdReg1080.contains("\"Default\"=\"1920x1080\"")
          && virtualDesktopReg(resolution: "off").contains("\"Desktop\"=-")
          && readVirtualDesktop(in: vdUserReg) == "1920x1080"
          && readVirtualDesktop(in: "") == "off",
          "remote-play: screen_share=1 규칙 생성 및 가상 데스크톱 레지스트리 읽기/쓰기")

    // Winetricks shims must re-export DYLD_FALLBACK_LIBRARY_PATH inside #!/bin/sh so macOS SIP cannot strip it
    let shimPrefix = "\(t)/PC With Space"
    try! writeShims(prefix: shimPrefix)
    let wineShimBody = (try? String(contentsOfFile: "\(shimDir)/wine", encoding: .utf8)) ?? ""
    let serverShimBody = (try? String(contentsOfFile: "\(shimDir)/wineserver", encoding: .utf8)) ?? ""
    check(wineShimBody.contains("DYLD_FALLBACK_LIBRARY_PATH='\(runtime)/lib:/usr/lib'")
          && wineShimBody.contains("WINEDLLPATH=")
          && wineShimBody.contains("WINELOADER=")
          && wineShimBody.contains("WINEPREFIX='\(shimPrefix)'")
          && serverShimBody.contains("DYLD_FALLBACK_LIBRARY_PATH='\(runtime)/lib:/usr/lib'"),
          "shims: macOS SIP 대비 DYLD_FALLBACK_LIBRARY_PATH·WINEDLLPATH·공백 경로 재주입")

    // Runtime/codec Start Menu utility shortcuts (e.g. LAV Filters -> rundll32.exe) must be hidden from the app grid
    check(isClutterAppShortcut(relativePath: "LAV Filters/LAV Audio Configuration.lnk", targetExe: "rundll32.exe")
          && isClutterAppShortcut(relativePath: "SomeApp/Settings.lnk", targetExe: "rundll32.exe")
          && isClutterAppShortcut(relativePath: "Game/Uninstall Game.lnk", targetExe: "unins000.exe")
          && !isClutterAppShortcut(relativePath: "Steam/Steam.lnk", targetExe: "steam.exe")
          && !isClutterAppShortcut(relativePath: "Among Us.url", targetExe: nil),
          "apps: LAV Filters·rundll32·언인스톨러 바로가기 숨김 및 일반 게임/스팀 유지")

    cleanup()
    print(fails == 0 ? "selftest ok" : "selftest FAILED: \(fails)")
    exit(fails == 0 ? 0 : 1)
}
