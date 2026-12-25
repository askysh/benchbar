using System.Globalization;
using System.Text.Json.Nodes;

namespace BenchBar.Tray.Core;

/// <summary>What a team profile's file sets, as text; <c>""</c> when the file does not set the key (<c>profile show NAME --json</c>, <c>values</c>).</summary>
public sealed record ProfileValues(string Base, string Description, string Site, string FrappeBranch, string ErpnextBranch, string Node, string Python)
{
    public static ProfileValues Empty { get; } = new("", "", "", "", "", "", "");

    public static ProfileValues Parse(JsonObject? o) => o is null ? Empty : new(ProfileEditJson.Text(o, "base"), ProfileEditJson.Text(o, "description"),
        ProfileEditJson.Text(o, "site"), ProfileEditJson.Text(o, "frappe_branch"), ProfileEditJson.Text(o, "erpnext_branch"),
        ProfileEditJson.Text(o, "node"), ProfileEditJson.Text(o, "python"));
}

/// <summary>Reads a value as text, whatever JSON type a CLI gave it (<c>"26"</c> or <c>26</c>), and lists without failing on an odd entry.</summary>
internal static class ProfileEditJson
{
    public static string Text(JsonObject o, string key) => o[key] is JsonValue v ? v.TryGetValue<string>(out var s) ? s : v.ToJsonString() : "";

    public static IEnumerable<JsonObject> Objects(JsonObject o, string key) => (o[key] as JsonArray ?? []).OfType<JsonObject>();
}

/// <summary>
/// One app of a profile, and in a plan what the edit does to it: <see cref="Change"/> is <c>unchanged</c>, <c>added</c>, <c>changed</c>
/// or <c>dropped</c>.
/// </summary>
public sealed record ProfilePlanApp(string Name, string Repo, string Branch, string Change, string? FromRepo, string? FromBranch)
{
    public bool IsUnchanged => Change == "unchanged";

    /// <summary>The apps of a document; null when it has no <c>apps</c> at all, which is not the same as a profile without apps.</summary>
    public static IReadOnlyList<ProfilePlanApp>? ParseAll(JsonObject o) => o["apps"] is not JsonArray ? null
        : ProfileEditJson.Objects(o, "apps").Where(a => ProfileEditJson.Text(a, "name").Length > 0)
            .Select(a => new ProfilePlanApp(ProfileEditJson.Text(a, "name"), ProfileEditJson.Text(a, "repo"), ProfileEditJson.Text(a, "branch"),
                JsonRead.Str(a, "change") ?? "unchanged", JsonRead.Str(a, "from_repo"), JsonRead.Str(a, "from_branch"))).ToList();
}

/// <summary><c>profile show NAME --json</c>: what the edit form starts from.</summary>
public sealed record ProfileDetails(string Name, bool? Editable, string? EditBlockedReason, ProfileValues Values, string DefaultNode, string DefaultPython,
    IReadOnlyList<ProfilePlanApp>? Apps)
{
    public static ProfileDetails Parse(JsonObject o)
    {
        if (JsonRead.Str(o, "error") is { Length: > 0 } error) throw new FormatException(error);
        if (o["values"] is not JsonObject values) throw new FormatException(UiText.Get("ProfileEditNoValues"));
        var defaults = o["defaults"] as JsonObject ?? [];
        return new ProfileDetails(JsonRead.Str(o, "name") ?? "", ProfileListJson.Flag(o, "editable"), JsonRead.Str(o, "edit_blocked_reason"),
            ProfileValues.Parse(values), ProfileEditJson.Text(defaults, "node"), ProfileEditJson.Text(defaults, "python"), ProfilePlanApp.ParseAll(o));
    }
}

public sealed record ProfileKeyChange(string Key, string From, string To)
{
    /// <summary>"Node: 24 to 26", "Site: acme.localhost (was not set)", "Site: not set any more (was acme.localhost)".</summary>
    public string Line => From.Length == 0 ? UiText.Format("ProfileEditChangeNew", Label, Shown(To))
        : To.Length == 0 ? UiText.Format("ProfileEditChangeGone", Label, Shown(From))
        : UiText.Format("ProfileEditChange", Label, Shown(From), Shown(To));

