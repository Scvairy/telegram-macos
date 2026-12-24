import Foundation
import LocalAgent
import Postbox
import TelegramCore

enum TimgramAgentSending {
    static let parameters: [String: Set<String>] = [
        "send_message": ["chat", "text", "reply_to", "topic", "silent", "schedule_at", "quote", "effect", "when_online", "link_preview"],
        "send_file": ["chat", "path", "paths", "as", "caption", "reply_to", "topic", "silent", "schedule_at"],
        "send_poll": ["chat", "question", "options", "multiple", "anonymous", "correct", "reply_to", "topic", "silent", "schedule_at"],
        "send_checklist": ["chat", "title", "items", "done", "others_can_add", "others_can_complete", "reply_to", "topic", "silent", "schedule_at"],
        "send_location": ["chat", "latitude", "longitude", "title", "address", "here", "reply_to", "topic", "silent", "schedule_at"],
        "send_sticker": ["chat", "emoji", "reply_to", "topic", "silent", "schedule_at"],
        "send_dice": ["chat", "emoji", "reply_to", "topic", "silent", "schedule_at"],
        "send_contact": ["chat", "user", "reply_to", "topic", "silent", "schedule_at"],
        "send_custom_emoji": ["chat", "set", "emoji", "text"],
        "saved_stickers": ["list", "index", "chat", "limit"],
        "forward_messages": ["from_chat", "to_chat", "message_ids", "hide_sender", "hide_captions", "silent"],
        "send_quick_reply": ["chat", "shortcut"],
        "inline_query": ["bot", "query", "chat"],
        "send_inline_result": ["bot", "query", "chat", "result_id"],
        "share_live_location": ["chat", "latitude", "longitude", "minutes", "here", "follow"],
        "reply_story": ["user", "story_id", "text"],
        "start_bot": ["chat", "parameter"],
    ]
    static let requestLimit = 32 * 1024

    static func refusal(_ action: String, _ params: [String: Any]) -> String? {
        guard let known = parameters[action] else { return nil }
        let unknown = Set(params.keys).subtracting(known)
        guard unknown.isEmpty else {
            return "\(action) doesn't take \(unknown.sorted().joined(separator: ", ")). It takes \(known.sorted().joined(separator: ", "))."
        }
        guard let size = try? JSONSerialization.data(withJSONObject: params).count, size <= requestLimit else {
            return "The message is too large."
        }
        return nil
    }

    static func integer(_ value: Any?) -> Int? {
        return (value as? NSNumber)?.intValue ?? (value as? String).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }

    static func number(_ value: Any?) -> Double? {
        return (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }
    }

    static func string(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    static func strings(_ value: Any?) -> [String]? {
        guard let items = value as? [Any] else { return nil }
        let texts = items.compactMap { string($0) }
        return texts.count == items.count ? texts : nil
    }

    static func line(_ text: String, limit: Int = 255) -> String {
        let hidden = CharacterSet.controlCharacters.subtracting(CharacterSet(charactersIn: "\u{200C}\u{200D}")).union(.newlines)
        let clean = text.components(separatedBy: hidden).filter { !$0.isEmpty }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return clean.count > limit ? clean.prefix(limit - 1) + "…" : clean
    }

    static func preview(_ message: LocalAgentMessage) -> String {
        return line("\(message.from): \(message.text)", limit: 100)
    }

    static func label(_ chat: LocalAgentChat) -> String {
        return line(chat.title, limit: 100) + (chat.username.map { " (@\($0))" } ?? "")
    }
}

struct TimgramAgentDelivery: Equatable {
    var replyTo: Int32?
    var topic: Int64?
    var silent = false
    var scheduleAt: Int32?

    static func parse(_ params: [String: Any], now: Date = Date()) -> Result<TimgramAgentDelivery, LocalAgentActionError> {
        var result = TimgramAgentDelivery()
        for key in ["reply_to", "topic"] where params[key] != nil {
            guard let id = TimgramAgentSending.integer(params[key]), id > 0, id <= Int(Int32.max) else {
                return .failure(.invalid("\(key) must be a message or topic id"))
            }
            if key == "topic" { result.topic = Int64(id) } else { result.replyTo = Int32(id) }
        }
        if params["silent"] != nil {
            guard let silent = params["silent"] as? Bool else { return .failure(.invalid("silent must be true or false")) }
            result.silent = silent
        }
        if params["schedule_at"] != nil {
            guard let date = time(params["schedule_at"]), (15 ..< 365 * 24 * 3600).contains(date.timeIntervalSince(now)) else {
                return .failure(.invalid("schedule_at must be an ISO 8601 date or a unix time in the future, at most a year away"))
            }
            result.scheduleAt = Int32(date.timeIntervalSince1970)
        }
        return .success(result)
    }

