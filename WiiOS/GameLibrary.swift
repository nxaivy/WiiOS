import Foundation
import SwiftUI
import UIKit
import CoreGraphics

struct WiiUGame: Identifiable, Codable {
    var id: String
    var name: String
    var region: String
    var titleID: String?
    var version: String?
    var format: String
    var poster: Data?
}

@MainActor
final class GameLibrary: ObservableObject {
    @Published private(set) var games: [WiiUGame] = []

    private let directory: URL
    private var databaseURL: URL { directory.appendingPathComponent("games.json") }

    init() {
        directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WiiOSLibrary", isDirectory: true)
        load()
    }

    func importItems(_ urls: [URL]) {
        let supportedFormats: Set<String> = ["wud", "wux", "wua", "rpx"]

        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }

            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            let ext = url.pathExtension.lowercased()
            guard isDirectory || supportedFormats.contains(ext) else { continue }

            if isDirectory {
                let directMeta = metadataURL(for: url, isDirectory: true)
                if let directMeta {
                    addGame(from: directMeta, source: url, format: "RPX folder")
                    continue
                }

                // A user may select a parent folder containing several dumped titles.
                // Discover each title by its own meta/meta.xml rather than treating
                // the parent directory as one game.
                if let enumerator = FileManager.default.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                ) {
                    for case let candidate as URL in enumerator {
                        guard candidate.lastPathComponent.lowercased() == "meta.xml",
                              candidate.deletingLastPathComponent().lastPathComponent.lowercased() == "meta"
                        else { continue }
                        let titleFolder = candidate.deletingLastPathComponent().deletingLastPathComponent()
                        addGame(from: candidate, source: titleFolder, format: "RPX folder")
                    }
                }
            } else {
                if let meta = metadataURL(for: url, isDirectory: false) {
                    addGame(from: meta, source: url, format: ext.uppercased())
                } else {
                    // Keep encrypted disc images visible even when their metadata
                    // cannot be read without Cemu's disc decryption path.
                    let fallbackName = url.deletingPathExtension().lastPathComponent
                    let entry = WiiUGame(
                        id: url.standardizedFileURL.absoluteString,
                        name: fallbackName,
                        region: "Unknown",
                        titleID: nil,
                        version: nil,
                        format: ext.uppercased(),
                        poster: nil
                    )
                    insert(entry)
                }
            }
        }
        save()
    }

    private func addGame(from metadataFile: URL, source: URL, format: String) {
        guard let metadata = WiiUMetadata.read(from: metadataFile) else { return }

        let metaFolder = metadataFile.deletingLastPathComponent()
        let iconURL = metaFolder.appendingPathComponent("iconTex.tga")
        let bannerURL = metaFolder.appendingPathComponent("bootTvTex.tga")
        let artworkURL = FileManager.default.fileExists(atPath: iconURL.path) ? iconURL : bannerURL
        var poster: Data?
        if let iconData = try? Data(contentsOf: artworkURL),
           let image = TGA.decode(iconData) {
            poster = image.pngData()
        }

        let entry = WiiUGame(
            id: metadata.titleID ?? source.standardizedFileURL.absoluteString,
            name: metadata.name,
            region: metadata.region,
            titleID: metadata.titleID,
            version: metadata.version,
            format: format,
            poster: poster
        )
        insert(entry)
    }

    private func insert(_ entry: WiiUGame) {
        if let index = games.firstIndex(where: { $0.id == entry.id }) {
            games[index] = entry
        } else {
            games.append(entry)
        }
    }

    private func metadataURL(for url: URL, isDirectory: Bool) -> URL? {
        let candidates: [URL]
        if isDirectory {
            candidates = [
                url.appendingPathComponent("meta/meta.xml"),
                url.appendingPathComponent("meta.xml")
            ]
        } else {
            let parent = url.deletingLastPathComponent()
            candidates = [
                parent.appendingPathComponent("meta/meta.xml"),
                parent.appendingPathComponent("meta.xml"),
                parent.deletingLastPathComponent().appendingPathComponent("meta/meta.xml")
            ]
        }
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func load() {
        do {
            let data = try Data(contentsOf: databaseURL)
            games = try JSONDecoder().decode([WiiUGame].self, from: data)
        } catch {
            games = []
        }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(games)
            try data.write(to: databaseURL, options: .atomic)
        } catch {
            print("WiiOS library save failed: \(error)")
        }
    }
}

