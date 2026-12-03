using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;
using BenchBar.Tray.Core;

namespace BenchBar.Tray;

/// <summary>
/// One small window per approval request, opened from its notification or the tray menu: the code, the tool, the bench, who asked, the
/// time left, the arguments and the whole plan, then Not Now, Reject and Approve. Approve is never the default button: Enter is Not Now,
/// and so is Esc, and both only close the window. Closing it answers nothing; the request stays open (the agent still waits, and the menu
/// opens it again) until it runs out or somebody answers it. A request that leaves while the window is open ends it with a short line.
/// </summary>
internal sealed class ApprovalWindow : Window
{
    private readonly Func<DateTimeOffset> _now;
    private readonly TextBlock _timeLeft = new() { FontSize = 14, Padding = new Thickness(2, 0, 0, 0) };
    private readonly (UIElement Caption, UIElement Value) _timeRow;
    private readonly TextBlock _status = new() { FontSize = 14, FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap, Visibility = Visibility.Collapsed };
    private readonly TextBlock _detail = new() { FontSize = 13, TextWrapping = TextWrapping.Wrap, Opacity = 0.9, Visibility = Visibility.Collapsed };
    private readonly StackPanel _answerBar = new() { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
    private readonly DispatcherTimer _ticker = new(DispatcherPriority.Background) { Interval = TimeSpan.FromSeconds(1) };

    public ApprovalWindow(ApprovalReviewModel model, ResolvedTheme theme, Func<DateTimeOffset>? now = null)
    {
        Model = model;
        _now = now ?? (() => DateTimeOffset.UtcNow);
        var request = model.Request;
        Title = ApprovalText.WindowTitle(request);
        Width = 600;
        SizeToContent = SizeToContent.Height;
        MaxHeight = Math.Max(360, SystemParameters.WorkArea.Height * 0.85);
        ResizeMode = ResizeMode.CanMinimize;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        ShowInTaskbar = true;
        Ui.ApplyTheme(this, theme);
        Ui.Name(this, Title);

        var head = new StackPanel { Margin = new Thickness(24, 20, 24, 8) };
        head.Children.Add(Ui.Text(ApprovalText.Heading(request), 18, FontWeights.SemiBold));
        head.Children.Add(Ui.Text(ApprovalText.Explanation(request), 14, opacity: 0.85, margin: new Thickness(0, 6, 0, 0)));

        var grid = new Grid { Margin = new Thickness(0, 4, 0, 12) };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        var code = Ui.Mono(request.Code);
        code.FontSize = 18;
        code.FontWeight = FontWeights.SemiBold;
        Ui.Name(code, UiText.Get("ApprovalCode"));
        AddRow(grid, UiText.Get("ApprovalCode"), code);
        AddRow(grid, UiText.Get("ApprovalTool"), Named(Ui.Mono(request.Tool), "ApprovalTool"));
        if (ApprovalText.Bench(request) is { } bench) AddRow(grid, UiText.Get("ApprovalBench"), Named(Selectable(bench), "ApprovalBench"));
        if (ApprovalText.Client(request) is { } client) AddRow(grid, UiText.Get("ApprovalAskedBy"), Named(Selectable(client), "ApprovalAskedBy"));
        _timeRow = AddRow(grid, UiText.Get("ApprovalTimeLeft"), _timeLeft);
        Ui.Name(_timeLeft, UiText.Get("ApprovalTimeLeft"));

        var body = new StackPanel { Margin = new Thickness(24, 0, 24, 0) };
        body.Children.Add(grid);
        body.Children.Add(Block(UiText.Get("ApprovalArguments"), request.ArgumentsText, UiText.Get("ApprovalNoArguments")));
        body.Children.Add(Block(UiText.Get("ApprovalPlan"), request.Plan ?? "", UiText.Get("ApprovalNoPlan")));
        body.Children.Add(Ui.Text(UiText.Get("ApprovalNote"), 12, opacity: 0.75, margin: new Thickness(0, 4, 0, 8)));

        NotNow = Ui.Button(UiText.Get("ApprovalNotNow"), Close);
        // Enter and Esc both mean Not Now: neither key can approve
        NotNow.IsDefault = NotNow.IsCancel = true;
        Reject = Ui.Button(UiText.Get("ApprovalReject"), () => Model.SubmitAsync(ApprovalAnswer.Reject).Forget());
        Approve = Ui.Button(UiText.Get("ApprovalApprove"), () => Model.SubmitAsync(ApprovalAnswer.Approve).Forget());
        Approve.Margin = new Thickness(0);
        Done = Ui.Button(UiText.Get("ApprovalDone"), Close);
        Done.Margin = new Thickness(0);
        Done.Visibility = Visibility.Collapsed;
        _answerBar.Children.Add(NotNow);
        _answerBar.Children.Add(Reject);
        _answerBar.Children.Add(Approve);
        _answerBar.Children.Add(Done);

        var foot = new StackPanel { Margin = new Thickness(24, 8, 24, 20) };
        foot.Children.Add(Ui.Live(_status));
        foot.Children.Add(_detail);
        _answerBar.Margin = new Thickness(0, 10, 0, 0);
        foot.Children.Add(_answerBar);

        var layout = new Grid();
        layout.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        layout.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        layout.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        var scroll = new ScrollViewer { Content = body, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Focusable = false };
        Grid.SetRow(head, 0);
        Grid.SetRow(scroll, 1);
        Grid.SetRow(foot, 2);
        layout.Children.Add(head);
        layout.Children.Add(scroll);
        layout.Children.Add(foot);
        Content = layout;

        model.Changed += () =>
        {
            if (Dispatcher.CheckAccess()) Refresh();
            else Dispatcher.BeginInvoke(Refresh);
        };
        _ticker.Tick += (_, _) => RefreshTime();
        Loaded += (_, _) =>
        {
            _ticker.Start();
            NotNow.Focus();
        };
        Closed += (_, _) => _ticker.Stop();
        Refresh();
    }

    public ApprovalReviewModel Model { get; }

    public Button NotNow { get; }

    public Button Reject { get; }

    public Button Approve { get; }

    public Button Done { get; }

    /// <summary>The time left as shown (tests).</summary>
    public string TimeLeftText => _timeLeft.Text;

    /// <summary>The outcome or failure lines as shown (tests).</summary>
    public string StatusText => _status.Text + (string.IsNullOrEmpty(_detail.Text) ? "" : "\n" + _detail.Text);

    /// <summary>Draws the model: the buttons, the line, the time.</summary>
    public void Refresh()
    {
        var settled = Model.Settled;
        var running = Model.Phase == ApprovalPhase.Running;
        NotNow.Visibility = Reject.Visibility = Approve.Visibility = settled ? Visibility.Collapsed : Visibility.Visible;
        Done.Visibility = settled ? Visibility.Visible : Visibility.Collapsed;
        Reject.IsEnabled = Approve.IsEnabled = Model.CanAnswer;
        NotNow.IsEnabled = !running;
        if (settled)
        {
            // Done takes Enter and Esc now: the request is over, so nothing is left to answer
            NotNow.IsDefault = NotNow.IsCancel = false;
            Done.IsDefault = Done.IsCancel = true;
            _timeRow.Caption.Visibility = _timeRow.Value.Visibility = Visibility.Collapsed;
            _ticker.Stop();
            if (IsLoaded) Done.Focus();
        }
        _status.Text = Model.Title ?? "";
        _status.Visibility = string.IsNullOrEmpty(Model.Title) ? Visibility.Collapsed : Visibility.Visible;
        _status.Foreground = Model.Phase == ApprovalPhase.Failed ? Ui.CriticalBrush
            : Model.Warning ? Ui.CautionTextBrush
            : (Brush?)TryFindResource("TextFillColorPrimaryBrush") ?? SystemColors.ControlTextBrush;
        _detail.Text = Model.Detail ?? "";
        _detail.Visibility = string.IsNullOrEmpty(Model.Detail) ? Visibility.Collapsed : Visibility.Visible;
        RefreshTime();
    }

    private void RefreshTime()
    {
        if (Model.Settled) return;
        _timeLeft.Text = ApprovalText.TimeLeft(Model.Request.SecondsLeft(_now()));
    }

    private static (UIElement Caption, UIElement Value) AddRow(Grid grid, string label, FrameworkElement value)
    {
        var row = grid.RowDefinitions.Count;
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        var caption = Ui.Text(label, 14, opacity: 0.7, margin: new Thickness(0, 3, 16, 3));
        caption.TextWrapping = TextWrapping.NoWrap;
        Grid.SetRow(caption, row);
        Grid.SetColumn(caption, 0);
        value.Margin = new Thickness(0, 3, 0, 3);
        value.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetRow(value, row);
        Grid.SetColumn(value, 1);
        grid.Children.Add(caption);
        grid.Children.Add(value);
        return (caption, value);
    }

    private static TextBox Named(TextBox box, string key)
    {
        Ui.Name(box, UiText.Get(key));
        return box;
    }

    /// <summary>Plain selectable text in the window's own font (a bench path, a client's name).</summary>
    private static TextBox Selectable(string text)
    {
        var box = Ui.Mono(text);
        box.FontFamily = SystemFonts.MessageFontFamily;
        box.FontSize = 14;
        return box;
    }

    private static Border Block(string title, string text, string empty)
    {
        var panel = new StackPanel();
        panel.Children.Add(Ui.Text(title, 14, FontWeights.SemiBold, margin: new Thickness(0, 0, 0, 4)));
        if (string.IsNullOrEmpty(text))
        {
            panel.Children.Add(Ui.Text(empty, 13, opacity: 0.75));
        }
        else
        {
            var box = Ui.Mono(text);
            Ui.Name(box, title);
            panel.Children.Add(box);
        }
        return new Border
        {
            Child = panel,
            Background = Ui.Card,
            CornerRadius = new CornerRadius(6),
            Padding = new Thickness(12, 10, 12, 10),
            Margin = new Thickness(0, 0, 0, 10),
        };
    }
}
