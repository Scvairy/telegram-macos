import XCTest
@testable import MediaDecodeServer
@testable import MediaDecodeXPC
@testable import PlatformServices

// Two neighbouring one-second parts of a steady HE-AAC tone, each with the same 728-byte header.
final class MediaDecodeJoinedAudioTests: XCTestCase {
    private static let headerSize: Int64 = 728

    private func part(_ index: Int) throws -> MediaInput {
        MediaInput(try Data(contentsOf: fixtureURL("packages/MediaDecodeXPC/Tests/MediaDecodeSessionTests/media/tone-\(index).mp4")))
    }

    private func client() -> MediaDecodeClient {
        let core = MediaDecodeHelperCore()
        let service = HeadlessIsolatedHelpers.service(.mediaDecode, messageWork: core.answer)
        return MediaDecodeClient { service }
    }

    private func quietest(_ frame: MediaDecodeAudioFrame) -> Double {
        let samples = frame.data.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        return stride(from: 0, to: samples.count - 440, by: 440).map { start in
            (samples[start ..< start + 440].reduce(0) { $0 + Double($1) * Double($1) } / 440).squareRoot()
        }.min() ?? 0
    }

    private func frames(_ read: () throws -> MediaDecodeAudioFrame?) rethrows -> [MediaDecodeAudioFrame] {
        var result: [MediaDecodeAudioFrame] = []
        while let frame = try read() { result.append(frame) }
        return result
    }

    private func openPart(_ client: MediaDecodeClient, _ index: Int) throws -> MediaDecodeStream {
        let input = try part(index)
        return try openStream(client, input, size: Int64(input.data.count), identity: "tone-\(index)", audio: true, ignoreEditList: true)
    }

    private func openJoined(_ client: MediaDecodeClient, first: MediaInput) throws -> MediaDecodeJoinedAudio {
        let second = try part(2)
        let input = try XCTUnwrap(MediaDecodeJoinedInput(first: first, firstSize: Int64(first.data.count), second: second, secondSize: Int64(second.data.count), skipping: Self.headerSize))
        let own = try openPart(client, 2)
        return try awaitValue { (completion: @escaping (Result<MediaDecodeJoinedAudio, MediaDecodeError>) -> Void) in
            MediaDecodeJoinedAudio.open(part: own, joined: { opened in
                client.open(input: input, size: input.size, identity: "joined", audio: true, ignoreEditList: true, completion: opened)
            }, completion: completion)
        }.get()
    }

    private func read(_ stream: MediaDecodeJoinedAudio) throws -> MediaDecodeAudioFrame? {
        if case let .audio(frame)? = try awaitValue({ stream.read(completion: $0) }).get() { return frame } else { return nil }
    }

    func testTheSoundOfAPartRunsOnFromThePartBeforeIt() throws {
        let client = client()
        let before = try openPart(client, 1), alone = try openPart(client, 2)
        let earlier = try frames { try readAudio(before) }, own = try frames { try readAudio(alone) }
        before.close(); alone.close()
        let stream = try openJoined(client, first: part(1))
        defer { stream.close() }
        let joined = try frames { try read(stream) }
        let level = quietest(own[5])
        XCTAssertGreaterThan(level, 1000)
        XCTAssertLessThan(quietest(own[0]), level * 0.2, "a part decoded alone starts with a hole")
        for frame in joined { XCTAssertGreaterThan(quietest(frame), level * 0.8) }
        XCTAssertEqual(joined.map(\.pts.seconds), own.map(\.pts.seconds))
        XCTAssertEqual(try XCTUnwrap(joined.first).pts.seconds, try XCTUnwrap(earlier.last).endTimeSeconds, accuracy: 0.0001)
    }

    func testAPartPlaysAloneWhenThePartBeforeItCannotBeRead() throws {
        let client = client()
        let alone = try openPart(client, 2), own = try frames { try readAudio(alone) }
        alone.close()
        let stream = try openJoined(client, first: MediaInput(Data(count: 512)))
        defer { stream.close() }
        XCTAssertEqual(try frames { try read(stream) }.map(\.pts.seconds), own.map(\.pts.seconds))
    }

    func testTheJoinedInputSkipsTheSecondHeader() throws {
        let input = try XCTUnwrap(MediaDecodeJoinedInput(first: MediaInput(Data([1, 2, 3])), firstSize: 3, second: MediaInput(Data([9, 9, 4, 5])), secondSize: 4, skipping: 2))
        XCTAssertEqual(input.size, 5)
        XCTAssertEqual(try awaitValue { input.read(0, count: 5, reply: $0) }, Data([1, 2, 3]))
        XCTAssertEqual(try awaitValue { input.read(3, count: 5, reply: $0) }, Data([4, 5]))
        XCTAssertNil(MediaDecodeJoinedInput(first: MediaInput(), firstSize: 1, second: MediaInput(), secondSize: 1, skipping: 1))
    }
}
