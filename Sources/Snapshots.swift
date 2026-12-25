// Snapshots: APFS clones of the whole bottle (cp -c = clonefile: instant, shares blocks until changed).
import Foundation

struct Snapshots {
    var bottlePath = bottle
    var dir = snapDir
    var stop: () -> Bool = { stopBottle() }
    var useTrash = true // user-facing deletes go to the Finder Trash so a mistake can be undone
    let fm = FileManager.default

    static let stampFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HH-mm-ss" // sorts by time as text
        return f
    }()

    func list() -> [String] {
        ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter { !$0.hasPrefix(".") }.sorted(by: >)
    }

    /// A snapshot name must be a single safe path component.
    func check(name: String) throws -> String {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.hasPrefix(".") else {
            throw LiquorError(L("Invalid snapshot name: \(name)", "유효하지 않은 스냅샷 이름입니다: \(name)"))
        }
        return "\(dir)/\(name)"
    }

    func looksLikeBottle(_ path: String) -> Bool {
        (fm.fileExists(atPath: "\(path)/winpc.conf") || fm.fileExists(atPath: "\(path)/cxbottle.conf")) && fm.fileExists(atPath: "\(path)/drive_c")
    }

    func clone(_ from: String, _ to: String) throws {
        guard !fm.fileExists(atPath: to) else { throw LiquorError(L("Destination already exists: \(to)", "대상 경로가 이미 존재합니다: \(to)")) } // cp into an existing dir would nest
        let r = sh("/bin/cp", ["-c", "-R", from, to], timeout: 1800)
        guard r.ok, looksLikeBottle(to) else {
            try? fm.removeItem(atPath: to)
            throw LiquorError(L("Clone failed (exit \(r.code)) \(r.out.prefix(200))", "복제 실패 (코드 \(r.code)) \(r.out.prefix(200))"))
        }
    }

    @discardableResult
    func take(label: String, now: Date = Date()) throws -> String {
        let clean = label.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".")))
        var name = Self.stampFormat.string(from: now) + (clean.isEmpty ? "" : " \(clean)")
        var n = 2
        while fm.fileExists(atPath: "\(dir)/\(name)") { name = Self.stampFormat.string(from: now) + "-\(n)" + (clean.isEmpty ? "" : " \(clean)"); n += 1 }
        let dest = try check(name: name)
        guard looksLikeBottle(bottlePath) else { throw LiquorError(L("Windows PC directory not found: \(bottlePath)", "Windows PC 폴더를 찾을 수 없습니다: \(bottlePath)")) }
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        guard stop() else { throw LiquorError(L("Timed out stopping Windows PC before snapshot.", "Windows PC 종료 시간 초과로 스냅샷 생성을 중단했습니다.")) }
        try clone(bottlePath, dest)
        return name
    }

    /// Old bottle is moved aside first and only removed after the new copy checks out; any failure puts it back.
    func restore(_ name: String) throws {
        let src = try check(name: name)
        guard looksLikeBottle(src) else { throw LiquorError(L("Corrupted snapshot: \(name)", "손상된 스냅샷입니다: \(name)")) }
        guard stop() else { throw LiquorError(L("Timed out stopping Windows PC before restore.", "Windows PC 종료 시간 초과로 복구를 중단했습니다.")) }
        let aside = bottlePath + ".before-restore-\(Self.stampFormat.string(from: Date()))"
        try fm.moveItem(atPath: bottlePath, toPath: aside) // throws -> nothing changed
        do {
            try clone(src, bottlePath)
        } catch {
            try? fm.removeItem(atPath: bottlePath)
            do { try fm.moveItem(atPath: aside, toPath: bottlePath) }
            catch { throw LiquorError(L("Restore failed — previous Windows PC preserved at: \(aside)", "복구 실패 — 기존 Windows PC 백업 위치: \(aside)")) }
            throw error
        }
        try? fm.removeItem(atPath: aside)
    }

    func delete(_ name: String) throws {
        let p = try check(name: name)
        // broken snapshots must be deletable too: only require a real directory directly inside `dir`
        let a = try fm.attributesOfItem(atPath: p)
        guard a[.type] as? FileAttributeType == .typeDirectory else { throw LiquorError(L("Not a directory, skipping delete: \(name)", "디렉터리가 아니므로 삭제를 건너뛰었습니다: \(name)")) }
        if useTrash { try fm.trashItem(at: URL(fileURLWithPath: p), resultingItemURL: nil) } else { try fm.removeItem(atPath: p) }
    }
}
