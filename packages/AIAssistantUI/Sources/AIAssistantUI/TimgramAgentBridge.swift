import Foundation
import InAppSettings
import LocalAgent
import PlatformServices

/// Timgram: a local socket through which AI agents on this Mac (tools/timgram-agent/timgram_mcp.py) use a small part
/// of Dictator's Telegram actions. Dictator itself only talks to Telegram's own builds. Each program needs the user's
/// permission to read, every message it sends is confirmed, everything else is refused. The questions are cards above
/// the chat list, see `TimgramAgentRequests`.
public final class TimgramAgentBridge {
    public static let shared = TimgramAgentBridge()

    public static var defaultSocketPath: String {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Timgram Agent/bridge.sock").path
    }

    private var server: TimgramAgentBridgeServer?
    private var stopObserving: (() -> Void)?

    public func install() {
        guard stopObserving == nil else { return }
        stopObserving = TimgramAgentBridgeSetting.observeEnabled { [weak self] in self?.apply($0) }
    }

    private func apply(_ enabled: Bool) {
        guard enabled else {
            server?.stop()
            server = nil
            TimgramAgentRequests.shared.declineAll()
            return
        }
        guard server == nil else { return }
        let server = TimgramAgentBridgeServer(socketPath: TimgramAgentBridge.defaultSocketPath, handler: TimgramAgentBridge.answer)
        do {
            try server.start()
            self.server = server
        } catch {
            NSLog("Timgram agent bridge failed to start: \(error)")
        }
    }

    static func answer(_ request: [String: Any], from program: TimgramAgentProgram?) -> [String: Any] {
        guard let action = request["action"] as? String else {
            return failure("The request has no action.")
        }
        if action == "tools" {
            return ["ok": true, "result": TimgramAgentBridgePolicy.readActions.union(TimgramAgentBridgePolicy.askActions).sorted()]
        }
        guard TimgramAgentBridgePolicy.allows(action) else {
            return failure("Timgram doesn't offer \(action) to agents.")
        }
        guard let program else {
            return failure("Timgram couldn't tell which program is asking.")
        }
        guard let environment = currentEnvironment() else {
            return failure("Timgram has no open account yet.")
        }
        guard !environment.passcodeGate.isLocked else {
            return failure("Timgram is locked with a passcode.")
        }
        if let refusal = requestAccess(for: program) {
            return failure(refusal)
        }
        let access = TimgramAgentAccess.shared
        access.markUsed(program.id)
        let call = TimgramAgentCalls.shared.begin(program, action: action, text: request["params"].flatMap { ($0 as? [String: Any])?["text"] as? String })
        defer { TimgramAgentCalls.shared.end(call) }
        var params = TimgramAgentBridgePolicy.parameters(request["params"] as? [String: Any] ?? [:])
        params[TimgramAgentCalls.parameter] = call
        let dispatcher = LocalAgentActionDispatcher(environment: environment, permissions: {
            TimgramAgentBridgePolicy.permissions(user: LocalAgentPermissions.load(), grant: access.grant(for: program.id))
        })
        let result = dispatcher.perform(action: action, params: params, audit: { action, params, result in
            guard TimgramAgentBridgePolicy.askActions.contains(action) else { return }
            AIAgentAuditLog.shared.append(AIAgentAuditEntry(action: action, params: TimgramAgentBridgePolicy.parameters(params), result: result, chatKey: nil, agent: nil, source: "timgram-bridge"))
        })
        switch result {
        case let .success(value):
            // A finished send is reported even if access ended meanwhile; what was read is not.
            guard TimgramAgentBridgePolicy.askActions.contains(action) || (TimgramAgentBridgeSetting.isEnabled && access.grant(for: program.id)?.isAllowed == true && currentEnvironment() === environment) else {
                return failure("Access ended or the account changed during the request.")
            }
            return ["ok": true, "result": jsonReady(value)]
        case let .failure(error):
            return failure(error.text)
        }
    }

    /// Asks once per program. Returns why it may not read, or nil when it may.
    private static func requestAccess(for program: TimgramAgentProgram) -> String? {
        let denied = "The user doesn't let \(program.name) use Timgram. They can change this in Settings → Timgram → Programs with Access."
        if let grant = TimgramAgentAccess.shared.grant(for: program.id) {
            return grant.isAllowed ? nil : denied
        }
        let semaphore = DispatchSemaphore(value: 0)
        var answer = TimgramAgentRequests.Answer.expired
        DispatchQueue.main.async {
            let done: (TimgramAgentRequests.Answer) -> Void = {
                answer = $0
                semaphore.signal()
            }
            guard TimgramAgentBridgeSetting.isEnabled else { return done(.expired) }
            if let grant = TimgramAgentAccess.shared.grant(for: program.id) { return done(grant.isAllowed ? .accepted : .declined) }
            let signer = program.signer.map { L.timgram.settingsAgentsAskSigned($0) } ?? L.timgram.settingsAgentsAskUnsigned
            ask(TimgramAgentRequest(id: "access:" + program.id, title: L.timgram.settingsAgentsAskTitle(program.name), info: signer + "\n" + L.timgram.settingsAgentsAskText,
                                    accept: L.timgram.settingsAgentsAskAllow, decline: L.timgram.settingsAgentsAskDecline)) { value in
                // Turning the bridge off also ends the question, which says nothing about this program.
                if value != .expired, TimgramAgentBridgeSetting.isEnabled {
                    TimgramAgentAccess.shared.decide(program, allowed: value == .accepted)
                }
                done(value)
            }
        }
        semaphore.wait()
        switch answer {
        case .accepted: return nil
        case .declined: return denied
        case .expired: return "The user hasn't answered the request in Timgram's chat list yet. Ask them to, then try again."
        }
    }

