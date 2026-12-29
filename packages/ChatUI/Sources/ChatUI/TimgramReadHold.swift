import ChatCore
import Cocoa
import HostedRows
import PlatformServices
import Postbox
import SwiftSignalKit
import InAppSettings
import LoomCore
import GGCore
import GGFeaturesShared
import TelegramContext
import TelegramCore

final class TimgramReadHold {
    private let heldPromise = ValuePromise<Bool>(false, ignoreRepeated: true)
    private let enabledPromise = ValuePromise<Bool>(TimgramHoldReadsOnReturn.isEnabled, ignoreRepeated: true)
    private let ghostPromise = ValuePromise<Bool>(false, ignoreRepeated: true)
    private let liveReadIndex = ValuePromise<MessageIndex?>(nil, ignoreRepeated: true)
    private let threadTail = ValuePromise<ThreadTail?>(nil, ignoreRepeated: true)
    private let unreadCountPromise = ValuePromise<Int32?>(nil, ignoreRepeated: true)
    private let threadRead = ValuePromise<ThreadRead?>(nil, ignoreRepeated: true)
    private var ghostDisposable: Disposable?
    // TIMGRAM: the last read message the Unread Messages row stands after.
    var edge: MessageIndex? {
        didSet { if edge != oldValue { readButton.needsUpdate?() } }
    }
    private var observers: [NSObjectProtocol] = []
    private var stopObservingEnabled: (() -> Void)?
    private weak var window: NSWindow?
    private var isHeldOnReturn = false
    // TIMGRAM: ghost mode keeps this chat's read receipts, so its reads stay held until the user asks to read it.
    private(set) var isGhost = false
    var isHeld: Bool { isHeldOnReturn || isGhost }
    let readButton = TimgramReadButton()
    var unreadCount: Int32 = 0 {
        didSet {
            unreadCountPromise.set(unreadCount)
            if unreadCount == 0 { threadRead.set(nil) }
            if unreadCount != oldValue { readButton.needsUpdate?() }
        }
    }
    private var isOnScreen = false

