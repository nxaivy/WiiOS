import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    private enum MainTab {
        case library
        case system
    }

    private enum SystemSection: String, CaseIterable, Identifiable {
        case overview = "Overview"
        case keys = "Keys"

        var id: String { rawValue }
    }

    @State private var selectedTab: MainTab = .library
    @State private var selectedSystemSection: SystemSection = .overview
    @State private var showingGameImporter = false
    @State private var showingKeysImporter = false
    @State private var showingKeysSheet = false
    @State private var importedGames: [URL] = []
    @State private var hasKeys = CoreRuntime.hasKeys
    @State private var keysError: String?

    var body: some View {
        TabView(selection: $selectedTab) {
            libraryTab
                .tabItem {
                    Label("Library", systemImage: "square.grid.2x2")
                }
                .tag(MainTab.library)

            systemTab
                .tabItem {
                    Label("System", systemImage: "gearshape.2")
                }
                .tag(MainTab.system)
        }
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
                selectedTab = .system
                selectedSystemSection = .keys
                showingKeysSheet = true
            }
        }
    }

    private var libraryTab: some View {
        NavigationStack {
            Group {
                if importedGames.isEmpty {
                    ContentUnavailableView {
                        Label("No Games", systemImage: "gamecontroller")
                    } description: {
                        Text("Import a Wii U game to add it to your library.")
                    } actions: {
                        Button {
                            showingGameImporter = true
                        } label: {
                            Label("Import Game", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        Section {
                            ForEach(importedGames, id: \.absoluteString) { game in
                                Label {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(game.deletingPathExtension().lastPathComponent)
                                        Text(game.pathExtension.uppercased())
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                } icon: {
                                    Image(systemName: "gamecontroller")
                                }
                            }
                        } header: {
                            Text("Games")
                        } footer: {
                            Text("\(importedGames.count) games")
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingGameImporter = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Import Game")
                }
            }
        }
    }

    private var systemTab: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Picker("System section", selection: $selectedSystemSection) {
                    ForEach(SystemSection.allCases) { section in
                        Text(section.rawValue).tag(section)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                Group {
                    switch selectedSystemSection {
                    case .overview:
                        systemOverview
                    case .keys:
                        keysOverview
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .padding(.top, 12)
            .navigationTitle("System")
        }
    }

    private var systemOverview: some View {
        List {
            Section("Emulation") {
                LabeledContent("Core", value: CoreRuntime.title)
                Text(CoreRuntime.detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("System files") {
                LabeledContent("keys.txt") {
                    Text(hasKeys ? "Installed" : "Required")
                        .foregroundStyle(hasKeys ? Color.secondary : Color.orange)
                }

                Button {
                    selectedSystemSection = .keys
                } label: {
                    Label("Manage System Keys", systemImage: "key")
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var keysOverview: some View {
        List {
            Section {
                LabeledContent("keys.txt") {
                    Text(hasKeys ? "Installed" : "Required")
                        .foregroundStyle(hasKeys ? Color.secondary : Color.orange)
                }

                Button {
                    showingKeysSheet = true
                } label: {
                    Label("Manage keys.txt", systemImage: "key")
                }
            } footer: {
                Text("WiiOS stores your selected keys.txt in its private app storage. It is not included in the app.")
            }
        }
        .listStyle(.insetGrouped)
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
