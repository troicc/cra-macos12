import AppKit

/// Cra's own question for the user name and password of a profile's proxy (ProxySignIn), a sheet on the window in front, one at a
/// time. Who asks for the same account meanwhile, as an incognito window does behind a launch that is still waiting, gets the
/// same answer. Chrome's prompt, which a page would show instead, takes them for the session and keeps nothing.
@MainActor
final class ProxyPasswordPrompt {
    static let shared = ProxyPasswordPrompt()

    enum Reason: Equatable {
        /// The proxy asks, and nothing is saved.
        case wanted
        /// It didn't take what was typed.
        case notTaken
        /// It took the saved ones once, and doesn't now.
        case noLongerTaken
        /// Settings' Add… and Change….
        case change
    }

    struct Question {
        var account: String
        var server: ProxyServer
        /// The profile's name, as Settings shows it.
        var profile: String
        var reason: Reason
        /// Filled in: the user name that was saved or typed last.
        var user: String
        /// Incognito windows go by the default profile's proxy, and by no other's.
        var alsoIncognito: Bool
    }

    private final class Entry {
        let question: Question
        var askers: [(id: Int, then: (ProxyCredentials?) -> Void)] = []
        var dialog: AppDialog?
        init(_ question: Question) { self.question = question }
    }

    private var entries: [Entry] = []
    private var lastID = 0
    private var retry: ScheduledWork?

    private init() {}

    /// `then` hears nil for Not Now. The block takes the question back, and `then` hears nothing any more.
    func ask(_ question: Question, then: @escaping (ProxyCredentials?) -> Void) -> () -> Void {
        lastID += 1
        let id = lastID
        let entry = entries.first { $0.question.account == question.account } ?? {
            let new = Entry(question)
            entries.append(new)
            return new
        }()
        entry.askers.append((id, then))
        showNext()
        return { [weak self] in self?.withdraw(id) }
    }

    /// Cra quits: "Quit Cra?" needs the window, and nobody answers this one any more.
    func putAway() {
        for entry in entries { finish(entry, nil) }
    }

    private func withdraw(_ id: Int) {
        guard let entry = entries.first(where: { $0.askers.contains { $0.id == id } }) else { return }
        entry.askers.removeAll { $0.id == id }
        if entry.askers.isEmpty { finish(entry, nil) }
    }

    private func finish(_ entry: Entry, _ credentials: ProxyCredentials?) {
        guard let index = entries.firstIndex(where: { $0 === entry }) else { return }
        entries.remove(at: index)
        let askers = entry.askers
        entry.askers = []
        entry.dialog?.close()
        for asker in askers { asker.then(credentials) }
        showNext()
    }

    private func showNext() {
        retry?.cancel()
        retry = nil
        guard let entry = entries.first, entry.dialog == nil else { return }
        let dialog = Self.dialog(entry.question)
        // At a launch there is no window yet, and another sheet may be up.
        guard let window = AppDialog.parentWindow(fitting: dialog.width), DialogPanel.host(for: window).attachedSheet == nil else {
            retry = LiveScheduler.shared.after(0.3) { [weak self] in self?.showNext() }
            return
        }
        entry.dialog = dialog
        dialog.present(over: window) { [weak self, weak entry] response in
            guard let self, let entry else { return }
            let typed = response == .alertFirstButtonReturn ? ProxySignIn.credentials(user: dialog.input ?? "", password: dialog.secret ?? "") : nil
            self.finish(entry, typed)
        }
    }

    private static func dialog(_ q: Question) -> AppDialog {
        let address = "\(q.server.host):\(q.server.port)"
        // Each in one piece: Chinese and Japanese put no space between two sentences.
        let message: String
        switch (q.reason, q.alsoIncognito) {
        case (.wanted, true):
            message = L10n.tr("“\(q.profile)” goes through \(address), which asks for a user name and a password. They stay in your Keychain. Cra signs in with them from now on, in incognito windows too.")
        case (.wanted, false):
            message = L10n.tr("“\(q.profile)” goes through \(address), which asks for a user name and a password. They stay in your Keychain. Cra signs in with them from now on.")
        case (.change, true):
            message = L10n.tr("For “\(q.profile)”, which goes through \(address). They stay in your Keychain. Cra signs in with them from now on, in incognito windows too.")
        case (.change, false):
            message = L10n.tr("For “\(q.profile)”, which goes through \(address). They stay in your Keychain. Cra signs in with them from now on.")
        case (.notTaken, _):
            message = L10n.tr("\(address) didn’t take that user name or password. Check them with your provider and try again.")
        case (.noLongerTaken, _):
            message = L10n.tr("\(address) no longer takes the saved user name and password. Your provider may have changed them.")
        }
        return AppDialog(title: L10n.tr("Sign in to the proxy"), message: message,
                         actions: [DialogAction(L10n.tr("Sign In")), DialogAction(q.reason == .change ? L10n.tr("Cancel") : L10n.tr("Not Now"), role: .cancel)],
                         input: q.user, placeholder: L10n.tr("User name"), requiresInput: true, icon: .passwordKey,
                         secret: "", secretPlaceholder: L10n.tr("Password"))
    }

    /// cra://debug?proxyAsk=<label>: what is asked, for which profile, and who waits; never what is typed.
    var readout: String {
        guard let entry = entries.first else { return "none" }
        let q = entry.question
        return "\(q.reason) for \(q.profile) at \(q.server.host):\(q.server.port) shown=\(entry.dialog == nil ? 0 : 1) waiting=\(entry.askers.count) queued=\(entries.count - 1)"
    }

    /// cra://debug?proxyAnswer=<user>:<password> | cancel, as typed into the sheet and its button pressed.
    func debugAnswer(_ text: String) -> Bool {
        guard let dialog = entries.first?.dialog else { return false }
        if text == "cancel" { dialog.select(1); return true }
        let parts = text.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        dialog.input = parts[0]
        dialog.secret = parts.count > 1 ? parts[1] : ""
        dialog.select(0)
        return true
    }
}
