namespace BenchBar.Tray.Core;

/// <summary>
/// Edit and Customize: read the profile, let the person fill the form, show the CLI's plan, then save exactly that plan. The flags are
/// taken once, when the review starts, and the save sends the same ones with the plan's digest. The tray never writes the file.
/// </summary>
public sealed class ProfileEditRun : ProfileRun
{
    private readonly ProfileInfo _profile;
    private readonly IReadOnlyList<ProfileInfo> _all;
    private ProfileDetails? _details;
    private IReadOnlyList<string> _reviewed = [];

    public ProfileEditRun(ICliClient cli, IWslHost wsl, ProfileInfo profile, IReadOnlyList<ProfileInfo> all) : base(cli, wsl)
    {
        _profile = profile;
        _all = all;
    }

    public string Name => _profile.Name;

    /// <summary>The changes go into a new profile. The list says it first, then <c>profile show</c>.</summary>
    public bool Customizes => Form?.NeedsName ?? !_profile.IsEditable;

    public bool IsBuiltIn => !_profile.IsTeam;

    /// <summary>Null until the profile was read.</summary>
    public ProfileEditForm? Form { get; private set; }

    /// <summary>False when the CLI did not say which apps the profile has: the form says so, and only adding works.</summary>
    public bool AppsKnown { get; private set; } = true;

    public ProfileEditPlan? Plan { get; private set; }

    public bool IsReview => Phase == ProfileRunPhase.Ready && Plan is not null;

    public bool IsForm => Form is not null && Plan is null && Phase is ProfileRunPhase.Ready or ProfileRunPhase.Loading;

    public bool CanReview => Phase == ProfileRunPhase.Ready && Plan is null && Form is { } form && form.Problem() is null;

    /// <summary>Without a digest the CLI could not tell that the file changed since the review, so there is no save.</summary>
    public bool CanSave => IsReview && Plan is { Unchanged: false } plan && ExpectArgs(plan.Digest).Length > 0;

    /// <summary>The names the base can have: the built in profiles, and the base the file names now.</summary>
    public IReadOnlyList<string> Bases => _all.Where(p => !p.IsTeam).Select(p => p.Name)
        .Concat(Form is { Base.Length: > 0 } form ? [form.Base] : []).Distinct().ToList();

    /// <summary>Why the profile itself cannot be changed, for the form; null when it can.</summary>
    public string? BlockedText => !Customizes ? null : (_details?.EditBlockedReason ?? _profile.EditBlockedReason ?? DefaultReason()) switch
    {
        "built_in" => UiText.Get("ProfileEditBlockedBuiltIn"),
        "imported" => UiText.Get("ProfileEditBlockedImported"),
        "subscribed" => UiText.Format("ProfileEditBlockedSubscribed", _profile.Subscription is { Repo.Length: > 0 } s ? ProfileInfo.ShortRepo(s.Repo) : UiText.Get("ProfileItsRepo")),
        "path" => UiText.Get("ProfileEditBlockedPath"),
        _ => UiText.Get("ProfileEditBlockedOther"),
    };

    private string? DefaultReason() => _profile.Origin switch
    {
        ProfileOrigin.Builtin => "built_in",
        ProfileOrigin.Imported => "imported",
        ProfileOrigin.Subscribed => "subscribed",
        ProfileOrigin.Path => "path",
        _ => null,
    };

    // what an empty field gives: the base that is picked now, as the profile list has it, else what the CLI said about the base in the file
    public string DefaultNode => PickedBase?.Node ?? FileBase(_details?.DefaultNode);

    public string DefaultPython => PickedBase?.Python ?? FileBase(_details?.DefaultPython);

    public string DefaultFrappeBranch => PickedBase?.FrappeBranch ?? "";

    private ProfileInfo? PickedBase => _all.FirstOrDefault(p => !p.IsTeam && p.Name == Form?.Base);

    private string FileBase(string? value) => Form?.Base == OriginalValues().Base ? value ?? "" : "";

    /// <summary>A built in profile is its own base: <c>--as</c> writes a profile based on it.</summary>
    private ProfileValues OriginalValues()
    {
        var values = _details?.Values ?? ProfileValues.Empty;
        return IsBuiltIn ? values with { Base = Name } : values;
    }

    // --- the exact calls ---

    public static string[] ShowArgs(string name) => ["profile", "show", name, "--json"];

    public static string[] PlanArgs(string name, IEnumerable<string> flags) => ["profile", "edit", name, .. flags, "--plan", "--json"];

    public static string[] SaveArgs(string name, IEnumerable<string> flags, string? digest) => ["profile", "edit", name, .. flags, .. ExpectArgs(digest), "--yes", "--json"];

    // --- the steps ---

    public async Task LoadAsync(CancellationToken ct = default)
    {
        if (IsBusy) return;
        Phase = ProfileRunPhase.Loading;
        Error = null;
        Raise();
        var result = await Cli.RunJsonAsync(ShowArgs(Name), null, CliTimeouts.Read, ProfileDetails.Parse, ct).ConfigureAwait(true);
        if (result.Value is not { } details || !result.Ok)
        {
            Fail(Why(result));
            return;
        }
        _details = details;
        var needsName = !(details.Editable ?? _profile.IsEditable);
        var apps = details.Apps ?? await AppsFromPlanAsync(needsName, ct).ConfigureAwait(true);
        AppsKnown = apps is not null;
        Form = new ProfileEditForm(OriginalValues(), apps ?? [], needsName, _all.Select(p => p.Name));
        Phase = ProfileRunPhase.Ready;
        Raise();
    }

