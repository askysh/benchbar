import Foundation
import Observation

/// The state behind each profile sharing sheet. Profiles live in
/// ~/.config/benchbar, not in a bench, so these runs call the CLI directly
/// instead of taking a bench's change slot; nothing here installs an app
/// or touches a bench.
nonisolated enum ProfileRunPhase: Equatable, Sendable {
    case idle, loading, ready, running, done, failed(String)

    var isBusy: Bool { self == .loading || self == .running }

    /// The scaffold's phase, in the sheet's own words. `idle` is what the
    /// sheet shows before its run starts: the form, or the plan being read.
    /// Done without a result shows the content as it is.
    func sheetPhase(idle: SheetPhase = .ready, loading: String, running: String,
                    done: SheetResult?, failedTitle: String? = nil) -> SheetPhase {
        switch self {
        case .idle: return idle
        case .loading: return .loading(loading)
        case .ready: return .ready
        case .running: return .running(running)
        case .done: return done.map { SheetPhase.done($0) } ?? .ready
        case .failed(let message): return .failed(message, title: failedTitle)
        }
    }
}

private let noCLI = String(localized: "The benchbar command line tool is not available.")

/// Export: the plan first, the user's choices, then the file.
@Observable
final class ProfileExportRun {
    let name: String
    let workbench: Workbench
    private(set) var phase: ProfileRunPhase = .idle
    private(set) var plan: ProfileExportPlan?
    private(set) var result: ProfileExportResult?
    var choices = ProfileExportChoices()

    func branch(_ app: ProfileExportPlan.App) -> String { choices.branches[app.name] ?? app.exportedBranch }
    func setBranch(_ app: String, _ branch: String) { choices.branches[app] = branch }
    func setKeep(_ app: String, _ keep: Bool) { choices.keep[app] = keep }

    init(name: String, workbench: Workbench) {
        self.name = name
        self.workbench = workbench
    }

    var problem: String? { plan.flatMap { choices.problem(in: $0) } }
    var canExport: Bool { phase == .ready && plan != nil && problem == nil }

