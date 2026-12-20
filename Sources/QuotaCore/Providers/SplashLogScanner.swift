import Darwin
import Foundation
import QuotaShared

struct SplashLogScanner {
    static let dayLimit = 8192
    private static let chunkSize = 64 * 1024
    private static let lineLimit = 1024
    private static let clockRollbackTolerance = 3600
    private static let done = Array(" Done · request ".utf8)
    private static let pattern: NSRegularExpression? = {
        let count = #"(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)"#
        let decimal = #"[0-9]+(?:\.[0-9]+)?"#
        return try? NSRegularExpression(pattern:
            #"\A([01][0-9]|2[0-3]):([0-5][0-9]):([0-5][0-9]) Done · request \#(count)"#
            + #" · input (\#(count)) · cached (\#(count))(?: · deduplicated (\#(count)))?"#
            + #" · output (\#(count))(?: · tools \#(count)·[A-Za-z0-9_-]{0,128})?"#
            + #"(?: · TTFT \#(decimal)s)?(?: · (\#(decimal)) tok/s)?(?: · \#(decimal) tok/cycle)?"#
            + #"(?: · strict thinking)?(?: · thinking open at length)?\r?\z"#
        )
    }()

    struct Sample: Codable, Equatable {
        let start: Int64
        let end: Int64
        let second: Int
        let metrics: LocalModelMetrics

        func matches(fd: Int32, through offset: Int64) -> Bool {
            guard start >= 0, start < end, end <= offset, end - start <= lineLimit + 1,
                  isLineStart(fd: fd, offset: start),
                  let bytes = readBytes(fd: fd, offset: start, count: Int(end - start)),
                  bytes.last == 10 else { return false }
            return parse(bytes.dropLast(), end: end) == self
        }
    }

    private struct Group {
        let lastSecond: Int
        let metrics: LocalModelMetrics
    }

    private var groups: [Group] = []
    private(set) var first: Sample?
    private(set) var last: Sample?
    private(set) var offset: Int64
    private(set) var skipping: Bool

    init(offset: Int64, skipping: Bool) {
        self.offset = offset
        self.skipping = skipping
    }

    private static func isLineStart(fd: Int32, offset: Int64) -> Bool {
        if offset == 0 { return true }
        var previous: UInt8 = 0
        return Darwin.pread(fd, &previous, 1, offset - 1) == 1 && previous == 10
    }

    func canResume(fd: Int32, priorSize: Int64) -> Bool {
        guard offset >= 0, offset <= priorSize else { return false }
        if skipping { return offset == priorSize && offset > Self.lineLimit }
        return priorSize - offset <= Self.lineLimit && Self.isLineStart(fd: fd, offset: offset)
    }

    mutating func scan(fd: Int32, size: Int64) -> Bool {
        var position = offset
        var pending = Data()
        while position < size {
            let count = min(Self.chunkSize, Int(size - position))
            guard !Task.isCancelled,
                  let bytes = Self.readBytes(fd: fd, offset: position, count: count) else { return false }
            var start = bytes.startIndex
            while let newline = bytes[start...].firstIndex(of: 10) {
                offset = position + Int64(newline + 1)
                if !skipping, pending.count + newline - start <= Self.lineLimit {
                    let fragment = bytes[start..<newline]
                    if !pending.isEmpty { pending.append(fragment) }
                    if let sample = Self.parse(pending.isEmpty ? fragment : pending, end: offset) {
                        record(sample)
                        guard groups.count <= Self.dayLimit else { return false }
                    }
                }
                if !pending.isEmpty { pending.removeAll(keepingCapacity: true) }
                skipping = false
                start = newline + 1
            }
            position += Int64(count)
            if skipping || pending.count + bytes.count - start > Self.lineLimit {
                skipping = true
                offset = position
            } else {
                pending.append(bytes[start...])
            }
        }
        return true
    }

    private mutating func record(_ sample: Sample) {
        if first == nil { first = sample }
        last = sample
        if let previous = groups.last, previous.lastSecond <= sample.second + Self.clockRollbackTolerance {
            groups[groups.count - 1] = Group(
                lastSecond: sample.second,
                metrics: previous.metrics.adding(sample.metrics)
            )
        } else {
            groups.append(Group(lastSecond: sample.second, metrics: sample.metrics))
        }
    }

    func addDays(
        to days: inout [String: LocalModelMetrics],
        unassigned: inout LocalModelMetrics,
        since start: Date,
        through end: Date,
        calendar: Calendar
    ) {
        guard let first, let last else { return }
        func second(_ date: Date) -> Int {
            let clock = calendar.dateComponents([.hour, .minute, .second], from: date)
            return (clock.hour ?? 0) * 3600 + (clock.minute ?? 0) * 60 + (clock.second ?? 0)
        }
        var earliest = calendar.startOfDay(for: min(start, end))
        var day = calendar.startOfDay(for: end)
        let endSecond = second(end)
        if day > earliest {
            if first.second < second(start) {
                earliest = calendar.date(byAdding: .day, value: 1, to: earliest) ?? earliest
            }
            if last.second > endSecond {
                day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
            }
        }
        let span = calendar.dateComponents([.day], from: earliest, to: day).day
        if span != groups.count - 1 {
            if first == last, last.end == offset, abs(last.second - endSecond) <= 1 {
                let key = TimestampNormalizer.dayString(from: end, timeZone: calendar.timeZone)
                days[key] = (days[key] ?? LocalModelMetrics()).adding(last.metrics)
            } else {
                for group in groups { unassigned = unassigned.adding(group.metrics) }
            }
            return
        }
        for group in groups.reversed() {
            let key = TimestampNormalizer.dayString(from: day, timeZone: calendar.timeZone)
            days[key] = (days[key] ?? LocalModelMetrics()).adding(group.metrics)
            if day > earliest {
                day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
            }
        }
    }

    private static func readBytes(fd: Int32, offset: Int64, count: Int) -> Data? {
        var bytes = Data(count: count)
        let length = bytes.withUnsafeMutableBytes { buffer in
            Darwin.pread(fd, buffer.baseAddress, count, offset)
        }
        return length == count ? bytes : nil
    }

    private static func parse(_ bytes: Data, end: Int64) -> Sample? {
        guard bytes.dropFirst(8).starts(with: done),
              let text = String(data: bytes, encoding: .utf8),
              let match = pattern?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        else { return nil }

        func field(_ index: Int) -> Substring? {
            guard let range = Range(match.range(at: index), in: text) else { return nil }
            return text[range]
        }

        func count(_ index: Int) -> Int64? {
            guard let digits = field(index) else { return nil }
            return Int64(digits.replacingOccurrences(of: ",", with: ""))
        }

        guard let hour = Int(field(1) ?? ""), let minute = Int(field(2) ?? ""), let second = Int(field(3) ?? ""),
              let input = count(4), let cached = count(5),
              let deduplicated = field(6) == nil ? 0 : count(6),
              let output = count(7) else { return nil }
        var duration: Int64 = 0
        if let speed = Double(field(8) ?? ""), speed.isFinite, speed > 0, output > 0 {
            duration = SaturatingMath.clampedInt64(from: (Double(output) * 1000 / speed).rounded())
        }
        let metrics = LocalModelMetrics(
            requests: 1, inputTokens: input, outputTokens: output,
            cacheReadTokens: min(input, SaturatingMath.add(cached, deduplicated)),
            timedOutputTokens: duration > 0 ? output : 0, timedDurationMs: duration
        )
        return Sample(start: end - Int64(bytes.count) - 1, end: end,
                      second: hour * 3600 + minute * 60 + second, metrics: metrics)
    }
}
