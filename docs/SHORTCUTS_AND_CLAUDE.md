# Shortcuts, Siri and Claude

The app offers Shortcuts actions (`App/AppActions.swift`), so pieces can be read and changed
without going through the app's screens. Nothing here deletes a piece or a photo.

## Actions

| Action | What it does |
|---|---|
| List Pieces | Pieces, most recently changed first; optional stage and search |
| Set Piece Stage | Moves a piece to a stage |
| Add Photo to Piece | Adds an image, tagged with the piece's stage unless one is picked |
| Create Piece | New piece with a title, stage and optional notes |
| Add Note to Piece | Adds a line to a piece's notes |
| Run Potter's Stages Command | One JSON request in, one JSON reply out (below) |

Siri phrases include "List my pieces in Potter's Stages", "Move a piece in Potter's Stages",
"New piece in Potter's Stages" and "Add a note in Potter's Stages".

## How Claude talks to the app (Mac)

**One-time setup:** in the Shortcuts app on the Mac, make a shortcut named exactly
**Potters Stages Command** with a single action, **Run Potter's Stages Command**, with its
Request set to **Shortcut Input**. In the shortcut's details, turn on "Use as Quick Action"
or set it to receive Text input, so it accepts input from the command line.

Then Claude (or any script) runs:

```sh
echo '{"action": "list"}' > /tmp/req.json
shortcuts run "Potters Stages Command" --input-path /tmp/req.json --output-path /tmp/reply.json
cat /tmp/reply.json
```

### Requests

Every reply has `"ok": true` or `"ok": false` with an `"error"`. Pieces are named by the
`id` that `list` returns. Stages: `idea`, `leatherHard`, `greenware`, `bisqueware`, `finished`.

| Request | Notes |
|---|---|
| `{"action": "help"}` | Lists the actions |
| `{"action": "list", "stage": "greenware", "search": "mug", "glaze": "Celadon"}` | All filters optional; search also matches glazes |
| `{"action": "get", "id": "…"}` | Notes, link, stage dates, photos (newest first) |
| `{"action": "create", "title": "Mug", "stage": "idea", "notes": "…", "link": "…", "glazes": ["Celadon"]}` | Only title matters; rest optional |
| `{"action": "update", "id": "…", "stage": "…", "title": "…", "notes": "…", "appendNote": "…", "link": "…", "glazes": […], "addGlazes": […]}` | Send only what changes; `"link": ""` removes the link; `glazes` replaces the list, `addGlazes` adds to it |
| `{"action": "addPhoto", "id": "…", "imageBase64": "…", "stage": "…"}` | Any image format; duplicates are refused |
| `{"action": "photo", "id": "…", "index": 0, "size": "thumb"}` | Base64 JPEG; index 0 is the newest, size `thumb` or `full` |

The actions run inside the app, against the same iCloud-synced database as its windows,
so changes show up on the iPhone like any other edit.
