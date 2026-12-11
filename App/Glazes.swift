import SwiftData
import SwiftUI

extension Array where Element == Piece {
    /// Every glaze used on these pieces, once each (ignoring case), A to Z.
    var allGlazes: [String] {
        Piece.cleanGlazes(flatMap(\.glazes))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

/// A small capsule showing a glaze name.
struct GlazeTag: View {
    let name: String

    var body: some View {
        Label(name, systemImage: "drop.fill")
            .font(.caption.weight(.medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.purple.opacity(0.15), in: .capsule)
            .overlay(Capsule().strokeBorder(.purple.opacity(0.35)))
    }
}

/// Glaze tags that wrap onto as many lines as they need.
struct GlazeTags: View {
    let glazes: [String]

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(glazes, id: \.self) { GlazeTag(name: $0) }
        }
    }
}

/// A form section listing a piece's glazes, with a field to type a new one and a menu of
/// glazes already used on other pieces (so the same glaze is always spelled the same way).
struct GlazesSection: View {
    @Binding var glazes: [String]
    /// What's typed but not yet added. The editor adds it on Save too.
    @Binding var newGlaze: String

    @Query private var pieces: [Piece]

    private var suggestions: [String] {
        pieces.allGlazes.filter { name in
            !glazes.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
        }
    }

    var body: some View {
        Section {
            ForEach(glazes, id: \.self) { glaze in
                HStack {
                    Label(glaze, systemImage: "drop.fill")
                    Spacer()
                    Button("Remove \(glaze)", systemImage: "minus.circle.fill", role: .destructive) {
                        glazes.removeAll { $0 == glaze }
                    }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.red)
                    .buttonStyle(.borderless)
                }
            }
            .onDelete { glazes.remove(atOffsets: $0) }
            .onMove { glazes.move(fromOffsets: $0, toOffset: $1) }

            HStack {
                TextField("Add a glaze", text: $newGlaze)
                    .onSubmit(addTyped)
                    #if os(iOS)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    #endif
                if !newGlaze.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button("Add", systemImage: "plus.circle.fill", action: addTyped)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
            }

            if !suggestions.isEmpty {
                Menu("Used Before", systemImage: "clock.arrow.circlepath") {
                    ForEach(suggestions, id: \.self) { name in
                        Button(name) { glazes = Piece.cleanGlazes(glazes + [name]) }
                    }
                }
            }
        } header: {
            Text("Glazes")
        } footer: {
            Text("Layered glazes can each go on their own line.")
        }
    }

    private func addTyped() {
        glazes = Piece.cleanGlazes(glazes + [newGlaze])
        newGlaze = ""
    }
}

/// Toolbar menu that narrows the grid to pieces with one glaze.
struct GlazeFilterMenu: View {
    @Binding var glaze: String?
    let available: [String]

    var body: some View {
        Menu {
            Picker("Glaze", selection: $glaze) {
                Text("All Glazes").tag(String?.none)
                ForEach(available, id: \.self) { name in
                    Text(name).tag(String?.some(name))
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label(glaze ?? "Glaze", systemImage: glaze == nil ? "drop" : "drop.fill")
        }
        .accessibilityLabel(glaze.map { "Glaze filter: \($0)" } ?? "Filter by glaze")
    }
}

/// Lays views out left to right, wrapping to a new line when a row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
