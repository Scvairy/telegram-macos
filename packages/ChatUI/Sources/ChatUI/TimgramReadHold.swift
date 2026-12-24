import Cocoa
import PlatformServices
import Postbox
import SwiftSignalKit
import InAppSettings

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

    struct Separator: Equatable {
        let index: MessageIndex?
        let actionable: Bool
    }

    /// Nil until the chat first holds its reads: the opening position stays in charge until then.
    var separator: Signal<Separator?, NoError> {
        let hasHeld = Atomic(value: false)
        return combineLatest(self.held, self.liveReadIndex.get())
        |> map { isHeld, liveIndex -> Separator? in
            if isHeld {
                _ = hasHeld.swap(true)
                return Separator(index: liveIndex, actionable: true)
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
        self.isHeld = value
        self.heldPromise.set(value)
    }
}
