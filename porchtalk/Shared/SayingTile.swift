import SwiftUI

/// What a widget shows for one saying or word, in each size. The widget draws it, and so does the
/// app's screenshot mode (its pretend Lock Screen), so the two always match.
struct SayingTile: View {
    enum Style { case rectangular, inline, small, medium }

    let saying: Saying?
    let label: String
    let style: Style
    var fallback = "Open Porch Talk to hear what folks say around here."

    var body: some View {
        switch style {
        case .inline: inline
        case .rectangular: rectangular
        case .small: card(size: 17, lines: 5)
        case .medium: card(size: 22, lines: 4)
        }
    }

    private var inline: Text {
        guard let saying else { return Text("Porch Talk") }
        return saying.isWord ? Text("\(saying.text): \(saying.means)") : Text(saying.display)
    }

    /// Lock Screen: a saying in up to three lines, or a word and what it means; the place underneath.
    @ViewBuilder private var rectangular: some View {
        if let saying, saying.isWord {
            VStack(alignment: .leading, spacing: 1) {
                Text(saying.text)
                    .font(.system(size: 17, weight: .bold, design: .serif))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .widgetAccentable()
                Text(saying.means)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text("\(label.uppercased()) · WORD")
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                    .opacity(0.7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(saying?.text ?? fallback)
                    .font(.system(size: 15, weight: .semibold, design: .serif))
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                    .widgetAccentable()
                Text(label.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                    .opacity(0.7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    /// Home Screen: a saying set like a quote on warm paper, or a word with its meaning.
    @ViewBuilder private func card(size: CGFloat, lines: Int) -> some View {
        if let saying, saying.isWord {
            VStack(alignment: .leading, spacing: 4) {
                Text("WORD")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(Theme.amber)
                Text(saying.text)
                    .font(.system(size: size + 6, weight: .bold, design: .serif))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                Text(saying.means)
                    .font(.system(size: size - 4))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(lines - 1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Text(label.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.amber)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("“")
                    .font(.system(size: 34, weight: .bold, design: .serif))
                    .foregroundStyle(Theme.amber)
                    .frame(height: 18, alignment: .top)
                Text(saying?.text ?? fallback)
                    .font(.system(size: size, weight: .semibold, design: .serif))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(lines)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                Text(label.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.amber)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    /// The region a saying comes from: the most local of the place's regions that says it, or the
    /// saying's own region when the place has none.
    static func label(for saying: Saying?, at place: Place) -> String {
        guard let saying else { return place.shortLabel }
        let id = place.regions.first(where: { saying.regions.contains($0) }) ?? saying.regions.first
        return id.flatMap { Library.shared.region($0)?.name } ?? place.shortLabel
    }
}
