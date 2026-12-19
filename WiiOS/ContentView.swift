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

    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var library = GameLibrary()
    @State private var selectedTab: MainTab = .library
    @State private var selectedSystemSection: SystemSection = .overview
    @State private var showingGameImporter = false
    @State private var showingKeysImporter = false
    @State private var showingKeysSheet = false
    @State private var hasKeys = CoreRuntime.hasKeys
    @State private var jitEnabled = CoreRuntime.isJITEnabled
    @State private var keysError: String?
    @State private var gameImportError: String?

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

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
                let rejected = library.importItems(urls)
                if !rejected.isEmpty {
                    gameImportError = "Unsupported Wii U content file. Rejected: " + rejected.joined(separator: ", ")
                }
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
        .alert("Unsupported game format", isPresented: Binding(
            get: { gameImportError != nil },
            set: { if !$0 { gameImportError = nil } }
        )) {
            Button("OK", role: .cancel) { gameImportError = nil }
        } message: {
            Text(gameImportError ?? "Accepted extensions: WUD, WUX, WUA, ISO, RPX, ELF, TMD, WUHB, and WUP.")
        }
        .alert("Couldn't import keys.txt", isPresented: Binding(
            get: { keysError != nil },
            set: { if !$0 { keysError = nil } }
        )) {
            Button("OK", role: .cancel) { keysError = nil }
        } message: {
            Text(keysError ?? "An unknown error occurred.")
        }
        .onAppear {
            hasKeys = CoreRuntime.hasKeys
            jitEnabled = CoreRuntime.isJITEnabled
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                hasKeys = CoreRuntime.hasKeys
                jitEnabled = CoreRuntime.isJITEnabled
            }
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
                if library.games.isEmpty {
                    ContentUnavailableView {
                        Label("Your Library", systemImage: "gamecontroller")
                    } description: {
                        Text("Import supported Wii U game files to see them here.")
                    } actions: {
                        Button {
                            showingGameImporter = true
                        } label: {
                            Label("Import Games", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(library.games) { game in
                                NavigationLink {
                                    GameDetailView(game: game)
                                } label: {
                                    GameCard(game: game)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding()
                    }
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
                    .accessibilityLabel("Import Games")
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
            Section("Runtime") {
                LabeledContent("JIT") {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(jitEnabled ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(jitEnabled ? "Enabled" : "Not enabled")
                            .foregroundStyle(.secondary)
                    }
                }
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
            }
        }
        .listStyle(.insetGrouped)
    }

    private var keysSheet: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Select your own keys.txt file. WiiOS stores it in the app's private storage.")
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

private struct GameCard: View {
    let game: WiiUGame

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                if let data = game.poster, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(8)
                } else {
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                }
            }
            .aspectRatio(1, contentMode: .fit)

            Text(game.name)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            Text("Version \(game.version ?? "Unknown")")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text(game.region)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

private struct GameDetailView: View {
    let game: WiiUGame

    var body: some View {
        List {
            Section {
                HStack {
                    Spacer()
                    if let data = game.poster, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 180, maxHeight: 180)
                    } else {
                        Image(systemName: "gamecontroller.fill")
                            .font(.system(size: 72))
                            .foregroundStyle(.secondary)
                            .frame(width: 180, height: 180)
                    }
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }

            Section("Game") {
                LabeledContent("Name", value: game.name)
                LabeledContent("Version", value: game.version.map { "Version \($0)" } ?? "Unknown")
                LabeledContent("Region", value: game.region)
                LabeledContent("Format", value: game.format)
                if let titleID = game.titleID {
                    LabeledContent("Title ID", value: titleID)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(game.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
