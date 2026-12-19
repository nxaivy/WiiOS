import Foundation
import CommonCrypto

struct WiiUDiscAssets {
    let metaXML: Data
    let iconTGA: Data?
    let bannerTGA: Data?
    let titleID: String?
}

struct WiiUDiscImage {
    enum DiscError: LocalizedError {
        case cannotOpen
        case truncatedImage
        case invalidWUXHeader
        case invalidSectorMap
        case notWiiUDisc
        case keysFileMissing
        case noMatchingDiscKey
        case invalidPartitionTable
        case missingDiscPartitions
        case invalidPartitionHeader
        case invalidFST
        case missingTicket
        case invalidTicket
        case personalizedTicket
        case missingGameMetadata
        case invalidAES

        var errorDescription: String? {
            switch self {
            case .cannotOpen: return "The selected disc image couldn't be opened."
            case .truncatedImage: return "The disc image is incomplete or truncated."
            case .invalidWUXHeader: return "The WUX header is invalid."
            case .invalidSectorMap: return "The WUX sector map is invalid."
            case .notWiiUDisc: return "The selected image doesn't contain a valid Wii U disc header."
            case .keysFileMissing: return "Import your own keys.txt in System before importing an encrypted Wii U disc."
            case .noMatchingDiscKey: return "None of the keys in keys.txt can decrypt this disc. Check that keys.txt contains the correct Wii U disc keys."
            case .invalidPartitionTable: return "The Wii U partition table couldn't be decrypted or is invalid."
            case .missingDiscPartitions: return "The disc image is missing its system or game partition."
            case .invalidPartitionHeader: return "A Wii U partition header is invalid."
            case .invalidFST: return "The game's file system table couldn't be read."
            case .missingTicket: return "The game partition ticket is missing."
            case .invalidTicket: return "The game partition ticket is invalid."
            case .personalizedTicket: return "This disc contains a device-personalized ticket that this reader can't decrypt."
            case .missingGameMetadata: return "The game partition doesn't contain meta/meta.xml."
            case .invalidAES: return "AES decryption failed while reading the Wii U disc."
            }
        }
    }

    fileprivate static let discSectorSize: UInt64 = 0x8000
    fileprivate static let wuxHeaderSize: UInt64 = 24
    fileprivate static let hashedBlockSize = 0x10000
    fileprivate static let hashedHeaderSize = 0x400
    fileprivate static let hashedPayloadSize = 0xFC00

    private let handle: FileHandle
    private let fileSize: UInt64
    private let isWUX: Bool
    private let sectorSize: UInt64
    private let uncompressedSize: UInt64
    private let sectorArrayOffset: UInt64
    private let sectorMap: [UInt32]

