using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using BenchBar.Tray.Core;
using Xunit;
using static BenchBar.Tray.Tests.PageKit;

namespace BenchBar.Tray.Tests;

/// <summary>Edit, Customize and Check for Profile Updates (#488): offered only when the CLI lists the commands, every control named, the review before the save.</summary>
public class ProfileEditViewTests
{
    private static (ProfilesView View, ScriptedStreamRunner Runner, List<string> Revealed) Page(bool commands = true)
    {
        SynchronizationContext.SetSynchronizationContext(null);
        var (services, runner) = ScriptedServices();
        runner.On("commands").Print(Fixture(commands ? "commands-profile-edit.json" : "commands.json"));
        runner.On("profile", "list").Print(Fixture("profile-list.json"));
        runner.On("list").Print(Fixture("scan-list.json"));
        var revealed = new List<string>();
        var view = new ProfilesView(services, new ViewWsl()) { ShowSheet = _ => { }, Distro = () => "Ubuntu", RevealWindowsPath = revealed.Add };
        view.Model.LoadAsync().GetAwaiter().GetResult();
        Task? asked = null;
        Pump(() => asked = view.LoadCommandsAsync(), () => asked is { IsCompleted: true }); // the answer comes back to this thread, as in the app
        return (view, runner, revealed);
    }

    private static ProfileInfo Profile(ProfilesView view, string name) => view.Model.Profiles.Single(p => p.Name == name);

    private static List<MenuItem> Menu(ProfilesView view, string name) => view.BuildProfileMenu(Profile(view, name)).Items.OfType<MenuItem>().ToList();

    private static TextBox Box(DependencyObject root, string name) => Walk(root).OfType<TextBox>().Single(b => AutomationProperties.GetName(b) == name);

    [Fact]
    public void AnOlderCliGetsNoneOfTheNewItems() => Sta.Run(() =>
    {
        var (view, _, _) = Page(commands: false);
        Assert.DoesNotContain(Menu(view, "mine"), i => (string)i.Header is "Edit..." or "Customize...");
        Assert.DoesNotContain(view.BuildAddMenu().Items.OfType<MenuItem>(), i => (string)i.Header == "Check for Profile Updates");
        Assert.Equal(5, view.ButtonLabels.Count); // the built in profile has no menu
    });

    [Fact]
    public void EditIsForTheOwnFileAndCustomizeForEveryOther() => Sta.Run(() =>
    {
        var (view, _, _) = Page();
        Assert.Equal("Edit...", Menu(view, "mine")[0].Header);
        Assert.Equal("Customize...", Menu(view, "shared")[0].Header);
        Assert.Equal("Customize...", Menu(view, "acme")[0].Header);
        Assert.Equal(["Customize..."], Menu(view, "v15-lts").Select(i => i.Header));
        Assert.False(Menu(view, "broken")[0].IsEnabled);
        Assert.Equal(6, view.ButtonLabels.Count);
        Assert.Equal("Check for Profile Updates", view.BuildAddMenu().Items.OfType<MenuItem>().Last().Header);
        AssertEveryControlIsNamed(view);
    });

