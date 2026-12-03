import Foundation
import Testing
import UserNotifications
@testable import BenchBar

/// The notice, the sheet's words and the sheet's state.
@Suite("Approval notice and sheet")
struct ApprovalPresentationTests {
    func request(tool: String = "benchbar_app_add", bench: String? = "/Users/you/dev/main-v16-bench", client: String? = "claude-code",
                 code: String = "K7P2QX", expires: Double = 2_000) -> ApprovalRequest {
        ApprovalRequest(id: "0f3a9c61d2b84e57", code: code, tool: tool, plan: "Add hrms", bench: bench, client: client,
                        created: expires - 600, expires: expires, state: "pending")
    }

    // MARK: the notice

    @Test func theNoticeNamesTheToolTheBenchAndTheCode() {
        let notice = ApprovalNotice.make(request())
        #expect(notice.title == "An agent asks to run benchbar_app_add on main-v16-bench")
        #expect(notice.body.contains("K7P2QX"))
        #expect(notice.identifier == "benchbar.approval.0f3a9c61d2b84e57")
        #expect(notice.thread == ApprovalNotice.thread)
        #expect(notice.category == ApprovalNotice.category)
        #expect(notice.approval == "K7P2QX")
        #expect(notice.sound)
    }

    @Test func aBenchNamedByNameOrNotAtAll() {
        #expect(ApprovalNotice.title(request(bench: "main-v16-bench")) == "An agent asks to run benchbar_app_add on main-v16-bench")
        #expect(ApprovalNotice.title(request(bench: nil)) == "An agent asks to run benchbar_app_add")
        #expect(ApprovalNotice.title(request(bench: "  ")) == "An agent asks to run benchbar_app_add")
    }

    /// The bench, the tool and the client came from the agent: one short line of text, nothing else.
    @Test func whatTheAgentSaidIsOneShortCleanLine() {
        let loud = "evil\n\u{1B}[31m" + String(repeating: "x", count: 200)
        let title = ApprovalNotice.title(request(bench: loud))
        #expect(!title.contains("\n"))
        #expect(!title.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) })
        #expect(title.count < 150)
        #expect(title.hasSuffix("…"))
    }

    @Test func theBannerHasNoButtonThatAnswers() {
        let category = ApprovalNotice.systemCategory()
        #expect(category.identifier == ApprovalNotice.category)
        #expect(category.actions.map(\.identifier) == [ApprovalNotice.approveAction, ApprovalNotice.rejectAction])
        #expect(category.actions.map(\.title) == ["Review and Approve", "Review and Reject"])
        // each opens the app (on the sheet); none is destructive or authenticates its way to a yes
        for action in category.actions {
            #expect(action.options == [.foreground])
            #expect(!(action is UNTextInputNotificationAction))
        }
    }

    @Test func theNoticeGoesThroughTheNotifierWithItsCodeAndCategory() async throws {
        let center = NotifierDeliveryTests.FakeCenter(.allowed)
        let defaults = try #require(UserDefaults(suiteName: "ApprovalPresentationTests.\(UUID().uuidString)"))
        let settings = AppSettings(defaults: defaults, findEditors: { [] })
        settings.notificationsEnabled = true
        let notifier = Notifier(settings: settings, center: center)
        #expect(await notifier.post(request()) == .sent)
        let sent = try #require(center.sent.first)
        #expect(sent.category == ApprovalNotice.category)
        #expect(sent.approval == "K7P2QX")

        settings.notificationsEnabled = false
        #expect(await notifier.post(request()) == .switchedOff, "the app opens the sheet itself then")
    }

    // MARK: the sheet's words

    @Test func theTimeLeftReadsInTheAppsCompactForm() {
        #expect(ApprovalPresentation.timeLeft(seconds: 552) == "9 min 12 s")
        #expect(ApprovalPresentation.timeLeft(seconds: 42) == "42 s")
        #expect(ApprovalPresentation.timeLeft(seconds: 0) == "Ran out")
        #expect(ApprovalPresentation.timeLeft(seconds: -5) == "Ran out")
    }

    @Test func theSheetTitleAndLines() {
        let r = request()
        #expect(ApprovalPresentation.title(r) == "An agent asks to run benchbar_app_add")
        #expect(ApprovalPresentation.explanation(r).contains("K7P2QX"))
        #expect(ApprovalPresentation.bench(r) == "/Users/you/dev/main-v16-bench", "the sheet shows the bench as named, path and all")
        #expect(ApprovalPresentation.client(r) == "claude-code")
        #expect(ApprovalPresentation.client(request(client: nil)) == nil)
        #expect(ApprovalPresentation.client(request(client: "")) == nil)
    }

