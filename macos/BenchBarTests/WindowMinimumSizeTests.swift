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

    func view(_ store: BenchStore, _ router: WindowRouter, about: AboutModel? = nil) -> MainWindowView {
        MainWindowView(store: store, router: router, workbench: Workbench(store: store), about: about ?? AboutModel(store: store),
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