    /// <summary>The key in words. An edit also changes keys that are no field of the form; one this tray does not know is shown as it is.</summary>
    public string Label => Key switch
    {
        "base" => UiText.Get("ProfileEditBase"),
        "node" => UiText.Get("ProfileEditNode"),
        "python" => UiText.Get("ProfileEditPython"),
        "site" => UiText.Get("ProfileEditSite"),
        "description" => UiText.Get("ProfileEditDescription"),
        "frappe_branch" => UiText.Get("ProfileEditFrappe"),
        "erpnext_branch" => UiText.Get("ProfileEditErpnext"),
        "scheduler" => UiText.Get("ProfileKeyScheduler"),
        "schema" => UiText.Get("ProfileKeySchema"),
        "frappe_commit" => UiText.Format("ProfileKeyCommit", "Frappe"),
        "erpnext_commit" => UiText.Format("ProfileKeyCommit", "ERPNext"),
        "mariadb" => UiText.Get("ProfileKeyMariadb"),
        "label" => UiText.Get("ProfileKeyLabel"),
        "status" => UiText.Get("ProfileKeyStatus"),
        "support_end" => UiText.Get("ProfileKeySupportEnd"),
        "default" => UiText.Get("ProfileKeyDefault"),
        "mariadb_min" => UiText.Get("ProfileKeyMariadbMin"),
        "mariadb_max" => UiText.Get("ProfileKeyMariadbMax"),
        "bench_min" => UiText.Get("ProfileKeyBenchMin"),
        _ => AppOf(".commit") is { } pinned ? UiText.Format("ProfileKeyCommit", pinned)
            : AppOf(".access") is { } app ? UiText.Format("ProfileKeyAccess", app) : Key,
    };

    /// <summary>NAME of <c>apps.NAME.commit</c>; the name may have dots of its own.</summary>
    private string? AppOf(string end) => Key.StartsWith("apps.", StringComparison.Ordinal) && Key.EndsWith(end, StringComparison.Ordinal) && Key.Length > 5 + end.Length
        ? Key[5..^end.Length] : null;

    private string Shown(string value) => (Key, value) switch
    {
        ("scheduler", "true") => UiText.Get("ProfileValueOn"),
        ("scheduler", "false") => UiText.Get("ProfileValueOff"),
        _ => value,
    };
}

/// <summary><c>profile edit NAME ... --plan --json</c>: what Save would write. Nothing is written yet.</summary>
public sealed record ProfileEditPlan(string Name, string Target, string File, bool Creates, string Base, IReadOnlyList<ProfileKeyChange> Changes,
    IReadOnlyList<ProfilePlanApp> Apps, IReadOnlyList<string> RunsCodeFrom, IReadOnlyList<string> NewOwners, bool CommentsDropped, IReadOnlyList<string> Warnings,
    bool Unchanged, string? Digest)
{
    public static ProfileEditPlan Parse(JsonObject o)
    {
        if (JsonRead.Str(o, "error") is { Length: > 0 } error) throw new FormatException(error);
        if (o["changes"] is not JsonArray) throw new FormatException(UiText.Get("ProfileEditNoPlan"));
        var name = JsonRead.Str(o, "name") ?? "";
        return new ProfileEditPlan(name, JsonRead.Str(o, "target") ?? name, JsonRead.Str(o, "file") ?? "", JsonRead.Bool(o, "creates"), JsonRead.Str(o, "base") ?? "",
            ProfileEditJson.Objects(o, "changes").Select(c => new ProfileKeyChange(ProfileEditJson.Text(c, "key"), ProfileEditJson.Text(c, "from"), ProfileEditJson.Text(c, "to"))).ToList(),
            ProfilePlanApp.ParseAll(o) ?? [], JsonRead.Strings(o, "runs_code_from"), JsonRead.Strings(o, "new_owners"),
            JsonRead.Bool(o, "comments_dropped"), JsonRead.Strings(o, "warnings"), JsonRead.Bool(o, "unchanged"), JsonRead.Str(o, "digest"));
    }
}

