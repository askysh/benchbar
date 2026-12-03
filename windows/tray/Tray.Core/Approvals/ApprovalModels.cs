using System.Globalization;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace BenchBar.Tray.Core;

/// <summary>
/// An approval request of <c>benchbar mcp</c> (<c>benchbar approvals --json</c>): an agent's apply that the person has to approve,
/// because the MCP client cannot ask them. The tray reads it and answers through <c>benchbar approve</c> and <c>benchbar reject</c>;
/// it never writes the record. Everything in it but the state came from the agent or its client (the arguments, the bench it named,
/// its own name, the plan text), so the tray shows it as text and nothing else.
/// </summary>
public sealed record ApprovalRequest(
    string Id,
    string Code,
    string Tool,
    JsonObject? Arguments,
    string? PlanTool,
    string? Plan,
    string? Bench,
    string? Client,
    double Created,
    double Expires,
    string State)
{
    /// <summary>Whole seconds until it runs out, never below 0.</summary>
    public int SecondsLeft(DateTimeOffset now) => (int)Math.Max(0, Math.Floor(Expires - now.ToUnixTimeMilliseconds() / 1000.0));

    /// <summary>Waits for the person: the CLI lists only these, but a clock that moved on says it ran out.</summary>
    public bool IsOpen(DateTimeOffset now) => State == "pending" && now.ToUnixTimeMilliseconds() / 1000.0 < Expires;

    /// <summary>Whether it ran out by <paramref name="now"/>.</summary>
    public bool HasRunOut(DateTimeOffset now) => now.ToUnixTimeMilliseconds() / 1000.0 >= Expires;

    /// <summary>The arguments as the window shows them: keys sorted, indented, nothing the CLI did not send. Empty for none.</summary>
    public string ArgumentsText => Arguments is { Count: > 0 } args ? ApprovalJson.Pretty(args) : "";

    /// <summary>A code the CLI can be asked about: the characters of its alphabet and nothing that could pass as a flag.</summary>
    public bool HasSafeCode => ApprovalJson.IsSafeCode(Code);
}

/// <summary>Why a request left the list without the person answering it in the tray.</summary>
public enum ApprovalGone
{
    /// <summary>Its time ran out.</summary>
    Expired,

    /// <summary>Somebody answered it elsewhere (a terminal, another app) or the agent's call took it back.</summary>
    AnsweredElsewhere,
}

/// <summary>The person's answer.</summary>
public enum ApprovalAnswer { Approve, Reject }

/// <summary>What became of a click on Approve or Reject.</summary>
public abstract record ApprovalOutcome
{
    public sealed record Done : ApprovalOutcome;

    /// <summary>The request was no longer open when the CLI was asked.</summary>
    public sealed record Gone(ApprovalGone Reason) : ApprovalOutcome;

    public sealed record Failed(string Message) : ApprovalOutcome;
}

/// <summary>Reads <c>benchbar approvals --json</c> (schema definitions <c>approvalsList</c> and <c>approval</c>).</summary>
public static class ApprovalJson
{
    /// <summary>
    /// The requests of the list, oldest first. A request that lacks what it needs to be answered (id, code, tool, state, created,
    /// expires) is left out; the others stay, so one odd record does not hide the rest.
    /// </summary>
    public static IReadOnlyList<ApprovalRequest> ParseList(JsonObject o)
    {
        JsonRead.RefuseNewerSchema(o);
        if (o["approvals"] is not JsonArray list) throw new FormatException("The answer of benchbar approvals has no list of requests.");
        var result = new List<ApprovalRequest>();
        foreach (var node in list)
        {
            if (node is JsonObject item && Parse(item) is { } request) result.Add(request);
        }
        return result.OrderBy(r => r.Created).ToList();
    }

    /// <summary>One request, or null when it cannot be answered.</summary>
    public static ApprovalRequest? Parse(JsonObject o)
    {
        var id = JsonRead.Str(o, "id");
        var code = JsonRead.Str(o, "code");
        var tool = JsonRead.Str(o, "tool");
        var state = JsonRead.Str(o, "state");
        var created = Number(o, "created");
        var expires = Number(o, "expires");
        if (string.IsNullOrEmpty(id) || string.IsNullOrEmpty(code) || string.IsNullOrEmpty(tool) || state is null || created is null || expires is null)
            return null;
        var arguments = o["arguments"] is JsonObject args ? (JsonObject)args.DeepClone() : null;
        return new ApprovalRequest(id, code, tool, arguments, JsonRead.Str(o, "plan_tool"), JsonRead.Str(o, "plan"), JsonRead.Str(o, "bench"),
            JsonRead.Str(o, "client"), created.Value, expires.Value, state);
    }

    /// <summary>
    /// A code that may go onto a command line: 4 to 12 upper case ASCII letters and digits (the CLI's are 6 of
    /// <c>ABCDEFGHJKLMNPQRSTUVWXYZ23456789</c>). A leading dash or a space can never pass.
    /// </summary>
    public static bool IsSafeCode(string? code) =>
        code is { Length: >= 4 and <= 12 } && code.All(c => c is (>= 'A' and <= 'Z') or (>= '0' and <= '9'));