    @Test func theLinesOfARequestThatLeft() {
        #expect(ApprovalPresentation.gone(.expired).title == "This request ran out")
        #expect(ApprovalPresentation.gone(.expired).kind == .warning)
        #expect(ApprovalPresentation.gone(.answeredElsewhere).title == "This request was answered somewhere else")
        #expect(ApprovalPresentation.approved().title == "Approved")
        #expect(ApprovalPresentation.rejected().title == "Rejected")
    }

    @Test func noWordOfThemHasADash() {
        let texts = [ApprovalPresentation.approved(), ApprovalPresentation.rejected(), ApprovalPresentation.gone(.expired), ApprovalPresentation.gone(.answeredElsewhere)]
            .flatMap { [$0.title, $0.detail ?? ""] }
            + [ApprovalNotice.title(request()), ApprovalNotice.body(request()), ApprovalPresentation.explanation(request())]
        for text in texts {
            #expect(!text.contains("\u{2014}") && !text.contains("\u{2013}"), "\(text)")
        }
    }

    // MARK: the sheet's state

    /// An answer function the test settles by hand.
    final class Answers: @unchecked Sendable {
        private let lock = NSLock()
        private var _asked: [(String, ApprovalAnswer)] = []
        var outcome: ApprovalOutcome = .done
        var asked: [(String, ApprovalAnswer)] { lock.withLock { _asked } }
        func answer(_ request: ApprovalRequest, _ choice: ApprovalAnswer) async -> ApprovalOutcome {
            lock.withLock { _asked.append((request.code, choice)) }
            return outcome
        }
    }

    func model(_ answers: Answers) -> ApprovalSheetModel {
        ApprovalSheetModel(request: request()) { await answers.answer($0, $1) }
    }

    @Test func approvingEndsTheSheetWithItsOutcome() async {
        let answers = Answers()
        let model = model(answers)
        #expect(model.phase == .ready)
        await model.submit(.approve)
        #expect(model.settled)
        #expect(model.phase == .done(ApprovalPresentation.approved()))
        #expect(answers.asked.map(\.0) == ["K7P2QX"])
        #expect(answers.asked.first?.1 == .approve)
    }

    @Test func rejectingEndsItToo() async {
        let answers = Answers()
        let model = model(answers)
        await model.submit(.reject)
        #expect(model.phase == .done(ApprovalPresentation.rejected()))
        #expect(answers.asked.first?.1 == .reject)
    }

    @Test func aSettledSheetAnswersNothingMore() async {
        let answers = Answers()
        let model = model(answers)
        await model.submit(.approve)
        await model.submit(.reject)
        #expect(answers.asked.count == 1)
        #expect(model.phase == .done(ApprovalPresentation.approved()))
    }

    @Test func aFailureKeepsTheSheetOpenForAnotherTry() async {
        let answers = Answers()
        answers.outcome = .failed("no terminal")
        let model = model(answers)
        await model.submit(.approve)
        #expect(!model.settled)
        guard case .failed(let message, _) = model.phase else { Issue.record("expected failed, got \(model.phase)"); return }
        #expect(message == "no terminal")
        answers.outcome = .done
        await model.submit(.approve)
        #expect(model.settled)
        #expect(answers.asked.count == 2)
    }

    @Test func aRequestThatLeftEndsTheSheetWithAShortLine() async {
        let answers = Answers()
        let model = model(answers)
        model.gone(.expired)
        #expect(model.settled)
        #expect(model.phase == .done(ApprovalPresentation.gone(.expired)))
        // a late click does nothing, and a second "gone" does not overwrite the first
        await model.submit(.approve)
        model.gone(.answeredElsewhere)
        #expect(answers.asked.isEmpty)
        #expect(model.phase == .done(ApprovalPresentation.gone(.expired)))
    }

    @Test func aRefusalBecauseItWasAnsweredFirstEndsTheSheetThatWay() async {
        let answers = Answers()
        answers.outcome = .gone(.answeredElsewhere)
        let model = model(answers)
        await model.submit(.approve)
        #expect(model.phase == .done(ApprovalPresentation.gone(.answeredElsewhere)))
    }
}
