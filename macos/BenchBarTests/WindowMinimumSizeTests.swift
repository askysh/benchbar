import AppKit
import SwiftUI
import Testing
@testable import BenchBar

/// The smallest size the BenchBar window lets a person give it. The window takes that size from
/// its view (`MainWindowController.makeWindow`), and a window never opens smaller than it: a
/// banner whose text is measured without a width wraps to a word a line, and the window of 0.9.0
/// rc.3 opened 8510 points tall on a Mac with the three notices of the update, with its lower
/// edge far below the screen and no way to make it smaller. Offscreen: no window is shown.
@Suite("The window's minimum size", .serialized)
struct WindowMinimumSizeTests {
    let snapshots: SnapshotTests
    let bench = "/Users/you/frappe-bench"

    /// What the notice of a link may add to the smallest window: its title, three lines of text
    /// (`NoticeBanner.lineLimit`) and its padding are 99 points on macOS 27. A link must not
    /// choose more: a fourth line is 13 more points, 58 lines are 750.
    static let linkAllowance: CGFloat = 110
    /// The least room a window has on a display the app runs on. macOS 14 is the deployment
    /// target, and the 13 inch MacBook Air of 2018 to 2020 and the 13 inch MacBook Pro up to the
    /// M2 default to 1440 x 900: 876 points under the menu bar, and about 800 above a Dock of the
    /// default size at the bottom. The smallest window fits it, whatever banners are asked for.
    static let smallestScreen: CGFloat = 800
    /// On screen the window is its title bar taller than the minimum of its content, which is
    /// what a test can measure: 739 against 707 with the first notice, on macOS 27.
    static let titleBar: CGFloat = 32

    init() throws { snapshots = try SnapshotTests() }

    func view(_ store: BenchStore, _ router: WindowRouter, about: AboutModel? = nil, workbench: Workbench? = nil) -> MainWindowView {
        MainWindowView(store: store, router: router, workbench: workbench ?? Workbench(store: store), about: about ?? AboutModel(store: store),
                       discovery: BenchDiscovery(store: store), wizard: snapshots.wizardView(store, WizardRun(store: store)),
                       makeSettings: snapshots.settingsPart(store))
    }

    func minimum(_ view: MainWindowView) -> NSSize {
        let window = MainWindowController.makeWindow(view)
        window.layoutIfNeeded()
        return window.contentMinSize
    }

