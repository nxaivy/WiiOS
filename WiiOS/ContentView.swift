import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var showingGameImporter = false
    @State private var showingKeysImporter = false
    @State private var importedGames: [URL] = []
    @State private var hasKeys = CoreRuntime.hasKeys
    @State private var keysError: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.035, green: 0.045, blue: 0.065).ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        header
                        keysSetup
                        coreStatus

                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text("Your games")
                                    .font(.title2.weight(.semibold))
                                Spacer()
                                Text("\(importedGames.count)")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }

                            if importedGames.isEmpty {
                                emptyLibrary
                            } else {
                                ForEach(importedGames, id: \.absoluteString) { game in
                                    HStack(spacing: 14) {
                                        Image(systemName: "gamecontroller.fill")
                                            .font(.title2)
                                            .foregroundStyle(.cyan)
                                            .frame(width: 48, height: 48)
                                            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13))
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(game.deletingPathExtension().lastPathComponent)
                                                .font(.headline)
                                                .lineLimit(1)
                                            Text(game.pathExtension.uppercased())
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                    }
                                    .padding(12)
                                    .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 16))
                                }
                            }
                        }

                        Button {
                            showingGameImporter = true
                        } label: {
                            Label("Import game", systemImage: "plus")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .background(Color.cyan, in: RoundedRectangle(cornerRadius: 15))
                                .foregroundStyle(.black)
                        }
                    }
                    .padding(22)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .fileImporter(
                isPresented: $showingGameImporter,
                allowedContentTypes: [.data],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    importedGames.append(contentsOf: urls)
                }
            }
            .fileImporter(
                isPresented: $showingKeysImporter,
                allowedContentTypes: [.plainText],
                allowsMultipleSelection: false
            ) { result in
                importKeys(result)
            }
            .alert("Couldn't import keys.txt", isPresented: Binding(
                get: { keysError != nil },
                set: { if !$0 { keysError = nil } }
            )) {
                Button("OK", role: .cancel) { keysError = nil }
            } message: {
                Text(keysError ?? "An unknown error occurred.")
            }
            .task {
                if !CoreRuntime.hasKeys {
                    showingKeysImporter = true
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "gamecontroller.fill")
                    .font(.title2)
                    .foregroundStyle(.cyan)
                Text("WiiOS")
                    .font(.largeTitle.weight(.bold))
            }
            Text("Your Wii U library, on iPhone.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 18)
    }

    private var keysSetup: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: hasKeys ? "checkmark.circle.fill" : "key.fill")
                    .foregroundStyle(hasKeys ? .green : .orange)
                Text("System keys")
                    .font(.headline)
                Spacer()
                Text(hasKeys ? "ADDED" : "REQUIRED")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(hasKeys ? .green : .orange)
            }

            Text(hasKeys
                 ? "keys.txt is stored privately on this device."
                 : "WiiOS needs your own keys.txt file. It is copied into the app's private storage and is never bundled with the app.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                showingKeysImporter = true
            } label: {
                Label(hasKeys ? "Replace keys.txt" : "Choose keys.txt", systemImage: "folder")
                    .font(.subheadline.weight(.semibold))
            }
            .tint(.cyan)
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 18))
    }

    private var coreStatus: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 8, height: 8)
                Text("CORE SETUP")
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("IN PROGRESS")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.orange)
            }
            Text(CoreRuntime.title)
                .font(.headline)
            Text(CoreRuntime.detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Color.blue.opacity(0.18), Color.cyan.opacity(0.07)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 20)
        )
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.08)))
    }

    private var emptyLibrary: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.stack.3d.up")
                .font(.system(size: 30))
                .foregroundStyle(.secondary)
            Text("No games imported")
                .font(.headline)
            Text("Your imported titles will appear here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 18))
    }

    private func importKeys(_ result: Result<[URL], Error>) {
        do {
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                try CoreRuntime.installKeysFile(from: url)
                hasKeys = true
            case .failure(let error):
                keysError = error.localizedDescription
            }
        } catch {
            keysError = error.localizedDescription
        }
    }
}
