import Foundation
import Observation

/// Why a request left the list without the person answering it here.
nonisolated enum ApprovalGone: Equatable, Sendable {
    /// Its ten minutes ran out.
    case expired
    /// Somebody answered it elsewhere (a terminal, the tray) or the agent's call took it back.
    case answeredElsewhere
}

/// What became of the person's click on Approve or Reject.
nonisolated enum ApprovalOutcome: Equatable, Sendable {
    case done
    /// The request was no longer open when the CLI was asked.
    case gone(ApprovalGone)
    case failed(String)
}

/// The approval requests that wait for the person, and the one place that looks for them.
///
/// When it looks (the cost at rest is no process at all):
///   - the folder `<state>/mcp-approvals` is watched, as a bench's state folder is: the server
///     writes a record there to ask, and the CLI writes it again to settle it. An event is one
///     look at the folder's file names, and `benchbar approvals --json` runs only when a record
///     file is there (or a request waits and its file is gone).
///   - while a request waits, `benchbar approvals --json` runs every 10 seconds as well, for what
///     the folder cannot say: the request ran out (nobody writes a file for that), and an event
///     a cleanup tool or a moved folder made the watcher miss. It stops with the last request.
///   - once at launch, and when the app becomes active with a watcher that lost its folder.
///
/// The app never writes a record: it reads the list from the CLI and answers through
/// `benchbar approve` and `benchbar reject` (`CLIClient.answer`).
@Observable
final class ApprovalStore {
    /// The requests that wait, oldest first.
    private(set) var pending: [ApprovalRequest] = []

    /// A request the person has not been told about yet (notification, sheet).
    @ObservationIgnored var onNew: ((ApprovalRequest) -> Void)?
    /// A request that left the list while its sheet may be open: it ran out or was answered elsewhere.
    @ObservationIgnored var onGone: ((ApprovalRequest, ApprovalGone) -> Void)?

    static let pollInterval: Duration = .seconds(10)
    static let pollTolerance: Duration = .seconds(3)

    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let client: () -> CLIClient?
    @ObservationIgnored private let sleeper: any PollSleeper
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var watcher: DirectoryWatcher?
    @ObservationIgnored private var known: Set<String> = []
    /// Requests this app answered: a list read before the CLI wrote the answer must not bring one back.
    @ObservationIgnored private var answeredHere: Set<String> = []
    @ObservationIgnored private var checking = false
    @ObservationIgnored private var checkAgain = false
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    /// The CLI has no `approvals` (older than the feature): looked at no more.
    @ObservationIgnored private(set) var unavailable = false

    init(folder: URL = ApprovalStore.defaultFolder, client: @escaping () -> CLIClient?,
         sleeper: any PollSleeper = TaskSleeper(), now: @escaping () -> Date = Date.init) {
        self.folder = folder
        self.client = client
        self.sleeper = sleeper
        self.now = now
    }

