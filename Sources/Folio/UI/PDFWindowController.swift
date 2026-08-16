import AppKit
import SwiftUI

@MainActor
final class PDFWindowController: NSWindowController, NSToolbarDelegate, NSWindowDelegate {
    let editorDocument: PDFEditorDocument
    let state: DocumentViewState

    private static let toolbarIdentifier = NSToolbar.Identifier("Folio.DocumentToolbar")
    private var toolbarController: NativeDocumentToolbarController!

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

        toolbarController = NativeDocumentToolbarController(document: document, state: state)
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
        [
            NativeDocumentToolbarController.navigationIdentifier,
            NativeDocumentToolbarController.zoomIdentifier,
            NativeDocumentToolbarController.searchIdentifier,
            NativeDocumentToolbarController.annotationIdentifier,
            NativeDocumentToolbarController.moreIdentifier,
            .flexibleSpace
        ]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            NativeDocumentToolbarController.navigationIdentifier,
            NativeDocumentToolbarController.zoomIdentifier,
            NativeDocumentToolbarController.searchIdentifier,
            NativeDocumentToolbarController.annotationIdentifier,
            NativeDocumentToolbarController.moreIdentifier
        ]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        toolbarController.makeToolbarItem(for: itemIdentifier)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !editorDocument.isOCRInProgress else {
            editorDocument.presentOCRInProgressWarning(in: sender)
            return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        NotificationCenter.default.post(name: .folioDocumentDidClose, object: editorDocument)
    }

    static func promptForPassword(document: PDFEditorDocument, in window: NSWindow) {
        guard let pdf = document.pdfDocument, pdf.isLocked,
              document.beginPasswordPrompt() else { return }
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
            guard response == .alertFirstButtonReturn else {
                document.endPasswordPrompt()
                return
            }
            if pdf.unlock(withPassword: field.stringValue) {
                document.endPasswordPrompt()
                document.install(pdf)
                document.markCurrentContentAsLoaded()
            } else {
                let failure = NSAlert()
                failure.alertStyle = .warning
                failure.messageText = "Incorrect Password"
                failure.informativeText = "The PDF could not be unlocked with that password."
                failure.addButton(withTitle: "Try Again")
                failure.addButton(withTitle: "Cancel")
                failure.beginSheetModal(for: window) { retry in
                    document.endPasswordPrompt()
                    if retry == .alertFirstButtonReturn {
                        Self.promptForPassword(document: document, in: window)
                    }
                }
            }
        }
    }
}
