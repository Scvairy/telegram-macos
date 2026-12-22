import Foundation

/// Timgram: a program that uses the agent bridge.
public struct TimgramAgentProgram: Codable, Equatable {
    public let id: String
    public let name: String
    /// The developer in the program's signature; nil when macOS can't vouch for one.
    public let signer: String?
    /// False for a program without a developer signature: nothing ties a later process to it, so its access ends with it.
    public let isRemembered: Bool

    public init(id: String, name: String, signer: String?, isRemembered: Bool) {
        self.id = id
        self.name = name
        self.signer = signer
        self.isRemembered = isRemembered
    }
}

public enum TimgramAgentRule: String, Codable {
    case ask
    case allow
    case never
}

public struct TimgramAgentGrant: Codable, Equatable {
    public let program: TimgramAgentProgram
    public var isAllowed: Bool
    public var savedMessages: TimgramAgentRule = .ask
    /// `ask` or `never`: a message is never sent without a confirmation.
    public var sending: TimgramAgentRule = .ask
    public var lastUsed: Date

    public init(program: TimgramAgentProgram, isAllowed: Bool, lastUsed: Date = Date()) {
        self.program = program
        self.isAllowed = isAllowed
        self.lastUsed = lastUsed
    }
}

/// Timgram: what the user decided about each program that asked for chats.
public final class TimgramAgentAccess {
    public static let shared = TimgramAgentAccess(defaults: .standard)

    private static let key = "timgram.agentBridge.programs"
    private let defaults: UserDefaults
    private let lock = NSLock()
    private var stored: [TimgramAgentGrant]
    private let didChange = Notification.Name("TimgramAgentAccessDidChange")

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        self.stored = defaults.data(forKey: TimgramAgentAccess.key).flatMap { try? JSONDecoder().decode([TimgramAgentGrant].self, from: $0) } ?? []
    }

    public var grants: [TimgramAgentGrant] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    public func grant(for id: String) -> TimgramAgentGrant? {
        return grants.first { $0.program.id == id }
    }

    public func decide(_ program: TimgramAgentProgram, allowed: Bool) {
        change { grants in
            if let index = grants.firstIndex(where: { $0.program.id == program.id }) {
                grants[index].isAllowed = allowed
            } else {
                grants.append(TimgramAgentGrant(program: program, isAllowed: allowed))
            }
        }
    }

    public func update(_ id: String, _ body: (inout TimgramAgentGrant) -> Void) {
        change { grants in
            guard let index = grants.firstIndex(where: { $0.program.id == id }) else { return }
            body(&grants[index])
            if grants[index].sending == .allow {
                grants[index].sending = .ask
            }
        }
    }

    public func remove(_ id: String) {
        change { $0.removeAll { $0.program.id == id } }
    }

    /// Kept to the minute, so that a run of requests doesn't rewrite the settings each time.
    public func markUsed(_ id: String, now: Date = Date()) {
        guard let grant = grant(for: id), now.timeIntervalSince(grant.lastUsed) > 60 else { return }
        update(id) { $0.lastUsed = now }
    }

    public func observe(_ update: @escaping ([TimgramAgentGrant]) -> Void) -> () -> Void {
        update(grants)
        let observer = NotificationCenter.default.addObserver(forName: didChange, object: self, queue: .main) { [weak self] _ in
            if let self { update(self.grants) }
        }
        return {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func change(_ body: (inout [TimgramAgentGrant]) -> Void) {
        lock.lock()
        let previous = stored
        body(&stored)
        let changed = stored != previous
        if changed, let data = try? JSONEncoder().encode(stored.filter { $0.program.isRemembered }) {
            defaults.set(data, forKey: TimgramAgentAccess.key)
        }
        lock.unlock()
        if changed {
            NotificationCenter.default.post(name: didChange, object: self)
        }
    }
}

/// Timgram: a question from the agent bridge, shown as a card above the chat list.
public struct TimgramAgentRequest: Equatable {
    public let id: String
    public let title: String
    public let info: String
    public let accept: String
    public let decline: String

    public init(id: String = UUID().uuidString, title: String, info: String, accept: String, decline: String) {
        self.id = id
        self.title = title
        self.info = info
        self.accept = accept
        self.decline = decline
    }
}

/// Main thread only.
public final class TimgramAgentRequests {
    public enum Answer {
        case accepted
        case declined
        case expired
    }

    public static let shared = TimgramAgentRequests()

    private var waiting: [(request: TimgramAgentRequest, completions: [(Answer) -> Void])] = []
    private var observers: [Int: (TimgramAgentRequest?) -> Void] = [:]
    private var nextObserver = 0

    public init() {}

    /// The oldest question; the next one shows once it is answered.
    public var current: TimgramAgentRequest? {
        return waiting.first?.request
    }

    /// A question with the id of one that already waits gets the same answer.
    public func ask(_ request: TimgramAgentRequest, timeout: TimeInterval, completion: @escaping (Answer) -> Void) {
        if let index = waiting.firstIndex(where: { $0.request.id == request.id }) {
            waiting[index].completions.append(completion)
            return
        }
        waiting.append((request, [completion]))
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            self?.answer(request.id, .expired)
        }
        if waiting.count == 1 { notify() }
    }

    public func answer(_ id: String, _ answer: Answer) {
        guard let index = waiting.firstIndex(where: { $0.request.id == id }) else { return }
        let entry = waiting.remove(at: index)
        if index == 0 { notify() }
        entry.completions.forEach { $0(answer) }
    }

    public func declineAll() {
        let entries = waiting
        waiting = []
        notify()
        entries.forEach { $0.completions.forEach { $0(.declined) } }
    }

    public func observe(_ update: @escaping (TimgramAgentRequest?) -> Void) -> () -> Void {
        let id = nextObserver
        nextObserver += 1
        observers[id] = update
        update(current)
        return { [weak self] in self?.observers[id] = nil }
    }

    private func notify() {
        let request = current
        observers.values.forEach { $0(request) }
    }
}
