using System.Text.Json.Nodes;
using BenchBar.Tray.Core;
using Xunit;
using static Tray.Core.Tests.CliFixture;

namespace Tray.Core.Tests;

/// <summary>Edit, Customize and Check for Profile Updates (#488): the documents, the flags of every change, and the steps of a run. Nothing here starts a process.</summary>
public class ProfileEditTests
{
    private const string Digest = "3b1f3b1f3b1f3b1f3b1f3b1f3b1f3b1f3b1f3b1f3b1f3b1f3b1f3b1f3b1f3b1f";

    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    private static (CliClient Client, ScriptedStreamRunner Runner) Cli()
    {
        SynchronizationContext.SetSynchronizationContext(null);
        return Scripted();
    }

    private static IReadOnlyList<ProfileInfo> Profiles() => ProfileListJson.Parse(Doc("profile-list.json"));

    private static ProfileEditRun Run(CliClient client, string name, IReadOnlyList<ProfileInfo>? all = null)
    {
        all ??= Profiles();
        return new ProfileEditRun(client, new FakeWsl(), all.First(p => p.Name == name), all);
    }

    private static ProfileEditForm Form(bool needsName = false)
    {
        var details = ProfileDetails.Parse(Doc("profile-show-mine.json"));
        return new ProfileEditForm(details.Values, details.Apps!, needsName, ["mine", "v15-lts"]);
    }

    // --- documents ---

    [Fact]
    public void ShowGivesTheValuesTheDefaultsAndTheApps()
    {
        var mine = ProfileDetails.Parse(Doc("profile-show-mine.json"));
        Assert.True(mine.Editable);
        Assert.Null(mine.EditBlockedReason);
        Assert.Equal(new ProfileValues("v15-lts", "", "mine.localhost", "", "", "24", ""), mine.Values);
        Assert.Equal(("24", "3.11"), (mine.DefaultNode, mine.DefaultPython));
        Assert.Equal(["erpnext", "acme_ecr"], mine.Apps!.Select(a => a.Name));
        Assert.Equal("built_in", ProfileDetails.Parse(Doc("profile-show-builtin.json")).EditBlockedReason);
        Assert.Null(ProfileDetails.Parse(Doc("profile-no-apps.json")).Apps);
    }

    [Fact]
    public void DocumentsAreReadLeniently()
    {
        var show = ProfileDetails.Parse((JsonObject)JsonNode.Parse("""{"values":{"node":26,"base":null},"apps":[7,{"repo":"x"},{"name":"a"}]}""")!);
        Assert.Equal("26", show.Values.Node);
        Assert.Equal("", show.Values.Base);
        Assert.Null(show.Editable);
        Assert.Equal(["a"], show.Apps!.Select(a => a.Name));
        var plan = ProfileEditPlan.Parse((JsonObject)JsonNode.Parse("""{"name":"a","changes":[{"key":"node","to":"26"},null]}""")!);
        Assert.Equal("a", plan.Target);
        Assert.Equal("Node: 26 (was not set)", Assert.Single(plan.Changes).Line);
        Assert.Empty(plan.Apps);
        Assert.Throws<FormatException>(() => ProfileDetails.Parse([]));
        Assert.Throws<FormatException>(() => ProfileEditPlan.Parse([]));
        Assert.Equal("no", Assert.Throws<FormatException>(() => ProfileEditPlan.Parse(new JsonObject { ["error"] = "no" })).Message);
        Assert.Throws<FormatException>(() => ProfileRefresh.Parse([]));
        Assert.Equal(ProfileRefreshStatus.Unknown, ProfileRefresh.Parse(new JsonObject { ["status"] = "later" }).Status);
    }

    [Fact]
    public void ThePlanGivesTheChangesTheAppsAndWhoseCodeRuns()
    {
        var plan = ProfileEditPlan.Parse(Doc("profile-edit-plan.json"));
        Assert.Equal(["Node: 24 to 26", "Description: Mine (was not set)", "Site: not set any more (was mine.localhost)"], plan.Changes.Select(c => c.Line));
        Assert.Equal(["unchanged", "changed", "added"], plan.Apps.Select(a => a.Change));
        Assert.Equal("main", plan.Apps[1].FromBranch);
        Assert.Null(plan.Apps[1].FromRepo);
        Assert.Equal(["github.com/other"], plan.NewOwners);
        Assert.True(plan.CommentsDropped);
        Assert.Equal(["a comment that belongs to a line that goes is dropped with it"], plan.Warnings);
        Assert.False(plan.Creates || plan.Unchanged);
        Assert.Equal(Digest, plan.Digest);
        Assert.True(ProfileEditPlan.Parse(Doc("profile-edit-plan-as.json")).Creates);
    }

