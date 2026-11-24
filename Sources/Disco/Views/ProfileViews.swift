import SwiftUI

/// The top bar's profile button: shows the open profile and opens the profile list.
struct ProfileButton: View {
    var showText: Bool
    @Environment(DiscoController.self) private var controller
    @State private var showing = false

    var body: some View {
        let name = controller.library.activeProfile
        Button {
            controller.library.refreshProfileNames()
            showing.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "rectangle.stack")
                if showText {
                    Text(name)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 170)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .opacity(0.7)
                }
            }
            .accessibilityLabel("Profile: \(name)")
        }
        .buttonStyle(TopBarButtonStyle())
        .help("Profile “\(name)” — switch, save or manage profiles")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            ProfilesPopover(dismiss: { showing = false })
                .environment(controller)
                .preferredColorScheme(.dark)
        }
    }
}

/// Every profile (click one to open it) and the profile actions.
struct ProfilesPopover: View {
    var dismiss: () -> Void
    @Environment(DiscoController.self) private var controller

    var body: some View {
        let library = controller.library
        let names = library.profileNames
        let active = library.activeProfile
        VStack(alignment: .leading, spacing: 0) {
            Text("PROFILES")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 4)
            Group {
                if names.count > 8 {
                    ScrollView { profileList(names, active: active) }.frame(height: 8 * 30)
                } else {
                    profileList(names, active: active)
                }
            }
            Divider().padding(.vertical, 6)
            row("New Profile…", "plus.rectangle.on.rectangle") { perform { controller.beginProfilePrompt(.new) } }
            row("Save Profile As…", "square.and.arrow.down.on.square") { perform { controller.beginProfilePrompt(.saveAs) } }
            row("Rename “\(active)”…", "pencil") { perform { controller.beginProfilePrompt(.rename(active)) } }
            row("Delete “\(active)”…", "trash", tint: Theme.stop) { perform { controller.requestProfileDeletion(active) } }
                .disabled(names.count < 2)
            Divider().padding(.vertical, 6)
            row("Import Profile…", "square.and.arrow.down") { perform { controller.presentProfileImporter() } }
            row("Export “\(active)”…", "square.and.arrow.up") { perform { controller.presentProfileExporter(active) } }
            row("Show in Finder", "folder") { perform { controller.revealProfiles() } }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 8)
        .frame(width: 270)
    }

    private func profileList(_ names: [String], active: String) -> some View {
        VStack(spacing: 1) {
            ForEach(Array(names.enumerated()), id: \.element) { index, name in
                ProfileRow(name: name, active: name == active, shortcut: index < 9 ? "⌥⌘\(index + 1)" : nil) {
                    controller.switchProfile(name)
                    dismiss()
                }
            }
        }
    }

    private func row(_ title: String, _ symbol: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(PopoverRowStyle(tint: tint))
    }

    /// Closes the popover, then acts (so prompts and panels open over the window).
    private func perform(_ action: @escaping () -> Void) {
        dismiss()
        Task { @MainActor in action() }
    }
}

private struct ProfileRow: View {
    let name: String
    let active: Bool
    let shortcut: String?
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .opacity(active ? 1 : 0)
                    .frame(width: 12)
                Text(name)
                    .fontWeight(active ? .semibold : .regular)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(PopoverRowStyle(tint: nil))
        .help(active ? "The open profile" : "Open “\(name)”")
    }
}

/// A full-width row that highlights on hover, like a menu item.
struct PopoverRowStyle: ButtonStyle {
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        PopoverRow(configuration: configuration, tint: tint)
    }

    private struct PopoverRow: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color?
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(.system(size: 13))
                .foregroundStyle(tint ?? Color.primary)
                .opacity(enabled ? 1 : 0.4)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.white.opacity(configuration.isPressed ? 0.16 : (hovering && enabled ? 0.09 : 0)))
                )
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

/// The profile name prompt (new / save as / rename) and the delete confirmation.
struct ProfileDialogs: ViewModifier {
    @Environment(DiscoController.self) private var controller

    func body(content: Content) -> some View {
        @Bindable var model = controller
        content
            .alert(controller.profilePrompt?.title ?? "", isPresented: promptShown, presenting: controller.profilePrompt) { prompt in
                TextField("Profile name", text: $model.profileNameDraft)
                Button(prompt.actionTitle) { controller.submitProfilePrompt(prompt) }
                Button("Cancel", role: .cancel) { controller.profilePrompt = nil }
            } message: { prompt in
                Text(prompt.message)
            }
            .confirmationDialog(deletionTitle, isPresented: deletionShown, titleVisibility: .visible,
                                presenting: controller.pendingProfileDeletion) { name in
                Button("Delete Profile", role: .destructive) { controller.deleteProfile(name) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Its buttons and their settings go to the Trash, so you can get the file back from there. Library sounds stay in the Library.")
            }
    }

    private var deletionTitle: String {
        controller.pendingProfileDeletion.map { "Delete the “\($0)” profile?" } ?? ""
    }

    private var promptShown: Binding<Bool> {
        Binding(get: { controller.profilePrompt != nil }, set: { if !$0 { controller.profilePrompt = nil } })
    }

    private var deletionShown: Binding<Bool> {
        Binding(get: { controller.pendingProfileDeletion != nil }, set: { if !$0 { controller.pendingProfileDeletion = nil } })
    }
}
