namespace BenchBar.Tray.Core;

/// <summary>Where a review window is.</summary>
public enum ApprovalPhase
{
    /// <summary>Waiting for the person: Not Now, Reject and Approve.</summary>
    Ready,

    /// <summary>An answer runs: the buttons are off.</summary>
    Running,

    /// <summary>The CLI did not record the answer: the line says why, and the buttons are back.</summary>
    Failed,

    /// <summary>Nothing more to answer: the outcome and a Done button.</summary>
    Settled,
}

/// <summary>
/// One review window's state. The answer goes through <see cref="ApprovalWatcher.AnswerAsync"/>, and only from <see cref="SubmitAsync"/>,
/// which only the window's Approve and Reject buttons call. A request that leaves while the window is open (<see cref="Gone"/>) ends it with
/// a short line. Closing the window (Not Now, Esc, the close box) answers nothing: the request stays open until it runs out.
/// </summary>
public sealed class ApprovalReviewModel
{
    private readonly Func<ApprovalRequest, ApprovalAnswer, Task<ApprovalOutcome>> _answer;

    public ApprovalReviewModel(ApprovalRequest request, Func<ApprovalRequest, ApprovalAnswer, Task<ApprovalOutcome>> answer)
    {
        Request = request;
        _answer = answer;
    }

    public ApprovalRequest Request { get; }

    public ApprovalPhase Phase { get; private set; } = ApprovalPhase.Ready;

    /// <summary>The line under the buttons while running or failed, or the outcome's title once settled.</summary>
    public string? Title { get; private set; }

    /// <summary>The outcome's second line, or the CLI's refusal.</summary>
    public string? Detail { get; private set; }

    /// <summary>A settled outcome that is a warning (ran out, answered elsewhere), not a success.</summary>
    public bool Warning { get; private set; }

    public bool Settled => Phase == ApprovalPhase.Settled;

    public bool CanAnswer => Phase is ApprovalPhase.Ready or ApprovalPhase.Failed;

    /// <summary>Raised on the caller's thread after every change.</summary>
    public event Action? Changed;

    /// <summary>Approve or Reject. A second click while the first runs, or after the end, does nothing.</summary>
    public async Task SubmitAsync(ApprovalAnswer choice)
    {
        if (!CanAnswer) return;
        Phase = ApprovalPhase.Running;
        Title = choice == ApprovalAnswer.Approve ? UiText.Get("ApprovalApproving") : UiText.Get("ApprovalRejecting");
        Detail = null;
        Changed?.Invoke();
        ApprovalOutcome outcome;
        try
        {
            outcome = await _answer(Request, choice);
        }
        catch (Exception ex)
        {
            outcome = new ApprovalOutcome.Failed(ex.Message);
        }
        switch (outcome)
        {
            case ApprovalOutcome.Done:
                Finish(choice == ApprovalAnswer.Approve
                    ? (UiText.Get("ApprovalApproved"), UiText.Get("ApprovalApprovedBody"))
                    : (UiText.Get("ApprovalRejected"), UiText.Get("ApprovalRejectedBody")), warning: false);
                break;
            case ApprovalOutcome.Gone gone:
                Gone(gone.Reason);
                break;
            case ApprovalOutcome.Failed failed:
                // still open: the buttons come back, and the person can try again or answer in a terminal
                if (Settled) return; // the request left while the answer ran
                Phase = ApprovalPhase.Failed;
                Title = UiText.Get("ApprovalNotRecorded");
                Detail = failed.Message;
                Changed?.Invoke();
                break;
        }
    }

    /// <summary>The request ran out or was answered elsewhere.</summary>
    public void Gone(ApprovalGone reason)
    {
        if (Settled) return;
        Finish(ApprovalText.Gone(reason), warning: true);
    }

    private void Finish((string Title, string Body) result, bool warning)
    {
        Phase = ApprovalPhase.Settled;
        Title = result.Title;
        Detail = result.Body;
        Warning = warning;
        Changed?.Invoke();
    }
}
