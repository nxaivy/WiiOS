import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var showingGameImporter = false
    @State private var showingKeysImporter = false
    @State private var showingKeysSheet = false
    @State private var importedGames: [URL] = []
    @State private var hasKeys = CoreRuntime.hasKeys
    @State private var keysError: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if importedGames.isEmpty {
                        ContentUnavailableView(
                            "No Games",
                            systemImage: "gamecontroller",
                            description: Text("Import a Wii U game to add it to your library.")
                        )
                    } else {
                        ForEach(importedGames, id: \.absoluteString) { game in
                            Label {
                                VStack(alignment: .leading) {
                                    Text(game.deletingPathExtension().lastPathComponent)
                                    Text(game.pathExtension.uppercased())
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "gamecontroller")
                            }
                        }
                    }
                } header: {
                    Text("Library")
                } footer: {
                    Text("\(importedGames.count) games")
                }

                Section("System") {
                    HStack {
                        Label("keys.txt", systemImage: "key")
                        Spacer()
                        Text(hasKeys ? "Installed" : "Required")
                            .foregroundStyle(hasKeys ? Color.secondary : Color.orange)
                    }

                    Button("Manage keys.txt") {
                        showingKeysSheet = true
                    }

                    LabeledContent("Emulation core", value: "Not initialized")
                    Text(CoreRuntime.detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Button {
                        showingGameImporter = true
                    } label: {
                        Label("Import Game", systemImage: "plus")
                    }
                }
            }
            .navigationTitle("WiiOS")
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
            .sheet(isPresented: $showingKeysSheet) {
                keysSheet
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
                    .interactiveDismissDisabled(!hasKeys)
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
                    showingKeysSheet = true
                }
            }
        }
    }

    private var keysSheet: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Select your own keys.txt file to use WiiOS. The file is stored in this app's private storage and is not included in the app.")
                        .foregroundStyle(.secondary)

                    Button {
                        showingKeysSheet = false
                        showingKeysImporter = true
                    } label: {
                        Label("Choose keys.txt", systemImage: "folder")
                    }
                }

                if hasKeys {
                    Section {
                        Label("keys.txt is installed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }
            }
            .navigationTitle("System Keys")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if hasKeys {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            showingKeysSheet = false
                        }
                    }
                }
            }
        }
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
