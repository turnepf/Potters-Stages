import AppIntents
import SwiftData
import UniformTypeIdentifiers

/// The app's one database container, shared by its windows and its Shortcuts/Siri actions.
/// (Two containers on the same iCloud-synced store in one process would fight each other.)
enum AppData {
    static let container = ScreenshotMode.container ?? Store.makeContainer()

    @MainActor static var commands: PieceCommands { PieceCommands(context: container.mainContext) }
}

// MARK: Stages and pieces, as Shortcuts sees them

struct PieceEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Piece"
    static let defaultQuery = PieceQuery()

    let id: String
    @Property(title: "Title") var title: String
    @Property(title: "Stage") var stage: Stage
    @Property(title: "Notes") var notes: String
    @Property(title: "Photo Count") var photoCount: Int

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(stage.name)")
    }

    @MainActor init(_ piece: Piece) {
        id = PieceCommands.id(of: piece)
        title = piece.displayTitle
        stage = piece.stage
        notes = piece.notes
        photoCount = piece.photos?.count ?? 0
    }
}

struct PieceQuery: EntityStringQuery {
    @MainActor func entities(for identifiers: [String]) async throws -> [PieceEntity] {
        identifiers.compactMap { try? AppData.commands.piece(id: $0) }.map(PieceEntity.init)
    }

    @MainActor func entities(matching string: String) async throws -> [PieceEntity] {
        try AppData.commands.list(search: string).map(PieceEntity.init)
    }

    @MainActor func suggestedEntities() async throws -> [PieceEntity] {
        try AppData.commands.list().map(PieceEntity.init)
    }
}

// MARK: Actions

/// One JSON request in, one JSON reply out: the way scripts and Claude talk to the app.
/// See PieceCommands for the requests it understands ({"action": "help"} lists them).
struct RunCommandIntent: AppIntent {
    static let title: LocalizedStringResource = "Run Potter's Stages Command"
    static let description = IntentDescription("Reads or changes pieces from a JSON request and returns a JSON reply. Send {\"action\": \"help\"} to see what it can do.")

    @Parameter(title: "Request", inputOptions: String.IntentInputOptions(multiline: true))
    var request: String

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: AppData.commands.run(request))
    }
}

struct ListPiecesIntent: AppIntent {
    static let title: LocalizedStringResource = "List Pieces"
    static let description = IntentDescription("Your pieces, most recently changed first.")

    @Parameter(title: "Stage") var stage: Stage?
    @Parameter(title: "Search") var search: String?

    static var parameterSummary: some ParameterSummary {
        Summary("List pieces at \(\.$stage) matching \(\.$search)")
    }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[PieceEntity]> & ProvidesDialog {
        let pieces = try AppData.commands.list(stage: stage, search: search).map(PieceEntity.init)
        let where_ = stage.map { " at \($0.name)" } ?? ""
        return .result(value: pieces, dialog: "\(pieces.count) piece\(pieces.count == 1 ? "" : "s")\(where_).")
    }
}

struct SetStageIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Piece Stage"
    static let description = IntentDescription("Moves a piece to a stage.")

    @Parameter(title: "Piece") var piece: PieceEntity
    @Parameter(title: "Stage") var stage: Stage

    static var parameterSummary: some ParameterSummary {
        Summary("Move \(\.$piece) to \(\.$stage)")
    }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<PieceEntity> & ProvidesDialog {
        let commands = AppData.commands
        let model = try commands.piece(id: piece.id)
        try commands.update(model, stage: stage)
        return .result(value: PieceEntity(model), dialog: "\(model.displayTitle) is now \(stage.name).")
    }
}

struct AddPhotoIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Photo to Piece"
    static let description = IntentDescription("Adds a photo to a piece, tagged with the piece's stage unless you pick one.")

    @Parameter(title: "Piece") var piece: PieceEntity
    @Parameter(title: "Photo", supportedContentTypes: [.image]) var photo: IntentFile
    @Parameter(title: "Stage") var stage: Stage?

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$photo) to \(\.$piece)") {
            \.$stage
        }
    }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<PieceEntity> & ProvidesDialog {
        let commands = AppData.commands
        let model = try commands.piece(id: piece.id)
        try commands.addPhoto(photo.data, to: model, stage: stage)
        return .result(value: PieceEntity(model), dialog: "Added the photo to \(model.displayTitle).")
    }
}

struct CreatePieceIntent: AppIntent {
    static let title: LocalizedStringResource = "Create Piece"
    static let description = IntentDescription("Starts a new piece.")

    @Parameter(title: "Title") var title: String
    @Parameter(title: "Stage", default: .idea) var stage: Stage
    @Parameter(title: "Notes") var notes: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Create \(\.$title) at \(\.$stage)") {
            \.$notes
        }
    }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<PieceEntity> & ProvidesDialog {
        let model = try AppData.commands.create(title: title, notes: notes, stage: stage)
        return .result(value: PieceEntity(model), dialog: "Created \(model.displayTitle).")
    }
}

struct AddNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Note to Piece"
    static let description = IntentDescription("Adds a line to a piece's notes.")

    @Parameter(title: "Piece") var piece: PieceEntity
    @Parameter(title: "Note") var note: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$note) to \(\.$piece)")
    }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<PieceEntity> & ProvidesDialog {
        let commands = AppData.commands
        let model = try commands.piece(id: piece.id)
        try commands.update(model, appendNote: note)
        return .result(value: PieceEntity(model), dialog: "Added the note to \(model.displayTitle).")
    }
}

// MARK: Siri phrases (also makes the actions show up in Shortcuts with no setup)

struct PottersStagesShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ListPiecesIntent(),
                    phrases: ["List my pieces in \(.applicationName)",
                              "What's at \(\.$stage) in \(.applicationName)"],
                    shortTitle: "List Pieces", systemImageName: "square.grid.2x2")
        AppShortcut(intent: SetStageIntent(),
                    phrases: ["Move a piece in \(.applicationName)",
                              "Move \(\.$piece) in \(.applicationName)"],
                    shortTitle: "Set Stage", systemImageName: "arrow.right.circle")
        AppShortcut(intent: CreatePieceIntent(),
                    phrases: ["New piece in \(.applicationName)"],
                    shortTitle: "New Piece", systemImageName: "plus")
        AppShortcut(intent: AddNoteIntent(),
                    phrases: ["Add a note in \(.applicationName)",
                              "Add a note to \(\.$piece) in \(.applicationName)"],
                    shortTitle: "Add Note", systemImageName: "note.text")
    }
}
