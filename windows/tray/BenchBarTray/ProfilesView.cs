using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using BenchBar.Tray.Core;

namespace BenchBar.Tray;

/// <summary>
/// The Team Profiles pane (macos ProfilesPane). A team profile is a file in the distro (or in a team's config repository), never part
/// of BenchBar: one is created from an existing bench, read only, imported from a file or link, or comes from a subscribed repository.
/// Nothing on this page installs an app. It is not about one bench, so it gets no bench context.
/// </summary>
internal sealed class ProfilesView : UserControl
{
    private readonly PageServices _services;
    private readonly IWslHost _wsl;
    private readonly ProfilesModel _model;
    private readonly StackPanel _body = new();
    private readonly Button _addButton;
    private string? _notice;
    private CommandCatalogue? _commands;

    public ProfilesView(PageServices services)
        : this(services, new WslHost(new SystemProcessRunner(), () => DistroName.Resolve(TrayConfig.Load().Distro)))
    {
    }

    /// <summary>For tests: a fake WSL.</summary>
    internal ProfilesView(PageServices services, IWslHost wsl)
    {
        _services = services;
        _wsl = wsl;
        _model = new ProfilesModel(services.Cli);
        Confirm = (title, message) => MessageBox.Show(services.Owner(), message, title, MessageBoxButton.YesNo, MessageBoxImage.Warning, MessageBoxResult.No) == MessageBoxResult.Yes;
        var root = new StackPanel { MaxWidth = 760, HorizontalAlignment = HorizontalAlignment.Left };
        root.Children.Add(Ui.Title(UiText.Get("ProfileTitle")));
        root.Children.Add(Ui.Text(UiText.Get("ProfileIntro"), 14, opacity: 0.75, margin: new Thickness(0, 6, 0, 12)));
        _addButton = Ui.Button(UiText.Get("ProfileAdd"), ShowAddMenu, UiText.Get("ProfileAdd"), primary: false, minWidth: 0);
        _addButton.HorizontalAlignment = HorizontalAlignment.Left;
        _addButton.Margin = new Thickness(0, 0, 0, 12);
        root.Children.Add(_addButton);
        root.Children.Add(_body);
        Content = root;
        Ui.Name(this, UiText.Get("ProfileTitle"));

        AllowDrop = true;
        Drop += (_, e) =>
        {
            if (e.Data.GetData(DataFormats.FileDrop) is string[] files && files.FirstOrDefault(f => f.EndsWith(".toml", StringComparison.OrdinalIgnoreCase)) is { } file)
                Import(file, autoReview: true);
        };

        _model.Changed += Render;
        Render();
    }

    public PageServices Services => _services;

    internal ProfilesModel Model => _model;

    // --- seams; the defaults are the real dialogs ---

    /// <summary>Shows a sheet and returns when it closes. A test records it and does not show it.</summary>
    internal Action<SheetWindow> ShowSheet { get; set; } = sheet => sheet.ShowDialog();

    internal Func<string?> PickImportFile { get; set; } = () =>
    {
        var dialog = new Microsoft.Win32.OpenFileDialog { Title = UiText.Get("ProfileChooseTitle"), Filter = UiText.Get("ProfileOpenFilter") };
        return dialog.ShowDialog() == true ? dialog.FileName : null;
    };

    internal Func<string, string?> PickExportFile { get; set; } = suggested =>
    {
        var dialog = new Microsoft.Win32.SaveFileDialog { Title = UiText.Get("ProfileSaveTitle"), FileName = suggested, DefaultExt = ".toml", Filter = UiText.Get("ProfileSaveFilter") };
        return dialog.ShowDialog() == true ? dialog.FileName : null;
    };

    /// <summary>Asks title and message; true when the person confirmed.</summary>
    internal Func<string, string, bool> Confirm { get; set; } = null!; // set in the constructor: the box needs the owner window