    static func time(_ value: Any?) -> Date? {
        if let seconds = TimgramAgentSending.integer(value) { return Date(timeIntervalSince1970: TimeInterval(seconds)) }
        guard let text = TimgramAgentSending.string(value) else { return nil }
        let formatter = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds], [.withFullDate]] {
            formatter.formatOptions = options
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    func lines(in chat: LocalAgentChat, environment: LocalAgentEnvironment) -> [String] {
        var lines: [String] = []
        func message(_ id: Int32) -> String {
            return environment.messages(ids: [id], in: chat)?.first.map(TimgramAgentSending.preview) ?? L.timgram.agentsSendMessage(String(id))
        }
        if let topic {
            let title = environment.topics(in: chat, limit: 100)?.first { $0["id"] as? Int == Int(topic) }?["title"] as? String
            lines.append(title.map { L.timgram.agentsSendTopic(TimgramAgentSending.line($0)) } ?? L.timgram.agentsSendThread(message(Int32(clamping: topic))))
        }
        if let replyTo { lines.append(L.timgram.agentsSendReply(message(replyTo))) }
        if silent { lines.append(L.timgram.agentsSendSilent) }
        if let scheduleAt {
            let date = DateFormatter.localizedString(from: Date(timeIntervalSince1970: TimeInterval(scheduleAt)), dateStyle: .medium, timeStyle: .short)
            lines.append(L.timgram.agentsSendScheduled(date))
        }
        return lines
    }

    var attributes: [MessageAttribute] {
        var result: [MessageAttribute] = []
        if silent { result.append(NotificationInfoMessageAttribute(flags: .muted)) }
        if let scheduleAt { result.append(OutgoingScheduleInfoMessageAttribute(scheduleTime: scheduleAt, repeatPeriod: nil)) }
        return result
    }

    func reply(in peerId: PeerId) -> EngineMessageReplySubject? {
        let id = replyTo ?? topic.flatMap { $0 > 1 ? Int32(clamping: $0) : nil }
        return id.map { EngineMessageReplySubject(messageId: MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: $0), quote: nil, innerSubject: nil) }
    }
}

struct TimgramAgentMessage {
    var lines: [String]
    var media: [Media]
    var text = ""
    var entities: [MessageTextEntity] = []
    var result: [String: Any] = [:]
    var done: [Int32] = []

    static let dice = ["🎲", "🎯", "🏀", "⚽", "🎳", "🎰"]

    static func poll(_ params: [String: Any], in chat: LocalAgentChat) -> Result<TimgramAgentMessage, LocalAgentActionError> {
        guard let question = TimgramAgentSending.string(params["question"]), question.count <= 255 else {
            return .failure(.invalid("question is required, at most 255 characters"))
        }
        guard let options = TimgramAgentSending.strings(params["options"]), (2 ... 12).contains(options.count), options.allSatisfy({ $0.count <= 100 }) else {
            return .failure(.invalid("options must be 2 to 12 answers of at most 100 characters"))
        }
        let multiple = params["multiple"] as? Bool ?? false
        let anonymous = params["anonymous"] as? Bool ?? true
        let correct = TimgramAgentSending.integer(params["correct"])
        guard params["correct"] == nil || correct.map(options.indices.contains) == true else {
            return .failure(.invalid("correct must be the index of one of the options"))
        }
        guard correct == nil || !multiple else { return .failure(.invalid("a quiz has one correct answer, so it can't be multiple")) }
        guard anonymous || chat.kind != .channel else { return .failure(.invalid("polls in channels are always anonymous")) }
        var lines = [correct == nil ? L.timgram.agentsSendPoll(TimgramAgentSending.line(question)) : L.timgram.agentsSendQuiz(TimgramAgentSending.line(question))]
        lines += options.enumerated().map { ($0.offset == correct ? "✓ " : "• ") + TimgramAgentSending.line($0.element) }
        lines.append(anonymous ? L.timgram.agentsSendPollAnonymous : L.timgram.agentsSendPollPublic)
        if multiple { lines.append(L.timgram.agentsSendPollMultiple) }
        let answers = options.enumerated().map { TelegramMediaPollOption(text: $0.element, entities: [], opaqueIdentifier: Data([UInt8($0.offset)]), date: nil, addedBy: nil) }
        let results = TelegramMediaPollResults(voters: nil, totalVoters: nil, recentVoters: [], solution: nil, hasUnseenVotes: nil, canViewStats: false)
        let media = TelegramMediaPoll(pollId: MediaId(namespace: Namespaces.Media.LocalPoll, id: Int64.random(in: 1 ... Int64.max)), publicity: anonymous ? .anonymous : .public,
                                      kind: correct == nil ? .poll(multipleAnswers: multiple) : .quiz(multipleAnswers: false), text: question, textEntities: [], options: answers,
                                      correctAnswers: correct.map { [Data([UInt8($0)])] }, results: results, isClosed: false, deadlineTimeout: nil, deadlineDate: nil, pollHash: 0)
        return .success(TimgramAgentMessage(lines: lines, media: [media]))
    }

