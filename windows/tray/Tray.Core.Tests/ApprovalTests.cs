using System.Text.Json.Nodes;
using BenchBar.Tray.Core;
using Microsoft.Extensions.Time.Testing;
using Xunit;

namespace Tray.Core.Tests;

/// <summary>Approval requests of benchbar mcp in the tray (issue 452, phase 3): reading the list, when it is read, and answering.</summary>
public class ApprovalParsingTests
{
    [Fact]
    public void TheRecordedListGivesBothRequestsOldestFirst()
    {
        var list = ApprovalJson.ParseList(CliFixture.Doc("approvals.json"));
        Assert.Equal(["K7P2QX", "M4RTNH"], list.Select(r => r.Code));
        var first = list[0];
        Assert.Equal("0f3a9c61d2b84e57", first.Id);
        Assert.Equal("benchbar_app_add", first.Tool);
        Assert.Equal("benchbar_app_add_plan", first.PlanTool);
        Assert.Equal("/Users/you/dev/main-v16-bench", first.Bench);
        Assert.Equal("claude-code", first.Client);
        Assert.Equal("pending", first.State);
        Assert.Equal(1796139000.5, first.Expires);
        Assert.StartsWith("Add hrms (version-16) to main-v16-bench", first.Plan);
        Assert.Null(list[1].Client);
    }

    [Fact]
    public void TheEmptyListIsEmpty() => Assert.Empty(ApprovalJson.ParseList(CliFixture.Doc("approvals-empty.json")));

    [Fact]
    public void ArgumentsAreShownSortedAndIndented()
    {
        var text = ApprovalJson.ParseList(CliFixture.Doc("approvals.json"))[0].ArgumentsText;
        Assert.True(text.IndexOf("\"apps\"", StringComparison.Ordinal) < text.IndexOf("\"bench\"", StringComparison.Ordinal));
        Assert.Contains("\n", text);
        Assert.Contains("\"/Users/you/dev/main-v16-bench\"", text); // slashes stay readable
    }

    [Fact]
    public void ARequestWithoutWhatItNeedsIsLeftOutAndTheOthersStay()
    {
        var doc = JsonNode.Parse("""
            {"schema_version":1,"approvals":[
              {"id":"a","tool":"benchbar_site_add","state":"pending","created":1,"expires":2},
              {"id":"b","code":"ABCDEF","tool":"benchbar_site_add","state":"pending","created":"soon","expires":2},
              {"id":"c","code":"GHJKLM","tool":"benchbar_site_add","state":"pending","created":1,"expires":2,"future_field":true}
            ]}
            """)!.AsObject();
        Assert.Equal(["c"], ApprovalJson.ParseList(doc).Select(r => r.Id));
    }

    [Fact]
    public void ANewerSchemaIsRefused() =>
        Assert.Throws<UnsupportedSchemaException>(() => ApprovalJson.ParseList(JsonNode.Parse("""{"schema_version":2,"approvals":[]}""")!.AsObject()));

    [Theory]
    [InlineData("K7P2QX", true)]
    [InlineData("ABCD", true)]
    [InlineData("k7p2qx", false)]
    [InlineData("-K7P2Q", false)]
    [InlineData("--yes", false)]
    [InlineData("K7 P2Q", false)]
    [InlineData("ABC", false)]
    [InlineData("ABCDEFGHJKLMN", false)]
    [InlineData("", false)]
    public void OnlyASafeCodeGoesOntoACommandLine(string code, bool safe)
    {
        Assert.Equal(safe, ApprovalJson.IsSafeCode(code));
        Assert.Equal(safe, ApprovalWatcher.AnswerArgs(ApprovalAnswer.Approve, code) is not null);
    }

