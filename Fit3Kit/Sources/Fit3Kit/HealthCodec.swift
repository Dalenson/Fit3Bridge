// Health service (10) wire messages. Adapted from yuriyurin/Fit3-App (GPL-3.0-only).
import Foundation

public enum HealthCodec {
    public struct Sample: Equatable {
        public enum Kind: Int { case heartRate = 10, sleep = 16, stress = 19, oxygen = 112 }
        public let kind: Kind
        public let start: Date
        public let end: Date
        public let value: Int?
    }

    public struct StepInterval: Equatable {
        public let start: Date
        public let steps: Int
        public let calories: Double
        public let distanceMeters: Double
    }

    public struct Incoming {
        public let reply: [UInt8]?
        public let samples: [Sample]
        public let intervals: [StepInterval]
        public let status: String
    }

    public static let mobileCapabilityRequest: [UInt8] = [0x34]

    public static func checkStatusRequest(sequence: UInt16) -> [UInt8] {
        [0x01, 0x01, 0xe0, UInt8(sequence & 0xff), UInt8(sequence >> 8)]
    }

    /// Ask the watch for records. The timestamp is seconds since 1990-01-01.
    /// A zero cursor requests a complete exchange without inventing phone totals.
    public static func requestData(sequence: UInt16, now: Date) -> [UInt8] {
        let endSeconds = max(0, min(Double(UInt32.max), now.timeIntervalSince1970 - 631_152_000))
        return [3] + SAMessage.shortParam(0xe0, Int(sequence))
            + [5, 25, 1, 0, 2, 0, 0, 3, 4, 51]
            + SAMessage.intParam(4, 0) + SAMessage.intParam(5, 0)
            + [6] + SAMessage.le(UInt32(endSeconds)) + [7, 1]
    }

    public static func handle(_ message: [UInt8], now: Date = Date()) -> Incoming {
        guard let header = SAMessage.parseHeader(message) else {
            return Incoming(reply: nil, samples: [], intervals: [], status: "Invalid Health message")
        }
        let request = header.type == SAMessage.typeRequest
        switch header.id {
        case 32 where request:
            guard message.count >= 5, message[2] == 0xe0 else {
                return Incoming(reply: nil, samples: [], intervals: [], status: "Unknown wearable capability layout")
            }
            let sequence = UInt16(message[3]) | UInt16(message[4]) << 8
            return Incoming(reply: wearableCapabilityResponse(sequence: sequence), samples: [],
                            intervals: [], status: "Wearable Health capability accepted")
        case 34 where request:
            guard message.count == 8, message[0] == 0xa2, message[1] == 2,
                  message[2] == 0xe0, message[5] == 0xe1 else {
                return Incoming(reply: nil, samples: [], intervals: [], status: "Unknown GM capability layout")
            }
            let sequence = [message[3], message[4]]
            let version = [message[6], message[7]]
            let response: [UInt8] = [0xe2, 6, 0xd0, 2, 0xd1, 0]
                + SAMessage.intParam(0xd2, 7_006_011)
                + SAMessage.intParam(0xd3, 6_040_000)
                + [0xe0] + sequence + [0xe1] + version
            return Incoming(reply: response, samples: [], intervals: [], status: "Health capability accepted")
        case 1 where request:
            return Incoming(reply: [0x41], samples: [], intervals: [], status: "Health status request")
        case 2 where request:
            let samples = parseVitals(message, now: now)
            let intervals = parseStepIntervals(message, now: now)
            guard message.count >= 5, message[2] == 0xe0 else {
                return Incoming(reply: nil, samples: samples, intervals: intervals, status: "Health sync without sequence")
            }
            let reply: [UInt8] = [0x42, 2, 0xe0, message[3], message[4], 4, 2, 1, 1]
            return Incoming(reply: reply, samples: samples, intervals: intervals,
                            status: "Health sync: \(samples.count) vital and \(intervals.count) step records")
        case 3 where request:
            guard message.count >= 4, message[1] == 0xe0 else {
                return Incoming(reply: nil, samples: [], intervals: [], status: "Health data request without sequence")
            }
            return Incoming(reply: [0x43, 0xe0, message[2], message[3], 4, 2, 1, 1],
                            samples: [], intervals: [], status: "Health data request answered empty")
        default:
            return Incoming(reply: nil, samples: [], intervals: [], status: "Health message \(header.id)")
        }
    }

