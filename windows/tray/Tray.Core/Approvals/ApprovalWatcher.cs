namespace BenchBar.Tray.Core;

/// <summary>
/// The approval requests that wait for the person, and the one place that looks for them. The tray never writes a record: it reads the
/// list with <c>benchbar approvals --json</c> and answers through <c>benchbar approve</c> and <c>benchbar reject</c>
/// (<see cref="AnswerAsync"/>, which only a click in the review window calls).
///
/// When it looks. The records live inside the distro (<c>~/.local/state/benchbar/mcp-approvals</c>), where Windows cannot watch them
/// cheaply, so the rule is (<see cref="NextTick"/>, <see cref="ShouldRead"/>):
/// <list type="bullet">
///   <item>Every <see cref="ScanEvery"/> a look at this user's processes for an MCP server of BenchBar (<see cref="IMcpServerProbe"/>):
///   no child process and no call into WSL.</item>
///   <item>While a request waits, or while such a server runs, <c>approvals --json</c> every <see cref="ReadEvery"/>. Nobody writes a
///   file when a request runs out or is answered in a terminal, so the window learns it from these reads.</item>
///   <item>Otherwise only after a bench poll that asked the CLI anyway (<see cref="NoteCliPoll"/>), at most every
///   <see cref="RestReadEvery"/>, for an agent that runs inside the distro, where Windows sees no server.</item>
/// </list>
/// Asleep or locked (<see cref="IFollowGate"/> paused) there is no timer at all. A stopped distro is never booted for a read.
/// A CLI without the command is not asked again.
/// </summary>
public sealed class ApprovalWatcher : IDisposable
{
    /// <summary>The read while a request waits or an MCP server runs: the Mac app's 10 s.</summary>
    public static readonly TimeSpan ReadEvery = TimeSpan.FromSeconds(10);

    /// <summary>The look at the processes while nothing waits and no server runs.</summary>
    public static readonly TimeSpan ScanEvery = TimeSpan.FromSeconds(15);

    /// <summary>The least time between two reads that ride on the bench poller.</summary>
    public static readonly TimeSpan RestReadEvery = TimeSpan.FromMinutes(5);

    /// <summary>A read of the list; the CLI starts Python inside the distro.</summary>
    public static readonly TimeSpan ReadTimeout = TimeSpan.FromSeconds(30);

    /// <summary>An answer: the CLI reads the request, then writes it.</summary>
    public static readonly TimeSpan AnswerTimeout = TimeSpan.FromSeconds(60);

    /// <summary>The variable that says the tray made the run (checked by the CLI's <c>fl_person_env_ok</c>).</summary>
    public const string ApproverVariable = "BENCHBAR_APPROVER";

    /// <summary>The time to the next tick: the read rate while a request waits or a server runs, else the process look.</summary>
    public static TimeSpan NextTick(bool waiting, bool serverRunning) => waiting || serverRunning ? ReadEvery : ScanEvery;

    /// <summary>Whether a tick reads the list: only while a request waits or a server runs.</summary>
    public static bool ShouldRead(bool waiting, bool serverRunning) => waiting || serverRunning;

    /// <summary>The arguments of an answer; null for a code that must not go onto a command line.</summary>
    public static string[]? AnswerArgs(ApprovalAnswer answer, string code) =>
        ApprovalJson.IsSafeCode(code) ? [answer == ApprovalAnswer.Approve ? "approve" : "reject", code, "--json"] : null;

    /// <summary>The environment of an answer: the tray made the run, a person answers. No <c>--yes</c>: the window is the question.</summary>
    public static SecretEnvironment AnswerEnvironment() =>
        new SecretEnvironment().Set(ApproverVariable, "tray").Set(SetupEnv.NonInteractive, "0");

    private readonly ICliClient _cli;
    private readonly TimeProvider _time;
    private readonly IMcpServerProbe _servers;
    private readonly IDistroProbe? _distroProbe;
    private readonly Func<string?>? _distro;
    private readonly IFollowGate? _gate;
    private readonly ITimer _timer;
    private readonly SemaphoreSlim _reading = new(1, 1);
    private readonly CancellationTokenSource _cts = new();
    private readonly object _lock = new();
    private readonly HashSet<string> _answeredHere = new(StringComparer.Ordinal);

    private IReadOnlyList<ApprovalRequest> _pending = [];
    private DateTimeOffset _lastRead = DateTimeOffset.MinValue;
    private bool _started;
    private bool _armed;
    private bool _serverRunning;
    private bool _unavailable;
    private bool _disposed;
    private int _reads;
    private int _cycles;

    public ApprovalWatcher(ICliClient cli, TimeProvider time, IMcpServerProbe servers, IDistroProbe? distroProbe = null, Func<string?>? distro = null,
        IFollowGate? gate = null)
    {
        _cli = cli;
        _time = time;
        _servers = servers;
        _distroProbe = distroProbe;
        _distro = distro;
        _gate = gate;
        _timer = time.CreateTimer(_ => Tick(), null, Timeout.InfiniteTimeSpan, Timeout.InfiniteTimeSpan);
        if (_gate is not null) _gate.Changed += OnGateChanged;
    }

