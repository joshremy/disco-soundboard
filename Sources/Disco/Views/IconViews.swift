import SwiftUI
import AppKit

/// Draws a button's icon: an emoji as-is, or a Material Symbol in the given colour.
struct ButtonIconView: View {
    let icon: ButtonIcon
    var size: CGFloat
    var color: Color = .white

    var body: some View {
        switch icon {
        case .emoji(let emoji):
            Text(emoji)
                .font(.system(size: size * 0.92))
                .lineLimit(1)
                .fixedSize()
        case .material(let name):
            if let glyph = MaterialIcons.glyph(name) {
                Text(glyph)
                    .font(MaterialIcons.font(size: size))
                    .foregroundStyle(color)
                    .fixedSize()
            }
        }
    }
}

/// The square "icon well" in the editor header: shows the icon (or a +) and opens the picker.
struct IconWell: View {
    @Binding var icon: ButtonIcon?
    var tint: Color
    @State private var showingPicker = false

    var body: some View {
        Button {
            showingPicker = true
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(tint.opacity(icon == nil ? 0.18 : 0.85))
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(icon == nil ? 0.25 : 0.0), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                if let icon {
                    ButtonIconView(icon: icon, size: 22, color: .white)
                } else {
                    Image(systemName: "face.smiling").font(.system(size: 15)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 38, height: 38)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(icon == nil ? "Add an icon" : "Change the icon")
        .popover(isPresented: $showingPicker, arrowEdge: .bottom) {
            IconPicker(icon: $icon, tint: tint, dismiss: { showingPicker = false })
        }
    }
}

/// Choose a Material Symbol or an Apple emoji. One search box covers both tabs, so a search
/// carries over when you switch.
struct IconPicker: View {
    @Binding var icon: ButtonIcon?
    var tint: Color
    var dismiss: () -> Void

    private enum Source: String, CaseIterable { case material = "Material Icons", emoji = "Emoji" }
    @State private var source: Source = .material
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private let columns = Array(repeating: GridItem(.fixed(38), spacing: 4), count: 8)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Source", selection: $source) {
                ForEach(Source.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(source == .material ? "Search Material icons" : "Search emoji (or paste one)", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onChange(of: query) { _, value in takePastedEmoji(value) }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                        .help("Clear search")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.07)))

            switch source {
            case .material: materialTab
            case .emoji: emojiTab
            }

            Divider()
            HStack {
                Button("Remove Icon") {
                    icon = nil
                    dismiss()
                }
                .disabled(icon == nil)
                if source == .emoji {
                    Button("Skin Tones & More…") {
                        // Opens the Mac's Emoji & Symbols viewer; the chosen emoji lands in
                        // the search box and becomes the icon.
                        searchFocused = true
                        DispatchQueue.main.async { NSApp.orderFrontCharacterPalette(nil) }
                    }
                    .help("Open the Emoji & Symbols viewer for skin tones and anything else")
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.small)
        }
        .padding(12)
        .frame(width: 356, height: 460)
        .onAppear {
            if case .emoji = icon { source = .emoji }
            searchFocused = true
        }
    }

    /// An emoji typed, pasted or inserted from the viewer becomes the icon.
    private func takePastedEmoji(_ value: String) {
        guard let emoji = value.last(where: \.isEmojiCharacter) else { return }
        icon = .emoji(String(emoji))
        source = .emoji
        query = String(value.filter { !$0.isEmojiCharacter })
    }

    // MARK: Material

    @ViewBuilder
    private var materialTab: some View {
        let names = MaterialIcons.search(query)
        if !MaterialIcons.isAvailable {
            Text("The Material icon font isn't installed in this copy of Disco.")
                .font(.caption).foregroundStyle(.orange)
        }
        Text(query.isEmpty ? "Suggestions — search for any of \(MaterialIcons.allNames.count.formatted()) icons"
                           : names.isEmpty ? "No Material icons match" : "\(names.count == 240 ? "First 240" : "\(names.count)") matches")
            .font(.caption).foregroundStyle(.secondary)
        ScrollView {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(names, id: \.self) { name in
                    iconCell(selected: icon == .material(name)) {
                        if let glyph = MaterialIcons.glyph(name) {
                            Text(glyph).font(MaterialIcons.font(size: 22))
                        }
                    }
                    .onTapGesture { icon = .material(name) }
                    .help(name.replacingOccurrences(of: "_", with: " "))
                }
            }
        }
    }

    // MARK: Emoji

    @ViewBuilder
    private var emojiTab: some View {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            Text("All \(EmojiCatalog.count.formatted()) emoji")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 4, pinnedViews: [.sectionHeaders]) {
                    ForEach(EmojiCatalog.groups) { group in
                        Section {
                            ForEach(group.entries, id: \.self) { emojiCell($0) }
                        } header: {
                            Text(group.name)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 4)
                                .background(Theme.panel)
                        }
                    }
                }
            }
        } else {
            let results = EmojiCatalog.search(query)
            Text(results.isEmpty ? "No emoji match" : "\(results.count) matches")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(results, id: \.self) { emojiCell($0) }
                }
            }
        }
    }

    private func emojiCell(_ entry: EmojiCatalog.Entry) -> some View {
        iconCell(selected: icon == .emoji(entry.emoji)) {
            Text(entry.emoji).font(.system(size: 22))
        }
        .onTapGesture { icon = .emoji(entry.emoji) }
        .help(entry.name)
    }

    private func iconCell<Content: View>(selected: Bool, @ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(width: 38, height: 38)
            .background(RoundedRectangle(cornerRadius: 7).fill(selected ? tint.opacity(0.8) : Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(selected ? Color.white : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
    }
}

extension Character {
    /// True for characters drawn as emoji (not plain digits or # that are technically emoji-capable).
    var isEmojiCharacter: Bool {
        guard let first = unicodeScalars.first else { return false }
        return first.properties.isEmojiPresentation || (unicodeScalars.count > 1 && first.properties.isEmoji)
    }
}
