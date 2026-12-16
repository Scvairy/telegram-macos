import Foundation
import Postbox
import TelegramCore

public enum Handoff {
    public static let activityType = "me.scvairy.Timgram.chat"
    private static let peerIdKey = "peerId"
    private static let accountPeerIdKey = "accountPeerId"
    private static let threadIdKey = "threadId"
    private static let screenKey = "screen"
    private static let messageIdKey = "messageId"
    private static let messageTimestampKey = "messageTimestamp"

    public enum Screen: String {
        case chat
        case info
    }

    public struct Target: Equatable {
        public let screen: Screen
        public let accountPeerId: PeerId
        public let peerId: PeerId
        public let threadId: Int64?
        public let message: MessageIndex?

        public init(screen: Screen, accountPeerId: PeerId, peerId: PeerId, threadId: Int64? = nil, message: MessageIndex? = nil) {
            self.screen = screen
            self.accountPeerId = accountPeerId
            self.peerId = peerId
            self.threadId = threadId
            self.message = message
        }
    }

    private final class PositionDelegate: NSObject, NSUserActivityDelegate {
        private let lowestVisibleMessage: () -> MessageIndex?

        init(lowestVisibleMessage: @escaping () -> MessageIndex?) {
            self.lowestVisibleMessage = lowestVisibleMessage
        }

        func userActivityWillSave(_ userActivity: NSUserActivity) {
            let read = lowestVisibleMessage
            let message = Thread.isMainThread ? read() : DispatchQueue.main.sync(execute: read)
            var userInfo = userActivity.userInfo as? [String: Any] ?? [:]
            Handoff.set(message, in: &userInfo)
            userActivity.userInfo = userInfo
        }
    }

    private static var current: NSUserActivity?
    private static var positionDelegate: PositionDelegate?
    private static weak var owner: AnyObject?
    private static var refreshTimer: Timer?
    private static var sentMessage: MessageIndex?

    public static func publishInfo(owner: AnyObject, accountPeerId: PeerId, peerId: PeerId, isTopic: Bool) {
        let target = !isTopic && peerId != accountPeerId ? Target(screen: .info, accountPeerId: accountPeerId, peerId: peerId) : nil
        publish(owner: owner, target: target, title: nil)
    }

    public static func publish(owner: AnyObject, target: Target?, title: String?, lowestVisibleMessage: (() -> MessageIndex?)? = nil) {
        end()
        guard let target, target.peerId.namespace != Namespaces.Peer.SecretChat else {
            return
        }
        let message = lowestVisibleMessage?()
        var userInfo: [String: Any] = [
            peerIdKey: NSNumber(value: target.peerId.toInt64()),
            accountPeerIdKey: NSNumber(value: target.accountPeerId.toInt64()),
            screenKey: target.screen.rawValue
        ]
        if let threadId = target.threadId {
            userInfo[threadIdKey] = NSNumber(value: threadId)
        }
        set(message, in: &userInfo)
        let activity = NSUserActivity(activityType: activityType)
        activity.title = title
        activity.userInfo = userInfo
        activity.isEligibleForHandoff = true
        activity.isEligibleForSearch = false
        activity.isEligibleForPublicIndexing = false
        current = activity
        Self.owner = owner
        sentMessage = message
        activity.becomeCurrent()
        if let lowestVisibleMessage {
            let delegate = PositionDelegate(lowestVisibleMessage: lowestVisibleMessage)
            positionDelegate = delegate
            activity.delegate = delegate
            let timer = Timer(timeInterval: 1.0, repeats: true) { _ in
                guard let activity = current else {
                    return
                }
                let message = lowestVisibleMessage()
                if message != sentMessage {
                    sentMessage = message
                    activity.needsSave = true
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            refreshTimer = timer
        }
    }

    private static func set(_ message: MessageIndex?, in userInfo: inout [String: Any]) {
        userInfo[messageIdKey] = message.map { NSNumber(value: $0.id.id) }
        userInfo[messageTimestampKey] = message.map { NSNumber(value: $0.timestamp) }
    }

    public static func resign(owner: AnyObject) {
        guard Self.owner === owner else {
            return
        }
        end()
    }

    private static func end() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        sentMessage = nil
        current?.delegate = nil
        positionDelegate = nil
        current?.invalidate()
        current = nil
        owner = nil
    }

    public static func target(from activity: NSUserActivity) -> Target? {
        guard activity.activityType == activityType, let userInfo = activity.userInfo, let peerId = (userInfo[peerIdKey] as? NSNumber)?.int64Value, let accountPeerId = (userInfo[accountPeerIdKey] as? NSNumber)?.int64Value else {
            return nil
        }
        let screen = (userInfo[screenKey] as? String).flatMap(Screen.init(rawValue:)) ?? .chat
        var message: MessageIndex?
        if let id = (userInfo[messageIdKey] as? NSNumber)?.int32Value, let timestamp = (userInfo[messageTimestampKey] as? NSNumber)?.int32Value {
            message = MessageIndex(id: MessageId(peerId: PeerId(peerId), namespace: Namespaces.Message.Cloud, id: id), timestamp: timestamp)
        }
        return Target(screen: screen, accountPeerId: PeerId(accountPeerId), peerId: PeerId(peerId), threadId: (userInfo[threadIdKey] as? NSNumber)?.int64Value, message: message)
    }
}
