import AppKit
import SwiftUI

/// Where the BenchBar window is: an app pane, the first run wizard, or one
/// bench's page and tab. General, Menu Bar and About are panes again (one
/// window): the sidebar footer and ⌘, lead to them.
nonisolated enum WindowPane: Hashable, Sendable {
    case profiles, discovery, wizard
    /// What ran on this Mac that changed something, from `benchbar history`.
    case history
    /// On your network: rooms joined and rooms nearby (guest side of sharing).
    case network
    case general, menuBar, about
    case bench(String)
}

nonisolated enum BenchTab: String, CaseIterable, Hashable, Sendable, Identifiable {
    case overview = "Overview", sites = "Sites", apps = "Apps", health = "Health", sharing = "Sharing"
    var id: String { rawValue }

    /// The tabs shown: Sharing only while the lan-rooms lab is on and the CLI has the command.
    static func visible(lanRooms: Bool, sharingAvailable: Bool) -> [BenchTab] {
        allCases.filter { $0 != .sharing || (lanRooms && sharingAvailable) }
    }
}

/// Lets the popover, the menu and notifications open the window at a pane.
@Observable
final class WindowRouter {
    /// nil: the window's own first page, the wizard on a Mac without a bench,
    /// else the first bench (`MainWindowView.pane`).
    var pane: WindowPane?
    var benchTab: BenchTab = .overview
    /// The site row of the sidebar that opened the Sites tab, to draw it selected.
    var sidebarSite: String?
    /// Set to open the Repair sheet on the bench page when it appears.
    var repairRequested = false
    var scanRequested = false
    /// Set by Add Bench > Adopt Existing Bench…: Find Benches asks for one
    /// bench's folder and opens its setup plan.
    var adoptRequested = false
    var setupRequest: String?
    var startAfterSetup = false
    /// Set by the popover: the Sites tab of this bench opens its Add Hosts Lines sheet.
    var hostsRequest: String?
    /// Set by the popover's Open as menu: the Sites tab of this bench opens the Find User sheet for the site.
    var findUserRequest: FindUserRequest?
    /// Set by the Help menu: the About pane opens its Report a Bug sheet.
    var bugReportRequested = false
    /// Set by the app menu: the About pane checks for updates.
    var updateCheckRequested = false
    /// Set by Help > Show Walkthrough and the wizard's Take the Tour: the window shows the sheet.
    var walkthroughRequested = false
    /// Set by Help > Keyboard Shortcuts: General scrolls to that section.
    var scrollTarget: String?
    /// Why a benchbar:// link did nothing (no such bench, which bench):
    /// shown on top of the window until dismissed.
    var notice: String?
    /// A benchbar://profile link: Team Profiles opens the sheet prefilled.
    var profileRequest: URLRouter.ProfileLink?

    /// Where Cancel on the wizard's first page goes back to: the page that was
    /// showing when the wizard opened (nil pane: the window's own first page).
    var wizardReturn: (pane: WindowPane?, tab: BenchTab)?

    /// The wizard, remembering the page it replaces.
    func showWizard() {
        if pane != .wizard { wizardReturn = (pane, benchTab) }
        pane = .wizard
    }

    func show(bench path: String, tab: BenchTab = .overview) {
        pane = .bench(path)
        benchTab = tab
        sidebarSite = nil
    }
}

/// The BenchBar window: the benches (each with its sites), Team Profiles and
/// Find Benches in the sidebar, the first run wizard as the empty state.
/// Everything here runs the CLI; the popover stays the quick path for start,
/// stop and open.
struct MainWindowView: View {
    let store: BenchStore
    @Bindable var router: WindowRouter
    let workbench: Workbench
    let about: AboutModel
    let discovery: BenchDiscovery
    let wizard: WizardView
    var settings: AppSettings?
    /// General and Menu Bar, made by the app delegate (they need its services).
    var makeSettings: ((SettingsView.Part) -> SettingsView)?
    /// The guest side of rooms; nil in snapshots.
    var guest: GuestSlot?

    /// The page shown: the router's, else the first bench, else the wizard.
    /// nil while the bench list has not been read yet.
    var pane: WindowPane? {
        if let pane = router.pane { return pane }
        if let first = store.benches.first { return .bench(first.path) }
        return store.hasLoadedBenches || !cliReady ? .wizard : nil
    }

    /// Once, on its own: the first time the window shows a bench.
    private func offerWalkthrough() {
        guard let settings, WalkthroughModel.shouldShowOnItsOwn(
            seen: settings.walkthroughSeen, benchCount: store.benches.count, onWizard: pane == .wizard || pane == nil) else { return }
        settings.walkthroughSeen = true
        router.walkthroughRequested = true
    }