    public static func wearableCapabilityResponse(sequence: UInt16) -> [UInt8] {
        let strings: [(Int, String)] = [
            (0xc0, "com.samsung.android.app.shealth.RESPONSE_CAPABILITY"),
            (0xc1, "shealth"), (0xc2, "wearable"),
            (0xae, "{\"pedometer\":4}"),
            (0xaf, "{\"wearable_messaging\":true,\"compression\":true,\"wm_chunk_size\":10000,\"sync_duration\":30,\"blob_compression\":true}"),
            (0xb1, "{\"common_sync\":\"com.samsung.android.app.shealth.wearable.syncmanager\"}"),
            (0xb3, "{\"pedometer_sync\":{\"support_wearable_all_step\":true},\"goal_support\":{\"pedometer\":1,\"floor\":1,\"water\":0},\"daily_activity\":{\"support\":false},\"dashboard_config_sync\":{\"version\":1000,\"is_support\":true}}"),
            (0xac, "{\"os\":\"android\",\"os_version\":\"16\",\"country_iso\":\"\",\"one_ui_version\":-1}"),
            (0xc3, "{\"message_version\":5.18,\"message_support\":true,\"message_compression\":true,\"message_compression_format\":\"gzip\",\"message_size\":10000}"),
            (0xad, "{\"support\":false,\"target_list\":\"settings.band.manage_exercises\"}"),
        ]
        var parameters: [[UInt8]] = [
            SAMessage.shortParam(0xe0, Int(sequence)), [0xa1, 4, 0x51],
            SAMessage.intParam(0xa2, 7_006_011),
        ]
        for (id, value) in strings {
            let bytes = Array(value.utf8)
            precondition(bytes.count < 256)
            parameters.append([UInt8(id), UInt8(bytes.count)] + bytes)
        }
        return [0xe0, UInt8(parameters.count)] + parameters.flatMap { $0 }
    }

    public static func parseStepIntervals(_ message: [UInt8], now: Date = Date()) -> [StepInterval] {
        guard message.count >= 8, message[0] == 0x82, message[2] == 0xe0,
              message[5] == 7 else { return [] }
        var cursor = 6
        var result: [StepInterval] = []
        let ids = [5, 1, 2, 3, 16, 17, 18, 19, 20, 21, 22, 23]
        for _ in 0..<8192 {
            guard cursor < message.count else { return [] }
            let more = message[cursor]; cursor += 1
            guard more <= 1 else { return [] }
            var fields: [Int: UInt32] = [:]
            for id in ids {
                guard cursor < message.count, message[cursor] == UInt8(id) else { return [] }
                cursor += 1
                let width = id == 23 ? 1 : 4
                guard cursor + width <= message.count else { return [] }
                fields[id] = width == 1 ? UInt32(message[cursor]) : uint32(message, cursor)
                cursor += width
            }
            guard let time = fields[1], let count = fields[16], let walk = fields[21],
                  let run = fields[20], let calorieBits = fields[19], let distanceBits = fields[17],
                  count <= 100_000, walk <= count, run <= count, walk + run <= count else { return [] }
            let calories = Double(Float(bitPattern: calorieBits))
            let distance = Double(Float(bitPattern: distanceBits))
            let start = Date(timeIntervalSince1970: TimeInterval(time) + 631_152_000)
            guard calories.isFinite, (0...10_000).contains(calories),
                  distance.isFinite, (0...100_000).contains(distance),
                  start <= now.addingTimeInterval(300) else { return [] }
            if start >= now.addingTimeInterval(-48 * 3600) {
                result.append(StepInterval(start: start, steps: Int(count), calories: calories,
                                       distanceMeters: distance))
            }
            if more == 0 {
                // Three-parameter sync frames can carry a separate 27-byte suffix.
                // Only consume fully framed records. Never interpret the suffix as data.
                let remaining = message.count - cursor
                return remaining == 0 || (message[1] == 3 && remaining == 27) ? result : []
            }
        }
        return []
    }