    [Fact]
    public void TheWordsNameTheToolTheBenchAndTheCode()
    {
        var request = ApprovalJson.ParseList(CliFixture.Doc("approvals.json"))[0];
        Assert.Equal("An agent asks to run benchbar_app_add on main-v16-bench", ApprovalText.NoticeTitle(request));
        Assert.Equal("Code K7P2QX. Click to read the plan, then approve or reject it.", ApprovalText.NoticeBody(request));
        Assert.Equal("Approval request K7P2QX", ApprovalText.WindowTitle(request));
        Assert.Equal("/Users/you/dev/main-v16-bench", ApprovalText.Bench(request));
        Assert.Equal("claude-code", ApprovalText.Client(request));
        Assert.Equal("An agent asks to run benchbar_app_add", ApprovalText.NoticeTitle(request with { Bench = null }));
        Assert.Null(ApprovalText.Client(request with { Client = " " }));
    }

    [Fact]
    public void TextFromTheAgentIsOneShortLine()
    {
        Assert.Equal("evil-bench", ApprovalText.Shown("evil\n-\u202Ebench\u0007"));
        Assert.Equal(new string('a', 48) + "…", ApprovalText.Shown(new string('a', 60)));
        Assert.Equal("main", ApprovalText.BenchName("/home/me/main/"));
        Assert.Null(ApprovalText.BenchName("  "));
    }

    [Fact]
    public void TimeLeftAndTheMenuCount()
    {
        Assert.Equal("9 min 12 s", ApprovalText.TimeLeft(552));
        Assert.Equal("42 s", ApprovalText.TimeLeft(42));
        Assert.Equal("Ran out", ApprovalText.TimeLeft(0));
        Assert.Equal("Review 1 approval request...", ApprovalText.MenuItem(1));
        Assert.Equal("Review 3 approval requests...", ApprovalText.MenuItem(3));
    }

    [Theory]
    [InlineData("benchbar mcp", true)]
    [InlineData("benchbar.exe mcp", true)]
    [InlineData("\"C:\\Users\\me\\AppData\\Local\\BenchBar\\benchbar.exe\" mcp", true)]
    [InlineData("C:\\Windows\\system32\\wsl.exe -d Ubuntu-24.04 -- benchbar mcp", true)]
    [InlineData("wsl.exe -e bash -lc \"benchbar mcp\"", true)]
    [InlineData("wsl.exe -- /home/me/.local/bin/benchbar --for-agent mcp", true)]
    [InlineData("benchbar.exe approvals --json", false)]
    [InlineData("benchbar.exe doctor --mcp", false)]
    [InlineData("benchbar.exe mcpx", false)]
    [InlineData("benchbarx mcp", false)]
    [InlineData("wsl.exe --list --running --quiet", false)]
    public void TheProcessProbeKnowsAnMcpServerByItsCommandLine(string line, bool server) =>
        Assert.Equal(server, WindowsMcpServerProbe.IsMcpServer(line));

    [Fact]
    public void TheProbeReadsOwnCommandLine() =>
        Assert.False(string.IsNullOrEmpty(WindowsMcpServerProbe.CommandLine(Environment.ProcessId)));
}

/// <summary>When the tray reads the list: the cost at rest, the 10 second read while a request waits or a server runs.</summary>
public class ApprovalPollingTests
{
    internal static readonly DateTimeOffset Now = DateTimeOffset.FromUnixTimeSeconds(1796138470);

    [Fact]
    public void TheRule()
    {
        Assert.False(ApprovalWatcher.ShouldRead(waiting: false, serverRunning: false));
        Assert.True(ApprovalWatcher.ShouldRead(waiting: true, serverRunning: false));
        Assert.True(ApprovalWatcher.ShouldRead(waiting: false, serverRunning: true));
        Assert.Equal(TimeSpan.FromSeconds(15), ApprovalWatcher.NextTick(false, false));
        Assert.Equal(TimeSpan.FromSeconds(10), ApprovalWatcher.NextTick(true, false));
        Assert.Equal(TimeSpan.FromSeconds(10), ApprovalWatcher.NextTick(false, true));
    }

    internal sealed class Servers : IMcpServerProbe
    {
        private int _looks;
        public volatile bool Running;
        public int Looks => Volatile.Read(ref _looks);

        public bool AnyRunning()
        {
            Interlocked.Increment(ref _looks);
            return Running;
        }
    }

