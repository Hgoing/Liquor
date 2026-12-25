// Resources: disk, shader/video cache, temp file, and host hardware inspection and safe cleanup.
import Foundation

struct StorageReport: Equatable {
    let freeGB: Double
    let pcBytes: Int64
    let cacheBytes: Int64
    let tempBytes: Int64
    let logBytes: Int64
    let snapshotCount: Int

    static let empty = StorageReport(freeGB: 0, pcBytes: 0, cacheBytes: 0, tempBytes: 0, logBytes: 0, snapshotCount: 0)
}

enum Resources {
    static func hostSummary() -> (cpuCores: Int, totalRAMGB: Int) {
        let pi = ProcessInfo.processInfo
        return (max(1, pi.activeProcessorCount), max(1, Int((Double(pi.physicalMemory) / 1_073_741_824).rounded())))
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let b = max(0, bytes)
        if b >= 1_073_741_824 { return String(format: "%.1f GB", Double(b) / 1_073_741_824) }
        if b >= 1_048_576 { return String(format: "%.0f MB", Double(b) / 1_048_576) }
        if b >= 1024 { return String(format: "%.0f KB", Double(b) / 1024) }
        return "\(b) B"
    }

    static func formatRAM(_ mb: Int) -> String {
        mb >= 1024 ? String(format: "%.1f GB", Double(mb) / 1024.0) : "\(mb) MB"
    }

    /// Recursively sums file sizes under `path` without ever following symlinks (so ~/Downloads is never traversed).
    static func dirSize(_ path: String) -> Int64 {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else { return 0 }
        let root = URL(fileURLWithPath: path)
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isDirectoryKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: []) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in en {
            guard let v = try? url.resourceValues(forKeys: keys) else { continue }
            if v.isSymbolicLink == true || v.isDirectory == true { continue }
            total += Int64(v.totalFileAllocatedSize ?? v.fileSize ?? 0)
        }
        return total
    }

    static func cacheDir(prefix: String, supportDir: String = support) -> String {
        "\(supportDir)/Caches/\((prefix as NSString).lastPathComponent)"
    }

    static func tempDirs(prefix: String) -> [String] {
        ["\(prefix)/drive_c/windows/temp", "\(prefix)/drive_c/설치 파일"]
    }

    static func measure(prefix: String, snapDir: String, supportDir: String = support, logDir: String = logDir) -> StorageReport {
        let fm = FileManager.default
        let snaps = ((try? fm.contentsOfDirectory(atPath: snapDir)) ?? []).filter { !$0.hasPrefix(".") }.count
        let temp = tempDirs(prefix: prefix).reduce(Int64(0)) { $0 + dirSize($1) }
        return StorageReport(
            freeGB: freeDiskGB(),
            pcBytes: dirSize("\(prefix)/drive_c"),
            cacheBytes: dirSize(cacheDir(prefix: prefix, supportDir: supportDir)),
            tempBytes: temp,
            logBytes: dirSize(logDir),
            snapshotCount: snaps
        )
    }

    /// Removes direct entries inside `dir` (never follows symlinks, keeps `dir` itself). Returns freed bytes.
    @discardableResult
    private static func emptyDir(_ dir: String) -> Int64 {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(atPath: dir) else { return 0 }
        var freed: Int64 = 0
        for item in items where !item.hasPrefix(".") {
            let full = "\(dir)/\(item)"
            if (try? fm.destinationOfSymbolicLink(atPath: full)) != nil { continue }
            freed += dirSize(full)
            if let attr = try? fm.attributesOfItem(atPath: full), (attr[.type] as? FileAttributeType) != .typeDirectory {
                freed += (attr[.size] as? Int64) ?? 0
            }
            try? fm.removeItem(atPath: full)
        }
        return freed
    }

    /// Clears shader and GStreamer caches for a computer (call while off). Recreates dxvk/dxmt folders.
    @discardableResult
    static func clearCache(prefix: String, supportDir: String = support) -> Int64 {
        let dir = cacheDir(prefix: prefix, supportDir: supportDir)
        let before = dirSize(dir)
        _ = emptyDir(dir)
        for sub in ["dxvk", "dxmt"] {
            try? FileManager.default.createDirectory(atPath: "\(dir)/\(sub)", withIntermediateDirectories: true)
        }
        return before
    }

    /// Clears Windows temp (winetricks cache, SteamSetup) and copied installers inside C:\설치 파일.
    @discardableResult
    static func clearTemp(prefix: String) -> Int64 {
        var before: Int64 = 0
        for d in tempDirs(prefix: prefix) {
            before += dirSize(d)
            _ = emptyDir(d)
        }
        return before
    }

    /// Clears .log files in `logDir`.
    @discardableResult
    static func clearLogs(in dir: String = logDir) -> Int64 {
        let fm = FileManager.default
        let before = dirSize(dir)
        for f in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where f.hasSuffix(".log") {
            try? fm.removeItem(atPath: "\(dir)/\(f)")
        }
        return before
    }
}