    // Only accept complete, length-prefixed records with known field widths. A random byte
    // in a sync payload must never become a plausible health measurement.
    public static func parseVitals(_ message: [UInt8], now: Date = Date()) -> [Sample] {
        guard message.count >= 12, message[0] == 0x82, message[2] == 0xe0,
              let kind = Sample.Kind(rawValue: Int(message[5])) else { return [] }
        var cursor = 6
        var result: [Sample] = []
        for _ in 0..<8192 {
            guard cursor + 5 <= message.count else { return [] }
            let more = message[cursor]
            guard more <= 1, let length = uint32(message, cursor + 1), length > 0,
                  length <= 65_536 else { return [] }
            cursor += 5
            let end = cursor + Int(length)
            guard end <= message.count,
                  let sample = parseRecord(message, from: cursor, to: end, kind: kind, now: now) else { return [] }
            if sample.end >= now.addingTimeInterval(-48 * 3600) { result.append(sample) }
            cursor = end
            if more == 0 {
                // Three-parameter sync frames can carry a separate 27-byte suffix.
                // Only consume fully framed records. Never interpret the suffix as data.
                let remaining = message.count - cursor
                return remaining == 0 || (message[1] == 3 && remaining == 27) ? result : []
            }
        }
        return []
    }

    private static func parseRecord(_ bytes: [UInt8], from start: Int, to end: Int,
                                    kind: Sample.Kind, now: Date) -> Sample? {
        var fields: [Int: [UInt8]] = [:]
        var cursor = start
        while cursor < end {
            let id = Int(bytes[cursor]); cursor += 1
            guard let width = fieldWidth(kind, id) else { return nil }
            if width == -1 {
                guard let length = uint32(bytes, cursor), length <= 65_536,
                      cursor + 4 + Int(length) <= end else { return nil }
                cursor += 4 + Int(length)
            } else {
                guard cursor + width <= end else { return nil }
                fields[id] = Array(bytes[cursor..<(cursor + width)])
                cursor += width
            }
        }
        func time(_ id: Int) -> Date? {
            guard let raw = fields[id], let value = uint32(raw, 0) else { return nil }
            return Date(timeIntervalSince1970: TimeInterval(value) + 631_152_000)
        }
        guard let start = time(1), let end = time(2) ?? time(1),
              end >= start, end <= now.addingTimeInterval(300) else { return nil }
        let field: Int
        let range: ClosedRange<Int>
        switch kind {
        case .heartRate: field = 32; range = 25...250
        case .stress: field = 96; range = 0...100
        case .oxygen: field = 169; range = 50...100
        case .sleep: field = 83; range = 0...100
        }
        let value = fields[field].flatMap { $0.first }.map(Int.init)
        if kind != .sleep && (value == nil || !range.contains(value!)) { return nil }
        return Sample(kind: kind, start: start, end: end, value: value)
    }

    private static func fieldWidth(_ kind: Sample.Kind, _ id: Int) -> Int? {
        if [1, 2, 3, 5, 151, 153].contains(id) { return 4 }
        switch kind {
        case .heartRate:
            if [32, 33, 34, 35].contains(id) { return 1 }
            if id == 36 { return -1 }
            if id == 37 { return 2 }
        case .stress:
            if [96, 102, 103].contains(id) { return 1 }
            if id == 97 { return 4 }
            if id == 98 { return -1 }
        case .oxygen:
            if id == 117 { return 16 }
            if [169, 170, 171, 172].contains(id) { return 1 }
            if id == 173 { return 2 }
            if id == 174 { return 4 }
            if id == 175 { return -1 }
        case .sleep:
            if (28...37).contains(id) { return 2 }
            if [40, 80].contains(id) { return 4 }
            if [81, 83, 86].contains(id) { return 1 }
            if [82, 117].contains(id) { return 16 }
        }
        return nil
    }

    private static func uint32(_ bytes: [UInt8], _ offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= bytes.count else { return nil }
        return (0..<4).reduce(UInt32(0)) { $0 | (UInt32(bytes[offset + $1]) << ($1 * 8)) }
    }
}
