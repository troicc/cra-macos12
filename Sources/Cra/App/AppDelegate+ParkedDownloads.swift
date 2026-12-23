import CraEngine
import Foundation

/// Downloads that go on after their page was closed (stock CEF ends them with the page, so the bridge keeps it hidden).
extension AppDelegate {
    /// The window the page was in hears how it goes, or another open one of the same kind: a private window's download is never
    /// told to an ordinary window. With none open the list alone has it.
    func parkedDownload(_ download: CraDownloadInfo, owner: CraBrowserDelegate?, incognito: Bool) {
        let history = DownloadHistory.shared
        let known = history.live.contains { $0.id == download.identifier }
        // Still asking where to go: it is listed once it has a place, as with its page (#1645).
        guard known || !download.fullPath.isEmpty else { return }
        let open = mainWindows.filter { !$0.isTornDown && $0.isIncognito == incognito }
        if let window = open.first(where: { $0.browsers === owner }) ?? open.first(where: { $0 === main }) ?? open.first {
            if known { window.adoptDownload(download.identifier) }
            window.browserManager(download: download)
            return
        }
        let name = download.fullPath.isEmpty ? download.suggestedName : (download.fullPath as NSString).lastPathComponent
        history.report(id: download.identifier, name: name, path: download.fullPath, received: download.receivedBytes,
                       total: download.totalBytes, percent: download.percent, complete: download.state == .complete,
                       cancelled: download.state == .cancelled, failed: download.state == .interrupted,
                       paused: download.paused, incognito: incognito, url: download.url)
        if download.state == .complete, !download.fullPath.isEmpty { _ = history.add(path: download.fullPath, incognito: incognito) }
    }
}