    /// A store whose first bench answers `status` with the three notices of the 0.9 update.
    func storeWithNotices() async throws -> BenchStore {
        let store = try await snapshots.windowStore()
        snapshots.base.cli.answer("status", bench: bench, json: try Fixture.string("status-notices"))
        snapshots.base.cli.answer("notices", json: #"{"schema_version":1,"notices":[]}"#)
        await store.refresh(try #require(store.benches.first { $0.path == bench }))
        return store
    }

    func router() -> WindowRouter {
        let router = WindowRouter()
        router.show(bench: bench, tab: .overview)
        return router
    }

    @Test func withoutABannerTheWindowCanBeSmall() async throws {
        let store = try await snapshots.windowStore()
        let plain = minimum(view(store, router()))
        #expect(plain.height >= 460, "the pane keeps its own minimum")
        #expect(plain.height < 600, "the smallest window without a banner is \(plain.height) points tall")
    }

    /// Each notice of the update in turn, as Dismiss shows them: the four the CLI has, with the
    /// one for a host of rooms.
    @Test func noNoticeOfAnUpdateMakesTheWindowTallerThanTheSmallestScreen() async throws {
        let plain = minimum(view(try await snapshots.windowStore(), router()))
        let store = try await storeWithNotices()
        #expect(store.notices.map(\.id) == ["listen-local", "unknown-flags", "pull-neutralise", "room-seats"])
        while let notice = store.notices.first {
            let size = minimum(view(store, router()))
            #expect(size.height + Self.titleBar <= Self.smallestScreen,
                    "with the notice \(notice.id) the smallest window is \(size.height + Self.titleBar) points tall on screen")
            #expect(size.height > plain.height, "the notice \(notice.id) was not in the window that was measured")
            #expect(size.width == plain.width, "the notice \(notice.id) changes the smallest width: \(size.width), not \(plain.width)")
            store.dismissNotice(notice.id)
        }
    }

    /// Names a link can give to make its message tall: a very long one, one of 58 line ends (60
    /// characters, so a cut by characters keeps it whole), and 60 characters that are each an
    /// emoji sequence of 40 people joined by U+200D.
    static let hostileNames: [String] = [
        String(repeating: "W", count: 4000),
        "x" + String(repeating: "\n", count: 58) + "x",
        String(repeating: Array(repeating: "\u{1F468}", count: 40).joined(separator: "\u{200D}"), count: 60),
    ]

    struct NotExplained: Error {}

    /// The message the app shows for a link to a bench of that name.
    func message(forBench name: String) throws -> String {
        var link = try #require(URLComponents(string: "benchbar://up"))
        link.queryItems = [URLQueryItem(name: "bench", value: name)]
        let benches = [URLRouter.Bench(path: bench, name: "frappe-bench", sites: [])]
        guard case .explain(let text, _) = URLRouter.route(try #require(link.url), benches: benches, selected: nil) else {
            throw NotExplained()
        }
        return text
    }

    /// A link cannot choose the height of the window: not by the length of a name, not by line
    /// ends, not by joined emoji. And a text that reaches the banner some other way has three
    /// lines at most.
    @Test func aLinkCannotChooseTheHeightOfTheWindow() async throws {
        let store = try await snapshots.windowStore()
        let plain = minimum(view(store, router()))
        #expect(Self.hostileNames[1].count == 60 && Self.hostileNames[2].count == 60)
        var texts = try Self.hostileNames.map { try message(forBench: $0) }
        texts.append(String(repeating: "A line of a text that the router did not make.\n", count: 58))
        texts.append(String(repeating: "No bench named frappe-bench-of-another-team is known to BenchBar, so the link did nothing. ", count: 40))
        for text in texts {
            let router = router()
            router.notice = text
            let size = minimum(view(store, router))
            #expect(size.height > plain.height, "the notice of the link was not in the window that was measured")
            #expect(size.height <= plain.height + Self.linkAllowance,
                    "a link notice of \(text.count) characters makes the smallest window \(size.height) points tall, \(plain.height) without it")
            #expect(size.width == plain.width)
        }
    }