    [Fact]
    public void EditGoesFromTheFormOverTheReviewToTheSave() => Sta.Run(() =>
    {
        var (view, runner, revealed) = Page();
        runner.On("profile", "show").Print(Fixture("profile-show-mine.json"));
        runner.On(a => a[1] == "edit" && a.Contains("--plan")).Print(Fixture("profile-edit-plan.json"));
        runner.On(a => a[1] == "edit" && a.Contains("--expect")).Print(Fixture("profile-edit-result.json"));
        var sheet = view.Edit(Profile(view, "mine"));
        Assert.Equal("Edit mine", sheet.Title);
        Assert.Equal(["Cancel", "Review"], sheet.ButtonLabels);
        Assert.False(sheet.BarButton("Review").IsEnabled);
        Assert.Equal(["Change something to review it."], sheet.FootLines); // above the buttons, so the long form cannot hide it
        Assert.Equal("Empty: 24, from v15-lts", AutomationProperties.GetHelpText(Box(sheet, "Node")));
        Assert.Equal("mine.localhost", Box(sheet, "Site").Text);
        Assert.Contains("acme_ecr", Texts(sheet)); // the underscore is no access key
        AssertEveryControlIsNamed(sheet);

        Box(sheet, "Node").Text = "16";
        Assert.Contains("Node is a major version, 18 or newer, for example 24.", sheet.Lines);
        Box(sheet, "Node").Text = "26";
        Box(sheet, "Branch for acme_ecr").Text = "release";
        ClickToggle(Walk(sheet).OfType<CheckBox>().Single(b => AutomationProperties.GetName(b) == "Keep erpnext"));
        Assert.False(((UIElement)LogicalTreeHelper.GetParent(LogicalTreeHelper.GetParent(Box(sheet, "Branch for erpnext")))).IsEnabled);
        Click(ButtonNamed(sheet, "Add App"));
        Assert.False(sheet.BarButton("Review").IsEnabled); // the new row is empty
        Click(ButtonNamed(sheet, "Add App"));
        AssertEveryControlIsNamed(sheet);
        Click(ButtonNamed(sheet, "Remove new app 2"));
        Box(sheet, "Name of new app 1").Text = "hrms";
        Box(sheet, "Repository of new app 1").Text = "https://github.com/other/hrms";
        Box(sheet, "Branch of new app 1").Text = "version-15";
        Assert.True(sheet.BarButton("Review").IsDefault);

        Click(sheet.BarButton("Review"));
        string[] flags = ["--set", "node=26", "--branch", "acme_ecr=release", "--add", "hrms=https://github.com/other/hrms#version-15", "--drop", "erpnext"];
        Assert.Equal(["profile", "edit", "mine", .. flags, "--plan", "--json"], runner.Runs[^1].Args);
        Assert.Equal(["Back", "Cancel", "Save"], sheet.ButtonLabels);
        Assert.False(sheet.BarButton("Save").IsDefault); // a held Enter does not save
        Assert.Contains("node: 24 to 26", sheet.Lines);
        Assert.Contains("Change acme_ecr: git@github.com:acme/acme_ecr.git @ release", sheet.Lines);
        Assert.Contains("Was: git@github.com:acme/acme_ecr.git @ main", sheet.Lines);
        Assert.Contains("Add hrms: https://github.com/other/hrms @ version-15", sheet.Lines);
        Assert.Contains("Setting up a bench from this profile runs code from: github.com/acme, github.com/other", sheet.Lines);
        Assert.Contains("New in this profile, so check that you trust them: github.com/other", sheet.Lines);
        Assert.Contains("The comments in the file are not kept.", sheet.Lines);

        Click(sheet.BarButton("Back"));
        Assert.Equal("26", Box(sheet, "Node").Text);
        Click(sheet.BarButton("Review"));
        Click(sheet.BarButton("Save"));
        Assert.Equal(["profile", "edit", "mine", .. flags, "--expect", ProfileEditPlan.Parse(CliDoc("profile-edit-plan.json")).Digest!, "--yes", "--json"], runner.Runs[^1].Args);
        Assert.Contains("Saved mine", sheet.Lines);
        Assert.Equal(["Show in Explorer", "Done"], sheet.ButtonLabels);
        Click(sheet.BarButton("Show in Explorer"));
        Assert.Equal([@"\\wsl.localhost\Ubuntu\home\akash\.config\benchbar\profiles\mine.toml"], revealed);
    });