    internal sealed class Gate : IFollowGate
    {
        private FollowPace _pace = FollowPace.Normal;
        public FollowPace Pace => _pace;
        public event Action? Changed;

        public void Set(FollowPace pace)
        {
            _pace = pace;
            Changed?.Invoke();
        }
    }

    internal sealed class Kit
    {
        public FakeTimeProvider Time { get; } = new(Now);
        public ScriptedStreamRunner Runner { get; } = new();
        public Servers Servers { get; } = new();
        public FakeProbe Distro { get; } = new();
        public Gate Gate { get; } = new();
        public ScriptedReply List { get; }
        public ApprovalWatcher Watcher { get; }
        public List<ApprovalRequest> Arrived { get; } = [];
        public List<(ApprovalRequest Request, ApprovalGone Reason)> Gone { get; } = [];

        public Kit(params string[] lines)
        {
            List = Runner.On("approvals");
            Show(lines.Length == 0 ? [Line()] : lines);
            Watcher = new ApprovalWatcher(new CliClient(Runner, () => @"C:\bb\benchbar.exe"), Time, Servers, Distro, () => "Ubuntu-24.04", Gate);
            Watcher.Arrived += r => { lock (Arrived) Arrived.Add(r); };
            Watcher.Gone += (r, why) => { lock (Gone) Gone.Add((r, why)); };
        }

        public void Show(params string[] lines)
        {
            List.Lines.Clear();
            List.Lines.AddRange(lines);
        }

        public string[][] Runs => Runner.Runs.Select(r => r.Args).ToArray();

        /// <summary>Starts it and waits for the first look to finish.</summary>
        public async Task StartAsync()
        {
            Watcher.Start();
            await Eventually.Async(() => Watcher.Cycles >= 1, "the first look did not finish");
        }

        /// <summary>Moves the clock to the next tick and waits for that tick to finish.</summary>
        public async Task TickAsync(TimeSpan by)
        {
            var before = Watcher.Cycles;
            Time.Advance(by);
            await Eventually.Async(() => Watcher.Cycles > before, "the tick did not finish");
        }
    }

    /// <summary>One list line; no requests gives the empty list.</summary>
    internal static string Line(params (string Id, string Code, double Expires)[] requests) =>
        new JsonObject
        {
            ["schema_version"] = 1,
            ["approvals"] = new JsonArray(requests.Select(r => (JsonNode)new JsonObject
            {
                ["id"] = r.Id, ["code"] = r.Code, ["tool"] = "benchbar_site_add", ["arguments"] = new JsonObject { ["name"] = "qa.localhost" },
                ["bench"] = "/home/me/main", ["created"] = Now.ToUnixTimeSeconds() - 30, ["expires"] = r.Expires, ["state"] = "pending",
                ["plan"] = "Add the site qa.localhost to main",
            }).ToArray()),
        }.ToJsonString();

    internal static double In(int seconds) => Now.ToUnixTimeSeconds() + seconds;

    [Fact]
    public async Task AtRestItLooksAtProcessesOnlyAndStartsNoCommand()
    {
        var kit = new Kit(Line(("a", "AAAAAA", In(600))));
        await kit.StartAsync();
        await kit.TickAsync(ApprovalWatcher.ScanEvery);
        await kit.TickAsync(ApprovalWatcher.ScanEvery);
        Assert.Equal(3, kit.Servers.Looks);
        Assert.Empty(kit.Runs);
        Assert.Equal(0, kit.Distro.Calls);
        Assert.Empty(kit.Watcher.Pending);
        Assert.True(kit.Watcher.Armed);
    }

    [Fact]
    public async Task WhileAServerRunsTheListIsReadEveryTenSecondsAndANewRequestArrivesOnce()
    {
        var kit = new Kit(Line());
        kit.Servers.Running = true;
        await kit.StartAsync();
        Assert.Equal(1, kit.Watcher.Reads);
        kit.Show(Line(("a", "AAAAAA", In(600))));
        await kit.TickAsync(ApprovalWatcher.ReadEvery);
        await kit.TickAsync(ApprovalWatcher.ReadEvery);
        Assert.Equal(3, kit.Watcher.Reads);
        Assert.Equal(["AAAAAA"], kit.Arrived.Select(r => r.Code));
        Assert.Equal(["AAAAAA"], kit.Watcher.Pending.Select(r => r.Code));
        Assert.All(kit.Runs, args => Assert.Equal(["approvals", "--json"], args));
    }