    static func checklist(_ params: [String: Any]) -> Result<TimgramAgentMessage, LocalAgentActionError> {
        guard let title = TimgramAgentSending.string(params["title"]), title.count <= 255 else {
            return .failure(.invalid("title is required, at most 255 characters"))
        }
        guard let items = TimgramAgentSending.strings(params["items"]), (1 ... 30).contains(items.count), items.allSatisfy({ $0.count <= 255 }) else {
            return .failure(.invalid("items must list 1 to 30 tasks of at most 255 characters"))
        }
        let done = params["done"] == nil ? [] : (params["done"] as? [Any])?.map { TimgramAgentSending.integer($0) ?? 0 }
        guard let done, done.allSatisfy({ (1 ... items.count).contains($0) }) else {
            return .failure(.invalid("done must list numbers of tasks in items, counted from 1"))
        }
        guard done.isEmpty || params["schedule_at"] == nil else { return .failure(.invalid("a scheduled checklist can't have done tasks")) }
        var flags: TelegramMediaTodo.Flags = []
        var lines = [L.timgram.agentsSendChecklist(TimgramAgentSending.line(title))] + items.enumerated().map { (done.contains($0.offset + 1) ? "☑ " : "☐ ") + TimgramAgentSending.line($0.element) }
        if params["others_can_add"] as? Bool ?? false {
            flags.insert(.othersCanAppend)
            lines.append(L.timgram.agentsSendChecklistAdd)
        }
        if params["others_can_complete"] as? Bool ?? true {
            flags.insert(.othersCanComplete)
            lines.append(L.timgram.agentsSendChecklistComplete)
        }
        let tasks = items.enumerated().map { TelegramMediaTodo.Item(text: $0.element, entities: [], id: Int32($0.offset + 1)) }
        return .success(TimgramAgentMessage(lines: lines, media: [TelegramMediaTodo(flags: flags, text: title, textEntities: [], items: tasks)], done: Set(done).sorted().map(Int32.init)))
    }

    static func location(_ params: [String: Any], environment: LocalAgentEnvironment) -> Result<TimgramAgentMessage, LocalAgentActionError> {
        let here = params["here"] as? Bool == true
        let latitude: Double, longitude: Double
        if here {
            switch environment.macLocation() {
            case let .found(location): (latitude, longitude) = (location.latitude, location.longitude)
            case let .unavailable(reason): return .failure(.failed(reason))
            }
        } else {
            guard let y = TimgramAgentSending.number(params["latitude"]), let x = TimgramAgentSending.number(params["longitude"]), (-90 ... 90).contains(y), (-180 ... 180).contains(x) else {
                return .failure(.invalid("pass latitude and longitude, or here true for this Mac's location"))
            }
            (latitude, longitude) = (y, x)
        }
        let title = TimgramAgentSending.string(params["title"]), address = TimgramAgentSending.string(params["address"])
        guard address == nil || title != nil else { return .failure(.invalid("address needs a title, the name of the place")) }
        let place = [title, address].compactMap { $0.map { TimgramAgentSending.line($0) } } + ["\(latitude), \(longitude)"]
        let venue = title.map { MapVenue(title: $0, address: address, provider: nil, id: nil, type: nil) }
        return .success(TimgramAgentMessage(lines: [L.timgram.agentsSendLocation(place.joined(separator: ", "))] + (here ? [L.timgram.agentsSendLocationHere] : []),
                                            media: [TelegramMediaMap(latitude: latitude, longitude: longitude, heading: nil, accuracyRadius: nil, venue: venue)]))
    }