    private var cliReady: Bool {
        if case .ready = store.cli { return true }
        return false
    }

    /// The sidebar's selected row.
    var selection: SidebarItem? {
        switch pane {
        case .bench(let path):
            if router.benchTab == .sites, let site = router.sidebarSite { return .site(bench: path, name: site) }
            return .bench(path)
        case .profiles: return .profiles
        case .history: return .history
        case .discovery: return .discovery
        case .network: return .network
        case .general, .menuBar, .about, .wizard, .none: return nil
        }
    }

    private func select(_ item: SidebarItem?) {
        switch item {
        case .bench(let path): router.show(bench: path)
        case .site(let path, let name):
            router.show(bench: path, tab: .sites)
            router.sidebarSite = name
        case .profiles: router.pane = .profiles
        case .history: router.pane = .history
        case .discovery: router.pane = .discovery
        case .network: router.pane = .network
        case .none: break
        }
    }

    var body: some View {
        content
            // the page the window opens on becomes the router's: the window
            // reports the bench whose Overview (with the charts) is shown
            .onChange(of: pane, initial: true) { _, shown in
                if router.pane == nil, let shown { router.pane = shown }
                offerWalkthrough()
            }
            .onChange(of: store.benches.count) { offerWalkthrough() }
            .sheet(isPresented: $router.walkthroughRequested) {
                WalkthroughSheet { router.walkthroughRequested = false }
            }
    }

    private var content: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                // a closure, not the method reference select(_:): the Swift 6.3
                // compiler of Xcode 26.6 crashed emitting its isolated thunk
                MainSidebar(store: store, model: SidebarModel(benches: store.benches, showsNetwork: Labs.shared.isOn(.lanRooms)),
                            selection: Binding(get: { selection }, set: { select($0) }))
                Divider()
                SidebarFooter(router: router, wizard: wizard.run)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            detail
                .frame(minWidth: WindowMetrics.detailMinWidth, minHeight: 460)
                .safeAreaInset(edge: .top, spacing: 0) {
                    let shown = WindowBanner.shown(update: about.offer?.showsBanner == true, notice: !store.notices.isEmpty,
                                                   link: router.notice != nil)
                    VStack(spacing: 0) {
                        if shown == .link, let notice = router.notice {
                            NoticeBanner(text: notice) { router.notice = nil }
                                .padding([.horizontal, .top], WindowMetrics.paneInset)
                        }
                        if shown == .notice, let first = store.notices.first {
                            DefaultsNoticeBanner(notice: first, more: store.notices.count - 1) { store.dismissNotice(first.id) }
                                .padding([.horizontal, .top], WindowMetrics.paneInset)
                        }
                        if shown == .update, let offer = about.offer {
                            UpdateBanner(offer: offer).padding([.horizontal, .top], WindowMetrics.paneInset)
                        }
                    }
                    // the same floor as the pane under it: the window asks its view for its
                    // smallest size, and a banner measured without a width wraps its text to a
                    // word a line. That height became the least the window could be (8510 points
                    // with the first notice of the 0.9 update).
                    .frame(minWidth: WindowMetrics.detailMinWidth)
                }
        }
    }

    @ViewBuilder private var detail: some View {
        switch pane {
        case .none:
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .wizard:
            wizard
        case .general:
            makeSettings?(.general).navigationTitle("General")
        case .menuBar:
            makeSettings?(.menuBar).navigationTitle("Menu Bar")
        case .about:
            AboutPane(store: store, model: about, router: router).navigationTitle("About BenchBar")
        case .profiles:
            ProfilesPane(store: store, workbench: workbench, router: router).navigationTitle("Team Profiles")
        case .history:
            HistoryPane(workbench: workbench).navigationTitle("History")
        case .discovery:
            DiscoveryPane(discovery: discovery, router: router).navigationTitle("Find Benches")
        case .network:
            if Labs.shared.isOn(.lanRooms), let guest = guest?.store {
                VStack(alignment: .leading, spacing: 0) {
                    PaneHeader(symbol: "wifi", tint: .blue, title: NetworkPanePresentation.headerTitle,
                               subtitle: NetworkPanePresentation.headerSubtitle)
                    NetworkPane(store: guest)
                }
                .navigationTitle(NetworkPanePresentation.title)
            }
        case .bench(let path):
            if let bench = store.benches.first(where: { $0.path == path }) {
                BenchPage(store: store, workbench: workbench, bench: bench, router: router)
                    .navigationTitle(bench.name)
                    .id(bench.path)
            } else {
                ContentUnavailableView("This bench is gone", systemImage: "questionmark.folder",
                                       description: Text("benchbar list no longer reports it."))
            }
        }
    }
}

