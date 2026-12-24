using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;
using BenchBar.Tray.Core;

namespace BenchBar.Tray;

// --- edit, customize ---

/// <summary>
/// Edit and Customize: a form with what the profile sets, the CLI's plan for the changes, then Save. The form is built once, so a field
/// keeps its caret; the review replaces it and Back brings it back as it was.
/// </summary>
internal sealed class EditProfileSheet : SheetWindow
{
    private const double FieldWidth = 420;

    private readonly ProfileEditRun _run;
    private readonly Action<string> _reveal;
    private readonly StackPanel _form = new() { Visibility = Visibility.Collapsed };
    private readonly StackPanel _apps = new();
    private readonly List<(UIElement Field, TextBlock Block, Func<string> Text)> _hints = [];
    private Button? _addApp;
    private int _added;
    private bool _formTakesFocus = true;
    private string? _lastField;

    public EditProfileSheet(ProfileEditRun run, ResolvedTheme theme, Window? owner, Action<string> reveal)
        : base(run.Customizes ? UiText.Format("ProfileCustomizeTitle", run.Name) : UiText.Format("ProfileEditTitle", run.Name),
            run.Customizes ? UiText.Get("ProfileCustomizeLine") : UiText.Get("ProfileEditLine"), theme, owner, 680, scrollHeight: 540)
    {
        _run = run;
        _reveal = reveal;
        BusyWhen(() => run.Phase == ProfileRunPhase.Running); // reading and planning write nothing, so they do not hold the sheet
        Fixed.Children.Add(_form);
        run.Changed += Draw;
        Draw();
    }

    internal ProfileEditRun Run => _run;

    private void Draw()
    {
        if (_run.Form is { } form && _form.Children.Count == 0) BuildForm(form);
        var focused = Ui.FocusedName(_form);
        _form.Visibility = _run.IsForm ? Visibility.Visible : Visibility.Collapsed;
        _form.IsEnabled = _run.Phase == ProfileRunPhase.Ready;
        foreach (var (field, block, text) in _hints)
        {
            block.Text = text();
            AutomationProperties.SetHelpText(field, block.Text);
        }
        Redraw(DrawPhase);
        MoveFocus(focused);
    }

    /// <summary>
    /// The review takes the focus to Back, never to Save: a held Enter must not save what nobody has read. The form gets it when it comes
    /// up, in the field that had it before the review, else in the first one.
    /// </summary>
    private void MoveFocus(string? focused)
    {
        if (focused is not null) _lastField = focused;
        if (_run.IsBusy)
        {
            _formTakesFocus = true;
            return;
        }
        if (_run.IsReview) FocusSoon(BarButton(UiText.Get("ProfileEditBack")));
        else if (_run.IsForm && _formTakesFocus)
        {
            _formTakesFocus = false;
            var target = _lastField is { } name ? Ui.FindByName(_form, name) : null;
            if ((target ?? _hints.Select(h => h.Field).FirstOrDefault(f => f.IsEnabled)) is { } field) FocusSoon(field);
        }
    }

    private void FocusSoon(IInputElement target) => Dispatcher.BeginInvoke(DispatcherPriority.Loaded, () => target.Focus());

    private void DrawPhase()
    {
        if (_run.Phase == ProfileRunPhase.Failed)
        {
            Failure(UiText.Format("ProfileEditReadFailed", _run.Name, _run.Error ?? ""));
            Bar(UiText.Get("ProfileClose"), () => End(false), primary: true);
        }
        else if (_run.Phase == ProfileRunPhase.Done && _run.Plan is { } saved) DrawDone(saved);
        else if (_run.Plan is { } plan) DrawReview(plan);
        else if (_run.Form is { } form) DrawForm(form);
        else
        {
            Busy(UiText.Get("ProfileEditReading"));
            Bar(UiText.Get("Cancel"), () => End(false), cancel: true);
        }
    }

