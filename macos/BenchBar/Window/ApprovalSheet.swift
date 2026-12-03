import SwiftUI
import Observation

/// The words of the approval sheet. Pure, so the tests read them without a window.
nonisolated enum ApprovalPresentation {
    static func title(_ request: ApprovalRequest) -> String {
        String(localized: "An agent asks to run \(ApprovalNotice.shown(request.tool))")
    }

    static func explanation(_ request: ApprovalRequest) -> String {
        let code = ApprovalNotice.shown(request.code, limit: 12)
        return String(localized: "Read what it would do, then approve or reject it. Code \(code) is the one the agent names in its chat.")
    }

    /// "9 min 12 s", "42 s" (the app's compact form), and "Ran out" at 0.
    static func timeLeft(seconds: Int) -> String {
        seconds > 0 ? Wording.elapsed(seconds) : String(localized: "Ran out")
    }

    static func approved() -> SheetResult {
        .success(String(localized: "Approved"), String(localized: "The agent's next call of the tool applies the plan, once."))
    }

    static func rejected() -> SheetResult {
        .success(String(localized: "Rejected"), String(localized: "The agent is told that nothing was changed."))
    }

    /// The short line of a request that left while its sheet was open.
    static func gone(_ reason: ApprovalGone) -> SheetResult {
        switch reason {
        case .expired:
            .warning(String(localized: "This request ran out"), String(localized: "Nothing was changed. The agent has to make its plan again."))
        case .answeredElsewhere:
            .warning(String(localized: "This request was answered somewhere else"), String(localized: "Nothing more to do here."))
        }
    }

    /// What the sheet says of who asked: the client's name, as it gave it, in one short line.
    static func client(_ request: ApprovalRequest) -> String? {
        guard let client = request.client, !client.isEmpty else { return nil }
        return ApprovalNotice.shown(client, limit: 80)
    }

    /// The bench the agent named, as it named it (a path stays whole: the person reads which bench it is).
    static func bench(_ request: ApprovalRequest) -> String? {
        guard let bench = request.bench, !bench.isEmpty else { return nil }
        return ApprovalNotice.shown(bench, limit: 200)
    }
}

/// One sheet's state. The answer goes through `ApprovalStore.answer` (the CLI), and a request that
/// leaves while the sheet is open (`gone`) ends it with a short line.
@Observable
final class ApprovalSheetModel {
    let request: ApprovalRequest
    private(set) var phase: SheetPhase = .ready
    /// Nothing more to answer: the sheet shows its outcome and a Done button.
    private(set) var settled = false

    @ObservationIgnored private let answer: (ApprovalRequest, ApprovalAnswer) async -> ApprovalOutcome

    init(request: ApprovalRequest, answer: @escaping (ApprovalRequest, ApprovalAnswer) async -> ApprovalOutcome) {
        self.request = request
        self.answer = answer
    }

    /// Approve or Reject. A second click while the first runs does nothing.
    func submit(_ choice: ApprovalAnswer) async {
        guard !settled, !phase.isRunning else { return }
        phase = .running(choice == .approve ? String(localized: "Approving…") : String(localized: "Rejecting…"))
        switch await answer(request, choice) {
        case .done:
            finish(choice == .approve ? ApprovalPresentation.approved() : ApprovalPresentation.rejected())
        case .gone(let reason):
            gone(reason)
        case .failed(let message):
            // still open: the buttons stay, and the person can try again or answer in a terminal
            phase = .failed(message, title: String(localized: "BenchBar could not record the answer"))
        }
    }

    /// The request ran out or was answered elsewhere.
    func gone(_ reason: ApprovalGone) {
        guard !settled else { return }
        finish(ApprovalPresentation.gone(reason))
    }

    private func finish(_ result: SheetResult) {
        phase = .done(result)
        settled = true
    }
}

/// The sheet: the tool, the bench, the arguments and the whole plan, the code and the time left,
/// then Reject and Approve. Approve is no default button: Return does not approve a plan.
struct ApprovalSheet: View {
    let model: ApprovalSheetModel
    let close: () -> Void

    private var request: ApprovalRequest { model.request }

    var body: some View {
        SheetScaffold(ApprovalPresentation.title(request), explanation: ApprovalPresentation.explanation(request),
                      phase: model.phase, width: .wide) {
            details
        } actions: {
            if model.settled {
                DoneButton(action: close)
            } else {
                let busy = model.phase.isRunning
                Button(String(localized: "Not Now"), action: close).keyboardShortcut(.cancelAction).disabled(busy)
                Button(String(localized: "Reject")) { Task { await model.submit(.reject) } }.disabled(busy)
                Button(String(localized: "Approve")) { Task { await model.submit(.approve) } }
                    .primaryAction().disabled(busy)
            }
        }
    }

    @ViewBuilder private var details: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: WindowMetrics.spacing, verticalSpacing: WindowMetrics.rowSpacing) {
            row(String(localized: "Code")) { Text(request.code).font(.title3.monospaced().weight(.semibold)).textSelection(.enabled) }
            row(String(localized: "Tool")) { Text(request.tool).font(.body.monospaced()).textSelection(.enabled) }
            if let bench = ApprovalPresentation.bench(request) {
                row(String(localized: "Bench")) { Text(bench).textSelection(.enabled) }
            }
            if let client = ApprovalPresentation.client(request) {
                row(String(localized: "Asked by")) { Text(client).textSelection(.enabled) }
            }
            if !model.settled {
                row(String(localized: "Time left")) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(ApprovalPresentation.timeLeft(seconds: request.secondsLeft(at: context.date)))
                            .monospacedDigit()
                    }
                }
            }
        }
        block(String(localized: "Arguments"), text: request.argumentsText, empty: String(localized: "The agent sent no arguments."))
        block(String(localized: "The plan"), text: request.plan ?? "", empty: String(localized: "The request carries no plan. Reject it, and ask the agent to make its plan again."))
        SheetNote(String(localized: "Everything above came from the agent and its client, and BenchBar shows it as text. Approving lets the agent apply this plan once."))
    }

    private func row<Value: View>(_ label: String, @ViewBuilder value: () -> Value) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            value().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func block(_ title: String, text: String, empty: String) -> some View {
        VStack(alignment: .leading, spacing: WindowMetrics.lineSpacing + 2) {
            Text(title).font(.callout.weight(.semibold))
            Text(text.isEmpty ? empty : text)
                .font(text.isEmpty ? .callout : .caption.monospaced())
                .foregroundStyle(text.isEmpty ? .secondary : .primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(WindowMetrics.bannerPadding)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: WindowMetrics.cornerRadius))
        }
    }
}