    /// <summary>Opens Explorer on a Windows path (<c>explorer.exe /select,PATH</c>).</summary>
    internal Action<string> RevealWindowsPath { get; set; } = path =>
    {
        try
        {
            var info = new ProcessStartInfo("explorer.exe") { UseShellExecute = false };
            info.ArgumentList.Add("/select," + path);
            Process.Start(info)?.Dispose();
        }
        catch (Exception ex) when (ex is System.ComponentModel.Win32Exception or InvalidOperationException)
        {
            // Explorer is always there; nothing to say if it is not
        }
    };

    internal Func<string?> Distro { get; set; } = () => DistroName.Resolve(TrayConfig.Load().Distro);

    /// <summary>Called each time the pane is selected in the sidebar (reads the profiles here, not in the constructor).</summary>
    public void OnShown()
    {
        _model.LoadAsync().Forget();
        LoadCommandsAsync().Forget();
    }

    /// <summary>Asks once what the CLI can do. Until it said so, and with an older CLI, Edit, Customize and Check for Profile Updates are not offered.</summary>
    internal async Task LoadCommandsAsync()
    {
        if (_commands is not null) return;
        _commands = await _services.Commands.GetAsync().ConfigureAwait(true);
        if (CanEditProfiles) Render(); // a built in profile gets its menu now
    }

    private bool CanEditProfiles => _commands?.Has("profile edit") == true;

    private bool CanRefreshProfiles => _commands?.Has("profile refresh") == true;

    // --- the Add Profile menu ---

    /// <summary>The three ways to add a profile (Create from Bench needs a bench to read), then the check for newer built in profiles.</summary>
    internal ContextMenu BuildAddMenu()
    {
        var menu = new ContextMenu { PlacementTarget = _addButton, Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom };
        Ui.Name(menu, UiText.Get("ProfileAdd"));
        var create = new MenuItem { Header = UiText.Get("ProfileCreateMenu"), IsEnabled = _model.Benches.Count > 0 };
        create.Click += (_, _) => CreateFromBench();
        var import = new MenuItem { Header = UiText.Get("ProfileImportMenu") };
        import.Click += (_, _) => Import();
        var subscribe = new MenuItem { Header = UiText.Get("ProfileSubscribeMenu") };
        subscribe.Click += (_, _) => Subscribe();
        menu.Items.Add(create);
        menu.Items.Add(import);
        menu.Items.Add(subscribe);
        if (CanRefreshProfiles)
        {
            var refresh = new MenuItem { Header = UiText.Get("ProfileRefreshMenu") };
            refresh.Click += (_, _) => CheckForUpdates();
            menu.Items.Add(new Separator());
            menu.Items.Add(refresh);
        }
        return menu;
    }

    private void ShowAddMenu() => BuildAddMenu().IsOpen = true;

    internal void CreateFromBench()
    {
        if (_model.Benches.Count == 0) return;
        var sheet = new CreateProfileSheet(_model.Benches, _services.Theme(), _services.Owner());
        ShowSheet(sheet);
        if (sheet.Accepted && sheet.SelectedBenchPath is { } bench && ProfileName.IsValid(sheet.ProfileNameText.Trim()))
            _model.CreateAsync(sheet.ProfileNameText.Trim(), bench).Forget();
    }

    /// <summary>
    /// A <c>benchbar://profile/...</c> link: the Import or Subscribe sheet with the address filled in. The sheet waits for the click: the
    /// link itself fetches nothing and installs nothing.
    /// </summary>
    internal void OpenFromLink(ProfileLinkKind kind, string address)
    {
        if (kind == ProfileLinkKind.Import) Import(address);
        else Subscribe(address);
    }

    internal ImportProfileSheet Import(string source = "", bool autoReview = false)
    {
        var run = new ProfileImportRun(_services.Cli, _wsl, source);
        var sheet = new ImportProfileSheet(run, _services.Theme(), _services.Owner(), PickImportFile, RevealLinuxPath, autoReview);
        ShowSheet(sheet);
        _model.ReloadAsync().Forget();
        return sheet;
    }

