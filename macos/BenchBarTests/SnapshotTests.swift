import AppKit
import SwiftUI
import Testing
@testable import BenchBar

/// Renders the popover, the window, its panes and its sheets with fixture
/// data, in light and dark, and checks each render against a reference image
/// (SnapshotCompare, Snapshots/macos<N>/). The renders also go to
/// ~/Library/Caches/BenchBarSnapshots, which the Snapshots workflow uploads.
///
///   scripts/macos-build.sh --test                         compare
///   touch ~/Library/Caches/BenchBarSnapshots/record       write the references
///
/// Offscreen: nothing opens on screen and no app is activated. The docs
/// images (DocsSnapshotTests) do open a window, so they run only when the
/// `on-screen` marker is in that folder.
nonisolated let snapshotDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Caches/BenchBarSnapshots")

nonisolated let docsOnScreenEnabled = FileManager.default.fileExists(atPath: snapshotDir.appendingPathComponent("on-screen").path)

/// The clock of every render: uptime ("up 3d 8h") and the age of a backup
/// ("Backed up 6 hours ago") come from it, so a render never depends on the
/// time it ran. After the dates in the fixtures.
nonisolated let snapshotNow = Date(timeIntervalSince1970: 1_790_676_000) // 2026-09-29T10:00:00Z

/// The bench path of a render that draws it; a temporary folder would
/// differ in every run and on every Mac.
nonisolated let snapshotBenchPath = "/Users/you/frappe-bench"

@Suite("Snapshots", .serialized)
struct SnapshotTests {
    let base: BenchStoreTests
    let out = snapshotDir

    init() throws { base = try BenchStoreTests() }

