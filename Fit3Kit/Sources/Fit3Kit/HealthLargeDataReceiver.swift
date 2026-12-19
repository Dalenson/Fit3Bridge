// Chunk envelope for Health service 10. Adapted from Fit3-App (GPL-3.0-only).
import Foundation

public final class HealthLargeDataReceiver {
    public struct Result {
        public let payload: [UInt8]?
        public let reply: [UInt8]?
    }

    private var bytes: [UInt8] = []
    private var nextChunk: UInt32 = 0

    public init() {}

    public func reset() {
        bytes.removeAll(keepingCapacity: true)
        nextChunk = 0
    }

    /// nil means an ordinary Health message. A non-nil result consumes the chunk.
    public func accept(_ message: [UInt8]) -> Result? {
        guard let first = message.first, first & 0x3f == 63 else { return nil }
        guard message.count >= 6 else {
            reset()
            return Result(payload: nil, reply: acknowledgement(0, accepted: false))
        }
        let flag = message[1] & 3
        let number = (0..<4).reduce(UInt32(0)) {
            $0 | (UInt32(message[2 + $1]) << ($1 * 8))
        }
        if flag == 0 && number == 0 { reset() }
        guard flag <= 2, (flag == 0) == (number == 0), number == nextChunk,
              nextChunk < 256, bytes.count + message.count - 6 <= 1_048_576 else {
            reset()
            return Result(payload: nil, reply: acknowledgement(number, accepted: false))
        }
        bytes.append(contentsOf: message.dropFirst(6))
        nextChunk += 1
        guard flag == 2 else { return Result(payload: nil, reply: nil) }
        let payload = bytes
        let reply = acknowledgement(nextChunk, accepted: true)
        reset()
        return Result(payload: payload, reply: reply)
    }

    private func acknowledgement(_ count: UInt32, accepted: Bool) -> [UInt8] {
        [62, accepted ? 9 : 8] + SAMessage.le(count)
    }
}
