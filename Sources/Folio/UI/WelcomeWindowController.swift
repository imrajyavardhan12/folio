import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class WelcomeWindowController: NSWindowController {
    init(onOpen: @escaping () -> Void, onOpenRecent: @escaping (URL) -> Void) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 470),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Welcome to Folio"
        window.titleVisibility = .hidden
        window.isRestorable = false
        window.contentView = NSHostingView(rootView: WelcomeView(onOpen: onOpen, onOpenRecent: onOpenRecent))
        super.init(window: window)
        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("Welcome window is created programmatically")
    }
}

private struct WelcomeView: View {
    let onOpen: () -> Void
    let onOpenRecent: (URL) -> Void
    @State private var isDropTargeted = false

    private var recentURLs: [URL] {
        Array(NSDocumentController.shared.recentDocumentURLs.prefix(5))
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.accentColor.gradient)
                        .frame(width: 66, height: 66)
                    Image(systemName: "doc.richtext.fill")
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(.white)
                }
                Text("Folio")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                Text("A calm, capable PDF workspace for Mac.")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 34)

            Button(action: onOpen) {
                Label("Open a PDF…", systemImage: "folder")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 190)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.top, 24)

            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isDropTargeted ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.035))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(isDropTargeted ? Color.accentColor : Color.primary.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [5]))
                    }
                VStack(spacing: 5) {
                    Image(systemName: "arrow.down.doc")
                        .foregroundStyle(isDropTargeted ? Color.accentColor : .secondary)
                    Text("or drop a PDF here")
                        .font(.system(size: 12, weight: .medium))
                    Text("Everything stays on your Mac")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(height: 72)
            .padding(.horizontal, 86)
            .padding(.top, 17)
            .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
                guard let provider = providers.first else { return false }
                provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                    guard let data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    Task { @MainActor in onOpenRecent(url) }
                }
                return true
            }

            if !recentURLs.isEmpty {
                VStack(spacing: 0) {
                    HStack {
                        Text("Recent")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.bottom, 5)
                    ForEach(recentURLs, id: \.self) { url in
                        Button {
                            onOpenRecent(url)
                        } label: {
                            HStack(spacing: 9) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                    .resizable()
                                    .frame(width: 20, height: 20)
                                Text(url.lastPathComponent)
                                    .lineLimit(1)
                                Spacer()
                                Text(url.deletingLastPathComponent().path)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                    }
                }
                .padding(.horizontal, 86)
                .padding(.top, 17)
            }

            Spacer(minLength: 12)
            Text("Local-first · Native macOS · Open source friendly")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .padding(.bottom, 13)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