    [Fact]
    public void TheRecordedDocumentsOfTheCliAreRead()
    {
        var show = ProfileDetails.Parse(Doc("profile-show-cli.json"));
        Assert.True(show.Editable);
        Assert.Equal(new ProfileValues("v15-lts", "Acme ERP", "acme.localhost", "", "", "26", ""), show.Values);
        Assert.Equal(("22", "3.11"), (show.DefaultNode, show.DefaultPython));
        Assert.Equal([("erpnext", "version-15"), ("acme", "main")], show.Apps!.Select(a => (a.Name, a.Branch)));

        var plan = ProfileEditPlan.Parse(Doc("profile-edit-plan-cli.json"));
        Assert.Equal(["Scheduler: not set any more (was off)", "Node: 26 to 28", "Pinned commit of acme: not set any more (was 0123abc)"], plan.Changes.Select(c => c.Line));
        Assert.Equal(["unchanged", "changed", "added"], plan.Apps.Select(a => a.Change));
        Assert.Equal(["github.com/acme"], plan.NewOwners);
        Assert.Empty(plan.Warnings);
        Assert.False(plan.Unchanged);
        Assert.NotEmpty(ProfileRun.ExpectArgs(plan.Digest));

        var refresh = ProfileRefresh.Parse(Doc("profile-refresh-plan-cli.json"));
        Assert.Equal(ProfileRefreshStatus.Available, refresh.Status);
        Assert.Equal("Node: 22 to 28", Assert.Single(refresh.Changes).Change.Line);
        Assert.NotEmpty(ProfileRun.ExpectArgs(refresh.Digest));
        Assert.Null(refresh.Problem);
        Assert.Empty(refresh.Warnings);
    }

    [Theory]
    [InlineData("schema", "Profile file format")]
    [InlineData("frappe_commit", "Pinned commit of Frappe")]
    [InlineData("erpnext_commit", "Pinned commit of ERPNext")]
    [InlineData("apps.acme.commit", "Pinned commit of acme")]
    [InlineData("apps.a.commit.b.access", "Repository access of a.commit.b")]
    [InlineData("mariadb", "MariaDB")]
    [InlineData("apps..commit", "apps..commit")]
    [InlineData("later_key", "later_key")]
    public void AKeyThatIsNoFieldOfTheFormHasAReadableLabel(string key, string label) => Assert.Equal(label, new ProfileKeyChange(key, "1", "3").Label);

    [Theory]
    [InlineData("a comment goes", "A comment goes.")]
    [InlineData("acme: /home/a/x is a local path", "acme: /home/a/x is a local path.")]
    [InlineData("Done.", "Done.")]
    [InlineData(" ", "")]
    public void AWarningReadsAsASentence(string text, string sentence) => Assert.Equal(sentence, ProfileEditText.Sentence(text));

    [Fact]
    public void TheListSaysWhenTheBuiltInProfilesWereUpdated()
    {
        const string rows = "\"profiles\":[{\"name\":\"v15-lts\",\"kind\":\"builtin\"},{\"name\":\"mine\",\"kind\":\"team\",\"source\":\"user\"}]}";
        string[] Origins(string top) => ProfileListJson.Parse((JsonObject)JsonNode.Parse("{" + top + rows)!).Select(p => p.OriginText).ToArray();
        Assert.Equal(["built in, updated 2026-12-24", "local"], Origins("\"data_source\":\"refreshed\",\"data_date\":\"2026-12-24\","));
        Assert.Equal(["built in", "local"], Origins("\"data_source\":\"bundled\",\"data_date\":null,"));
        Assert.Equal(["built in", "local"], Origins(""));
    }

