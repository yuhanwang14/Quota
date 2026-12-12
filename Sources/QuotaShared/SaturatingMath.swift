import Foundation

public enum SaturatingMath {
    public static func add(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        let (result, overflow) = lhs.addingReportingOverflow(rhs)
        if overflow {
            return (lhs >= 0 && rhs >= 0) ? Int64.max : Int64.min
        }
        return result
    }

    public static func add(_ a: Int64, _ b: Int64, _ c: Int64) -> Int64 {
        add(add(a, b), c)
    }

    public static func add(_ a: Int64, _ b: Int64, _ c: Int64, _ d: Int64) -> Int64 {
        add(add(a, b, c), d)
    }

    public static func addInt(_ lhs: Int, _ rhs: Int) -> Int {
        let (result, overflow) = lhs.addingReportingOverflow(rhs)
        if overflow {
            return (lhs >= 0 && rhs >= 0) ? Int.max : Int.min
        }
        return result
    }

    public static func sub(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        let (result, overflow) = lhs.subtractingReportingOverflow(rhs)
        if overflow {
            return (lhs >= 0 && rhs < 0) ? Int64.max : Int64.min
        }
        return result
    }

    public static func subInt(_ lhs: Int, _ rhs: Int) -> Int {
        let (result, overflow) = lhs.subtractingReportingOverflow(rhs)
        if overflow {
            return (lhs >= 0 && rhs < 0) ? Int.max : Int.min
        }
        return result
    }

    public static func clampedSub(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        let a = max(Int64(0), lhs)
        let b = max(Int64(0), rhs)
        return a > b ? (a - b) : 0
    }

    public static func clampedSubInt(_ lhs: Int, _ rhs: Int) -> Int {
        let a = max(0, lhs)
        let b = max(0, rhs)
        return a > b ? (a - b) : 0
    }

    public static func clampedInt64(from value: Double) -> Int64 {
        guard value.isFinite else {
            if value.isNaN { return 0 }
            return value > 0 ? Int64.max : Int64.min
        }
        if value >= Double(Int64.max) { return Int64.max }
        if value <= Double(Int64.min) { return Int64.min }
        return Int64(value)
    }

    public static func clampedInt(from value: Double) -> Int {
        guard value.isFinite else {
            if value.isNaN { return 0 }
            return value > 0 ? Int.max : Int.min
        }
        if value >= Double(Int.max) { return Int.max }
        if value <= Double(Int.min) { return Int.min }
        return Int(value)
    }

    public static func clampedInt(from value: Int64) -> Int {
        if value > Int64(Int.max) { return Int.max }
        if value < Int64(Int.min) { return Int.min }
        return Int(value)
    }
}