    @Test func popoverRunningWithDoctor() async throws {
        base.cli.answer("list", json: base.listJSON())
        base.cli.answer("status", json: base.statusJSON("running").replacingOccurrences(of: "\"pid\":null", with: "\"pid\":4242"))
        base.cli.answer("doctor", json: try Fixture.string("doctor"))
        let store = base.makeStore()
        await store.start(polling: false)
        await store.runDoctor(on: try #require(store.selected))
        try render(PopoverView(store: store, commands: AppCommands()), "popover-running")
    }

    @Test func benchResources() async throws {
        base.cli.answer("list", json: base.listJSON())
        base.cli.answer("status", json: base.statusJSON("running").replacingOccurrences(of: "\"pid\":null", with: "\"pid\":4242"))
        let store = base.makeStore()
        await store.start(polling: false)
        let bench = try #require(store.selected)
        // ten minutes of 30 second samples: idle, a build, idle again
        let key = ProcessTree.Key(pid: 4242, startTime: 0)
        var cpu: UInt64 = 0
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for i in 0...20 {
            let busy: UInt64 = (8...12).contains(i) ? 45 : (i == 13 ? 12 : 1)
            cpu += busy * 300_000_000
            let memory = UInt64(700 + (i >= 8 ? 260 : 0) + i * 3) << 20
            bench.resources.record(ProcessTree.Snapshot(takenAt: UInt64(i) * 30_000_000_000, cpu: [key: cpu], memory: [key: memory]),
                                   root: 4242, at: start.addingTimeInterval(Double(i) * 30))
        }
        try render(Form { ResourceSection(bench: bench) }.formStyle(.grouped).frame(width: 560), "bench-resources")
        try render(PopoverView(store: store, commands: AppCommands()), "popover-running-resources")
    }

    @Test func sitesWithBackups() async throws {
        base.cli.answer("list", json: try Fixture.string("list-two-benches"))
        base.cli.answer("status", json: try Fixture.string("status-v16-two-sites"))
        base.cli.answer("site backups", json: try Fixture.string("site-backups"))
        base.cli.answer("site drop", json: try Fixture.string("site-drop-plan"))
        let store = base.makeStore()
        await store.start(polling: false)
        let bench = try #require(store.benches.first { $0.path == "/Users/you/dev/v16-bench" })
        let workbench = Workbench(store: store)
        await workbench.loadBackups(bench)
        try render(BenchSites(store: store, workbench: workbench, bench: bench).frame(width: 600, height: 300), "bench-sites-backups")
        try render(SiteDropSheet(workbench: workbench, bench: bench, site: "v16two") {}, "site-drop-sheet")
    }

    @Test func popoverNeedsRepair() async throws {
        base.cli.answer("list", json: base.listJSON(installed: false))
        base.cli.answer("status", json: base.statusJSON("stopped", reason: "manual"))
        let store = base.makeStore()
        await store.start(polling: false)
        try render(PopoverView(store: store, commands: AppCommands()), "popover-needs-repair")
    }

    @Test func popoverCrashPaused() async throws {
        base.cli.answer("list", json: base.listJSON())
        base.cli.answer("status", json: base.statusJSON("paused", reason: "crash", exit: 1))
        let store = base.makeStore()
        await store.start(polling: false)
        try render(PopoverView(store: store, commands: AppCommands()), "popover-paused")
    }

    @Test func popoverTwoBenches() async throws {
        let v15 = "/Users/you/frappe-bench", v16 = "/Users/you/dev/v16-bench"
        base.cli.answer("list", json: try Fixture.string("list-two-benches"))
        base.cli.answer("status", bench: v15, json: #"{"schema_version":1,"bench":"\#(v15)","state":"running","stop_reason":null,"pid":4242,"started_at":"2026-09-26T01:00:00Z","last_exit_code":null,"web_url":"http://macdev:8000","web_ping_code":200}"#)
        base.cli.answer("status", bench: v16, json: try Fixture.string("status-v16-two-sites"))
        let store = base.makeStore()
        await store.start(polling: false)
        store.selectedPath = v16
        try render(PopoverView(store: store, commands: AppCommands()), "popover-two-benches")
    }

    @Test func popoverManySitesNeedsSetup() async throws {
        base.cli.answer("list", json: base.listJSON(installed: false))
        base.cli.answer("status", json: base.statusJSON("stopped", reason: "manual"))
        base.cli.answer("doctor", json: try Fixture.string("doctor"))
        let store = base.makeStore()
        await store.start(polling: false)
        let bench = try #require(store.selected)
        bench.summary.sites = (1...12).map {
            SiteInfo(name: "long-customer-site-\($0).localhost", isDefault: $0 == 1,
                     hostsEntry: $0 > 2, pingCode: nil)
        }
        await store.runDoctor(on: bench)
        try render(PopoverView(store: store, commands: AppCommands()), "popover-many-sites-setup")
        bench.doctorError = "The diagnostic command timed out."
        try render(PopoverView(store: store, commands: AppCommands()), "popover-stale-health")
    }

    @Test func logWindow() async throws {
        let bench = base.dir.url.appendingPathComponent("frappe-bench")
        try FileManager.default.createDirectory(at: bench.appendingPathComponent("logs"), withIntermediateDirectories: true)
        let log = """
        10:00:01 system      | redis_cache.1 started (pid=4101)
        10:00:01 redis_cache.1 | Ready to accept connections tcp
        10:00:02 web.1       | * Running on http://127.0.0.1:8000
        10:00:02 web.1       | \u{1B}[33mPress CTRL+C to quit\u{1B}[0m
        10:00:03 socketio.1  | Realtime service listening on: ws://0.0.0.0:9000
        10:00:05 web.1       | 127.0.0.1 - - "GET /api/method/ping HTTP/1.1" 200 -
        10:00:09 worker.1    | 10:00:09 default: frappe.utils.background_jobs.run_doc_method (job-1)
        10:00:12 web.1       | Traceback (most recent call last):
          File "apps/frappe/frappe/app.py", line 115, in application
            response = frappe.api.handle(request)
        frappe.exceptions.ValidationError: Customer Name is mandatory
        10:00:13 web.1       | 127.0.0.1 - - "POST /api/resource/Customer HTTP/1.1" 417 -
        10:00:15 worker.1    | 10:00:15 default: Job OK (job-1)

        """
        try Data(log.utf8).write(to: bench.appendingPathComponent("logs/bench.log"))
        let model = LogViewModel(benchName: "frappe-bench", benchPath: bench.path)
        model.start()
        model.query.search = "customer"
        // the tailer reads the file on its own queue: render when the last line is in
        let deadline = Date().addingTimeInterval(5)
        while !model.buffer.lines.contains(where: { $0.text.contains("Job OK") }), Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(model.buffer.lines.contains { $0.text.contains("Job OK") }, "the log was not read in 5 seconds")
        try render(LogView(model: model, openInTerminal: {}).frame(width: 860, height: 400), "log-window")
        model.stop()
    }

    // MARK: the BenchBar window

    func windowStore() async throws -> BenchStore {
        let v15 = "/Users/you/frappe-bench"
        base.cli.answer("list", json: try Fixture.string("list-two-benches"))
        base.cli.answer("status", bench: v15, json: #"{"schema_version":1,"bench":"\#(v15)","state":"running","stop_reason":null,"pid":4242,"started_at":"2026-09-26T01:00:00Z","last_exit_code":null,"web_url":"http://macdev:8000","web_ping_code":200,"scheduler":false}"#)
        base.cli.answer("status", bench: "/Users/you/dev/v16-bench", json: try Fixture.string("status-v16-two-sites"))
        base.cli.answer("app", json: try Fixture.string("app-list"))
        base.cli.answer("profile", json: try Fixture.string("profile-list"))
        base.cli.answer("doctor", json: try Fixture.string("doctor"))
        let store = base.makeStore()
        await store.start(polling: false)
        return store
    }

    func window(_ store: BenchStore, _ workbench: Workbench, _ router: WindowRouter,
                        about: AboutModel? = nil) -> some View {
        MainWindowView(store: store, router: router, workbench: workbench, about: about ?? AboutModel(store: store),
                       discovery: BenchDiscovery(store: store), wizard: wizardView(store, WizardRun(store: store)),
                       makeSettings: settingsPart(store))
            .frame(width: 900, height: 620)
    }

    /// General and Menu Bar as the app delegate makes them for the window.
    func settingsPart(_ store: BenchStore) -> (SettingsView.Part) -> SettingsView {
        { part in
            SettingsView(settings: base.settings, store: store, library: library(), launchAtLogin: LaunchAtLogin(),
                         notifier: Notifier(settings: base.settings), part: part, chooseCLI: {})
        }
    }

    func library() -> RunnerLibrary {
        RunnerLibrary(folder: base.dir.url.appendingPathComponent("Runners"))
    }

    func wizardView(_ store: BenchStore, _ run: WizardRun) -> WizardView {
        WizardView(run: run, settings: base.settings, library: library(), launchAtLogin: LaunchAtLogin(), notifier: Notifier(settings: base.settings))
    }

    @Test func windowBenchApps() async throws {
        let store = try await windowStore()
        let workbench = Workbench(store: store)
        let bench = try #require(store.benches.last)
        await workbench.loadApps(bench)
        let router = WindowRouter()
        router.show(bench: bench.path, tab: .apps)
        try render(window(store, workbench, router), "window-apps")
        router.benchTab = .sites
        try render(window(store, workbench, router), "window-sites")
        router.benchTab = .overview
        try render(window(store, workbench, router), "window-overview")
    }

    /// A wide window: the header and tabs keep to the Form's centered
    /// column. The narrowest: "Open in VS Code" moves into the "…" menu.
    @Test func windowWidths() async throws {
        let store = try await windowStore()
        let workbench = Workbench(store: store)
        let router = WindowRouter()
        router.show(bench: "/Users/you/frappe-bench", tab: .overview)
        func sized(_ width: CGFloat) -> some View {
            MainWindowView(store: store, router: router, workbench: workbench, about: AboutModel(store: store),
                           discovery: BenchDiscovery(store: store), wizard: wizardView(store, WizardRun(store: store)))
                .frame(width: width, height: 620)
        }
        try render(sized(1500), "window-overview-wide")
        try render(sized(770), "window-overview-narrowest")
    }

    @Test func windowProfiles() async throws {
        let store = try await windowStore()
        let workbench = Workbench(store: store)
        await workbench.loadProfiles()
        let router = WindowRouter()
        router.pane = .profiles
        try render(window(store, workbench, router), "window-profiles")
    }

    @Test func profileSharing() async throws {
        let store = try await windowStore()
        base.cli.answer("profile list", json: try Fixture.string("profile-list-sharing"))
        base.cli.answer("profile export", json: try Fixture.string("profile-export-plan"))
        base.cli.answer("profile import", json: try Fixture.string("profile-import-plan"))
        base.cli.answer("profile update", json: try Fixture.string("profile-update-plan"))
        base.cli.answer("profile check", json: try Fixture.string("profile-check"))
        let workbench = Workbench(store: store)
        await workbench.loadProfiles()
        let router = WindowRouter()
        router.pane = .profiles
        try render(window(store, workbench, router), "window-profiles-sharing")

        let export = ProfileExportRun(name: "acme", workbench: workbench)
        await export.load()
        export.setKeep("acme_core", false)
        try render(ExportProfileSheet(run: export) {}, "profile-export-blocked")
        export.setKeep("acme_core", true)
        export.setKeep("my_tools", false)
        try render(ExportProfileSheet(run: export) {}, "profile-export")
        base.cli.answer("profile export", json: try Fixture.string("profile-export"))
        await export.export(to: "/Users/you/Desktop/acme.toml")
        try render(ExportProfileSheet(run: export) {}, "profile-export-done")

        let importing = ProfileImportRun(source: "https://raw.githubusercontent.com/acme/profiles/main/acme.toml", workbench: workbench)
        await importing.review()
        try render(ImportProfileSheet(run: importing) {}, "profile-import")

        let update = ProfileUpdateRun(name: "acme-erp", workbench: workbench)
        await update.load()
        try render(UpdateProfileSheet(run: update) {}, "profile-update")

        let check = ProfileCheckRun(name: "acme", workbench: workbench)
        await check.load()
        try render(CheckAccessSheet(run: check) {}, "profile-check")

        try render(SubscribeProfilesSheet(run: ProfileSubscribeRun(repo: "git@github.com:acme/benchbar-profiles.git", workbench: workbench)) {},
                   "profile-subscribe")
    }

    @Test func profileEditing() async throws {
        let store = try await windowStore()
        base.cli.answer("profile list", json: try Fixture.string("profile-list-editing"))
        base.cli.answer("profile show", json: try Fixture.string("profile-show-edit"))
        base.cli.answer("profile edit", json: try Fixture.string("profile-edit-plan-unchanged"))
        base.cli.answer("profile refresh", json: try Fixture.string("profile-refresh-plan"))
        let workbench = Workbench(store: store)
        await workbench.loadProfiles()

        let edit = ProfileEditRun(profile: try #require(workbench.profiles.first { $0.name == "acme" }), workbench: workbench)
        await edit.load()
        edit.draft.values.site = "acme.localhost"
        edit.draft.values.node = "26"
        edit.draft.apps[1].branch = "develop"
        edit.draft.apps[2].dropped = true
        edit.addApp()
        try render(EditProfileSheet(run: edit) {}, "profile-edit")
        base.cli.answer("profile edit", json: try Fixture.string("profile-edit-plan"))
        await edit.review()
        try render(EditProfileSheet(run: edit) {}, "profile-edit-plan")

        let refresh = ProfileRefreshRun(workbench: workbench)
        await refresh.load()
        try render(RefreshProfilesSheet(run: refresh) {}, "profile-refresh")
    }

    @Test func repairSheetWhileRunning() async throws {
        let store = try await windowStore()
        let bench = try #require(store.benches.last)
        base.cli.answer("repair", json: #"{"event":"plan","actions":[{"id":"node_requirements","label":"bench setup requirements --node","fixes":["socket.io module"],"sudo":false},{"id":"build","label":"bench build","fixes":["Built assets"],"sudo":false},{"id":"hosts_entry","label":"add v16two to /etc/hosts (sudo)","fixes":["/etc/hosts entry"],"sudo":true}],"log":null}"#)
        let run = RepairRun(bench: bench, store: store)
        await run.loadPlan()
        try render(RepairSheet(run: run, close: {}), "repair-plan")
        run.apply(.step(action: "node_requirements", status: "done", message: "bench setup requirements --node"))
        run.apply(.step(action: "build", status: "failed", message: "[FAIL] bench build failed (exit 1): see the log"))
        run.apply(.step(action: "hosts_entry", status: "skipped", message: "[WARN] skipped without sudo; run: printf '127.0.0.1 v16two' | sudo tee -a /etc/hosts"))
        run.apply(.done(exitCode: 1, log: "/Users/you/.local/share/benchbar/.benchbar/logs/20260926-101500.log"))
        try render(RepairSheet(run: run, close: {}), "repair-finished")
    }

    @Test func windowAbout() async throws {
        let store = try await windowStore()
        base.cli.answer("--version", json: "benchbar 0.5.5\nBenchBar app 0.5.5 (/Applications/BenchBar.app)\n")
        let release = try Fixture.data("github-release-latest")
        let about = AboutModel(store: store, updates: UpdateChecker(currentVersion: "0.5.5") { _ throws(UpdateCheckError) in release })
        // a fixed version, not the build's: the reference images must not change at a version bump
        about.appVersion = "0.8.3"
        await about.loadCLIVersion()
        await about.updates.check()
        try render(AboutPane(store: store, model: about, router: WindowRouter())
            .frame(width: 560, height: 640), "window-about")
    }

    @Test func bugReportSheet() async throws {
        let store = try await windowStore()
        base.cli.answer("--version", json: "benchbar 0.5.5\n")
        base.cli.answer("report", json: try Fixture.string("report"))
        let report = BugReport(store: store)
        report.reveal = { _ in }
        report.openURL = { _ in }
        try render(BugReportSheet(report: report, close: {}), "bug-report-ready")
        await report.create()
        try render(BugReportSheet(report: report, close: {}), "bug-report-done")
    }

    @Test func popoverNoBench() async throws {
        base.cli.answer("list", json: try Fixture.string("list-empty"))
        let store = base.makeStore()
        await store.start(polling: false)
        try render(PopoverView(store: store, commands: AppCommands()), "popover-no-bench")
    }

    @Test func popoverCLIMissing() async throws {
        base.settings.cliPath = ""
        // the places it looked in name the home folder: a fixed one, not this test's temporary folder
        let runner = base.cli.runner()
        let store = BenchStore(
            settings: base.settings,
            locator: CLILocator(home: URL(fileURLWithPath: "/Users/you"), isExecutable: { _ in false }),
            makeClient: { CLIClient(executable: $0, runner: runner) },
            pinger: { _, _ in 200 })
        await store.start(polling: false)
        try render(PopoverView(store: store, commands: AppCommands()), "popover-cli-missing")
    }

    @Test func setupIncludesServicePreview() async throws {
        let tests = try PortSetupTests(benchPath: snapshotBenchPath)
        let (_, run) = try await tests.setup()
        await run.loadPlan()
        try render(PortSetupSheet(run: run, close: {}), "port-setup-preview")
    }

    @Test func portSettingsOnAHealthyBench() async throws {
        let tests = try PortSetupTests(benchPath: snapshotBenchPath)
        let (store, _) = try await tests.setup()
        tests.base.cli.answer("ports plan", json: tests.settledPlanJSON())
        let run = PortSetupRun(summaries: [try #require(store.selected).summary], store: store, opensSettings: true)
        await run.loadPlan()
        try render(PortSetupSheet(run: run, close: {}), "port-settings-healthy")
    }

    @Test func settingsWindow() async throws {
        base.cli.answer("list", json: base.listJSON())
        // a 0.4 CLI reports the scheduler, so the switch is live in the screenshot
        base.cli.answer("status", json: base.statusJSON("running").replacingOccurrences(of: "\"web_ping_code\":null}", with: "\"web_ping_code\":null,\"scheduler\":false}"))
        // a path that reads well in the README screenshot
        let cliPath = "/Users/you/.local/bin/benchbar"
        base.settings.cliPath = cliPath
        let runner = base.cli.runner()
        let store = BenchStore(
            settings: base.settings,
            locator: CLILocator(home: base.dir.url, isExecutable: { $0 == cliPath }),
            makeClient: { CLIClient(executable: $0, runner: runner) },
            pinger: { _, _ in 200 })
        await store.start(polling: false)
        let router = WindowRouter()
        let workbench = Workbench(store: store)
        router.pane = .general
        try render(window(store, workbench, router), "settings-general")
        router.pane = .menuBar
        try render(window(store, workbench, router), "settings-menubar")
    }

    // MARK: screens added in the 0.7 window pass, so every sheet renders

    @Test func benchSheets() async throws {
        let store = try await windowStore()
        let workbench = Workbench(store: store)
        let bench = try #require(store.benches.last)
        let sites = bench.siteRows.map(\.name)
        try render(AddSiteSheet(workbench: workbench, bench: bench) {}, "add-site-sheet")
        try render(AddAppSheet(workbench: workbench, bench: bench, sites: sites) {}, "add-app-sheet")
        // the plan states: the CLI's dry run (fixtures from its real output), then the stale token
        func appStart(_ fixture: String, _ stage: (AppAddPlan) -> PlanReviewFlow<AppAddPlan>.Stage) throws -> AddAppSheet.Start {
            let plan = try BenchJSON.decode(AppAddPlan.self, from: Fixture.data(fixture))
            return .init(entries: [AppAddEntry(source: plan.repo, site: plan.sites.first?.name ?? "")], flow: .init(stage: stage(plan)))
        }
        try render(AddAppSheet(workbench: workbench, bench: bench, sites: sites, start: appStart("app-add-plan-required") { .reviewing($0) }) {},
                   "add-app-plan")
        try render(AddAppSheet(workbench: workbench, bench: bench, sites: sites, start: appStart("app-add-plan") { .reviewing($0) }) {},
                   "add-app-plan-simple")
        try render(AddAppSheet(workbench: workbench, bench: bench, sites: sites, start: appStart("app-add-plan-errors") { .reviewing($0) }) {},
                   "add-app-plan-errors")
        try render(AddAppSheet(workbench: workbench, bench: bench, sites: sites,
                               start: appStart("app-add-plan") { _ in .stale("The app add plan changed since it was shown.") }) {},
                   "add-app-plan-stale")
        func siteStart(_ fixture: String, _ stage: (SiteAddPlan) -> PlanReviewFlow<SiteAddPlan>.Stage) throws -> AddSiteSheet.Start {
            let plan = try BenchJSON.decode(SiteAddPlan.self, from: Fixture.data(fixture))
            return .init(name: plan.site, password: "pw", flow: .init(stage: stage(plan)))
        }
        try render(AddSiteSheet(workbench: workbench, bench: bench, start: siteStart("site-add-plan") { .reviewing($0) }) {}, "add-site-plan")
        try render(AddSiteSheet(workbench: workbench, bench: bench, start: siteStart("site-add-plan-exists") { .reviewing($0) }) {},
                   "add-site-plan-nothing")
        try render(AddSiteSheet(workbench: workbench, bench: bench,
                                start: siteStart("site-add-plan") { _ in .stale("The site add plan changed since it was shown.") }) {},
                   "add-site-plan-stale")
        base.cli.answer("app update", json: try Fixture.string("app-update-plan"))
        await workbench.loadApps(bench)
        let app = try #require(workbench.apps[bench.path]?.apps.first { $0.name != "frappe" } ?? workbench.apps[bench.path]?.apps.first)
        try render(UpdateAppSheet(workbench: workbench, bench: bench, app: app.name) {}, "update-app-sheet")
        try render(CreateProfileSheet(benches: store.benches) { _, _ in } cancel: {}, "profile-create")
    }

    /// Restore, pull and the unfinished operations (0.9 parity part 1): the plans are the CLI's own output.
    @Test func restorePullAndPendingSheets() async throws {
        let store = try await windowStore()
        base.cli.answer("site backups", json: try Fixture.string("site-backups"))
        let workbench = Workbench(store: store)
        let bench = try #require(store.benches.last)
        await workbench.loadBackups(bench)
        // the fixtures were recorded at another time: the backup is as old as the one on the Sites tab
        func restorePlan(_ name: String) throws -> SiteRestorePlan {
            var plan = try BenchJSON.decode(SiteRestorePlan.self, from: Fixture.data(name))
            plan.source.set?.time = ISO8601DateFormatter().date(from: "2026-09-29T04:45:00Z")
            return plan
        }
        func restoreStart(_ name: String, asNew: Bool = false, stale: Bool = false) throws -> SiteRestoreSheet.Start {
            let plan = try restorePlan(name)
            return .init(stamp: "20260929_101500", asNew: asNew, copyName: asNew ? plan.site : "", typed: asNew ? "" : "v16two",
                         flow: .init(stage: stale ? .stale("The site restore plan changed since it was shown.") : .reviewing(plan)))
        }
        try render(SiteRestoreSheet(workbench: workbench, bench: bench, site: "v16two") {}, "site-restore-sheet")
        try render(SiteRestoreSheet(workbench: workbench, bench: bench, site: "acme.localhost", start: restoreStart("site-restore-plan")) {}, "site-restore-plan")
        try render(SiteRestoreSheet(workbench: workbench, bench: bench, site: "acme.localhost", start: restoreStart("site-restore-plan-new", asNew: true)) {},
                   "site-restore-plan-copy")
        try render(SiteRestoreSheet(workbench: workbench, bench: bench, site: "acme.localhost", start: restoreStart("site-restore-plan-errors")) {},
                   "site-restore-plan-errors")
        try render(SiteRestoreSheet(workbench: workbench, bench: bench, site: "acme.localhost", start: restoreStart("site-restore-plan", stale: true)) {},
                   "site-restore-plan-stale")

        func pullStart(_ name: String) throws -> PullSheet.Start {
            let plan = try #require(PullStream.plan(in: try Fixture.lines(name)))
            return .init(target: plan.source, name: plan.site, flow: .init(stage: .reviewing(plan)))
        }
        try render(PullSheet(workbench: workbench, bench: bench) {}, "pull-sheet")
        try render(PullSheet(workbench: workbench, bench: bench, start: .init(target: "prod:erp.example.com", name: "erp.example.com.local", keepSecrets: true)) {},
                   "pull-sheet-keep-secrets")
        try render(PullSheet(workbench: workbench, bench: bench, start: try pullStart("pull-plan")) {}, "pull-plan")
        try render(PullSheet(workbench: workbench, bench: bench, start: try pullStart("pull-plan-keep-secrets")) {}, "pull-plan-keep-secrets")

        let status = try BenchJSON.decode(BenchStatus.self, from: Fixture.data("status-pending"))
        var operations = status.pendingOperations ?? []
        operations.append(PendingOperation(op: "app_add", app: "acme_leaf", branch: "main", from: nil, to: "0301d720e23521bb5d8b8ab6bb8d8969de188db2",
                                           steps: [.init(kind: "build", target: "acme_leaf", name: "Build"), .init(kind: "restart", target: "", name: "Restart")],
                                           failedStep: "requirements_python", reason: "pip install failed with exit code 1", updatedAt: nil))
        try render(Form { PendingOperationsSection(operations: operations, busy: false, resume: { _ in }, discard: { _ in }) }
                       .formStyle(.grouped).frame(width: 640), "pending-operations")
        base.cli.answer("app update", json: try Fixture.string("app-update-plan-pending"))
        try render(UpdateAppSheet(workbench: workbench, bench: bench, app: "acme_crm") {}, "update-app-pending-sheet")
    }

    /// Mac app parity, part 2 (0.9): several apps in one plan, Acknowledge and Undo, the service plan, and the
    /// Overview rows a CLI that lists `autostart` and `service` gets. The documents are the CLI's own output.
    @Test func parityPartTwo() async throws {
        let store = try await windowStore()
        let workbench = Workbench(store: store)
        let bench = try #require(store.benches.last)
        let sites = bench.siteRows.map(\.name)

        let many = try BenchJSON.decode(AppAddPlan.self, from: Fixture.data("app-add-plan-many"))
        let entries = [AppAddEntry(source: "acme_i1", commit: String((many.apps?.first?.commit ?? "").prefix(9)), site: "v16two"),
                       AppAddEntry(source: "https://github.com/acme/acme_i2", branch: "develop")]
        try render(AddAppSheet(workbench: workbench, bench: bench, sites: sites, start: .init(entries: entries)) {}, "add-app-several-form")
        try render(AddAppSheet(workbench: workbench, bench: bench, sites: sites, start: .init(entries: entries, flow: .init(stage: .reviewing(many)))) {},
                   "add-app-plan-several")

        let service = try ServiceInstallPlan.parse(stream: try Fixture.lines("service-plan"))
        func serviceStart(_ stage: PlanReviewFlow<ServiceInstallPlan>.Stage) -> ServiceSheet.Start { .init(flow: .init(stage: stage)) }
        try render(ServiceSheet(workbench: workbench, bench: bench, start: serviceStart(.reviewing(service))) {}, "service-plan")
        var settled = service
        settled.steps = settled.steps.map { var step = $0; step.willRun = false; return step }
        try render(ServiceSheet(workbench: workbench, bench: bench, start: serviceStart(.reviewing(settled))) {}, "service-plan-nothing")
        try render(ServiceSheet(workbench: workbench, bench: bench, start: serviceStart(.stale("The service plan changed since it was shown."))) {},
                   "service-plan-stale")

        let warn = try #require(BenchJSON.decode(DoctorReport.self, from: Fixture.data("doctor-warn")).checks.first { $0.level == .warn })
        let acked = try #require(BenchJSON.decode(DoctorReport.self, from: Fixture.data("doctor-acked")).acknowledged.first)
        try render(Form { CheckRow(check: warn, acknowledge: { _ in }); CheckRow(check: acked, acknowledge: { _ in }) }
                       .formStyle(.grouped).frame(width: 640), "health-acknowledge")

        base.cli.answer("commands", json: try Fixture.string("commands"))
        base.cli.answer("autostart", .ok(try Fixture.text("autostart-on", ext: "txt")))
        store.setWindow(WindowSight(isOpen: true, isVisible: true))
        await workbench.loadCommands()
        await workbench.showAutostart(bench)
        try render(BenchOverview(store: store, workbench: workbench, bench: bench, router: WindowRouter()).frame(width: 704, height: 800),
                   "overview-background-jobs")
    }

    @Test func windowHealthAndDiscovery() async throws {
        let store = try await windowStore()
        let workbench = Workbench(store: store)
        let bench = try #require(store.benches.last)
        await store.runDoctor(on: bench)
        let router = WindowRouter()
        router.show(bench: bench.path, tab: .health)
        try render(window(store, workbench, router), "window-health")
        router.pane = .discovery
        try render(window(store, workbench, router), "window-discovery")
    }

    @Test func siteDropOutcomes() async throws {
        base.cli.answer("list", json: try Fixture.string("list-two-benches"))
        base.cli.answer("status", json: try Fixture.string("status-v16-two-sites"))
        base.cli.answer("site drop", json: try Fixture.string("site-drop-plan"))
        let store = base.makeStore()
        await store.start(polling: false)
        let bench = try #require(store.benches.first { $0.path == "/Users/you/dev/v16-bench" })
        let workbench = Workbench(store: store)
        // the default site: the sheet asks for the new default first
        let defaultSite = try #require(bench.siteRows.first(where: \.isDefault)?.name)
        try render(SiteDropSheet(workbench: workbench, bench: bench, site: defaultSite) {}, "site-drop-default")
    }

    @Test func repairStates() async throws {
        let store = try await windowStore()
        let bench = try #require(store.benches.last)
        base.cli.answer("repair", json: #"{"event":"plan","actions":[],"log":null}"#)
        let nothing = RepairRun(bench: bench, store: store)
        await nothing.loadPlan()
        try render(RepairSheet(run: nothing, close: {}), "repair-nothing")
        base.cli.answer("repair", CommandOutput(exitCode: 1, stdout: "", stderr: "[FAIL] benchbar repair needs a bench"))
        let failed = RepairRun(bench: bench, store: store)
        await failed.loadPlan()
        try render(RepairSheet(run: failed, close: {}), "repair-failed")
    }

    @Test func updateBanner() async throws {
        let defaults = try #require(UserDefaults(suiteName: "benchbar-snapshots-\(UUID().uuidString)"))
        let offer = UpdateOffer(settings: base.settings, currentVersion: "0.7.1", defaults: defaults, sparkle: false)
        offer.record(.available(version: "0.7.2", page: try #require(URL(string: "https://github.com/askysh/benchbar/releases/tag/v0.7.2"))))
        try render(UpdateBanner(offer: offer).frame(width: 640).padding(), "update-banner")
    }

    func render(_ view: some View, _ name: String) throws {
        var rendered: [(look: String, size: CGSize)] = []
        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let look = try #require(NSAppearance(named: appearance))
            // an offscreen window is never key: say so to SwiftUI, and
            // draw what the system draws only in a key window (below)
            let hosting = NSHostingView(rootView: view.padding(0)
                .environment(\.drawsGlass, false).environment(\.rendersOffscreen, true).environment(\.controlActiveState, .key)
                .environment(\.pinnedNow, snapshotNow)
                .environment(\.colorScheme, appearance == .darkAqua ? .dark : .light))
            hosting.appearance = look
            let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = look
            window.contentView = hosting
            // a sheet sizes its scrolling content after the first layout
            // (SheetScaffold measures it), so lay out and let the update land
            // until two passes agree on the size, then render
            let settled = SnapshotCompare.settle(measure: {
                hosting.layoutSubtreeIfNeeded()
                return hosting.fittingSize
            }, wait: { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) })
            guard case .size(let size) = settled else {
                if case .unsettled(let why) = settled { Issue.record("\(name)-\(suffix): \(why)") }
                continue
            }
            rendered.append((look: suffix, size: size))
            if name.hasPrefix("popover-") {
                #expect(size.height <= 690, "Popover height must remain bounded with diagnostics and many sites")
                #expect(size.width <= 400)
            }
            window.setContentSize(size)
            hosting.frame = CGRect(origin: .zero, size: size)
            hosting.layoutSubtreeIfNeeded()
            // the emphasis reaches the row's SwiftUI content on a later turn of
            // the run loop: wait for it, or the text of a selected row draws
            // dark on some runs
            emphasizeSelectedRows(in: hosting)
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            emphasizeSelectedRows(in: hosting)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            hosting.layoutSubtreeIfNeeded()
            let rep = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            look.performAsCurrentDrawingAppearance {
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
            }
            let background = NSImage(size: size)
            background.lockFocus()
            (appearance == .aqua ? NSColor(white: 0.96, alpha: 1) : NSColor(white: 0.16, alpha: 1)).setFill()
            CGRect(origin: .zero, size: size).fill()
            rep.draw(in: CGRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            background.unlockFocus()
            let tiff = try #require(background.tiffRepresentation)
            let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            try png.write(to: out.appendingPathComponent("\(name)-\(suffix).png"))
            try SnapshotCompare.verify(png, points: size, name: "\(name)-\(suffix)")
        }
        if let why = SnapshotCompare.sizeMismatch(of: name, rendered) { Issue.record("\(why)") }
    }

    /// A selected sidebar row draws as a solid black bar in a window that is
    /// on no screen (the system paints the selection only in a key window).
    /// Marking the row emphasized draws it with the accent colour, as the
    /// key window does (issue #43).
    func emphasizeSelectedRows(in view: NSView) {
        func mark(_ view: NSView) {
            if let row = view as? NSTableRowView { row.isEmphasized = true }
            view.subviews.forEach(mark)
        }
        mark(view)
        view.layoutSubtreeIfNeeded()
    }
}