    init(url: URL) throws {
        guard let file = try? FileHandle(forReadingFrom: url) else {
            throw DiscError.cannotOpen
        }

        do {
            let length = try file.seekToEnd()
            guard length >= 0x10004 else { throw DiscError.truncatedImage }
            try file.seek(toOffset: 0)
            let header = try Self.readExactly(file, count: Int(min(length, Self.wuxHeaderSize)))
            let bytes = [UInt8](header)

            let hasWUXMagic = bytes.count >= 24 &&
                Array(bytes[0..<4]) == Array("WUX0".utf8) &&
                Self.u32LE(bytes, 4) == 0x1099D02E

            if hasWUXMagic {
                let sector = UInt64(Self.u32LE(bytes, 8))
                let unpacked = Self.u64LE(bytes, 12)
                guard sector >= 0x100, sector < 0x10000000, unpacked >= 0x10004 else {
                    throw DiscError.invalidWUXHeader
                }

                let entryCount64 = (unpacked + sector - 1) / sector
                guard entryCount64 > 0, entryCount64 <= UInt64(Int.max / 4) else {
                    throw DiscError.invalidWUXHeader
                }

                let entryCount = Int(entryCount64)
                let indexBytes = entryCount.multipliedReportingOverflow(by: 4)
                guard !indexBytes.overflow else { throw DiscError.invalidWUXHeader }
                let indexStart = Self.wuxHeaderSize
                let indexEnd = indexStart + UInt64(indexBytes.partialValue)
                guard indexEnd >= indexStart, indexEnd <= length else {
                    throw DiscError.truncatedImage
                }

                let sectorArrayStart = ((indexEnd + sector - 1) / sector) * sector
                guard sectorArrayStart >= indexEnd, sectorArrayStart <= length else {
                    throw DiscError.invalidSectorMap
                }

                try file.seek(toOffset: indexStart)
                let rawMap = try Self.readExactly(file, count: indexBytes.partialValue)
                let mapBytes = [UInt8](rawMap)
                let availableSectors = (length - sectorArrayStart) / sector
                var map = [UInt32]()
                map.reserveCapacity(entryCount)

                for index in 0..<entryCount {
                    let physicalSector = Self.u32LE(mapBytes, index * 4)
                    guard UInt64(physicalSector) < availableSectors else {
                        throw DiscError.invalidSectorMap
                    }
                    map.append(physicalSector)
                }

                isWUX = true
                sectorSize = sector
                uncompressedSize = unpacked
                sectorArrayOffset = sectorArrayStart
                sectorMap = map
            } else {
                isWUX = false
                sectorSize = 0
                uncompressedSize = length
                sectorArrayOffset = 0
                sectorMap = []
            }

            handle = file
            fileSize = length

            let headerB = try read(offset: 0x10000, count: 4)
            guard Self.u32BE([UInt8](headerB), 0) == 0xCC549EB9 else {
                throw DiscError.notWiiUDisc
            }
        } catch {
            try? file.close()
            throw error
        }
    }

    var isCompressedWUX: Bool { isWUX }
    var imageSize: UInt64 { uncompressedSize }

    func extractGameAssets(keysURL: URL) throws -> WiiUDiscAssets {
        let discTitleKey = try findDiscTitleKey(keysURL: keysURL)

        let encryptedPartitionTable = try read(offset: 0x18000, count: Int(Self.discSectorSize))
        let partitionTable = try Self.aesDecryptCBC(
            encryptedPartitionTable,
            key: discTitleKey,
            iv: Data(repeating: 0, count: 16)
        )

        guard Self.u32BE([UInt8](partitionTable), 0) == 0xCCA6E67B,
              Self.u32BE([UInt8](partitionTable), 4) == UInt32(Self.discSectorSize) else {
            throw DiscError.invalidPartitionTable
        }

        let partitionCount = Int(Self.u32BE([UInt8](partitionTable), 0x1C))
        guard partitionCount > 0, partitionCount <= 30 else {
            throw DiscError.invalidPartitionTable
        }

        var systemPartitionIndex: Int?
        var gamePartitionIndex: Int?
        var partitionAddresses: [UInt32] = []
        partitionAddresses.reserveCapacity(partitionCount)

        for index in 0..<partitionCount {
            let entryOffset = 0x800 + index * 0x80
            guard entryOffset + 0x24 <= partitionTable.count else {
                throw DiscError.invalidPartitionTable
            }
            let entry = partitionTable.subdata(in: entryOffset..<(entryOffset + 0x80))
            guard entry[31] == 1 else { throw DiscError.invalidPartitionTable }
            let partitionAddress = Self.u32BE([UInt8](entry), 0x20)
            partitionAddresses.append(partitionAddress)

            let nameBytes = entry.prefix(31).prefix { $0 != 0 }
            let name = String(bytes: nameBytes, encoding: .ascii) ?? ""
            if name.hasPrefix("SI") {
                guard systemPartitionIndex == nil else { throw DiscError.invalidPartitionTable }
                systemPartitionIndex = index
            } else if name.hasPrefix("GM"), gamePartitionIndex == nil {
                gamePartitionIndex = index
            }
        }

        guard let siIndex = systemPartitionIndex, let gmIndex = gamePartitionIndex else {
            throw DiscError.missingDiscPartitions
        }

        let siHeader = try partitionHeader(at: UInt64(partitionAddresses[siIndex]) * Self.discSectorSize)
        let siVolume = try FSTVolume(
            disc: self,
            partitionBase: UInt64(partitionAddresses[siIndex]) * Self.discSectorSize,
            header: siHeader,
            titleKey: discTitleKey
        )

        let ticketPath = String(format: "%02x/title.tik", gmIndex)
        guard let ticket = try siVolume.extractFile(ticketPath, maximumSize: 1024 * 1024) else {
            throw DiscError.missingTicket
        }
        let gameTitleKey = try Self.titleKey(from: ticket)

        let gmHeader = try partitionHeader(at: UInt64(partitionAddresses[gmIndex]) * Self.discSectorSize)
        let gmVolume = try FSTVolume(
            disc: self,
            partitionBase: UInt64(partitionAddresses[gmIndex]) * Self.discSectorSize,
            header: gmHeader,
            titleKey: gameTitleKey
        )

        guard let metaXML = try gmVolume.extractFile("meta/meta.xml", maximumSize: 2 * 1024 * 1024)
                ?? gmVolume.extractFile("meta.xml", maximumSize: 2 * 1024 * 1024) else {
            throw DiscError.missingGameMetadata
        }

        let icon = try gmVolume.extractFile("meta/iconTex.tga", maximumSize: 16 * 1024 * 1024)
        let banner = try gmVolume.extractFile("meta/bootTvTex.tga", maximumSize: 32 * 1024 * 1024)

        return WiiUDiscAssets(
            metaXML: metaXML,
            iconTGA: icon,
            bannerTGA: banner,
            titleID: nil
        )
    }