    /// `~/.local/state/benchbar/mcp-approvals`: the state folder of the CLI the app ships and
    /// that Homebrew's and the installer's `benchbar` hand off to (`AppCLILink`).
    static var defaultFolder: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".local/state/benchbar/mcp-approvals", isDirectory: true)
    }

    // MARK: looking

    func start() {
        guard watcher == nil else { return }
        let watcher = DirectoryWatcher(target: folder) { [weak self] in self?.requestCheck() }
        watcher.start()
        self.watcher = watcher
        requestCheck()
    }

    func stop() {
        watcher?.stop()
        watcher = nil
        generation += 1
        pollTask = nil
    }

    /// The app became active: a watcher that lost its folder (a cleanup tool) watches again, and looks once.
    func appBecameActive() {
        guard let watcher, watcher.needsRestart else { return }
        watcher.start()
        requestCheck()
    }

    /// One look now, or after the one that runs: events that come together are one look.
    func requestCheck() {
        guard !unavailable else { return }
        if checking {
            checkAgain = true
            return
        }
        Task { await check() }
    }

    /// Whether a record file is in the folder: a look at names, no process. Files of settled requests
    /// stay for a day, so a yes only says that the CLI has to be asked.
    var hasRecordFiles: Bool {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return false }
        return names.contains { $0.hasSuffix(".json") && !$0.hasPrefix(".") }
    }

    /// Reads the list (when a record can be there) and tells what is new and what is gone.
    func check() async {
        guard !unavailable else { return }
        if checking {
            checkAgain = true
            return
        }
        checking = true
        defer { checking = false }
        repeat {
            checkAgain = false
            if hasRecordFiles || !pending.isEmpty {
                await look()
            }
        } while checkAgain
        updatePollLoop()
    }

    private func look() async {
        guard let client = client() else { return }
        Log.poll.info("approvals: reading the list")
        do {
            let list = try await client.approvals()
            reconcile(list)
        } catch {
            if error.isUnknownCommand {
                Log.poll.info("approvals: this CLI has no approvals command")
                unavailable = true
                stop()
                return
            }
            // a failed read says nothing about the requests: the next look tries again
            Log.poll.error("approvals: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Sets the list from what the CLI said. A request not seen before is new; one that is no
    /// longer there is gone, and the clock says whether it ran out.
    func reconcile(_ list: [ApprovalRequest]) {
        let current = now()
        let open = list.filter { $0.isOpen(at: current) && !answeredHere.contains($0.id) }.sorted { $0.created < $1.created }
        let openIDs = Set(open.map(\.id))
        let gone = pending.filter { !openIDs.contains($0.id) }
        let new = open.filter { !known.contains($0.id) }
        pending = open
        known = openIDs
        for request in gone {
            onGone?(request, current.timeIntervalSince1970 >= request.expires ? .expired : .answeredElsewhere)
        }
        for request in new { onNew?(request) }
    }

    // MARK: answering

    /// The person's click. The CLI writes the answer; when it refuses, the list says why (it ran out,
    /// or somebody answered first) and the sheet closes with a line instead of an error.
    func answer(_ request: ApprovalRequest, _ answer: ApprovalAnswer) async -> ApprovalOutcome {
        guard let client = client() else {
            return .failed(String(localized: "The benchbar command line tool is not available."))
        }
        do {
            try await client.answer(answer, code: request.code)
            forget(request)
            return .done
        } catch {
            await look()
            if !pending.contains(where: { $0.id == request.id }) {
                forget(request)
                return .gone(now().timeIntervalSince1970 >= request.expires ? .expired : .answeredElsewhere)
            }
            return .failed(error.localizedDescription)
        }
    }

    /// A request this app answered: out of the list without a word of "answered elsewhere".
    private func forget(_ request: ApprovalRequest) {
        pending.removeAll { $0.id == request.id }
        known.remove(request.id)
        answeredHere.insert(request.id)
        updatePollLoop()
    }

    // MARK: while a request waits

    var isPolling: Bool { pollTask != nil }

    private func updatePollLoop() {
        if pending.isEmpty {
            pollTask?.cancel()
            pollTask = nil
            generation += 1
            return
        }
        guard pollTask == nil else { return }
        generation += 1
        let loop = generation
        pollTask = Task(priority: .utility) { [weak self] in
            await self?.runPollLoop(loop)
        }
    }

    private func runPollLoop(_ loop: Int) async {
        while loop == generation, !pending.isEmpty {
            await sleeper.sleep(for: Self.pollInterval, tolerance: Self.pollTolerance)
            guard loop == generation, !pending.isEmpty else { break }
            await look()
        }
        if loop == generation { pollTask = nil }
        if pending.isEmpty { updatePollLoop() }
    }
}

private extension Error {
    /// The CLI's answer to a command it does not have ("Unknown command: approvals").
    var isUnknownCommand: Bool { (self as? CLIError)?.isUnknownCommand ?? false }
}