    init() {
        self.stopObservingEnabled = TimgramHoldReadsOnReturn.observeEnabled { [weak self] value in
            self?.enabledPromise.set(value)
        }
        let center = NotificationCenter.default
        self.observers.append(center.addObserver(forName: Platform.current.application.notification(.didResignActive), object: nil, queue: .main) { [weak self] _ in
            self?.holdIfOnScreen()
        })
        self.observers.append(center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] notification in
            guard let self, let window = notification.object as? NSWindow, window === self.window, !window.occlusionState.contains(.visible) else {
                return
            }
            self.holdIfOnScreen()
        })
    }

    deinit {
        for observer in self.observers {
            NotificationCenter.default.removeObserver(observer)
        }
        self.stopObservingEnabled?()
        self.ghostDisposable?.dispose()
    }

    func followGhost(_ values: Signal<Bool, NoError>) {
        self.ghostDisposable?.dispose()
        self.ghostDisposable = values.start(next: { [weak self] value in
            self?.isGhost = value
            self?.ghostPromise.set(value)
        })
    }

    var held: Signal<Bool, NoError> {
        return combineLatest(self.heldPromise.get(), self.enabledPromise.get(), self.ghostPromise.get())
        |> map { isHeld, isEnabled, isGhost in
            return isGhost || (isHeld && isEnabled)
        }
        |> distinctUntilChanged
    }

    // TIMGRAM: a topic's history has no live read state, so its edge is counted from the newest message.
    struct ThreadTail: Equatable {
        let threadId: Int64
        let incoming: [MessageIndex]
        let reachesNewest: Bool
        let opening: MessageIndex?

        func edge(unreadCount: Int32?, read: ThreadRead? = nil, isOpeningLive: Bool) -> MessageIndex? {
            if unreadCount == 0 { return nil }
            if let unreadCount, reachesNewest, incoming.count >= Int(unreadCount) {
                return incoming[incoming.count - Int(unreadCount)].peerLocalPredecessor()
            }
            if let read, read.threadId == threadId { return read.index }
            return isOpeningLive ? opening : nil
        }
    }

    struct ThreadRead: Equatable {
        let threadId: Int64
        let index: MessageIndex
    }

    func noteRead(to index: MessageIndex, threadId: Int64?) {
        if let threadId { threadRead.set(ThreadRead(threadId: threadId, index: index)) }
    }

    func noteHistoryView(_ view: MessageHistoryView, threadId: Int64?) {
        self.threadTail.set(threadId.map { threadId in
            ThreadTail(threadId: threadId, incoming: view.entries.filter { !$0.message.flags.intersection(.IsIncomingMask).isEmpty }.map(\.index),
                       reachesNewest: view.laterId == nil && !view.holeLater, opening: view.maxReadIndex)
        })
        guard let readStates = view.transientReadStates, case let .peer(states) = readStates, states.values.contains(where: { $0.count > 0 }) else {
            self.liveReadIndex.set(nil)
            return
        }
        self.liveReadIndex.set(MessageHistoryView(base: view, fixed: readStates, transient: readStates).maxReadIndex)
    }

    struct Separator: Equatable {
        let index: MessageIndex?
        let actionable: Bool
    }

    /// Nil until the chat first holds its reads: the opening position stays in charge until then.
    var separator: Signal<Separator?, NoError> {
        let hasHeld = Atomic(value: false)
        let unreadThread = Atomic<Int64?>(value: nil), readThread = Atomic<Int64?>(value: nil)
        return combineLatest(self.held, self.ghostPromise.get(), self.liveReadIndex.get(), self.threadTail.get(), self.unreadCountPromise.get(), self.threadRead.get())
        |> map { isHeld, isGhost, liveIndex, tail, unreadCount, read -> Separator? in
            if let tail, let unreadCount {
                if unreadCount > 0 {
                    _ = unreadThread.swap(tail.threadId)
                } else if unreadThread.with({ $0 }) == tail.threadId {
                    _ = readThread.swap(tail.threadId)
                }
            }
            if isHeld {
                _ = hasHeld.swap(true)
                let index = tail.map { $0.edge(unreadCount: unreadCount, read: read, isOpeningLive: isGhost && readThread.with { $0 } != $0.threadId) } ?? liveIndex
                return Separator(index: index, actionable: true)
            }
            return hasHeld.with { $0 } ? Separator(index: nil, actionable: false) : nil
        }
        |> distinctUntilChanged
    }

    func didAppear(in window: PlatformWindow?) {
        self.window = window as? NSWindow
        self.isOnScreen = true
    }

    func didLeave() {
        self.isOnScreen = false
        self.release()
    }

    func release() {
        self.setHeld(false)
    }

    private func holdIfOnScreen() {
        guard self.isOnScreen, TimgramHoldReadsOnReturn.isEnabled else {
            return
        }
        self.setHeld(true)
    }

    private func setHeld(_ value: Bool) {
        self.isHeldOnReturn = value
        self.heldPromise.set(value)
    }
}

// TIMGRAM: the counter and the Unread Messages row change one after the other, so the button waits for both before it appears.
final class TimgramReadButton {
    static let appearanceDelay = 0.2

    var needsUpdate: (() -> Void)?
    var show: ((Bool) -> Void)?
    var isHeld = false {
        didSet { needsUpdate?() }
    }
    private(set) var isShown = false
    private var pending: DispatchWorkItem?

    // TIMGRAM: with the row below the screen there is nothing new on it to read yet.
    static func isNeeded(unreadCount: Int32, visible: MessageIndex?, edge: MessageIndex?, showsUnreadRow: Bool) -> Bool {
        guard unreadCount > 0, !showsUnreadRow, let visible else { return false }
        return edge.map { visible > $0 } ?? true
    }

    func update(isNeeded: Bool) {
        guard isNeeded else {
            pending?.cancel()
            pending = nil
            return set(false)
        }
        guard !isShown, pending == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.pending = nil
            self?.set(true)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.appearanceDelay, execute: work)
    }

    private func set(_ value: Bool) {
        guard value != isShown else { return }
        isShown = value
        show?(value)
    }
}

extension ChatController {
    func installTimgramReadButton() {
        let button = timgramReadHold.readButton
        button.show = { [weak self] in self?.genericView.showTimgramReadButton($0) }
        button.needsUpdate = { [weak self] in self?.updateTimgramReadButton() }
        genericView.noticeActions["timgramRead"] = { [weak self] in self?.readTimgramHeldChat() }
        genericView.history.addScroll(listener: TableScrollListener(dispatchWhenVisibleRangeUpdated: false) { [weak self] _ in self?.updateTimgramReadButton() })
        show(timgramReadHold.held) { chat, isHeld in
            chat.timgramReadHold.readButton.isHeld = isHeld
        }
        show(timgramReadHold.separator) { $0.timgramReadHold.edge = $1?.index }
    }

