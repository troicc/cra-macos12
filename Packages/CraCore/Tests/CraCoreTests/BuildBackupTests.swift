import Foundation
import Testing
@testable import CraCore

@Suite struct BuildBackupTests {
    private let now = Date(timeIntervalSince1970: 1_798_000_000)

    @Test func anotherBuildKeepsACopyFirst() throws {
        let name = try #require(BuildBackup.name(lastBuild: "202611210902", build: "202612230100", hasData: true, now: now))
        #expect(name.hasSuffix("(build 202611210902)"))
        #expect(name.first?.isNumber == true)
    }

    @Test func aFolderFromBeforeBuildsWereWrittenDownIsKeptToo() throws {
        let name = try #require(BuildBackup.name(lastBuild: nil, build: "1", hasData: true, now: now))
        #expect(!name.contains("build"))
    }

    @Test func theSameBuildAndANewFolderKeepNothing() {
        #expect(BuildBackup.name(lastBuild: "1", build: "1", hasData: true, now: now) == nil)
        #expect(BuildBackup.name(lastBuild: nil, build: "1", hasData: false, now: now) == nil)
    }

    @Test func aBuildNumberCannotLeaveTheFolder() throws {
        let name = try #require(BuildBackup.name(lastBuild: "../../x/1", build: "2", hasData: true, now: now))
        #expect(!name.contains("/"))
    }

    @Test func onlyCrasOwnFiles() {
        #expect(BuildBackup.includes("sidebar.json"))
        #expect(!BuildBackup.includes("sidebar.json.bak"))
        #expect(!BuildBackup.includes("cra.log"))
        #expect(!BuildBackup.includes(".hidden.json"))
    }

    @Test func theLastFiveStay() {
        let names = (1...7).map { "2026-12-0\($0) 10.00.00" }
        #expect(BuildBackup.expired(names.shuffled()) == ["2026-12-01 10.00.00", "2026-12-02 10.00.00"])
        #expect(BuildBackup.expired(Array(names.prefix(5))).isEmpty)
        #expect(BuildBackup.expired(names + ["mine"]).contains("mine") == false)
    }
}