    internal SubscribeProfilesSheet Subscribe(string repo = "")
    {
        var run = new ProfileSubscribeRun(_services.Cli, _wsl, repo);
        var sheet = new SubscribeProfilesSheet(run, _services.Theme(), _services.Owner(), RevealLinuxPath);
        ShowSheet(sheet);
        _model.ReloadAsync().Forget();
        return sheet;
    }

    internal RefreshProfilesSheet CheckForUpdates()
    {
        var run = new ProfileRefreshRun(_services.Cli, _wsl);
        var sheet = new RefreshProfilesSheet(run, _services.Theme(), _services.Owner());
        run.LoadAsync().Forget();
        ShowSheet(sheet);
        _model.ReloadAsync().Forget();
        return sheet;
    }

    // --- per profile ---

    /// <summary>Edit, or Customize for a profile that is not the person's own file.</summary>
    internal EditProfileSheet Edit(ProfileInfo profile)
    {
        var run = new ProfileEditRun(_services.Cli, _wsl, profile, _model.Profiles);
        var sheet = new EditProfileSheet(run, _services.Theme(), _services.Owner(), RevealLinuxPath);
        run.LoadAsync().Forget();
        ShowSheet(sheet);
        _model.ReloadAsync().Forget();
        return sheet;
    }

    internal ExportProfileSheet Export(ProfileInfo profile)
    {
        var run = new ProfileExportRun(_services.Cli, _wsl, profile.Name);
        var sheet = new ExportProfileSheet(run, _services.Theme(), _services.Owner(), PickExportFile, RevealWindowsOrLinux, _services.CopyText);
        run.LoadAsync().Forget();
        ShowSheet(sheet);
        return sheet;
    }

    internal UpdateProfileSheet Update(ProfileInfo profile)
    {
        var run = new ProfileUpdateRun(_services.Cli, _wsl, profile.Name);
        var sheet = new UpdateProfileSheet(run, _services.Theme(), _services.Owner());
        run.LoadAsync().Forget();
        ShowSheet(sheet);
        _model.ReloadAsync().Forget();
        return sheet;
    }

    internal CheckAccessSheet CheckAccess(ProfileInfo profile)
    {
        var run = new ProfileCheckRun(_services.Cli, _wsl, profile.Name);
        var sheet = new CheckAccessSheet(run, _services.Theme(), _services.Owner());
        run.LoadAsync().Forget();
        ShowSheet(sheet);
        return sheet;
    }

    /// <summary>Show in Explorer: the profile's file inside the distro, as <c>\\wsl.localhost\DISTRO\...</c>.</summary>
    internal void ShowInExplorer(ProfileInfo profile) => RevealLinuxPath(profile.File);

    private void RevealLinuxPath(string linuxPath)
    {
        if (Distro() is not { Length: > 0 } distro)
        {
            _notice = UiText.Get("ProfileNoDistro");
            Render();
            return;
        }
        RevealWindowsPath(WslPaths.ToWindows(distro, linuxPath, WslPaths.PathExists));
    }

    /// <summary>The export result is the Windows path the person chose; an import or subscription result is a Linux path.</summary>
    private void RevealWindowsOrLinux(string path)
    {
        if (WslPaths.IsWindowsPath(path)) RevealWindowsPath(path);
        else RevealLinuxPath(path);
    }

    /// <summary>Remove: asks first, then <c>profile remove NAME --yes --json</c>. The file is moved aside, never deleted.</summary>
    internal async Task RemoveAsync(ProfileInfo profile)
    {
        if (_model.IsRemoving || !Confirm(ProfilesModel.RemoveTitle(profile), _model.RemoveMessage(profile))) return;
        await _model.RemoveAsync(profile);
        _services.RefreshNow();
    }

    // --- drawing ---

    /// <summary>Every line of text in the body, in order (for tests).</summary>
    internal IReadOnlyList<string> Lines { get; private set; } = [];

