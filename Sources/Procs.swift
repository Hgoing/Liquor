// Which Windows programs are running in this bottle.
import Foundation

struct ProcStat: Identifiable, Equatable {
    let id: String
    let name: String
    let ramMB: Int
    let cpu: Double
}

struct BottleUsage: Equatable {
    let running: [String]
    let totalRAMMB: Int
    let totalCPU: Double
    let processCount: Int
    let apps: [ProcStat]

    static let empty = BottleUsage(running: [], totalRAMMB: 0, totalCPU: 0, processCount: 0, apps: [])
}

enum Procs {
    static let hidden: Set<String> = ["services.exe", "winedevice.exe", "plugplay.exe", "svchost.exe", "explorer.exe",
                                      "rpcss.exe", "winewrapper.exe", "conhost.exe", "start.exe", "tabtip.exe",
                                      "wineboot.exe", "rundll32.exe", "winemenubuilder.exe", "cxmenu.exe"]

    /// "C:\Program Files\My Game\My Game.exe -arg" -> "My Game.exe"; quoted paths too. Nil for non-Windows lines.
    static func exeName(_ command: String) -> String? {
        var c = Substring(command)
        if c.hasPrefix("\"") { c = c.dropFirst(); if let q = c.firstIndex(of: "\"") { c = c[..<q] } }
        guard c.range(of: #"^[A-Za-z]:\\"#, options: .regularExpression) != nil else { return nil }
        // first ".exe" that ends the path (end of text or a space), so "C:\x.exe.d\run.exe" -> "run.exe"
        var from = c.startIndex
        while let r = c.range(of: ".exe", options: .caseInsensitive, range: from..<c.endIndex) {
            if r.upperBound == c.endIndex || c[r.upperBound] == " " {
                return c[..<r.upperBound].split(separator: "\\").last.map(String.init)
            }
            from = r.upperBound
        }
        return nil
    }

    /// Processes that have files open in this bottle's wineserver dir (see serverDir) — any cwd, other bottles excluded.
    static func pidsInBottle(_ prefix: String = bottle) -> Set<Int32> {
        guard let dir = serverDir(prefix: prefix), FileManager.default.fileExists(atPath: dir) else { return [] }
        let r = sh("/usr/sbin/lsof", ["-Fp", "+d", dir], timeout: 20)
        return Set(r.out.components(separatedBy: "\n").compactMap { $0.hasPrefix("p") ? Int32($0.dropFirst()) : nil })
    }

    /// Parses `ps -o pid=,rss=,pcpu=,command= -p <pids>` lines for the given bottle PIDs into RAM/CPU totals and app stats.
    /// Normalizes per-core Unix `pcpu` into 0...100% of total Mac CPU capacity (`cpuCores`).
    static func parsePs(_ output: String, pids: Set<Int32>, cpuCores: Int = max(1, ProcessInfo.processInfo.activeProcessorCount)) -> BottleUsage {
        guard !pids.isEmpty else { return .empty }
        let cores = Double(max(1, cpuCores))
        var totalKB = 0, totalCPU = 0.0, count = 0
        var byApp: [String: (name: String, kb: Int, cpu: Double)] = [:]
        for line in output.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            // split first 3 whitespace columns: pid, rss(KB), pcpu, rest=command
            var idx = trimmed.startIndex
            func nextToken() -> Substring? {
                while idx < trimmed.endIndex && trimmed[idx].isWhitespace { idx = trimmed.index(after: idx) }
                guard idx < trimmed.endIndex else { return nil }
                let start = idx
                while idx < trimmed.endIndex && !trimmed[idx].isWhitespace { idx = trimmed.index(after: idx) }
                return trimmed[start..<idx]
            }
            guard let pidTok = nextToken(), let pid = Int32(pidTok), pids.contains(pid),
                  let rssTok = nextToken(), let rssKB = Int(rssTok),
                  let cpuTok = nextToken(), let cpu = Double(cpuTok) else { continue }
            while idx < trimmed.endIndex && trimmed[idx].isWhitespace { idx = trimmed.index(after: idx) }
            let cmd = String(trimmed[idx...])
            totalKB += max(0, rssKB)
            totalCPU += max(0, cpu)
            count += 1
            if let n = exeName(cmd), !hidden.contains(n.lowercased()) {
                let key = n.lowercased()
                let prev = byApp[key] ?? (n, 0, 0)
                byApp[key] = (prev.name, prev.kb + max(0, rssKB), prev.cpu + max(0, cpu))
            }
        }
        let norm: (Double) -> Double = { min(100.0, max(0.0, $0 / cores)) }
        let apps = byApp.values
            .map { ProcStat(id: $0.name.lowercased(), name: $0.name, ramMB: ($0.kb + 512) / 1024, cpu: norm($0.cpu)) }
            .sorted { $0.ramMB != $1.ramMB ? $0.ramMB > $1.ramMB : $0.name < $1.name }
        let names = apps.map(\.name).sorted()
        return BottleUsage(running: names, totalRAMMB: (totalKB + 512) / 1024, totalCPU: norm(totalCPU), processCount: count, apps: apps)
    }

    static func usage(_ prefix: String = bottle) -> BottleUsage {
        let pids = pidsInBottle(prefix)
        guard !pids.isEmpty else { return .empty }
        // Query only this bottle's PIDs instead of scanning every process on macOS (-Ao)
        let list = pids.sorted().map(String.init).joined(separator: ",")
        let r = sh("/bin/ps", ["-o", "pid=,rss=,pcpu=,command=", "-p", list], timeout: 20)
        return parsePs(r.out, pids: pids)
    }

    static func running(_ prefix: String = bottle) -> [String] {
        usage(prefix).running
    }
}