    [Fact]
    public async Task AWaitingRequestKeepsTheReadsGoingAndTheirEndStopsThem()
    {
        var kit = new Kit(Line(("a", "AAAAAA", In(600))));
        kit.Servers.Running = true;
        await kit.StartAsync();
        kit.Servers.Running = false; // the client quit; the request still waits
        await kit.TickAsync(ApprovalWatcher.ReadEvery);
        Assert.Equal(2, kit.Watcher.Reads);
        kit.Show(Line()); // answered in a terminal
        await kit.TickAsync(ApprovalWatcher.ReadEvery);
        Assert.Equal(3, kit.Watcher.Reads);
        Assert.Equal([("AAAAAA", ApprovalGone.AnsweredElsewhere)], kit.Gone.Select(g => (g.Request.Code, g.Reason)));
        await kit.TickAsync(ApprovalWatcher.ScanEvery); // back to the process look alone
        Assert.Equal(3, kit.Watcher.Reads);
    }

    [Fact]
    public async Task ARequestThatRanOutLeavesAsExpired()
    {
        var kit = new Kit(Line(("a", "AAAAAA", In(15))));
        kit.Servers.Running = true;
        await kit.StartAsync();
        await kit.TickAsync(ApprovalWatcher.ReadEvery);
        Assert.Empty(kit.Gone);
        await kit.TickAsync(ApprovalWatcher.ReadEvery); // 20 s later, and the CLI still lists it: the clock says it ran out
        Assert.Equal([ApprovalGone.Expired], kit.Gone.Select(g => g.Reason));
        Assert.Empty(kit.Watcher.Pending);
    }

    [Fact]
    public async Task ABenchPollReadsAtMostEveryFiveMinutes()
    {
        var kit = new Kit(Line(("a", "AAAAAA", In(600))));
        await kit.StartAsync();
        var before = kit.Watcher.Cycles;
        kit.Watcher.NoteCliPoll();
        await Eventually.Async(() => kit.Watcher.Cycles > before);
        Assert.Equal(1, kit.Watcher.Reads);
        Assert.Single(kit.Arrived);
        kit.Show(Line()); // so the waiting loop ends and only the bench polls are left
        await kit.TickAsync(ApprovalWatcher.ReadEvery);
        Assert.Equal(2, kit.Watcher.Reads);
        kit.Watcher.NoteCliPoll(); // a minute after the last read: nothing
        Assert.Equal(2, kit.Watcher.Reads);
        await kit.TickAsync(ApprovalWatcher.RestReadEvery); // the process look of the quiet clock; it reads nothing
        Assert.Equal(2, kit.Watcher.Reads);
        kit.Watcher.NoteCliPoll();
        await Eventually.Async(() => kit.Watcher.Reads == 3);
    }

    [Fact]
    public async Task AsleepOrLockedThereIsNoTimerAndBackItLooksAtOnce()
    {
        var kit = new Kit(Line());
        await kit.StartAsync();
        kit.Gate.Set(FollowPace.Paused);
        Assert.False(kit.Watcher.Armed);
        var looks = kit.Servers.Looks;
        kit.Time.Advance(TimeSpan.FromMinutes(5));
        Assert.Equal(looks, kit.Servers.Looks);
        kit.Gate.Set(FollowPace.Normal);
        await Eventually.Async(() => kit.Servers.Looks > looks);
    }

    [Fact]
    public async Task AStoppedDistroIsNeverBootedForARead()
    {
        var kit = new Kit(Line(("a", "AAAAAA", In(600))));
        kit.Servers.Running = true;
        kit.Distro.Running = false;
        await kit.StartAsync();
        await kit.TickAsync(ApprovalWatcher.ReadEvery);
        Assert.Empty(kit.Runs);
        Assert.True(kit.Distro.Calls >= 2);
    }

