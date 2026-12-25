import Foundation
import Testing
@testable import BenchBar

@Suite("Team profiles: edit, customize and profile updates")
struct ProfileEditTests {
    let base: BenchStoreTests

    init() throws { base = try BenchStoreTests() }

    /// Both commands listed, as a 0.9.1 CLI does.
    static let commands = #"{"schema_version":1,"cli_version":"0.9.1","commands":[{"name":"profile list","flags":[]},{"name":"profile edit","flags":[{"name":"--plan"}]},{"name":"profile refresh","flags":[{"name":"--plan"}]}]}"#
    static let refreshDigest = "fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff6"
    static let digest = "ddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd4"

    func workbench() async throws -> Workbench {
        base.cli.answer("list", json: base.listJSON())
        base.cli.answer("status", json: base.statusJSON("stopped", reason: "manual"))
        base.cli.answer("profile list", json: try Fixture.string("profile-list-editing"))
        base.cli.answer("profile show", json: try Fixture.string("profile-show-edit"))
        base.cli.answer("profile edit", json: try Fixture.string("profile-edit-plan-unchanged"))
        let store = base.makeStore()
        await store.start(polling: false)
        let workbench = Workbench(store: store)
        await workbench.loadProfiles()
        return workbench
    }

    func profile(_ name: String, in workbench: Workbench) throws -> ProfileInfo {
        try #require(workbench.profiles.first { $0.name == name })
    }

    func calls(_ subcommand: String) -> [[String]] {
        base.cli.calls.filter { $0.count > 1 && $0[0] == "profile" && $0[1] == subcommand }
    }

    // MARK: decoding

    @Test func theListSaysWhatCanBeEdited() throws {
        let list = try BenchJSON.decode(ProfileList.self, from: Fixture.data("profile-list-editing"))
        #expect(list.profiles.map(\.editsInPlace) == [false, false, true, false, false, false])
        #expect(list.profiles.map(\.canEdit) == [true, true, true, true, false, false], "no edit for a shadowed file and one that does not parse")
    }

    @Test func withoutTheFieldOnlyALocalProfileIsEditedInPlace() throws {
        let list = try BenchJSON.decode(ProfileList.self, from: Fixture.data("profile-list-sharing"))
        #expect(list.profiles.allSatisfy { $0.editable == nil })
        #expect(list.profiles.map(\.editsInPlace) == [false, true, false, false, false])
    }

    @Test func decodesTheEditDocuments() throws {
        let detail = try BenchJSON.decode(ProfileDetail.self, from: Fixture.data("profile-show-edit"))
        #expect(detail.values.base == "v15-lts" && detail.values.node.isEmpty && detail.values.scheduler == "false")
        #expect(detail.defaults == ProfileDefaults(node: "24", python: "3.11") && detail.apps.map(\.branch) == ["version-15", "main", "main"])

        let plan = try BenchJSON.decode(ProfileEditPlan.self, from: Fixture.data("profile-edit-plan"))
        #expect(plan.changes.map(\.key) == ["schema", "site", "node", "apps.acme.commit"] && plan.changes[2].to == "26")
        #expect(plan.apps.map(\.change) == [.unchanged, .changed, .dropped, .added])
        #expect(plan.apps[1].fromBranch == "main" && plan.runsCodeFrom == ["github.com/acme", "github.com/frappe"])
        #expect(plan.newOwners == ["github.com/acme"] && plan.warnings?.count == 2 && !plan.unchanged && plan.digest == Self.digest)

        let refresh = try BenchJSON.decode(ProfileRefresh.self, from: Fixture.data("profile-refresh-plan"))
        #expect(refresh.status == .available && refresh.changes == [.init(profile: "v15-lts", key: "node", from: "22", to: "24")] && refresh.digest == Self.refreshDigest)
    }

