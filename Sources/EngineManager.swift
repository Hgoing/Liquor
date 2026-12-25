// EngineManager: automatic open-source LiquorEngine download (with SHA-256 verification)
// and optional user-supplied Apple Game Porting Toolkit (D3DMetal) DMG importer.
import Foundation
import CryptoKit

enum EngineManager {
    static let engineVersion = "1.0.1"
    static let engineReleaseURL = "https://github.com/Hgoing/Liquor/releases/download/v1.0.1/LiquorEngine-1.0.1-macos.tar.xz"
    static let engineSHA256 = "7a3c9994ccbf7c1dd3ff85c9a1c04aabf5554e6525f116afffb38a732ae6b3a4"

    static func isEngineInstalled(at dir: String = runtime) -> Bool {
        let fm = FileManager.default
        return fm.isExecutableFile(atPath: "\(dir)/bin/wine") && fm.isExecutableFile(atPath: "\(dir)/bin/wineserver")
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
            throw LiquorError("파일을 열 수 없습니다: \(path)")
        }
        defer { try? fh.close() }
        var hasher = SHA256()
        while let chunk = try fh.read(upToCount: 1_048_576), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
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

        onStatus("Liquor 엔진 다운로드 중... (GitHub Releases)")
        let expectedBytes = remoteContentLength(url: url) ?? 297_000_000
        let progressTimer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        progressTimer.schedule(deadline: .now() + .milliseconds(500), repeating: .milliseconds(500))
        progressTimer.setEventHandler {
            let bytes = ((try? FileManager.default.attributesOfItem(atPath: part)[.size]) as? NSNumber)?.int64Value ?? 0
            guard bytes > 0 else { return }
            let mb = bytes / 1_048_576
            let totalMB = max(1, expectedBytes / 1_048_576)
            let pct = min(99, Int((Double(bytes) / Double(max(1, expectedBytes))) * 100.0))
            (onProgress ?? onStatus)("Liquor 엔진 다운로드 중... \(mb) / \(totalMB) MB (\(pct)%)")
        }
        progressTimer.resume()
        let dl = sh("/usr/bin/curl", ["-fSL", "--retry", "3", "--connect-timeout", "30", "-o", part, url], timeout: 1800)
        progressTimer.cancel()
        guard dl.ok, fm.fileExists(atPath: part) else {
            try? fm.removeItem(atPath: part)
            throw LiquorError("엔진 다운로드 실패 (curl 코드 \(dl.code))")
        }

        let cleanExpected = expectedSHA256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleanExpected.count == 64 {
            onStatus("SHA-256 무결성 검증 중...")
            let actual = try sha256(fileAt: part)
            guard actual == cleanExpected else {
                try? fm.removeItem(atPath: part)
                throw LiquorError("다운로드 파일 검증 실패 (SHA-256 불일치)")
            }
        }
        try? fm.removeItem(atPath: archive)
        try fm.moveItem(atPath: part, toPath: archive)

        let staging = dest + ".new-\(UUID().uuidString.prefix(8))"
        try fm.createDirectory(atPath: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: staging) }

        onStatus("Liquor 엔진 압축 해제 중...")
        let ex = sh("/usr/bin/tar", ["-xJf", archive, "--strip-components=1", "-C", staging], timeout: 600)
        guard ex.ok, isEngineInstalled(at: staging) else {
            throw LiquorError("엔진 압축 해제 실패 (tar 코드 \(ex.code))")
        }

        try fm.createDirectory(atPath: (dest as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if fm.fileExists(atPath: dest) {
            try? fm.trashItem(at: URL(fileURLWithPath: dest), resultingItemURL: nil)
        }
        try fm.moveItem(atPath: staging, toPath: dest)
        try? fm.removeItem(atPath: archive)
        onStatus("Liquor 엔진 설치 완료")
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
            throw LiquorError("먼저 Liquor 엔진을 설치하십시오.")
        }
        let fm = FileManager.default
        var mountPoint: String? = nil
        var searchRoot = path

        if path.lowercased().hasSuffix(".dmg") {
            onStatus("Apple GPTK DMG 마운트 중...")
            let attach = sh("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-plist", path], timeout: 120)
            guard attach.ok,
                  let data = attach.out.data(using: .utf8),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let entities = plist["system-entities"] as? [[String: Any]],
                  let mp = entities.compactMap({ $0["mount-point"] as? String }).first else {
                throw LiquorError("DMG 마운트에 실패했습니다.")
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
            throw LiquorError("Apple Game Porting Toolkit(redist/lib/external/D3DMetal.framework)을 찾을 수 없습니다.")
        }

        onStatus("D3DMetal 설치 중...")
        let extDst = "\(engineDir)/graphics/external"
        let d3dDst = "\(engineDir)/graphics/d3dmetal"
        try fm.createDirectory(atPath: "\(engineDir)/graphics", withIntermediateDirectories: true)
        try? fm.removeItem(atPath: extDst)
        try? fm.removeItem(atPath: d3dDst)
        try fm.copyItem(atPath: "\(libRoot)/external", toPath: extDst)
        try fm.copyItem(atPath: "\(libRoot)/wine", toPath: d3dDst)

        guard isD3DMetalInstalled(at: engineDir) else {
            throw LiquorError("D3DMetal 복사가 완료되지 않았습니다.")
        }
        onStatus("Apple GPTK (D3DMetal) 설치 완료 — DirectX 12 지원 활성화")
    }
}
