using System.Text.Json.Nodes;
using System.Windows;
using System.Windows.Controls;
using BenchBar.Tray.Core;
using Xunit;
using static BenchBar.Tray.Tests.PageKit;

namespace BenchBar.Tray.Tests;

/// <summary>The review window of an approval request (issue 452, phase 3) and the tray menu item. Nothing is shown.</summary>
public class ApprovalWindowTests
{
    private static readonly DateTimeOffset Now = DateTimeOffset.FromUnixTimeSeconds(1796138460);

    private static ApprovalRequest Request()
    {
        var doc = JsonNode.Parse(string.Join("\n", BenchBar.Tray.TestSupport.FixtureFiles.CliLines("approvals.json")))!.AsObject();
        return ApprovalJson.ParseList(doc)[0];
    }

    private static (ApprovalWindow Window, List<ApprovalAnswer> Asked) Make(ApprovalOutcome? outcome = null)
    {
        var asked = new List<ApprovalAnswer>();
        var model = new ApprovalReviewModel(Request(), (_, answer) =>
        {
            asked.Add(answer);
            return Task.FromResult(outcome ?? new ApprovalOutcome.Done());
        });
        return (new ApprovalWindow(model, new ResolvedTheme(true, true), () => Now), asked);
    }

    private static IEnumerable<string> Texts(DependencyObject root) =>
        Walk(root).OfType<TextBlock>().Select(t => t.Text).Concat(Walk(root).OfType<TextBox>().Select(t => t.Text));

    [Fact]
    public void ItShowsTheCodeToolBenchClientTimeArgumentsAndPlan() => Sta.Run(() =>
    {
        var (window, _) = Make();
        var texts = Texts(window).ToList();
        Assert.Equal("Approval request K7P2QX", window.Title);
        Assert.Contains("An agent asks to run benchbar_app_add", texts);
        Assert.Contains("K7P2QX", texts);
        Assert.Contains("benchbar_app_add", texts);
        Assert.Contains("/Users/you/dev/main-v16-bench", texts);
        Assert.Contains("claude-code", texts);
        Assert.Equal("9 min 0 s", window.TimeLeftText);
        Assert.Contains(texts, t => t.Contains("\"install_on\"", StringComparison.Ordinal));
        Assert.Contains(texts, t => t.StartsWith("Add hrms (version-16) to main-v16-bench", StringComparison.Ordinal));
    });

    [Fact]
    public void EnterAndEscAreNotNowAndNeverApprove() => Sta.Run(() =>
    {
        var (window, _) = Make();
        Assert.True(window.NotNow.IsDefault);
        Assert.True(window.NotNow.IsCancel);
        Assert.False(window.Approve.IsDefault);
        Assert.False(window.Approve.IsCancel);
        Assert.False(window.Reject.IsDefault);
        Assert.False(window.Reject.IsCancel);
        Assert.Equal(["Not Now", "Reject", "Approve"], new[] { window.NotNow, window.Reject, window.Approve }.Select(b => (string)b.Content));
    });

    [Fact]
    public void NotNowAnswersNothing() => Sta.Run(() =>
    {
        var (window, asked) = Make();
        Click(window.NotNow);
        Assert.Empty(asked);
    });

    [Fact]
    public void ApproveIsOneAnswerAndEndsWithDone() => Sta.Run(() =>
    {
        var (window, asked) = Make();
        Click(window.Approve);
        Assert.Equal([ApprovalAnswer.Approve], asked);
        Assert.Equal(Visibility.Collapsed, window.Approve.Visibility);
        Assert.Equal(Visibility.Collapsed, window.Reject.Visibility);
        Assert.Equal(Visibility.Visible, window.Done.Visibility);
        Assert.True(window.Done.IsDefault && window.Done.IsCancel);
        Assert.False(window.NotNow.IsDefault);
        Assert.StartsWith("Approved", window.StatusText);
    });

    [Fact]
    public void RejectIsTheOtherAnswer() => Sta.Run(() =>
    {
        var (window, asked) = Make();
        Click(window.Reject);
        Assert.Equal([ApprovalAnswer.Reject], asked);
        Assert.StartsWith("Rejected", window.StatusText);
    });

    [Fact]
    public void AFailureKeepsTheButtonsAndSaysWhy() => Sta.Run(() =>
    {
        var (window, _) = Make(new ApprovalOutcome.Failed("benchbar approve needs a person at a terminal"));
        Click(window.Approve);
        Assert.True(window.Approve.IsEnabled);
        Assert.Equal(Visibility.Visible, window.Approve.Visibility);
        Assert.Contains("needs a person at a terminal", window.StatusText);
    });

    [Theory]
    [InlineData(ApprovalGone.Expired, "This request ran out")]
    [InlineData(ApprovalGone.AnsweredElsewhere, "This request was answered somewhere else")]
    public void ARequestThatLeftEndsTheWindowWithALine(ApprovalGone reason, string line) => Sta.Run(() =>
    {
        var (window, asked) = Make();
        window.Model.Gone(reason);
        Assert.StartsWith(line, window.StatusText);
        Assert.Equal(Visibility.Visible, window.Done.Visibility);
        Assert.Equal(Visibility.Collapsed, window.Approve.Visibility);
        Assert.Empty(asked);
    });

    [Fact]
    public void TheMenuItemIsThereOnlyWhileRequestsWait() => Sta.Run(() =>
    {
        var count = 0;
        var reviewed = 0;
        var menu = new TrayMenu(new TrayMenuModel { ApprovalRequests = () => count, ReviewApprovals = () => reviewed++ });
        menu.RefreshChecks();
        Assert.Equal("Open BenchBar", menu.Headers[0]);
        count = 2;
        menu.RefreshChecks();
        Assert.Equal(["Review 2 approval requests...", "-", "Open BenchBar"], menu.Headers.Take(3));
        menu.Menu.Items.OfType<MenuItem>().First().RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
        Assert.Equal(1, reviewed);
        count = 1;
        menu.RefreshChecks();
        Assert.Equal("Review 1 approval request...", menu.Headers[0]);
        count = 0;
        menu.RefreshChecks();
        Assert.Equal("Open BenchBar", menu.Headers[0]);
    });
}