    // --- the form ---

    private void DrawForm(ProfileEditForm form)
    {
        Note(UiText.Get("ProfileEditNote"));
        InFoot(() =>
        {
            if (_run.Phase == ProfileRunPhase.Loading) Busy(UiText.Get("ProfileEditPlanning"));
            if (_run.Error is { } error)
            {
                var line = Line(error, brush: Ui.CriticalBrush);
                if (_formTakesFocus) Ui.Announce(line); // once, not again with every letter typed after it
            }
            if (form.Problem() is not { } problem) return;
            if (problem.Missing) Line(problem.Text, 12, 0.8);
            else Failure(problem.Text);
        });
        Bar(UiText.Get("Cancel"), () => End(false), cancel: true);
        Bar(UiText.Get("ProfileReview"), () => _run.ReviewAsync().Forget(), primary: true, enabled: _run.CanReview);
    }

    private void BuildForm(ProfileEditForm form)
    {
        if (_run.BlockedText is { } blocked) _form.Children.Add(Ui.Text(blocked, 13, margin: new Thickness(0, 0, 0, 14)));
        if (form.NeedsName) AddField(UiText.Get("ProfileEditSaveAs"), form.SaveAs, t => form.SaveAs = t, () => UiText.Get("ProfileNameHint"));

        var bases = new ComboBox { Width = FieldWidth, HorizontalAlignment = HorizontalAlignment.Left, IsEnabled = !_run.IsBuiltIn };
        foreach (var name in _run.Bases) bases.Items.Add(name);
        bases.SelectedItem = form.Base;
        bases.SelectionChanged += (_, _) =>
        {
            form.Base = bases.SelectedItem as string ?? form.Base;
            _run.Touched();
        };
        AddLabeled(UiText.Get("ProfileEditBase"), bases, () => UiText.Get("ProfileEditBaseHint"));

        AddField(UiText.Get("ProfileEditNode"), form.Node, t => form.Node = t, () => FromBase(_run.DefaultNode));
        AddField(UiText.Get("ProfileEditPython"), form.Python, t => form.Python = t, () => FromBase(_run.DefaultPython));
        AddField(UiText.Get("ProfileEditSite"), form.Site, t => form.Site = t, () => UiText.Get("ProfileEditSiteHint"));
        AddField(UiText.Get("ProfileEditDescription"), form.Description, t => form.Description = t, () => UiText.Get("ProfileEditDescriptionHint"));
        AddField(UiText.Get("ProfileEditFrappe"), form.FrappeBranch, t => form.FrappeBranch = t, () => FromBase(_run.DefaultFrappeBranch));
        AddField(UiText.Get("ProfileEditErpnext"), form.ErpnextBranch, t => form.ErpnextBranch = t, () => FromBase(""));

        _form.Children.Add(Ui.Heading(UiText.Get("ProfileEditApps")));
        if (!_run.AppsKnown) _form.Children.Add(Ui.Text(UiText.Get("ProfileEditAppsUnknown"), 12, opacity: 0.8, margin: new Thickness(0, 0, 0, 8)));
        foreach (var app in form.Apps) _apps.Children.Add(AppRow(app));
        _form.Children.Add(_apps);
        _addApp = Ui.Button(UiText.Get("ProfileEditAddApp"), () => AddAppRow(form), UiText.Get("ProfileEditAddApp"), minWidth: 0);
        _addApp.HorizontalAlignment = HorizontalAlignment.Left;
        _addApp.Margin = new Thickness(0, 0, 0, 14);
        _form.Children.Add(_addApp);
    }

    /// <summary>"Empty: 24, from v15-lts"; without a known value only the base is named.</summary>
    private string FromBase(string value)
    {
        var b = _run.Form?.Base ?? "";
        return value.Length > 0 ? UiText.Format("ProfileEditFromBaseValue", value, b) : UiText.Format("ProfileEditFromBase", b);
    }

