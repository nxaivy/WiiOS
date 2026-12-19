import Foundation

/// Random-access view of a raw WUD or sector-compressed WUX disc image.
/// The WUX mapping follows Cemu's WUD/WUX reader format.
struct WiiUDiscImage {
    enum DiscError: LocalizedError {
        case cannotOpen
        case invalidHeader
        case invalidSectorSize
        case truncatedIndex
        case invalidSectorIndex
        case notWiiUDisc

        var errorDescription: String? {
            switch self {
            case .cannotOpen: return "The disc image couldn't be opened."
            case .invalidHeader: return "This file has an invalid WUX header."
            case .invalidSectorSize: return "The WUX sector size is invalid."
            case .truncatedIndex: return "The WUX sector index is incomplete."
            case .invalidSectorIndex: return "The WUX sector map points outside the image."
            case .notWiiUDisc: return "The image doesn't contain a valid Wii U disc header."
            }
        }
    }

    private let handle: FileHandle
    private let isWUX: Bool
    private let sectorSize: UInt64
    private let uncompressedSize: UInt64
    private let sectorArrayOffset: UInt64
    private let sectorMap: [UInt32]

    init(url: URL) throws {
        guard let file = try? FileHandle(forReadingFrom: url) else {
            throw DiscError.cannotOpen
        }
        handle = file

        let fileSize = (try file.seekToEnd())
        try file.seek(toOffset: 0)
        let header = try Self.readExactly(file, count: 24)
        let bytes = [UInt8](header)

        let magic = Array(bytes[0..<4])
        let magic1 = Self.u32LE(bytes, 4)
        if magic == Array("WUX0".utf8) && magic1 == 0x1099D02E {
            isWUX = true
            let sector = UInt64(Self.u32LE(bytes, 8))
            let unpacked = Self.u64LE(bytes, 12)
            guard sector >= 0x100, sector < 0x10000000, unpacked > 0 else {
                try? file.close()
                throw DiscError.invalidSectorSize
            }
            sectorSize = sector
            uncompressedSize = unpacked

            let count64 = (unpacked + sector - 1) / sector
            guard count64 <= UInt64(Int.max / MemoryLayout<UInt32>.size) else {
                try? file.close()
                throw DiscError.invalidHeader
            }
            let count = Int(count64)
            let indexBytes = UInt64(count) * 4
            let indexStart: UInt64 = 24
            let sectorStartUnaligned = indexStart + indexBytes
            let sectorStart = ((sectorStartUnaligned + sector - 1) / sector) * sector
            guard sectorStart <= fileSize, indexBytes <= fileSize - indexStart else {
                try? file.close()
                throw DiscError.truncatedIndex
            }
            try file.seek(toOffset: indexStart)
            let rawIndex = try Self.readExactly(file, count: Int(indexBytes))
            let indexBytesArray = [UInt8](rawIndex)
            var map = [UInt32]()
            map.reserveCapacity(count)
            for i in 0..<count {
                map.append(Self.u32LE(indexBytesArray, i * 4))
            }
            for index in map where UInt64(index) > (fileSize - sectorStart) / sector {
                try? file.close()
                throw DiscError.invalidSectorIndex
            }
            sectorArrayOffset = sectorStart
            sectorMap = map
        } else {
            isWUX = false
            sectorSize = 0
            uncompressedSize = fileSize
            sectorArrayOffset = 0
            sectorMap = []
        }

        guard uncompressedSize >= 0x10004,
              let discHeader = try? read(offset: 0x10000, count: 4),
              Self.u32BE([UInt8](discHeader), 0) == 0xCC549EB9 else {
            try? file.close()
            throw DiscError.notWiiUDisc
        }
    }

    func read(offset: UInt64, count: Int) throws -> Data {
        guard count >= 0, offset <= uncompressedSize,
              UInt64(count) <= uncompressedSize - offset else {
            return Data()
        }
        if !isWUX {
            try handle.seek(toOffset: offset)
            return try Self.readExactly(handle, count: count)
        }

        var remaining = count
        var cursor = offset
        var output = Data()
        output.reserveCapacity(count)

        while remaining > 0 {
            let sectorIndex = Int(cursor / sectorSize)
            let sectorOffset = cursor % sectorSize
            let amount = min(remaining, Int(sectorSize - sectorOffset))
            guard sectorIndex < sectorMap.count else {
                throw DiscError.invalidSectorIndex
            }
            let physicalIndex = UInt64(sectorMap[sectorIndex])
            let physicalOffset = sectorArrayOffset + physicalIndex * sectorSize + sectorOffset
            try handle.seek(toOffset: physicalOffset)
            output.append(try Self.readExactly(handle, count: amount))
            cursor += UInt64(amount)
            remaining -= amount
        }
        return output
    }

    var isCompressed: Bool { isWUX }
    var imageSize: UInt64 { uncompressedSize }

    private static func readExactly(_ handle: FileHandle, count: Int) throws -> Data {
        guard count >= 0 else { return Data() }
        let data = try handle.read(upToCount: count) ?? Data()
        guard data.count == count else { throw DiscError.truncatedIndex }
        return data
    }

    private static func u32LE(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset]) |
        (UInt32(bytes[offset + 1]) << 8) |
        (UInt32(bytes[offset + 2]) << 16) |
        (UInt32(bytes[offset + 3]) << 24)
    }

    private static func u32BE(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24) |
        (UInt32(bytes[offset + 1]) << 16) |
        (UInt32(bytes[offset + 2]) << 8) |
        UInt32(bytes[offset + 3])
    }

    private static func u64LE(_ bytes: [UInt8], _ offset: Int) -> UInt64 {
        UInt64(u32LE(bytes, offset)) |
        (UInt64(u32LE(bytes, offset + 4)) << 32)
    }
}