    [Fact]
    public async Task ACliWithoutTheCommandIsNotAskedAgain()
    {
        var kit = new Kit();
        kit.List.Fail(1, "Unknown command: approvals");
        kit.List.Lines.Clear();
        kit.Servers.Running = true;
        await kit.StartAsync();
        Assert.True(kit.Watcher.Unavailable);
        Assert.False(kit.Watcher.Armed);
        kit.Time.Advance(TimeSpan.FromMinutes(1));
        kit.Watcher.NoteCliPoll();
        kit.Watcher.RequestRead();
        Assert.Single(kit.Runs);
    }

    [Fact]
    public async Task AFailedReadKeepsTheRequestsItKnew()
    {
        var kit = new Kit(Line(("a", "AAAAAA", In(600))));
        kit.Servers.Running = true;
        await kit.StartAsync();
        kit.List.Lines.Clear();
        kit.List.Fail(1, "wsl.exe did not answer");
        await kit.TickAsync(ApprovalWatcher.ReadEvery);
        Assert.Single(kit.Watcher.Pending);
        Assert.Empty(kit.Gone);
        Assert.False(kit.Watcher.Unavailable);
    }
}

/// <summary>Answering: only the person's click, with the tray's person environment and no --yes.</summary>
public class ApprovalAnswerTests
{
    private static async Task<(ApprovalPollingTests.Kit Kit, ApprovalRequest Request)> WaitingAsync()
    {
        var kit = new ApprovalPollingTests.Kit(ApprovalPollingTests.Line(("a", "AAAAAA", ApprovalPollingTests.In(600))));
        kit.Servers.Running = true;
        await kit.StartAsync();
        return (kit, kit.Watcher.Pending.Single());
    }

    [Fact]
    public async Task NothingAnswersWithoutAClick()
    {
        var (kit, _) = await WaitingAsync();
        for (var i = 0; i < 3; i++) await kit.TickAsync(ApprovalWatcher.ReadEvery);
        kit.Watcher.NoteCliPoll();
        kit.Watcher.RequestRead();
        kit.Show(ApprovalPollingTests.Line()); // and it leaves
        await kit.TickAsync(ApprovalWatcher.ReadEvery);
        Assert.Single(kit.Arrived);
        Assert.Single(kit.Gone);
        Assert.DoesNotContain(kit.Runs, args => args.Contains("approve") || args.Contains("reject"));
        Assert.All(kit.Runner.Runs, run => Assert.False(run.Env.ContainsKey(ApprovalWatcher.ApproverVariable)));
    }

    [Theory]
    [InlineData(ApprovalAnswer.Approve, "approve")]
    [InlineData(ApprovalAnswer.Reject, "reject")]
    public async Task AnAnswerRunsTheCommandAsTheTrayAndForgetsTheRequestQuietly(ApprovalAnswer answer, string verb)
    {
        var (kit, request) = await WaitingAsync();
        kit.Runner.On(verb).Print("""{"schema_version":1,"approval":{"code":"AAAAAA","state":"approved"}}""");
        var outcome = await kit.Watcher.AnswerAsync(request, answer, TestContext.Current.CancellationToken);
        Assert.IsType<ApprovalOutcome.Done>(outcome);
        var run = kit.Runner.Runs.Single(r => r.Args[0] == verb);
        Assert.Equal([verb, "AAAAAA", "--json"], run.Args);
        Assert.DoesNotContain("--yes", run.Args);
        Assert.Equal("tray", run.Env["BENCHBAR_APPROVER"]);
        Assert.Equal("0", run.Env["BENCHBAR_NONINTERACTIVE"]);
        Assert.Empty(kit.Watcher.Pending);
        await kit.TickAsync(ApprovalWatcher.ReadEvery); // a list read before the CLI wrote the answer cannot bring it back
        Assert.Empty(kit.Watcher.Pending);
        Assert.Empty(kit.Gone);
    }

