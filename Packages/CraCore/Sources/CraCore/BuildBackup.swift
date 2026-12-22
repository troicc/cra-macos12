import Foundation

/// Copies of the data folder's own files (spaces, tabs, settings, history, archive), taken as another build of Cra opens
/// them for the first time, so trying a new build never costs the way back to the old one. Everything stays in the data
/// folder's Backups; the last few are kept.
public enum BuildBackup {
    public static let folder = "Backups"
    /// Where the build that last opened the folder is written down.
    public static let buildFile = "last-build.txt"
    public static let kept = 5

    /// The backup's name, or nil when there is nothing to do: this build has opened the data before, or the folder is new.
    public static func name(lastBuild: String?, build: String, hasData: Bool, now: Date) -> String? {
        guard hasData, lastBuild != build else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let from = (lastBuild ?? "").filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }
        return format.string(from: now) + (from.isEmpty ? "" : " (build \(from))")
    }

    /// The files a backup holds: Cra's own, not their .bak copies, and nothing of Chromium's.
    public static func includes(_ file: String) -> Bool { file.hasSuffix(".json") && !file.hasPrefix(".") }

    /// The backups to remove once a new one is made: the oldest past `kept`. Names start with their date.
    public static func expired(_ names: [String]) -> [String] {
        Array(names.filter { $0.first?.isNumber == true }.sorted().dropLast(kept))
    }
}