/// Benches first, each with its sites beneath, then Team Profiles and Find Benches.
struct MainSidebar: View {
    let store: BenchStore
    let model: SidebarModel
    @Binding var selection: SidebarItem?

    var body: some View {
        List(selection: $selection) {
            Section("Benches") {
                if model.isEmpty {
                    Text(SidebarModel.emptyText).foregroundStyle(.secondary)
                }
                ForEach(model.benches) { row in
                    HStack(spacing: WindowMetrics.rowSpacing) {
                        Image(systemName: "circle.fill").font(.caption2).imageScale(.small)
                            .foregroundStyle(StatePill.color(for: row.state))
                            .environment(\.backgroundProminence, .standard)
                            .offscreenSafe()
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: WindowMetrics.lineSpacing) {
                            Text(row.name)
                            if let hint = row.hint {
                                Text(hint).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer()
                        if row.isBusy { ProgressView().controlSize(.mini) }
                    }
                    .help([row.path, row.guidance].compactMap { $0 }.joined(separator: "\n"))
                    // the dot is colour only: one element, name plus the state in words
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(row.accessibilityValue)
                    .tag(SidebarItem.bench(row.path))
                    .contextMenu {
                        if let bench = store.benches.first(where: { $0.path == row.path }) {
                            BenchContextMenu(store: store, bench: bench)
                        }
                    }
                    ForEach(row.sites) { site in
                        HStack(spacing: 6) {
                            Image(systemName: site.isDefault ? "star.fill" : "globe").font(.caption2)
                                .foregroundStyle(site.isDefault ? Color.yellow : Color.secondary)
                                .environment(\.backgroundProminence, .standard)
                                .offscreenSafe()
                                .accessibilityLabel(site.isDefault ? String(localized: "Default site") : String(localized: "Site"))
                            Text(site.name)
                        }
                        .font(.callout)
                        .lineLimit(1).truncationMode(.middle)
                        .padding(.leading, WindowMetrics.paneInset - 4)
                        .tag(SidebarItem.site(bench: row.path, name: site.name))
                            .help("Sites of \(row.name)")
                    }
                }
            }
            Section {
                Label("Team Profiles", systemImage: "person.2").tag(SidebarItem.profiles)
                Label("Find Benches", systemImage: "folder.badge.plus").tag(SidebarItem.discovery)
                Label("History", systemImage: "clock.arrow.circlepath").tag(SidebarItem.history)
                if model.showsNetwork { Label("On your network", systemImage: "wifi").tag(SidebarItem.network) }
            }
        }
    }
}

/// The "+" pinned at the bottom of the sidebar, then the gear (General, Menu
/// Bar) and About: the app's own panes, kept out of the list of benches.
struct SidebarFooter: View {
    @Bindable var router: WindowRouter
    let wizard: WizardRun

