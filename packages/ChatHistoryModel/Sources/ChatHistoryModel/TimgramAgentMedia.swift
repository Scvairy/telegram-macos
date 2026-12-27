import ChatModeTypes
import Foundation
import PlatformServices
import Postbox
import SwiftSignalKit
import TelegramCore

public func timgramAgentMedia(_ files: [(path: String, kind: String)], account: Account) -> Signal<[Media], NoError> {
    return combineLatest(files.map { path, kind -> Signal<Media, NoError> in
        if kind == "voice" { return .single(voice(path)) }
        let container: MediaSenderContainer
        if kind == "video_note", let video = Platform.current.mediaFiles?.video(path: path) {
            container = VideoMessageSenderContainer(path: path, duration: Int(video.duration.rounded()), size: video.size, id: nil, isOneTime: false)
        } else {
            container = MediaSenderContainer(path: path, isFile: kind == "document" || kind == "audio")
        }
        return Sender.generateMedia(for: container, account: account, isSecretRelated: false, isCollage: kind == "video") |> map { $0.0 }
    }) |> take(1)
}

private func voice(_ path: String) -> Media {
    let id = Int64.random(in: 1 ... Int64.max)
    let resource = LocalFileReferenceMediaResource(localFilePath: path, randomId: id)
    let duration = Int(Platform.current.mediaFiles?.audio(path: path).duration ?? 0)
    return TelegramMediaFile(fileId: MediaId(namespace: Namespaces.Media.LocalFile, id: id), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [],
                             immediateThumbnailData: nil, mimeType: "audio/ogg", size: nil, attributes: [.Audio(isVoice: true, duration: duration, title: nil, performer: nil, waveform: nil)],
                             alternativeRepresentations: [])
}
