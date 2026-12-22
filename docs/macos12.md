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
   over the SDK's, so the calls compile as they are written. A new one goes here, not into the caller.
3. **What AppKit 12 does differently** (`Sources/CraEngine/CraMonterey.m`), put right once for every view:
   - A press in the title bar's top 28 pt moves the window, unless the view there accepts first responder. AppKit 12 now
     goes by `mouseDownCanMoveWindow`, as 14 does.
   - Every view masked what it holds, which cut shadows off square around rounded cards, and a shadow set on a view's own
     layer was set back to nothing. Cra's views no longer do either. Only the layer's mask changes: AppKit 12's own flag
     also bounds `visibleRect`, and with it every hover area.
   - An infinite frame (`insetBy` with nothing left) raised an exception.
4. **What stock CEF does differently.** A page's Chrome window is made taller than a title bar, or Chromium draws the page
   18 pt above the place that takes its clicks (`FirstWindowBounds` in `CraCEF.mm`, `ChromiumOwnWindow.swift`). Pages live
   in the card that shows them, in tabs, Little Windows and Peeks alike (`EmbeddedPages.swift`), and Chrome's own page menu
   opens there because the page's view names Chrome's window when Chrome looks for it (`CraLendHostWindow`).
5. **Edits** where none of that will do: the title bar made as tall as the title row for whole traffic lights
   (`TitleBarRoom.swift`), a developer bar for narrow windows (`DeveloperBarRoom.swift`), the sheet's backing behind a
   dialog. `git diff <upstream commit, rewritten> -- Sources Packages` shows them all.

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