    [Fact]
    public void AListRowSaysWhetherTheProfileCanBeEdited()
    {
        var old = Profiles(); // recorded before the fields existed: the origin decides
        Assert.Equal(["mine"], old.Where(p => p.IsEditable).Select(p => p.Name));
        Assert.False(old.Single(p => p.Name == "broken").CanEditOrCustomize);
        var doc = (JsonObject)JsonNode.Parse("""{"profiles":[{"name":"a","source":"user","editable":false,"edit_blocked_reason":"path"},{"name":"b","source":"user","editable":true},{"name":"c","shadowed_by":"/x/c.toml"},{"name":"d","source":"user","valid":false,"error":"d.toml:3: unknown key","editable":false,"edit_blocked_reason":null}]}""")!;
        var rows = ProfileListJson.Parse(doc);
        Assert.False(rows[0].IsEditable);
        Assert.Equal("path", rows[0].EditBlockedReason);
        Assert.True(rows[1].IsEditable && rows[1].CanEditOrCustomize);
        Assert.False(rows[2].CanEditOrCustomize); // its name means the other file
        Assert.False(rows[3].IsEditable || rows[3].CanEditOrCustomize); // it does not parse
    }

    // --- the form ---

    [Fact]
    public void OnlyWhatChangedBecomesAFlag()
    {
        var form = Form();
        Assert.Empty(form.Arguments());
        Assert.True(form.Problem()!.Missing);

        form.Node = " 26 ";
        form.Description = "Acme = ERP";
        form.Site = "";
        form.Apps[1].Branch = "release";
        form.Apps[1].Repo = "https://github.com/acme/ecr.git";
        form.Apps[0].Branch = "develop"; // a dropped app is only dropped
        form.Apps[0].Dropped = true;
        var added = form.AddApp();
        (added.Name, added.Repo, added.Branch) = ("hrms", " https://github.com/frappe/hrms ", "version-15");
        Assert.Null(form.Problem());
        Assert.Equal(["--set", "description=Acme = ERP", "--set", "node=26", "--unset", "site", "--branch", "acme_ecr=release",
            "--repo", "acme_ecr=https://github.com/acme/ecr.git", "--add", "hrms=https://github.com/frappe/hrms#version-15", "--drop", "erpnext"], form.Arguments());

        form.RemoveAdded(added);
        form.RemoveAdded(form.Apps[0]); // not an added one: it stays
        Assert.Equal(2, form.Apps.Count);
        Assert.DoesNotContain("--add", form.Arguments());
    }

    [Fact]
    public void ACustomizedProfileNeedsAFreeNameAndNoOtherChange()
    {
        var form = Form(needsName: true);
        Assert.True(form.Problem()!.Missing);
        form.SaveAs = "Bad Name";
        Assert.Equal(new ProfileEditProblem("Lower case letters, digits, '.', '_' or '-', starting with a letter or digit."), form.Problem());
        form.SaveAs = "v15-lts";
        Assert.Contains("exists", form.Problem()!.Text);
        form.SaveAs = " acme ";
        Assert.Null(form.Problem());
        Assert.Equal(["--as", "acme"], form.Arguments());
    }

    [Theory]
    [InlineData("18", true)]
    [InlineData("26", true)]
    [InlineData("17", false)]
    [InlineData("24.1", false)]
    [InlineData("024", false)]
    [InlineData("v24", false)]
    [InlineData("99999999999", false)]
    public void NodeIsAMajorFrom18(string text, bool valid) => Assert.Equal(valid, ProfileEditRule.IsNode(text));

    [Theory]
    [InlineData("3.10", true)]
    [InlineData("3.14", true)]
    [InlineData("3.9", false)]
    [InlineData("3", false)]
    [InlineData("4.10", false)]
    [InlineData("3.12.1", false)]
    public void PythonIsAMinorFrom310(string text, bool valid) => Assert.Equal(valid, ProfileEditRule.IsPython(text));

    [Theory]
    [InlineData("https://github.com/acme/x.git", true)]
    [InlineData("git@github.com:acme/x.git", true)]
    [InlineData("ssh://git@host/acme/x", true)]
    [InlineData("https://token@github.com/acme/x", false)]
    [InlineData("https://github.com/acme/x#main", false)]
    [InlineData("ext::sh -c id", false)]
    [InlineData("--upload-pack=x", false)]
    [InlineData("/home/a/x", false)]
    public void ARepositoryIsARemoteAddressWithoutALogin(string text, bool valid) => Assert.Equal(valid, ProfileEditRule.IsRepo(text));

