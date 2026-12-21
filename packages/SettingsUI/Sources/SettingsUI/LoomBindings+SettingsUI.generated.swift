import LoomCore
import LoomTelegram

extension LoomBind {
    var timgramSettings: TimgramSettingsLibrary { TimgramSettingsLibrary(libraries: libraries) }

    struct TimgramSettingsLibrary {
        let libraries: LoomLibraries

        func state(_ body: @escaping (_ emit: LoomEmit) -> () -> Void) { libraries.bindSource("timgramSettings.state", body) }
        func toggle(_ body: @escaping (_ field: String, _ call: LoomCall) -> Void) { libraries.bindAction("timgramSettings.toggle", body) }
    }
}
