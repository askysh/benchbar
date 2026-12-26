import Foundation

// Editing a profile and refreshing the built in ones (0.9.1): the JSON of
// `benchbar profile show | edit | refresh --json`, and what the edit sheet's
// form turns into. The app never writes a profile itself.

nonisolated extension ProfileInfo {
    /// Edit… changes the file; every other profile gets Customize…, a copy under a new name.
    /// `editable` is the CLI's word, and without it only a profile the person wrote counts.
    var editsInPlace: Bool { editable ?? (origin == .user) }

    /// False for a file that does not parse (nothing to prefill; its own error says why) and for a
    /// shadowed one, which is not the file its name leads to.
    var canEdit: Bool { valid && shadowedBy == nil }
}

// MARK: show

/// The keys of a profile an edit can set, as text; "" for a key the file does not set.
nonisolated struct ProfileValues: Codable, Sendable, Equatable {
    var base: String = ""
    var description: String = ""
    var site: String = ""
    var scheduler: String = ""
    var frappeBranch: String = ""
    var erpnextBranch: String = ""
    var node: String = ""
    var python: String = ""

    enum CodingKeys: String, CodingKey {
        case base, description, site, scheduler, node, python
        case frappeBranch = "frappe_branch"
        case erpnextBranch = "erpnext_branch"
    }

    /// Each key as `--set` and `--unset` name it, with its value.
    var pairs: [(key: String, value: String)] {
        [("base", base), ("description", description), ("site", site), ("scheduler", scheduler),
         ("frappe_branch", frappeBranch), ("erpnext_branch", erpnextBranch), ("node", node), ("python", python)]
    }
}

nonisolated extension ProfileValues {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(base: c.lenient(.base, ""), description: c.lenient(.description, ""), site: c.lenient(.site, ""),
                  scheduler: c.lenient(.scheduler, ""), frappeBranch: c.lenient(.frappeBranch, ""),
                  erpnextBranch: c.lenient(.erpnextBranch, ""), node: c.lenient(.node, ""), python: c.lenient(.python, ""))
    }
}

/// What the base gives for a key the profile does not set.
nonisolated struct ProfileDefaults: Codable, Sendable, Equatable {
    var node: String?
    var python: String?
}

/// `profile show NAME --json`: what the edit sheet starts from. `values` and `apps` are required:
/// a form that reads blank because the document lacked them would say the profile sets nothing.
nonisolated struct ProfileDetail: Codable, Sendable, Equatable {
    var schemaVersion: Int
    var values: ProfileValues
    var defaults: ProfileDefaults?
    var apps: [App]

    nonisolated struct App: Codable, Sendable, Equatable {
        var name: String
        var repo: String
        var branch: String
    }

    enum CodingKeys: String, CodingKey {
        case values, defaults, apps
        case schemaVersion = "schema_version"
    }
}

// MARK: edit

/// `profile edit NAME ... --plan --json`: nothing is written.
nonisolated struct ProfileEditPlan: Codable, Sendable, Equatable {
    var schemaVersion: Int
    var name: String
    /// The profile that is written: `name`, or the `--as` name.
    var target: String
    var file: String?
    var creates: Bool
    var base: String?
    var changes: [ValueChange]
    var apps: [App]
    /// The hosts and owners whose code an install runs ("github.com/acme").
    var runsCodeFrom: [String]
    var newOwners: [String]?
    /// Sentences for the person: what the edit means beyond its values (comments that go, a file an older benchbar refuses).
    var warnings: [String]?
    var unchanged: Bool
    /// Save passes it back with `--expect`, so only the reviewed edit is written.
    var digest: String?

    nonisolated struct ValueChange: Codable, Sendable, Equatable, Identifiable {
        var key: String
        var from: String?
        var to: String?

        var id: String { key }
    }

    nonisolated struct App: Codable, Sendable, Equatable, Identifiable {
        var name: String
        var repo: String?
        var branch: String?
        var change: ProfileAppChange
        var fromRepo: String?
        var fromBranch: String?

        var id: String { name }

        enum CodingKeys: String, CodingKey {
            case name, repo, branch, change
            case fromRepo = "from_repo"
            case fromBranch = "from_branch"
        }
    }

    enum CodingKeys: String, CodingKey {
        case name, target, file, creates, base, changes, apps, warnings, unchanged, digest
        case schemaVersion = "schema_version"
        case runsCodeFrom = "runs_code_from"
        case newOwners = "new_owners"
    }
}