    private void AddField(string label, string value, Action<string> set, Func<string> hint) =>
        AddLabeled(label, Box(label, value, set, FieldWidth), hint);

    private void AddLabeled(string label, Control field, Func<string> hint)
    {
        Ui.Name(field, label);
        var block = Ui.Text("", 12, opacity: 0.7, margin: new Thickness(0, 4, 0, 0));
        var panel = Ui.Labeled(label, field);
        panel.Children.Add(block);
        _hints.Add((field, block, hint));
        _form.Children.Add(panel);
    }

    private TextBox Box(string name, string value, Action<string> set, double width) => Ui.Field(name, value, text =>
    {
        set(text);
        _run.Touched();
    }, width);

    /// <summary>An app of the profile: a box to keep it, its repository and its branch.</summary>
    private Border AppRow(ProfileEditApp app)
    {
        var addresses = Addresses(app, UiText.Format("ProfileEditRepoFor", app.Name), UiText.Format("ProfileBranchFor", app.Name));
        // a text block, because a check box reads "_" in a plain label as an access key and app names have one
        var keep = new CheckBox { Content = Ui.Text(app.Name, 14, FontWeights.SemiBold), IsChecked = true, Margin = new Thickness(0, 0, 0, 8) };
        Ui.Name(keep, UiText.Format("ProfileKeepName", app.Name), UiText.Format("ProfileEditKeepHelp", app.Name));
        keep.Click += (_, _) =>
        {
            app.Dropped = keep.IsChecked != true;
            addresses.IsEnabled = !app.Dropped;
            _run.Touched();
        };
        var panel = new StackPanel();
        panel.Children.Add(keep);
        panel.Children.Add(addresses);
        return Ui.CardOf(panel);
    }

    /// <summary>A new app: its name too, and Remove. The number keeps the names of two new rows apart for a screen reader.</summary>
    private void AddAppRow(ProfileEditForm form)
    {
        var app = form.AddApp();
        var number = ++_added;
        var name = Box(UiText.Format("ProfileEditNewAppName", number), "", t => app.Name = t, 260);
        var panel = new StackPanel();
        var card = Ui.CardOf(panel);
        var remove = Ui.Button(UiText.Get("ProfileEditRemoveApp"), () =>
        {
            form.RemoveAdded(app);
            _apps.Children.Remove(card);
            _addApp?.Focus();
            _run.Touched();
        }, UiText.Format("ProfileEditRemoveNewApp", number), minWidth: 0);
        remove.Margin = new Thickness(8, 0, 0, 0);
        var head = new StackPanel { Orientation = Orientation.Horizontal };
        head.Children.Add(name);
        head.Children.Add(remove);
        panel.Children.Add(Ui.Labeled(UiText.Get("ProfileEditAppName"), head));
        panel.Children.Add(Addresses(app, UiText.Format("ProfileEditNewAppRepo", number), UiText.Format("ProfileEditNewAppBranch", number)));
        _apps.Children.Add(card);
        FocusSoon(name);
        _run.Touched();
    }

    private StackPanel Addresses(ProfileEditApp app, string repoName, string branchName)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        var branch = Labeled(UiText.Get("ProfileEditBranch"), Box(branchName, app.Branch, t => app.Branch = t, 150));
        branch.Margin = new Thickness(8, 0, 0, 0);
        row.Children.Add(Labeled(UiText.Get("ProfileEditRepo"), Box(repoName, app.Repo, t => app.Repo = t, 390)));
        row.Children.Add(branch);
        return row;

