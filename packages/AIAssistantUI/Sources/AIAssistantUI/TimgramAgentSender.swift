import Foundation
import InAppSettings
import LocalAgent
import Postbox
import SwiftSignalKit
import TelegramContext
import TelegramCore

public extension AppAction where Input == [(path: String, kind: String)], Output == Signal<[Media], NoError> {
    static var timgramAgentMedia: Self { .init("timgram.agentMedia") }
}

struct TimgramAgentSender {
    static let actions: Set<String> = ["send_file", "send_poll", "send_checklist", "send_location", "send_sticker", "send_dice", "send_contact", "inline_query"]

    let environment: LocalAgentEnvironment
    let program: TimgramAgentProgram
    let permissions: () -> LocalAgentPermissions
    let isCurrent: () -> Bool
    var deliver: (([EnqueueMessage], PeerId) -> Bool)?

    private var context: (any AccountContextProtocol)? {
        return Mirror(reflecting: environment).descendant("context") as? any AccountContextProtocol
    }

    func perform(_ action: String, _ params: [String: Any], call: String) -> Result<Any, LocalAgentActionError> {
        let isAuthorized = environment.passcodeGate.authorizationCheck()
        guard isAuthorized() else { return .failure(.passcodeLocked) }
        if let refusal = refusal(action) { return .failure(refusal) }
        if action == "inline_query" { return inlineQuery(params, call: call, isAuthorized: isAuthorized) }
        return chat(params["chat"], name: "chat").flatMap { chat in
            if let problem = environment.postingProblem(chat) { return .failure(.failed(problem)) }
            guard let peerId = Int64(chat.id).map({ PeerId($0) }) else { return .failure(.chatNotFound(chat.title)) }
            return TimgramAgentDelivery.parse(params).flatMap { delivery in
                message(action, params, in: chat).flatMap { message in
                    let lines = delivery.lines(in: chat, environment: environment) + message.lines
                    let title = L.timgram.agentsSendTitle(TimgramAgentSending.label(chat))
                    let button = delivery.scheduleAt == nil ? L.timgram.agentsSendAction : L.timgram.agentsSendSchedule
                    return confirm(action, title: title, lines: lines, button: button, call: call, isAuthorized: isAuthorized).flatMap {
                        let correlationId = message.done.isEmpty ? nil : Int64.random(in: 1 ... Int64.max)
                        guard enqueue(message.enqueued(to: peerId, delivery: delivery, correlationId: correlationId), to: peerId) else {
                            return .failure(.failed("Timgram couldn't send the message"))
                        }
                        var result = message.result
                        result["sent"] = true
                        result["chat"] = chat.json
                        if let correlationId {
                            let ticked = tick(message.done, correlationId: correlationId)
                            result["done_ticked"] = ticked
                            if !ticked { result["note"] = "The checklist was sent, but its done tasks couldn't be ticked. Don't send it again." }
                        }
                        if let date = delivery.scheduleAt {
                            result["scheduled_for"] = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(date)))
                        }
                        return .success(result)
                    }
                }
            }
        }
    }

    func details(_ action: String, _ params: inout [String: Any]) -> Result<[String], LocalAgentActionError> {
        guard refusal(action) == nil else { return .success([]) }
        switch action {
        case "send_message":
            var delivery: TimgramAgentDelivery
            switch TimgramAgentDelivery.parse(params) {
            case let .success(value): delivery = value
            case let .failure(error): return .failure(error)
            }
            if let date = delivery.scheduleAt { params["schedule_at"] = Int(date) }
            guard case let .success(chat) = chat(params["chat"], name: "chat") else { return .success([]) }
            var lines = delivery.lines(in: chat, environment: environment)
            if let quote = TimgramAgentSending.string(params["quote"]) { lines.append(L.timgram.agentsSendQuote(TimgramAgentSending.line(quote, limit: 1024))) }
            if params["when_online"] as? Bool == true { lines.append(L.timgram.agentsSendWhenOnline) }
            if let effect = TimgramAgentSending.string(params["effect"]) { lines.append(L.timgram.agentsSendEffect(TimgramAgentSending.line(effect))) }
            if params["link_preview"] as? Bool == false { lines.append(L.timgram.agentsSendNoPreview) }
            return .success(lines)
        case "forward_messages":
            let ids = (params["message_ids"] as? [Any] ?? []).compactMap(TimgramAgentSending.integer).filter { $0 > 0 }.map { Int32(clamping: $0) }
            guard permissions().savedMessages != .deny || !isSaved(params["from_chat"]), case let .success(source) = chat(params["from_chat"], name: "from_chat") else { return .success([]) }
            let found = environment.messages(ids: Array(ids.prefix(5)), in: source) ?? []
            return .success(found.map { "• " + TimgramAgentSending.preview($0) } + (ids.count > 5 ? [L.timgram.agentsSendMore(String(ids.count - 5))] : []))
        case "send_quick_reply":
            let name = TimgramAgentSending.string(params["shortcut"])?.lowercased() ?? ""
            let reply = environment.quickReplies()?.first { $0.shortcut.lowercased() == (name.hasPrefix("/") ? String(name.dropFirst()) : name) }
            return .success(reply.map { [L.timgram.agentsSendQuickReply(TimgramAgentSending.line($0.preview))] } ?? [])
        case "send_inline_result":
            guard let id = TimgramAgentSending.string(params["result_id"]) else { return .failure(.invalid("result_id is required, from inline_query")) }
            return chat(params["bot"], name: "bot").flatMap { bot in
                let query = TimgramAgentSending.string(params["query"]) ?? ""
                guard let title = TimgramAgentCalls.shared.inlineResult(id, of: program, bot: bot.id, query: query) else {
                    return .failure(.invalid("Ask the bot with inline_query first, then send one of the results with the same bot and query."))
                }
                return .success([L.timgram.agentsSendInlineResult(title)])
            }
        default:
            return .success([])
        }
    }

    private func refusal(_ action: String) -> LocalAgentActionError? {
        let rules = permissions()
        guard rules.enabled else { return .disabled }
        if rules.isLockdownDenied(action) { return .lockdown(action) }
        guard TimgramAgentBridgePolicy.askActions.contains(action), rules.rule(for: action) != .deny else { return .notAllowed(action) }
        return nil
    }

    private func isSaved(_ reference: Any?) -> Bool {
        return TimgramAgentSending.string(reference).flatMap { environment.resolveChat($0) }?.kind == .saved
    }

    private func chat(_ reference: Any?, name: String) -> Result<LocalAgentChat, LocalAgentActionError> {
        guard let reference else { return .failure(.invalid("\(name) is required")) }
        let dispatcher = LocalAgentActionDispatcher(environment: environment, permissions: permissions)
        return dispatcher.perform(action: "chat_info", params: ["chat": reference]).flatMap { info in
            guard let id = ((info as? [String: Any])?["chat"] as? [String: String])?["id"], let chat = environment.resolveChat(id),
                  !chat.isNeverAvailable, !permissions().isBlocked(chat) else {
                return .failure(.chatNotFound(String(describing: reference)))
            }
            return .success(chat)
        }
    }

    private func confirm(_ action: String, title: String, lines: [String], button: String, call: String, isAuthorized: () -> Bool) -> Result<Void, LocalAgentActionError> {
        var confirmation = LocalAgentConfirmation(title: title, text: lines.joined(separator: "\n"), actionTitle: button)
        guard let asked = LocalAgentDeferredCall(action: action, params: [TimgramAgentCalls.parameter: call], chatKey: nil) else { return .failure(.declined) }
        confirmation.call = asked
        let outcome = environment.confirm(confirmation)
        guard isAuthorized() else { return .failure(.passcodeLocked) }
        switch outcome {
        case .approved: break
        case .declined, .deferred: return .failure(.declined)
        case .expired: return .failure(.unanswered)
        }
        if let refusal = refusal(action) { return .failure(refusal) }
        return isCurrent() ? .success(()) : .failure(.accessExpired)
    }

    private func inlineQuery(_ params: [String: Any], call: String, isAuthorized: () -> Bool) -> Result<Any, LocalAgentActionError> {
        return chat(params["bot"], name: "bot").flatMap { bot in
            guard bot.kind == .bot else { return .failure(.invalid("bot must be an inline bot like @gif")) }
            return chat(params["chat"] ?? "me", name: "chat").flatMap { chat in
                let query = TimgramAgentSending.string(params["query"]) ?? ""
                let title = L.timgram.agentsSendInlineQuery(TimgramAgentSending.label(bot))
                let lines = [L.timgram.agentsSendInlineQueryText(TimgramAgentSending.line(query, limit: 1024))]
                return confirm("inline_query", title: title, lines: lines, button: L.timgram.agentsSendInlineQueryAsk, call: call, isAuthorized: isAuthorized).flatMap {
                    environment.inlineQuery(bot: bot, query: query, chat: chat).map { found in
                        let results = Array(found.prefix(20))
                        TimgramAgentCalls.shared.note(results, of: program, bot: bot.id, query: query)
                        return ["bot": bot.json, "query": query, "results": results, "note": "Send one with send_inline_result using its id."] as [String: Any]
                    }
                }
            }
        }
    }

    private func message(_ action: String, _ params: [String: Any], in chat: LocalAgentChat) -> Result<TimgramAgentMessage, LocalAgentActionError> {
        switch action {
        case "send_poll": return TimgramAgentMessage.poll(params, in: chat)
        case "send_checklist":
            if let context, !context.isPremium { return .failure(.failed("Sending checklists needs Telegram Premium.")) }
            return TimgramAgentMessage.checklist(params)
        case "send_location": return TimgramAgentMessage.location(params, environment: environment)
        case "send_dice": return TimgramAgentMessage.dice(params)
        case "send_sticker": return sticker(params)
        case "send_contact": return contact(params)
        case "send_file": return files(params)
        default: return .failure(.notAllowed(action))
        }
    }

    private func sticker(_ params: [String: Any]) -> Result<TimgramAgentMessage, LocalAgentActionError> {
        guard let emoji = TimgramAgentSending.string(params["emoji"]), emoji.count <= 4 else { return .failure(.invalid("emoji is required")) }
        guard let context else { return .failure(.accessExpired) }
        let search = context.engine.stickers.searchStickers(query: nil, emoticon: [emoji]) |> filter { $0.isFinalResult || !$0.items.isEmpty }
        guard let file = wait(search, timeout: 20)?.items.first?.file else { return .failure(.failed("There is no sticker for \(emoji).")) }
        return .success(TimgramAgentMessage(lines: [L.timgram.agentsSendSticker(TimgramAgentSending.line(emoji))], media: [file]))
    }

    private func contact(_ params: [String: Any]) -> Result<TimgramAgentMessage, LocalAgentActionError> {
        return chat(params["user"], name: "user").flatMap { user in
            guard user.kind == .user || user.kind == .saved, let id = Int64(user.id) else { return .failure(.invalid("user must be a person")) }
            guard let context else { return .failure(.accessExpired) }
            let peer = wait(context.account.postbox.transaction { $0.getPeer(PeerId(id)) as? TelegramUser }, timeout: 10) ?? nil
            guard let peer, let phone = peer.phone, !phone.isEmpty else { return .failure(.failed("The phone number of \(user.title) isn't visible to you.")) }
            let first = peer.firstName ?? "", last = peer.lastName ?? ""
            let name = TimgramAgentSending.line([first, last].filter { !$0.isEmpty }.joined(separator: " "))
            let media = TelegramMediaContact(firstName: first, lastName: last, phoneNumber: phone, peerId: peer.id, vCardData: nil)
            return .success(TimgramAgentMessage(lines: [L.timgram.agentsSendContact(name, phone.hasPrefix("+") ? phone : "+" + phone)], media: [media]))
        }
    }

    private func files(_ params: [String: Any]) -> Result<TimgramAgentMessage, LocalAgentActionError> {
        guard (params["path"] == nil) != (params["paths"] == nil) else { return .failure(.invalid("pass either path or paths")) }
        guard let paths = params["path"].map({ [$0] }) ?? params["paths"] as? [Any], (1 ... 10).contains(paths.count) else {
            return .failure(.invalid("paths lists 1 to 10 files"))
        }
        let caption = TimgramAgentSending.string(params["caption"]) ?? ""
        guard caption.count <= 1024 else { return .failure(.invalid("caption is at most 1024 characters")) }
        guard let context else { return .failure(.accessExpired) }
        guard params["as"] == nil || params["as"] is String else { return .failure(.invalid("as must be a string")) }
        guard let folder = try? TimgramAgentFile.newFolder() else { return .failure(.failed("Timgram couldn't prepare the files")) }
        let result = staged(paths, params["as"] as? String, in: folder, context: context).flatMap { files, media -> Result<TimgramAgentMessage, LocalAgentActionError> in
            guard let parsed = wait(AIAssistantMarkdown.importText(caption), timeout: 15) ?? nil else { return .failure(.failed("Timgram couldn't format the caption")) }
            return .success(TimgramAgentMessage.files(files, media: media, caption: parsed))
        }
        if case .failure = result { try? FileManager.default.removeItem(at: folder) }
        return result
    }

    private func staged(_ paths: [Any], _ kind: String?, in folder: URL, context: any AccountContextProtocol) -> Result<([TimgramAgentFile], [Media]), LocalAgentActionError> {
        let own = TimgramAgentFile.ownFolders(account: context.account.basePath)
        var files: [TimgramAgentFile] = []
        for path in paths {
            switch TimgramAgentFile.stage(path, as: kind, refusing: own, in: folder) {
            case let .success(file): files.append(file)
            case let .failure(error): return .failure(error)
            }
        }
        let request = files.map { (path: $0.path, kind: $0.kind.rawValue) }
        guard let signal = AppActions.perform(.timgramAgentMedia, context, request), let media = wait(signal, timeout: 60), media.count == files.count else {
            return .failure(.failed("Timgram couldn't prepare the files"))
        }
        let kinds = media.map(TimgramAgentMediaKind.init)
        if files.first?.kind == .gif, kinds.contains(.video) { return .failure(.invalid("a GIF can't have sound; send it as video")) }
        guard TimgramAgentMediaKind.canGroup(kinds) else {
            return .failure(.invalid("only photos and videos, only documents or only audio files can go together; send the others one by one"))
        }
        return .success((files, media))
    }

    private func enqueue(_ messages: [EnqueueMessage], to peerId: PeerId) -> Bool {
        if let deliver { return deliver(messages, peerId) }
        guard let context, let ids = wait(enqueueMessages(account: context.account, peerId: peerId, messages: messages), timeout: 15) else { return false }
        return !ids.isEmpty && ids.allSatisfy { $0 != nil }
    }

    /// A new checklist can't carry ticks, so they follow once the server has given the message its id.
    private func tick(_ tasks: [Int32], correlationId: Int64) -> Bool {
        guard let context else { return false }
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline {
            if let id = context.engine.messages.synchronouslyLookupCorrelationId(correlationId: correlationId) {
                let update = context.engine.messages.requestUpdateTodoMessageItems(messageId: id, completedIds: tasks, incompletedIds: [])
                let finished = update |> map { _ -> Bool in } |> then(.single(true)) |> `catch` { _ in Signal<Bool, NoError>.single(false) }
                return wait(finished, timeout: 20) ?? false
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    private func wait<T>(_ signal: Signal<T, NoError>, timeout: TimeInterval) -> T? {
        let semaphore = DispatchSemaphore(value: 0)
        let value = Atomic<T?>(value: nil)
        let disposable = (signal |> take(1)).start(next: { next in
            _ = value.swap(next)
            semaphore.signal()
        })
        defer { disposable.dispose() }
        return semaphore.wait(timeout: .now() + timeout) == .success ? value.with { $0 } : nil
    }
}
