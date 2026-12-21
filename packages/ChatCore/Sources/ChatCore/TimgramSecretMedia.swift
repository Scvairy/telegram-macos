import Foundation
import Postbox
import TelegramCore

public enum TimgramSecretMedia {
    public static func showsAsRegular(_ message: Message) -> Bool {
        message.ggRawContainsSecretMedia && !message.containsSecretMedia
    }

    public static func register() {
        GGRestrictionHooks.secretMediaDisplay.register({ _ in
            return false
        })
        GGPresenceHooks.consumeContent.register({ request in
            return request.message.ggRawContainsSecretMedia ? false : nil
        })
        GGRestrictionHooks.reportMediaScreenshot.register({ message in
            return message.ggRawContainsSecretMedia ? false : nil
        })
    }
}
