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

    /// What one banner may add to the smallest window: the longest notice of the 0.9 update, at
    /// the narrowest pane, adds about 250 points. A banner measured without a width adds thousands.
    static let bannerAllowance: CGFloat = 260
    /// The smallest display the app runs on: macOS 14 is the deployment target, and the 13 inch
    /// MacBook Air of 2018 to 2020 and the 13 inch MacBook Pro up to the M2 default to 1440 x 900,
    /// which is 876 points under the menu bar. The smallest window fits it with any banners.
    static let smallestScreen: CGFloat = 876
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

    /// Each notice of the update in turn, as Dismiss shows them.
    @Test func aNoticeOfAnUpdateDoesNotMakeTheWindowTallerThanAScreen() async throws {
        let plain = minimum(view(try await snapshots.windowStore(), router()))
        let store = try await storeWithNotices()
        #expect(store.notices.count == 3)
        while let notice = store.notices.first {
            let size = minimum(view(store, router()))
            #expect(size.height <= plain.height + Self.bannerAllowance,
                    "with the notice \(notice.id) the smallest window is \(size.height) points tall, \(plain.height) without it")
            #expect(size.width == plain.width, "the notice \(notice.id) changes the smallest width: \(size.width), not \(plain.width)")
            store.dismissNotice(notice.id)
        }
    }

    /// The other two banners of the same place: a link that did nothing, and an update on offer.
    @Test func theLinkNoticeAndTheUpdateBannerDoNotEither() async throws {
        let store = try await snapshots.windowStore()
        let plain = minimum(view(store, router()))

        let withLink = router()
        withLink.notice = String(repeating: "No bench named frappe-bench-of-another-team is known to BenchBar, so the link did nothing. ", count: 6)
        let link = minimum(view(store, withLink))
        #expect(link.height <= plain.height + Self.bannerAllowance, "with a link notice the smallest window is \(link.height) points tall")

        let update = minimum(view(store, router(), about: AboutModel(store: store, offer: try offer())))
        #expect(update.height <= plain.height + Self.bannerAllowance, "with the update banner the smallest window is \(update.height) points tall")
    }

    /// Every set of banners that can be asked for leaves a window that fits the smallest screen.
    /// The three at once need about 920 points on screen, so at most two show (`WindowBanner.shown`).
    @Test func anyBannersTogetherFitTheSmallestScreen() async throws {
        let link = "No bench named frappe-bench-of-another-team is known to BenchBar, so the link did nothing."
        for (update, notice, hasLink) in [(true, true, false), (true, false, true), (false, true, true), (true, true, true)] {
            let store = notice ? try await storeWithNotices() : try await snapshots.windowStore()
            let router = router()
            if hasLink { router.notice = link }
            let about = update ? AboutModel(store: store, offer: try offer()) : AboutModel(store: store)
            let size = minimum(view(store, router, about: about))
            #expect(size.height + Self.titleBar <= Self.smallestScreen,
                    "with update \(update), notice \(notice), link \(hasLink) the smallest window is \(size.height + Self.titleBar) points tall")
        }
    }

    @Test func atMostTwoBannersShowAndTheUpdateBannerIsTheOneThatWaits() {
        #expect(WindowBanner.shown(update: false, notice: false, link: false).isEmpty)
        #expect(WindowBanner.shown(update: true, notice: false, link: false) == [.update])
        #expect(WindowBanner.shown(update: true, notice: true, link: false) == [.update, .notice])
        #expect(WindowBanner.shown(update: true, notice: false, link: true) == [.update, .link])
        #expect(WindowBanner.shown(update: false, notice: true, link: true) == [.notice, .link])
        #expect(WindowBanner.shown(update: true, notice: true, link: true) == [.notice, .link])
    }

    func offer() throws -> UpdateOffer {
        let defaults = try #require(UserDefaults(suiteName: "window-minimum-\(UUID().uuidString)"))
        let offer = UpdateOffer(settings: snapshots.base.settings, currentVersion: "0.8.3", defaults: defaults, sparkle: false)
        offer.record(.available(version: "0.9.0", page: try #require(URL(string: "https://github.com/askysh/benchbar/releases/tag/v0.9.0"))))
        #expect(offer.showsBanner)
        return offer
    }
}