    /// <summary>The labels of the buttons in the body, in order (for tests).</summary>
    internal IReadOnlyList<string> ButtonLabels { get; private set; } = [];

    private void Render()
    {
        var lines = new List<string>();
        var buttons = new List<string>();
        var focused = Ui.FocusedName(_body);
        _body.Children.Clear();

        void Line(string text, double size = 14, double opacity = 1, Brush? brush = null, Thickness? margin = null)
        {
            var block = Ui.Text(text, size, null, opacity, margin ?? new Thickness(0, 0, 0, 6));
            if (brush is not null) block.Foreground = brush;
            _body.Children.Add(block);
            lines.Add(text);
        }

        if (_notice is { } notice) Line(notice, 13, brush: Ui.CriticalBrush);
        if (_model.ActionError is { } actionError) Line(actionError, 13, brush: Ui.CriticalBrush);
        if (_model.Message is { } message) Line(message, 13, 0.85);

        if (!_model.HasLoaded && _model.IsLoading)
        {
            Line(UiText.Get("ProfileReading"), 14, 0.8);
        }
        else if (_model.Profiles.Count == 0 && _model.Error is { } error)
        {
            AddEmpty(UiText.Get("ProfileReadFailedTitle"), error, UiText.Get("ProfileTryAgain"), () => _model.LoadAsync().Forget(), lines, buttons);
        }
        else
        {
            var listTitle = UiText.Get("ProfileList");
            _body.Children.Add(Ui.Text(listTitle, 16, FontWeights.SemiBold, margin: new Thickness(0, 4, 0, 6)));
            lines.Add(listTitle);
            foreach (var profile in _model.Profiles) _body.Children.Add(Row(profile, lines, buttons));
            if (_model.HasLoaded && _model.Profiles.Count > 0 && !_model.HasTeamProfile)
            {
                AddEmpty(UiText.Get("ProfileOnlyBuiltIn"),
                    UiText.Get("ProfileOnlyBuiltInLine"),
                    UiText.Get("ProfileImportMenu"), () => Import(), lines, buttons);
            }
            if (_model.Error is { } listError) Line(listError, 12, brush: Ui.CriticalBrush);
        }

        Line(UiText.Get("ProfileFooter"),
            12, 0.7, margin: new Thickness(0, 14, 0, 0));
        Lines = lines;
        ButtonLabels = buttons;
        Ui.RestoreFocus(_body, focused);
    }

    private void AddEmpty(string title, string line, string actionLabel, Action action, List<string> lines, List<string> buttons)
    {
        var panel = new StackPanel { Margin = new Thickness(0, 20, 0, 8) };
        panel.Children.Add(Ui.Text(title, 18, FontWeights.SemiBold));
        panel.Children.Add(Ui.Text(line, 14, opacity: 0.75, margin: new Thickness(0, 6, 0, 12)));
        var button = Ui.Button(actionLabel, action, actionLabel, primary: true, minWidth: 0);
        button.HorizontalAlignment = HorizontalAlignment.Left;
        panel.Children.Add(button);
        _body.Children.Add(panel);
        lines.Add(title);
        lines.Add(line);
        buttons.Add(actionLabel);
    }