/// <summary>The answer to a save; like <c>profile update --yes --json</c>, <c>applied</c> is false when nothing was written.</summary>
public sealed record ProfileEditResult(bool? Applied)
{
    public static ProfileEditResult Parse(JsonObject o)
    {
        if (JsonRead.Str(o, "error") is { Length: > 0 } error) throw new FormatException(error);
        return new ProfileEditResult(ProfileListJson.Flag(o, "applied"));
    }
}

// --- refresh ---

public enum ProfileRefreshStatus { Unknown, Current, Available, Updated, Offline, Invalid }

public sealed record ProfileDataChange(string Profile, ProfileKeyChange Change);

/// <summary><c>profile refresh --plan --json</c>, and with <c>--yes</c> the same document after the write.</summary>
public sealed record ProfileRefresh(ProfileRefreshStatus Status, string? DataDate, IReadOnlyList<ProfileDataChange> Changes, string? Error, string? Digest, IReadOnlyList<string> Warnings)
{
    public static ProfileRefresh Parse(JsonObject o)
    {
        var error = JsonRead.Str(o, "error");
        if (JsonRead.Str(o, "status") is not { } status) throw new FormatException(error is { Length: > 0 } ? error : UiText.Get("ProfileRefreshNoStatus"));
        return new ProfileRefresh(status switch
        {
            "current" => ProfileRefreshStatus.Current,
            "available" => ProfileRefreshStatus.Available,
            "updated" => ProfileRefreshStatus.Updated,
            "offline" => ProfileRefreshStatus.Offline,
            "invalid" => ProfileRefreshStatus.Invalid,
            _ => ProfileRefreshStatus.Unknown,
        }, JsonRead.Str(o, "data_date"), ProfileEditJson.Objects(o, "changes").Select(c => new ProfileDataChange(ProfileEditJson.Text(c, "profile"),
            new ProfileKeyChange(ProfileEditJson.Text(c, "key"), ProfileEditJson.Text(c, "from"), ProfileEditJson.Text(c, "to")))).ToList(), error, JsonRead.Str(o, "digest"), JsonRead.Strings(o, "warnings"));
    }

    /// <summary>Why this answer is a failure, or null when it is not one.</summary>
    public string? Problem => Status switch
    {
        ProfileRefreshStatus.Offline => WithError(UiText.Get("ProfileRefreshOffline")),
        ProfileRefreshStatus.Invalid => WithError(UiText.Get("ProfileRefreshInvalid")),
        ProfileRefreshStatus.Unknown => WithError(UiText.Get("ProfileRefreshNoStatus")),
        _ => null,
    };

    private string WithError(string text) => Error is { Length: > 0 } e ? text + " " + e : text;
}

public static class ProfileEditText
{
    /// <summary>A warning of the CLI as a sentence: its lines start in lower case and have no full stop. A first word with a name in it (<c>acme: ...</c>) stays as it is.</summary>
    public static string Sentence(string text)
    {
        var t = text.Trim();
        if (t.Length == 0) return t;
        var first = t.Split(' ')[0];
        if (first.All(char.IsAsciiLetterLower)) t = char.ToUpperInvariant(t[0]) + t[1..];
        return t[^1] is '.' or '!' or '?' ? t : t + ".";
    }
}

// --- the form ---

/// <summary>One app row of the form. A row of the profile keeps what it was, so only what the person changed becomes a flag.</summary>
public sealed class ProfileEditApp
{
    internal ProfileEditApp(ProfilePlanApp? original)
    {
        Original = original;
        Name = original?.Name ?? "";
        Repo = original?.Repo ?? "";
        Branch = original?.Branch ?? "";
    }

    internal ProfilePlanApp? Original { get; }

    public bool IsAdded => Original is null;

    public string Name { get; set; }

    public string Repo { get; set; }

    public string Branch { get; set; }

    public bool Dropped { get; set; }

    internal bool RepoChanged => Repo.Trim() != Original?.Repo;

    internal bool BranchChanged => Branch.Trim() != Original?.Branch;
}

/// <summary>Why Review is off. <see cref="Missing"/>: something is still to be filled in, which is not a mistake.</summary>
public sealed record ProfileEditProblem(string Text, bool Missing = false);

/// <summary>What the person typed in the edit sheet, and the flags of <c>profile edit</c> that say it. Pure, so the rules are tested alone.</summary>
public sealed class ProfileEditForm
{
    private readonly ProfileValues _original;
    private readonly HashSet<string> _taken;
    private readonly List<ProfileEditApp> _apps;

