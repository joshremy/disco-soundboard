import SwiftUI
import AppKit

/// The main window: one app-drawn bar across the top (the system title bar is hidden),
/// then Library | board | Editor side by side.
struct ContentView: View {
    @Environment(DiscoController.self) private var controller
    @State private var dropTargeted = false

    var body: some View {
        @Bindable var settings = controller.settings
        @Bindable var model = controller

        GeometryReader { geo in
            VStack(spacing: 0) {
                // The bar sits where the title bar was; matching its height keeps the
                // window's close / minimise / zoom buttons centred in it.
                AppTopBar(height: max(34, geo.safeAreaInsets.top))
                Divider()
                HStack(spacing: 0) {
                    if settings.showLibrary {
                        SidebarView()
                            .frame(width: settings.libraryWidth)
                            .transition(.move(edge: .leading))
                        PanelDivider(width: $settings.libraryWidth, range: 220...420, growsRight: true)
                    }
                    VStack(spacing: 0) {
                        Group {
                            switch settings.viewMode {
                            case .keyboard: KeyboardBoardView()
                            case .grid: GridBoardView()
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        Divider()
                        TransportBar()
                    }
                    .background(Theme.background)
                    if settings.showEditor {
                        PanelDivider(width: $settings.editorWidth, range: 300...460, growsRight: false)
                        SoundInspector()
                            .frame(width: settings.editorWidth)
                            .transition(.move(edge: .trailing))
                    }
                }
                .animation(.easeOut(duration: 0.18), value: settings.showLibrary)
                .animation(.easeOut(duration: 0.18), value: settings.showEditor)
            }
            .ignoresSafeArea(.container, edges: .top)
        }
        .background(Theme.panel)
        .alert(item: $model.alert) { alert in
            Alert(title: Text(alert.title), message: Text(alert.message), dismissButton: .default(Text("OK")))
        }
        .confirmationDialog(removalTitle, isPresented: removalBinding, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                switch controller.pendingRemoval {
                case .button(let id): controller.remove(id)
                case .libraryItem(let id): controller.removeLibraryItem(id)
                case nil: break
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(removalMessage)
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            DropSupport.handle(providers, sound: { _ in }, files: { urls in controller.importFiles(urls) })
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .modifier(ProfileDialogs())
        .background(WindowAccessor { window in controller.mainWindow = window })
        .task {
            // Start with keyboard focus on the board, not a text field.
            try? await Task.sleep(for: .milliseconds(300))
            controller.focusBoard()
        }
        .preferredColorScheme(.dark)
    }

    private var removalTitle: String {
        switch controller.pendingRemoval {
        case .button(let id):
            guard let sound = controller.library.sound(id: id) else { return "Remove button?" }
            return "Remove the “\(sound.name)” button?"
        case .libraryItem(let id):
            guard let item = controller.library.item(id: id) else { return "Remove from Library?" }
            return "Remove “\(item.name)” from the Library?"
        case nil:
            return ""
        }
    }

    private var removalMessage: String {
        switch controller.pendingRemoval {
        case .button:
            return "Only this key / pad is removed. The sound stays in your Library. You can undo this with ⌘Z."
        case .libraryItem(let id):
            let count = controller.library.sounds(using: id).count
            let buttons = count == 0 ? "" : count == 1 ? " and the 1 button that uses it" : " and the \(count) buttons that use it"
            var message = "The sound\(buttons) will be removed. You can undo this with ⌘Z until you quit Disco or open another profile. Your original file isn't touched."
            let others = controller.library.otherProfilesUsing(id)
            if !others.isEmpty {
                let list = others.map { "“\($0.name)” (\($0.count))" }.joined(separator: ", ")
                message += "\n\nIt's also on buttons in other profiles: \(list). Those buttons are removed too."
            }
            return message
        case nil:
            return ""
        }
    }

    private var removalBinding: Binding<Bool> {
        Binding(get: { controller.pendingRemoval != nil },
                set: { if !$0 { controller.pendingRemoval = nil } })
    }
}

// MARK: - Top bar

/// Disco's single top bar: the Library button and Add Sounds on the left (after the window
/// buttons), Keyboard / Grid toggle in the middle, the editor button on the right.
/// Drawn by the app rather than the system toolbar, so macOS can never hide or fold these
/// away. Empty areas drag the window like a normal title bar.
struct AppTopBar: View {
    var height: CGFloat = 34
    @Environment(DiscoController.self) private var controller

    /// Room for the close / minimise / zoom buttons.
    private let windowButtonsWidth: CGFloat = 74

    var body: some View {
        @Bindable var settings = controller.settings
        // Equal flexible space either side keeps the toggle exactly centred in the window;
        // buttons drop their text if their side gets too narrow.
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: windowButtonsWidth, height: 1)
                ViewThatFits(in: .horizontal) {
                    leftActions(showText: true)
                    leftActions(showText: false)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)

            LayoutToggle(selection: $settings.viewMode)
                .padding(.horizontal, 12)

            ViewThatFits(in: .horizontal) {
                rightActions(showText: true)
                rightActions(showText: false)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .frame(height: height)
        .background {
            ZStack {
                Theme.panel
                WindowDragArea()
            }
        }
    }

    private func leftActions(showText: Bool) -> some View {
        HStack(spacing: 8) {
            Button {
                controller.toggleLibrary()
            } label: {
                label(controller.settings.showLibrary ? "Hide Library" : "Show Library", "sidebar.leading", showText)
            }
            .help("Show or hide the library (⌃⌘S)")
            Button {
                controller.presentImporter()
            } label: {
                label("Add Sounds", "plus", showText)
            }
            .help("Add audio files or folders (⌘O)")
            if controller.importsInProgress > 0 {
                ProgressView()
                    .controlSize(.small)
                    .help("Adding \(controller.importsInProgress) sound(s)…")
            }
        }
        .buttonStyle(TopBarButtonStyle())
        .fixedSize()
    }

    private func rightActions(showText: Bool) -> some View {
        HStack(spacing: 8) {
            ProfileButton(showText: showText)
            Button {
                controller.toggleEditor()
            } label: {
                label(controller.settings.showEditor ? "Hide Editor" : "Show Editor", "sidebar.trailing", showText)
            }
            .buttonStyle(TopBarButtonStyle())
            .help("Show or hide the sound editor (⌘E)")
        }
        .fixedSize()
    }

    @ViewBuilder
    private func label(_ title: String, _ symbol: String, _ showText: Bool) -> some View {
        if showText {
            Label(title, systemImage: symbol)
        } else {
            Image(systemName: symbol).accessibilityLabel(title)
        }
    }
}

/// Keyboard / Grid switch drawn as a two-segment toggle.
struct LayoutToggle: View {
    @Binding var selection: BoardViewMode

    var body: some View {
        HStack(spacing: 2) {
            segment(.keyboard, title: "Keyboard", symbol: "keyboard", shortcut: "⌘1")
            segment(.grid, title: "Grid", symbol: "square.grid.3x3.fill", shortcut: "⌘2")
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.08)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        .fixedSize()
    }

    private func segment(_ mode: BoardViewMode, title: String, symbol: String, shortcut: String) -> some View {
        let selected = selection == mode
        return Button {
            withAnimation(.easeOut(duration: 0.15)) { selection = mode }
        } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : Color.white.opacity(0.6))
                .padding(.horizontal, 12)
                .padding(.vertical, 3)
                .background(Capsule().fill(selected ? Theme.accent.opacity(0.85) : Color.clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("\(title) layout (\(shortcut))")
    }
}

struct TopBarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.18 : 0.09)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            .contentShape(Capsule())
    }
}

// MARK: - Window chrome helpers

/// Lets empty parts of the top bar move the window, and double-click to zoom/minimise
/// (following the user's System Settings choice), like a real title bar.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 {
                switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize" {
                case "Minimize": window.miniaturize(nil)
                case "None": break
                default: window.zoom(nil)
                }
            } else {
                window.performDrag(with: event)
            }
        }
    }
}

/// A 1-pt divider between panels with a wider invisible grab area for resizing.
struct PanelDivider: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    /// True for a panel on the left (dragging right makes it wider).
    let growsRight: Bool
    @State private var startWidth: Double?
    @State private var hovering = false

    var body: some View {
        ZStack {
            Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1)
            Color.clear
                .frame(width: 7)
                .contentShape(Rectangle())
                .onHover { inside in
                    guard inside != hovering else { return }
                    hovering = inside
                    if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                }
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { value in
                            let start = startWidth ?? width
                            if startWidth == nil { startWidth = width }
                            let delta = growsRight ? value.translation.width : -value.translation.width
                            width = min(range.upperBound, max(range.lowerBound, start + delta))
                        }
                        .onEnded { _ in startWidth = nil }
                )
        }
        .frame(width: 1)
        .zIndex(1)
    }
}
