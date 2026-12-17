import TGUIKit
import ImageDecodeXPC
import Cocoa
import LoomCompilerXPC
import LoomCore
import LoomTelegram
import DocumentXPC
import ApiCredentials
import CrashRecoveryUI
import LockdownMode
import SharedCore
import GGCore
import GGFeaturesShared
import LocalAnimations
import TelegramMediaResources
import MediaDecodeXPC
#if !APP_STORE
import SettingsUI
import ChatUI

LoomDeveloperMCPLaunch.runIfRequested()
#endif

#if DEBUG || LOOM_BENCH
LaunchTimeline.start()
#endif

UserDefaults.standard.register(defaults: ["NSViewCanUseGPUAcceleration": false])

if let value = getenv("MallocSpaceEfficient"), String(cString: value) == "1" {
    unsetenv("MallocSpaceEfficient")
    if UserDefaults.standard.object(forKey: "CompactMemoryAllocator") as? Bool == false, let executable = Bundle.main.executablePath {
        execv(executable, CommandLine.unsafeArgv)
    }
}

// TIMGRAM: take ownership before crash markers, migration or any database access.
guard let timgramProfile = ApiEnvironment.containerURL, TimgramProfileLock.acquire(timgramProfile) else {
    exit(EXIT_FAILURE)
}

MediaDecodeClient.shared.prewarm()

SharedCore.initializeOpenSSL()
// TIMGRAM: start Ghostgram's settings and TelegramCore handlers in this profile before any account starts.
GGCore.bootstrap(GGCoreEnvironment(appGroupPath: timgramProfile.path, process: .app))
GGFeaturesShared.registerForApp()
// TIMGRAM: self-destructing photos and videos open like ordinary media, unconsumed, as in Ghostgram for iOS.
TimgramSecretMedia.register()
GGCore.runGlobalMigrations()
GGHookRegistry.freeze()
#if DEBUG
if let profile = ApiEnvironment.isolatedTestProfile, let defaults = UserDefaults(suiteName: "me.scvairy.Timgram.macos.isolated." + profile) {
    let standard: @convention(block) (AnyObject) -> UserDefaults = { _ in defaults }
    if let method = class_getClassMethod(UserDefaults.self, #selector(getter: UserDefaults.standard)) {
        method_setImplementation(method, imp_implementationWithBlock(standard))
    }
}
#endif
if LockdownMode.restrictImageFormats() { ImageDecodeImageIOPolicy.restrictFormats() }

if let groupURL = ApiEnvironment.legacyContainerURL {
    armCrashMarker(folder: groupURL.appendingPathComponent(ApiEnvironment.prefix).path)
}

LoomHostProfile.current = .telegram
LoomCompilerClient.install()
#if DEBUG
LoomDebugEditor.installLiveReload()
#endif

installLegacyPresentationAdapters()
installTelegramThemeHooks()
installInputDataUIHooks()
installTooltipBodyHooks()
installFeatureNavigationHooks()
installLoomScreens()
installLoomUpdates()
installAppActions()
installLocalAgentHooks()
installPasscodeUIHooks()
installNotificationListenerHooks()
installFilePanelsHooks()
installTelegramLinksHooks()
installInputTextViewHooks()
installInstantPageRenderHooks()
installMediaRenderHooks()
installLottieRenderHooks()
DispatchQueue.global(qos: .userInitiated).async {
    ImageDecodeClient.shared.prewarm()
}
installCollageHooks()
installMessagePermissionsHooks()
installMessageTextUtilsHooks()
installInstantPageUIHooks()
installBrowserUIHooks()
installCallsCoreUIHooks()
installPaymentsUIHooks()
installStarsUIHooks()
installMediaRecorderUIHooks()
installVideoRecorderPresentationHooks()
installProxyUIHooks()
installGalleryUIHooks()
installPollResultsUIHooks()
installWallpaperUIHooks()
installCallSettingsUIHooks()
installSettingsUIHooks()
installDataUsageUIHooks()
installStoriesUIHooks()
installPhoneCallUIHooks()
installBoostUIHooks()
installGroupCallUIHooks()
installScreenCaptureUIHooks()
installChatHistoryModelHooks()
installChatPanelsUIHooks()
installSelectPeersUIHooks()
installChatInterfaceUIHooks()
installChatMediaUIHooks()
installWidgetEngineService()
installChatHistoryUIHooks()
installChatInputUIHooks()
installChatUIHooks()
installEntertainmentUIHooks()
installPeerMediaUIHooks()
installAuthUIHooks()
installPassportPhoneInputHooks()
installGroupCallScreenUIHooks()
installChatListUIHooks()
installShareUIHooks()
installChannelAdminUIHooks()
installAudioPlayerUIHooks()
installPeerInfoUIHooks()
installAIAssistantHooks()
installAIAssistantActivityHooks()
installLoomEngines()
installLoomTelegramReadHooks()
installLoomAgentScreens()
installLoomStoreHooks()
LoomEditorTools.install()
#if DEBUG || LOOM_BENCH
LaunchTimeline.mark("main.hooksInstalled")
#endif

#if DEBUG
installAppLabs()
DispatchQueue.main.async { LoomDebugEditor.install(); DevInspector.install(); Mockups.install() }
#if !APP_STORE
if UpdateArchitectureLab.runIfRequested() {
    exit(0)
}
#endif
#endif

LocalBundleResources.install(RemoteAnimations.shared)

DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) {
    DocumentClient.shared.prewarm()
    DocumentClient.fast.prewarm()
}

#if DEBUG || LOOM_BENCH
LaunchTimeline.mark("main.applicationMain")
#endif
_ = NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)
