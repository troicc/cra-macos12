import CraCore
import Foundation
import Testing

struct L10nPortTests {
    /// The macOS 12 port's text is translated in a file beside upstream's. What upstream translates itself, now or after a merge, stands.
    @Test func thePortsOwnTextIsReadBesideUpstreams() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("l10n-port-\(UUID().uuidString)")
        let folder = root.appendingPathComponent("zh-Hans.lproj")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("\"Proxy\" = \"代理服务\";\n\"Quit\" = \"退出\";\n".utf8).write(to: folder.appendingPathComponent("Localizable.strings"))
        try Data("\"Proxy\" = \"代理\";\n\"Exit IP changed from %@ to %@.\" = \"出口 IP 从 %@ 变为 %@。\";\n".utf8).write(to: folder.appendingPathComponent("Port.strings"))
        let zh = L10nCatalog.load(language: "zh-Hans", from: root)
        let old = "192.0.2.1", new = "192.0.2.2"
        #expect(zh.text("Exit IP changed from \(old) to \(new).") == "出口 IP 从 192.0.2.1 变为 192.0.2.2。")
        #expect(zh.text("Proxy") == "代理服务")
        #expect(zh.text("Quit") == "退出")
        try FileManager.default.removeItem(at: folder.appendingPathComponent("Port.strings"))
        #expect(L10nCatalog.load(language: "zh-Hans", from: root).text("Quit") == "退出")
    }
}