/// What an edit does to one app. Not nested in the plan: schema/models.map checks a struct whose
/// fields are read by `init(from:)` another way, and would take this one for the plan's.
nonisolated enum ProfileAppChange: String, Codable, Sendable {
    case unchanged, added, changed, dropped, unknown

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ProfileAppChange(rawValue: raw) ?? .unknown
    }
}

/// `profile edit NAME ... --expect DIGEST --yes --json`: the plan's document with `applied`.
nonisolated struct ProfileEditResult: Codable, Sendable, Equatable {
    var schemaVersion: Int
    var applied: Bool?

    enum CodingKeys: String, CodingKey {
        case applied
        case schemaVersion = "schema_version"
    }
}

/// One edit as the CLI takes it. The plan and the save run the same request, so what is
/// written is what was reviewed.
nonisolated struct ProfileEditRequest: Sendable, Equatable {
    var name: String
    /// `--as`: the copy's name, nil for an edit in place.
    var newName: String?
    /// `--set`, `--unset`, `--branch`, `--repo`, `--add` and `--drop`.
    var changes: [String] = []

    var arguments: [String] { ["profile", "edit", name] + (newName.map { ["--as", $0] } ?? []) + changes }
}

/// One app of the form.
nonisolated struct ProfileAppEdit: Sendable, Equatable, Identifiable {
    let id = UUID()
    var name = ""
    var repo = ""
    var branch = ""
    var dropped = false
    /// What the profile says now; nil for a row the person added.
    private(set) var original: ProfileDetail.App?

    init() {}

    init(_ app: ProfileDetail.App) {
        name = app.name
        repo = app.repo
        branch = app.branch
        original = app
    }

    var isAdded: Bool { original == nil }

    /// An added row nobody filled in: it is left out, not refused.
    var isBlank: Bool { isAdded && [name, repo, branch].allSatisfy { $0.trimmed.isEmpty } }

    var arguments: [String] {
        let name = name.trimmed, repo = repo.trimmed, branch = branch.trimmed
        guard let original else { return isBlank ? [] : ["--add", "\(name)=\(repo)#\(branch)"] }
        if dropped { return ["--drop", original.name] }
        var args: [String] = []
        if branch != original.branch { args += ["--branch", "\(original.name)=\(branch)"] }
        if repo != original.repo { args += ["--repo", "\(original.name)=\(repo)"] }
        return args
    }
}