    public ProfileEditForm(ProfileValues original, IReadOnlyList<ProfilePlanApp> apps, bool needsName, IEnumerable<string> takenNames)
    {
        _original = original;
        _taken = new HashSet<string>(takenNames, StringComparer.Ordinal);
        _apps = apps.Select(a => new ProfileEditApp(a)).ToList();
        NeedsName = needsName;
        (Base, Description, Site, FrappeBranch, ErpnextBranch, Node, Python) = original;
    }

    /// <summary>The profile cannot be changed in place, so the edit goes into a new one (<c>--as</c>).</summary>
    public bool NeedsName { get; }

    public string SaveAs { get; set; } = "";

    public string Base { get; set; }

    public string Description { get; set; }

    public string Site { get; set; }

    public string FrappeBranch { get; set; }

    public string ErpnextBranch { get; set; }

    public string Node { get; set; }

    public string Python { get; set; }

    public IReadOnlyList<ProfileEditApp> Apps => _apps;

    public ProfileEditApp AddApp()
    {
        var app = new ProfileEditApp(null);
        _apps.Add(app);
        return app;
    }

    /// <summary>Takes a row the person added away again; an app of the profile is dropped instead (<see cref="ProfileEditApp.Dropped"/>).</summary>
    public void RemoveAdded(ProfileEditApp app)
    {
        if (app.IsAdded) _apps.Remove(app);
    }

    private IEnumerable<(string Key, string From, string To)> Keys() =>
    [
        ("base", _original.Base, Base.Trim()),
        ("description", _original.Description, Description.Trim()),
        ("site", _original.Site, Site.Trim()),
        ("frappe_branch", _original.FrappeBranch, FrappeBranch.Trim()),
        ("erpnext_branch", _original.ErpnextBranch, ErpnextBranch.Trim()),
        ("node", _original.Node, Node.Trim()),
        ("python", _original.Python, Python.Trim()),
    ];

    /// <summary>Only what differs from the profile: the CLI keeps everything the flags do not name.</summary>
    public IReadOnlyList<string> Arguments()
    {
        var args = new List<string>();
        if (NeedsName) args.AddRange(["--as", SaveAs.Trim()]);
        foreach (var (key, from, to) in Keys().Where(k => k.From != k.To && k.To.Length > 0)) args.AddRange(["--set", $"{key}={to}"]);
        foreach (var (key, from, to) in Keys().Where(k => k.From != k.To && k.To.Length == 0)) args.AddRange(["--unset", key]);
        var kept = _apps.Where(a => !a.IsAdded && !a.Dropped).ToList();
        foreach (var app in kept.Where(a => a.BranchChanged)) args.AddRange(["--branch", $"{app.Name}={app.Branch.Trim()}"]);
        foreach (var app in kept.Where(a => a.RepoChanged)) args.AddRange(["--repo", $"{app.Name}={app.Repo.Trim()}"]);
        foreach (var app in _apps.Where(a => a.IsAdded)) args.AddRange(["--add", $"{app.Name.Trim()}={app.Repo.Trim()}#{app.Branch.Trim()}"]);
        foreach (var app in _apps.Where(a => a.Dropped)) args.AddRange(["--drop", app.Name]);
        return args;
    }

    /// <summary>Why Review is off, or null when the CLI can be asked for the plan.</summary>
    public ProfileEditProblem? Problem()
    {
        if (NameProblem() is { } name) return name;
        if (Node.Trim() is { Length: > 0 } node && !ProfileEditRule.IsNode(node)) return new(UiText.Get("ProfileEditBadNode"));
        if (Python.Trim() is { Length: > 0 } python && !ProfileEditRule.IsPython(python)) return new(UiText.Get("ProfileEditBadPython"));
        if (Site.Trim() is { Length: > 0 } site && !SiteNames.IsValid(site)) return new(SiteNames.Rule);
        if (!ProfileEditRule.IsPlainText(Description)) return new(UiText.Get("ProfileEditBadDescription"));
        foreach (var branch in new[] { FrappeBranch.Trim(), ErpnextBranch.Trim() })
        {
            if (branch.Length > 0 && !ProfileEditRule.IsBranch(branch)) return new(UiText.Format("ProfileEditBadBranch", branch));
        }
        foreach (var app in _apps)
        {
            if (AppProblem(app) is { } problem) return problem;
        }
        return Arguments().Count == 0 ? new(UiText.Get("ProfileEditNothingYet"), Missing: true) : null;
    }