    static func dice(_ params: [String: Any]) -> Result<TimgramAgentMessage, LocalAgentActionError> {
        let emoji = TimgramAgentSending.string(params["emoji"]) ?? dice[0]
        guard dice.contains(emoji) else { return .failure(.invalid("emoji must be one of \(dice.joined(separator: " "))")) }
        return .success(TimgramAgentMessage(lines: [L.timgram.agentsSendDice(emoji)], media: [TelegramMediaDice(emoji: emoji)]))
    }

    static func files(_ files: [TimgramAgentFile], media: [Media], caption: (text: String, entities: [MessageTextEntity])) -> TimgramAgentMessage {
        let kinds = media.map(TimgramAgentMediaKind.init)
        var lines = files.count > 1 ? [L.timgram.agentsSendAlbum(String(files.count))] : []
        lines += zip(files, kinds).map { file, kind in
            L.timgram.agentsSendFile(kind.title, file.name, ByteCountFormatter.string(fromByteCount: Int64(file.bytes), countStyle: .file), file.origin)
        }
        if !caption.text.isEmpty { lines.append(L.timgram.agentsSendCaption(caption.text)) }
        lines += caption.entities.compactMap { entity in
            guard case let .TextUrl(url) = entity.type else { return nil }
            return L.timgram.agentsSendCaptionLink(TimgramAgentSending.line(url))
        }
        let sent = zip(files, kinds).map { ["name": $0.name, "as": $1.rawValue, "bytes": $0.bytes] as [String: Any] }
        return TimgramAgentMessage(lines: lines, media: media, text: caption.text, entities: caption.entities, result: ["files": sent])
    }

    func enqueued(to peerId: PeerId, delivery: TimgramAgentDelivery, correlationId: Int64? = nil) -> [EnqueueMessage] {
        let group = media.count > 1 ? Int64.random(in: 1 ... Int64.max) : nil
        let captioned = media.first.map { TimgramAgentMediaKind($0).isVisual } == true ? 0 : media.count - 1
        return media.enumerated().map { index, item in
            let caption = index == captioned ? text : ""
            let attributes = delivery.attributes + (caption.isEmpty || entities.isEmpty ? [] : [TextEntitiesMessageAttribute(entities: entities)])
            return .message(text: caption, attributes: attributes, inlineStickers: [:], mediaReference: .standalone(media: item), threadId: delivery.topic,
                            replyToMessageId: delivery.reply(in: peerId), replyToStoryId: nil, localGroupingKey: group, correlationId: correlationId, bubbleUpEmojiOrStickersets: [])
        }
    }
}

enum TimgramAgentMediaKind: String {
    case photo, video, gif, sticker, voice, videoNote = "video_note", audio, document

    init(_ media: Media) {
        guard let file = media as? TelegramMediaFile else {
            self = media is TelegramMediaImage ? .photo : .document
            return
        }
        if file.isVoice {
            self = .voice
        } else if file.isInstantVideo {
            self = .videoNote
        } else if file.isSticker || file.isAnimatedSticker {
            self = .sticker
        } else if file.isVideo {
            self = file.isAnimated ? .gif : .video
        } else {
            self = file.isMusic ? .audio : .document
        }
    }

    static func canGroup(_ kinds: [TimgramAgentMediaKind]) -> Bool {
        return kinds.count < 2 || kinds.allSatisfy(\.isVisual) || kinds.allSatisfy { $0 == .document } || kinds.allSatisfy { $0 == .audio }
    }

    var isVisual: Bool { return self == .photo || self == .video }

    var title: String {
        switch self {
        case .photo: return L.timgram.agentsSendFilePhoto
        case .video: return L.timgram.agentsSendFileVideo
        case .gif: return L.timgram.agentsSendFileGif
        case .sticker: return L.timgram.agentsSendFileSticker
        case .voice: return L.timgram.agentsSendFileVoice
        case .videoNote: return L.timgram.agentsSendFileVideoNote
        case .audio: return L.timgram.agentsSendFileAudio
        case .document: return L.timgram.agentsSendFileDocument
        }
    }
}
