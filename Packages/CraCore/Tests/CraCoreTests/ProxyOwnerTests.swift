import CraCore
import Foundation
import Testing

/// A tab container's pages, and an agent's in a clean profile, go through the proxy of the profile they belong to.
struct ProxyOwnerTests {
    private let work = BrowserProfile(id: UUID(uuidString: "A0000000-0000-0000-0000-000000000001")!, name: "Work")

    private func owner(_ folder: String, _ containers: [TabContainer] = []) -> String? {
        ProxyOwner.owner(ofFolder: folder, containers: containers, profiles: [work])
    }

    @Test func aProfileHasItsOwn() {
        #expect(owner("Default") == nil)
        #expect(owner(work.directoryName) == nil)
    }

    @Test func aContainerGoesWithItsProfile() {
        let ofDefault = TabContainer(name: "Personal", color: .blue)
        let ofWork = TabContainer(name: "Bank", color: .green, profileID: work.id)
        let ofNobody = TabContainer(name: "Old", color: .red, profileID: UUID())
        let all = [ofDefault, ofWork, ofNobody]
        #expect(owner(ofDefault.directoryName, all) == "Default")
        #expect(owner(ofWork.directoryName, all) == work.directoryName)
        // Its profile was deleted, or the container itself while its page is still up.
        #expect(owner(ofNobody.directoryName, all) == "Default")
        #expect(owner(ofWork.directoryName) == "Default")
    }

    @Test func anAgentsCleanProfileGoesWithDefault() {
        #expect(owner(MCPCleanProfile.folderName(connection: UUID())) == "Default")
    }
}