    private static double? Number(JsonObject o, string key) =>
        o[key] is JsonValue v && v.TryGetValue<double>(out var d) && double.IsFinite(d) ? d : null;

    private static readonly JsonSerializerOptions PrettyOptions = new() { WriteIndented = true, Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    /// <summary>Indented JSON with the keys of every object sorted.</summary>
    public static string Pretty(JsonNode node) => Sorted(node)?.ToJsonString(PrettyOptions) ?? "null";

    private static JsonNode? Sorted(JsonNode? node) => node switch
    {
        JsonObject obj => new JsonObject(obj.OrderBy(p => p.Key, StringComparer.Ordinal)
            .Select(p => KeyValuePair.Create(p.Key, Sorted(p.Value)))),
        JsonArray arr => new JsonArray(arr.Select(Sorted).ToArray()),
        null => null,
        _ => node.DeepClone(),
    };
}

/// <summary>The words of the notification, the window and the menu. Pure, so the tests read them without a window.</summary>
public static class ApprovalText
{
    /// <summary>The longest a name that came from the agent is shown in a notification.</summary>
    public const int NameLimit = 48;

    /// <summary>Text from the agent or its client as one short line: no control characters, no line breaks, cut at <paramref name="limit"/>.</summary>
    public static string Shown(string? text, int limit = NameLimit)
    {
        if (string.IsNullOrEmpty(text)) return "";
        var clean = new StringBuilder(text.Length);
        foreach (var c in text)
        {
            if (char.IsControl(c) || CharUnicodeInfo.GetUnicodeCategory(c) is UnicodeCategory.Format or UnicodeCategory.LineSeparator or UnicodeCategory.ParagraphSeparator) continue;
            clean.Append(c);
        }
        var line = clean.ToString().Trim();
        return line.Length > limit ? line[..limit] + "…" : line;
    }

    /// <summary>"main-v16-bench" for a bench named by path or by name; null when the agent named none.</summary>
    public static string? BenchName(string? bench)
    {
        if (string.IsNullOrWhiteSpace(bench)) return null;
        var trimmed = bench.Trim().TrimEnd('/');
        var name = trimmed.Contains('/') ? trimmed[(trimmed.LastIndexOf('/') + 1)..] : trimmed;
        return name.Length == 0 ? null : Shown(name);
    }

    /// <summary>"An agent asks to run benchbar_app_add on main-v16-bench".</summary>
    public static string NoticeTitle(ApprovalRequest request) => BenchName(request.Bench) is { } bench
        ? UiText.Format("ApprovalNoticeTitleBench", Shown(request.Tool), bench)
        : UiText.Format("ApprovalNoticeTitle", Shown(request.Tool));

    /// <summary>"Code K7P2QX. Click to read the plan, then approve or reject it."</summary>
    public static string NoticeBody(ApprovalRequest request) => UiText.Format("ApprovalNoticeBody", Shown(request.Code, 12));

    public static string WindowTitle(ApprovalRequest request) => UiText.Format("ApprovalWindowTitle", Shown(request.Code, 12));

    public static string Heading(ApprovalRequest request) => UiText.Format("ApprovalHeading", Shown(request.Tool));

    public static string Explanation(ApprovalRequest request) => UiText.Format("ApprovalExplanation", Shown(request.Code, 12));

    /// <summary>The bench as the agent named it (a path stays whole, so the person reads which bench it is), or null.</summary>
    public static string? Bench(ApprovalRequest request) => string.IsNullOrWhiteSpace(request.Bench) ? null : Shown(request.Bench, 200);

    /// <summary>Who asked: the client's name as it gave it, or null.</summary>
    public static string? Client(ApprovalRequest request) => string.IsNullOrWhiteSpace(request.Client) ? null : Shown(request.Client, 80);

    /// <summary>"9 min 12 s", "42 s", and "Ran out" at 0.</summary>
    public static string TimeLeft(int seconds) => seconds <= 0 ? UiText.Get("ApprovalRanOut")
        : seconds < 60 ? UiText.Format("ApprovalSeconds", seconds)
        : UiText.Format("ApprovalMinutesSeconds", seconds / 60, seconds % 60);

    /// <summary>"Review 1 approval request...", "Review 3 approval requests...".</summary>
    public static string MenuItem(int count) => count == 1 ? UiText.Get("ApprovalMenuOne") : UiText.Format("ApprovalMenuMany", count);

    public static (string Title, string Body) Gone(ApprovalGone reason) => reason == ApprovalGone.Expired
        ? (UiText.Get("ApprovalGoneExpired"), UiText.Get("ApprovalGoneExpiredBody"))
        : (UiText.Get("ApprovalGoneElsewhere"), UiText.Get("ApprovalGoneElsewhereBody"));
}