    /// What the CLI of this checkout prints (tests/record-tray-fixtures.sh), not written by hand.
    @Test func decodesTheRecordedDocuments() throws {
        let detail = try BenchJSON.decode(ProfileDetail.self, from: Fixture.data("profile-show-cli"))
        #expect(detail.values == ProfileValues(base: "v15-lts", description: "Acme ERP", site: "acme.localhost", scheduler: "false", node: "26"))
        #expect(detail.defaults == ProfileDefaults(node: "22", python: "3.11"))
        #expect(detail.apps.map(\.name) == ["erpnext", "acme"] && detail.apps[1].repo == "git@github.com:acme/acme.git")
        #expect(ProfileEditDraft(values: detail.values, apps: detail.apps).problem(taken: []) == nil, "a profile as it is passes the form's rules")

        let plan = try BenchJSON.decode(ProfileEditPlan.self, from: Fixture.data("profile-edit-plan-cli"))
        #expect(plan.changes.map { ProfileKeyText.name($0.key) } == ["Scheduler", "Node", "Commit of acme"])
        #expect(plan.apps.map(\.change) == [.unchanged, .changed, .added] && plan.warnings == [] && !plan.unchanged)
        #expect(CLIClient.expectArguments(plan.digest).count == 2)

        let refresh = try BenchJSON.decode(ProfileRefresh.self, from: Fixture.data("profile-refresh-plan-cli"))
        #expect(refresh.status == .available && refresh.changes.map(\.to) == ["28"] && CLIClient.expectArguments(refresh.digest).count == 2)
    }