    /// <summary>A request the person has not been told about yet (notification or window). Raised on a pool thread.</summary>
    public event Action<ApprovalRequest>? Arrived;

    /// <summary>A request left the list while its window may be open: it ran out or was answered elsewhere. Raised on a pool thread.</summary>
    public event Action<ApprovalRequest, ApprovalGone>? Gone;

    /// <summary>The list changed (the menu's count). Raised on a pool thread.</summary>
    public event Action? Changed;

    /// <summary>The requests that wait, oldest first.</summary>
    public IReadOnlyList<ApprovalRequest> Pending
    {
        get { lock (_lock) return _pending; }
    }

    /// <summary>Whether the last look found an MCP server.</summary>
    public bool ServerRunning
    {
        get { lock (_lock) return _serverRunning; }
    }

    /// <summary>The CLI has no <c>approvals</c> (older than the feature): it is asked no more.</summary>
    public bool Unavailable
    {
        get { lock (_lock) return _unavailable; }
    }

    /// <summary>How many times the list was read (tests).</summary>
    internal int Reads
    {
        get { lock (_lock) return _reads; }
    }

    /// <summary>How many ticks and requested reads have finished, the rearm included (tests wait on it, never on time).</summary>
    internal int Cycles
    {
        get { lock (_lock) return _cycles; }
    }

    /// <summary>Whether a tick is armed (tests: no timer at all while away).</summary>
    internal bool Armed
    {
        get { lock (_lock) return _armed; }
    }

    /// <summary>Looks now (processes, and the list when a server runs), then follows the rule.</summary>
    public void Start()
    {
        lock (_lock)
        {
            if (_started || _disposed) return;
            _started = true;
        }
        Arm(TimeSpan.Zero);
    }

    /// <summary>The bench poller asked the CLI (the distro is up and a CLI call ran anyway): read too when the last read is old enough.</summary>
    public void NoteCliPoll()
    {
        lock (_lock)
        {
            if (!_started || _disposed || _unavailable || _time.GetUtcNow() - _lastRead < RestReadEvery) return;
        }
        RequestRead();
    }

    /// <summary>Reads the list now (the person opened the menu or a window), whatever the rule says.</summary>
    public void RequestRead()
    {
        lock (_lock)
        {
            if (!_started || _disposed || _unavailable) return;
        }
        Task.Run(async () =>
        {
            await ReadAsync().ConfigureAwait(false);
            Rearm();
            lock (_lock) _cycles++;
        }).Forget();
    }

    /// <summary>
    /// The person's click on Approve or Reject: the only call that answers. The CLI writes the answer; when it refuses, a fresh read
    /// says whether the request ran out or somebody answered first (the window then closes with a line instead of an error).
    /// </summary>
    public async Task<ApprovalOutcome> AnswerAsync(ApprovalRequest request, ApprovalAnswer answer, CancellationToken ct = default)
    {
        if (AnswerArgs(answer, request.Code) is not { } args) return new ApprovalOutcome.Failed(UiText.Get("ApprovalBadCode"));
        var result = await _cli.RunStreamAsync(args, AnswerEnvironment(), AnswerTimeout, _ => { }, ct).ConfigureAwait(false);
        if (result.Ok)
        {
            Forget(request);
            return new ApprovalOutcome.Done();
        }
        await ReadAsync().ConfigureAwait(false);
        bool stillOpen;
        lock (_lock) stillOpen = _pending.Any(p => p.Id == request.Id);
        if (!stillOpen)
        {
            Forget(request);
            return new ApprovalOutcome.Gone(request.HasRunOut(_time.GetUtcNow()) ? ApprovalGone.Expired : ApprovalGone.AnsweredElsewhere);
        }
        return new ApprovalOutcome.Failed(Clean(result.Problem) ?? UiText.Get("ApprovalNotRecorded"));
    }

    /// <summary>Sets the list from what the CLI said (null: the distro is stopped, so only the clock is known). New and gone are raised.</summary>
    internal void Reconcile(IReadOnlyList<ApprovalRequest>? list)
    {
        var now = _time.GetUtcNow();
        List<ApprovalRequest> gone;
        List<ApprovalRequest> fresh;
        bool changed;
        lock (_lock)
        {
            if (_disposed) return;
            var source = list ?? _pending;
            var open = source.Where(r => r.IsOpen(now) && !_answeredHere.Contains(r.Id)).OrderBy(r => r.Created).ToList();
            var openIds = open.Select(r => r.Id).ToHashSet(StringComparer.Ordinal);
            var knownIds = _pending.Select(r => r.Id).ToHashSet(StringComparer.Ordinal);
            gone = _pending.Where(r => !openIds.Contains(r.Id)).ToList();
            fresh = open.Where(r => !knownIds.Contains(r.Id)).ToList();
            changed = gone.Count > 0 || fresh.Count > 0;
            _pending = open;
        }
        foreach (var request in gone) Raise(() => Gone?.Invoke(request, request.HasRunOut(now) ? ApprovalGone.Expired : ApprovalGone.AnsweredElsewhere));
        foreach (var request in fresh) Raise(() => Arrived?.Invoke(request));
        if (changed) Raise(() => Changed?.Invoke());
    }

