import FeatureNavigation
import InputDataUI
import LoomCore
import LoomUI
import Postbox
import SwiftSignalKit
import TelegramContext
import TelegramCore
import TelegramUtils

func timgramOffersFolders(_ peer: Peer, context: any AccountContextProtocol) -> Bool {
    switch peer {
    case let user as TelegramUser: return user.id != context.peerId && !user.isDeleted
    case let group as TelegramGroup: return group.membership == .Member
    case let channel as TelegramChannel: return channel.participationStatus == .member && !channel.isMonoForum
    default: return false
    }
}

func timgramFolderMenuItem(_ fields: LoomRecord, peer: Peer, context: any AccountContextProtocol) -> ContextMenuItem {
    let item = ContextMenuItem(fields["title"]?.text ?? "", itemImage: fields["icon"]?.asString)
    let submenu = LoomMenuHost()
    let create = fields["create"]?.text ?? ""
    submenu.asyncItemsProvider = { ready in
        let choices: Signal<[PeerFolderChoice], NoError> = AppActions.perform(.featurePeerFolders, context, EnginePeer(peer)) ?? .single([])
        return (choices |> take(1) |> deliverOnMainQueue).start(next: { ready(timgramFolderRows($0, create: create) {
            LoomScreens.open("settings.folders", context: context, native: ["environment": context], presentation: .push)
        }) })
    }
    item.documentSubmenu = submenu
    return item
}

func timgramFolderRows(_ choices: [PeerFolderChoice], create: String, openFolders: @escaping () -> Void) -> [ContextMenuItem] {
    guard !choices.isEmpty else {
        return [ContextMenuItem(create, handler: openFolders, itemImage: "menu_folder_add")]
    }
    return choices.map { choice in
        let row = ContextMenuItem(choice.title, handler: choice.pick, state: choice.included ? .on : nil)
        row.isEnabled = choice.enabled
        return row
    }
}