    func load() async {
        guard let client = workbench.store.cliClient else { phase = .failed(noCLI); return }
        phase = .loading
        do {
            let loaded = try await client.profileExportPlan(name)
            plan = loaded
            choices = ProfileExportChoices(plan: loaded)
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func export(to file: String) async {
        guard canExport, let plan, let client = workbench.store.cliClient else { return }
        phase = .running
        do {
            result = try await client.exportProfile(name, to: file, choices: choices.arguments(for: plan) + CLIClient.expectArguments(plan.digest))
            phase = .done
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

/// Import: review (fetch, parse, check), then Add Profile.
@Observable
final class ProfileImportRun {
    let workbench: Workbench
    var source: String
    var saveAs = ""
    private(set) var phase: ProfileRunPhase = .idle
    private(set) var plan: ProfileImportPlan?
    private(set) var result: ProfileImportResult?

    init(source: String = "", workbench: Workbench) {
        self.source = source
        self.workbench = workbench
    }

    var trimmedSource: String { source.trimmingCharacters(in: .whitespacesAndNewlines) }
    var asName: String? {
        let name = saveAs.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }
    var sourceValid: Bool { ProfileSourceRule.isImportSource(trimmedSource) }
    var nameValid: Bool { asName.map(ProfileName.isValid) ?? true }
    var canReview: Bool { sourceValid && nameValid && !phase.isBusy }
    /// Only the plan that matches what the fields say now can be added.
    var canAdd: Bool { phase == .ready && plan != nil && reviewed == Reviewed(source: trimmedSource, name: asName) }

    private struct Reviewed: Equatable { var source: String; var name: String? }
    private var reviewed: Reviewed?

    func review() async {
        guard canReview else { return }
        guard let client = workbench.store.cliClient else { phase = .failed(noCLI); return }
        let wanted = Reviewed(source: trimmedSource, name: asName)
        phase = .loading
        plan = nil
        do {
            plan = try await client.profileImportPlan(wanted.source, as: wanted.name)
            reviewed = wanted
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func add() async {
        guard canAdd, let reviewed, let client = workbench.store.cliClient else { return }
        phase = .running
        do {
            result = try await client.importProfile(reviewed.source, as: reviewed.name, expect: plan?.digest)
            phase = .done
        } catch {
            phase = .failed(error.localizedDescription)
        }
        await workbench.loadProfiles()
    }
}

/// Subscribe: one git URL, cloned on the user's click.
@Observable
final class ProfileSubscribeRun {
    let workbench: Workbench
    var repo: String
    private(set) var phase: ProfileRunPhase = .idle
    private(set) var result: ProfileSubscribeResult?

    init(repo: String = "", workbench: Workbench) {
        self.repo = repo
        self.workbench = workbench
    }

    var trimmedRepo: String { repo.trimmingCharacters(in: .whitespacesAndNewlines) }
    var canSubscribe: Bool { ProfileSourceRule.isGitURL(trimmedRepo) && !phase.isBusy && phase != .done }

    func subscribe() async {
        guard canSubscribe else { return }
        guard let client = workbench.store.cliClient else { phase = .failed(noCLI); return }
        phase = .running
        do {
            result = try await client.subscribeProfiles(trimmedRepo)
            phase = .done
        } catch {
            phase = .failed(error.localizedDescription)
        }
        await workbench.loadProfiles()
    }
}

/// Update: the plan with its diff, then apply. Never automatic.
@Observable
final class ProfileUpdateRun {
    let name: String
    let workbench: Workbench
    private(set) var phase: ProfileRunPhase = .idle
    private(set) var plan: ProfileUpdatePlan?

    init(name: String, workbench: Workbench) {
        self.name = name
        self.workbench = workbench
    }

    var canApply: Bool { phase == .ready && plan?.hasChanges == true }

    func load() async {
        guard let client = workbench.store.cliClient else { phase = .failed(noCLI); return }
        phase = .loading
        do {
            plan = try await client.profileUpdatePlan(name)
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func apply() async {
        guard canApply, let client = workbench.store.cliClient else { return }
        phase = .running
        do {
            plan = try await client.updateProfile(name, expect: plan?.digest)
            phase = .done
        } catch {
            phase = .failed(error.localizedDescription)
        }
        await workbench.loadProfiles()
    }
}

/// Check Access: can this Mac reach every repository of the profile?
@Observable
final class ProfileCheckRun {
    let name: String
    let workbench: Workbench
    private(set) var phase: ProfileRunPhase = .idle
    private(set) var check: ProfileCheck?

    init(name: String, workbench: Workbench) {
        self.name = name
        self.workbench = workbench
    }

    func load() async {
        guard let client = workbench.store.cliClient else { phase = .failed(noCLI); return }
        phase = .loading
        do {
            check = try await client.checkProfile(name)
            phase = .done
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

/// Edit… and Customize…: the form, the CLI's plan, then Save, which applies exactly that plan.
@Observable
final class ProfileEditRun {
    let profile: ProfileInfo
    let workbench: Workbench
    private(set) var phase: ProfileRunPhase = .idle
    /// The profile was read, so the form is there to fill in.
    private(set) var loaded = false
    private(set) var plan: ProfileEditPlan?
    var draft = ProfileEditDraft()
    private var defaults: ProfileDefaults?
    private var reviewed: ProfileEditRequest?

    init(profile: ProfileInfo, workbench: Workbench) {
        self.profile = profile
        self.workbench = workbench
    }

    /// Customize…: the changes go into a new profile.
    var creates: Bool { !profile.editsInPlace }
    private var takenNames: [String] { workbench.profiles.map(\.name) }

    /// The built in profiles, and the base on file when the list does not have it.
    var bases: [String] {
        let builtIn = workbench.profiles.filter { $0.origin == .builtin }.map(\.name)
        let base = draft.original.base
        return base.isEmpty || builtIn.contains(base) ? builtIn : [base] + builtIn
    }

    /// What the chosen base gives: the CLI's answer for the base on file, the list's row for another one.
    var inherited: ProfileDefaults {
        if let defaults, draft.values.base == draft.original.base { return defaults }
        let row = baseRow
        return ProfileDefaults(node: row?.node, python: row?.python)
    }

    var inheritedBranch: String? { baseRow?.frappeBranch }
    private var baseRow: ProfileInfo? { workbench.profiles.first { $0.origin == .builtin && $0.name == draft.values.base } }

    var problem: String? { loaded ? draft.problem(taken: takenNames) : nil }
    var canReview: Bool { loaded && plan == nil && !phase.isBusy && phase != .done && problem == nil && (creates || !draft.changes.isEmpty) }
    /// Without a digest the CLI could write something else than the plan showed, so there is no Save.
    var canSave: Bool {
        guard phase == .ready, let plan, reviewed != nil else { return false }
        return !plan.unchanged && !CLIClient.expectArguments(plan.digest).isEmpty
    }

    func load() async {
        guard let client = workbench.store.cliClient else { phase = .failed(noCLI); return }
        phase = .loading
        do {
            let detail = try await client.profileDetail(profile.name)
            var values = detail.values
            // a copy of a built in profile is based on it
            if profile.origin == .builtin && values.base.isEmpty { values.base = profile.name }
            let newName = creates ? ProfileEditDraft.suggestedName(for: profile.name, taken: takenNames) : ""
            let apps = try await readApps(of: detail, copy: creates ? newName : nil, client: client)
            defaults = detail.defaults
            draft = ProfileEditDraft(creates: creates, newName: newName, values: values, apps: apps)
            loaded = true
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// The profile's apps: from `profile show`, or from the plan of an edit that changes nothing.
    private func readApps(of detail: ProfileDetail, copy: String?, client: CLIClient) async throws(CLIError) -> [ProfileDetail.App] {
        if let apps = detail.apps { return apps }
        if profile.origin == .builtin { return [] }
        let plan = try await client.profileEditPlan(ProfileEditRequest(name: profile.name, newName: copy))
        return plan.apps.map { ProfileDetail.App(name: $0.name, repo: $0.repo ?? "", branch: $0.branch ?? "") }
    }

    func addApp() { draft.apps.append(ProfileAppEdit()) }
    func removeApp(_ app: ProfileAppEdit) { draft.apps.removeAll { $0.id == app.id } }

    func review() async {
        guard canReview else { return }
        guard let client = workbench.store.cliClient else { phase = .failed(noCLI); return }
        let request = draft.request(for: profile.name)
        phase = .loading
        do {
            plan = try await client.profileEditPlan(request)
            reviewed = request
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Back to the form; the next Review reads a new plan.
    func edit() {
        guard !phase.isBusy, phase != .done else { return }
        plan = nil
        reviewed = nil
        phase = .ready
    }

    func save() async {
        guard canSave, let reviewed, let digest = plan?.digest, let client = workbench.store.cliClient else { return }
        phase = .running
        do {
            let result = try await client.editProfile(reviewed, expect: digest)
            if result.applied == false {
                fail(String(localized: "The command line tool did not apply the changes."))
            } else {
                phase = .done
            }
        } catch {
            fail(error.localizedDescription)
        }
        await workbench.loadProfiles()
    }

    /// A save that did not work needs a new plan: back to the form, with the reason on top.
    private func fail(_ message: String) {
        plan = nil
        reviewed = nil
        phase = .failed(message)
    }
}

/// Check for Profile Updates: the published built in profiles against the ones in use, then apply. Never automatic.
@Observable
final class ProfileRefreshRun {
    let workbench: Workbench
    private(set) var phase: ProfileRunPhase = .idle
    private(set) var answer: ProfileRefresh?

    init(workbench: Workbench) {
        self.workbench = workbench
    }

    var canApply: Bool { phase == .ready && answer?.status == .available }

    func load() async { await ask(apply: false) }

    func apply() async {
        guard canApply else { return }
        await ask(apply: true)
        await workbench.loadProfiles()
    }

    private func ask(apply: Bool) async {
        guard let client = workbench.store.cliClient else { phase = .failed(noCLI); return }
        phase = apply ? .running : .loading
        do {
            let answer = try await client.refreshProfiles(apply: apply)
            self.answer = answer
            phase = Self.phase(for: answer, applied: apply)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    static func phase(for answer: ProfileRefresh, applied: Bool) -> ProfileRunPhase {
        switch answer.status {
        case .current, .updated: return .done
        case .available where !applied: return .ready
        case .offline: return .failed(answer.error ?? String(localized: "BenchBar could not download the profiles. The ones you have stay in use."))
        case .invalid: return .failed(answer.error ?? String(localized: "The downloaded profiles did not pass BenchBar's checks. The ones you have stay in use."))
        case .available: return .failed(answer.error ?? String(localized: "The command line tool did not apply the changes."))
        case .unknown: return .failed(answer.error ?? String(localized: "This BenchBar does not know the command line tool's answer. Update BenchBar."))
        }
    }
}

extension Workbench {
    /// `profile edit` and `profile refresh` came with 0.9.1: an older CLI does not list them, so nothing offers them.
    var offersProfileEdit: Bool { commandState.catalog?.has("profile edit") == true }
    var offersProfileRefresh: Bool { commandState.catalog?.has("profile refresh") == true }

    /// Remove, after the user confirmed: the outcome goes to the pane's banner.
    func removeProfile(_ name: String) async {
        guard let client = store.cliClient else {
            result = ChangeResult(title: String(localized: "Remove \(name)"), error: noCLI, scope: Self.profilesScope)
            return
        }
        do {
            let removed = try await client.removeProfile(name)
            result = ChangeResult(title: String(localized: "Remove \(name), moved to \(removed.movedTo)"), error: nil, scope: Self.profilesScope)
        } catch {
            result = ChangeResult(title: String(localized: "Remove \(name)"), error: error.localizedDescription, scope: Self.profilesScope)
        }
        await loadProfiles()
    }
}