    /// <summary>
    /// The apps when <c>profile show</c> does not list them: a plan with no change names every app. It needs a profile that can be edited
    /// in place, because another one is refused without a new name. A built in profile has none.
    /// </summary>
    private async Task<IReadOnlyList<ProfilePlanApp>?> AppsFromPlanAsync(bool needsName, CancellationToken ct)
    {
        if (IsBuiltIn) return [];
        if (needsName) return null;
        var result = await Cli.RunJsonAsync(PlanArgs(Name, []), null, CliTimeouts.Plan, ProfileEditPlan.Parse, ct).ConfigureAwait(true);
        return result.Ok ? result.Value!.Apps : null;
    }

    public void Touched() => Raise();

    public async Task ReviewAsync(CancellationToken ct = default)
    {
        if (!CanReview || Form is not { } form) return;
        _reviewed = form.Arguments();
        Phase = ProfileRunPhase.Loading;
        Error = null;
        Raise();
        var result = await Cli.RunJsonAsync(PlanArgs(Name, _reviewed), null, CliTimeouts.Plan, ProfileEditPlan.Parse, ct).ConfigureAwait(true);
        if (result.Value is not { } plan || !result.Ok)
        {
            BackWith(Why(result));
            return;
        }
        Plan = plan;
        Phase = ProfileRunPhase.Ready;
        Raise();
    }

    /// <summary>From the review back to the form, with everything the person typed.</summary>
    public void Back()
    {
        if (IsReview) BackWith(null);
    }

    public async Task SaveAsync(CancellationToken ct = default)
    {
        if (!CanSave || Plan is not { } plan) return;
        Phase = ProfileRunPhase.Running;
        Error = null;
        Raise();
        var result = await Cli.RunJsonAsync(SaveArgs(Name, _reviewed, plan.Digest), null, CliTimeouts.Plan, ProfileEditResult.Parse, ct).ConfigureAwait(true);
        if (result.Value is not { } saved || !result.Ok || saved.Applied == false)
        {
            // the plan may be out of date now (the file changed): the form stays, and a new review reads the file again
            BackWith(Why(result) ?? UiText.Get("ProfileEditNotSaved"));
            return;
        }
        Phase = ProfileRunPhase.Done;
        Raise();
    }

    private void BackWith(string? error)
    {
        Plan = null;
        Error = error;
        Phase = ProfileRunPhase.Ready;
        Raise();
    }

    private static string? Why<T>(CliResult<T> result) => result.Done?.Explained ?? result.Error;
}

/// <summary>Check for Profile Updates: what the published table of built in profiles changes, then store it.</summary>
public sealed class ProfileRefreshRun : ProfileRun
{
    public ProfileRefreshRun(ICliClient cli, IWslHost wsl) : base(cli, wsl) { }

    public ProfileRefresh? Plan { get; private set; }

    public ProfileRefresh? Result { get; private set; }

    public bool CanApply => Phase == ProfileRunPhase.Ready && Plan is { Status: ProfileRefreshStatus.Available };

    /// <summary>The refresh has no digest, so the table may have changed after the review: true when what was stored is not what was shown.</summary>
    public bool StoredOtherChanges => Result is { Changes.Count: > 0 } r && Plan is { } p && !r.Changes.SequenceEqual(p.Changes);

    public static string[] PlanArgs() => ["profile", "refresh", "--plan", "--json"];

    public static string[] ApplyArgs() => ["profile", "refresh", "--yes", "--json"];

    public async Task LoadAsync(CancellationToken ct = default)
    {
        if (IsBusy) return;
        if (await AskAsync(PlanArgs(), ProfileRunPhase.Loading, ct).ConfigureAwait(true) is not { } plan) return;
        Plan = plan;
        Phase = ProfileRunPhase.Ready;
        Raise();
    }

    public async Task ApplyAsync(CancellationToken ct = default)
    {
        if (!CanApply) return;
        if (await AskAsync(ApplyArgs(), ProfileRunPhase.Running, ct).ConfigureAwait(true) is not { } result) return;
        if (result.Status == ProfileRefreshStatus.Available)
        {
            Fail(UiText.Get("ProfileRefreshNotStored"));
            return;
        }
        Result = result;
        Phase = ProfileRunPhase.Done;
        Raise();
    }

    /// <summary>One call; null when it failed, and then the phase and the error say so.</summary>
    private async Task<ProfileRefresh?> AskAsync(string[] args, ProfileRunPhase busy, CancellationToken ct)
    {
        Phase = busy;
        Error = null;
        Raise();
        var result = await Cli.RunJsonAsync(args, null, CliTimeouts.Plan, ProfileRefresh.Parse, ct).ConfigureAwait(true);
        // offline and invalid come with a document, whatever the exit code is, and that document says more than the exit code
        var problem = result.Value?.Problem ?? (result.Ok ? null : result.Done?.Explained ?? result.Error ?? UiText.Get("ProfileCommandFailed"));
        if (problem is null) return result.Value;
        Fail(problem);
        return null;
    }
}