/// The form of the edit sheet. Pure, so the rules and the arguments are tested without the sheet.
/// Only what differs from the profile is sent; the CLI checks everything again.
nonisolated struct ProfileEditDraft: Sendable, Equatable {
    /// A copy under `newName` (Customize…), or the file itself (Edit…).
    let creates: Bool
    var newName: String
    let original: ProfileValues
    var values: ProfileValues
    var apps: [ProfileAppEdit]

    init(creates: Bool = false, newName: String = "", values: ProfileValues = ProfileValues(), apps: [ProfileDetail.App] = []) {
        self.creates = creates
        self.newName = newName
        original = values
        self.values = values
        self.apps = apps.map { ProfileAppEdit($0) }
    }

    /// The flags for what changed: a key that was emptied is unset.
    var changes: [String] {
        let keys = zip(original.pairs, values.pairs).flatMap { before, after -> [String] in
            let value = after.value.trimmed
            guard value != before.value.trimmed else { return [] }
            return value.isEmpty ? ["--unset", after.key] : ["--set", "\(after.key)=\(value)"]
        }
        return keys + apps.flatMap(\.arguments)
    }

    func request(for name: String) -> ProfileEditRequest {
        ProfileEditRequest(name: name, newName: creates ? newName.trimmed : nil, changes: changes)
    }

    /// Why Review is off, or nil. `taken` are the names that exist.
    func problem(taken: [String]) -> String? {
        if creates {
            let name = newName.trimmed
            if name.isEmpty { return String(localized: "Give the new profile a name.") }
            if !ProfileName.isValid(name) { return String(localized: "Name: lower case letters, digits, '.', '_' or '-', starting with a letter or digit.") }
            if taken.contains(name) { return String(localized: "A profile named \(name) exists.") }
        }
        if values.base.trimmed.isEmpty { return String(localized: "Choose the profile this one is based on.") }
        if !Self.isNode(values.node.trimmed) { return String(localized: "Node: a major version, 18 or newer, for example 24.") }
        if !Self.isPython(values.python.trimmed) { return String(localized: "Python: 3.10 or newer, for example 3.12.") }
        let site = values.site.trimmed
        if !site.isEmpty && !SiteName.isValid(site) { return String(localized: "Site: \(SiteName.rule)") }
        if !Self.isPlain(values.description) { return String(localized: "The description cannot have a quote or a backslash.") }
        for branch in [values.frappeBranch.trimmed, values.erpnextBranch.trimmed] where !branch.isEmpty && !ProfileExportChoices.isBranch(branch) {
            return String(localized: "\(branch) is not a branch name.")
        }
        return appProblem
    }

    private var appProblem: String? {
        var seen: Set<String> = []
        for app in apps where !app.isBlank {
            let name = app.name.trimmed
            if !Self.isAppName(name) { return String(localized: "Give each added app its name: letters, digits, '.', '_' or '-'.") }
            if !seen.insert(name).inserted { return String(localized: "\(name) is in the list twice.") }
            if app.dropped { continue }
            if !Self.isRepo(app.repo.trimmed) { return String(localized: "\(name) needs a repository address.") }
            if !ProfileExportChoices.isBranch(app.branch.trimmed) { return String(localized: "\(name) needs a branch name.") }
        }
        return nil
    }

    // MARK: rules

    /// "" (the base's Node) or a major, 18 or newer.
    static func isNode(_ text: String) -> Bool {
        text.isEmpty || (isNumber(text) && (Int(text) ?? 0) >= 18)
    }

    /// "" (the base's Python) or 3.N, 3.10 or newer.
    static func isPython(_ text: String) -> Bool {
        guard !text.isEmpty else { return true }
        let minor = text.dropFirst(2)
        return text.hasPrefix("3.") && isNumber(minor) && (Int(minor) ?? 0) >= 10
    }

    /// The CLI's rule for an app (fl_team_profile_valid_app): ^[A-Za-z0-9][A-Za-z0-9._-]*$.
    static func isAppName(_ text: String) -> Bool {
        guard let first = text.first, first.isASCII, first.isLetter || first.isNumber else { return false }
        return text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "_" || $0 == "-") }
    }

    /// Loose on purpose: a profile the person wrote may name a local path. No git option, no `ext::`
    /// transport, and no `#`, which starts the branch in `--add`.
    static func isRepo(_ text: String) -> Bool {
        !text.isEmpty && !text.hasPrefix("-") && !text.contains("::") && !text.contains("#") && !text.contains("|") && isPlain(text)
    }

    /// Fits a string of the profile file, which has no escapes.
    private static func isPlain(_ text: String) -> Bool {
        !text.contains { $0 == "\"" || $0 == "\\" || $0.isNewline }
    }

    private static func isNumber(_ text: some StringProtocol) -> Bool {
        !text.isEmpty && text.first != "0" && text.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// "acme-custom", or "acme-custom-2" when that exists.
    static func suggestedName(for name: String, taken: [String]) -> String {
        let first = "\(name)-custom"
        guard taken.contains(first) else { return first }
        var number = 2
        while taken.contains("\(first)-\(number)") { number += 1 }
        return "\(first)-\(number)"
    }
}

nonisolated private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

// MARK: refresh

nonisolated enum ProfileRefreshStatus: String, Codable, Sendable {
    case current, available, updated, offline, invalid, unknown

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ProfileRefreshStatus(rawValue: raw) ?? .unknown
    }
}

/// `profile refresh --plan --json`, and the same document after `--yes`.
nonisolated struct ProfileRefresh: Codable, Sendable, Equatable {
    var schemaVersion: Int
    var status: ProfileRefreshStatus
    var changes: [Change]
    var error: String?
    /// Sentences for the person, whatever the status: a published table that is not used, for example. nil reads as none.
    var warnings: [String]?
    /// The plan's, for `--expect`: only the data that was reviewed is stored.
    var digest: String?

    nonisolated struct Change: Codable, Sendable, Equatable, Identifiable {
        var profile: String
        var key: String
        var from: String?
        var to: String?

        var id: String { "\(profile)\t\(key)" }
    }

    enum CodingKeys: String, CodingKey {
        case status, changes, error, warnings, digest
        case schemaVersion = "schema_version"
    }
}
