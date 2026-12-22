import LoomCore
import LoomTelegram

extension LoomBind {
    var timgramSettings: TimgramSettingsLibrary { TimgramSettingsLibrary(libraries: libraries) }

    struct TimgramSettingsLibrary {
        let libraries: LoomLibraries

        func state(_ body: @escaping (_ emit: LoomEmit) -> () -> Void) { libraries.bindSource("timgramSettings.state", body) }
        func toggle(_ body: @escaping (_ field: String, _ call: LoomCall) -> Void) { libraries.bindAction("timgramSettings.toggle", body) }
        func agents(_ body: @escaping (_ emit: LoomEmit) -> () -> Void) { libraries.bindSource("timgramSettings.agents", body) }
        func setAgent(_ body: @escaping (_ id: String, _ field: String, _ value: String, _ call: LoomCall) -> Void) { libraries.bindAction("timgramSettings.setAgent", body) }
        func removeAgent(_ body: @escaping (_ id: String, _ call: LoomCall) -> Void) { libraries.bindAction("timgramSettings.removeAgent", body) }
    }
}
