import Cocoa
import SwiftSignalKit
import InAppSettings

final class TimgramReadHold {
    private let heldPromise = ValuePromise<Bool>(false, ignoreRepeated: true)
    private let enabledPromise = ValuePromise<Bool>(TimgramHoldReadsOnReturn.isEnabled, ignoreRepeated: true)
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

extension ChatController {
    func timgramInstallReadHold() {
        switch self.mode {
        case .history, .thread:
            break
        default:
            return
        }
        let context = self.context
        let contextHolder = self.chatLocationContextHolder
        self.chatInteraction.timgramMarkAsRead = { [weak self] in
            self?.timgramReadHold.release()
        }
        let unreadCount = self.chatLocationValue
        |> mapToSignal { location in
            return context.chatLocationUnreadCount(for: location, contextHolder: contextHolder)
        }
        self.timgramReadHoldDisposable.set(combineLatest(queue: .mainQueue(), self.timgramReadHold.held, unreadCount).start(next: { [weak self] isHeld, unreadCount in
            guard let self else {
                return
            }
            let isShown = isHeld && unreadCount > 0
            if self.chatInteraction.timgramMarkAsReadShown == isShown {
                return
            }
            self.chatInteraction.timgramMarkAsReadShown = isShown
            if self.isLoaded() {
                self.genericView.updateHeader(self.chatInteraction.presentation, true)
            }
        }))
    }
}
