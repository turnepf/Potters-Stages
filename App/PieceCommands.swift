import Foundation
import SwiftData

/// Reads and changes pieces for Shortcuts, Siri and the "Potter's Stages Command" action,
/// which takes one JSON request and returns one JSON reply, so scripts (and Claude, through
/// `shortcuts run`) can talk to the app without touching its screens.
///
/// Requests look like `{"action": "list", "stage": "greenware"}`. Every reply has `"ok"`;
/// failures add `"error"`. Pieces are named by the `id` that `list` and `get` return.
/// Nothing here deletes a piece or a photo.
struct PieceCommands {
    let context: ModelContext

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
        init(_ message: String) { self.message = message }
    }

    // MARK: JSON in, JSON out

    /// Runs one request and always returns a JSON reply, never throws.
    func run(_ requestText: String) -> String {
        let reply: [String: Any]
        do {
            guard let data = requestText.data(using: .utf8),
                  let request = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw Failure("The request must be a JSON object, like {\"action\": \"list\"}.")
            }
            reply = try handle(request).merging(["ok": true]) { mine, _ in mine }
        } catch {
            reply = ["ok": false, "error": error.localizedDescription]
        }
        return Self.json(reply)
    }

    private func handle(_ request: [String: Any]) throws -> [String: Any] {
        let action = (request["action"] as? String ?? "").lowercased()
        switch action {
        case "help", "":
            return ["actions": Self.help]
        case "list":
            let stage = try (request["stage"] as? String).map(Self.stage(named:))
            let pieces = try list(stage: stage, search: request["search"] as? String, glaze: request["glaze"] as? String)
            return ["pieces": pieces.map(summary)]
        case "get":
            return ["piece": detail(try piece(request))]
        case "create":
            let piece = try create(
                title: request["title"] as? String ?? "",
                notes: request["notes"] as? String,
                link: request["link"] as? String,
                stage: try (request["stage"] as? String).map(Self.stage(named:)) ?? .idea,
                glazes: try Self.glazes(request["glazes"]) ?? []
            )
            return ["piece": detail(piece)]
        case "update":
            let piece = try piece(request)
            try update(piece,
                       title: request["title"] as? String,
                       notes: request["notes"] as? String,
                       appendNote: request["appendNote"] as? String,
                       link: request["link"] as? String,
                       stage: try (request["stage"] as? String).map(Self.stage(named:)),
                       glazes: try Self.glazes(request["glazes"]),
                       addGlazes: try Self.glazes(request["addGlazes"]))
            return ["piece": detail(piece)]
        case "addphoto":
            let piece = try piece(request)
            guard let base64 = request["imageBase64"] as? String,
                  let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters) else {
                throw Failure("addPhoto needs imageBase64: the image file, base64-encoded.")
            }
            let stage = try (request["stage"] as? String).map(Self.stage(named:))
            try addPhoto(data, to: piece, stage: stage)
            return ["piece": detail(piece)]
        case "photo":
            let piece = try piece(request)
            let photos = piece.sortedPhotos
            let index = request["index"] as? Int ?? 0
            guard photos.indices.contains(index) else {
                throw Failure("This piece has \(photos.count) photo(s); index \(index) is out of range (0 is the newest).")
            }
            let full = (request["size"] as? String)?.lowercased() == "full"
            guard let data = full ? photos[index].imageData : (photos[index].thumbnail ?? photos[index].imageData) else {
                throw Failure("That photo has no image data on this device yet (it may still be syncing).")
            }
            return ["index": index, "stage": photos[index].stage.rawValue,
                    "addedAt": Self.date(photos[index].addedAt), "jpegBase64": data.base64EncodedString()]
        default:
            throw Failure("Unknown action \"\(action)\". Try {\"action\": \"help\"}.")
        }
    }

    static let help: [String: String] = [
        "list": "Pieces, most recently changed first. Optional: stage, search (matches title, notes and glazes), glaze (exact glaze name).",
        "get": "One piece with its notes, link, stage dates and photos (newest first). Needs id.",
        "create": "A new piece. Optional: title, notes, link, stage (default idea), glazes (list of names).",
        "update": "Change a piece. Needs id. Optional: title, notes (replaces), appendNote (adds a line), link (\"\" removes it), stage, glazes (list, replaces), addGlazes (list, adds).",
        "addPhoto": "Add a photo. Needs id and imageBase64. Optional: stage (default the piece's stage).",
        "photo": "A photo as base64 JPEG. Needs id. Optional: index (0 = newest), size (thumb or full, default thumb).",
        "stages": "idea, leatherHard, greenware, bisqueware, finished",
    ]

    // MARK: The actions themselves (also used by the Shortcuts actions)

    func list(stage: Stage? = nil, search: String? = nil, glaze: String? = nil) throws -> [Piece] {
        let all = try context.fetch(FetchDescriptor<Piece>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))
        let query = search?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return all.filter { piece in
            (stage == nil || piece.stage == stage)
                && (glaze == nil || piece.usesGlaze(glaze!))
                && (query.isEmpty
                    || piece.title.localizedCaseInsensitiveContains(query)
                    || piece.notes.localizedCaseInsensitiveContains(query)
                    || piece.glazes.contains { $0.localizedCaseInsensitiveContains(query) })
        }
    }

    func create(title: String, notes: String? = nil, link: String? = nil, stage: Stage = .idea,
                glazes: [String] = []) throws -> Piece {
        let piece = Piece(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                          notes: notes ?? "",
                          inspirationURL: try link.flatMap(Self.webLink),
                          stage: stage)
        piece.glazes = glazes
        if stage != .idea {
            // A piece created further along still records when it was an idea.
            piece.setReachedDate(.now, for: .idea)
        }
        context.insert(piece)
        try context.save()
        return piece
    }

    func update(_ piece: Piece, title: String? = nil, notes: String? = nil, appendNote: String? = nil,
                link: String? = nil, stage: Stage? = nil, glazes: [String]? = nil, addGlazes: [String]? = nil) throws {
        if let title { piece.title = title.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let notes { piece.notes = notes }
        if let appendNote, !appendNote.isEmpty {
            piece.notes += (piece.notes.isEmpty ? "" : "\n") + appendNote
        }
        if let link {
            piece.inspirationURL = link.isEmpty ? nil : try Self.webLink(link)
        }
        if let stage { piece.stage = stage }
        if let glazes { piece.glazes = glazes }
        if let addGlazes { piece.glazes += addGlazes }
        piece.updatedAt = .now
        try context.save()
    }

    func addPhoto(_ data: Data, to piece: Piece, stage: Stage? = nil) throws {
        guard ImageTools.jpeg(from: data, maxPixelSize: 64) != nil else {
            throw Failure("That isn't an image the app can read.")
        }
        guard piece.addPhoto(data, stage: stage ?? piece.stage) else {
            throw Failure("This piece already has that photo.")
        }
        try context.save()
    }

    // MARK: Finding pieces by id

    /// A piece's id: its SwiftData identifier, as base64 JSON. Stable across launches and devices.
    static func id(of piece: Piece) -> String {
        (try? JSONEncoder().encode(piece.persistentModelID))?.base64EncodedString() ?? ""
    }

    func piece(id: String) throws -> Piece {
        guard let data = Data(base64Encoded: id),
              let identifier = try? JSONDecoder().decode(PersistentIdentifier.self, from: data) else {
            throw Failure("\"\(id)\" isn't a piece id. Use an id from list.")
        }
        var descriptor = FetchDescriptor<Piece>(predicate: #Predicate { $0.persistentModelID == identifier })
        descriptor.fetchLimit = 1
        guard let piece = try context.fetch(descriptor).first else {
            throw Failure("No piece with that id. It may have been deleted.")
        }
        return piece
    }

    private func piece(_ request: [String: Any]) throws -> Piece {
        guard let id = request["id"] as? String else { throw Failure("This action needs a piece id.") }
        return try piece(id: id)
    }

    // MARK: Replies

    func summary(_ piece: Piece) -> [String: Any] {
        [
            "id": Self.id(of: piece),
            "title": piece.displayTitle,
            "stage": piece.stage.rawValue,
            "glazes": piece.glazes,
            "photoCount": piece.photos?.count ?? 0,
            "createdAt": Self.date(piece.createdAt),
            "updatedAt": Self.date(piece.updatedAt),
        ]
    }

    func detail(_ piece: Piece) -> [String: Any] {
        var reply = summary(piece)
        reply["notes"] = piece.notes
        reply["link"] = piece.inspirationURL?.absoluteString ?? NSNull()
        var reached: [String: String] = [:]
        for stage in Stage.allCases {
            if let date = piece.reachedDate(for: stage) { reached[stage.rawValue] = Self.date(date) }
        }
        reply["stageReachedAt"] = reached
        reply["photos"] = piece.sortedPhotos.enumerated().map { index, photo in
            ["index": index, "stage": photo.stage.rawValue, "addedAt": Self.date(photo.addedAt)] as [String: Any]
        }
        return reply
    }

    // MARK: Helpers

    static func stage(named name: String) throws -> Stage {
        let wanted = name.lowercased().filter(\.isLetter)
        if let stage = Stage.allCases.first(where: { $0.rawValue.lowercased() == wanted || $0.name.lowercased().filter(\.isLetter) == wanted }) {
            return stage
        }
        throw Failure("Unknown stage \"\(name)\". Stages: idea, leatherHard, greenware, bisqueware, finished.")
    }

    /// Glaze names from a request: a list of strings, or one comma-separated string.
    static func glazes(_ value: Any?) throws -> [String]? {
        switch value {
        case nil: return nil
        case let list as [String]: return list
        case let text as String: return text.split(separator: ",").map(String.init)
        default: throw Failure("glazes must be a list of names, like [\"Celadon\", \"Tenmoku\"].")
        }
    }

    static func webLink(_ text: String) throws -> URL {
        guard let url = URL.fromUserInput(text) else { throw Failure("\"\(text)\" isn't a web link.") }
        return url
    }

    static func date(_ date: Date) -> String {
        date.formatted(.iso8601)
    }

    static func json(_ object: Any) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}