    [Fact]
    public async Task ARefusalForARequestThatLeftIsGoneNotAnError()
    {
        var (kit, request) = await WaitingAsync();
        kit.Runner.On("approve").Fail(1, "No request waits with the code AAAAAA.");
        kit.Show(ApprovalPollingTests.Line());
        var outcome = await kit.Watcher.AnswerAsync(request, ApprovalAnswer.Approve, TestContext.Current.CancellationToken);
        Assert.Equal(new ApprovalOutcome.Gone(ApprovalGone.AnsweredElsewhere), outcome);
    }

    [Fact]
    public async Task ARefusalForARequestThatStillWaitsSaysWhy()
    {
        var (kit, request) = await WaitingAsync();
        kit.Runner.On("approve").Fail(1, "benchbar approve needs a person at a terminal, and this run has none.");
        var outcome = await kit.Watcher.AnswerAsync(request, ApprovalAnswer.Approve, TestContext.Current.CancellationToken);
        var failed = Assert.IsType<ApprovalOutcome.Failed>(outcome);
        Assert.Contains("needs a person at a terminal", failed.Message);
        Assert.Single(kit.Watcher.Pending);
    }

    [Fact]
    public async Task AnUnsafeCodeNeverReachesTheCommandLine()
    {
        var (kit, request) = await WaitingAsync();
        var outcome = await kit.Watcher.AnswerAsync(request with { Code = "--yes" }, ApprovalAnswer.Approve, TestContext.Current.CancellationToken);
        Assert.IsType<ApprovalOutcome.Failed>(outcome);
        Assert.All(kit.Runs, args => Assert.Equal("approvals", args[0]));
    }

    /// <summary>
    /// The source keeps the rule: the answer is called from the review model only, and the model's submit from the window's Approve and
    /// Reject buttons only. A notification, the menu, a read or a link has no path to it.
    /// </summary>
    [Fact]
    public void OnlyTheWindowsButtonsReachTheAnswer()
    {
        var root = SourceRoot();
        var sources = new[] { "Tray.Core", "BenchBarTray" }
            .SelectMany(d => Directory.EnumerateFiles(Path.Combine(root, d), "*.cs", SearchOption.AllDirectories))
            .Where(f => !f.Contains($"{Path.DirectorySeparatorChar}obj{Path.DirectorySeparatorChar}") && !f.Contains($"{Path.DirectorySeparatorChar}bin{Path.DirectorySeparatorChar}"))
            .ToDictionary(f => Path.GetFileName(f), File.ReadAllText);
        var answerCallers = sources.Where(s => s.Value.Contains(".AnswerAsync(")).Select(s => s.Key).ToList();
        Assert.Equal(["App.Approvals.cs"], answerCallers);
        Assert.Contains("new ApprovalReviewModel(request, (r, answer) => watcher.AnswerAsync(r, answer))", sources["App.Approvals.cs"]);
        var submitCallers = sources.Where(s => s.Value.Contains(".SubmitAsync(ApprovalAnswer.")).Select(s => s.Key).ToList();
        Assert.Equal(["ApprovalWindow.cs"], submitCallers);
        var window = sources["ApprovalWindow.cs"];
        Assert.Equal(2, CountOf(window, "SubmitAsync("));
        Assert.Contains("Reject = Ui.Button(UiText.Get(\"ApprovalReject\"), () => Model.SubmitAsync(ApprovalAnswer.Reject).Forget());", window);
        Assert.Contains("Approve = Ui.Button(UiText.Get(\"ApprovalApprove\"), () => Model.SubmitAsync(ApprovalAnswer.Approve).Forget());", window);
        Assert.Equal(["ApprovalWatcher.cs"], sources.Where(s => s.Value.Contains("\"approve\"")).Select(s => s.Key));
    }

    private static string SourceRoot()
    {
        for (var dir = new DirectoryInfo(AppContext.BaseDirectory); dir is not null; dir = dir.Parent)
        {
            if (File.Exists(Path.Combine(dir.FullName, "BenchBarTray.sln"))) return dir.FullName;
        }
        throw new DirectoryNotFoundException("BenchBarTray.sln not found above " + AppContext.BaseDirectory);
    }

