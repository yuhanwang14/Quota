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
        let firstSecond: Int
        let lastSecond: Int
        let rollover: Int
        let metrics: LocalModelMetrics
    }

    private var groups: [Group] = []
    private var previousClock: Int?
    private var rollover = 0
    private var initialLoad: Int?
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
                    let line = pending.isEmpty ? fragment : pending
                    if let sample = Self.parse(line, end: offset) {
                        observe(sample.second)
                        record(sample)
                        guard groups.count <= Self.dayLimit else { return false }
                    } else {
                        observeRuntimeClock(line)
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

    private mutating func observeRuntimeClock(_ line: Data) {
        guard line.count >= 16 else { return }
        let marker = line.dropFirst(8)
        let loading = marker.starts(with: " Loading ".utf8)
        guard loading || marker.starts(with: " Thermal ".utf8)
            || marker.starts(with: " Ready ".utf8) || marker.starts(with: " Stopping ".utf8)
            || marker.starts(with: " Weights ".utf8) else { return }
        let digits = Array(line.prefix(8))
        guard digits[2] == 58, digits[5] == 58 else { return }
        func pair(_ i: Int) -> Int? {
            guard (48...57).contains(digits[i]), (48...57).contains(digits[i + 1]) else { return nil }
            return Int(digits[i] - 48) * 10 + Int(digits[i + 1] - 48)
        }
        guard let hour = pair(0), hour < 24, let minute = pair(3), minute < 60,
              let second = pair(6), second < 60 else { return }
        let clock = hour * 3600 + minute * 60 + second
        if previousClock == nil, loading { initialLoad = clock }
        observe(clock)
    }

    private mutating func observe(_ second: Int) {
        if let previousClock, previousClock > second + Self.clockRollbackTolerance {
            rollover += 1
        }
        previousClock = second
    }

    private mutating func record(_ sample: Sample) {
        if first == nil { first = sample }
        last = sample
        if let previous = groups.last, previous.rollover == rollover {
            groups[groups.count - 1] = Group(
                firstSecond: previous.firstSecond, lastSecond: sample.second, rollover: rollover,
                metrics: previous.metrics.adding(sample.metrics)
            )
        } else {
            groups.append(Group(firstSecond: sample.second, lastSecond: sample.second, rollover: rollover, metrics: sample.metrics))
        }
    }

    func addDays(
        to days: inout [String: LocalModelMetrics],
        windows: inout [LocalModelWindow],
        since start: Date,
        through end: Date,
        calendar: Calendar
    ) {
        guard let first, let last else { return }
        func second(_ date: Date) -> Int {
            let clock = calendar.dateComponents([.hour, .minute, .second], from: date)
            return (clock.hour ?? 0) * 3600 + (clock.minute ?? 0) * 60 + (clock.second ?? 0)
        }
        let startDay = calendar.startOfDay(for: min(start, end))
        let lastDay = calendar.startOfDay(for: end)
        let span = calendar.dateComponents([.day], from: startDay, to: lastDay).day ?? 0
        let firstDay = max(groups.first?.rollover ?? 0, first.second < second(start) && span > 0 ? 1 : 0)
        let lastOffset = groups.last?.rollover ?? 0
        let trailing = max(rollover - lastOffset, last.second > second(end) && span > 0 ? 1 : 0)
        let earliestOffset = firstDay - (groups.first?.rollover ?? 0)
        let latestOffset = span - trailing - lastOffset
        func day(_ offset: Int) -> Date {
            calendar.date(byAdding: .day, value: offset, to: startDay) ?? startDay
        }
        for group in groups {
            if earliestOffset == latestOffset || (first == last && last.end == offset && abs(last.second - second(end)) <= 1) {
                let date = earliestOffset == latestOffset ? day(group.rollover + earliestOffset) : end
                let key = TimestampNormalizer.dayString(from: date, timeZone: calendar.timeZone)
                days[key] = (days[key] ?? LocalModelMetrics()).adding(group.metrics)
                continue
            }
            let valid = earliestOffset < latestOffset
            let lower = valid ? max(start, day(group.rollover + earliestOffset)) : min(start, end)
            let upper = valid ? min(end, day(group.rollover + latestOffset + 1).addingTimeInterval(-1)) : end
            let launch = initialLoad.map {
                valid && group.rollover == 0 && abs($0 - second(start)) <= 10
                    && group.firstSecond >= $0 && group.lastSecond - $0 <= 300
            } ?? false
            windows.append(LocalModelWindow(
                start: lower, end: max(lower, upper), metrics: group.metrics, startsWithLaunch: launch
            ))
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
