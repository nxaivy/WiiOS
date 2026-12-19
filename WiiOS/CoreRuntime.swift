import Foundation

enum CoreRuntime {
    enum State {
        case sourceLinked
        case unavailable
    }

    private static var applicationSupportURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    static var keysURL: URL {
        applicationSupportURL.appendingPathComponent("keys.txt")
    }

    static var hasKeys: Bool {
        FileManager.default.fileExists(atPath: keysURL.path)
    }

    static func installKeysFile(from sourceURL: URL) throws {
        guard sourceURL.lastPathComponent.lowercased() == "keys.txt" else {
            throw NSError(
                domain: "WiiOS.Keys",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Please select a file named keys.txt."]
            )
        }

        let hasAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let data = try Data(contentsOf: sourceURL)
        guard !data.isEmpty else {
            throw NSError(
                domain: "WiiOS.Keys",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "The selected keys.txt file is empty."]
            )
        }

        try FileManager.default.createDirectory(
            at: applicationSupportURL,
            withIntermediateDirectories: true
        )
        try data.write(to: keysURL, options: .atomic)
    }

    static var state: State {
        // Cemu is currently included as a source submodule only.
        // Replace this with the native C++ bridge once the iOS port builds.
        .sourceLinked
    }

    static var title: String {
        switch state {
        case .sourceLinked:
            return "Cemu core not initialized"
        case .unavailable:
            return "Cemu core unavailable"
        }
    }

    static var detail: String {
        "The Cemu source is present, but its iOS platform layer and Metal renderer still need to be ported."
    }
}