    /// The update banner with the most it says: Sparkle's sentence and the note for a copy that
    /// Homebrew installed.
    @Test func theUpdateBannerFitsWithItsLongestText() async throws {
        let store = try await snapshots.windowStore()
        let plain = minimum(view(store, router()))
        let offer = try offer()
        #expect(offer.plan.notes.count == 1 && offer.plan.channel == .sparkle)
        let size = minimum(view(store, router(), about: AboutModel(store: store, offer: offer)))
        #expect(size.height > plain.height, "the update banner was not in the window that was measured")
        #expect(size.height + Self.titleBar <= Self.smallestScreen,
                "with the update banner the smallest window is \(size.height + Self.titleBar) points tall on screen")
    }

    /// Every set of banners that can be asked for leaves a window that fits the smallest screen:
    /// one shows at a time (`WindowBanner.shown`). The first notice alone needs 739 points on
    /// screen; with the update banner it was 837 and with all three about 920.
    @Test func anyBannersAskedForFitTheSmallestScreen() async throws {
        let links = try Self.hostileNames.map { try message(forBench: $0) }
        for bits in 0..<8 {
            let (update, notice, hasLink) = (bits & 1 != 0, bits & 2 != 0, bits & 4 != 0)
            for link in hasLink ? links : [""] {
                let store = notice ? try await storeWithNotices() : try await snapshots.windowStore()
                let router = router()
                if hasLink { router.notice = link }
                let about = update ? AboutModel(store: store, offer: try offer()) : AboutModel(store: store)
                let size = minimum(view(store, router, about: about))
                #expect(size.height + Self.titleBar <= Self.smallestScreen,
                        "with update \(update), notice \(notice), link \(hasLink) the smallest window is \(size.height + Self.titleBar) points tall")
            }
        }
    }

    /// The most a run hands the app: the CLI's `output_tail` is the last 60 lines of the output, each cut at 500
    /// characters (`FL_RUN_TAIL_LINES` and the `cut` of lib/frappe-local/bench-run.sh).
    static let longOutput = (1...60).map { "line \($0) " + String(repeating: "of the output of a bench command ", count: 15) }.joined(separator: "\n")

    /// A run with the most output the CLI hands over, 60 lines of 500 characters, made of `fill`.
    func ran(fill: Character = "x", exit: Int = 0) throws -> RunOutcome {
        let tail = (1...60).map { "line \($0) " + String(repeating: fill, count: 492) }.joined(separator: "\n")
        let json = try JSONSerialization.data(withJSONObject: [
            "schema_version": 1, "command": "migrate", "ok": exit == 0, "ran": true, "command_exit": exit, "exit": exit == 0 ? 0 : 1, "timed_out": false,
            "output_tail": tail, "output_truncated": true, "log": "/Users/you/.local/state/benchbar/logs/run.log",
        ])
        return try BenchJSON.decode(RunOutcome.self, from: json)
    }

    /// The result the app shows for that run: the one `change` leaves (for a run that failed, with the message of
    /// `runFailure`), told what the run printed as `runChange` tells it.
    func result(of ran: RunOutcome) -> Workbench.ChangeResult {
        var result = Workbench.ChangeResult(title: "Run migrate on macdev", error: CLIClient.runFailure(ran, command: "migrate")?.localizedDescription, scope: bench)
        Workbench.tell(ran, command: "migrate", in: &result)
        return result
    }

    /// The narrowest a pane draws its banner: the detail column's floor less the pane's insets.
    static let narrowestPane = WindowMetrics.detailMinWidth - 2 * WindowMetrics.paneInset
    /// The most the banner with the outcome of a change may take of a pane. On macOS 27 its title, eight lines of
    /// text (`ChangeResultBanner.lineLimit`) and its padding are 144 points, and a run that failed (its sentence,
    /// the label and six lines of output) is about 155. The pane under the smallest window is 460 points high and also
    /// holds the bench's header and its tabs.
    static let outcomeAllowance: CGFloat = 175

    /// The height of the outcome banner at the narrowest pane.
    func outcomeHeight(_ result: Workbench.ChangeResult, store: BenchStore) -> CGFloat {
        let workbench = Workbench(store: store)
        workbench.result = result
        let hosting = NSHostingView(rootView: ChangeResultBanner(workbench: workbench, scope: result.scope).frame(width: Self.narrowestPane))
        hosting.layoutSubtreeIfNeeded()
        return hosting.fittingSize.height
    }

    /// The banner with the outcome of a change (above the tabs of a bench's page, and in Team Profiles) stays a
    /// banner. After a run it shows what the command printed, and after a change that failed what the CLI said:
    /// with 60 lines of 500 characters the banner was thousands of points tall in a pane of a few hundred, and
    /// its own title and its Dismiss button were out of sight with the rest of the page.
    @Test func theOutcomeOfAChangeStaysABanner() async throws {
        let store = try await snapshots.windowStore()
        let failure = CLIError.failed(command: "run", exitCode: 1, message: "migrate: It ended with exit 1. " + Self.longOutput)
        let leased = Workbench.ChangeResult(
            title: "Remove expo, moved to " + String(repeating: "/a-folder-with-a-long-name", count: 20), error: "The bench is leased.", scope: bench,
            lease: LeaseRefusal(holder: "agent-7", until: nil, untilText: "2026-12-01T10:00:00Z", note: Self.longOutput))
        let results: [(String, Workbench.ChangeResult)] = [
            ("a run that worked", result(of: try ran())),
            ("a run that failed", result(of: try ran(exit: 2))),
            ("a run of wide characters that failed", result(of: try ran(fill: "W", exit: 2))),
            ("a long error", .init(title: "Update erpnext", error: failure.localizedDescription, scope: bench)),
            ("a long note", .init(title: "Pull from production", error: nil, scope: bench, note: Self.longOutput)),
            ("a long error in Team Profiles", .init(title: "Remove expo", error: Self.longOutput, scope: Workbench.profilesScope)),
            ("a long title and a lease with a long note", leased),
        ]
        for (name, result) in results {
            let height = outcomeHeight(result, store: store)
            #expect(height > 30, "the outcome banner (\(name)) was not measured")
            #expect(height <= Self.outcomeAllowance, "with \(name) the outcome banner is \(height) points tall")
        }
        let short = outcomeHeight(.init(title: "Run migrate on macdev", error: nil, scope: bench, note: "Neutralised: email, scheduler."), store: store)
        #expect(short < 70, "a note of one line makes a banner of \(short) points")
    }

    /// The last line of a run's output is the error of a command that failed, so it is always in the banner.
    /// The output is not in the text the eight lines are counted in: each of its lines is one line on screen,
    /// whatever it is made of, so the banner is as tall with 80 wide letters a line as with 80 narrow ones, and no
    /// limit is left to cut the last. (In one text with the sentence, a line of capitals or of a traceback wrapped
    /// and pushed the last line past the limit.)
    @Test func theLastLineOfARunsOutputIsAlwaysShown() async throws {
        let store = try await snapshots.windowStore()
        for exit in [0, 2] {
            let narrow = result(of: try ran(fill: "i", exit: exit))
            let lines = try #require(narrow.output).split(separator: "\n").map(String.init)
            #expect(lines.count == 6 && lines.first == "(the rest is in the run's log: History, Show Log)")
            #expect(lines.last == "line 60 " + String(repeating: "i", count: 72) + "…", "the last line of the output is the last line shown")
            #expect(OutcomeOutput(text: try #require(narrow.output)).lines.count == 6)
            #expect(narrow.error == (exit == 0 ? nil : "migrate: It ended with exit 2."), "the sentence is without the output")
            let height = outcomeHeight(narrow, store: store)
            for fill: Character in ["W", "漢", "9", "\u{1F468}"] {
                let wide = outcomeHeight(result(of: try ran(fill: fill, exit: exit)), store: store)
                // a point of room: a font the system falls back to for a character can make its line a fraction taller
                #expect(abs(wide - height) <= 1, "with lines of \(fill) the banner is \(wide) points tall, \(height) with lines of i: a line wrapped")
            }
            var none = narrow
            none.output = nil
            #expect(height > outcomeHeight(none, store: store) + 60, "the six lines and their label were not in the banner that was measured")
        }
    }

    /// The outcome banner is in the pane, whose smallest height is its own (460 points): unlike the banners at
    /// the top of the window it does not change the least the window can be.
    @Test func theOutcomeOfAChangeDoesNotChangeTheSmallestWindow() async throws {
        let store = try await storeWithNotices()
        let workbench = Workbench(store: store)
        workbench.result = .init(title: "Update erpnext", error: Self.longOutput, scope: bench)
        #expect(minimum(view(store, router(), workbench: workbench)) == minimum(view(store, router())))
    }

    /// One banner at a time: the notice of a link, then the notices of an update, then the update.
    @Test func oneBannerShowsAtATimeInItsOrder() {
        #expect(WindowBanner.shown(update: false, notice: false, link: false) == nil)
        #expect(WindowBanner.shown(update: true, notice: false, link: false) == .update)
        #expect(WindowBanner.shown(update: false, notice: true, link: false) == .notice)
        #expect(WindowBanner.shown(update: false, notice: false, link: true) == .link)
        #expect(WindowBanner.shown(update: true, notice: true, link: false) == .notice)
        #expect(WindowBanner.shown(update: true, notice: false, link: true) == .link)
        #expect(WindowBanner.shown(update: false, notice: true, link: true) == .link)
        #expect(WindowBanner.shown(update: true, notice: true, link: true) == .link)
    }

    /// An update on offer to a copy with Sparkle that Homebrew installed: the banner's longest text.
    func offer() throws -> UpdateOffer {
        let defaults = try #require(UserDefaults(suiteName: "window-minimum-\(UUID().uuidString)"))
        let offer = UpdateOffer(settings: snapshots.base.settings, currentVersion: "0.8.3", defaults: defaults, sparkle: true)
        offer.environment = { UpdatePlan.Environment(home: "/Users/you", appBundlePath: "/Applications/BenchBar.app", exists: { _ in true }) }
        offer.record(.available(version: "0.9.0", page: try #require(URL(string: "https://github.com/askysh/benchbar/releases/tag/v0.9.0"))))
        #expect(offer.showsBanner)
        return offer
    }
}
