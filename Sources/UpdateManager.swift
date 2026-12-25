import Foundation
import AppKit
import CommonCrypto

// MARK: - GitHub Release Models

struct UpdateRelease: Equatable {
    let version: String
    let tagName: String
    let title: String
    let notes: String
    let publishedAt: String
    let zipURL: URL?
    let zipAssetName: String?
    let zipSize: Int64
    let sha256AssetURL: URL?
    let htmlURL: URL
}

enum UpdateStage: Equatable {
    case idle
    case checking
    case upToDate
    case available(UpdateRelease)
    case downloading(UpdateRelease, progress: Double)
    case readyToRestart(UpdateRelease, stagedAppPath: String)
    case installing
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .checking, .downloading, .installing: return true
        default: return false
        }
    }

    var availableRelease: UpdateRelease? {
        switch self {
        case .available(let r), .downloading(let r, _), .readyToRestart(let r, _):
            return r
        default:
            return nil
        }
    }

    var isReadyToRestart: Bool {
        if case .readyToRestart = self { return true }
        return false
    }
}

// MARK: - Native Pure-Swift GitHub Auto-Updater ("Restart to update")

final class UpdateManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let repoOwner = "carrydonald091-bot"
    static let repoName = "BrimDeck-macOS"
    static let latestReleaseAPI = URL(string: "https://api.github.com/repos/\(repoOwner)/\(repoName)/releases/latest")!
    static let releasesWebURL = URL(string: "https://github.com/\(repoOwner)/\(repoName)/releases/latest")!
    static let repoWebURL = URL(string: "https://github.com/\(repoOwner)/\(repoName)")!

    @Published var stage: UpdateStage = .idle
    @Published var lastCheckedAt: Date? = nil
    @Published var skippedVersion: String? = nil

    var onReleaseAvailable: ((UpdateRelease) -> Void)?

    let currentVersion: String
    private let updatesDir: URL
    private let skippedKey = "brimdeck.updater.skippedVersion"
    private var downloadSession: URLSession?
    private var downloadTask: URLSessionDownloadTask?
    private var activeRelease: UpdateRelease?
    private var lastProgressEmit: Double = -1.0
    private var checkTimer: Timer?
    private var versionOverrideForTest: String?

    var effectiveVersion: String {
        versionOverrideForTest ?? currentVersion
    }

    override init() {
        self.currentVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "1.5.0"
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.updatesDir = home.appendingPathComponent("Library/Application Support/BrimDeck/updates")
        self.skippedVersion = UserDefaults.standard.string(forKey: skippedKey)
        super.init()
    }

    func startAutoCheck(enabled: Bool) {
        checkTimer?.invalidate()
        checkTimer = nil
        guard enabled else { return }

        // First quiet check after 12s so launch stays instant and idle-clean
        DispatchQueue.main.asyncAfter(deadline: .now() + 12.0) { [weak self] in
            guard let self = self else { return }
            if case .idle = self.stage {
                self.checkForUpdates(userInitiated: false)
            }
        }
        // Periodic check every 6 hours with generous coalescing tolerance
        let t = Timer.scheduledTimer(withTimeInterval: 21600.0, repeats: true) { [weak self] _ in
            self?.checkForUpdates(userInitiated: false)
        }
        t.tolerance = 600.0
        checkTimer = t
    }

    func stopAutoCheck() {
        checkTimer?.invalidate()
        checkTimer = nil
    }

    // MARK: - SemVer Comparison

    static func normalizeVersion(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s = String(s.dropFirst())
        }
        // Drop pre-release/build suffix if any for numeric comparison
        if let idx = s.firstIndex(where: { $0 == "-" || $0 == "+" }) {
            s = String(s[..<idx])
        }
        return s
    }

    static func isNewerVersion(_ remote: String, than local: String) -> Bool {
        let rParts = normalizeVersion(remote).split(separator: ".").map { Int($0) ?? 0 }
        let lParts = normalizeVersion(local).split(separator: ".").map { Int($0) ?? 0 }
        let n = max(rParts.count, lParts.count)
        for i in 0..<n {
            let rv = i < rParts.count ? rParts[i] : 0
            let lv = i < lParts.count ? lParts[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }

    // MARK: - SHA-256 Helper (CommonCrypto)

    static func sha256Hex(ofFile url: URL) -> String? {
        guard let stream = InputStream(url: url) else { return nil }
        stream.open()
        defer { stream.close() }
        var ctx = CC_SHA256_CTX()
        CC_SHA256_Init(&ctx)
        let bufSize = 65536
        var buffer = [UInt8](repeating: 0, count: bufSize)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: bufSize)
            if read < 0 { return nil }
            if read == 0 { break }
            CC_SHA256_Update(&ctx, buffer, CC_LONG(read))
        }
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        CC_SHA256_Final(&digest, &ctx)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func expectedSHA256(for assetName: String, in checksumsText: String) -> String? {
        for rawLine in checksumsText.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 2 else { continue }
            let hash = String(parts[0]).lowercased()
            let file = String(parts.last!).trimmingCharacters(in: CharacterSet(charactersIn: "*./"))
            if file == assetName || file.hasSuffix("/" + assetName) {
                return hash
            }
        }
        return nil
    }

    // MARK: - Check Latest GitHub Release

    func checkForUpdates(userInitiated: Bool, overrideCurrentVersion: String? = nil) {
        if stage.isBusy { return }
        if let ov = overrideCurrentVersion {
            versionOverrideForTest = ov
        }
        if userInitiated {
            stage = .checking
        }

        var req = URLRequest(url: Self.latestReleaseAPI, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10.0)
        req.httpMethod = "GET"
        req.httpShouldHandleCookies = false
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("BrimDeck-macOS/\(effectiveVersion)", forHTTPHeaderField: "User-Agent")

        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        let session = URLSession(configuration: cfg)

        session.dataTask(with: req) { [weak self] data, response, error in
            defer { session.finishTasksAndInvalidate() }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.lastCheckedAt = Date()

                if let error = error {
                    if userInitiated {
                        self.stage = .failed("检查更新失败：\(error.localizedDescription)")
                    }
                    return
                }
                guard let http = response as? HTTPURLResponse else {
                    if userInitiated { self.stage = .failed("未收到 GitHub 响应") }
                    return
                }
                if http.statusCode == 404 {
                    if userInitiated { self.stage = .upToDate }
                    return
                }
                if http.statusCode == 403 || http.statusCode == 429 || http.statusCode != 200 {
                    // Fallback to cookie-less web redirect (immune to api.github.com 60/hr IP rate limit)
                    self.checkViaWebRedirectFallback(userInitiated: userInitiated)
                    return
                }
                guard let data = data else {
                    self.checkViaWebRedirectFallback(userInitiated: userInitiated)
                    return
                }
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = json["tag_name"] as? String else {
                    if userInitiated { self.stage = .failed("解析发布信息失败") }
                    return
                }

                let ver = Self.normalizeVersion(tag)
                let title = (json["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? tag
                let body = (json["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let pub = (json["published_at"] as? String) ?? ""
                let htmlStr = (json["html_url"] as? String) ?? Self.releasesWebURL.absoluteString
                let htmlURL = URL(string: htmlStr) ?? Self.releasesWebURL

                var zipURL: URL? = nil
                var zipName: String? = nil
                var zipSize: Int64 = 0
                var shaURL: URL? = nil

                if let assets = json["assets"] as? [[String: Any]] {
                    for asset in assets {
                        guard let name = asset["name"] as? String,
                              let dlStr = asset["browser_download_url"] as? String,
                              let dlURL = URL(string: dlStr) else { continue }
                        let low = name.lowercased()
                        if low == "sha256sums.txt" {
                            shaURL = dlURL
                        } else if low.hasSuffix(".zip") {
                            let sz = (asset["size"] as? NSNumber)?.int64Value ?? 0
                            // Prefer Universal zip over any other zip
                            if zipURL == nil || low.contains("universal") {
                                zipURL = dlURL
                                zipName = name
                                zipSize = sz
                            }
                        }
                    }
                }

                let rel = UpdateRelease(
                    version: ver,
                    tagName: tag,
                    title: title,
                    notes: body,
                    publishedAt: pub,
                    zipURL: zipURL,
                    zipAssetName: zipName,
                    zipSize: zipSize,
                    sha256AssetURL: shaURL,
                    htmlURL: htmlURL
                )

                if Self.isNewerVersion(ver, than: self.effectiveVersion) {
                    if !userInitiated && self.skippedVersion == ver {
                        return
                    }
                    self.stage = .available(rel)
                    self.onReleaseAvailable?(rel)
                } else {
                    self.stage = .upToDate
                }
            }
        }.resume()
    }

    private func checkViaWebRedirectFallback(userInitiated: Bool) {
        var req = URLRequest(url: Self.releasesWebURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10.0)
        req.httpMethod = "GET"
        req.httpShouldHandleCookies = false
        req.setValue("BrimDeck-macOS/\(effectiveVersion)", forHTTPHeaderField: "User-Agent")

        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        let session = URLSession(configuration: cfg)

        session.dataTask(with: req) { [weak self] _, response, error in
            defer { session.finishTasksAndInvalidate() }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.lastCheckedAt = Date()
                if let error = error {
                    if userInitiated {
                        self.stage = .failed("检查更新失败：\(error.localizedDescription)")
                    }
                    return
                }
                guard let finalURL = response?.url else {
                    if userInitiated { self.stage = .failed("无法解析 GitHub Releases 地址") }
                    return
                }
                let path = finalURL.path
                guard let range = path.range(of: "/releases/tag/") else {
                    if userInitiated { self.stage = .upToDate }
                    return
                }
                let tag = String(path[range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
                guard !tag.isEmpty else {
                    if userInitiated { self.stage = .upToDate }
                    return
                }
                let ver = Self.normalizeVersion(tag)
                let assetName = "BrimDeck-macOS-\(tag)-Universal.zip"
                let zipURL = URL(string: "https://github.com/\(Self.repoOwner)/\(Self.repoName)/releases/download/\(tag)/\(assetName)")
                let shaURL = URL(string: "https://github.com/\(Self.repoOwner)/\(Self.repoName)/releases/download/\(tag)/SHA256SUMS.txt")
                let rel = UpdateRelease(
                    version: ver,
                    tagName: tag,
                    title: "BrimDeck macOS \(tag)",
                    notes: "",
                    publishedAt: "",
                    zipURL: zipURL,
                    zipAssetName: assetName,
                    zipSize: 0,
                    sha256AssetURL: shaURL,
                    htmlURL: finalURL
                )
                if Self.isNewerVersion(ver, than: self.effectiveVersion) {
                    if !userInitiated && self.skippedVersion == ver {
                        return
                    }
                    self.stage = .available(rel)
                    self.onReleaseAvailable?(rel)
                } else {
                    self.stage = .upToDate
                }
            }
        }.resume()
    }

    func skipCurrentRelease() {
        guard let rel = stage.availableRelease else { return }
        skippedVersion = rel.version
        UserDefaults.standard.set(rel.version, forKey: skippedKey)
        stage = .idle
    }

    func openReleasesPage() {
        let target = stage.availableRelease?.htmlURL ?? Self.releasesWebURL
        NSWorkspace.shared.open(target)
    }

    // MARK: - Download, SHA-256 Verify & Stage

    func downloadUpdate() {
        guard case .available(let rel) = stage else { return }
        guard let zipURL = rel.zipURL else {
            openReleasesPage()
            return
        }
        cancelDownload()
        activeRelease = rel
        lastProgressEmit = 0.0
        stage = .downloading(rel, progress: 0.0)

        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.timeoutIntervalForRequest = 30.0
        let session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
        downloadSession = session

        var req = URLRequest(url: zipURL)
        req.setValue("BrimDeck-macOS/\(effectiveVersion)", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: req)
        downloadTask = task
        task.resume()
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        downloadSession?.invalidateAndCancel()
        downloadSession = nil
        if case .downloading(let rel, _) = stage {
            stage = .available(rel)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let rel = activeRelease else { return }
        let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : rel.zipSize
        guard expected > 0 else { return }
        let p = max(0.0, min(1.0, Double(totalBytesWritten) / Double(expected)))
        // Throttle UI updates to >=2% steps so WindowServer stays ultra-light
        if p - lastProgressEmit >= 0.02 || p >= 0.99 {
            lastProgressEmit = p
            DispatchQueue.main.async {
                if case .downloading = self.stage {
                    self.stage = .downloading(rel, progress: p)
                }
            }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let rel = activeRelease else { return }
        let fm = FileManager.default
        let stagingZip = updatesDir.appendingPathComponent("download.zip")
        let stagedDir = updatesDir.appendingPathComponent("staged")

        do {
            try fm.createDirectory(at: updatesDir, withIntermediateDirectories: true)
            try? fm.removeItem(at: stagingZip)
            try? fm.removeItem(at: stagedDir)
            try fm.moveItem(at: location, to: stagingZip)
            try fm.createDirectory(at: stagedDir, withIntermediateDirectories: true)
        } catch {
            DispatchQueue.main.async {
                self.stage = .failed("保存更新包失败：\(error.localizedDescription)")
            }
            cleanupDownloadSession()
            return
        }

        // Optional SHA-256 verification against SHA256SUMS.txt
        if let shaURL = rel.sha256AssetURL, let assetName = rel.zipAssetName {
            verifySHA256ThenStage(rel: rel, zipPath: stagingZip, stagedDir: stagedDir, shaURL: shaURL, assetName: assetName)
        } else {
            extractAndValidate(rel: rel, zipPath: stagingZip, stagedDir: stagedDir)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        defer { cleanupDownloadSession() }
        guard let error = error else { return }
        let nsErr = error as NSError
        if nsErr.code == NSURLErrorCancelled { return }
        DispatchQueue.main.async {
            self.stage = .failed("下载更新失败：\(error.localizedDescription)")
        }
    }

    private func cleanupDownloadSession() {
        downloadTask = nil
        downloadSession?.finishTasksAndInvalidate()
        downloadSession = nil
    }

    private func verifySHA256ThenStage(rel: UpdateRelease, zipPath: URL, stagedDir: URL, shaURL: URL, assetName: String) {
        var req = URLRequest(url: shaURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10.0)
        req.setValue("BrimDeck-macOS/\(effectiveVersion)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { [weak self] data, response, _ in
            guard let self = self else { return }
            if let http = response as? HTTPURLResponse, http.statusCode == 200,
               let data = data,
               let text = String(data: data, encoding: .utf8),
               let expected = Self.expectedSHA256(for: assetName, in: text) {
                guard let actual = Self.sha256Hex(ofFile: zipPath), actual == expected else {
                    try? FileManager.default.removeItem(at: zipPath)
                    DispatchQueue.main.async {
                        self.stage = .failed("更新包 SHA-256 校验失败，已中止安装")
                    }
                    return
                }
            }
            self.extractAndValidate(rel: rel, zipPath: zipPath, stagedDir: stagedDir)
        }.resume()
    }

    private func extractAndValidate(rel: UpdateRelease, zipPath: URL, stagedDir: URL) {
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-xk", zipPath.path, stagedDir.path]
        let errPipe = Pipe()
        ditto.standardError = errPipe
        do {
            try ditto.run()
            ditto.waitUntilExit()
            guard ditto.terminationStatus == 0 else {
                throw NSError(domain: "BrimDeckUpdater", code: 1, userInfo: [NSLocalizedDescriptionKey: "解压失败（ditto 退出码 \(ditto.terminationStatus)）"])
            }
            let fm = FileManager.default
            guard let appEntry = (try? fm.contentsOfDirectory(at: stagedDir, includingPropertiesForKeys: nil))?
                .first(where: { $0.pathExtension == "app" }) else {
                throw NSError(domain: "BrimDeckUpdater", code: 2, userInfo: [NSLocalizedDescriptionKey: "更新包内未找到 .app 程序"])
            }
            let exeURL = appEntry.appendingPathComponent("Contents/MacOS/BrimDeck")
            guard fm.isExecutableFile(atPath: exeURL.path) else {
                throw NSError(domain: "BrimDeckUpdater", code: 3, userInfo: [NSLocalizedDescriptionKey: "更新包缺少可执行文件"])
            }
            // Verify signature integrity (ad-hoc signed releases pass --verify --deep)
            let cs = Process()
            cs.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            cs.arguments = ["--verify", "--deep", appEntry.path]
            try cs.run()
            cs.waitUntilExit()
            guard cs.terminationStatus == 0 else {
                throw NSError(domain: "BrimDeckUpdater", code: 4, userInfo: [NSLocalizedDescriptionKey: "更新包签名校验未通过"])
            }
            try? fm.removeItem(at: zipPath)
            DispatchQueue.main.async {
                self.stage = .readyToRestart(rel, stagedAppPath: appEntry.path)
            }
        } catch {
            try? FileManager.default.removeItem(at: zipPath)
            DispatchQueue.main.async {
                self.stage = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: - Atomic Swap & Restart Script

    static func buildSwapScript(pid: Int32, targetAppPath: String, stagedAppPath: String, relaunch: Bool) -> String {
        let esc: (String) -> String = { s in
            "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        let target = esc(targetAppPath)
        let staged = esc(stagedAppPath)
        let backup = esc(targetAppPath + ".bak")
        let relaunchCmd = relaunch ? "open -n \(target) >/dev/null 2>&1 &" : ":"
        return """
        #!/bin/sh
        set -e
        TARGET=\(target)
        STAGED=\(staged)
        BACKUP=\(backup)
        PID=\(pid)

        i=0
        while kill -0 "$PID" 2>/dev/null && [ "$i" -lt 80 ]; do
          sleep 0.1
          i=$((i+1))
        done

        rm -rf "$BACKUP"
        if [ -d "$TARGET" ]; then
          mv "$TARGET" "$BACKUP"
        fi
        if mv "$STAGED" "$TARGET"; then
          xattr -cr "$TARGET" 2>/dev/null || true
          rm -rf "$BACKUP"
        else
          if [ -d "$BACKUP" ]; then
            mv "$BACKUP" "$TARGET"
          fi
          exit 1
        fi

        \(relaunchCmd)
        rm -f "$0"
        """
    }

    func restartToUpdate() {
        guard case .readyToRestart(let rel, let stagedPath) = stage else { return }
        let targetPath = Bundle.main.bundlePath
        let fm = FileManager.default
        let parentDir = URL(fileURLWithPath: targetPath).deletingLastPathComponent().path

        guard targetPath.hasSuffix(".app"), fm.isWritableFile(atPath: parentDir) else {
            stage = .failed("当前目录无写入权限，请从 Releases 页面手动下载 v\(rel.version)")
            openReleasesPage()
            return
        }
        guard fm.fileExists(atPath: stagedPath) else {
            stage = .available(rel)
            downloadUpdate()
            return
        }

        stage = .installing
        let scriptPath = "/tmp/brimdeck-apply-update-\(getpid()).sh"
        let script = Self.buildSwapScript(
            pid: getpid(),
            targetAppPath: targetPath,
            stagedAppPath: stagedPath,
            relaunch: true
        )
        do {
            try script.write(toFile: scriptPath, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptPath)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = [scriptPath]
            p.standardInput = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try p.run()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                NSApp.terminate(nil)
            }
        } catch {
            stage = .failed("启动更新安装器失败：\(error.localizedDescription)")
        }
    }
}
