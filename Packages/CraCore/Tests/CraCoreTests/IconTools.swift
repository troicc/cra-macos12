import Foundation

/// Icon Composer's icons (AppIcon.icon) are compiled and drawn by Xcode 26's tools and later. The macOS 12 build is made
/// with an Xcode before that, and carries the committed pictures.
enum IconTools {
    static let compileIcons: Bool = {
        let xcode = Process(), out = Pipe()
        xcode.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        xcode.arguments = ["xcodebuild", "-version"]
        xcode.standardOutput = out
        xcode.standardError = FileHandle.nullDevice
        guard (try? xcode.run()) != nil else { return false }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        xcode.waitUntilExit()
        let version = text.split(separator: "\n").first?.split(separator: " ").last?.split(separator: ".").first
        return version.flatMap { Int($0) }.map { $0 >= 26 } ?? false
    }()
}