    @Test func missingAndUnknownFieldsDecodeButAFormNeedsItsValues() throws {
        let sparse = try BenchJSON.decode(ProfileDetail.self, from: Data(#"{"schema_version":1,"values":{"base":"v15-lts","node":null,"new_key":1},"apps":[]}"#.utf8))
        #expect(sparse.values == ProfileValues(base: "v15-lts") && sparse.defaults == nil)
        for incomplete in [#"{"schema_version":1,"apps":[]}"#, #"{"schema_version":1,"values":{"base":"v15-lts"}}"#] {
            #expect(throws: CLIError.self) { try BenchJSON.decode(ProfileDetail.self, from: Data(incomplete.utf8)) }
        }

        let plan = try BenchJSON.decode(ProfileEditPlan.self, from: Data(#"{"schema_version":1,"name":"a","target":"a","creates":false,"changes":[],"apps":[{"name":"x","change":"renamed"}],"runs_code_from":[],"unchanged":false}"#.utf8))
        #expect(plan.apps[0].change == .unknown && plan.digest == nil)
        let refresh = try BenchJSON.decode(ProfileRefresh.self, from: Data(#"{"schema_version":1,"status":"later","changes":[]}"#.utf8))
        #expect(refresh.status == .unknown)
    }

    @Test func aBuiltInProfileSaysSinceWhenItIsNewer() async throws {
        let workbench = try await workbench()
        #expect(workbench.profileDataDate == "2026-12-24")
        #expect(workbench.profiles.map { $0.originTag(dataDate: workbench.profileDataDate) }
                == ["built in, updated 2026-12-24", "built in, updated 2026-12-24", "local", "imported", "profile path", "local"])
        #expect(workbench.profiles[0].originTag(dataDate: nil) == "built in")
    }

    // MARK: arguments and rules

    @Test func onlyWhatChangedIsSent() {
        var draft = ProfileEditDraft(values: ProfileValues(base: "v15-lts", description: "Acme ERP", site: "acme.localhost", node: "24"),
                                     apps: [.init(name: "erpnext", repo: "https://github.com/frappe/erpnext", branch: "version-15"),
                                            .init(name: "acme", repo: "git@github.com:acme/acme.git", branch: "main"),
                                            .init(name: "scratch", repo: "https://github.com/acme/scratch", branch: "main")])
        #expect(draft.changes.isEmpty)

        draft.values.base = "v16-lts"
        draft.values.site = " "
        draft.values.node = " 26 "
        draft.values.erpnextBranch = "develop"
        draft.apps[1].branch = "develop"
        draft.apps[1].repo = "https://github.com/acme/acme"
        draft.apps[2].dropped = true
        draft.apps[2].branch = "ignored"
        var added = ProfileAppEdit()
        added.name = "hrms"
        added.repo = "https://github.com/frappe/hrms"
        added.branch = "version-16"
        draft.apps += [added, ProfileAppEdit()]
        #expect(draft.changes == ["--set", "base=v16-lts", "--unset", "site", "--set", "erpnext_branch=develop", "--set", "node=26",
                                  "--branch", "acme=develop", "--repo", "acme=https://github.com/acme/acme", "--drop", "scratch",
                                  "--add", "hrms=https://github.com/frappe/hrms#version-16"])
        #expect(draft.problem(taken: []) == nil, "a blank row is left out")
    }

    @Test func aCopyIsSentUnderItsNewName() {
        var draft = ProfileEditDraft(creates: true, newName: " acme2 ", values: ProfileValues(base: "v15-lts"))
        draft.values.python = "3.12"
        #expect(draft.request(for: "v15-lts").arguments == ["profile", "edit", "v15-lts", "--as", "acme2", "--set", "python=3.12"])
        #expect(ProfileEditDraft().request(for: "acme").arguments == ["profile", "edit", "acme"])
    }

    @Test func aCopyNeedsAFreeName() {
        var draft = ProfileEditDraft(creates: true, values: ProfileValues(base: "v15-lts"))
        for bad in ["", "Acme", "-x", "acme"] {
            draft.newName = bad
            #expect(draft.problem(taken: ["acme"]) != nil, "\(bad)")
        }
        draft.newName = "acme2"
        #expect(draft.problem(taken: ["acme"]) == nil)
        #expect(ProfileEditDraft.suggestedName(for: "acme", taken: ["acme"]) == "acme-custom")
        #expect(ProfileEditDraft.suggestedName(for: "acme", taken: ["acme-custom", "acme-custom-2"]) == "acme-custom-3")
    }

    @Test func versionsFollowTheCLIRule() {
        for good in ["", "18", "24", "26"] { #expect(ProfileEditDraft.isNode(good), "\(good)") }
        for bad in ["16", "24.1", "v24", "024", "x"] { #expect(!ProfileEditDraft.isNode(bad), "\(bad)") }
        for good in ["", "3.10", "3.12", "3.14"] { #expect(ProfileEditDraft.isPython(good), "\(good)") }
        for bad in ["3", "3.9", "2.7", "3.12.1", "312", "3."] { #expect(!ProfileEditDraft.isPython(bad), "\(bad)") }
    }

    @Test func aRowThatCannotBeSentBlocksReview() {
        let app = ProfileDetail.App(name: "acme", repo: "git@github.com:acme/acme.git", branch: "main")
        func problem(_ change: (inout ProfileEditDraft) -> Void) -> String? {
            var draft = ProfileEditDraft(values: ProfileValues(base: "v15-lts"), apps: [app])
            change(&draft)
            return draft.problem(taken: [])
        }
        #expect(problem { _ in } == nil)
        for bad in ["", "-x", "ext::sh -c x", "https://x/y#main"] {
            #expect(problem { $0.apps[0].repo = bad } == "acme needs a repository address.", "\(bad)")
        }
        #expect(problem { $0.apps[0].branch = "a b" } == "acme needs a branch name.")
        #expect(problem { $0.apps[0].branch = ""; $0.apps[0].dropped = true } == nil, "a dropped app is not checked")
        #expect(problem { $0.apps.append(ProfileAppEdit(app)) } == "acme is in the list twice.")
        #expect(problem { $0.values.description = "the \"new\" one" } != nil)
        #expect(problem { $0.values.site = "Acme" } != nil)
        #expect(problem { $0.values.frappeBranch = "a b" } == "a b is not a branch name.")
        #expect(problem { $0.values.base = "" } != nil)
    }

    // MARK: the edit run

    @Test func editReviewsThenSavesExactlyThatPlan() async throws {
        let workbench = try await workbench()
        let run = ProfileEditRun(profile: try profile("acme", in: workbench), workbench: workbench)
        await run.load()
        #expect(run.phase == .ready && run.loaded && !run.creates && run.bases == ["v15-lts", "v16-lts"])
        #expect(calls("show") == [["profile", "show", "acme", "--json"]])
        #expect(calls("edit").isEmpty, "the form comes from profile show alone")
        #expect(run.draft.apps.map(\.name) == ["erpnext", "acme", "scratch"] && run.inherited.node == "24")
        #expect(!run.canReview && !run.canSave, "nothing to review yet")

        run.draft.values.site = "acme.localhost"
        run.draft.values.node = "26"
        run.draft.apps[2].dropped = true
        #expect(run.canReview)
        base.cli.answer("profile edit", json: try Fixture.string("profile-edit-plan"))
        await run.review()
        let flags = ["--set", "site=acme.localhost", "--set", "node=26", "--drop", "scratch"]
        #expect(calls("edit").last == ["profile", "edit", "acme"] + flags + ["--plan", "--json"])
        #expect(run.phase == .ready && run.canSave && !run.canReview)

        base.cli.answer("profile edit", json: try Fixture.string("profile-edit"))
        let lists = calls("list").count
        await run.save()
        #expect(calls("edit").last == ["profile", "edit", "acme"] + flags + ["--expect", Self.digest, "--yes", "--json"])
        #expect(run.phase == .done && calls("list").count == lists + 1, "the list reloads")
    }

    @Test func anotherBaseShowsItsOwnVersions() async throws {
        let workbench = try await workbench()
        let run = ProfileEditRun(profile: try profile("acme", in: workbench), workbench: workbench)
        await run.load()
        #expect(run.inherited == ProfileDefaults(node: "24", python: "3.11") && run.inheritedBranch == "version-15")
        run.draft.values.base = "v16-lts"
        #expect(run.inherited == ProfileDefaults(node: "26", python: "3.14") && run.inheritedBranch == "version-16")
    }

    @Test func customizeABuiltInProfileMakesANewOneBasedOnIt() async throws {
        let workbench = try await workbench()
        base.cli.answer("profile show", json: #"{"schema_version":1,"values":{"base":"v15-lts"},"defaults":{"node":"24","python":"3.11"},"apps":[]}"#)
        let run = ProfileEditRun(profile: try profile("v15-lts", in: workbench), workbench: workbench)
        await run.load()
        #expect(run.creates && run.draft.newName == "v15-lts-custom" && run.draft.values.base == "v15-lts")
        run.draft.newName = "acme"
        #expect(run.problem == "A profile named acme exists." && !run.canReview)
        run.draft.newName = "acme26"
        run.draft.values.node = "26"
        await run.review()
        #expect(calls("edit").last == ["profile", "edit", "v15-lts", "--as", "acme26", "--set", "node=26", "--plan", "--json"])
        #expect(!run.canSave, "a plan that changes nothing cannot be saved")
    }

    @Test func customizeAnImportedProfileCopiesItUnderANewName() async throws {
        let workbench = try await workbench()
        let run = ProfileEditRun(profile: try profile("acme_hr", in: workbench), workbench: workbench)
        await run.load()
        #expect(run.creates && run.draft.newName == "acme_hr-custom" && run.draft.apps.count == 3 && run.canReview)
        await run.review()
        #expect(calls("edit") == [["profile", "edit", "acme_hr", "--as", "acme_hr-custom", "--plan", "--json"]], "a plain copy is an edit too")
    }

    @Test func backNeedsANewReview() async throws {
        let workbench = try await workbench()
        let run = ProfileEditRun(profile: try profile("acme", in: workbench), workbench: workbench)
        await run.load()
        run.draft.values.site = "acme.localhost"
        base.cli.answer("profile edit", json: try Fixture.string("profile-edit-plan"))
        await run.review()
        run.edit()
        #expect(run.plan == nil && run.phase == .ready && run.canReview && !run.canSave)
        let sent = calls("edit").count
        await run.save()
        #expect(calls("edit").count == sent, "nothing is saved without a plan")
    }

    @Test func aRefusalGoesBackToTheFormWithItsReason() async throws {
        let workbench = try await workbench()
        let run = ProfileEditRun(profile: try profile("acme", in: workbench), workbench: workbench)
        await run.load()
        run.draft.values.site = "acme.localhost"
        base.cli.answer("profile edit", CommandOutput(exitCode: 1, stdout: #"{"exit":1,"error":"node 26 is not known","error_id":"bad_value"}"#, stderr: ""))
        await run.review()
        #expect(run.phase == .failed("node 26 is not known") && run.plan == nil && run.canReview)

        base.cli.answer("profile edit", json: try Fixture.string("profile-edit-plan"))
        await run.review()
        base.cli.answer("profile edit", CommandOutput(exitCode: 1, stdout: "", stderr: "[FAIL] The profile changed since it was reviewed."))
        await run.save()
        #expect(run.phase == .failed("The profile changed since it was reviewed."))
        #expect(run.plan == nil && run.canReview && !run.canSave, "a new review comes first")
    }

    @Test func aPlanWithoutADigestCannotBeSaved() async throws {
        let workbench = try await workbench()
        let run = ProfileEditRun(profile: try profile("acme", in: workbench), workbench: workbench)
        await run.load()
        run.draft.values.site = "acme.localhost"
        base.cli.answer("profile edit", json: try Fixture.string("profile-edit-plan").replacingOccurrences(of: Self.digest, with: "short"))
        await run.review()
        #expect(run.phase == .ready && !run.canSave)
    }

    @Test func aProfileThatCannotBeReadHasNoForm() async throws {
        let workbench = try await workbench()
        base.cli.answer("profile show", CommandOutput(exitCode: 1, stdout: "", stderr: "[FAIL] No profile 'acme'."))
        let run = ProfileEditRun(profile: try profile("acme", in: workbench), workbench: workbench)
        await run.load()
        #expect(run.phase == .failed("No profile 'acme'.") && !run.loaded && !run.canReview)
    }

    // MARK: profile updates

    @Test func updatesAreShownThenApplied() async throws {
        let workbench = try await workbench()
        base.cli.answer("profile refresh", json: try Fixture.string("profile-refresh-plan"))
        let run = ProfileRefreshRun(workbench: workbench)
        await run.load()
        #expect(run.phase == .ready && run.canApply && calls("refresh") == [["profile", "refresh", "--plan", "--json"]])
        base.cli.answer("profile refresh", json: try Fixture.string("profile-refresh-plan").replacingOccurrences(of: "available", with: "updated"))
        let lists = calls("list").count
        await run.apply()
        #expect(calls("refresh").last == ["profile", "refresh", "--expect", Self.refreshDigest, "--yes", "--json"])
        #expect(run.phase == .done && run.answer?.status == .updated && calls("list").count == lists + 1)
    }

    @Test func aRefusedUpdateNeedsANewCheck() async throws {
        let workbench = try await workbench()
        base.cli.answer("profile refresh", json: try Fixture.string("profile-refresh-plan"))
        let run = ProfileRefreshRun(workbench: workbench)
        await run.load()
        base.cli.answer("profile refresh", CommandOutput(exitCode: 1, stdout: "", stderr: "[FAIL] The profiles changed since they were reviewed."))
        await run.apply()
        #expect(run.phase == .failed("The profiles changed since they were reviewed.") && !run.canApply)
        let sent = calls("refresh").count
        await run.apply()
        #expect(calls("refresh").count == sent, "nothing is applied without a new check")

        base.cli.answer("profile refresh", json: try Fixture.string("profile-refresh-plan"))
        await run.load()
        #expect(run.canApply)
    }

    @Test func goingOfflineBeforeUpdateSaysWhy() async throws {
        let workbench = try await workbench()
        base.cli.answer("profile refresh", json: try Fixture.string("profile-refresh-plan"))
        let run = ProfileRefreshRun(workbench: workbench)
        await run.load()
        base.cli.answer("profile refresh", CommandOutput(exitCode: 1, stdout: #"{"schema_version":1,"status":"offline","data_source":"bundled","data_date":null,"changes":[],"digest":null,"error":"offline mode"}"#, stderr: "[WARN] not refreshed"))
        await run.apply()
        #expect(run.phase == .failed("offline mode") && !run.canApply)
    }

    @Test func anUpdateWithoutADigestCannotBeApplied() async throws {
        let workbench = try await workbench()
        base.cli.answer("profile refresh", json: try Fixture.string("profile-refresh-plan").replacingOccurrences(of: "\"\(Self.refreshDigest)\"", with: "null"))
        let run = ProfileRefreshRun(workbench: workbench)
        await run.load()
        #expect(run.phase == .ready && !run.canApply)
    }

    @Test func nothingNewHasNothingToApply() async throws {
        let workbench = try await workbench()
        base.cli.answer("profile refresh", json: #"{"schema_version":1,"status":"current","data_source":"bundled","data_date":null,"changes":[],"error":null}"#)
        let run = ProfileRefreshRun(workbench: workbench)
        await run.load()
        #expect(run.phase == .done && !run.canApply)
        await run.apply()
        #expect(calls("refresh").count == 1)
    }

    @Test func upToDateStillCarriesItsWarnings() async throws {
        let workbench = try await workbench()
        let warning = "the published table differs from the one in use and has the same revision (1), so it is not used: v15-lts node 22 to 24"
        base.cli.answer("profile refresh", json: #"{"schema_version":1,"status":"current","data_source":"bundled","data_date":null,"changes":[],"digest":null,"warnings":["\#(warning)"],"error":null}"#)
        let run = ProfileRefreshRun(workbench: workbench)
        await run.load()
        #expect(run.phase == .done && run.answer?.warnings == [warning] && !run.canApply)

        for list in ["", #""warnings":[],"#, #""warnings":null,"#] {
            let answer = try BenchJSON.decode(ProfileRefresh.self, from: Data(#"{"schema_version":1,"status":"current",\#(list)"changes":[]}"#.utf8))
            #expect((answer.warnings ?? []).isEmpty, "\(list)")
        }
    }

    @Test func offlineAndRefusedDataSayWhy() async throws {
        let workbench = try await workbench()
        for (status, exit) in [("offline", Int32(0)), ("invalid", Int32(1))] {
            let json = #"{"schema_version":1,"status":"\#(status)","changes":[],"error":"line 2: \#(status)"}"#
            base.cli.answer("profile refresh", CommandOutput(exitCode: exit, stdout: json, stderr: ""))
            let run = ProfileRefreshRun(workbench: workbench)
            await run.load()
            #expect(run.phase == .failed("line 2: \(status)") && !run.canApply)
        }
        base.cli.answer("profile refresh", CommandOutput(exitCode: 1, stdout: "", stderr: "[FAIL] Another benchbar runs."))
        let run = ProfileRefreshRun(workbench: workbench)
        await run.load()
        #expect(run.phase == .failed("Another benchbar runs."))
    }

    // MARK: an older CLI

    @Test func theItemsNeedTheCommands() async throws {
        let older = try await workbench()
        base.cli.answer("commands", json: #"{"schema_version":1,"cli_version":"0.9.0","commands":[{"name":"profile update","flags":[{"name":"--plan"}]}]}"#)
        #expect(!older.offersProfileEdit && !older.offersProfileRefresh, "nothing before the list is read")
        await older.loadCommands()
        #expect(!older.offersProfileEdit && !older.offersProfileRefresh)

        let newer = try await workbench()
        base.cli.answer("commands", json: Self.commands)
        await newer.loadCommands()
        #expect(newer.offersProfileEdit && newer.offersProfileRefresh)
    }

    // MARK: words

    @Test func planWords() {
        #expect(ProfileKeyText.name("erpnext_branch") == "ERPNext branch" && ProfileKeyText.name("future_key") == "future_key")
        #expect(ProfileKeyText.name("apps.acme.commit") == "Commit of acme" && ProfileKeyText.name("apps.my.app.access") == "Access to my.app")
        #expect(ProfileKeyText.name("schema") == "File version" && ProfileKeyText.name("frappe_commit") == "Frappe commit" && ProfileKeyText.name("erpnext_commit") == "ERPNext commit")
        #expect(ProfileKeyText.name("apps.acme.owner") == "apps.acme.owner", "a key this app does not know keeps its name")
        #expect(ProfileKeyText.value("") == "not set" && ProfileKeyText.value(nil) == "not set")
        #expect(ProfileKeyText.change(from: "main", to: "develop") == "main → develop")
        #expect(ProfileKeyText.change(from: nil, to: "main") == "main" && ProfileKeyText.change(from: "main", to: "main") == "main")
        #expect(ProfileKeyText.tag(.unchanged) == nil && ProfileKeyText.tag(.added) == "added")
    }
}
