import Foundation
import AppKit
import UserNotifications

enum UpdateCheckState: Equatable {
    case idle
    case checking
    case upToDate
    case available(version: String, zipURL: URL?, htmlURL: URL)
    case downloading(percent: Int)
    case error(fallbackURL: URL)
}

/// Native Zero-Dependency GitHub Releases Auto-Updater:
/// - Periodically checks GitHub Releases in the background (when `autoCheckEnabled` is ON) and pushes a notification when a new release is out.
/// - Supports 1-click manual check (`Check Update`) and 1-click download, quarantine-strip, atomic `.app` hot-swap & relaunch!
final class UpdateManager: ObservableObject {
    static let shared = UpdateManager()

    @Published var state: UpdateCheckState = .idle

    private var periodicTimer: Timer?
    private var lastAutoNotifiedVersion: String = ""

    var githubRepo: String {
        if let envRepo = ProcessInfo.processInfo.environment["MAC_AUDIO_FOCUS_REPO"], !envRepo.isEmpty {
            return envRepo
        }
        if let plistRepo = Bundle.main.object(forInfoDictionaryKey: "GitHubRepository") as? String, !plistRepo.isEmpty {
            return plistRepo
        }
        return "Funning0423/MacAudioFocus"
    }

    var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "4.2.0"
    }

    var releasesPageURL: URL {
        URL(string: "https://github.com/\(githubRepo)/releases")!
    }

    var repoHomeURL: URL {
        URL(string: "https://github.com/\(githubRepo)")!
    }

    private init() {}

    func configureAutoCheck(enabled: Bool) {
        periodicTimer?.invalidate()
        periodicTimer = nil
        guard enabled else { return }

        // Silent initial check 15s after launch, then every 12 hours
        DispatchQueue.main.asyncAfter(deadline: .now() + 15.0) { [weak self] in
            guard let self = self, AppStateStore.shared.autoCheckUpdates else { return }
            self.checkForUpdates(isManual: false)
        }

        let timer = Timer.scheduledTimer(withTimeInterval: 12 * 3600, repeats: true) { [weak self] _ in
            guard let self = self, AppStateStore.shared.autoCheckUpdates else { return }
            self.checkForUpdates(isManual: false)
        }
        RunLoop.main.add(timer, forMode: .common)
        periodicTimer = timer
    }

    private static var currentArchKeyword: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    func checkForUpdates(isManual: Bool) {
        if case .downloading = state { return }
        if isManual {
            state = .checking
        }
        checkViaGitHubRedirect(isManual: isManual)
    }

    /// Channel 1: Zero-rate-limit `HEAD` redirect check on `github.com/<repo>/releases/latest`.
    /// Unlike `api.github.com` (60 req/hr unauthenticated IP cap, which frequently returns HTTP 403 on shared proxy nodes),
    /// standard GitHub web redirects carry no 60/hr API quota and transfer 0 body bytes.
    private func checkViaGitHubRedirect(isManual: Bool) {
        guard let latestURL = URL(string: "https://github.com/\(githubRepo)/releases/latest") else {
            checkViaJsDelivrCask(isManual: isManual)
            return
        }

        var req = URLRequest(url: latestURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 7.0)
        req.httpMethod = "HEAD"
        req.setValue("MacAudioFocus/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self] _, response, error in
            guard let self = self else { return }
            if error == nil, let httpResp = response as? HTTPURLResponse {
                if httpResp.statusCode == 404 {
                    DispatchQueue.main.async { self.finishUpToDate(isManual: isManual) }
                    return
                }
                if (200...399).contains(httpResp.statusCode), let finalURL = httpResp.url {
                    let path = finalURL.path
                    if let range = path.range(of: "/releases/tag/") {
                        let rawSlice = String(path[range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                        let rawTag = rawSlice.removingPercentEncoding ?? rawSlice
                        if !rawTag.isEmpty {
                            DispatchQueue.main.async {
                                self.applyResolvedRelease(
                                    rawTag: rawTag,
                                    explicitZipURL: nil,
                                    explicitHTMLURL: finalURL,
                                    isManual: isManual
                                )
                            }
                            return
                        }
                    } else if path.hasSuffix("/releases") {
                        // Repo exists & responded 200, but no Release has been published yet
                        DispatchQueue.main.async { self.finishUpToDate(isManual: isManual) }
                        return
                    }
                }
            }
            self.checkViaJsDelivrCask(isManual: isManual)
        }.resume()
    }

    /// Channel 2: Global / Mainland-China direct CDN fallback via jsDelivr (`Casks/mac-audio-focus.rb`).
    /// Works reliably even without a proxy and has no GitHub API IP rate limit.
    private func checkViaJsDelivrCask(isManual: Bool) {
        let bucket = Int(Date().timeIntervalSince1970 / 300)
        let caskURLString = "https://cdn.jsdelivr.net/gh/\(githubRepo)@main/Casks/mac-audio-focus.rb?t=\(bucket)"
        guard let caskURL = URL(string: caskURLString) else {
            checkViaGitHubAPI(isManual: isManual)
            return
        }

        var req = URLRequest(url: caskURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 7.0)
        req.setValue("MacAudioFocus/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
            guard let self = self else { return }
            let httpCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            if error == nil, httpCode == 200,
               let data = data,
               let text = String(data: data, encoding: .utf8),
               let regex = try? NSRegularExpression(pattern: #"version\s+"([^"]+)""#),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let verRange = Range(match.range(at: 1), in: text) {
                let ver = String(text[verRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !ver.isEmpty {
                    let rawTag = ver.lowercased().hasPrefix("v") ? ver : "v\(ver)"
                    DispatchQueue.main.async {
                        self.applyResolvedRelease(
                            rawTag: rawTag,
                            explicitZipURL: nil,
                            explicitHTMLURL: nil,
                            isManual: isManual
                        )
                    }
                    return
                }
            }
            self.checkViaGitHubAPI(isManual: isManual)
        }.resume()
    }

    /// Channel 3: Classic GitHub REST API tertiary fallback.
    private func checkViaGitHubAPI(isManual: Bool) {
        let apiURLString = "https://api.github.com/repos/\(githubRepo)/releases/latest"
        guard let apiURL = URL(string: apiURLString) else {
            DispatchQueue.main.async {
                if isManual { self.state = .error(fallbackURL: self.releasesPageURL) }
            }
            return
        }

        var req = URLRequest(url: apiURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 7.0)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("MacAudioFocus/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let httpCode = (response as? HTTPURLResponse)?.statusCode ?? 0

                if httpCode == 404 {
                    self.finishUpToDate(isManual: isManual)
                    return
                }

                guard error == nil, httpCode == 200, let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let rawTag = json["tag_name"] as? String else {
                    if isManual {
                        self.state = .error(fallbackURL: self.releasesPageURL)
                    }
                    return
                }

                let htmlURL = (json["html_url"] as? String).flatMap(URL.init(string:))
                var zipAssetURL: URL? = nil
                if let assets = json["assets"] as? [[String: Any]] {
                    let archKeyword = Self.currentArchKeyword
                    for asset in assets {
                        if let name = asset["name"] as? String,
                           let dl = asset["browser_download_url"] as? String,
                           name.lowercased().hasSuffix(".zip") {
                            if name.lowercased().contains(archKeyword) || zipAssetURL == nil {
                                zipAssetURL = URL(string: dl)
                            }
                        }
                    }
                }

                self.applyResolvedRelease(
                    rawTag: rawTag,
                    explicitZipURL: zipAssetURL,
                    explicitHTMLURL: htmlURL,
                    isManual: isManual
                )
            }
        }.resume()
    }

    private func applyResolvedRelease(rawTag: String, explicitZipURL: URL?, explicitHTMLURL: URL?, isManual: Bool) {
        let remoteVer = Self.normalizeVersion(rawTag)
        let htmlURL = explicitHTMLURL
            ?? URL(string: "https://github.com/\(githubRepo)/releases/tag/\(rawTag)")
            ?? releasesPageURL
        let zipAssetURL = explicitZipURL
            ?? URL(string: "https://github.com/\(githubRepo)/releases/download/\(rawTag)/MacAudioFocus-v\(remoteVer)-macOS-\(Self.currentArchKeyword).zip")

        if Self.isVersion(remoteVer, newerThan: currentVersion) {
            state = .available(version: remoteVer, zipURL: zipAssetURL, htmlURL: htmlURL)
            if !isManual && lastAutoNotifiedVersion != remoteVer {
                lastAutoNotifiedVersion = remoteVer
                postSystemUpdateNotification(newVersion: remoteVer)
            }
        } else {
            finishUpToDate(isManual: isManual)
        }
    }

    private func finishUpToDate(isManual: Bool) {
        if isManual {
            state = .upToDate
            scheduleResetUpToDateBadge()
        } else if case .upToDate = state {
            state = .idle
        }
    }

    func performOneClickUpdate() {
        guard case let .available(_, zipURL, htmlURL) = state else { return }
        guard let downloadURL = zipURL else {
            NSWorkspace.shared.open(htmlURL)
            return
        }

        var candidateURLs: [URL] = [downloadURL]
        if downloadURL.host == "github.com",
           let mirrorURL = URL(string: "https://ghfast.top/\(downloadURL.absoluteString)") {
            candidateURLs.append(mirrorURL)
        }

        state = .downloading(percent: 10)
        downloadUpdateArchive(candidates: candidateURLs, htmlURL: htmlURL)
    }

    private func downloadUpdateArchive(candidates: [URL], htmlURL: URL) {
        guard let currentURL = candidates.first else {
            DispatchQueue.main.async {
                self.state = .error(fallbackURL: htmlURL)
            }
            return
        }

        let req = URLRequest(url: currentURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 60.0)
        URLSession.shared.downloadTask(with: req) { [weak self] tempFileURL, response, error in
            guard let self = self else { return }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard error == nil, code == 200, let tempFileURL = tempFileURL else {
                let remaining = Array(candidates.dropFirst())
                if !remaining.isEmpty {
                    self.downloadUpdateArchive(candidates: remaining, htmlURL: htmlURL)
                } else {
                    DispatchQueue.main.async {
                        self.state = .error(fallbackURL: htmlURL)
                    }
                }
                return
            }

            DispatchQueue.main.async {
                self.state = .downloading(percent: 75)
            }

            let fm = FileManager.default
            let stagingDir = URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("MacAudioFocusUpdate_\(UUID().uuidString)", isDirectory: true)
            try? fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
            let zipPath = stagingDir.appendingPathComponent("update.zip")
            try? fm.moveItem(at: tempFileURL, to: zipPath)

            let extractProc = Process()
            extractProc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            extractProc.arguments = ["-x", "-k", zipPath.path, stagingDir.path]
            try? extractProc.run()
            extractProc.waitUntilExit()

            let extractedApp = stagingDir.appendingPathComponent("MacAudioFocus.app")
            let extractedBin = extractedApp.appendingPathComponent("Contents/MacOS/MacAudioFocus")
            guard fm.isExecutableFile(atPath: extractedBin.path) else {
                try? fm.removeItem(at: stagingDir)
                let remaining = Array(candidates.dropFirst())
                if !remaining.isEmpty {
                    self.downloadUpdateArchive(candidates: remaining, htmlURL: htmlURL)
                } else {
                    DispatchQueue.main.async {
                        NSWorkspace.shared.open(htmlURL)
                        self.state = .idle
                    }
                }
                return
            }

            DispatchQueue.main.async {
                self.state = .downloading(percent: 98)
                self.atomicReplaceAndRelaunch(stagedAppPath: extractedApp.path, stagingRoot: stagingDir.path)
            }
        }.resume()
    }

    private func atomicReplaceAndRelaunch(stagedAppPath: String, stagingRoot: String) {
        let targetAppPath = "/Applications/MacAudioFocus.app"
        let myPID = ProcessInfo.processInfo.processIdentifier
        let script = """
        while kill -0 \(myPID) 2>/dev/null; do sleep 0.15; done
        rm -rf "\(targetAppPath)"
        /usr/bin/ditto "\(stagedAppPath)" "\(targetAppPath)"
        /usr/bin/xattr -cr "\(targetAppPath)" 2>/dev/null || true
        /usr/bin/codesign --force --deep --sign - "\(targetAppPath)" 2>/dev/null || true
        rm -rf "\(stagingRoot)"
        /usr/bin/open -a "\(targetAppPath)" --args --open-settings
        """

        let updater = Process()
        updater.executableURL = URL(fileURLWithPath: "/bin/sh")
        updater.arguments = ["-c", script]
        try? updater.run()
        NSApp.terminate(nil)
    }

    private func scheduleResetUpToDateBadge() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            if self?.state == .upToDate {
                self?.state = .idle
            }
        }
    }

    private func postSystemUpdateNotification(newVersion: String) {
        let l10n = AppStateStore.shared.l10n
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = l10n.appTitle
            content.body = AppStateStore.shared.language == .zh
                ? "发现新版本 v\(newVersion)，打开主界面即可一键从 GitHub 更新。"
                : "New version v\(newVersion) is available on GitHub."
            let req = UNNotificationRequest(identifier: "mac-audio-focus-update-\(newVersion)", content: content, trigger: nil)
            center.add(req)
        }
    }

    static func normalizeVersion(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("v") {
            s.removeFirst()
        }
        if let dash = s.firstIndex(of: "-") {
            s = String(s[..<dash])
        }
        return s
    }

    static func isVersion(_ remote: String, newerThan local: String) -> Bool {
        let rParts = remote.split(separator: ".").compactMap { Int($0) }
        let lParts = local.split(separator: ".").compactMap { Int($0) }
        let count = max(rParts.count, lParts.count)
        for i in 0..<count {
            let r = i < rParts.count ? rParts[i] : 0
            let l = i < lParts.count ? lParts[i] : 0
            if r != l { return r > l }
        }
        return false
    }
}
