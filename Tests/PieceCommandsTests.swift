import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import Testing
@testable import PottersStages

/// The JSON command channel that Shortcuts (and Claude, via `shortcuts run`) use.
@MainActor
final class PieceCommandsTests {
    private var containers: [ModelContainer] = []

    private func makeCommands() -> PieceCommands {
        let container = Store.makeContainer(inMemory: true)
        containers.append(container)
        return PieceCommands(context: container.mainContext)
    }

    private func run(_ commands: PieceCommands, _ request: [String: Any]) throws -> [String: Any] {
        let text = String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self)
        let reply = commands.run(text)
        return try #require(JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])
    }

    /// A tiny real JPEG, so addPhoto has something it can decode.
    private func sampleJPEG(gray: CGFloat) throws -> Data {
        let context = try #require(CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: gray, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        context.setFillColor(gray: 1 - gray, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 16, height: 32))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test func createListGetUpdate() throws {
        let commands = makeCommands()
        let created = try run(commands, ["action": "create", "title": "Butter dish", "stage": "Leather Hard", "link": "instagram.com/p/abc"])
        #expect(created["ok"] as? Bool == true)
        let piece = try #require(created["piece"] as? [String: Any])
        let id = try #require(piece["id"] as? String)
        #expect(piece["stage"] as? String == "leatherHard")
        #expect(piece["link"] as? String == "https://instagram.com/p/abc")

        _ = try run(commands, ["action": "create", "title": "Mug"])
        let all = try run(commands, ["action": "list"])
        #expect((all["pieces"] as? [Any])?.count == 2)
        let leather = try run(commands, ["action": "list", "stage": "leatherHard"])
        #expect((leather["pieces"] as? [[String: Any]])?.map { $0["title"] as? String } == ["Butter dish"])
        let search = try run(commands, ["action": "list", "search": "mug"])
        #expect((search["pieces"] as? [[String: Any]])?.map { $0["title"] as? String } == ["Mug"])

        let updated = try run(commands, ["action": "update", "id": id, "stage": "bisqueware", "appendNote": "Trimmed foot", "link": ""])
        let after = try #require(updated["piece"] as? [String: Any])
        #expect(after["stage"] as? String == "bisqueware")
        #expect(after["notes"] as? String == "Trimmed foot")
        #expect(after["link"] is NSNull)
        let reached = try #require(after["stageReachedAt"] as? [String: String])
        #expect(reached["bisqueware"] != nil)

        let fetched = try run(commands, ["action": "get", "id": id])
        #expect((fetched["piece"] as? [String: Any])?["title"] as? String == "Butter dish")
    }

    @Test func photosComeBackNewestFirst() throws {
        let commands = makeCommands()
        let created = try run(commands, ["action": "create", "title": "Vase"])
        let id = try #require((created["piece"] as? [String: Any])?["id"] as? String)

        _ = try run(commands, ["action": "addPhoto", "id": id, "imageBase64": try sampleJPEG(gray: 0.1).base64EncodedString(), "stage": "idea"])
        let second = try run(commands, ["action": "addPhoto", "id": id, "imageBase64": try sampleJPEG(gray: 0.9).base64EncodedString(), "stage": "greenware"])
        let piece = try #require(second["piece"] as? [String: Any])
        let photos = try #require(piece["photos"] as? [[String: Any]])
        #expect(photos.map { $0["stage"] as? String } == ["greenware", "idea"])
        #expect(piece["stage"] as? String == "greenware")  // a photo pulls the piece forward

        let photo = try run(commands, ["action": "photo", "id": id, "index": 0])
        #expect(Data(base64Encoded: photo["jpegBase64"] as? String ?? "")?.isEmpty == false)
    }

    @Test func badRequestsExplainThemselves() throws {
        let commands = makeCommands()
        #expect(commands.run("not json").contains("\"ok\" : false"))
        let unknown = try run(commands, ["action": "explode"])
        #expect(unknown["ok"] as? Bool == false)
        let badID = try run(commands, ["action": "get", "id": "nope"])
        #expect((badID["error"] as? String)?.contains("isn't a piece id") == true)
        let badStage = try run(commands, ["action": "create", "title": "X", "stage": "raku"])
        #expect((badStage["error"] as? String)?.contains("Unknown stage") == true)
        let help = try run(commands, ["action": "help"])
        #expect(help["actions"] != nil)
    }

    @Test func glazesCanBeSetAddedAndFiltered() throws {
        let commands = makeCommands()
        let made = try run(commands, ["action": "create", "title": "Bowl", "stage": "finished", "glazes": ["Celadon"]])
        let id = try #require((made["piece"] as? [String: Any])?["id"] as? String)
        _ = try run(commands, ["action": "create", "title": "Mug", "stage": "finished"])

        let updated = try run(commands, ["action": "update", "id": id, "addGlazes": ["Tenmoku", "celadon"]])
        #expect((updated["piece"] as? [String: Any])?["glazes"] as? [String] == ["Celadon", "Tenmoku"])

        let filtered = try run(commands, ["action": "list", "glaze": "tenmoku"])
        #expect((filtered["pieces"] as? [[String: Any]])?.map { $0["title"] as? String } == ["Bowl"])

        let searched = try run(commands, ["action": "list", "search": "cela"])
        #expect((searched["pieces"] as? [[String: Any]])?.count == 1)
    }
}
