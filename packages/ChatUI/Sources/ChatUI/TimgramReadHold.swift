import Cocoa
import Postbox
import SwiftSignalKit
import InAppSettings
import TGUIKit
import TelegramTheme

final class TimgramReadHold {
    private let heldPromise = ValuePromise<Bool>(false, ignoreRepeated: true)
    private let enabledPromise = ValuePromise<Bool>(TimgramHoldReadsOnReturn.isEnabled, ignoreRepeated: true)
    private let liveReadIndex = ValuePromise<MessageIndex?>(nil, ignoreRepeated: true)
    private var observers: [NSObjectProtocol] = []
    private var stopObservingEnabled: (() -> Void)?
    private weak var window: NSWindow?
    private(set) var isHeld = false
    private var isOnScreen = false

    init() {
        self.stopObservingEnabled = TimgramHoldReadsOnReturn.observeEnabled { [weak self] value in
            self?.enabledPromise.set(value)
        }
        let center = NotificationCenter.default
        self.observers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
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
    }

    var held: Signal<Bool, NoError> {
        return combineLatest(self.heldPromise.get(), self.enabledPromise.get())
        |> map { isHeld, isEnabled in
            return isHeld && isEnabled
        }
        |> distinctUntilChanged
    }

    func noteHistoryView(_ view: MessageHistoryView) {
        guard let readStates = view.transientReadStates, case let .peer(states) = readStates, states.values.contains(where: { $0.count > 0 }) else {
            self.liveReadIndex.set(nil)
            return
        }
        self.liveReadIndex.set(MessageHistoryView(base: view, fixed: readStates, transient: readStates).maxReadIndex)
    }

    func unreadIndex(_ openingIndex: Signal<MessageIndex?, NoError>) -> Signal<MessageIndex?, NoError> {
        let heldIndex = Atomic<MessageIndex?>(value: nil)
        return combineLatest(openingIndex, self.held, self.liveReadIndex.get())
        |> map { openingIndex, isHeld, liveIndex -> MessageIndex? in
            if isHeld, let liveIndex {
                let _ = heldIndex.swap(liveIndex)
                return liveIndex
            }
            return heldIndex.with { $0 } ?? openingIndex
        }
        |> distinctUntilChanged
    }

    func didAppear(in window: NSWindow?) {
        self.window = window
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
        self.isHeld = value
        self.heldPromise.set(value)
    }
}

final class TimgramMarkAsReadPill {
    private static let height: CGFloat = 20
    private static let trailingInset: CGFloat = 6

    private weak var host: ChatLoomHistoryListHost?
    private let button = TextButton()
    private var isActive = false
    private var isShown = false
    private weak var appliedTheme: TelegramPresentationTheme?

    init(host: ChatLoomHistoryListHost, action: @escaping () -> Void) {
        self.host = host
        self.button.isHidden = true
        self.button.set(handler: { _ in
            action()
        }, for: .Click)
        self.button.setAccessibilityLabel(L.timgram.chatMarkAsRead)
    }

    deinit {
        self.button.removeFromSuperview()
    }

    func setActive(_ isActive: Bool) {
        guard self.isActive != isActive else {
            return
        }
        self.isActive = isActive
        self.update()
    }

    func update() {
        guard self.isActive, let host = self.host else {
            self.setShown(false)
            return
        }
        let container = host.stickyHeaders.container
        if self.button.superview !== container || container.subviews.last !== self.button {
            container.addSubview(self.button, positioned: .above, relativeTo: nil)
        }
        if self.appliedTheme !== theme {
            self.appliedTheme = theme
            self.button.set(font: .medium(.text), for: .Normal)
            self.button.set(color: theme.colors.underSelectedColor, for: .Normal)
            self.button.set(background: theme.colors.accent, for: .Normal)
            self.button.set(text: L.timgram.chatMarkAsRead, for: .Normal)
            self.button.sizeToFit(NSMakeSize(16, 0), NSMakeSize(0, TimgramMarkAsReadPill.height), thatFit: true)
            self.button.layer?.cornerRadius = TimgramMarkAsReadPill.height / 2
        }

        let height = TimgramMarkAsReadPill.height
        let metrics = ChatHistoryMetrics.current
        let pinnedY = host.stickyHeaders.inset + floor((metrics.dateRowHeight - height) / 2)
        let viewportHeight = container.frame.height
        var y = pinnedY
        let model = host.model
        if let row = model.list.firstIndex(where: { $0 is ChatLoomUnreadRowItem }) {
            let rect = model.viewportRect(ofRow: row)
            let rowCenterFromTop = viewportHeight - rect.midY
            y = max(floor(rowCenterFromTop - height / 2), pinnedY)
            if y + height > viewportHeight {
                self.setShown(false)
                return
            }
        }
        let width = self.button.frame.width
        let x = container.frame.width - metrics.unreadHorizontalInset - TimgramMarkAsReadPill.trailingInset - width
        self.button.setFrameOrigin(NSMakePoint(floor(x), y))
        self.setShown(true)
    }

    private func setShown(_ isShown: Bool) {
        guard self.isShown != isShown else {
            return
        }
        self.isShown = isShown
        self.button.isHidden = !isShown
    }
}

extension ChatController {
    func timgramInstallReadHold() {
        switch self.mode {
        case .history, .thread:
            break
        default:
            return
        }
        guard let host = self.genericView.loomHistoryList else {
            return
        }
        let pill = TimgramMarkAsReadPill(host: host, action: { [weak self] in
            self?.timgramReadHold.release()
        })
        self.genericView.timgramMarkAsReadPill = pill
        let context = self.context
        let contextHolder = self.chatLocationContextHolder
        let unreadCount = self.chatLocationValue
        |> mapToSignal { location in
            return context.chatLocationUnreadCount(for: location, contextHolder: contextHolder)
        }
        self.timgramReadHoldDisposable.set(combineLatest(queue: .mainQueue(), self.timgramReadHold.held, unreadCount).start(next: { isHeld, unreadCount in
            pill.setActive(isHeld && unreadCount > 0)
        }))
    }
}
