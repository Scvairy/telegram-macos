import AppKit
import ChatHistoryModel
import InputDataUI
import InputTextView
import InputView
import LoomAppKit
import PlatformMac
@_spi(LoomTools) import LoomUI
import Postbox
import TelegramCore
import TelegramTheme
import XCTest
@testable import ChatUI

private final class PointerWindow: Window {
    var pointer = NSPoint.zero
    override var mouseLocationOutsideOfEventStream: NSPoint { pointer }
}

private final class PrivatePasteboardPlatform: PlatformServicing {
    private let base: PlatformServicing
    let pasteboard: PlatformPasteboard

    init(_ base: PlatformServicing) {
        self.base = base
        pasteboard = NSPasteboard.withUniqueName().platformPasteboard
    }

    var workspace: PlatformWorkspace { base.workspace }
    var accessibility: PlatformAccessibility { base.accessibility }
    var screens: PlatformScreens { base.screens }
    var cursor: PlatformCursor { base.cursor }
    var haptics: PlatformHaptics { base.haptics }
    var sounds: PlatformSounds { base.sounds }
    var audio: PlatformAudio { base.audio }
    func makeVideoFrameDisplay<Sample>(for display: AnyObject, sample: Sample.Type) -> PlatformVideoFrameDisplay<Sample>? { base.makeVideoFrameDisplay(for: display, sample: sample) }
    @discardableResult func drawGradient(_ colors: [PlatformColor], from start: CGPoint, to end: CGPoint, in nativeContext: AnyObject) -> Bool { base.drawGradient(colors, from: start, to: end, in: nativeContext) }
    func sampleVideoLayer(_ nativeLayer: AnyObject) -> PlatformSampleVideoLayer? { base.sampleVideoLayer(nativeLayer) }
    var speech: PlatformSpeech { base.speech }
    var notifications: PlatformNotifications { base.notifications }
    var mapSnapshots: PlatformMapSnapshots { base.mapSnapshots }
    func makeMapView(accessibilityLabel: String) -> PlatformMapView? { base.makeMapView(accessibilityLabel: accessibilityLabel) }
    func makeWidgetStage(content: AnyObject, origin: CGPoint, canvasSize: CGSize, scale: CGFloat) -> PlatformWidgetStage? { base.makeWidgetStage(content: content, origin: origin, canvasSize: canvasSize, scale: scale) }
    func makeRemoteWidgetHost(width: CGFloat, windowThreshold: @escaping () -> Double) -> PlatformRemoteWidgetHost? { base.makeRemoteWidgetHost(width: width, windowThreshold: windowThreshold) }
    func makePreviewMap(showsPitchControl: Bool) -> PlatformPreviewMap? { base.makePreviewMap(showsPitchControl: showsPitchControl) }
    var filePanels: PlatformFilePanels { base.filePanels }
    var filePreviews: PlatformFilePreviews? { base.filePreviews }
    func makeExternalVideoPlayer() -> PlatformExternalVideoPlayer? { base.makeExternalVideoPlayer() }
    func makeAACEncoder(_ configuration: PlatformAACEncoderConfiguration) -> PlatformAACEncoder? { base.makeAACEncoder(configuration) }
    func makeH264Encoder(_ configuration: PlatformH264EncoderConfiguration) -> PlatformH264Encoder? { base.makeH264Encoder(configuration) }
    var videoMedia: PlatformVideoMedia? { base.videoMedia }
    func makeVideoEncoder(_ configuration: PlatformVideoEncoderConfiguration) -> PlatformVideoEncoder? { base.makeVideoEncoder(configuration) }
    func makeVideoFileExport(_ request: PlatformVideoFileExportRequest) -> PlatformVideoFileExport? { base.makeVideoFileExport(request) }
    func makeVideoEditSession(url: URL) -> PlatformVideoEditSession? { base.makeVideoEditSession(url: url) }
    var sharing: PlatformSharing { base.sharing }
    var mediaControls: PlatformMediaControls { base.mediaControls }
    var mediaFiles: PlatformMediaFiles? { base.mediaFiles }
    var capturePermissions: PlatformCapturePermissions { base.capturePermissions }
    var captureProtection: PlatformCaptureProtection { base.captureProtection }
    var captureDevices: PlatformCaptureDevices { base.captureDevices }
    func makeCameraSession(uniqueID: String) -> PlatformCameraSession? { base.makeCameraSession(uniqueID: uniqueID) }
    var location: PlatformLocation { base.location }
    var userVerification: PlatformUserVerification { base.userVerification }
    var application: PlatformApplication { base.application }
    var input: PlatformInput { base.input }
    var glass: PlatformGlassFactory { base.glass }
    var videoMessageMovies: PlatformVideoMessageMovies? { base.videoMessageMovies }
    func cameraVideoRecorder(queue: DispatchQueue) -> PlatformCameraVideoRecorder? { base.cameraVideoRecorder(queue: queue) }
    func makeStoryCamera() -> PlatformStoryCamera? { base.makeStoryCamera() }
    var mediaEditing: PlatformMediaEditing? { base.mediaEditing }
    func makeMediaPlayer() -> PlatformMediaPlayer? { base.makeMediaPlayer() }
    func makeLoopingVideoPlayer(url: URL, range: PlatformMediaRange?) -> PlatformLoopingVideoPlayer? { base.makeLoopingVideoPlayer(url: url, range: range) }
    func displayClock(display: UInt32?, frame: @escaping (Double) -> Void) -> PlatformDisplayClock? { base.displayClock(display: display, frame: frame) }
    var fonts: PlatformFonts { base.fonts }
    var formulaFonts: PlatformFormulaFonts { base.formulaFonts }
    var textStyles: PlatformTextStyles { base.textStyles }
    var compositor: PlatformCompositor { base.compositor }
    func shaderLibraryContains(_ functionName: String, in bundle: Bundle) -> Bool { base.shaderLibraryContains(functionName, in: bundle) }
    var pictures: PlatformPictures { base.pictures }
    func tiffData(_ nativeImage: AnyObject) -> Data? { base.tiffData(nativeImage) }
    func image(_ nativeImage: AnyObject) -> PlatformImage? { base.image(nativeImage) }
    func jpegData(_ nativeImage: AnyObject, quality: Float) -> Data? { base.jpegData(nativeImage, quality: quality) }
    func jpegData(_ nativeImage: AnyObject, quality: Float, preservingColorProfile: Bool) -> Data? { base.jpegData(nativeImage, quality: quality, preservingColorProfile: preservingColorProfile) }
    func jpegData(_ nativeImage: AnyObject, quality: Double, maximumPixelSize: Int) -> Data? { base.jpegData(nativeImage, quality: quality, maximumPixelSize: maximumPixelSize) }
    func pngData(_ nativeImage: AnyObject) -> Data? { base.pngData(nativeImage) }
    func imageData(_ nativeImage: AnyObject, typeIdentifier: String) -> Data? { base.imageData(nativeImage, typeIdentifier: typeIdentifier) }
    func nativeImage(_ image: PlatformImage) -> AnyObject? { base.nativeImage(image) }
    func pasteboard(named name: String) -> PlatformPasteboard { base.pasteboard(named: name) }
    func isolatedService(_ helper: IsolatedHelper) -> IsolatedService { base.isolatedService(helper) }
    func webHost(_ embed: PlatformWebEmbed) -> PlatformHost? { base.webHost(embed) }
    func distanceString(meters: Double) -> String { base.distanceString(meters: meters) }
    func multiplyColors(of nativeBitmap: AnyObject, by matrix: PlatformColorMatrix) -> Bool { base.multiplyColors(of: nativeBitmap, by: matrix) }
    func makeVideoTransfer() -> PlatformVideoTransfer? { base.makeVideoTransfer() }
    func makeVideoFramePool() -> PlatformVideoFramePool? { base.makeVideoFramePool() }
    func makeSampleSynchronizer(videoDisplay: AnyObject?) -> (any PlatformSampleSynchronizer)? { base.makeSampleSynchronizer(videoDisplay: videoDisplay) }
    var sampleBuffers: (any PlatformSampleBuffers)? { base.sampleBuffers }
    func mapChroma8(from source: AnyObject, to target: AnyObject, table: [UInt8]) -> Bool { base.mapChroma8(from: source, to: target, table: table) }
    func averageColor(of nativeImage: AnyObject, in space: PlatformColorSpace) -> PlatformColor? { base.averageColor(of: nativeImage, in: space) }
    func pdf(of text: NSAttributedString, layout: PlatformPDFLayout) -> Data? { base.pdf(of: text, layout: layout) }
    var geocoder: PlatformGeocoder { base.geocoder }
    var biometricsAvailable: Bool { base.biometricsAvailable }
    var passkeys: PlatformPasskeys { base.passkeys }
    var store: PlatformStore? { base.store }
    var network: PlatformNetwork { base.network }
    var power: PlatformPower { base.power }
    var memoryPressure: PlatformMemoryPressure { base.memoryPressure }
    var searchIndex: PlatformSearchIndex { base.searchIndex }
    var webViews: PlatformWebViews? { base.webViews }
    func paymentPage(_ setup: PlatformPaymentPageSetup) -> PlatformPaymentPage? { base.paymentPage(setup) }
    var languageRecognition: PlatformLanguageRecognition { base.languageRecognition }
    var qrCodes: PlatformQRCodeReading { base.qrCodes }
    var secrets: PlatformSecrets { base.secrets }
    var verifiedSecrets: PlatformVerifiedSecrets { base.verifiedSecrets }
    var processUsage: PlatformProcessUsage { base.processUsage }
    var modelPreview: PlatformModelPreview? { base.modelPreview }
    var codeSigning: PlatformCodeSigning { base.codeSigning }
}