private struct WiiUMetadata {
    let name: String
    let titleID: String?
    let version: String?
    let region: String

    static func read(from url: URL) -> WiiUMetadata? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let parser = XMLParser(data: data)
        let delegate = MetadataXMLDelegate()
        parser.delegate = delegate
        guard parser.parse() else { return nil }

        let values = delegate.values
        let name = [
            values["longname_en"], values["longname_es"], values["shortname_en"],
            values["longname_ja"], values["shortname_ja"]
        ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }

        guard let name else { return nil }
        let rawRegion = values["region"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let region = WiiUMetadata.regionName(rawRegion)
        let rawID = values["title_id"]?.replacingOccurrences(of: "-", with: "").uppercased()
        let titleID = rawID.flatMap { $0.range(of: "^[0-9A-F]{16}$", options: .regularExpression) == nil ? nil : $0 }

        let version = values["title_version"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return WiiUMetadata(name: name, titleID: titleID, version: version, region: region)
    }

    private static func regionName(_ value: String?) -> String {
        guard let value, let bits = UInt32(value.replacingOccurrences(of: "0x", with: ""), radix: 16) else {
            return "Unknown"
        }
        if bits == 0xFFFFFFFF || bits & 0x7 == 0x7 { return "Worldwide" }
        switch bits & 0x7 {
        case 0x1: return "Japan"
        case 0x2: return "USA"
        case 0x4: return "Europe"
        case 0x3: return "USA · Japan"
        case 0x5: return "Europe · Japan"
        case 0x6: return "USA · Europe"
        default: return "Unknown"
        }
    }
}

private final class MetadataXMLDelegate: NSObject, XMLParserDelegate {
    var values: [String: String] = [:]
    private var currentText = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentText = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        values[elementName] = currentText
        currentText = ""
    }
}

private enum TGA {
    static func decode(_ data: Data) -> UIImage? {
        guard data.count >= 18 else { return nil }
        let bytes = [UInt8](data)
        let idLength = Int(bytes[0])
        let width = Int(bytes[12]) | (Int(bytes[13]) << 8)
        let height = Int(bytes[14]) | (Int(bytes[15]) << 8)
        let bitsPerPixel = Int(bytes[16])
        guard bytes[1] == 0, bytes[2] == 2, width > 0, height > 0,
              bitsPerPixel == 24 || bitsPerPixel == 32 else { return nil }

        let bytesPerPixel = bitsPerPixel / 8
        let start = 18 + idLength
        let pixelCount = width * height
        guard bytes.count >= start + pixelCount * bytesPerPixel else { return nil }

        var rgba = [UInt8](repeating: 255, count: pixelCount * 4)
        let topOrigin = (bytes[17] & 0x20) != 0
        let rightOrigin = (bytes[17] & 0x10) != 0

        for y in 0..<height {
            for x in 0..<width {
                let sourceX = rightOrigin ? width - 1 - x : x
                let sourceY = topOrigin ? y : height - 1 - y
                let source = start + (sourceY * width + sourceX) * bytesPerPixel
                let target = (y * width + x) * 4
                rgba[target] = bytes[source + 2]
                rgba[target + 1] = bytes[source + 1]
                rgba[target + 2] = bytes[source]
                rgba[target + 3] = bytesPerPixel == 4 ? bytes[source + 3] : 255
            }
        }

        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true,
                intent: .defaultIntent
              ) else { return nil }
        return UIImage(cgImage: image)
    }
}