        static StackPanel Labeled(string label, TextBox box)
        {
            var panel = new StackPanel();
            panel.Children.Add(Ui.Caption(label));
            panel.Children.Add(box);
            return panel;
        }
    }

    // --- review, done ---

    private void DrawReview(ProfileEditPlan plan)
    {
        var saving = _run.Phase == ProfileRunPhase.Running;
        var warnings = Warnings(plan);
        if (saving) Busy(UiText.Get("ProfileEditSaving"));
        if (plan.Unchanged) Headline(UiText.Get("ProfileNothingToChange"), UiText.Get("ProfileEditSame"));
        else
        {
            var title = plan.Creates ? UiText.Format("ProfileEditReviewNew", plan.Target) : UiText.Format("ProfileEditReviewTitle", plan.Target);
            Headline(title, plan.File);
            foreach (var warning in warnings) Ui.Announce(Line(warning, brush: Ui.StepBrush(InstallStepStatus.Warning)));
            DrawChanges(plan);
            if (!_run.CanSave && !saving) Failure(UiText.Get("ProfileEditNoDigest"));
        }
        Bar(UiText.Get("ProfileEditBack"), _run.Back, enabled: !saving, left: true);
        Bar(plan.Unchanged ? UiText.Get("ProfileClose") : UiText.Get("Cancel"), () => End(false), cancel: true, enabled: !saving);
        if (!plan.Unchanged) Bar(UiText.Get("ProfileEditSave"), () => _run.SaveAsync().Forget(), primary: true, enabled: _run.CanSave, isDefault: false);
        // Back has the focus and Save is the button that counts: a screen reader reads the warnings with both
        foreach (var label in new[] { UiText.Get("ProfileEditBack"), UiText.Get("ProfileEditSave") }.Where(ButtonLabels.Contains))
            AutomationProperties.SetHelpText(BarButton(label), string.Join(" ", warnings));
    }

    /// <summary>What the person should know before Save, first in the review. The CLI's own warnings say it when a comment goes.</summary>
    private static List<string> Warnings(ProfileEditPlan plan)
    {
        var warnings = plan.Warnings.Select(ProfileEditText.Sentence).ToList();
        if (plan.CommentsDropped && warnings.Count == 0) warnings.Add(UiText.Get("ProfileEditCommentsDropped"));
        if (plan.NewOwners.Count > 0) warnings.Add(UiText.Format("ProfileEditNewOwners", string.Join(", ", plan.NewOwners)));
        return warnings;
    }

    private void DrawChanges(ProfileEditPlan plan)
    {
        if (plan.Base.Length > 0) Line(UiText.Format("ProfileLineBase", plan.Base));
        foreach (var change in plan.Changes) Line(change.Line);
        foreach (var app in plan.Apps.Where(a => !a.IsUnchanged)) DrawApp(app);
        if (plan.Apps.Where(a => a.IsUnchanged).Select(a => a.Name).ToList() is { Count: > 0 } same)
            Line(UiText.Format("ProfileEditAppsSame", string.Join(", ", same)), 12, 0.8);
        if (plan.RunsCodeFrom.Count > 0) Line(UiText.Format("ProfileEditRunsCode", string.Join(", ", plan.RunsCodeFrom)), margin: new Thickness(0, 8, 0, 6));
        Note(UiText.Get("ProfileEditReviewNote"));
    }

    private void DrawApp(ProfilePlanApp app)
    {
        var address = UiText.Format("ProfileAppAtBranch", app.Repo, app.Branch);
        Line(app.Change switch
        {
            "added" => UiText.Format("ProfileEditAppAdded", app.Name, address),
            "dropped" => UiText.Format("ProfileEditAppDropped", app.Name),
            _ => UiText.Format("ProfileEditAppChanged", app.Name, address),
        });
        if (app.Change is "added" or "dropped") return;
        if (app.FromRepo is { Length: > 0 } || app.FromBranch is { Length: > 0 })
            Line(UiText.Format("ProfileEditAppWas", UiText.Format("ProfileAppAtBranch", app.FromRepo ?? app.Repo, app.FromBranch ?? app.Branch)), 12, 0.8, margin: new Thickness(16, 0, 0, 6));
    }

    private void DrawDone(ProfileEditPlan plan)
    {
        Headline(UiText.Format("ProfileEditSaved", plan.Target), plan.Creates ? UiText.Format("ProfileAddedLine", plan.Target) : UiText.Format("ProfileEditSavedLine", plan.Target));
        if (plan.File.Length > 0) Bar(UiText.Get("ProfileShowInExplorer"), () => _reveal(plan.File), left: true);
        Bar(UiText.Get("ProfileDone"), () => End(true), primary: true);
    }
}