    [Fact]
    public void EveryFieldIsCheckedBeforeTheCliIsAsked()
    {
        void Refused(string part, Action<ProfileEditForm> change)
        {
            var form = Form();
            change(form);
            var problem = form.Problem();
            Assert.NotNull(problem);
            Assert.Contains(part, problem.Text);
            Assert.False(problem.Missing);
        }
        Refused("18 or newer", f => f.Node = "16");
        Refused("3.10 or newer", f => f.Python = "2.7");
        Refused(SiteNames.Rule, f => f.Site = "Not A Site");
        Refused("quotation mark", f => f.Description = "say \"hi\"");
        Refused("a b is not a branch", f => f.FrappeBranch = "a b");
        Refused("a|b is not a branch", f => f.ErpnextBranch = "a|b");
        Refused("acme_ecr needs a branch", f => f.Apps[1].Branch = "");
        Refused("acme_ecr needs an https", f => f.Apps[1].Repo = "file:///x");
        Refused("in the list twice", f => Add(f, "erpnext", "https://github.com/frappe/erpnext", "main"));
        Refused("not an app name", f => Add(f, "a b", "https://github.com/frappe/x", "main"));
        Refused("x needs a branch", f => Add(f, "x", "https://github.com/frappe/x", "a b"));
        Refused("a '#'", f => Add(f, "x", "https://github.com/frappe/x#main", "main"));

        var hash = Form();
        Add(hash, "x", "https://github.com/frappe/x", "fix/#12"); // split at the first '#', and the address has none
        Assert.Null(hash.Problem());
        Assert.Equal(["--add", "x=https://github.com/frappe/x#fix/#12"], hash.Arguments());

        var half = Form();
        half.AddApp().Name = "hrms";
        Assert.True(half.Problem()!.Missing);

        static void Add(ProfileEditForm form, string name, string repo, string branch)
        {
            var app = form.AddApp();
            (app.Name, app.Repo, app.Branch) = (name, repo, branch);
        }
    }

    [Fact]
    public void ARepositoryNobodyTouchedIsNotJudged()
    {
        var form = new ProfileEditForm(ProfileValues.Empty with { Base = "v15-lts" }, [new("local", "/home/a/local", "main", "unchanged", null, null)], false, []);
        form.Node = "26";
        Assert.Null(form.Problem());
        Assert.Equal(["--set", "node=26"], form.Arguments());
    }

    // --- the run ---

    [Fact]
    public async Task EditReadsThenPlansThenSavesTheSameFlagsWithTheDigest()
    {
        var (client, runner) = Cli();
        runner.On("profile", "show").Print(Lines("profile-show-mine.json"));
        runner.On(a => a[1] == "edit" && a.Contains("--plan")).Print(Lines("profile-edit-plan.json"));
        runner.On(a => a[1] == "edit" && a.Contains("--expect")).Print(Lines("profile-edit-result.json"));
        var run = Run(client, "mine");
        await run.LoadAsync(Ct);
        Assert.Equal(["profile", "show", "mine", "--json"], runner.Runs[0].Args);
        Assert.True(run.IsForm && run.AppsKnown);
        Assert.False(run.Customizes || run.CanReview || run.CanSave);
        Assert.Null(run.BlockedText);
        Assert.Equal(["v15-lts"], run.Bases);

        run.Form!.Node = "26";
        await run.ReviewAsync(Ct);
        Assert.Equal(["profile", "edit", "mine", "--set", "node=26", "--plan", "--json"], runner.Runs[1].Args);
        Assert.True(run.IsReview && run.CanSave);
        Assert.False(run.IsForm);

        run.Form.Node = "28"; // what was reviewed is what is saved
        await run.SaveAsync(Ct);
        Assert.Equal(["profile", "edit", "mine", "--set", "node=26", "--expect", Digest, "--yes", "--json"], runner.Runs[2].Args);
        Assert.Equal(ProfileRunPhase.Done, run.Phase);
        Assert.Equal("mine", run.Plan!.Target);
    }

    [Fact]
    public async Task BackKeepsTheFormAndARefusedPlanSaysWhy()
    {
        var (client, runner) = Cli();
        runner.On("profile", "show").Print(Lines("profile-show-mine.json"));
        var plan = runner.On("profile", "edit").Print(Lines("profile-edit-plan.json"));
        var run = Run(client, "mine");
        await run.LoadAsync(Ct);
        run.Form!.Node = "26";
        await run.ReviewAsync(Ct);
        run.Back();
        Assert.True(run.IsForm && run.CanReview);
        Assert.Equal("26", run.Form.Node);
        Assert.Null(run.Error);

        plan.Lines.Clear();
        plan.Print("""{"schema_version":1,"exit":1,"error":"node 26 is not known","error_id":"profile_edit_value","fix":"Use 24."}""").Fail(1);
        await run.ReviewAsync(Ct);
        Assert.True(run.IsForm);
        Assert.Equal("node 26 is not known. Use 24.", run.Error);
    }