    func read(offset: UInt64, count: Int) throws -> Data {
        guard count >= 0, offset <= uncompressedSize,
              UInt64(count) <= uncompressedSize - offset else {
            throw DiscError.truncatedImage
        }
        if count == 0 { return Data() }

        if !isWUX {
            try handle.seek(toOffset: offset)
            return try Self.readExactly(handle, count: count)
        }

        var output = Data()
        output.reserveCapacity(count)
        var remaining = count
        var cursor = offset

        while remaining > 0 {
            let sectorIndex = Int(cursor / sectorSize)
            let sectorOffset = cursor % sectorSize
            let bytesInSector = Int(min(UInt64(remaining), sectorSize - sectorOffset))
            guard sectorIndex >= 0, sectorIndex < sectorMap.count else {
                throw DiscError.invalidSectorMap
            }

            let physicalSector = UInt64(sectorMap[sectorIndex])
            let physicalOffset = sectorArrayOffset + physicalSector * sectorSize + sectorOffset
            try handle.seek(toOffset: physicalOffset)
            output.append(try Self.readExactly(handle, count: bytesInSector))

            cursor += UInt64(bytesInSector)
            remaining -= bytesInSector
        }

        return output
    }

    private func findDiscTitleKey(keysURL: URL) throws -> Data {
        guard let keyText = try? String(contentsOf: keysURL, encoding: .utf8) else {
            throw DiscError.keysFileMissing
        }

        let probe = try read(offset: 0x18100, count: 48)
        let probeBytes = [UInt8](probe)
        let iv = probe.subdata(in: 0..<16)
        let encryptedHeader = probe.subdata(in: 16..<48)

        for line in keyText.components(separatedBy: .newlines) {
            var candidate = line
            if let comment = candidate.firstIndex(where: { $0 == "#" || $0 == ";" }) {
                candidate = String(candidate[..<comment])
            }
            candidate = candidate
                .replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "\t", with: "")
                .replacingOccurrences(of: "-", with: "")
                .replacingOccurrences(of: "_", with: "")
            guard candidate.count == 32,
                  let key = Self.dataFromHex(candidate), key.count == 16 else { continue }

            let decrypted = try Self.aesDecryptCBC(encryptedHeader, key: key, iv: iv)
            if decrypted.allSatisfy({ $0 == 0 }) {
                return key
            }
        }

