import Foundation
import AppKit
import CryptoKit
import Observation

/// Checks this repository's GitHub Releases for a newer Disco and, if the user agrees,
/// downloads it, verifies it, swaps it in for the running app and relaunches.
///
/// - The check reads `releases/latest` from the GitHub API (no account needed; drafts and
///   pre-releases are ignored) and compares its tag (`v1.2.0`) with CFBundleShortVersionString.
/// - The download is `Disco-<version>-macOS.zip`, checked against the
///   `Disco-<version>-macOS.zip.sha256` published next to it, then unpacked with ditto. The
///   new app must have Disco's bundle identifier and a valid code signature.
/// - Nothing is installed without asking. Automatic checks happen once a day at most, and
///   only when Disco opens, so a prompt never pops up in the middle of a show.
@MainActor
@Observable
final class Updater {
    static let shared = Updater()
    static let repository = "joshremy/disco-soundboard"
    static var releasesPage: URL { URL(string: "https://github.com/\(repository)/releases")! }

    struct Release: Equatable {
        let version: String
        let notes: String
        let page: URL
        let zip: URL?
        let checksum: URL?
    }

    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(Release)
        case downloading
        case installing
        case failed(String)
    }

    private(set) var status: Status = .idle
    private(set) var lastChecked: Date? {
        didSet { defaults.set(lastChecked, forKey: "updateLastChecked") }
    }
    var checksAutomatically: Bool {
        didSet { defaults.set(checksAutomatically, forKey: "updateChecksAutomatically") }
    }
    /// A version the user chose to skip: automatic checks don't offer it again.
    private var skippedVersion: String? {
        didSet { defaults.set(skippedVersion, forKey: "updateSkippedVersion") }
    }

    @ObservationIgnored private let defaults = UserDefaults.standard

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    var isBusy: Bool {
        switch status {
        case .checking, .downloading, .installing: return true
        default: return false
        }
    }

    private init() {
        checksAutomatically = defaults.object(forKey: "updateChecksAutomatically") as? Bool ?? true
        lastChecked = defaults.object(forKey: "updateLastChecked") as? Date
        skippedVersion = defaults.string(forKey: "updateSkippedVersion")
    }

    // MARK: Checking

    /// Called when Disco opens: checks quietly if automatic checks are on and the last
    /// check was more than a day ago. Only speaks up if there's a new version.
    func checkOnLaunch() {
        guard checksAutomatically else { return }
        if let lastChecked, Date().timeIntervalSince(lastChecked) < 20 * 60 * 60 { return }
        Task {
            // Let the window appear first.
            try? await Task.sleep(for: .seconds(3))
            await check(userInitiated: false)
        }
    }

    /// The "Check for Updates" button and menu item: always reports the result.
    func checkForUpdates() {
        guard !isBusy else { return }
        Task { await check(userInitiated: true) }
    }

    private func check(userInitiated: Bool) async {
        guard !isBusy else { return }
        status = .checking
        do {
            let release = try await fetchLatestRelease()
            lastChecked = Date()
            guard let release, Self.isVersion(release.version, newerThan: currentVersion) else {
                status = .upToDate
                if userInitiated { showUpToDate() }
                return
            }
            status = .available(release)
            if userInitiated || release.version != skippedVersion {
                offer(release, userInitiated: userInitiated)
            }
        } catch {
            status = .failed("Couldn't check for updates: \(error.localizedDescription)")
            if userInitiated { showProblem("Couldn't check for updates", error.localizedDescription) }
        }
    }

    /// nil when the repository has no published release yet.
    private func fetchLatestRelease() async throws -> Release? {
        let url = URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Disco/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { return nil }
        guard code == 200 else {
            throw UpdateError(code == 403 || code == 429
                ? "GitHub is limiting requests from this network. Try again in a little while."
                : "GitHub answered with status \(code).")
        }
        let payload = try JSONDecoder().decode(GitHubRelease.self, from: data)
        let version = payload.tag_name.hasPrefix("v") ? String(payload.tag_name.dropFirst()) : payload.tag_name
        let zip = payload.assets.first { $0.name.hasSuffix("-macOS.zip") }
        let checksum = zip.flatMap { zip in payload.assets.first { $0.name == zip.name + ".sha256" } }
        return Release(version: version,
                       notes: payload.body ?? "",
                       page: URL(string: payload.html_url) ?? Self.releasesPage,
                       zip: zip.flatMap { URL(string: $0.browser_download_url) },
                       checksum: checksum.flatMap { URL(string: $0.browser_download_url) })
    }

    /// Compares dotted version numbers: 1.10.0 is newer than 1.9.2, 1.2 equals 1.2.0.
    nonisolated static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        func parts(_ version: String) -> [Int] {
            version.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        }
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: Asking

    /// Shows the "new version available" dialog. Also used by the Install button in Settings.
    func offer(_ release: Release, userInitiated: Bool = true) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Disco \(release.version) is available"
        let canInstall = release.zip != nil && release.checksum != nil
        alert.informativeText = canInstall
            ? "You have \(currentVersion). Install the new version now? Disco will quit, update and reopen. Any sounds that are playing will stop."
            : "You have \(currentVersion). This release can't be installed automatically, but you can download it from GitHub."
        alert.addButton(withTitle: canInstall ? "Install and Relaunch" : "Open Release Page")
        alert.addButton(withTitle: "Not Now")
        if !userInitiated { alert.addButton(withTitle: "Skip This Version") }
        alert.accessoryView = Self.notesView(release.notes)

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            skippedVersion = nil
            if canInstall {
                Task { await install(release) }
            } else {
                NSWorkspace.shared.open(release.page)
            }
        case .alertThirdButtonReturn:
            skippedVersion = release.version
        default:
            break
        }
    }

    // MARK: Installing

    private func install(_ release: Release) async {
        guard let zipURL = release.zip, let checksumURL = release.checksum else { return }
        status = .downloading
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("DiscoUpdate-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)

            // Download and verify.
            let zip = work.appendingPathComponent(zipURL.lastPathComponent)
            let (downloaded, response) = try await URLSession.shared.download(from: zipURL)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw UpdateError("The download failed (status \((response as? HTTPURLResponse)?.statusCode ?? 0)).")
            }
            try fm.moveItem(at: downloaded, to: zip)
            let (checksumData, _) = try await URLSession.shared.data(from: checksumURL)
            let expected = String(decoding: checksumData, as: UTF8.self)
                .split(whereSeparator: { $0 == " " || $0.isNewline }).first.map { $0.lowercased() } ?? ""
            let actual = try await Task.detached { try Self.sha256(of: zip) }.value
            guard !expected.isEmpty, expected == actual else {
                throw UpdateError("The download doesn't match its published checksum, so it wasn't installed.")
            }

            // Unpack and check it's really Disco.
            status = .installing
            let unpacked = work.appendingPathComponent("unpacked")
            try await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path])
            guard let newApp = try fm.contentsOfDirectory(at: unpacked, includingPropertiesForKeys: nil)
                .first(where: { $0.pathExtension == "app" }) else {
                throw UpdateError("The download doesn't contain an app.")
            }
            let newID = Bundle(url: newApp)?.bundleIdentifier
            guard newID != nil, newID == Bundle.main.bundleIdentifier else {
                throw UpdateError("The download isn't Disco, so it wasn't installed.")
            }
            try await Self.run("/usr/bin/codesign", ["--verify", "--strict", newApp.path])
            // Downloads made by Disco aren't quarantined, but make sure macOS doesn't
            // block the bundled ffmpeg if something marked it anyway.
            _ = try? await Self.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", newApp.path])

            // Put the new copy next to the running one, so the final swap is two quick
            // renames on the same disk.
            let target = Bundle.main.bundleURL
            let folder = target.deletingLastPathComponent()
            guard !target.path.contains("/AppTranslocation/"), fm.isWritableFile(atPath: folder.path) else {
                try handOver(newApp, version: release.version)
                return
            }
            let staged = folder.appendingPathComponent(".Disco-update-\(UUID().uuidString).app")
            try fm.moveItem(at: newApp, to: staged)
            try relaunch(replacing: target, with: staged, work: work)
        } catch {
            status = .failed(error.localizedDescription)
            showProblem("Couldn't install the update", error.localizedDescription)
            try? fm.removeItem(at: work)
        }
    }

    /// Starts a small script that waits for Disco to quit, swaps the apps (putting the old
    /// one back if anything goes wrong) and opens the result. Then quits.
    private func relaunch(replacing target: URL, with staged: URL, work: URL) throws {
        let backup = target.deletingLastPathComponent()
            .appendingPathComponent(".Disco-previous-\(UUID().uuidString).app")
        let script = work.appendingPathComponent("install.sh")
        try """
        #!/bin/sh
        PID="$1"; TARGET="$2"; STAGED="$3"; BACKUP="$4"; WORK="$5"
        # Wait up to a minute for Disco to quit.
        i=0
        while kill -0 "$PID" 2>/dev/null; do
            i=$((i + 1)); [ "$i" -gt 300 ] && { rm -rf "$STAGED"; exit 1; }
            sleep 0.2
        done
        if mv "$TARGET" "$BACKUP"; then
            if mv "$STAGED" "$TARGET"; then
                rm -rf "$BACKUP"
            else
                mv "$BACKUP" "$TARGET"
                rm -rf "$STAGED"
            fi
        else
            rm -rf "$STAGED"
        fi
        rm -rf "$WORK"
        open "$TARGET"
        """.write(to: script, atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script.path, String(ProcessInfo.processInfo.processIdentifier),
                             target.path, staged.path, backup.path, work.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        NSApp.terminate(nil)
    }

    /// Disco is running from somewhere it can't replace itself (a read-only folder, or
    /// straight out of Downloads, where macOS runs apps from a hidden temporary copy).
    /// Puts the new copy in Downloads and shows it, with instructions.
    private func handOver(_ newApp: URL, version: String) throws {
        let fm = FileManager.default
        let downloads = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        var destination = downloads.appendingPathComponent("Disco \(version).app")
        var n = 2
        while fm.fileExists(atPath: destination.path) {
            destination = downloads.appendingPathComponent("Disco \(version) (\(n)).app")
            n += 1
        }
        try fm.moveItem(at: newApp, to: destination)
        status = .idle
        NSWorkspace.shared.activateFileViewerSelecting([destination])
        let alert = NSAlert()
        alert.messageText = "Disco \(version) is in your Downloads folder"
        alert.informativeText = "Disco couldn't replace itself where it's running from. Quit Disco, then drag the new copy into your Applications folder and replace the old one."
        alert.runModal()
    }

    // MARK: Helpers

    private func showUpToDate() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "You're up to date"
        alert.informativeText = "Disco \(currentVersion) is the newest version."
        alert.runModal()
    }

    private func showProblem(_ title: String, _ detail: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Open Releases Page")
        if alert.runModal() == .alertSecondButtonReturn {
            NSWorkspace.shared.open(Self.releasesPage)
        }
    }

    /// Release notes in a small scrolling box, with the README's "Download" section (about
    /// Gatekeeper) left out, since that's not needed for an in-app update.
    private static func notesView(_ markdown: String) -> NSView? {
        var text = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        if let range = text.range(of: "\n## Download") { text = String(text[..<range.lowerBound]) }
        text = text
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "## ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 170))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let textView = NSTextView(frame: scroll.bounds)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.autoresizingMask = [.width]
        textView.string = text
        scroll.documentView = textView
        return scroll
    }

    nonisolated private static func sha256(of file: URL) throws -> String {
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Runs a command-line tool off the main thread; throws if it fails.
    @discardableResult
    nonisolated private static func run(_ tool: String, _ arguments: [String]) async throws -> Int32 {
        try await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = arguments
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                let name = (tool as NSString).lastPathComponent
                throw UpdateError("Checking the update failed (\(name) exited with status \(process.terminationStatus)).")
            }
            return process.terminationStatus
        }.value
    }
}

private struct UpdateError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private struct GitHubRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let browser_download_url: String
    }
    let tag_name: String
    let html_url: String
    let body: String?
    let assets: [Asset]
}
