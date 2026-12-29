import Foundation
import GGCore
import GGFeaturesShared
import InAppSettings
import InputDataUI
import LoomCore
import LoomTelegram
import SwiftSignalKit
import TelegramContext
import TelegramCore

final class TimgramPreferences: LoomBoundLibrary {
    private let libraries: LoomLibraries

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

    init?(_ arguments: LoomScreenArguments) {
        guard let context = arguments.context else { return nil }
        libraries = Self.make(context: context)
    }

    func bind(_ screen: inout LoomScreenConfiguration) { screen.libraries = libraries }

    private static func make(context: any AccountContextProtocol) -> LoomLibraries {
        let libraries = LoomLibraries([LoomTelegramLibraries.timgramSettings])
        let account = context.account.id.gg

        libraries.bind.timgramSettings.state { update in
            let ghost = combineLatest(ghostSwitches.map { key, setting in setting.signal(for: account) |> map { (key, $0) } })
            let antiDelete = combineLatest(antiDeleteSwitches.map { key, setting in setting.signal |> map { (key, $0) } })
            let rememberLast = Promise<Bool>()
            let stopObserving = TimgramLastFolder.observeEnabled { rememberLast.set(.single($0)) }
            let keepReadChats = Promise<Bool>()
            let stopObservingKeepRead = TimgramKeepReadChats.observeEnabled { keepReadChats.set(.single($0)) }
            let holdReadsOnReturn = Promise<Bool>()
            let stopObservingHoldReads = TimgramHoldReadsOnReturn.observeEnabled { holdReadsOnReturn.set(.single($0)) }
            let keepOneTimeMedia = Promise<Bool>()
            let stopObservingOneTimeMedia = TimgramKeepOneTimeMedia.observeEnabled { keepOneTimeMedia.set(.single($0)) }
            let agentBridge = Promise<Bool>()
            let stopObservingAgentBridge = TimgramAgentBridgeSetting.observeEnabled { agentBridge.set(.single($0)) }
            let disposable = (combineLatest(ghost, antiDelete, rememberLast.get(), keepReadChats.get(), holdReadsOnReturn.get(), keepOneTimeMedia.get(), agentBridge.get()) |> deliverOnMainQueue).start(next: { ghost, antiDelete, rememberLast, keepReadChats, holdReadsOnReturn, keepOneTimeMedia, agentBridge in
                let values = ghost + antiDelete + [("ready", true), ("rememberLastFolder", rememberLast), ("keepReadChats", keepReadChats), ("holdReadsOnReturn", holdReadsOnReturn), ("keepOneTimeMedia", keepOneTimeMedia), ("agentBridge", agentBridge)]
                update(Dictionary(uniqueKeysWithValues: values))
            })
            return {
                disposable.dispose()
                stopObserving()
                stopObservingKeepRead()
                stopObservingHoldReads()
                stopObservingOneTimeMedia()
                stopObservingAgentBridge()
            }
        }
        libraries.bind.timgramSettings.toggle { field, _ in
            if field == "rememberLastFolder" {
                TimgramLastFolder.setEnabled(!TimgramLastFolder.isEnabled)
            } else if field == "keepReadChats" {
                TimgramKeepReadChats.setEnabled(!TimgramKeepReadChats.isEnabled)
            } else if field == "holdReadsOnReturn" {
                TimgramHoldReadsOnReturn.setEnabled(!TimgramHoldReadsOnReturn.isEnabled)
            } else if field == "keepOneTimeMedia" {
                TimgramKeepOneTimeMedia.setEnabled(!TimgramKeepOneTimeMedia.isEnabled)
            } else if field == "agentBridge" {
                TimgramAgentBridgeSetting.setEnabled(!TimgramAgentBridgeSetting.isEnabled)
            } else if let setting = ghostSwitches[field] {
                setting.set(!setting.value(for: account), for: account)
            } else if let setting = antiDeleteSwitches[field] {
                setting.set(!setting.value)
            }
        }
        libraries.bind.timgramSettings.agents { emit in
            TimgramAgentAccess.shared.observe { grants in
                let items = grants.sorted { $0.program.name.localizedCaseInsensitiveCompare($1.program.name) == .orderedAscending }.map { grant -> Value in
                    .record(["id": .string(grant.program.id), "name": .string(grant.program.name), "signer": grant.program.signer.map { .string($0) } ?? .null,
                             "remembered": .bool(grant.program.isRemembered), "allowed": .bool(grant.isAllowed), "savedMessages": .string(grant.savedMessages.rawValue),
                             "sending": .string(grant.sending.rawValue), "lastUsed": .int(Int(grant.lastUsed.timeIntervalSince1970))])
                }
                emit(["ready": true, "items": .list(items)])
            }
        }
        libraries.bind.timgramSettings.setAgent { id, field, value, _ in
            TimgramAgentAccess.shared.update(id) { grant in
                if field == "allowed" {
                    grant.isAllowed = value == "yes"
                } else if let rule = TimgramAgentRule(rawValue: value) {
                    if field == "savedMessages" { grant.savedMessages = rule }
                    if field == "sending" { grant.sending = rule }
                }
            }
        }
        libraries.bind.timgramSettings.removeAgent { id, _ in
            TimgramAgentAccess.shared.remove(id)
        }
        return libraries
    }
}