        _ = probeBytes
        throw DiscError.noMatchingDiscKey
    }

    private func partitionHeader(at partitionBase: UInt64) throws -> FSTPartitionHeader {
        let data = try read(offset: partitionBase, count: 0x60)
        guard Self.u32BE([UInt8](data), 0) == 0xCC93A4F5,
              Self.u32BE([UInt8](data), 4) == UInt32(Self.discSectorSize) else {
            throw DiscError.invalidPartitionHeader
        }

        return FSTPartitionHeader(
            fstSize: Self.u32BE([UInt8](data), 0x14),
            fstSector: Self.u32BE([UInt8](data), 0x18),
            hashType: data[0x24],
            encryptionType: data[0x25]
        )
    }

    private static func titleKey(from ticket: Data) throws -> Data {
        guard ticket.count >= 0x220 else { throw DiscError.invalidTicket }
        let bytes = [UInt8](ticket)
        let deviceID = u32BE(bytes, 0x1D8)
        if deviceID != 0 { throw DiscError.personalizedTicket }

        let titleIDHigh = u32BE(bytes, 0x1DC)
        let titleIDLow = u32BE(bytes, 0x1E0)
        guard (titleIDHigh >> 16) == 0x0005 else { throw DiscError.invalidTicket }

        var iv = Data(repeating: 0, count: 16)
        var ivBytes = [UInt8](repeating: 0, count: 16)
        ivBytes[0] = UInt8((titleIDHigh >> 24) & 0xFF)
        ivBytes[1] = UInt8((titleIDHigh >> 16) & 0xFF)
        ivBytes[2] = UInt8((titleIDHigh >> 8) & 0xFF)
        ivBytes[3] = UInt8(titleIDHigh & 0xFF)
        ivBytes[4] = UInt8((titleIDLow >> 24) & 0xFF)
        ivBytes[5] = UInt8((titleIDLow >> 16) & 0xFF)
        ivBytes[6] = UInt8((titleIDLow >> 8) & 0xFF)
        ivBytes[7] = UInt8(titleIDLow & 0xFF)
        iv = Data(ivBytes)

        let commonKey = Data([
            0xD7, 0xB0, 0x04, 0x02, 0x65, 0x9B, 0xA2, 0xAB,
            0xD2, 0xCB, 0x0D, 0xB2, 0x7F, 0xA2, 0xB6, 0x56
        ])
        let encryptedKey = ticket.subdata(in: 0x1BF..<0x1CF)
        return try aesDecryptCBC(encryptedKey, key: commonKey, iv: iv)
    }

    fileprivate static func aesDecryptCBC(_ input: Data, key: Data, iv: Data) throws -> Data {
        guard key.count == kCCKeySizeAES128, iv.count == kCCBlockSizeAES128,
              input.count.isMultiple(of: kCCBlockSizeAES128) else {
            throw DiscError.invalidAES
        }

        var output = Data(count: input.count)
        var moved = 0
        let status = output.withUnsafeMutableBytes { outputBuffer in
            input.withUnsafeBytes { inputBuffer in
                key.withUnsafeBytes { keyBuffer in
                    iv.withUnsafeBytes { ivBuffer in
                        CCCrypt(
                            CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(0),
                            keyBuffer.baseAddress,
                            key.count,
                            ivBuffer.baseAddress,
                            inputBuffer.baseAddress,
                            input.count,
                            outputBuffer.baseAddress,
                            output.count,
                            &moved
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess, moved == input.count else {
            throw DiscError.invalidAES
        }
        return output
    }

    private static func readExactly(_ handle: FileHandle, count: Int) throws -> Data {
        guard count >= 0 else { throw DiscError.truncatedImage }
        let data = try handle.read(upToCount: count) ?? Data()
        guard data.count == count else { throw DiscError.truncatedImage }
        return data
    }

    private static func dataFromHex(_ string: String) -> Data? {
        guard string.count.isMultiple(of: 2) else { return nil }
        var output = Data()
        var index = string.startIndex
        while index < string.endIndex {
            let next = string.index(index, offsetBy: 2)
            guard let byte = UInt8(string[index..<next], radix: 16) else { return nil }
            output.append(byte)
            index = next
        }
        return output
    }

    private static func u32LE(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset]) |
        (UInt32(bytes[offset + 1]) << 8) |
        (UInt32(bytes[offset + 2]) << 16) |
        (UInt32(bytes[offset + 3]) << 24)
    }

    private static func u64LE(_ bytes: [UInt8], _ offset: Int) -> UInt64 {
        UInt64(u32LE(bytes, offset)) | (UInt64(u32LE(bytes, offset + 4)) << 32)
    }

    fileprivate static func u16BE(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
    }

    fileprivate static func u32BE(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24) |
        (UInt32(bytes[offset + 1]) << 16) |
        (UInt32(bytes[offset + 2]) << 8) |
        UInt32(bytes[offset + 3])
    }
}

private struct FSTPartitionHeader {
    let fstSize: UInt32
    let fstSector: UInt32
    let hashType: UInt8
    let encryptionType: UInt8
}

private struct FSTClusterInfo {
    let offset: UInt32
    let size: UInt32
    let hashMode: UInt8
}

private struct FSTFileInfo {
    let fileOffset: UInt32
    let fileSize: UInt32
    let clusterIndex: UInt16
}

private struct FSTVolume {
    private let disc: WiiUDiscImage
    private let partitionBase: UInt64
    private let titleKey: Data
    private let offsetFactor: UInt32
    private let clusters: [FSTClusterInfo]
    private let files: [String: FSTFileInfo]

    init(disc: WiiUDiscImage, partitionBase: UInt64, header: FSTPartitionHeader, titleKey: Data) throws {
        guard header.fstSize >= 0x20,
              header.fstSize <= 128 * 1024 * 1024,
              header.encryptionType == 1 || header.encryptionType == 2 else {
            throw WiiUDiscImage.DiscError.invalidFST
        }

        self.disc = disc
        self.partitionBase = partitionBase
        self.titleKey = titleKey

        let fstOffset = partitionBase + UInt64(header.fstSector) * 0x8000
        let paddedSize = (Int(header.fstSize) + 15) & ~15
        let encrypted = try disc.read(offset: fstOffset, count: paddedSize)
        let decrypted = try WiiUDiscImage.aesDecryptCBC(
            encrypted,
            key: titleKey,
            iv: Data(repeating: 0, count: 16)
        )
        let bytes = [UInt8](decrypted)
        guard WiiUDiscImage.u32BE(bytes, 0) == 0x46535400 else {
            throw WiiUDiscImage.DiscError.invalidFST
        }

        let factor = WiiUDiscImage.u32BE(bytes, 4)
        let clusterCount = Int(WiiUDiscImage.u32BE(bytes, 8))
        guard factor > 0, clusterCount > 0, clusterCount < 0x1000 else {
            throw WiiUDiscImage.DiscError.invalidFST
        }
        offsetFactor = factor

        let clusterTableStart = 0x20
        let clusterTableEnd = clusterTableStart + clusterCount * 0x20
        guard clusterTableEnd <= Int(header.fstSize) else {
            throw WiiUDiscImage.DiscError.invalidFST
        }

        var parsedClusters: [FSTClusterInfo] = []
        parsedClusters.reserveCapacity(clusterCount)
        for index in 0..<clusterCount {
            let position = clusterTableStart + index * 0x20
            let hashMode = bytes[position + 0x14]
            guard hashMode <= 2 else { throw WiiUDiscImage.DiscError.invalidFST }
            parsedClusters.append(FSTClusterInfo(
                offset: WiiUDiscImage.u32BE(bytes, position),
                size: WiiUDiscImage.u32BE(bytes, position + 4),
                hashMode: hashMode
            ))
        }
        clusters = parsedClusters

        let fileTableStart = clusterTableEnd
        let firstEntryEnd = fileTableStart + 0x10
        guard firstEntryEnd <= Int(header.fstSize) else {
            throw WiiUDiscImage.DiscError.invalidFST
        }
        let firstType = UInt8((WiiUDiscImage.u32BE(bytes, fileTableStart) >> 24) & 0xFF)
        guard (firstType & 1) == 1 else { throw WiiUDiscImage.DiscError.invalidFST }

        let fileCount = Int(WiiUDiscImage.u32BE(bytes, fileTableStart + 8))
        guard fileCount > 0, fileCount < 2_000_000 else {
            throw WiiUDiscImage.DiscError.invalidFST
        }
        let fileTableEnd = fileTableStart + fileCount * 0x10
        guard fileTableEnd >= fileTableStart, fileTableEnd < Int(header.fstSize) else {
            throw WiiUDiscImage.DiscError.invalidFST
        }
        let nameTable = decrypted.subdata(in: fileTableEnd..<Int(header.fstSize))
        let nameBytes = [UInt8](nameTable)

        struct DirectoryFrame {
            let index: Int
            let endIndex: Int
            let path: String
        }
        var directoryStack = [DirectoryFrame(index: 0, endIndex: fileCount, path: "")]
        var parsedFiles: [String: FSTFileInfo] = [:]

        for index in 1..<fileCount {
            while let last = directoryStack.last, index >= last.endIndex {
                directoryStack.removeLast()
            }
            guard let parent = directoryStack.last else {
                throw WiiUDiscImage.DiscError.invalidFST
            }

            let position = fileTableStart + index * 0x10
            let typeAndName = WiiUDiscImage.u32BE(bytes, position)
            let typeFlags = UInt8((typeAndName >> 24) & 0xFF)
            let nameOffset = Int(typeAndName & 0x00FFFFFF)
            guard nameOffset < nameBytes.count,
                  let terminator = nameBytes[nameOffset...].firstIndex(of: 0),
                  terminator > nameOffset else {
                throw WiiUDiscImage.DiscError.invalidFST
            }
            let nameData = Data(nameBytes[nameOffset..<terminator])
            guard let name = String(data: nameData, encoding: .utf8), !name.isEmpty else {
                throw WiiUDiscImage.DiscError.invalidFST
            }

            let path = parent.path.isEmpty ? name : parent.path + "/" + name
            if (typeFlags & 1) == 1 {
                let parentIndex = Int(WiiUDiscImage.u32BE(bytes, position + 4))
                let endIndex = Int(WiiUDiscImage.u32BE(bytes, position + 8))
                guard parentIndex == parent.index, endIndex > index, endIndex <= fileCount else {
                    throw WiiUDiscImage.DiscError.invalidFST
                }
                directoryStack.append(DirectoryFrame(index: index, endIndex: endIndex, path: path))
            } else {
                let fileOffset = WiiUDiscImage.u32BE(bytes, position + 4)
                let fileSize = WiiUDiscImage.u32BE(bytes, position + 8)
                let clusterIndex = WiiUDiscImage.u16BE(bytes, position + 14)
                guard Int(clusterIndex) < clusterCount else {
                    throw WiiUDiscImage.DiscError.invalidFST
                }
                parsedFiles[path.lowercased()] = FSTFileInfo(
                    fileOffset: fileOffset,
                    fileSize: fileSize,
                    clusterIndex: clusterIndex
                )
            }
        }
        files = parsedFiles
    }

    func extractFile(_ path: String, maximumSize: Int) throws -> Data? {
        guard let entry = files[path.lowercased()] else { return nil }
        guard entry.fileSize <= maximumSize else { return nil }
        let cluster = clusters[Int(entry.clusterIndex)]
        let absoluteOffset = UInt64(entry.fileOffset) * UInt64(offsetFactor)
        let totalSize = Int(entry.fileSize)
        var output = Data()
        output.reserveCapacity(totalSize)
        var cursor = absoluteOffset
        var remaining = totalSize

        switch cluster.hashMode {
        case 0, 1:
            let sectorSize = Int(WiiUDiscImage.discSectorSize)
            let clusterBase = partitionBase + UInt64(cluster.offset) * WiiUDiscImage.discSectorSize
            while remaining > 0 {
                let blockIndex = cursor / UInt64(sectorSize)
                let inBlock = Int(cursor % UInt64(sectorSize))
                let bytesToCopy = min(remaining, sectorSize - inBlock)
                let block = try readRawBlock(
                    clusterBase: clusterBase,
                    clusterIndex: Int(entry.clusterIndex),
                    blockIndex: blockIndex,
                    sectorSize: sectorSize
                )
                output.append(block.subdata(in: inBlock..<(inBlock + bytesToCopy)))
                cursor += UInt64(bytesToCopy)
                remaining -= bytesToCopy
            }
        case 2:
            let clusterBase = partitionBase + UInt64(cluster.offset) * WiiUDiscImage.discSectorSize
            while remaining > 0 {
                let blockIndex = cursor / UInt64(WiiUDiscImage.hashedPayloadSize)
                let inBlock = Int(cursor % UInt64(WiiUDiscImage.hashedPayloadSize))
                let bytesToCopy = min(remaining, WiiUDiscImage.hashedPayloadSize - inBlock)
                let payload = try readHashedBlock(clusterBase: clusterBase, blockIndex: blockIndex)
                output.append(payload.subdata(in: inBlock..<(inBlock + bytesToCopy)))
                cursor += UInt64(bytesToCopy)
                remaining -= bytesToCopy
            }
        default:
            throw WiiUDiscImage.DiscError.invalidFST
        }

        return output
    }

    private func readRawBlock(clusterBase: UInt64, clusterIndex: Int, blockIndex: UInt64, sectorSize: Int) throws -> Data {
        let blockOffset = clusterBase + blockIndex * UInt64(sectorSize)
        let encrypted = try disc.read(offset: blockOffset, count: sectorSize)
        var iv = Data(repeating: 0, count: 16)

        if blockIndex == 0 {
            iv[0] = UInt8((clusterIndex >> 8) & 0xFF)
            iv[1] = UInt8(clusterIndex & 0xFF)
        } else {
            let previousCipherTail = try disc.read(offset: blockOffset - 16, count: 16)
            iv = previousCipherTail
        }

        return try WiiUDiscImage.aesDecryptCBC(encrypted, key: titleKey, iv: iv)
    }

    private func readHashedBlock(clusterBase: UInt64, blockIndex: UInt64) throws -> Data {
        let blockOffset = clusterBase + blockIndex * UInt64(WiiUDiscImage.hashedBlockSize)
        let encryptedBlock = try disc.read(offset: blockOffset, count: WiiUDiscImage.hashedBlockSize)
        let encryptedHashes = encryptedBlock.subdata(in: 0..<WiiUDiscImage.hashedHeaderSize)
        let encryptedPayload = encryptedBlock.subdata(in: WiiUDiscImage.hashedHeaderSize..<WiiUDiscImage.hashedBlockSize)

        let hashes = try WiiUDiscImage.aesDecryptCBC(
            encryptedHashes,
            key: titleKey,
            iv: Data(repeating: 0, count: 16)
        )
        let hashStart = Int(blockIndex % 16) * 20
        let fileIV = hashes.subdata(in: hashStart..<(hashStart + 16))
        return try WiiUDiscImage.aesDecryptCBC(encryptedPayload, key: titleKey, iv: fileIV)
    }
}
