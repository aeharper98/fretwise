import SwiftUI

/// What someone wants to suggest: a new saying, a new word, or a fix to one already in the app.
struct Suggestion: Identifiable {
    enum Kind: String, CaseIterable, Identifiable {
        case saying = "Saying", word = "Word", fix = "Fix"
        var id: String { rawValue }
    }
    let id = UUID()
    var kind: Kind
    var text = ""
    var meaning = ""
    var whereSaid = ""
    var more = ""
    var credit = ""
}

/// The "Suggest a saying" form. It doesn't send anything itself: it opens the Porch Talk issue form
/// on GitHub (.github/ISSUE_TEMPLATE/porchtalk-saying.yml) with these answers filled in, and the
/// person posts it there.
struct SuggestView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State var suggestion: Suggestion

    private static let form = "https://github.com/aeharper98/fretwise/issues/new"

    private var ready: Bool {
        !suggestion.text.trimmingCharacters(in: .whitespaces).isEmpty
            && (suggestion.kind == .fix || !suggestion.meaning.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("What is it?", selection: $suggestion.kind) {
                        ForEach(Suggestion.Kind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section(suggestion.kind == .word ? "The word" : "The saying") {
                    TextField(suggestion.kind == .word ? "holler" : "God willin' and the creek don't rise",
                              text: $suggestion.text, axis: .vertical)
                }
                Section(suggestion.kind == .fix ? "What's wrong with it" : "What it means") {
                    TextField(suggestion.kind == .fix ? "The meaning is off, it's said somewhere else…" : "If all goes to plan…",
                              text: $suggestion.meaning, axis: .vertical)
                        .lineLimit(3...6)
                }
                Section("Where people say it") {
                    TextField("East Tennessee", text: $suggestion.whereSaid)
                }
                Section {
                    TextField("How to say it, an example, where it comes from", text: $suggestion.more, axis: .vertical)
                        .lineLimit(2...5)
                } header: {
                    Text("Anything else (optional)")
                }
                Section {
                    TextField("Your name", text: $suggestion.credit)
                } header: {
                    Text("Name for credit (optional)")
                } footer: {
                    Text("Next you'll see your suggestion on GitHub, where Porch Talk collects them. Posting it there takes a free GitHub account, and what you post is public. We read every one and add the ones we can confirm.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.paper)
            .navigationTitle(suggestion.kind == .fix ? "Suggest a fix" : "Suggest a \(suggestion.kind.rawValue.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Continue") {
                        if let url = issueURL { openURL(url) }
                        dismiss()
                    }
                    .disabled(!ready)
                }
            }
        }
    }

    /// The GitHub issue form, with each field filled in through the query string (issue forms
    /// read fields by their id).
    private var issueURL: URL? {
        var parts = URLComponents(string: Self.form)
        let label = suggestion.kind == .fix ? "fix" : suggestion.kind.rawValue.lowercased()
        let trimmed = suggestion.text.trimmingCharacters(in: .whitespacesAndNewlines)
        parts?.queryItems = [
            URLQueryItem(name: "template", value: "porchtalk-saying.yml"),
            URLQueryItem(name: "title", value: "Porch Talk \(label): \(trimmed)"),
            URLQueryItem(name: "saying", value: trimmed),
            URLQueryItem(name: "meaning", value: suggestion.meaning),
            URLQueryItem(name: "where", value: suggestion.whereSaid),
            URLQueryItem(name: "more", value: suggestion.more),
            URLQueryItem(name: "credit", value: suggestion.credit)
        ].filter { !($0.value ?? "").isEmpty }
        return parts?.url
    }
}