    [Fact]
    public void CustomizeAsksForANameAndKeepsTheFormWhenTheCliRefuses() => Sta.Run(() =>
    {
        var (view, runner, _) = Page();
        runner.On("profile", "show").Print(Fixture("profile-show-builtin.json"));
        runner.On("profile", "edit").Fail(1, "profile edit: acme2 is taken");
        var sheet = view.Edit(Profile(view, "v15-lts"));
        Assert.Equal("Customize v15-lts", sheet.Title);
        Assert.Contains(Texts(sheet), t => t.StartsWith("A built in profile is not changed."));
        Assert.False(Walk(sheet).OfType<ComboBox>().Single().IsEnabled);
        Box(sheet, "New profile name").Text = "acme2";
        Click(sheet.BarButton("Review"));
        Assert.Contains("acme2 is taken", Assert.Single(sheet.FootLines));
        Assert.Equal(["Cancel", "Review"], sheet.ButtonLabels);
        Assert.Equal("acme2", Box(sheet, "New profile name").Text);
        AssertEveryControlIsNamed(sheet);
    });

    [Fact]
    public void ThePlanAndTheSaveShowThatTheyRun() => Sta.Run(() =>
    {
        var (view, runner, _) = Page();
        runner.On("profile", "show").Print(Fixture("profile-show-no-apps.json"));
        var plan = runner.On(a => a[1] == "edit" && a.Contains("--set")).Print(Fixture("profile-edit-plan.json"));
        var sheet = view.Edit(Profile(view, "mine"));
        Assert.Contains(Texts(sheet), t => t.StartsWith("The CLI did not list this profile's apps."));
        plan.Hold();
        Box(sheet, "Node").Text = "26";
        Click(sheet.BarButton("Review"));
        Assert.Contains("Asking BenchBar what would change...", sheet.Lines);
        Assert.False(sheet.BarButton("Review").IsEnabled);
        Assert.True(sheet.BarButton("Cancel").IsEnabled);
        Assert.False(Box(sheet, "Node").IsEnabled);
    });

    [Fact]
    public void CheckForProfileUpdatesShowsTheChangesAndStoresThem() => Sta.Run(() =>
    {
        var (view, runner, _) = Page();
        var plan = runner.On("profile", "refresh", "--plan").Print(Fixture("profile-refresh-available.json"));
        var apply = runner.On("profile", "refresh", "--expect").Print(Fixture("profile-refresh-updated.json"));
        var sheet = view.CheckForUpdates();
        Assert.Equal(["Cancel", "Update Profiles"], sheet.ButtonLabels);
        Assert.Contains("v15-lts", sheet.Lines);
        Assert.Contains("node: 22 to 24", sheet.Lines);
        AssertEveryControlIsNamed(sheet);
        Click(sheet.BarButton("Update Profiles"));
        Assert.Contains("Profiles are updated", sheet.Lines);
        Assert.Equal(["Done"], sheet.ButtonLabels);

        apply.Lines.Clear();
        apply.Fail(1, "The published profiles changed since the review.");
        var refused = view.CheckForUpdates();
        Assert.True(refused.BarButton("Update Profiles").IsDefault);
        Click(refused.BarButton("Update Profiles"));
        Assert.Contains(refused.Lines, l => l.Contains("changed since the review"));
        Assert.Contains("node: 22 to 24", refused.Lines); // the review again
        Assert.True(refused.BarButton("Update Profiles").IsEnabled);
        Assert.False(refused.BarButton("Update Profiles").IsDefault);

        plan.Lines.Clear();
        plan.Print(Fixture("profile-refresh-current.json"));
        var current = view.CheckForUpdates();
        Assert.Contains("Profiles are up to date", current.Lines);
        Assert.Equal(["Close"], current.ButtonLabels);

        plan.Lines.Clear();
        plan.Print(Fixture("profile-refresh-offline.json"));
        var offline = view.CheckForUpdates();
        Assert.Contains(offline.Lines, l => l.StartsWith("The published profiles could not be reached."));
        Assert.Equal(["Check Again", "Close"], offline.ButtonLabels);
    });

    private static System.Text.Json.Nodes.JsonObject CliDoc(string name) => (System.Text.Json.Nodes.JsonObject)System.Text.Json.Nodes.JsonNode.Parse(string.Join('\n', Fixture(name)))!;
}
