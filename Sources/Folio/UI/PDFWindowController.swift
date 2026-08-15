import AppKit
import SwiftUI

@MainActor
final class PDFWindowController: NSWindowController, NSToolbarDelegate, NSWindowDelegate {
    let editorDocument: PDFEditorDocument
    let state: DocumentViewState

    private static let toolbarIdentifier = NSToolbar.Identifier("Folio.DocumentToolbar")
    private static let controlsIdentifier = NSToolbarItem.Identifier("Folio.DocumentControls")

    init(document: PDFEditorDocument) {
        self.editorDocument = document
        self.state = DocumentViewState(document: document)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = document.displayName.isEmpty ? "Folio" : document.displayName
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = false
        window.toolbarStyle = .unifiedCompact
        window.minSize = NSSize(width: 760, height: 480)
        window.isRestorable = true
        window.tabbingIdentifier = "com.rvs.folio.document"
        super.init(window: window)

        window.delegate = self
        let content = DocumentView(document: document, state: state)
        window.contentView = NSHostingView(rootView: content)
        configureToolbar(for: window)
    }

    required init?(coder: NSCoder) {
        fatalError("Folio document windows are created programmatically")
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.center()
        window?.makeKeyAndOrderFront(sender)
        NSApp.activate(ignoringOtherApps: true)
        if editorDocument.pdfDocument?.isLocked == true, let window {
            DispatchQueue.main.async {
                Self.promptForPassword(document: self.editorDocument, in: window)
            }
        }
    }

    private func configureToolbar(for window: NSWindow) {
        let toolbar = NSToolbar(identifier: Self.toolbarIdentifier)
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        window.toolbar = toolbar
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.controlsIdentifier, .flexibleSpace]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.controlsIdentifier, .flexibleSpace]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard itemIdentifier == Self.controlsIdentifier else { return nil }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        let hostingView = NSHostingView(rootView: DocumentToolbarView(document: editorDocument, state: state))
        hostingView.frame = NSRect(x: 0, y: 0, width: 720, height: 30)
        hostingView.widthAnchor.constraint(equalToConstant: 720).isActive = true
        hostingView.heightAnchor.constraint(equalToConstant: 30).isActive = true
        item.view = hostingView
        item.label = "Document Controls"
        item.paletteLabel = "Document Controls"
        return item
    }

    func windowWillClose(_ notification: Notification) {
        NotificationCenter.default.post(name: .folioDocumentDidClose, object: editorDocument)
    }

    static func promptForPassword(document: PDFEditorDocument, in window: NSWindow) {
        guard let pdf = document.pdfDocument, pdf.isLocked else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Password Required"
        let displayName = document.displayName ?? "this PDF"
        alert.informativeText = "Enter the password for \(displayName)."
        alert.addButton(withTitle: "Unlock")
        alert.addButton(withTitle: "Cancel")
        let field = NSSecureTextField(string: "")
        field.placeholderString = "Password"
        field.frame.size = NSSize(width: 280, height: 24)
        alert.accessoryView = field
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            if pdf.unlock(withPassword: field.stringValue) {
                document.install(pdf)
            } else {
                let failure = NSAlert()
                failure.alertStyle = .warning
                failure.messageText = "Incorrect Password"
                failure.informativeText = "The PDF could not be unlocked with that password."
                failure.addButton(withTitle: "Try Again")
                failure.addButton(withTitle: "Cancel")
                failure.beginSheetModal(for: window) { retry in
                    if retry == .alertFirstButtonReturn {
                        Self.promptForPassword(document: document, in: window)
                    }
                }
            }
        }
    }
}
