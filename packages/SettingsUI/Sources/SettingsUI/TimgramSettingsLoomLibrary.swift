import Foundation
import GGCore
import GGFeaturesShared
import InAppSettings
import LoomCore
import LoomTelegram
import SwiftSignalKit
import TelegramContext
import TelegramCore

enum TimgramSettingsLoomLibrary {
    private static let ghostSwitches: [String: GGAccountSetting<Bool>] = [
        "ghostMode": GGGhostSettings.isEnabled,
        "hideReadReceipts": GGGhostSettings.hideReadReceipts,
        "hideStoryViews": GGGhostSettings.hideStoryViews,
        "hideOnline": GGGhostSettings.hideOnline,
        "hideTyping": GGGhostSettings.hideTyping,
    ]

    private static let antiDeleteSwitches: [String: GGSetting<Bool>] = [
        "antiDelete": GGAntiDeleteSettings.enabled,
        "keepOwn": GGAntiDeleteSettings.keepOwn,
        "keepSelfDestructing": GGAntiDeleteSettings.keepSelfDestructing,
        "secretChats": GGAntiDeleteSettings.secretChats,
        "keepMedia": GGAntiDeleteSettings.keepMedia,
        "editHistory": GGAntiDeleteSettings.editHistory,
        "excludeGroups": GGAntiDeleteSettings.excludeGroups,
        "excludeChannels": GGAntiDeleteSettings.excludeChannels,
        "excludeBots": GGAntiDeleteSettings.excludeBots,
    ]

    static func make(context: any AccountContextProtocol) -> LoomLibraries {
        let libraries = LoomLibraries([LoomTelegramLibraries.timgramSettings])
        let account = context.account.id.gg

        libraries.implementSource("timgramSettings.state") { _, _, update in
            let ghost = combineLatest(ghostSwitches.map { key, setting in setting.signal(for: account) |> map { (key, $0) } })
            let antiDelete = combineLatest(antiDeleteSwitches.map { key, setting in setting.signal |> map { (key, $0) } })
            let rememberLast = Promise<Bool>()
            let stopObserving = TimgramLastFolder.observeEnabled { rememberLast.set(.single($0)) }
            let keepReadChats = Promise<Bool>()
            let stopObservingKeepRead = TimgramKeepReadChats.observeEnabled { keepReadChats.set(.single($0)) }
            let holdReadsOnReturn = Promise<Bool>()
            let stopObservingHoldReads = TimgramHoldReadsOnReturn.observeEnabled { holdReadsOnReturn.set(.single($0)) }
            let disposable = (combineLatest(ghost, antiDelete, rememberLast.get(), keepReadChats.get(), holdReadsOnReturn.get()) |> deliverOnMainQueue).start(next: { ghost, antiDelete, rememberLast, keepReadChats, holdReadsOnReturn in
                var fields: [String: Value] = ["ready": .bool(true), "rememberLastFolder": .bool(rememberLast), "keepReadChats": .bool(keepReadChats), "holdReadsOnReturn": .bool(holdReadsOnReturn)]
                for (key, value) in ghost + antiDelete {
                    fields[key] = .bool(value)
                }
                update(.record(fields))
            })
            return {
                disposable.dispose()
                stopObserving()
                stopObservingKeepRead()
                stopObservingHoldReads()
            }
        }
        libraries.implementAction("timgramSettings.toggle") { args, _ in
            let field = args.first?.text ?? ""
            if field == "rememberLastFolder" {
                TimgramLastFolder.setEnabled(!TimgramLastFolder.isEnabled)
            } else if field == "keepReadChats" {
                TimgramKeepReadChats.setEnabled(!TimgramKeepReadChats.isEnabled)
            } else if field == "holdReadsOnReturn" {
                TimgramHoldReadsOnReturn.setEnabled(!TimgramHoldReadsOnReturn.isEnabled)
            } else if let setting = ghostSwitches[field] {
                setting.set(!setting.value(for: account), for: account)
            } else if let setting = antiDeleteSwitches[field] {
                setting.set(!setting.value)
            }
        }
        return libraries
    }
}