    [Theory]
    [InlineData("""{"schema_version":1,"exit":1,"error":"The profile changed since it was reviewed."}""", 1, "changed since it was reviewed")]
    [InlineData("""{"schema_version":1,"applied":false}""", 0, "Nothing was changed")]
    [InlineData("", 1, "stderr says no")]
    public async Task ARefusedSaveGoesBackToTheFormForANewReview(string answer, int exit, string expected)
    {
        var (client, runner) = Cli();
        runner.On("profile", "show").Print(Lines("profile-show-mine.json"));
        runner.On(a => a[1] == "edit" && a.Contains("--plan")).Print(Lines("profile-edit-plan.json"));
        runner.On(a => a[1] == "edit" && a.Contains("--yes")).Print(answer).Fail(exit, exit == 0 ? null : "stderr says no");
        var run = Run(client, "mine");
        await run.LoadAsync(Ct);
        run.Form!.Node = "26";
        await run.ReviewAsync(Ct);
        await run.SaveAsync(Ct);
        Assert.True(run.IsForm && run.CanReview);
        Assert.False(run.CanSave);
        Assert.Contains(expected, run.Error);
    }

    [Theory]
    [InlineData("\"unchanged\":false", "\"unchanged\":true")]
    [InlineData(Digest, "short")]
    public async Task APlanWithNothingToDoOrWithoutADigestCannotBeSaved(string from, string to)
    {
        var (client, runner) = Cli();
        runner.On("profile", "show").Print(Lines("profile-show-mine.json"));
        runner.On("profile", "edit").Print(Lines("profile-edit-plan.json")[0].Replace(from, to));
        var run = Run(client, "mine");
        await run.LoadAsync(Ct);
        run.Form!.Node = "26";
        await run.ReviewAsync(Ct);
        Assert.True(run.IsReview);
        Assert.False(run.CanSave);
        await run.SaveAsync(Ct);
        Assert.Equal(2, runner.Runs.Count);
    }

    [Fact]
    public async Task CustomizeABuiltInProfileKeepsItAsTheBase()
    {
        var (client, runner) = Cli();
        runner.On("profile", "show").Print(Lines("profile-show-builtin.json"));
        runner.On("profile", "edit").Print(Lines("profile-edit-plan-as.json"));
        var run = Run(client, "v15-lts");
        Assert.True(run.Customizes); // known before anything was read
        await run.LoadAsync(Ct);
        Assert.Single(runner.Runs); // a built in profile has no apps to ask for
        Assert.True(run.AppsKnown && run.IsBuiltIn);
        Assert.Equal("v15-lts", run.Form!.Base);
        Assert.StartsWith("A built in profile is not changed.", run.BlockedText);
        run.Form.SaveAs = "acme2";
        run.Form.Node = "26";
        await run.ReviewAsync(Ct);
        Assert.Equal(["profile", "edit", "v15-lts", "--as", "acme2", "--set", "node=26", "--plan", "--json"], runner.Runs[1].Args);
    }

    [Fact]
    public async Task AnotherPersonsProfileSaysWhyItIsCopied()
    {
        var (client, runner) = Cli();
        runner.On("profile", "show").Print(Lines("profile-show-imported.json"));
        var shared = Run(client, "shared");
        await shared.LoadAsync(Ct);
        Assert.Contains("imported", shared.BlockedText);
        Assert.True(shared.Form!.NeedsName);
        Assert.Contains("acme/bench-config", Run(client, "acme").BlockedText);
    }

    [Fact]
    public async Task ShowWithoutAppsSaysTheyAreNotKnownAndAsksNothingElse()
    {
        var (client, runner) = Cli();
        runner.On("profile", "show").Print(Lines("profile-no-apps.json"));
        var run = Run(client, "mine");
        await run.LoadAsync(Ct);
        Assert.Single(runner.Runs);
        Assert.True(run.IsForm);
        Assert.False(run.AppsKnown);
        Assert.Empty(run.Form!.Apps);
    }

