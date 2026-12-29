import Foundation

public final class MediaDecodeJoinedInput: MediaDecodeInputSource {
    private let first: MediaDecodeInputSource
    private let firstSize: Int64
    private let second: MediaDecodeInputSource
    private let secondStart: Int64
    public let size: Int64

    public init?(first: MediaDecodeInputSource, firstSize: Int64, second: MediaDecodeInputSource, secondSize: Int64, skipping header: Int64) {
        guard firstSize > 0, header >= 0, header < secondSize else { return nil }
        (self.first, self.firstSize, self.second, self.secondStart) = (first, firstSize, second, header)
        self.size = firstSize + secondSize - header
    }

    public func read(_ offset: Int64, count: Int32, reply: @escaping (Data?) -> Void) {
        guard offset >= 0, offset <= size, count > 0 else { return reply(nil) }
        if offset < firstSize {
            first.read(offset, count: Int32(min(Int64(count), firstSize - offset)), reply: reply)
        } else {
            second.read(offset - firstSize + secondStart, count: count, reply: reply)
        }
    }
}

// A decoder that starts at a part's first packet misses the sound that packet shares with the one before it, which is heard as a click
// at every join. This stream decodes the end of the previous part first and gives only the part's own sound.
public final class MediaDecodeJoinedAudio {
    public static let leadIn = 0.25
    private static let tolerance = 0.005

    private let stream: MediaDecodeStream
    private let lock = NSLock()
    private var held: MediaDecodeOutput?

    public var info: MediaDecodeInfo { stream.info }

    private init(stream: MediaDecodeStream, held: MediaDecodeOutput) { (self.stream, self.held) = (stream, held) }

    // The part's own stream says where its sound starts. Its first frame is used as it is when the joined one cannot take over.
    public static func open(part: MediaDecodeStream, joined: @escaping (@escaping (Result<MediaDecodeStream, MediaDecodeError>) -> Void) -> Void,
                            completion: @escaping (Result<MediaDecodeJoinedAudio, MediaDecodeError>) -> Void) {
        read(part) { result in
            guard case let .success(.audio(own)?) = result else {
                part.close()
                if case let .failure(error) = result { return completion(.failure(error)) }
                return completion(.failure(.missingTrack))
            }
            let start = own.presentationTimeSeconds
            func keepPart() { completion(.success(MediaDecodeJoinedAudio(stream: part, held: .audio(own)))) }
            guard start.isFinite, start > leadIn else { return keepPart() }
            joined { result in
                guard case let .success(stream) = result else { return keepPart() }
                func giveUp() { stream.close(); keepPart() }
                stream.seek(toSeconds: start - leadIn, preferredTimescale: 1_000_000) { success in
                    guard success else { return giveUp() }
                    func next(_ remaining: Int) {
                        guard remaining > 0 else { return giveUp() }
                        read(stream) { result in
                            guard case let .success(.audio(frame)?) = result else { return giveUp() }
                            let time = frame.presentationTimeSeconds
                            if time < start - tolerance { return next(remaining - 1) }
                            guard time < start + tolerance else { return giveUp() }
                            part.close()
                            completion(.success(MediaDecodeJoinedAudio(stream: stream, held: .audio(frame))))
                        }
                    }
                    next(256)
                }
            }
        }
    }

    private static func read(_ stream: MediaDecodeStream, attempts: Int = 40, completion: @escaping (Result<MediaDecodeOutput?, MediaDecodeError>) -> Void) {
        stream.read { result in
            guard case .failure(.busy) = result, attempts > 0 else { return completion(result) }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.01) { read(stream, attempts: attempts - 1, completion: completion) }
        }
    }

    private func takeHeld() -> MediaDecodeOutput? {
        lock.lock()
        defer { lock.unlock() }
        let output = held
        held = nil
        return output
    }

    public func read(completion: @escaping (Result<MediaDecodeOutput?, MediaDecodeError>) -> Void) {
        if let output = takeHeld() { completion(.success(output)) } else { stream.read(completion: completion) }
    }

    public func seek(toSeconds seconds: Double, preferredTimescale: Int32, completion: @escaping (Bool) -> Void) {
        _ = takeHeld()
        stream.seek(toSeconds: seconds, preferredTimescale: preferredTimescale, completion: completion)
    }

    public func setStateHandler(_ handler: @escaping (MediaDecodeStreamState) -> Void) { stream.setStateHandler(handler) }
    public func close() { stream.close() }
}
