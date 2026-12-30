# Cra on macOS 12

Upstream Cra needs macOS 14 and builds on a Chromium of its own. This branch runs on macOS 12.6 (Apple silicon), on the
last Chromium that does: 150, as OBS Studio ships it in CEF, with H.264, AAC and HEVC. Upstream dropped CEF on 17 Dec
2026; the bridge lives on here in `Sources/CraEngine/CraCEF.mm`, behind upstream's own header.

## Upstream's code stays upstream's

The port is made to be merged again and again, so it changes upstream's files as little as it can:

1. **Mechanical rewrites** (`scripts/macos12/codemod.py`, `wrap_perception.py`): Observation becomes
   [swift-perception](https://github.com/pointfreeco/swift-perception), and SwiftUI bodies are wrapped to be tracked by it.
   They are the same for any version, so they run again on each new one.
2. **Newer names, older system** (`Packages/CraCore/Sources/CraCore/Monterey`, `Sources/Cra/Support/Monterey`): `Duration`,
   `ContinuousClock`, `OSAllocatedUnfairLock`, path arithmetic, `onChange` with two values, `UnevenRoundedRectangle`,
   `ShareLink`, `sizingOptions` and the rest, under the names macOS 13 and 14 gave them. A module's own declaration wins
   over the SDK's, so the calls compile as they are written. A new one goes here, not into the caller. Where SwiftUI 12 can't be
   told from outside, the caller names another view: `LabelMenu` for a menu that is only its label, which 12 draws as a pop-up
   button (picture first, no background, as wide as there is room).
3. **What AppKit 12 does differently** (`Sources/CraEngine/CraMonterey.m`), put right once for every view:
   - A press in the title bar's top 28 pt moves the window, unless the view there accepts first responder. AppKit 12 now
     goes by `mouseDownCanMoveWindow`. On newer ones a button there says it itself too (`titlebarDragExclusion`).
   - Every view masked what it holds, which cut shadows off square around rounded cards, and a shadow set on a view's own
     layer was set back to nothing. Cra's views no longer do either. Only the layer's mask changes: AppKit 12's own flag
     also bounds `visibleRect`, and with it every hover area.
   - An infinite frame (`insetBy` with nothing left) raised an exception.
   - An exception nobody catches ends the app through an instance's `_crashOnException:`, not the class's: a crash report said
     nothing about it (`ExceptionDiagnostics.m` takes over whichever is there).
   - `NSImage` reads no SVG: a picture written in the code as one ended Cra (the Remove button of a folder's icon picker), and a
     site with only an SVG icon had none. AppKit's own drawing of SVG, for symbols, is handed to it (`CraSVGRep`).
4. **What stock CEF does differently.** A page's Chrome window is made taller than a title bar, or Chromium draws the page
   18 pt above the place that takes its clicks (`FirstWindowBounds` in `CraCEF.mm`, `ChromiumOwnWindow.swift`). Pages live
   in the card that shows them, in tabs, Little Windows and Peeks alike (`EmbeddedPages.swift`), and Chrome's own page menu
   opens there because the page's view names Chrome's window when Chrome looks for it (`CraLendHostWindow`). The window
   itself stays behind the page, clear: it comes up without the keys Chromium gives a new one (`CraWatchPageWindow`), and
   while its browser window is on a Space not in front it waits (`ChildWindowRaise`), or macOS would go there. It is left out
   of screen capture, so **no screenshot shows what it draws**: macOS 12 drew its title bar's pale line there, square over
   the card's round top corners (`TitlebarLine.swift`). `check.sh` compares the screen with and without it.
5. **Edits** where none of that will do: the title bar made as tall as the title row for whole traffic lights
   (`TitleBarRoom.swift`), a developer bar for narrow windows (`DeveloperBarRoom.swift`), the sheet's backing behind a
   dialog. `git diff <upstream commit, rewritten> -- Sources Packages` shows them all.

Text the port adds is translated in `resources/l10n/<language>.lproj/Port.strings`, beside upstream's file and read under it: a
merge never meets it, and a translation of upstream's own takes its place.

## A newer upstream

    git fetch upstream
    scripts/macos12/merge-upstream.sh          # or a commit of upstream's
    git push origin HEAD:macos12-check         # every compile error, from GitHub's Macs

`scripts/macos12/UPSTREAM` says which commit was merged last.

## Building and testing

Xcode for macOS 12 can't build Cra. `.github/workflows/build-macos12.yml` does on every push, with CraCore's tests beside
it; a commit whose message says `[scenarios]` also makes an Intel app and takes it through upstream's user journeys, six
Macs at once (GitHub's Intel Macs start at once, its arm64 ones often don't).

GitHub has no Mac on macOS 12. What only Monterey shows is checked on one, in about a minute:

    scripts/macos12/check.sh /path/to/Cra.app

It starts a throwaway copy (its own data folder and home, never key, never in front) and measures real pixels and real
menus: whole traffic lights on their row's line (window, floating sidebar, Library, Little Window), presses in the title band
and in a Little Window's strip, hover areas, the page menu, pages and DevTools drawn where their clicks land, the floating
sidebar's shadow, window and dialog corners, dialogs' text, the Library button's frames.

Upstream's journeys (`Tests/Scenarios`) run on such a Mac too: `CRA_APP=/path/to/Cra.app scripts/scenario.sh <name>`.
Some can't pass on this build whatever Cra does. `Tests/scenario-requires.tsv` names them, each with what it needs: Cra's own
Chromium (`engine chromium`, with the patch or the call that makes the difference) or a newer macOS (`macos 14`). The runner
skips those and prints the reason. A row says what the engine or the macOS can't do; a scenario that only fails here has a
fault to find. They are in a list because the scenarios are upstream's, and most are locked (`Tests/promises`): a line in each
would meet upstream's own edits in every merge. After a merge, `scripts/test-scenario-files.sh` says which rows name a
scenario upstream took away. The port's own scenarios say it themselves: `requires engine cef <why>`, and
`requires macos-before 13 <why>` for what only macOS 12 does, which no Mac of GitHub's runs. Pictures (`snapshot`) are
compared on macOS 26 and later, where the references come from; below it a difference is only noted.

The macOS 12 build's own `cra://debug?` readouts are in `AppDelegate+DebugURLMonterey.swift` and `AppDelegate+DebugURLPrivacy.swift`.

## What this engine lacks

None of upstream's engine patches are in a stock CEF. What Cra does about each is in the table below.

The app's side is `Sources/Cra/Services/CEF`: `StockPage`, the page class that answers upstream's `Cra.*` calls where a page can be
asked from outside, and `StockFeatures`. `EngineOffers` (CraCore) says which commands and Settings rows only the other engine can
serve: they aren't shown.

| Upstream's engine | Without it | Here |
|---|---|---|
| **Tabs and pages** | | |
| History kept over a relaunch (`freezing-vote`) | CEF takes no saved Back and Forward list, so a tab came back with its page alone. | The page opens as before and the rest of its list waits beside it (`KeptHistory`): Back, Forward, the swipe and the history menu go on into it, and the page is scrolled to where it was. `history.length` starts at 1 again, a page's own `history.back()` ends at the page it opened with, and text in forms is gone. |
| Sleeping in place (`freezing-vote`) | Chromium can't put a tab to sleep and keep it. | The tab closes its page and loads it again when shown, with its list and scroll position. Sites that may notify and calls keep their tab awake. |
| Cra's freezing vote, open connections (`freezing-vote`, `page-live-connections`) | Chromium freezes hidden pages by itself after the five used last, also one with an open WebSocket. | Nothing: such a page runs for five seconds a minute until it is shown. |
| Which tab makes sound (`audible-state`) | No speaker, no sidebar player, no video following you out of its tab, and a playing tab could be put to sleep. | Cra listens to each page's players through DevTools (`PageSound`). Web Audio without a player and players embedded from another site aren't heard, and a player whose track is silent counts as sound: its tab has a speaker and stays awake. The sidebar player has no Next and Previous. |
| Camera and microphone in use, Meet's own call window (`auto-pip-tab-hidden`) | Never said. | Nothing. Leaving a call's tab moves its video, if it plays with sound, into Picture in Picture. |
| Pop-ups held back (`blocked-popups`) | Chrome's blocker listed them where nobody sees it. | The bridge holds them back by Chrome's rule and hands Cra the list. |
| A clicked link's new tab, which Chrome makes and the engine hands over (`cra-links`) | CEF says only that the link wants a tab, for ⌥⌘ and ⌥⇧⌘ too. The tab went right below its page whatever Settings ▸ Links says, a Little Window opened another one, and nothing opened in Split View. | It goes where a link's from a page on Safari's engine goes, which are the same places, and the click's own keys say what was asked for (`StockPage.linkWantsTab`). |
| What a page did to its own address (`DidReplaceEntry`) | CEF says that it moved, not how. The command bar listed a site's home page under the title of the story opened in it. | The page's place in Chromium's list tells (`HistoryPlace`). |
| A page or an extension bringing its tab forward (`page-activate`, `extension-tab-activate`) | A notification's click brought up an empty window and left the tab behind. | The tab comes forward. An extension that only marks a tab as active (`chrome.tabs.update`) still moves nothing. |
| The page's menu (`context-menu-embedded-view`) | It didn't open. | `CraLendHostWindow`. |
| Whole pages translated (`translate-ui`) | No translation, and none of macOS 12's own for an app to use. | The button and its settings aren't shown. Selected text has macOS's Translate in the page's menu. |
| Web push (`gcm-enabled`) | Turning notifications on hung: CEF leaves Google's push service out, and the call never came back. | Sites are told there is no push. They notify while their page is open. |
| Sites' notifications (`cra-notifications-modern-client`) | macOS takes an app for one kind of notification client, and Notify Me makes Cra the newer kind; Chromium posts through the older one, and macOS refused every one of them. | Chromium's own switch for the newer center is on (`StockNotifications`). macOS asks for permission when Cra first starts, not with the first notification. |
| A page with no background of its own ([cef#3891](https://github.com/chromiumembedded/cef/issues/3891)) | The first page of a tab is clear there. On screen Cra's colour shows through; a screenshot was black, and with it the toolbar over a white page and its card in ⌃Tab. | Such a screenshot is laid over that colour (`ClearPicture`). |
| A hidden tab's picture (`cra-page-compositor`) | Its window keeps what it last drew in the GPU process. | Nothing: it goes when the tab sleeps. |
| The window a page sees (upstream's later `cra-page-window-bounds`) | `outerWidth - innerWidth` was the sidebar's width, which Discord and others take for open DevTools: every other tab signed out. | A page is told of its own column (`CraColumnWindow`). |
| A page whose site held files back (not a patch of upstream's) | Cloudflare gives a new visitor the page and holds back its style sheets and scripts until its check in the page has run; nothing asks for them again. An incognito window is a new visitor each time. | The page is loaded once more after the check (`HeldBackFiles`, `StockPage.siteHeldBackFile`), unless someone is using it. |
| "Sign in with" by FedCM (`cra-fedcm-dialog`) | Its dialog hangs on a window an embedded page doesn't have: a crash. | FedCM is off; sites open their sign-in window. |
| Speech recognition (`speech-on-device`) | Ends with a network error. | Nothing. |
| Spare pages (`spare-pages`) | An extension that lists tabs sees one empty tab too many for each profile. | Nothing. |
| **Extensions** | | |
| The popup's page (`extension-popup-browser-info`, `extension-popup-no-popout-wait`) | It opened 2.3 s after the click: its page waits two seconds for an answer CEF has for its own pages only. | The wait is 200 ms: two instructions of the pinned framework, changed as the app is put together (`scripts/macos12/cef-popup-wait.py`, which stops the build on a framework it doesn't know). |
| Side panels (`extension-side-panels`) | The button did nothing: Chrome's panel opened in a window nobody sees. | The button opens Cra's panel. To its extension the panel is a tab, so one that asks for the page beside it gets itself; and a panel the extension opens by itself doesn't show. |
| A popup with no page under it: over a Safari page, or with no tab open (`extension-side-panels`) | Its page opens in a window of Cra's, and to its extension it is a tab. | It has the keyboard as it opens (`ExtensionPageWindow`). One that asks for the page in front gets itself. |
| A button of an extension that is off (`extension-trigger-action-null-checks`) | Chromium crashed, and Cra with it. | Cra looks at Chromium's own settings right before every click. |
| Manifest V2 (`extensions-manifest-v2`) | Chromium 150 refuses it. | uBlock Origin and the extensions in Cra's own folder are on Chromium's list of exceptions (`ManifestV2Exceptions`). Another old package doesn't install. |
| After an install (`extension-install-ui-null-tab`) | Cra crashed: Chrome comes back to the window it opens to say "added", which the bridge had closed. And CEF took the store's package for one of the user's downloads. | The window stays, unseen, until Chrome is done with it. The package is left to Chrome's installer. |
| Turning one on and off | Only on chrome://extensions. | Cra asks that page, out of sight, and it is done a moment later: a search engine picked in place of an extension's waits for that. Remove in the button's menu opens it. |
| One extension for several profiles, copies for some profiles (`extension-profiles`) | Needs Chrome's policy. | Sharing isn't offered, and a copy imported from Arc or Dia runs in every profile. |
| A tab an extension opens (`extension-tabs-create`) | Chrome opened a window for it. | Cra opens the page as a tab and closes that window: the extension's own handle on the tab is dead. |
| Windows (`extensions-normal-windows`) | To an extension each tab is a pop-up window of its own: no tab groups, no `chrome.action.openPopup`. | Nothing. |
| Icons and badges that change (`extensions-action-updates`), rows of their own in the button's menu | Never said. | The button keeps the icon and name of its manifest. |
| A page and its downloads | CEF ends a download with the page that started it, file and all. `Page.close`, which asks a page before its tab closes, did that. | `-close` keeps the page, hidden, until its downloads are over (`park`), and a page with one is closed that way (`PageCloseAsk`); a window still open hears how they go (`AppDelegate+ParkedDownloads`). `window.close()` in such a page goes the same way (`watchForPageClosing`). A page that would ask "Leave site?" still takes them along when it is left: their rows say Cancelled. |
| Save Image As… and a save panel's Cancel (`cra-downloads`) | CEF names no download the page's menu asked a place for, and leaves one without a place in progress: a row that ran for good, "downloads in progress" at every quit, a hidden file in Downloads. | The first new download after the menu's command is that one (`CraIsSaveAsDownload`), and Cancel ends the download there and then. |
| Downloads an extension starts (`downloads-without-cef-browser`) | CEF cancels them. | Nothing. |
| Requests that say who asks (`cors-origin-header`) | An extension's own request can arrive without the extension's name, and a server that checks it says no. | Nothing. |
| A copy that reloads itself (`extension-reload-location`) | It came back turned off. | Developer mode is on in chrome://extensions while Cra loads extensions of its own; then it stays on. |
| Quitting while an extension's hidden page holds a database another one waits for (`cra-feature-observer-after-performance-manager`) | Chromium stops on a check of its own at the very end. | Nothing: Cra has written its own files by then. |
| **Safety and Chrome's own** | | |
| A focus change AppKit calls an error, `_newFirstResponderAfterResigning` (in upstream's bridge, not a patch) | Chromium makes every exception fatal: a text field in a popover or panel giving up focus as another window took the keyboard ended Cra. | The port's bridge drops it as upstream's does (`CraDropFirstResponderAfterResigningException`). |
| Passkeys (`webauthn-keychain-access-group`) | Touch ID passkeys need a signature this build doesn't have, and macOS 12 gives browsers none of its own. | Settings says so. |
| Safe Browsing (`safe-browsing-update-interval`) | The lists need a key from Google. | Nothing: there is no warning before a dangerous site. |
| The Keychain item (`keychain-service-name`) | Cookies and passwords are locked with "Chromium Safe Storage", which other browsers made from Chromium share. | Nothing: they are encrypted all the same. |
| Fingerprinting protection (`fingerprinting-protection`) | The switch has no engine behind it. | It isn't shown: sites read this Mac as it is. |
| Sites installed as apps, sites that open links | Chrome's own, out of CEF's reach. | Install Page as App… and its settings aren't shown. Websites… opens Chrome's list. |
| chrome://settings ▸ On startup (`settings-no-on-startup`) | The page is there and does nothing. | Nothing: Cra restores its own tabs. |