    [Fact]
    public async Task APlainCopyUnderANewNameCanBeSaved()
    {
        var (client, runner) = Cli();
        runner.On("profile", "show").Print(Lines("profile-show-imported.json"));
        runner.On(a => a[1] == "edit" && a.Contains("--plan")).Print("""{"schema_version":1,"name":"shared","target":"copy","file":"/f/copy.toml","creates":true,"base":"v15-lts","changes":[],"apps":[],"unchanged":false,"digest":"DIGEST"}""".Replace("DIGEST", Digest));
        runner.On(a => a[1] == "edit" && a.Contains("--yes")).Print(Lines("profile-edit-result.json"));
        var run = Run(client, "shared");
        await run.LoadAsync(Ct);
        Assert.Equal(["erpnext"], run.Form!.Apps.Select(a => a.Name));
        run.Form.SaveAs = "copy";
        await run.ReviewAsync(Ct);
        Assert.True(run.CanSave);
        await run.SaveAsync(Ct);
        Assert.Equal(["profile", "edit", "shared", "--as", "copy", "--expect", Digest, "--yes", "--json"], runner.Runs[^1].Args);
        Assert.Equal(ProfileRunPhase.Done, run.Phase);
    }

    [Fact]
    public async Task TheDefaultsFollowTheBaseThatIsPicked()
    {
        var (client, runner) = Cli();
        runner.On("profile", "show").Print(Lines("profile-show-mine.json"));
        var all = Profiles().Append(new ProfileInfo("v16-lts", "builtin", "builtin", "", null, null, "version-16", true, null, null, null, null) { Node = "26", Python = "3.14" }).ToList();
        var run = Run(client, "mine", all);
        await run.LoadAsync(Ct);
        Assert.Equal(["v15-lts", "v16-lts"], run.Bases);
        Assert.Equal(("24", "3.11", "version-15"), (run.DefaultNode, run.DefaultPython, run.DefaultFrappeBranch)); // the list row is an older CLI's: profile show has them
        run.Form!.Base = "v16-lts";
        Assert.Equal(("26", "3.14", "version-16"), (run.DefaultNode, run.DefaultPython, run.DefaultFrappeBranch));
        Assert.Equal(["--set", "base=v16-lts"], run.Form.Arguments());
    }

    [Fact]
    public async Task AProfileThatCannotBeReadIsAFailure()
    {
        var (client, runner) = Cli();
        runner.On("profile", "show").Fail(1, "No profile 'mine'.");
        var run = Run(client, "mine");
        await run.LoadAsync(Ct);
        Assert.Equal(ProfileRunPhase.Failed, run.Phase);
        Assert.Contains("No profile", run.Error);
        Assert.False(run.IsForm);
    }

    // --- refresh ---

    private const string RefreshDigest = "7c2e7c2e7c2e7c2e7c2e7c2e7c2e7c2e7c2e7c2e7c2e7c2e7c2e7c2e7c2e7c2e";

    [Fact]
    public async Task RefreshPlansThenStoresTheReviewedDigest()
    {
        var (client, runner) = Cli();
        runner.On("profile", "refresh", "--plan").Print(Lines("profile-refresh-available.json"));
        runner.On("profile", "refresh", "--expect").Print(Lines("profile-refresh-updated.json"));
        var run = new ProfileRefreshRun(client, new FakeWsl());
        await run.LoadAsync(Ct);
        Assert.Equal(["profile", "refresh", "--plan", "--json"], runner.Runs[0].Args);
        Assert.True(run.CanApply);
        await run.ApplyAsync(Ct);
        Assert.Equal(["profile", "refresh", "--expect", RefreshDigest, "--yes", "--json"], runner.Runs[1].Args);
        Assert.Equal(ProfileRunPhase.Done, run.Phase);
    }

