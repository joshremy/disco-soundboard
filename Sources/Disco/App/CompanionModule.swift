import Foundation

/// Disco's Bitfocus Companion module, packaged as a .tgz that Companion 4+ installs with
/// Modules › Import module package. It ships inside Disco.app (Resources/Companion) so it
/// can be saved to Downloads from Settings, or fetched from http://<mac>:<port>/companion-module.
enum CompanionModule {
    static let moduleID = "disco-soundboard"

    /// The packaged module: inside Disco.app, or CompanionModule/package when running from
    /// source (tests, harnesses).
    static var packageURL: URL? {
        let fm = FileManager.default
        var folders: [URL] = []
        if let resources = Bundle.main.resourceURL { folders.append(resources.appendingPathComponent("Companion")) }
        if let env = ProcessInfo.processInfo.environment["DISCO_COMPANION_DIR"] { folders.append(URL(fileURLWithPath: env)) }
        folders.append(URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("CompanionModule/package"))
        for folder in folders {
            let packages = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "tgz" && $0.lastPathComponent.hasPrefix(moduleID) }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            if let newest = packages.last { return newest }
        }
        return nil
    }

    /// "1.0.0", read from the package's file name ("disco-soundboard-1.0.0.tgz").
    static var version: String? {
        guard let name = packageURL?.deletingPathExtension().lastPathComponent else { return nil }
        let version = name.dropFirst(moduleID.count + 1)
        return version.isEmpty ? nil : String(version)
    }

    /// Copies the module into the Downloads folder and returns where it is. An identical copy
    /// already there is reused; a different file with the same name is never replaced.
    static func saveToDownloads(folder: URL? = nil) throws -> URL {
        let fm = FileManager.default
        guard let source = packageURL else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "This copy of Disco doesn't include the Companion module."])
        }
        let downloads = folder ?? fm.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        try fm.createDirectory(at: downloads, withIntermediateDirectories: true)
        let base = source.deletingPathExtension().lastPathComponent
        var destination = downloads.appendingPathComponent(source.lastPathComponent)
        var number = 2
        while fm.fileExists(atPath: destination.path) {
            if fm.contentsEqual(atPath: destination.path, andPath: source.path) { return destination }
            destination = downloads.appendingPathComponent("\(base) (\(number)).tgz")
            number += 1
        }
        try fm.copyItem(at: source, to: destination)
        return destination
    }
}