    private UIElement Row(ProfileInfo profile, List<string> lines, List<string> buttons)
    {
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        var icon = Ui.Text(profile.IsTeam ? "◆" : "▢", 14, margin: new Thickness(2, 2, 12, 0));
        icon.Foreground = profile.Valid ? Ui.StepBrush(InstallStepStatus.Running) : Ui.StepBrush(InstallStepStatus.Failed);
        Ui.Name(icon, (profile.IsTeam ? UiText.Get("ProfileTeamName") : UiText.Get("ProfileBuiltInName")));
        grid.Children.Add(icon);

        var text = new StackPanel();
        Grid.SetColumn(text, 1);
        var head = new WrapPanel();
        head.Children.Add(Ui.Text(profile.Name, 15, FontWeights.SemiBold, margin: new Thickness(0, 0, 8, 0)));
        lines.Add(profile.Name);
        void Tag(string tag, bool warn = false)
        {
            var block = Ui.Caption(tag);
            block.Margin = new Thickness(0, 3, 8, 0);
            if (warn) block.Foreground = Ui.StepBrush(InstallStepStatus.Warning);
            head.Children.Add(block);
            lines.Add(tag);
        }
        Tag(profile.OriginText);
        if (profile.Base is { } b) Tag(UiText.Format("ProfileBasedOn", b));
        if (profile.Subscription?.OutdatedText is { } outdated) Tag(outdated, warn: true);
        text.Children.Add(head);
        void Sub(string value, Brush? brush = null)
        {
            var block = Ui.Caption(value);
            if (brush is not null) block.Foreground = brush;
            text.Children.Add(block);
            lines.Add(value);
        }
        if (profile.Label is { Length: > 0 } label) Sub(label);
        if (profile.Error is { Length: > 0 } error) Sub(error, Ui.StepBrush(InstallStepStatus.Failed));
        if (profile.ShadowedBy is { Length: > 0 } winner)
            Sub(UiText.Format("ProfileNotUsed", winner), Ui.StepBrush(InstallStepStatus.Warning));
        if (profile.IsTeam) Sub(profile.SourceUrl ?? profile.File);
        grid.Children.Add(text);

        if (profile.IsTeam || (CanEditProfiles && profile.CanEditOrCustomize))
        {
            var actions = UiText.Get("ProfileActions");
            var more = Ui.Button(actions, () => { }, UiText.Format("ProfileActionsName", profile.Name), minWidth: 0);
            more.Margin = new Thickness(12, 0, 0, 0);
            more.VerticalAlignment = VerticalAlignment.Top;
            more.Click += (_, _) =>
            {
                var menu = BuildProfileMenu(profile);
                menu.PlacementTarget = more;
                menu.IsOpen = true;
            };
            Grid.SetColumn(more, 2);
            grid.Children.Add(more);
            buttons.Add(actions);
        }
        return Ui.CardOf(grid, new Thickness(0, 0, 0, 6));
    }

    /// <summary>Edit or Customize, Export, Update, Check Access, Show in Explorer, Remove: the ones that apply to this profile. A built in one has only Customize.</summary>
    internal ContextMenu BuildProfileMenu(ProfileInfo profile)
    {
        var menu = new ContextMenu { Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom };
        Ui.Name(menu, UiText.Format("ProfileActionsName", profile.Name));
        MenuItem Item(string header, Action click, bool enabled = true)
        {
            var item = new MenuItem { Header = header, IsEnabled = enabled };
            item.Click += (_, _) => click();
            menu.Items.Add(item);
            return item;
        }
        // the row of a file that does not parse, or that another one hides, says so: there is nothing to edit
        if (CanEditProfiles && profile.CanEditOrCustomize) Item(profile.IsEditable ? UiText.Get("ProfileEditMenu") : UiText.Get("ProfileCustomizeMenu"), () => Edit(profile));
        if (!profile.IsTeam) return menu;
        Item(UiText.Get("ProfileExport"), () => Export(profile), profile.CanExport);
        if (profile.CanUpdate) Item(UiText.Get("ProfileUpdateMenu"), () => Update(profile));
        Item(UiText.Get("ProfileCheckAccess"), () => CheckAccess(profile), profile.CanCheck);
        Item(UiText.Get("ProfileShowInExplorer"), () => ShowInExplorer(profile));
        if (profile.CanRemove)
        {
            menu.Items.Add(new Separator());
            Item((profile.Origin == ProfileOrigin.Subscribed ? UiText.Get("ProfileRemoveSubscription") : UiText.Get("ProfileRemove")), () => RemoveAsync(profile).Forget(), !_model.IsRemoving);
        }
        return menu;
    }
}
