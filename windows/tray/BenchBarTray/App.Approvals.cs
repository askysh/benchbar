using System.Runtime.InteropServices;
using System.Windows;
using BenchBar.Tray.Core;
using H.NotifyIcon.Core;
using Microsoft.Win32;

namespace BenchBar.Tray;

/// <summary>
/// Approval requests of <c>benchbar mcp</c> (issue 452): a notification that only opens a review window, the window, and the menu item.
/// Nothing here answers a request: only the window's Approve and Reject buttons do (<see cref="ApprovalReviewModel.SubmitAsync"/>).
/// </summary>
public partial class App
{
    private ApprovalWatcher? _approvals;
    private readonly Dictionary<string, ApprovalWindow> _approvalWindows = new(StringComparer.Ordinal);

    /// <summary>The last notification shown was an approval request: a click on it opens the review windows, not the flyout.</summary>
    private bool _toastOpensApprovals;

    /// <summary>Starts looking for requests (the rule is <see cref="ApprovalWatcher"/>'s). Called once the controller exists.</summary>
    private void StartApprovals()
    {
        if (_controller is null) return;
        IMcpServerProbe servers = BenchSourceFactory.FixturesActive ? new NoMcpServerProbe() : new WindowsMcpServerProbe();
        var watcher = _approvals = new ApprovalWatcher(_cli, TimeProvider.System, servers, _probe, () => DistroName.Resolve(_config.Distro), _controller.LogFollow);
        watcher.Arrived += request => Dispatcher.BeginInvoke(() => ApprovalArrived(request));
        watcher.Gone += (request, reason) => Dispatcher.BeginInvoke(() => ApprovalLeft(request, reason));
        _controller.Poller.CliPolled += watcher.NoteCliPoll;
        watcher.Start();
    }

    private void StopApprovals()
    {
        if (_approvals is { } watcher && _controller is not null) _controller.Poller.CliPolled -= watcher.NoteCliPoll;
        _approvals?.Dispose();
        foreach (var window in _approvalWindows.Values.ToList()) window.Close();
    }

    /// <summary>
    /// A new request: a notification with the code. When no notification can show (the tray's switch is off, or Windows holds them back:
    /// notifications off, Do not disturb, a full screen program) the window opens by itself, without taking the focus, so a request
    /// never waits unseen.
    /// </summary>
    private void ApprovalArrived(ApprovalRequest request)
    {
        if (_quitting) return;
        if (!ShowApprovalToast(request)) OpenApproval(request, activate: false);
    }

    private bool ShowApprovalToast(ApprovalRequest request)
    {
        if (!_config.Notifications || !ToastsCanShow() || _icon is null) return false;
        try
        {
            _icon.TrayIcon.ShowNotification(ApprovalText.NoticeTitle(request), ApprovalText.NoticeBody(request), NotificationIcon.Info);
            _toastOpensApprovals = true;
            return true;
        }
        catch (Exception ex)
        {
            _log.Write("approval-toast", ex);
            return false;
        }
    }

    /// <summary>A request ran out or was answered elsewhere: its window, if open, ends with a short line.</summary>
    private void ApprovalLeft(ApprovalRequest request, ApprovalGone reason)
    {
        if (_approvalWindows.TryGetValue(request.Id, out var window)) window.Model.Gone(reason);
    }

    /// <summary>A click on the tray's notification: the review windows after an approval notice, else the flyout as before.</summary>
    private void OnToastClicked()
    {
        if (_toastOpensApprovals && (_approvals?.Pending.Count ?? 0) > 0) ReviewApprovals();
        else ShowFlyout();
    }

    /// <summary>The menu item and the notification: one window per waiting request, in front.</summary>
    private void ReviewApprovals()
    {
        if (_approvals is null) return;
        foreach (var request in _approvals.Pending) OpenApproval(request, activate: true);
        _approvals.RequestRead(); // the person is looking: read the list now, so a request answered meanwhile ends its window
    }

    /// <summary>The request's window; one already open comes forward instead.</summary>
    private void OpenApproval(ApprovalRequest request, bool activate)
    {
        if (_quitting || _approvals is not { } watcher) return;
        if (_approvalWindows.TryGetValue(request.Id, out var open))
        {
            if (activate) WindowFocus.Raise(open);
            return;
        }
        var model = new ApprovalReviewModel(request, (r, answer) => watcher.AnswerAsync(r, answer));
        var window = new ApprovalWindow(model, Theme) { ShowActivated = activate };
        _approvalWindows[request.Id] = window;
        window.Closed += (_, _) =>
        {
            _approvalWindows.Remove(request.Id);
            Awake(false);
        };
        Awake(true);
        if (activate) WindowFocus.Raise(window);
        else window.Show();
    }

    private int ApprovalCount() => _approvals?.Pending.Count ?? 0;

    // --- can a notification show now ---

    private const int QunsAcceptsNotifications = 5;
    private const int QunsApp = 7;

    /// <summary>
    /// Whether Windows shows the tray's notification now: notifications on for this user (<c>ToastEnabled</c>) and the shell's state
    /// (<c>SHQueryUserNotificationState</c>) not busy, presenting, running a full screen program or in quiet time. A failed check says yes.
    /// </summary>
    private static bool ToastsCanShow()
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\PushNotifications");
            if (key?.GetValue("ToastEnabled") is int enabled && enabled == 0) return false;
        }
        catch (Exception ex) when (ex is System.Security.SecurityException or UnauthorizedAccessException or IOException) { }
        try
        {
            if (SHQueryUserNotificationState(out var state) != 0) return true;
            return state is QunsAcceptsNotifications or QunsApp;
        }
        catch (Exception ex) when (ex is DllNotFoundException or EntryPointNotFoundException)
        {
            return true;
        }
    }

    [DllImport("shell32.dll")]
    private static extern int SHQueryUserNotificationState(out int state);
}
