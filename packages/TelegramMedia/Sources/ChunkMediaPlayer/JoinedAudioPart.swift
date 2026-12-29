import Foundation
import LottiePlayer
import MediaDecodeXPC

extension MediaDecodeJoinedAudio: IsolatedMediaReaderStream {}

func openJoinedAudio(path: String, headerSize: Int64, previous: String, ignoreEditList: Bool, completion: @escaping (Result<IsolatedMediaReaderStream, MediaDecodeError>) -> Void) {
    openIsolatedMedia(path: path, audio: true, ignoreEditList: ignoreEditList) { result in
        switch result {
        case let .failure(error): completion(.failure(error))
        case let .success(part):
            MediaDecodeJoinedAudio.open(part: part, joined: { opened in
                guard let first = IsolatedMediaFileInput(path: previous), let second = IsolatedMediaFileInput(path: path),
                      let input = MediaDecodeJoinedInput(first: first, firstSize: first.size, second: second, secondSize: second.size, skipping: headerSize) else {
                    return opened(.failure(.rejected))
                }
                MediaDecodeClient.shared.open(input: input, size: input.size, identity: "joined:\(first.identity):\(second.identity)", audio: true, ignoreEditList: ignoreEditList, completion: opened)
            }, completion: { completion($0.map { $0 as IsolatedMediaReaderStream }) })
        }
    }
}