    [Fact]
    public async Task ARefusedRefreshReadsThePlanAgainAndSaysWhy()
    {
        var (client, runner) = Cli();
        var plan = runner.On("profile", "refresh", "--plan").Print(Lines("profile-refresh-available.json"));
        var apply = runner.On("profile", "refresh", "--expect").Print("""{"schema_version":1,"exit":1,"error":"The published profiles changed since the review."}""").Fail(1).Hold();
        var run = new ProfileRefreshRun(client, new FakeWsl());
        await run.LoadAsync(Ct);
        var applying = run.ApplyAsync(Ct);
        await apply.Started.Task;
        var newer = new string('a', 64);
        plan.Lines.Clear();
        plan.Print(Lines("profile-refresh-available.json")[0].Replace(RefreshDigest, newer).Replace("\"to\":\"24\"", "\"to\":\"26\""));
        apply.Release();
        await applying;
        Assert.Equal(3, runner.Runs.Count);
        Assert.Equal(ProfileRunPhase.Ready, run.Phase);
        Assert.Contains("changed since the review", run.Error);
        Assert.Equal((newer, "26"), (run.Plan!.Digest, run.Plan.Changes[0].Change.To));
        Assert.True(run.CanApply);
    }

    [Fact]
    public async Task AWarningOfTheRefreshIsKept()
    {
        var (client, runner) = Cli();
        runner.On("profile", "refresh").Print(Lines("profile-refresh-current.json")[0].Replace("\"error\":null", "\"error\":null,\"warnings\":[\"the published table differs\"]"));
        var run = new ProfileRefreshRun(client, new FakeWsl());
        await run.LoadAsync(Ct);
        Assert.False(run.HasUpdate);
        Assert.Equal(["the published table differs"], run.Plan!.Warnings);
    }

    [Fact]
    public async Task ATableThatCouldNotBeStoredIsReviewedAgainWithTheReason()
    {
        var (client, runner) = Cli();
        runner.On("profile", "refresh", "--plan").Print(Lines("profile-refresh-available.json"));
        runner.On("profile", "refresh", "--expect").Print(Lines("profile-refresh-available.json")[0].Replace("\"error\":null", "\"error\":\"the disk is full\"")).Fail(1);
        var run = new ProfileRefreshRun(client, new FakeWsl());
        await run.LoadAsync(Ct);
        await run.ApplyAsync(Ct);
        Assert.Equal(ProfileRunPhase.Ready, run.Phase);
        Assert.Contains("the disk is full", run.Error);
    }

    [Fact]
    public async Task AnUpdateWithoutADigestIsNotStored()
    {
        var (client, runner) = Cli();
        runner.On("profile", "refresh").Print(Lines("profile-refresh-available.json")[0].Replace("\"" + RefreshDigest + "\"", "null"));
        var run = new ProfileRefreshRun(client, new FakeWsl());
        await run.LoadAsync(Ct);
        Assert.True(run.HasUpdate);
        Assert.False(run.CanApply);
        await run.ApplyAsync(Ct);
        Assert.Single(runner.Runs);
    }

    [Theory]
    [InlineData("profile-refresh-offline.json", 0, "could not be reached. The ones you have stay in use. Could not resolve host")]
    [InlineData("profile-refresh-offline.json", 1, "could not be reached")]
    [InlineData("profile-refresh-invalid.json", 1, "did not pass the check, so nothing was stored. The ones you have stay in use. line 3")]
    public async Task OfflineAndInvalidAreFailuresWhateverTheExitCodeIs(string fixture, int exit, string expected)
    {
        var (client, runner) = Cli();
        runner.On("profile", "refresh").Print(Lines(fixture)).Fail(exit);
        var run = new ProfileRefreshRun(client, new FakeWsl());
        await run.LoadAsync(Ct);
        Assert.Equal(ProfileRunPhase.Failed, run.Phase);
        Assert.Contains(expected, run.Error);
        await run.ApplyAsync(Ct);
        Assert.Single(runner.Runs);
    }

    [Fact]
    public async Task UpToDateHasNothingToStoreAndAnUnstoredUpdateFails()
    {
        var (client, runner) = Cli();
        var reply = runner.On("profile", "refresh").Print(Lines("profile-refresh-current.json"));
        var run = new ProfileRefreshRun(client, new FakeWsl());
        await run.LoadAsync(Ct);
        Assert.Equal(ProfileRunPhase.Ready, run.Phase);
        Assert.False(run.CanApply);

        reply.Lines.Clear();
        reply.Print(Lines("profile-refresh-available.json")); // --yes that still says available stored nothing
        var again = new ProfileRefreshRun(client, new FakeWsl());
        await again.LoadAsync(Ct);
        await again.ApplyAsync(Ct);
        Assert.Equal(ProfileRunPhase.Ready, again.Phase);
        Assert.Contains("were not updated", again.Error);
    }
}