// --- check for profile updates ---

/// <summary>Check for Profile Updates: what the published table of the built in profiles changes, then store it.</summary>
internal sealed class RefreshProfilesSheet : SheetWindow
{
    private readonly ProfileRefreshRun _run;

    public RefreshProfilesSheet(ProfileRefreshRun run, ResolvedTheme theme, Window? owner)
        : base(UiText.Get("ProfileRefreshMenu"), UiText.Get("ProfileRefreshLine"), theme, owner)
    {
        _run = run;
        BusyWhen(() => run.Phase == ProfileRunPhase.Running);
        run.Changed += Draw;
        Draw();
    }

    internal ProfileRefreshRun Run => _run;

    private void Draw() => Redraw(() =>
    {
        switch (_run.Phase)
        {
            case ProfileRunPhase.Idle:
            case ProfileRunPhase.Loading:
                Busy(UiText.Get("ProfileRefreshReading"));
                Bar(UiText.Get("Cancel"), () => End(false), cancel: true);
                return;
            case ProfileRunPhase.Failed:
                Failure(_run.Error ?? "");
                Bar(UiText.Get("ProfileCheckAgain"), () => _run.LoadAsync().Forget(), left: true);
                Bar(UiText.Get("ProfileClose"), () => End(false), primary: true, cancel: true);
                return;
            case ProfileRunPhase.Done:
                Headline(UiText.Get("ProfileRefreshDone"), UiText.Get("ProfileRefreshDoneLine"));
                Warnings();
                Bar(UiText.Get("ProfileDone"), () => End(true), primary: true);
                return;
        }
        if (_run.Plan is not { } plan) return;
        if (_run.Error is { } refused) Ui.Announce(Line(refused, brush: Ui.CriticalBrush));
        if (!_run.HasUpdate)
        {
            Headline(UiText.Get("ProfileRefreshCurrent"), plan.DataDate is { Length: > 0 } date ? UiText.Format("ProfileRefreshDate", date) : null);
            Warnings();
            Bar(UiText.Get("ProfileClose"), () => End(false), primary: true, cancel: true);
            return;
        }
        var running = _run.Phase == ProfileRunPhase.Running;
        if (running) Busy(UiText.Get("ProfileUpdating"));
        Warnings();
        Changes(plan);
        if (!running && !_run.CanApply) Failure(UiText.Get("ProfileEditNoDigest"));
        Note(UiText.Get("ProfileRefreshNote"));
        Bar(UiText.Get("Cancel"), () => End(false), cancel: true, enabled: !running);
        Bar(UiText.Get("ProfileRefreshApply"), () => _run.ApplyAsync().Forget(), primary: true, enabled: _run.CanApply,
            isDefault: _run.Error is null); // after a refusal the plan is a new one: a held Enter must not store it unread
    });

    private void Warnings()
    {
        foreach (var warning in _run.Plan?.Warnings ?? []) Ui.Announce(Line(ProfileEditText.Sentence(warning), brush: Ui.StepBrush(InstallStepStatus.Warning)));
    }

    private void Changes(ProfileRefresh refresh)
    {
        foreach (var profile in refresh.Changes.GroupBy(c => c.Profile))
        {
            Line(profile.Key, 14, margin: new Thickness(0, 4, 0, 4)).FontWeight = FontWeights.SemiBold;
            foreach (var change in profile) Line(change.Change.Line);
        }
    }
}