    func updateTimgramReadButton() {
        let hold = timgramReadHold
        guard hold.readButton.isHeld else { return hold.readButton.update(isNeeded: false) }
        let history = genericView.history
        let composer = chatInteraction.bottomInset.with { $0 }
        var showsUnreadRow = false
        history.enumerateVisibleItems { item in
            if item is ChatLoomUnreadRowItem {
                showsUnreadRow = history.visibleHeight(of: item) > 0 && history.index(of: item).map { history.viewportRect(ofRow: $0).maxY > composer } == true
            }
            return !showsUnreadRow
        }
        hold.readButton.update(isNeeded: TimgramReadButton.isNeeded(unreadCount: hold.unreadCount, visible: readMark.visible, edge: hold.edge, showsUnreadRow: showsUnreadRow))
    }

    // TIMGRAM: reads what is on screen and ends the hold: a tap on the Unread Messages row or on the read button.
    func readTimgramHeldChat() {
        guard timgramReadHold.isHeld else { return }
        readMark.visible = nil
        genericView.history.notifyScrollHandlers()
        let isGhost = timgramReadHold.isGhost
        timgramReadHold.release()
        if isGhost { readTimgramGhostChat() }
    }

    func followTimgramGhostReads() {
        guard mode == .history || mode.isThreadMode else { return }
        let account = context.account.id.gg, peerId = chatLocation.peerId
        timgramReadHold.followGhost(combineLatest(
            GGGhostSettings.isEnabled.signal(for: account), GGGhostSettings.hideReadReceipts.signal(for: account),
            GGGhostSettings.exceptions.signal(for: account), GGGhostSettings.exceptAllChannels.signal(for: account),
            GGGhostSettings.exceptAllGroups.signal(for: account), GGGhostSettings.exceptFolders.signal(for: account)
        ) |> map { _ in GGGhostPolicy.hides(.readReceipts, peerId: peerId, account: account) } |> distinctUntilChanged)
    }

    // TIMGRAM: reads the chat or its topic up to the newest message on screen, on the server too: the user asked for it.
    // Until the server answers, the read stays in the ledger of kept reads.
    private func readTimgramGhostChat() {
        let edge = timgramReadHold.edge, onScreen = historyMessages().flatMap(\.messages)
        var visible = readMark.visible
        if visible == nil || edge.map({ visible! <= $0 }) == true {
            visible = onScreen.filter { !$0.flags.intersection(.IsIncomingMask).isEmpty }.map(\.index).max() ?? visible
        }
        guard let visible else { return }
        let location = chatLocation
        timgramReadHold.noteRead(to: visible, threadId: location.threadId)
        context.applyMaxReadIndex(for: location, contextHolder: chatLocationContextHolder, messageIndex: visible)
        if visible.id.namespace == Namespaces.Message.Cloud || visible.id.peerId.namespace == Namespaces.Peer.SecretChat {
            readTimgramOnServer(visible)
        } else if let cloud = onScreen.map(\.index).filter({ $0.id.namespace == Namespaces.Message.Cloud && $0 <= visible }).max() {
            context.applyMaxReadIndex(for: location, contextHolder: chatLocationContextHolder, messageIndex: cloud)
            readTimgramOnServer(cloud)
        }
    }

    private func readTimgramOnServer(_ index: MessageIndex) {
        let account: Account = context.account, threadId = chatLocation.threadId
        let peerId = index.id.peerId, maxId = index.id.id, key = peerId.ggGhostReadKey(threadId: threadId)
        _ = (account.postbox.transaction { transaction -> (Peer, Peer?)? in
            transaction.getPeer(peerId).map { peer in (peer, threadId.flatMap { peer.isMonoForum ? transaction.getPeer(PeerId($0)) : nil }) }
        } |> mapToSignal { peers -> Signal<Bool, NoError> in
            guard let (peer, subPeer) = peers else { return .single(false) }
            return GGExplicitReadRequests.readHistory(account: account, peer: peer, subPeer: subPeer, threadId: threadId, maxId: maxId, secretMaxDate: index.timestamp)
        }).start(next: { success in
            guard success else { return }
            if peerId.namespace == Namespaces.Peer.SecretChat {
                GGGhostReadLedger.shared.noteServerReadSecret(account: account.id.gg, key: key)
            } else {
                GGGhostReadLedger.shared.noteServerRead(account: account.id.gg, key: key, maxId: maxId)
            }
        })
    }
}
