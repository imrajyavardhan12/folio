import AppKit

@MainActor
extension DocumentViewState {
    func promptForPage() {
        guard pageCount > 0 else { return }
        let alert = NSAlert()
        alert.messageText = "Go to Page"
        alert.informativeText = "Enter a page number from 1 to \(pageCount)."
        alert.addButton(withTitle: "Go")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: "\(currentPageIndex + 1)")
        field.alignment = .center
        field.frame.size = NSSize(width: 90, height: 24)
        alert.accessoryView = field
        guard alert.runModal() == .alertFirstButtonReturn,
              let page = Int(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
        goToPage(page - 1)
    }
}
