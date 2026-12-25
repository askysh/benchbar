import SwiftUI

// Edit…, Customize… and Check for Profile Updates. As in the sharing sheets,
// the CLI's plan comes before anything is written, and no bench is touched.

/// The form, the review of the CLI's plan, then Save.
struct EditProfileSheet: View {
    @Bindable var run: ProfileEditRun
    let close: () -> Void

    var body: some View {
        SheetScaffold(run.creates ? String(localized: "Customize \(run.profile.name)") : String(localized: "Edit \(run.profile.name)"),
                      explanation: explanation, phase: phase, width: .wide) {
            if let plan = run.plan {
                if run.phase != .done { ProfileEditPlanView(plan: plan) }
            } else if run.loaded {
                form.disabled(run.phase.isBusy)
            }
        } leading: {
            if run.plan != nil, run.phase == .ready {
                Button("Back") { run.edit() }
                    .accessibilityLabel("Back to the form")
            }
        } actions: {
            if run.phase == .done {
                DoneButton(action: close)
            } else if case .failed = run.phase, !run.loaded {
                DoneButton(title: String(localized: "Close"), action: close)
            } else {
                CancelButton(action: close)
                    .disabled(run.phase == .running)
                if run.plan == nil {
                    Button("Review") { Task { await run.review() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!run.canReview)
                } else {
                    Button("Save") { Task { await run.save() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!run.canSave)
                }
            }
        }
        .task { if run.phase == .idle { await run.load() } }
    }

    private var explanation: String {
        guard run.creates else { return String(localized: "Changes this profile. You see what changes before it is saved.") }
        switch run.profile.origin {
        case .builtin:
            return String(localized: "BenchBar brings this profile, so your changes go into a new one that is based on it.")
        case .imported:
            return String(localized: "This profile was imported, and Update would overwrite your changes, so they go into a new one.")
        case .subscribed, .path, .user:
            return String(localized: "This profile's file comes from a shared folder or repository, so your changes go into a new one.")
        }
    }

    private var phase: SheetPhase {
        let reading = String(localized: "Reading the profile…")
        return run.phase.sheetPhase(idle: .loading(reading),
                                    loading: run.loaded ? String(localized: "Working out the changes…") : reading,
                                    running: String(localized: "Saving the profile…"), done: result,
                                    failedTitle: run.loaded ? String(localized: "The profile was not saved")
                                                            : String(localized: "\(run.profile.name) could not be read"))
    }

    private var result: SheetResult {
        let target = run.plan?.target ?? run.profile.name
        if run.creates {
            return .success(String(localized: "Added \(target)"), String(localized: "Set up a bench from it with benchbar install --profile \(target)."))
        }
        return .success(String(localized: "Saved \(target)"),
                        String(localized: "No bench was changed. For a bench that uses it, benchbar doctor shows what differs, benchbar repair applies Node or Python, and benchbar app add adds apps."))
    }

    // MARK: form

    @ViewBuilder private var form: some View {
        Form {
            if run.creates {
                TextField("New name", text: $run.draft.newName, prompt: Text(verbatim: "acme"))
                    .autocorrectionDisabled()
            }
            Picker("Based on", selection: $run.draft.values.base) {
                ForEach(run.bases, id: \.self) { Text($0).tag($0) }
            }
            TextField("Node", text: $run.draft.values.node, prompt: Text(fromBase(run.inherited.node)))
            TextField("Python", text: $run.draft.values.python, prompt: Text(fromBase(run.inherited.python)))
            TextField("Site", text: $run.draft.values.site, prompt: Text(verbatim: "acme.localhost"))
                .autocorrectionDisabled()
            TextField("Description", text: $run.draft.values.description, prompt: Text("optional"))
            TextField("Frappe branch", text: $run.draft.values.frappeBranch, prompt: Text(fromBase(run.inheritedBranch)))
                .autocorrectionDisabled()
            TextField("ERPNext branch", text: $run.draft.values.erpnextBranch, prompt: Text("goes with the Frappe branch"))
                .autocorrectionDisabled()
        }
        .formStyle(.columns)
        .textFieldStyle(.roundedBorder)
        Divider()
        Text("Apps").font(.body.weight(.semibold)).accessibilityAddTraits(.isHeader)
        ForEach($run.draft.apps) { $app in row($app) }
        Button { run.addApp() } label: { Label("Add App", systemImage: "plus") }
            .accessibilityLabel("Add an app to the profile")
        if let problem = run.problem {
            Label(problem, systemImage: "exclamationmark.circle.fill")
                .font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }
        SheetNote(String(localized: "Leave a field empty to use what the base gives. MariaDB is not part of a profile you edit: one server serves every bench."))
    }

    /// "24 (from v15-lts)", or "from v15-lts" when the version is not known.
    private func fromBase(_ value: String?) -> String {
        let base = run.draft.values.base
        guard let value, !value.isEmpty else { return String(localized: "from \(base)") }
        return String(localized: "\(value) (from \(base))")
    }

    private func row(_ app: Binding<ProfileAppEdit>) -> some View {
        let value = app.wrappedValue
        let name = value.name.isEmpty ? String(localized: "the new app") : value.name
        return HStack(alignment: .firstTextBaseline, spacing: WindowMetrics.rowSpacing) {
            if value.isAdded {
                TextField("App name", text: app.name, prompt: Text(verbatim: "app"))
                    .frame(width: 120)
                    .accessibilityLabel("Name of the new app")
            } else {
                Text(value.name).font(.body.weight(.medium)).strikethrough(value.dropped)
                    .foregroundStyle(value.dropped ? .secondary : .primary)
                    .lineLimit(1).truncationMode(.middle).help(value.name)
                    .frame(width: 120, alignment: .leading)
            }
            // verbatim: a string literal Text reads markdown and turns the URL into a link
            TextField("Repository", text: app.repo, prompt: Text(verbatim: "https://github.com/acme/app"))
                .disabled(value.dropped)
                .accessibilityLabel("Repository of \(name)")
            TextField("Branch", text: app.branch, prompt: Text(verbatim: "main"))
                .frame(width: 120)
                .disabled(value.dropped)
                .accessibilityLabel("Branch of \(name)")
            // one width for both, so the fields of every row line up
            Group {
                if value.isAdded {
                    Button("Remove") { run.removeApp(value) }
                        .accessibilityLabel("Remove \(name)")
                } else {
                    Button(value.dropped ? String(localized: "Keep") : String(localized: "Drop")) { app.wrappedValue.dropped.toggle() }
                        .accessibilityLabel(value.dropped ? String(localized: "Keep \(name) in the profile") : String(localized: "Drop \(name) from the profile"))
                }
            }
            .frame(width: 76, alignment: .trailing)
        }
        .labelsHidden()
        .textFieldStyle(.roundedBorder)
        .autocorrectionDisabled()
    }
}

/// What the CLI would write: the keys, the apps and whose code an install then runs.
struct ProfileEditPlanView: View {
    let plan: ProfileEditPlan

    var body: some View {
        if plan.unchanged {
            Text("Nothing changes.").foregroundStyle(.secondary)
        }
        // first, not above Save: a sheet's content scrolls, and below a long list of apps nobody would see them
        if !plan.runsCodeFrom.isEmpty {
            Label("An install from this profile runs code from \(plan.runsCodeFrom.joined(separator: ", ")).", systemImage: "exclamationmark.triangle")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        if let owners = plan.newOwners, !owners.isEmpty {
            Label("New here: \(owners.joined(separator: ", ")). Save only if you trust them.", systemImage: "exclamationmark.triangle.fill")
                .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Warning: new here: \(owners.joined(separator: ", ")). Save only if you trust them.")
        }
        ProfileWarnings(warnings: plan.warnings)
        if let file = plan.file {
            LabeledContent(plan.creates ? String(localized: "New file") : String(localized: "File")) {
                Text(file).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            }
        }
        if let base = plan.base { LabeledContent("Based on", value: base) }
        if !plan.changes.isEmpty {
            GroupBox("Changes") {
                VStack(alignment: .leading, spacing: WindowMetrics.rowSpacing) {
                    ForEach(plan.changes) { ProfileValueChangeRow(name: ProfileKeyText.name($0.key), from: $0.from, to: $0.to) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
        }
        if !plan.apps.isEmpty {
            GroupBox("Apps") {
                VStack(alignment: .leading, spacing: WindowMetrics.rowSpacing) {
                    ForEach(plan.apps) { row($0) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
        }
        SheetNote(String(localized: "Saving writes the profile only. No bench changes, and nothing is installed."))
    }

    private func row(_ app: ProfileEditPlan.App) -> some View {
        VStack(alignment: .leading, spacing: WindowMetrics.lineSpacing) {
            HStack(spacing: 6) {
                Text(app.name).font(.body.weight(.medium)).strikethrough(app.change == .dropped)
                if let tag = ProfileKeyText.tag(app.change) { Tag(text: tag, color: app.change == .dropped ? .red : .orange) }
            }
            if let repo = app.repo { Text(ProfileKeyText.change(from: app.fromRepo, to: repo)).textSelection(.enabled) }
            if let branch = app.branch { Text(ProfileKeyText.change(from: app.fromBranch, to: branch)).monospaced().textSelection(.enabled) }
        }
        .font(.caption)
        .foregroundStyle(app.change == .unchanged ? .secondary : .primary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The CLI's warnings, one line each; nothing when there are none.
struct ProfileWarnings: View {
    let warnings: [String]?

    var body: some View {
        ForEach(warnings ?? [], id: \.self) { warning in
            Label(warning, systemImage: "exclamationmark.triangle.fill")
                .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .accessibilityLabel("Warning: \(warning)")
        }
    }
}

/// A key and its value before and after.
struct ProfileValueChangeRow: View {
    let name: String
    let from: String?
    let to: String?

    var body: some View {
        LabeledContent(name) {
            HStack(spacing: 6) {
                Text(ProfileKeyText.value(from)).foregroundStyle(.secondary)
                Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary).accessibilityLabel("becomes")
                Text(ProfileKeyText.value(to))
            }
            .textSelection(.enabled)
        }
    }
}

/// The words of an edit plan and of the profile updates.
nonisolated enum ProfileKeyText {
    /// A key as the form names it; one this app does not know keeps the CLI's name.
    static func name(_ key: String) -> String {
        switch key {
        case "base": return String(localized: "Based on")
        case "description": return String(localized: "Description")
        case "site": return String(localized: "Site")
        case "scheduler": return String(localized: "Scheduler")
        case "frappe_branch": return String(localized: "Frappe branch")
        case "erpnext_branch": return String(localized: "ERPNext branch")
        case "node": return "Node"
        case "python": return "Python"
        case "mariadb": return "MariaDB"
        // keys an edit changes on its own: the file's version, and pins that go with their branch
        case "schema": return String(localized: "File version")
        case "frappe_commit": return String(localized: "Frappe commit")
        case "erpnext_commit": return String(localized: "ERPNext commit")
        // the other columns of the built in profiles
        case "label": return String(localized: "Label")
        case "status": return String(localized: "Status")
        case "support_end": return String(localized: "Supported until")
        case "default": return String(localized: "Default profile")
        case "mariadb_min": return String(localized: "Oldest MariaDB")
        case "mariadb_max": return String(localized: "Newest MariaDB")
        case "bench_min": return String(localized: "Oldest bench command")
        default: return appKey(key) ?? key
        }
    }

    /// `apps.NAME.commit` and `apps.NAME.access`; an app's name may have a dot of its own.
    private static func appKey(_ key: String) -> String? {
        guard key.hasPrefix("apps.") else { return nil }
        let rest = key.dropFirst("apps.".count)
        if rest.hasSuffix(".commit") {
            let app = String(rest.dropLast(".commit".count))
            return String(localized: "Commit of \(app)")
        }
        if rest.hasSuffix(".access") {
            let app = String(rest.dropLast(".access".count))
            return String(localized: "Access to \(app)")
        }
        return nil
    }

    static func value(_ text: String?) -> String {
        guard let text, !text.isEmpty else { return String(localized: "not set") }
        return text
    }

    /// "develop → main", or the value alone when it did not change.
    static func change(from: String?, to: String) -> String {
        guard let from, !from.isEmpty, from != to else { return to }
        return "\(from) → \(to)"
    }

    static func tag(_ change: ProfileAppChange) -> String? {
        switch change {
        case .added: return String(localized: "added")
        case .changed: return String(localized: "changed")
        case .dropped: return String(localized: "dropped")
        case .unchanged, .unknown: return nil
        }
    }
}

// MARK: profile updates

struct RefreshProfilesSheet: View {
    @Bindable var run: ProfileRefreshRun
    let close: () -> Void

    var body: some View {
        SheetScaffold(String(localized: "Profile Updates"),
                      explanation: String(localized: "Fetches the built in profiles BenchBar has published since this version, and shows what changed."),
                      phase: phase) {
            switch run.phase {
            case .ready, .running, .done:
                if let answer = run.answer {
                    if !answer.changes.isEmpty { changes(answer) }
                    // also under "Profiles are up to date": a published table that is not used says why
                    ProfileWarnings(warnings: answer.warnings)
                }
            case .idle, .loading, .failed:
                EmptyView()
            }
        } actions: {
            switch run.phase {
            case .done:
                DoneButton(action: close)
            case .failed:
                CancelButton(title: String(localized: "Close"), action: close)
                Button("Check Again") { Task { await run.load() } }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityLabel("Check for profile updates again")
            case .idle, .loading, .ready, .running:
                CancelButton(action: close)
                    .disabled(run.phase == .running)
                Button("Update") { Task { await run.apply() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!run.canApply)
                    .accessibilityLabel("Update the built in profiles")
            }
        }
        .task { if run.phase == .idle { await run.load() } }
    }

    private var phase: SheetPhase {
        let checking = String(localized: "Checking for profile updates…")
        return run.phase.sheetPhase(idle: .loading(checking), loading: checking, running: String(localized: "Updating the profiles…"),
                                    done: result, failedTitle: String(localized: "The profiles were not updated"))
    }

    private var result: SheetResult {
        guard run.answer?.status == .updated else { return .success(String(localized: "Profiles are up to date")) }
        return .success(String(localized: "Updated the built in profiles"),
                        String(localized: "No bench was changed. benchbar doctor shows what differs for a bench you have."))
    }

    private func changes(_ answer: ProfileRefresh) -> some View {
        GroupBox("Changes") {
            VStack(alignment: .leading, spacing: WindowMetrics.rowSpacing) {
                ForEach(answer.changes) { change in
                    ProfileValueChangeRow(name: "\(change.profile): \(ProfileKeyText.name(change.key))", from: change.from, to: change.to)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }
}