    private static int CountOf(string text, string part)
    {
        var count = 0;
        for (var i = text.IndexOf(part, StringComparison.Ordinal); i >= 0; i = text.IndexOf(part, i + part.Length, StringComparison.Ordinal)) count++;
        return count;
    }
}

/// <summary>One review window's state, without a window.</summary>
public class ApprovalReviewModelTests
{
    private static ApprovalRequest Request() => ApprovalJson.ParseList(CliFixture.Doc("approvals.json"))[0];

    [Fact]
    public async Task ApproveSettlesWithTheOutcome()
    {
        var asked = new List<ApprovalAnswer>();
        var model = new ApprovalReviewModel(Request(), (_, a) => { asked.Add(a); return Task.FromResult<ApprovalOutcome>(new ApprovalOutcome.Done()); });
        Assert.Equal(ApprovalPhase.Ready, model.Phase);
        Assert.Empty(asked); // a new model answers nothing by itself
        await model.SubmitAsync(ApprovalAnswer.Approve);
        Assert.Equal([ApprovalAnswer.Approve], asked);
        Assert.True(model.Settled);
        Assert.Equal("Approved", model.Title);
        Assert.False(model.Warning);
        await model.SubmitAsync(ApprovalAnswer.Reject); // after the end: nothing
        Assert.Single(asked);
    }

    [Fact]
    public async Task ASecondClickWhileTheFirstRunsDoesNothing()
    {
        var gate = new TaskCompletionSource<ApprovalOutcome>();
        var calls = 0;
        var model = new ApprovalReviewModel(Request(), (_, _) => { calls++; return gate.Task; });
        var first = model.SubmitAsync(ApprovalAnswer.Reject);
        Assert.Equal(ApprovalPhase.Running, model.Phase);
        Assert.False(model.CanAnswer);
        await model.SubmitAsync(ApprovalAnswer.Approve);
        gate.SetResult(new ApprovalOutcome.Done());
        await first;
        Assert.Equal(1, calls);
        Assert.Equal("Rejected", model.Title);
    }

    [Fact]
    public async Task AFailureBringsTheButtonsBackWithTheReason()
    {
        var model = new ApprovalReviewModel(Request(), (_, _) => Task.FromResult<ApprovalOutcome>(new ApprovalOutcome.Failed("no terminal")));
        await model.SubmitAsync(ApprovalAnswer.Approve);
        Assert.Equal(ApprovalPhase.Failed, model.Phase);
        Assert.True(model.CanAnswer);
        Assert.Equal("BenchBar could not record the answer", model.Title);
        Assert.Equal("no terminal", model.Detail);
    }

    [Theory]
    [InlineData(ApprovalGone.Expired, "This request ran out")]
    [InlineData(ApprovalGone.AnsweredElsewhere, "This request was answered somewhere else")]
    public void ARequestThatLeftEndsTheWindowWithALine(ApprovalGone reason, string title)
    {
        var model = new ApprovalReviewModel(Request(), (_, _) => throw new InvalidOperationException("must not answer"));
        model.Gone(reason);
        Assert.True(model.Settled);
        Assert.True(model.Warning);
        Assert.Equal(title, model.Title);
        model.Gone(ApprovalGone.AnsweredElsewhere); // once
        Assert.Equal(title, model.Title);
    }

    [Fact]
    public async Task OwnAnswerWinsOverALeaveSeenWhileItRan()
    {
        var gate = new TaskCompletionSource<ApprovalOutcome>();
        var model = new ApprovalReviewModel(Request(), (_, _) => gate.Task);
        var run = model.SubmitAsync(ApprovalAnswer.Approve);
        model.Gone(ApprovalGone.AnsweredElsewhere); // a read landed after the CLI wrote this answer
        gate.SetResult(new ApprovalOutcome.Done());
        await run;
        Assert.Equal("Approved", model.Title);
    }
}
