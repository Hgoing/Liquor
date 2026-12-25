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
            throw LiquorError("스냅샷 이름이 잘못됐어요: \(name)")
        }
        return "\(dir)/\(name)"
    }

    func looksLikeBottle(_ path: String) -> Bool {
        (fm.fileExists(atPath: "\(path)/winpc.conf") || fm.fileExists(atPath: "\(path)/cxbottle.conf")) && fm.fileExists(atPath: "\(path)/drive_c")
    }

    func clone(_ from: String, _ to: String) throws {
        guard !fm.fileExists(atPath: to) else { throw LiquorError("이미 있어요: \(to)") } // cp into an existing dir would nest
        let r = sh("/bin/cp", ["-c", "-R", from, to], timeout: 1800)
        guard r.ok, looksLikeBottle(to) else {
            try? fm.removeItem(atPath: to)
            throw LiquorError("복제 실패 (코드 \(r.code)) \(r.out.prefix(200))")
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
        guard looksLikeBottle(bottlePath) else { throw LiquorError("병이 없어요: \(bottlePath)") }
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        guard stop() else { throw LiquorError("컴퓨터가 꺼지지 않아서 멈췄어요") }
        try clone(bottlePath, dest)
        return name
    }

    /// Old bottle is moved aside first and only removed after the new copy checks out; any failure puts it back.
    func restore(_ name: String) throws {
        let src = try check(name: name)
        guard looksLikeBottle(src) else { throw LiquorError("스냅샷이 망가졌어요: \(name)") }
        guard stop() else { throw LiquorError("컴퓨터가 꺼지지 않아서 멈췄어요") }
        let aside = bottlePath + ".before-restore-\(Self.stampFormat.string(from: Date()))"
        try fm.moveItem(atPath: bottlePath, toPath: aside) // throws -> nothing changed
        do {
            try clone(src, bottlePath)
        } catch {
            try? fm.removeItem(atPath: bottlePath)
            do { try fm.moveItem(atPath: aside, toPath: bottlePath) }
            catch { throw LiquorError("되돌리기 실패, 원래 병은 여기 남아 있어요: \(aside)") }
            throw error
        }
        try? fm.removeItem(atPath: aside)
    }

    func delete(_ name: String) throws {
        let p = try check(name: name)
        // broken snapshots must be deletable too: only require a real directory directly inside `dir`
        let a = try fm.attributesOfItem(atPath: p)
        guard a[.type] as? FileAttributeType == .typeDirectory else { throw LiquorError("폴더가 아니라서 지우지 않았어요: \(name)") }
        if useTrash { try fm.trashItem(at: URL(fileURLWithPath: p), resultingItemURL: nil) } else { try fm.removeItem(atPath: p) }
    }
}
