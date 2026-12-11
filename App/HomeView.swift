import SwiftData
import SwiftUI

/// The three views of the collection.
enum StageFilter: String, CaseIterable, Identifiable {
    case inProgress
    case ideas
    case done

    var id: String { rawValue }

    var name: String {
        switch self {
        case .inProgress: "In Progress"
        case .ideas: "Ideas"
        case .done: "Done"
        }
    }

    var symbol: String {
        switch self {
        case .inProgress: "hourglass"
        case .ideas: Stage.idea.symbol
        case .done: Stage.finished.symbol
        }
    }

    var color: Color {
        switch self {
        case .inProgress: Stage.greenware.color
        case .ideas: Stage.idea.color
        case .done: Stage.finished.color
        }
    }

    func includes(_ stage: Stage) -> Bool {
        switch self {
        case .inProgress: stage != .idea && stage != .finished
        case .ideas: stage == .idea
        case .done: stage == .finished
        }
    }
}

/// Stack navigation on iPhone; sidebar + grid on iPad and Mac.
struct HomeView: View {
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @State private var filter: StageFilter = .inProgress
    @State private var path: [Piece] = []
    @State private var searchText = ""
    /// Show only pieces with this glaze (nil = all).
    @State private var glaze: String?
    @State private var isAdding = false

    var body: some View {
        // Stacked above (not overlaid on) the content, so it never covers the toolbar.
        VStack(spacing: 0) {
            if CloudEnvironment.current == .development && !ScreenshotMode.isOn {
                DevelopmentBanner()
            }
            layout
        }
    }

    @ViewBuilder
    private var layout: some View {
        #if os(iOS)
        if sizeClass == .compact {
            NavigationStack(path: $path) {
                grid
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        // Always-visible switch in place of the title.
                        ToolbarItem(placement: .principal) {
                            Picker("Show", selection: $filter) {
                                ForEach(StageFilter.allCases) { Text($0.name).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .fixedSize()
                        }
                    }
            }
        } else {
            splitView
        }
        #else
        splitView
        #endif
    }

    private var splitView: some View {
        NavigationSplitView {
            List(StageFilter.allCases, selection: sidebarSelection) { filter in
                Label {
                    Text(filter.name)
                } icon: {
                    Image(systemName: filter.symbol)
                        .foregroundStyle(filter.color)
                }
                .tag(filter)
            }
            .navigationTitle("Potter's Stages")
            #if os(macOS)
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            #endif
        } detail: {
            NavigationStack(path: $path) {
                grid
            }
        }
    }

    private var grid: some View {
        PieceGrid(filter: filter, searchText: searchText, glaze: $glaze)
            .navigationTitle(filter.name)
            .searchable(text: $searchText, prompt: "Search titles, notes and glazes")
            .navigationDestination(for: Piece.self) { piece in
                PieceDetailView(piece: piece)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Piece", systemImage: "plus") { isAdding = true }
                        .keyboardShortcut("n")
                }
            }
            .modifier(MoreMenu())
            .sheet(isPresented: $isAdding) {
                PieceEditor(piece: nil)
            }
            .onChange(of: filter) { path = [] }
    }

    /// The sidebar List needs an optional selection; never let it become empty.
    private var sidebarSelection: Binding<StageFilter?> {
        Binding(get: { filter }, set: { if let new = $0 { filter = new } })
    }
}

/// A loud strip on every screen of a build that uses the Development iCloud database, so a
/// test build is never mistaken for the real collection (which lives in Production).
struct DevelopmentBanner: View {
    var body: some View {
        Label("TEST BUILD · Development iCloud · not your real pieces", systemImage: "exclamationmark.triangle.fill")
            .font(.footnote.weight(.bold))
            .foregroundStyle(.white)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .padding(.horizontal, 12)
            .background(.red)
            .accessibilityAddTraits(.isHeader)
    }
}
