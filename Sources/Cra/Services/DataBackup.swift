import Foundation

/// A copy of Cra's own data files before a build that hasn't opened them reads and saves them (BuildBackup).
enum DataBackup {
    /// Whether no other running Cra has the data folder open, as main.swift asks it (DataFolderOwner).
    static var folderIsFree: Bool {
        let lock = try? FileManager.default.destinationOfSymbolicLink(atPath: AppPaths.chromiumCache.appendingPathComponent("SingletonLock").path)
        var bytes = [CChar](repeating: 0, count: 256)
        let host = gethostname(&bytes, bytes.count) == 0 ? String(cString: bytes) : ""
        return DataFolderOwner.isFree(lockTarget: lock, host: host, me: ProcessInfo.processInfo.processIdentifier) { kill($0, 0) == 0 }
    }

    /// From main.swift, before the store is read. `isFree`: no other Cra has the folder open.
    static func takeIfNewBuild(isFree: Bool) {
        guard isFree else { return }
        let fm = FileManager.default
        let root = AppPaths.supportDir
        let marker = AppPaths.file(BuildBackup.buildFile)
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "dev"
        let last = (try? String(contentsOf: marker, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        let files = ((try? fm.contentsOfDirectory(atPath: root.path)) ?? []).filter(BuildBackup.includes)
        if let name = BuildBackup.name(lastBuild: last, build: build, hasData: files.contains("sidebar.json"), now: Date()) {
            let folder = root.appendingPathComponent(BuildBackup.folder, isDirectory: true)
            let target = folder.appendingPathComponent(name, isDirectory: true)
            do {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                // Clones on APFS: no time and no room.
                for f in files { try fm.copyItem(at: root.appendingPathComponent(f), to: target.appendingPathComponent(f)) }
                CraLog.note("data backup: \(files.count) files kept in \(BuildBackup.folder)/\(name)")
                for old in BuildBackup.expired((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []) {
                    try? fm.removeItem(at: folder.appendingPathComponent(old))
                }
            } catch {
                // Without its copy this build is tried again at the next launch.
                CraLog.note("data backup failed: \(error.localizedDescription)")
                return
            }
        }
        if last != build { try? build.write(to: marker, atomically: true, encoding: .utf8) }
    }
}