    private static func ask(_ request: TimgramAgentRequest, completion: @escaping (TimgramAgentRequests.Answer) -> Void) {
        TimgramAgentRequests.shared.ask(request, timeout: answerTime, completion: completion)
        Platform.current.application.requestUserAttention(.informational)
    }

    /// Dictator's package stops waiting after 170 seconds; the card must be gone by then.
    private static let answerTime: TimeInterval = 160

    /// Dictator would rather leave a message as a draft in its assistant's chat. Refusing that makes it ask, see `confirm`.
    public static func refusesDraft(_ confirmation: LocalAgentConfirmation) -> Bool {
        return confirmation.handsOff && confirmation.draft.map { TimgramAgentCalls.shared.isSending($0.text) } == true
    }

    /// Shows a question about a bridge call above the chat list. False when the question isn't about one.
    public static func confirm(_ confirmation: LocalAgentConfirmation, completion: @escaping (LocalAgentPendingConfirmation.Outcome) -> Void) -> Bool {
        guard let call = confirmation.call.flatMap({ TimgramAgentCalls.id(inParameters: $0.params) }), let program = TimgramAgentCalls.shared.program(call) else {
            return false
        }
        ask(TimgramAgentRequest(id: call, title: "\(program.name): \(confirmation.title)", info: confirmation.text, accept: confirmation.actionTitle, decline: L.timgram.settingsAgentsAskDecline)) { answer in
            switch answer {
            case .accepted: completion(.approved)
            case .declined: completion(.declined)
            case .expired: completion(.expired)
            }
        }
        return true
    }

    /// The service keeps its account environment private, and Dictator's package can't be changed from here. Reading it
    /// from the running service also follows account switches; if a Dictator update renames the fields, the bridge
    /// answers that there is no account.
    private static func currentEnvironment() -> LocalAgentEnvironment? {
        return DispatchQueue.main.sync {
            guard let dispatcher = Mirror(reflecting: LocalAgentActionService.shared).descendant("dispatcher") as? LocalAgentActionDispatcher else {
                return nil
            }
            return Mirror(reflecting: dispatcher).descendant("environment") as? LocalAgentEnvironment
        }
    }

    static func failure(_ text: String) -> [String: Any] {
        return ["ok": false, "error": text]
    }

    static func jsonReady(_ value: Any) -> Any {
        switch value {
        case let data as Data:
            return data.base64EncodedString()
        case let payload as LocalAgentPayload:
            return payload.base64() ?? ""
        case let fields as [String: Any]:
            return fields.mapValues(jsonReady)
        case let items as [Any]:
            return items.map(jsonReady)
        default:
            return JSONSerialization.isValidJSONObject([value]) ? value : String(describing: value)
        }
    }
}

enum TimgramAgentBridgePolicy {
    static let readActions: Set<String> = [
        "list_chats", "search_chats", "unread_count", "unread_chats", "unread_mentions", "list_folders", "chat_info", "list_topics",
        "read_messages", "get_messages", "message_context", "read_comments", "search_messages", "message_counts", "message_link",
        "resolve_link", "scheduled_messages", "reaction_list", "transcribe_voice", "download_media", "list_contacts", "search_public",
    ]
    static let askActions: Set<String> = ["send_message"]

    static func allows(_ action: String) -> Bool {
        return readActions.contains(action) || askActions.contains(action)
    }

    /// `user` is what the user set for Dictator: its off switch, blocked chats and a closed Saved Messages also hold here.
    static func permissions(user: LocalAgentPermissions, grant: TimgramAgentGrant?, known: Set<String> = Set(LocalAgentPermissions.defaultActions.keys)) -> LocalAgentPermissions {
        var rules: [String: LocalAgentRule] = [:]
        for action in known {
            rules[action] = readActions.contains(action) ? .allow : askActions.contains(action) && grant?.sending == .ask ? .confirm : .deny
        }
        var result = LocalAgentPermissions(enabled: user.enabled && grant?.isAllowed == true, fullAccess: false, actions: rules, blockedChats: user.blockedChats, maxMessages: 100)
        result.writeCap = .confirm
        switch grant?.savedMessages {
        case _ where user.savedMessages == .deny: result.savedMessages = .deny
        case .allow: result.savedMessages = .allow
        case .ask: result.savedMessages = .confirm
        case .never, nil: result.savedMessages = .deny
        }
        return result
    }

    /// Names with an underscore are Dictator's own flags, which an agent must not set.
    static func parameters(_ raw: [String: Any]) -> [String: Any] {
        return raw.filter { !$0.key.hasPrefix("_") }
    }
}

/// The bridge calls in progress. Dictator's package reports a question without its caller, only with the call's
/// parameters, so each call carries its id there.
final class TimgramAgentCalls {
    static let shared = TimgramAgentCalls()
    static let parameter = "_timgramCall"

    private let lock = NSLock()
    private var calls: [String: (program: TimgramAgentProgram, sending: String?)] = [:]

    static func id(inParameters json: String) -> String? {
        return ((try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any])?[parameter] as? String
    }

    func begin(_ program: TimgramAgentProgram, action: String, text: String?) -> String {
        let id = UUID().uuidString
        lock.lock()
        calls[id] = (program, TimgramAgentBridgePolicy.askActions.contains(action) ? text : nil)
        lock.unlock()
        return id
    }

    func end(_ id: String) {
        lock.lock()
        calls[id] = nil
        lock.unlock()
    }

    func program(_ id: String) -> TimgramAgentProgram? {
        lock.lock()
        defer { lock.unlock() }
        return calls[id]?.program
    }

    func isSending(_ text: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return calls.values.contains { $0.sending == text }
    }
}