    private ProfileEditProblem? NameProblem()
    {
        if (!NeedsName) return null;
        var name = SaveAs.Trim();
        if (name.Length == 0) return new(UiText.Get("ProfileEditNeedsName"), Missing: true);
        if (!ProfileName.IsValid(name)) return new(UiText.Get("ProfileNameRule"));
        return _taken.Contains(name) ? new(UiText.Format("ProfileEditNameTaken", name)) : null;
    }

    private ProfileEditProblem? AppProblem(ProfileEditApp app)
    {
        if (app.Dropped) return null;
        var (name, repo, branch) = (app.Name.Trim(), app.Repo.Trim(), app.Branch.Trim());
        if (app.IsAdded)
        {
            if (name.Length == 0 || repo.Length == 0 || branch.Length == 0) return new(UiText.Get("ProfileEditAppIncomplete"), Missing: true);
            if (!ProfileEditRule.IsAppName(name)) return new(UiText.Format("ProfileEditBadAppName", name));
            if (_apps.Any(a => a != app && a.Name.Trim() == name)) return new(UiText.Format("ProfileEditAppTwice", name));
        }
        // a repository or branch that was not touched is the file's own (a local path, say) and is not judged here
        if ((app.IsAdded || app.RepoChanged) && !ProfileEditRule.IsRepo(repo)) return new(UiText.Format("ProfileEditBadRepo", name));
        return (app.IsAdded || app.BranchChanged) && !ProfileEditRule.IsBranch(branch) ? new(UiText.Format("ProfileNeedsBranch", name)) : null;
    }
}

/// <summary>
/// What may go into a flag of <c>profile edit</c> from a text field. The CLI checks again; this keeps a value that its reader cannot take,
/// or that would split a flag at the wrong place (<c>APP=URL#BRANCH</c>), from being sent.
/// </summary>
public static class ProfileEditRule
{
    public const int OldestNode = 18;
    public const int OldestPythonMinor = 10;

    /// <summary>A Node major, 18 or newer.</summary>
    public static bool IsNode(string text) => Number(text) >= OldestNode;

    /// <summary>A Python version, 3.10 or newer.</summary>
    public static bool IsPython(string text) => text.StartsWith("3.", StringComparison.Ordinal) && Number(text[2..]) >= OldestPythonMinor;

    /// <summary>A <c>#</c> is fine: the CLI splits <c>APP=URL#BRANCH</c> at the first one, and an address has none.</summary>
    public static bool IsBranch(string text) => ProfileExportChoices.IsBranch(text) && !HasReserved(text);

    /// <summary>An https, ssh or user@host address without a login in it: the file is shared.</summary>
    public static bool IsRepo(string text)
    {
        if (!ProfileSourceRule.IsGitUrl(text) || HasReserved(text) || text.Contains('#')) return false;
        return !text.StartsWith("https://", StringComparison.OrdinalIgnoreCase) || new Uri(text).UserInfo.Length == 0;
    }

    /// <summary>The CLI's rule: <c>^[A-Za-z0-9][A-Za-z0-9._-]*$</c>.</summary>
    public static bool IsAppName(string text) =>
        text.Length > 0 && char.IsAsciiLetterOrDigit(text[0]) && text.All(c => char.IsAsciiLetterOrDigit(c) || c is '.' or '_' or '-');

    /// <summary>One line without a quote or a backslash: the profile reader knows no escapes.</summary>
    public static bool IsPlainText(string text) => !text.Any(c => char.IsControl(c) || c is '"' or '\\');

    private static bool HasReserved(string text) => !IsPlainText(text) || text.Contains('|');

    private static int Number(string text) =>
        text.Length > 0 && text[0] != '0' && text.All(char.IsAsciiDigit) && int.TryParse(text, NumberStyles.None, CultureInfo.InvariantCulture, out var n) ? n : 0;
}
