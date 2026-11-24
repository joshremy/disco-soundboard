import SwiftUI

/// The Library panel on the left: every audio file Disco holds (its own copies).
/// Drag a Library sound onto a key or pad to add a button for it — the same sound can be
/// on as many keys and pads as you like, each with its own settings.
struct SidebarView: View {
    @Environment(DiscoController.self) private var controller
    @State private var search = ""

    var body: some View {
        let library = controller.library
        let items = filteredItems

        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Library").font(.system(size: 15, weight: .semibold))
                Text("\(library.items.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    controller.presentImporter()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .help("Add sounds (⌘O)")
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            SearchField(text: $search)
                .padding(.horizontal, 10)
                .padding(.bottom, 6)

            List(selection: selectionBinding) {
                ForEach(items) { item in
                    LibraryRow(item: item)
                        .tag(item.id)
                        .contentShape(Rectangle())
                        .libraryDrag(item.id)
                        // The drag handler swallows clicks on the row's content, so the
                        // list never sees them — select / open the row ourselves.
                        .simultaneousGesture(TapGesture().onEnded { selectFromLibrary(item.id) })
                        .simultaneousGesture(TapGesture(count: 2).onEnded { controller.editLibraryItem(item.id) })
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .contextMenu(forSelectionType: UUID.self) { ids in
                if let id = ids.first, let item = library.item(id: id) {
                    LibraryItemMenuItems(item: item)
                }
            } primaryAction: { ids in
                if let id = ids.first { controller.editLibraryItem(id) }
            }
            .overlay {
                if library.items.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "music.note.list").font(.system(size: 30)).foregroundStyle(.tertiary)
                        Text("No sounds yet").font(.headline)
                        Text("Drag audio files or folders anywhere into the window, or click Add Sounds.")
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("Add Sounds…") { controller.presentImporter() }
                    }
                    .padding(24)
                } else if items.isEmpty {
                    Text("No matches").foregroundStyle(.secondary)
                }
            }

            Text("Drag a sound onto keys or pads to add buttons")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
        .background(Theme.panel)
    }

    private var filteredItems: [LibraryItem] {
        let all = controller.library.sortedItems
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    private var selectionBinding: Binding<UUID?> {
        Binding(get: { controller.selectedLibraryID },
                set: { selectFromLibrary($0) })
    }

    /// Clicking a Library sound selects it, and the editor shows it and its buttons.
    private func selectFromLibrary(_ id: UUID?) {
        controller.selectLibraryItem(id)
    }
}

private struct SearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search", text: $text)
                .textFieldStyle(.plain)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear search")
            }
        }
        .font(.callout)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.white.opacity(0.08)))
    }
}

private struct LibraryRow: View {
    let item: LibraryItem
    @Environment(DiscoController.self) private var controller

    var body: some View {
        let previewing = controller.isPlaying(item.id)
        let buttons = controller.library.sounds(using: item.id)
        HStack(spacing: 8) {
            Button {
                controller.toggleLibraryPreview(item.id)
            } label: {
                ZStack {
                    Circle().fill(Color.white.opacity(0.12))
                    Image(systemName: previewing ? "stop.fill" : "play.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help(previewing ? "Stop preview" : "Preview the original sound")

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).lineLimit(1)
                HStack(spacing: 4) {
                    Text(TimeFormat.short(item.duration))
                    Text("·")
                    Text(buttons.isEmpty ? "not placed" : buttons.count == 1 ? "1 button" : "\(buttons.count) buttons")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if controller.isLibraryItemPlaying(item.id) { PlayingIndicator().font(.caption) }
            HStack(spacing: 2) {
                ForEach(buttons.prefix(4)) { button in
                    Circle().fill(button.color.color).frame(width: 7, height: 7)
                }
            }
            .help(buttons.map { "\($0.name) — \($0.locationDescription)" }.joined(separator: "\n"))
        }
        .padding(.vertical, 2)
    }
}
