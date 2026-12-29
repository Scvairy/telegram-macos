import TelegramCore

public final class ChunkMediaPlayerPart {
    public enum Id: Hashable {
        case tempFile(path: String)
    }

    public final class TempFile {
        public let file: EngineTempBoxFile
        public let ignoreAudioEditList: Bool

        // TIMGRAM: the part before this one in the same stream, and the bytes of the header each part repeats.
        public let previousPath: String?
        public let headerSize: Int64

        public init(file: EngineTempBoxFile, ignoreAudioEditList: Bool = false, previousPath: String? = nil, headerSize: Int64 = 0) {
            (self.file, self.ignoreAudioEditList, self.previousPath, self.headerSize) = (file, ignoreAudioEditList, previousPath, headerSize)
        }
    }

    public let startTime: Double
    public let endTime: Double
    public let content: TempFile
    public let clippedStartTime: Double?
    public let codecName: String?
    public let offsetTime: Double
    public var id: Id { .tempFile(path: content.file.path) }

    public init(startTime: Double, clippedStartTime: Double? = nil, endTime: Double, content: TempFile, codecName: String?, offsetTime: Double) {
        (self.startTime, self.clippedStartTime, self.endTime) = (startTime, clippedStartTime, endTime)
        (self.content, self.codecName, self.offsetTime) = (content, codecName, offsetTime)
    }
}

public final class ChunkMediaPlayerPartsState {
    public enum Content {
        case parts([ChunkMediaPlayerPart])
    }

    public let duration: Double?
    public let content: Content
    public let startNotBefore: Double?
    public let minimumPlayableDuration: Double

    public init(duration: Double?, content: Content, startNotBefore: Double? = nil, minimumPlayableDuration: Double = 1) {
        (self.duration, self.content, self.startNotBefore, self.minimumPlayableDuration) = (duration, content, startNotBefore, minimumPlayableDuration)
    }
}