    private void Forget(ApprovalRequest request)
    {
        bool removed;
        lock (_lock)
        {
            _answeredHere.Add(request.Id);
            var before = _pending.Count;
            _pending = _pending.Where(p => p.Id != request.Id).ToList();
            removed = _pending.Count != before;
        }
        if (removed) Raise(() => Changed?.Invoke());
        Rearm();
    }

    private void Tick()
    {
        lock (_lock)
        {
            _armed = false;
            if (_disposed || _unavailable || Away) return;
        }
        Task.Run(async () =>
        {
            bool server;
            try { server = _servers.AnyRunning(); }
            catch (Exception) { server = false; }
            bool waiting;
            lock (_lock)
            {
                _serverRunning = server;
                waiting = _pending.Count > 0;
            }
            if (ShouldRead(waiting, server)) await ReadAsync().ConfigureAwait(false);
            Rearm();
            lock (_lock) _cycles++;
        }).Forget();
    }

    private async Task ReadAsync()
    {
        var ct = _cts.Token;
        try
        {
            await _reading.WaitAsync(ct).ConfigureAwait(false);
        }
        catch (Exception ex) when (ex is OperationCanceledException or ObjectDisposedException)
        {
            return;
        }
        try
        {
            lock (_lock)
            {
                if (_disposed || _unavailable) return;
            }
            if (_distroProbe is not null && _distro?.Invoke() is { } name && !string.IsNullOrWhiteSpace(name))
            {
                bool running;
                try { running = await _distroProbe.IsRunningAsync(name.Trim(), ct).ConfigureAwait(false); }
                catch (OperationCanceledException) { return; }
                catch (Exception) { return; } // cannot tell: no read, which could boot the distro; the next tick asks again
                if (!running)
                {
                    Reconcile(null); // nothing is read; a request that ran out by the clock still leaves
                    return;
                }
            }
            CliResult<IReadOnlyList<ApprovalRequest>> result;
            try
            {
                result = await _cli.RunJsonAsync(["approvals", "--json"], null, ReadTimeout, ApprovalJson.ParseList, ct).ConfigureAwait(false);
            }
            catch (OperationCanceledException)
            {
                return;
            }
            lock (_lock)
            {
                _lastRead = _time.GetUtcNow();
                _reads++;
            }
            if (result.Ok)
            {
                Reconcile(result.Value);
                return;
            }
            if (IsUnknownCommand(result.Error))
            {
                lock (_lock) _unavailable = true;
                _timer.Change(Timeout.InfiniteTimeSpan, Timeout.InfiniteTimeSpan);
            }
            // any other failure says nothing about the requests: the next read tries again
        }
        finally
        {
            try { _reading.Release(); } catch (ObjectDisposedException) { }
        }
    }

    /// <summary>Only the CLI's own "Unknown command" means a CLI without <c>approvals</c>.</summary>
    internal static bool IsUnknownCommand(string? error) => error?.Contains("Unknown command", StringComparison.OrdinalIgnoreCase) == true;

    private bool Away => _gate?.Pace == FollowPace.Paused;

    private void Rearm()
    {
        bool waiting, server;
        lock (_lock)
        {
            waiting = _pending.Count > 0;
            server = _serverRunning;
        }
        Arm(NextTick(waiting, server));
    }

    private void Arm(TimeSpan delay)
    {
        lock (_lock)
        {
            if (_disposed || !_started || _unavailable || Away) return;
            _armed = true;
            _timer.Change(delay, Timeout.InfiniteTimeSpan);
        }
    }

    private void OnGateChanged()
    {
        lock (_lock)
        {
            if (_disposed || !_started) return;
            if (Away)
            {
                _armed = false;
                _timer.Change(Timeout.InfiniteTimeSpan, Timeout.InfiniteTimeSpan);
                return;
            }
            if (_armed) return;
        }
        Arm(TimeSpan.Zero); // back: look at once
    }

    private static string? Clean(string? text) => string.IsNullOrWhiteSpace(text) ? null : text.Trim();

    private static void Raise(Action raise)
    {
        try { raise(); }
        catch (Exception ex) { Task.FromException(ex).Forget(); } // to the error log; a handler must not stop the looking
    }

    public void Dispose()
    {
        lock (_lock)
        {
            if (_disposed) return;
            _disposed = true;
            _armed = false;
        }
        if (_gate is not null) _gate.Changed -= OnGateChanged;
        _timer.Dispose();
        _cts.Cancel();
        _cts.Dispose();
    }
}