extension ChatHistoryMediaModeTests {
    private enum Gesture: CaseIterable { case drag, double, triple }

    private func selectAndCopy(_ message: (Peer) throws -> Message, gesture: Gesture, redraws: Bool, file: StaticString = #filePath, line: UInt = #line) throws -> String {
        applyMacEnglishStrings()
        var copied = ""
        try cardContext { context, peer, interaction in
            let frame = CGRect(x: 0, y: 0, width: 460, height: 400)
            let window = PointerWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            context.playbackWindow = window
            defer { selectManager.removeAll(); context.playbackWindow = nil; window.close() }
            let model = try ChatLoomHistoryModel(frame: XCTUnwrap(window.contentView).bounds)
            let host = try XCTUnwrap(ChatLoomHistoryListHost(model: model, context: interaction.context, environment: LoomUIEnvironment { LoomUIContext(theme: .light, localize: { $0 }) }, bubbleShape: .direct))
            window.contentView?.addSubview(model.container)
            let item = try XCTUnwrap(ChatCompactTextItem(frame.size, entry: cardEntry(message(peer)), interaction: interaction, presentation: theme, channelCommentButton: false))
            _ = item.makeSize(frame.width)
            model.merge(with: ChatHistoryTransition(deleted: [], inserted: [(0, item)], updated: [], state: .down(false)))
            let view = try XCTUnwrap(host.list.loomView)
            view.updateNow()
            let selection = ChatSelectText(source: host)
            selection.initializeHandlers(for: window, chatInteraction: interaction)
            defer { selection.removeHandlers(for: window) }

            let key = try XCTUnwrap(host.list.drawnKey(for: item))
            let target = try XCTUnwrap(host.list.drawnTarget(for: item))
            let text = try XCTUnwrap(target.selectables.last)
            let rect = target.rootRect(text.frame)
            let start = view.convert(CGPoint(x: rect.minX + 4, y: rect.minY + 8), to: nil)
            let end = view.convert(CGPoint(x: rect.maxX - 4, y: rect.minY + 8), to: nil)
            func send(_ type: NSEvent.EventType, _ point: CGPoint, clicks: Int) throws {
                window.pointer = point
                window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)))
            }
            switch gesture {
            case .drag:
                try send(.leftMouseDown, start, clicks: 1)
                for step in 1 ... 4 {
                    try send(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * CGFloat(step) / 4, y: start.y), clicks: 1)
                }
                try send(.leftMouseUp, end, clicks: 1)
            case .double, .triple:
                for click in 1 ... (gesture == .double ? 2 : 3) {
                    try send(.leftMouseDown, start, clicks: click)
                    try send(.leftMouseUp, start, clicks: click)
                }
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            if redraws {
                item.redraw()
                view.updateNow()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            }
            let highlighted = host.list.drawnTarget(for: item)?.selectables.filter { $0.layout.hasSelectText }.map { $0.layout.selectedRange.range } ?? []
            XCTAssertTrue(window.focusTarget === selectManager.focus, "\(gesture)", file: file, line: line)
            let expected = selectManager.renderSelectedText(copying: true)?.text ?? ""
            let platform = Platform.current
            let isolated = PrivatePasteboardPlatform(platform)
            Platform.install(isolated)
            defer { Platform.install(platform) }
            window.copyFromFirstResponder(self)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            copied = isolated.pasteboard.string(forType: .string) ?? ""
            XCTAssertEqual(copied, expected, "\(gesture) \(redraws)", file: file, line: line)
        }
        return copied
    }

    func testSelectedChannelPostWithLinkIsWhatCopyReceives() throws {
        let text = "Read CONTRIBUTING.md.\n\n2. Pick a task"
        let link = (text as NSString).range(of: "CONTRIBUTING.md")
        for redraws in [false, true] {
            for gesture in Gesture.allCases {
                let copied = try selectAndCopy({
                    self.plainTextMessage(chat: $0, text: text).withUpdatedAttributes([TextEntitiesMessageAttribute(entities: [
                        MessageTextEntity(range: link.location ..< NSMaxRange(link), type: .TextUrl(url: "https://example.org/CONTRIBUTING.md"))])])
                }, gesture: gesture, redraws: redraws)
                XCTAssertFalse(copied.isEmpty, "\(gesture) \(redraws)")
            }
        }
    }

    func testRelaidRowDoesNotKeepAHighlightCopyCannotSee() throws {
        applyMacEnglishStrings()
        try cardContext { _, peer, interaction in
            let item = try XCTUnwrap(ChatCompactTextItem(CGSize(width: 460, height: 400), entry: cardEntry(plainTextMessage(chat: peer, text: "1. Read CONTRIBUTING.md and then pick a task from the list of tasks for contributors.\n2. Pick")),
                                                         interaction: interaction, presentation: theme, channelCommentButton: false))
            defer { selectManager.removeAll() }
            _ = item.makeSize(460)
            func body() throws -> ChatHostSelectableText { try XCTUnwrap(Mirror(reflecting: item).descendant("body") as? ChatHostSelectableText) }
            let range = NSRange(location: 3, length: 20)
            try body().selectedRange.range = range
            try selectManager.add(range: range, layout: body(), header: nil, stableId: item.stableId, index: 0)
            _ = item.makeSize(300)
            XCTAssertEqual(try body().selectedRange.range, range)
            selectManager.removeAll()
            XCTAssertFalse(try body().hasSelectText)
        }
    }

    func testCopyJoinsTheSelectedTextWithoutAPlan() throws {
        let (text, copy) = SelectManager.joined(["Read this", nil, "", "then that"], copies: [
            ChatTextCopy(text: "Read this", attributes: [.bold(0 ..< 4)]), nil, nil, ChatTextCopy(text: "then that", attributes: [.bold(5 ..< 9)])])
        XCTAssertEqual(text, "Read this\nthen that")
        XCTAssertEqual(copy?.text, text)
        XCTAssertEqual(copy?.attributes, [.bold(0 ..< 4), .bold(15 ..< 19)])
    }

    func testSelectedHistoryTextIsWhatCopyReceives() throws {
        let numbered = "1. Read CONTRIBUTING.md."
        for redraws in [false, true] {
            for gesture in Gesture.allCases {
                let plain = try selectAndCopy({ self.plainTextMessage(chat: $0, text: numbered) }, gesture: gesture, redraws: redraws)
                XCTAssertFalse(plain.isEmpty, "plain \(gesture) \(redraws)")
                let rich = try selectAndCopy({
                    self.plainTextMessage(chat: $0, text: "").withUpdatedAttributes([RichTextMessageAttribute(instantPage: InstantPage(
                        blocks: [.paragraph(.plain("Steps")), .list(items: [.text(.plain("Read CONTRIBUTING.md."), nil, nil)], ordered: true)],
                        media: [:], isComplete: true, rtl: false, url: "", views: nil), fullInstantPage: nil)])
                }, gesture: gesture, redraws: redraws)
                XCTAssertFalse(rich.isEmpty, "rich \(gesture) \(redraws)")
            }
        }
    }
}
