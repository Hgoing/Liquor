// EngineManager: automatic open-source LiquorEngine download (SHA-256 verified),
// built-in winetricks auto-fetch, GitHub release update check, and optional Apple GPTK DMG importer.
import Foundation
import CryptoKit

struct AppUpdate: Equatable {
    let latestVersion: String
    let releaseURL: String
}

enum EngineManager {
    static let engineVersion = "1.0.1"
    static let engineReleaseURL = "https://github.com/Hgoing/Liquor/releases/download/v1.0.1/LiquorEngine-1.0.1-macos.tar.xz"
    static let engineSHA256 = "7a3c9994ccbf7c1dd3ff85c9a1c04aabf5554e6525f116afffb38a732ae6b3a4"

    static let winetricksVersion = "20260125"
    static let winetricksURL = "https://raw.githubusercontent.com/Winetricks/winetricks/20260125/src/winetricks"
    static let winetricksSHA256 = "431f82fc74000e6c864409f1d8fb495d696c03928808e3e8acffc45179312a7b"

    static let latestReleaseAPI = "https://api.github.com/repos/Hgoing/Liquor/releases/latest"

    static var currentAppVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.2.0"
    }

    static func isEngineInstalled(at dir: String = runtime) -> Bool {
        let fm = FileManager.default
        return fm.isExecutableFile(atPath: "\(dir)/bin/wine") && fm.isExecutableFile(atPath: "\(dir)/bin/wineserver")
    }

    /// Reads the semantic version from `<engineDir>/VERSION` (e.g., "Liquor Engine 1.0.1 (Wine version 10.0)" -> "1.0.1").
    static func installedEngineVersion(at dir: String = runtime) -> String? {
        guard let text = try? String(contentsOfFile: "\(dir)/VERSION", encoding: .utf8) else { return nil }
        guard let r = text.range(of: #"\b\d+\.\d+(?:\.\d+)?\b"#, options: .regularExpression) else { return nil }
        return String(text[r])
    }

    static func isVersion(_ a: String, newerThan b: String) -> Bool {
        let pa = a.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(separator: ".").compactMap { Int($0) }
        let pb = b.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(separator: ".").compactMap { Int($0) }
        let count = max(pa.count, pb.count)
        for i in 0..<count {
            let va = i < pa.count ? pa[i] : 0
            let vb = i < pb.count ? pb[i] : 0
            if va != vb { return va > vb }
        }
        return false
    }

    static func isEngineUpdateAvailable(at dir: String = runtime) -> Bool {
        guard isEngineInstalled(at: dir), let cur = installedEngineVersion(at: dir) else { return false }
        return isVersion(engineVersion, newerThan: cur)
    }

    /// Checks GitHub Releases API for a newer Liquor app release (non-fatal when offline).
    static func checkLatestAppRelease(currentVersion: String = currentAppVersion) -> AppUpdate? {
        let res = sh("/usr/bin/curl", ["-fsSL", "--connect-timeout", "5", "--max-time", "8",
                                       "-H", "Accept: application/vnd.github+json", latestReleaseAPI], timeout: 10)
        guard res.ok,
              let data = res.out.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let htmlURL = json["html_url"] as? String else { return nil }
        let clean = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        guard isVersion(clean, newerThan: currentVersion) else { return nil }
        return AppUpdate(latestVersion: clean, releaseURL: htmlURL)
    }

    static func isD3DMetalInstalled(at dir: String = runtime) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: "\(dir)/graphics/external/D3DMetal.framework")
            && fm.fileExists(atPath: "\(dir)/graphics/external/libd3dshared.dylib")
            && fm.fileExists(atPath: "\(dir)/graphics/d3dmetal/x86_64-windows/d3d12.dll")
    }

    /// Streams file bytes through SHA-256 without loading the entire archive into memory.
    static func sha256(fileAt path: String) throws -> String {
        guard let fh = FileHandle(forReadingAtPath: path) else {
            throw LiquorError(L("Cannot open file: \(path)", "파일을 열 수 없습니다: \(path)"))
        }
        defer { try? fh.close() }
        var hasher = SHA256()
        while let chunk = try fh.read(upToCount: 1_048_576), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Returns a usable winetricks binary, automatically fetching and SHA-256-verifying the official
    /// LGPL-2.1 script into `support/bin/winetricks` if Homebrew winetricks is not installed.
    static func ensureWinetricks(onStatus: ((String) -> Void)? = nil) throws -> String {
        if let existing = findWinetricksBin() { return existing }
        let fm = FileManager.default
        try fm.createDirectory(atPath: shimDir, withIntermediateDirectories: true)
        let dest = "\(shimDir)/winetricks"
        let part = dest + ".part"
        try? fm.removeItem(atPath: part)
        onStatus?(L("Downloading official winetricks (\(winetricksVersion))...", "공식 winetricks(\(winetricksVersion)) 자동 다운로드 중..."))
        let dl = sh("/usr/bin/curl", ["-fsSL", "--retry", "2", "--connect-timeout", "15", "--max-time", "60", "-o", part, winetricksURL], timeout: 70)
        guard dl.ok, fm.fileExists(atPath: part) else {
            try? fm.removeItem(atPath: part)
            throw LiquorError(L("Failed to download winetricks (curl exit \(dl.code)).", "winetricks 다운로드 실패 (curl 코드 \(dl.code))"))
        }
        let actual = try sha256(fileAt: part)
        guard actual == winetricksSHA256 else {
            try? fm.removeItem(atPath: part)
            throw LiquorError(L("winetricks SHA-256 verification failed.", "winetricks SHA-256 무결성 검증 실패"))
        }
        try? fm.removeItem(atPath: dest)
        try fm.moveItem(atPath: part, toPath: dest)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest)
        onStatus?(L("winetricks ready (no Homebrew required).", "winetricks 준비 완료 (Homebrew 불필요)"))
        return dest
    }

    private static func remoteContentLength(url: String) -> Int64? {
        let head = sh("/usr/bin/curl", ["-fsSLI", "--connect-timeout", "10", "--max-time", "15", url], timeout: 20)
        guard head.ok else { return nil }
        for line in head.out.components(separatedBy: .newlines).reversed() {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.lowercased().hasPrefix("content-length:") {
                let raw = trimmed.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                if let bytes = Int64(raw), bytes > 0 { return bytes }
            }
        }
        return nil
    }

    /// Downloads LiquorEngine from GitHub Releases, checks SHA-256, and atomically installs it into `dest`.
    static func downloadAndInstallEngine(url: String = engineReleaseURL,
                                         expectedSHA256: String = engineSHA256,
                                         dest: String = runtime,
                                         onStatus: @escaping (String) -> Void,
                                         onProgress: ((String) -> Void)? = nil) throws {
        let fm = FileManager.default
        let dlDir = "\(support)/Downloads"
        try fm.createDirectory(atPath: dlDir, withIntermediateDirectories: true)
        let archive = "\(dlDir)/LiquorEngine-\(engineVersion)-macos.tar.xz"
        let part = archive + ".part"
        try? fm.removeItem(atPath: part)

        onStatus(L("Downloading Liquor Engine... (GitHub Releases)", "Liquor 엔진 다운로드 중... (GitHub Releases)"))
        let expectedBytes = remoteContentLength(url: url) ?? 297_000_000
        let progressTimer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        progressTimer.schedule(deadline: .now() + .milliseconds(500), repeating: .milliseconds(500))
        progressTimer.setEventHandler {
            let bytes = ((try? FileManager.default.attributesOfItem(atPath: part)[.size]) as? NSNumber)?.int64Value ?? 0
            guard bytes > 0 else { return }
            let mb = bytes / 1_048_576
            let totalMB = max(1, expectedBytes / 1_048_576)
            let pct = min(99, Int((Double(bytes) / Double(max(1, expectedBytes))) * 100.0))
            (onProgress ?? onStatus)(L("Downloading Liquor Engine... \(mb) / \(totalMB) MB (\(pct)%)",
                                       "Liquor 엔진 다운로드 중... \(mb) / \(totalMB) MB (\(pct)%)"))
        }
        progressTimer.resume()
        let dl = sh("/usr/bin/curl", ["-fSL", "--retry", "3", "--connect-timeout", "30", "-o", part, url], timeout: 1800)
        progressTimer.cancel()
        guard dl.ok, fm.fileExists(atPath: part) else {
            try? fm.removeItem(atPath: part)
            throw LiquorError(L("Engine download failed (curl exit \(dl.code)).", "엔진 다운로드 실패 (curl 코드 \(dl.code))"))
        }

        let cleanExpected = expectedSHA256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleanExpected.count == 64 {
            onStatus(L("Verifying SHA-256 integrity...", "SHA-256 무결성 검증 중..."))
            let actual = try sha256(fileAt: part)
            guard actual == cleanExpected else {
                try? fm.removeItem(atPath: part)
                throw LiquorError(L("Download verification failed (SHA-256 mismatch).", "다운로드 파일 검증 실패 (SHA-256 불일치)"))
            }
        }
        try? fm.removeItem(atPath: archive)
        try fm.moveItem(atPath: part, toPath: archive)

        let staging = dest + ".new-\(UUID().uuidString.prefix(8))"
        try fm.createDirectory(atPath: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: staging) }

        onStatus(L("Extracting Liquor Engine...", "Liquor 엔진 압축 해제 중..."))
        let ex = sh("/usr/bin/tar", ["-xJf", archive, "--strip-components=1", "-C", staging], timeout: 600)
        guard ex.ok, isEngineInstalled(at: staging) else {
            throw LiquorError(L("Engine extraction failed (tar exit \(ex.code)).", "엔진 압축 해제 실패 (tar 코드 \(ex.code))"))
        }

        // Preserve user's previously imported local Apple D3DMetal files across engine updates.
        if isD3DMetalInstalled(at: dest) && !isD3DMetalInstalled(at: staging) {
            try? fm.createDirectory(atPath: "\(staging)/graphics", withIntermediateDirectories: true)
            try? fm.copyItem(atPath: "\(dest)/graphics/external", toPath: "\(staging)/graphics/external")
            try? fm.copyItem(atPath: "\(dest)/graphics/d3dmetal", toPath: "\(staging)/graphics/d3dmetal")
        }

        try fm.createDirectory(atPath: (dest as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if fm.fileExists(atPath: dest) {
            try? fm.trashItem(at: URL(fileURLWithPath: dest), resultingItemURL: nil)
        }
        try fm.moveItem(atPath: staging, toPath: dest)
        try? fm.removeItem(atPath: archive)
        onStatus(L("Liquor Engine \(engineVersion) installed.", "Liquor 엔진 \(engineVersion) 설치 완료"))
    }

    /// Locates the `lib/` root inside an Apple Game Porting Toolkit DMG mount or extracted directory.
    static func findGPTKLibRoot(in root: String) -> String? {
        let fm = FileManager.default
        let candidates = [
            "\(root)/redist/lib",
            "\(root)/lib",
            root
        ]
        for c in candidates {
            if fm.fileExists(atPath: "\(c)/external/D3DMetal.framework")
                && fm.fileExists(atPath: "\(c)/external/libd3dshared.dylib")
                && fm.fileExists(atPath: "\(c)/wine/x86_64-windows/d3d12.dll") {
                return c
            }
        }
        return nil
    }

    /// Imports official Apple Game Porting Toolkit (D3DMetal) from a user-supplied .dmg or extracted folder.
    static func importGPTK(from path: String, engineDir: String = runtime, onStatus: @escaping (String) -> Void) throws {
        guard isEngineInstalled(at: engineDir) else {
            throw LiquorError(L("Install Liquor Engine first.", "먼저 Liquor 엔진을 설치하십시오."))
        }
        let fm = FileManager.default
        var mountPoint: String? = nil
        var searchRoot = path

        if path.lowercased().hasSuffix(".dmg") {
            onStatus(L("Mounting Apple GPTK DMG...", "Apple GPTK DMG 마운트 중..."))
            let attach = sh("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-plist", path], timeout: 120)
            guard attach.ok,
                  let data = attach.out.data(using: .utf8),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let entities = plist["system-entities"] as? [[String: Any]],
                  let mp = entities.compactMap({ $0["mount-point"] as? String }).first else {
                throw LiquorError(L("Failed to mount DMG.", "DMG 마운트에 실패했습니다."))
            }
            mountPoint = mp
            searchRoot = mp
        }
        defer {
            if let mp = mountPoint {
                _ = sh("/usr/bin/hdiutil", ["detach", mp, "-quiet"], timeout: 30)
            }
        }

        guard let libRoot = findGPTKLibRoot(in: searchRoot) else {
            throw LiquorError(L("Could not find Apple Game Porting Toolkit (redist/lib/external/D3DMetal.framework).",
                                "Apple Game Porting Toolkit(redist/lib/external/D3DMetal.framework)을 찾을 수 없습니다."))
        }

        onStatus(L("Installing D3DMetal...", "D3DMetal 설치 중..."))
        let extDst = "\(engineDir)/graphics/external"
        let d3dDst = "\(engineDir)/graphics/d3dmetal"
        try fm.createDirectory(atPath: "\(engineDir)/graphics", withIntermediateDirectories: true)
        try? fm.removeItem(atPath: extDst)
        try? fm.removeItem(atPath: d3dDst)
        try fm.copyItem(atPath: "\(libRoot)/external", toPath: extDst)
        try fm.copyItem(atPath: "\(libRoot)/wine", toPath: d3dDst)

        guard isD3DMetalInstalled(at: engineDir) else {
            throw LiquorError(L("D3DMetal copy verification failed.", "D3DMetal 복사가 완료되지 않았습니다."))
        }
        onStatus(L("Apple GPTK (D3DMetal) installed — DirectX 12 enabled.", "Apple GPTK (D3DMetal) 설치 완료 — DirectX 12 지원 활성화"))
    }
}
