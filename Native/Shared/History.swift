import SwiftUI
import SwiftData

struct History: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Note.date, order: .reverse) private var notes: [Note]
    @Binding var current: Note?
    var openNote: ((Note) -> Void)? = nil
    @State private var search = ""
    @State private var deleting: Note?
    private var matches: [Note] {
        search.isEmpty ? notes : notes.filter {
            $0.text.localizedCaseInsensitiveContains(search) ||
            $0.translatedText?.localizedCaseInsensitiveContains(search) == true
        }
    }

    var body: some View {
        NavigationStack {
            List(matches) { note in
                HStack {
                    Button {
                        if let openNote { openNote(note) }
                        else { current = note; dismiss() }
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(note.date.formatted()).font(.caption).foregroundStyle(.secondary)
                            if let translation = note.translatedText {
                                Text(translation).lineLimit(2).foregroundStyle(.secondary)
                            }
                            Text(note.text).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                        }.contentShape(Rectangle())
                    }
                    Button { deleting = note } label: {
                        Image(systemName: "trash").foregroundStyle(.secondary).frame(width: 44, height: 44)
                    }.accessibilityLabel("Delete note")
                }.buttonStyle(.plain)
            }
            .overlay {
                if matches.isEmpty {
                    ContentUnavailableView(search.isEmpty ? "No notes yet" : "No results", systemImage: "text.alignleft")
                }
            }
            .navigationTitle("History")
            .searchable(text: $search)
            #if os(macOS)
            .toolbar { Button("Done") { dismiss() } }
            #endif
            .alert("Delete this note?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { note in
                Button("Delete", role: .destructive) {
                    if current == note { current = nil }
                    context.delete(note)
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        #if os(macOS)
        .frame(width: 440, height: 500)
        #endif
    }
}
