import Foundation
import Darwin

enum CoreRuntime {
    private static var applicationSupportURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    static var keysURL: URL {
        applicationSupportURL.appendingPathComponent("keys.txt")
    }

    static var hasKeys: Bool {
        FileManager.default.fileExists(atPath: keysURL.path)
    }

    static var isJITEnabled: Bool {
        let pageSize = Int(sysconf(_SC_PAGESIZE))
        guard pageSize > 0 else { return false }
        let memory = mmap(
            nil,
            pageSize,
            PROT_READ | PROT_WRITE | PROT_EXEC,
            MAP_PRIVATE | MAP_ANON,
            -1,
            0
        )
        guard memory != MAP_FAILED else { return false }
        munmap(memory, pageSize)
        return true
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
}
