import Foundation

/// One JSON value of an approval request's arguments. The CLI redacts them before it writes the
/// request, and the arguments differ per tool, so the app keeps whatever came and shows it sorted.
nonisolated enum ApprovalValue: Codable, Sendable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([ApprovalValue])
    case object([String: ApprovalValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let value = try? c.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? c.decode(Double.self) {
            self = .number(value)
        } else if let value = try? c.decode(String.self) {
            self = .string(value)
        } else if let value = try? c.decode([ApprovalValue].self) {
            self = .array(value)
        } else {
            self = .object(try c.decode([String: ApprovalValue].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let value): try c.encode(value)
        case .number(let value): try c.encode(value)
        case .string(let value): try c.encode(value)
        case .array(let value): try c.encode(value)
        case .object(let value): try c.encode(value)
        }
    }
}

/// An approval request of `benchbar mcp` (`benchbar approvals --json`): an agent's apply that the
/// person has to approve, because their MCP client cannot ask them. The app reads it and answers
/// through `benchbar approve` and `benchbar reject`; it never writes the record.
///
/// Everything in it but the state came from the agent or from its client (the tool's arguments, the
/// bench it named, its own name, the plan text), so the app shows it as text and nothing else.
nonisolated struct ApprovalRequest: Codable, Sendable, Equatable, Identifiable {
    var id: String
    /// Six characters without 0, O, 1 and I, named in the agent's chat: how the person matches the two.
    var code: String
    var tool: String
    var arguments: [String: ApprovalValue]?
    var planTool: String?
    /// The plan the person is shown, the same text the agent had. Absent in the answer of approve and reject.
    var plan: String?
    var bench: String?
    var client: String?
    /// Seconds since 1970.
    var created: Double
    var expires: Double
    var expiresIn: Int?
    /// pending, approved, rejected, expired or used.
    var state: String
    var decidedAt: Double?
    var decidedBy: String?

    enum CodingKeys: String, CodingKey {
        case id, code, tool, arguments, plan, bench, client, created, expires, state
        case planTool = "plan_tool"
        case expiresIn = "expires_in"
        case decidedAt = "decided_at"
        case decidedBy = "decided_by"
    }
}

nonisolated extension ApprovalRequest {
    /// What a request needs to be answered: the rest has a default, so a CLI that adds or drops a
    /// detail does not hide a request that waits for the person.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id), code: try c.decode(String.self, forKey: .code),
                  tool: try c.decode(String.self, forKey: .tool), arguments: c.lenient(.arguments, nil),
                  planTool: c.lenient(.planTool, nil), plan: c.lenient(.plan, nil), bench: c.lenient(.bench, nil),
                  client: c.lenient(.client, nil), created: try c.decode(Double.self, forKey: .created),
                  expires: try c.decode(Double.self, forKey: .expires), expiresIn: c.lenient(.expiresIn, nil),
                  state: try c.decode(String.self, forKey: .state), decidedAt: c.lenient(.decidedAt, nil),
                  decidedBy: c.lenient(.decidedBy, nil))
    }

    var expiresAt: Date { Date(timeIntervalSince1970: expires) }

    /// Whole seconds until it runs out, never below 0.
    func secondsLeft(at now: Date) -> Int { max(0, Int(expires - now.timeIntervalSince1970)) }

    /// Waits for the person: the CLI lists only these, but a clock that moved on says it ran out.
    func isOpen(at now: Date) -> Bool { state == "pending" && now.timeIntervalSince1970 < expires }

    /// The arguments as the sheet shows them: sorted, indented, and nothing the CLI did not send.
    var argumentsText: String {
        guard let arguments, !arguments.isEmpty else { return "" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(arguments) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// A code the CLI can be asked about: the characters of its alphabet and nothing that
    /// could pass as a flag. Checked before a code goes onto a command line.
    var hasSafeCode: Bool { Self.isSafe(code: code) }

    static func isSafe(code: String) -> Bool {
        (4...12).contains(code.count) && code.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber) }
    }
}

/// `benchbar approvals --json`: the requests that wait for a person, oldest first.
nonisolated struct ApprovalList: Codable, Sendable, Equatable {
    var schemaVersion: Int
    var approvals: [ApprovalRequest]
    /// Entries of `approvals` that did not decode (not part of the JSON).
    var skipped: [String] = []

    init(schemaVersion: Int, approvals: [ApprovalRequest], skipped: [String] = []) {
        self.schemaVersion = schemaVersion
        self.approvals = approvals
        self.skipped = skipped
    }

    /// A request that does not decode is left out and named; the others stay.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        let list = try c.lossyList(ApprovalRequest.self, forKey: .approvals)
        approvals = list.items
        skipped = list.skipped
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case approvals
    }
}