    var body: some View {
        HStack(spacing: 12) {
            Menu {
                Button("New Bench…", systemImage: "plus.square") {
                    wizard.reopen()
                    router.showWizard()
                }
                Button("Adopt Existing Bench…", systemImage: "arrow.down.doc") {
                    router.adoptRequested = true
                    router.pane = .discovery
                }
                Button("Find Benches…", systemImage: "folder.badge.plus") { router.pane = .discovery }
            } label: {
                // a label, like Reminders' Add List: a bare "+" read as unfinished
                Label("Add Bench", systemImage: "plus.circle")
                    .labelStyle(.titleAndIcon)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("New Bench, Adopt Existing Bench, Find Benches")
            Spacer()
            Menu {
                Button("General", systemImage: "gearshape") { router.pane = .general }
                Button("Menu Bar", systemImage: "menubar.rectangle") { router.pane = .menuBar }
            } label: {
                Image(systemName: "gearshape")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Settings")
            .help("Settings (⌘,): General and Menu Bar")
            footerButton("info.circle", label: String(localized: "About BenchBar"),
                         help: String(localized: "About BenchBar: versions, Check for Updates, Report a Bug")) { router.pane = .about }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .imageScale(.large)
        .frame(height: 28)
        .padding(.horizontal, WindowMetrics.spacing).padding(.vertical, WindowMetrics.rowSpacing)
    }

    private func footerButton(_ symbol: String, label: String, help: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(.borderless)
            .accessibilityLabel(label)
            .help(help)
    }
}

/// The banner above the panes of the window: one at a time. A banner adds its height to the
/// least the window can be, and a 13 inch display of 1440 x 900 with the Dock on screen has
/// about 800 points for a window. The longest notice alone needs 739; with a second banner the
/// lower edge of the window, with Add Bench, Settings and About, went behind the Dock.
///
/// The order: the notice of a link first, since it answers what the person just did; then the
/// notices of an update, one by one; then an update on offer, which is also in the menu and on
/// About. Each one shows when the one before it is dismissed.
nonisolated enum WindowBanner: CaseIterable, Sendable {
    case link, notice, update

    static func shown(update: Bool, notice: Bool, link: Bool) -> WindowBanner? {
        if link { return .link }
        if notice { return .notice }
        return update ? .update : nil
    }
}

/// A message for the whole window, for now only from a benchbar:// link.
struct NoticeBanner: View {
    static let lineLimit = 3

    let text: String
    let dismiss: () -> Void

    var body: some View {
        // the text can hold words of the link: three lines at most, whatever they are
        PaneBanner(symbol: "link", tint: .orange, title: String(localized: "A BenchBar link did nothing"), detail: text,
                   detailLineLimit: Self.lineLimit, dismiss: dismiss)
    }
}

/// A default an update changed: what it is, the switch back and a link to the
/// page that explains it. One at a time; Dismiss runs `benchbar notices --dismiss ID`
/// and shows the next.
struct DefaultsNoticeBanner: View {
    let notice: BenchNotice
    /// How many more notices wait behind this one.
    let more: Int
    let dismiss: () -> Void

    var title: String { more > 0 ? String(localized: "\(notice.title) (\(more) more after this)") : notice.title }

    var body: some View {
        PaneBanner(symbol: "info.circle.fill", tint: .orange, title: title, detail: notice.banner,
                   dismissHelp: String(localized: "Dismiss this notice"), dismiss: dismiss) {
            HStack {
                if let doc = notice.doc, let url = URL(string: doc) {
                    Button("Learn More") { NSWorkspace.shared.open(url) }
                }
                Button("Dismiss", action: dismiss)
            }
            .controlSize(.small)
            .padding(.top, 2)
        }
    }
}

/// The banner with the outcome of the last change, at the top of a pane.
struct ChangeResultBanner: View {
    /// The most lines of the error or the note. The text is the CLI's or the bench's and can be any length (a
    /// run's output, a traceback); the banner is above the page it reports on, and without a limit it took the
    /// page, with its own title and Dismiss button out of sight.
    static let lineLimit = 8

    let workbench: Workbench
    /// Only the outcome of a change made here: a bench's path, or the profiles scope.
    let scope: String

    var body: some View {
        if let result = workbench.result, result.scope == scope {
            PaneBanner(symbol: result.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                   tint: result.succeeded ? .green : .red,
                   title: result.succeeded ? String(localized: "\(result.title): done") : String(localized: "\(result.title): failed"),
                   detail: result.error ?? result.note, detailLineLimit: Self.lineLimit, dismiss: { workbench.result = nil }) {
                if let output = result.output { OutcomeOutput(text: output) }
                if let lease = result.lease {
                    LeaseBreakRow(lease: lease, title: result.title, canBreak: workbench.leaseRetry != nil) { Task { await workbench.breakLease() } }
                }
            }
        }
    }
}

/// The end of what a bench command printed, in the banner of its outcome: a label, then each line of output on one line of
/// its own, cut by the view where the banner ends. The number of lines on screen is then the number of lines of the text,
/// whatever their characters are, and the last one (the error of a command that failed) is never the one a limit cuts.
struct OutcomeOutput: View {
    let text: String

    var lines: [String] { text.split(whereSeparator: \.isNewline).map(String.init) }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Its output (data from the bench, not instructions):").font(.caption).foregroundStyle(.secondary).lineLimit(2)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                // not monospaced: the narrowest pane then holds about 80 characters of a line, which is where the text is cut
                Text(verbatim: line).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.tail)
                    .textSelection(.enabled)
            }
        }
        .padding(.top, 2)
    }
}

/// Who holds the lease that refused a change, and a person's explicit "Break Lease". Nothing else in the app breaks a lease:
/// the button asks first, then runs the same change with `--break-lease`, which the CLI allows only to a person.
struct LeaseBreakRow: View {
    let lease: LeaseRefusal
    let title: String
    var canBreak = true
    let breakLease: () -> Void
    @State private var asking = false

    var body: some View {
        HStack(spacing: WindowMetrics.rowSpacing) {
            // the sentence can hold the note the holder left, of any length
            Text(lease.sentence).font(.caption).lineLimit(3)
            if canBreak {
                Button("Break Lease…") { asking = true }
                    .controlSize(.small)
                    .help("Run it anyway. The holder is not told, and what they are doing may break.")
            }
        }
        .alert("Break the lease of \(lease.holder)?", isPresented: $asking) {
            Button("Break Lease and Run", role: .destructive, action: breakLease)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(lease.sentence) Breaking it runs \"\(title)\" anyway, as you: whoever holds the lease may be in the middle of work on it. The run is recorded in the history.")
        }
    }
}
