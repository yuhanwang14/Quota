import Foundation

public enum ProtobufWireError: Error, Equatable, Sendable {
    case truncated
    case invalidVarint
    case invalidFieldNumber
    case unsupportedWireType(UInt8)
    case lengthOutOfBounds
    case maxDepthExceeded
}

public enum ProtobufWireValue {
    case varint(UInt64)
    case fixed64(UInt64)
    case lengthDelimited(UnsafeRawBufferPointer)
    case fixed32(UInt32)

    public var varintValue: UInt64? {
        guard case .varint(let value) = self else { return nil }
        return value
    }

    public var stringValue: String? {
        guard case .lengthDelimited(let bytes) = self else { return nil }
        guard !bytes.isEmpty else { return "" }
        return String(decoding: bytes, as: UTF8.self)
    }

    public var dataValue: Data? {
        guard case .lengthDelimited(let bytes) = self else { return nil }
        guard let base = bytes.baseAddress, !bytes.isEmpty else { return Data() }
        return Data(bytes: base, count: bytes.count)
    }
}

public enum ProtobufWireDecoder {
    public static let maxNestingDepth = 8
    public static let maxFieldNumber: UInt64 = (1 << 29) - 1

    public static func decodeFields(
        _ data: Data,
        depth: Int = 0,
        body: (_ fieldNumber: Int, _ value: ProtobufWireValue) throws -> Void
    ) throws {
        try data.withUnsafeBytes { rawBuffer in
            try decodeFields(rawBuffer, depth: depth, body: body)
        }
    }

    public static func decodeSubmessage(
        _ value: ProtobufWireValue,
        currentDepth: Int,
        body: (_ fieldNumber: Int, _ value: ProtobufWireValue) throws -> Void
    ) throws {
        guard case .lengthDelimited(let slice) = value else { return }
        try decodeFields(slice, depth: currentDepth + 1, body: body)
    }

    public static func decodeFields(
        _ buffer: UnsafeRawBufferPointer,
        depth: Int = 0,
        body: (_ fieldNumber: Int, _ value: ProtobufWireValue) throws -> Void
    ) throws {
        guard depth <= maxNestingDepth else {
            throw ProtobufWireError.maxDepthExceeded
        }
        var offset = 0
        let count = buffer.count

        while offset < count {
            let tag = try readVarint(buffer, offset: &offset)
            let fieldNumberU64 = tag >> 3
            guard fieldNumberU64 >= 1, fieldNumberU64 <= maxFieldNumber else {
                throw ProtobufWireError.invalidFieldNumber
            }
            let fieldNumber = Int(fieldNumberU64)
            let wireType = UInt8(tag & 0x07)

            switch wireType {
            case 0:
                let val = try readVarint(buffer, offset: &offset)
                try body(fieldNumber, .varint(val))

            case 1:
                guard count - offset >= 8 else {
                    throw ProtobufWireError.truncated
                }
                var raw: UInt64 = 0
                for idx in 0..<8 {
                    raw |= UInt64(buffer[offset + idx]) << (idx * 8)
                }
                offset += 8
                try body(fieldNumber, .fixed64(raw))

            case 2:
                let lengthU64 = try readVarint(buffer, offset: &offset)
                let remaining = count - offset
                guard lengthU64 <= UInt64(remaining) else {
                    throw ProtobufWireError.lengthOutOfBounds
                }
                let length = Int(lengthU64)
                let slice: UnsafeRawBufferPointer
                if length == 0 {
                    slice = UnsafeRawBufferPointer(start: nil, count: 0)
                } else {
                    slice = UnsafeRawBufferPointer(rebasing: buffer[offset..<(offset + length)])
                }
                offset += length
                try body(fieldNumber, .lengthDelimited(slice))

            case 5:
                guard count - offset >= 4 else {
                    throw ProtobufWireError.truncated
                }
                var raw: UInt32 = 0
                for idx in 0..<4 {
                    raw |= UInt32(buffer[offset + idx]) << (idx * 8)
                }
                offset += 4
                try body(fieldNumber, .fixed32(raw))

            default:
                throw ProtobufWireError.unsupportedWireType(wireType)
            }
        }
    }

    private static func readVarint(_ buffer: UnsafeRawBufferPointer, offset: inout Int) throws -> UInt64 {
        let count = buffer.count
        var result: UInt64 = 0
        var shift = 0

        for byteIndex in 0..<10 {
            guard offset < count else {
                throw ProtobufWireError.truncated
            }
            let byte = buffer[offset]
            offset += 1

            if byteIndex == 9 && byte > 0x01 {
                throw ProtobufWireError.invalidVarint
            }
            result |= UInt64(byte & 0x7F) << shift
            if (byte & 0x80) == 0 {
                return result
            }
            shift += 7
        }
        throw ProtobufWireError.invalidVarint
    }
}
