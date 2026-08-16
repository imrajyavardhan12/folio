import Foundation
import PDFKit

private struct NotificationTransfer: @unchecked Sendable {
    let notification: Notification
}

@MainActor
final class PDFSearchCoordinator: NSObject {
    weak var state: DocumentViewState?

    nonisolated(unsafe) private weak var document: PDFDocument?
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []
    private(set) var matches: [PDFSelection] = []
    private var sessionID: UUID?

    deinit {
        let center = NotificationCenter.default
        observers.forEach(center.removeObserver)
        document?.cancelFindString()
    }

    func start(query: String, in document: PDFDocument, generation: Int) {
        cancel()
        let sessionID = UUID()
        self.sessionID = sessionID
        self.document = document
        matches = []

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .PDFDocumentDidFindMatch, object: document, queue: .main) { [weak self] notification in
            let transfer = NotificationTransfer(notification: notification)
            Task { @MainActor [weak self, transfer, sessionID, generation] in
                self?.handleMatch(transfer.notification, sessionID: sessionID, generation: generation)
            }
        })
        observers.append(center.addObserver(forName: .PDFDocumentDidEndFind, object: document, queue: .main) { [weak self] notification in
            let transfer = NotificationTransfer(notification: notification)
            Task { @MainActor [weak self, transfer, sessionID, generation] in
                self?.handleEnd(transfer.notification, sessionID: sessionID, generation: generation)
            }
        })

        document.beginFindString(query, withOptions: [.caseInsensitive, .literal])
    }

    func cancel() {
        sessionID = nil
        let activeDocument = document
        removeObservers()
        activeDocument?.cancelFindString()
        document = nil
        matches = []
    }

    private func removeObservers() {
        let center = NotificationCenter.default
        observers.forEach(center.removeObserver)
        observers.removeAll()
    }

    private func handleMatch(_ notification: Notification, sessionID: UUID, generation: Int) {
        guard self.sessionID == sessionID,
              let object = notification.object as AnyObject?, object === document,
              let selection = notification.userInfo?["PDFDocumentFoundSelection"] as? PDFSelection else { return }
        matches.append(selection)
        // Avoid invalidating the entire document UI for every match in a large PDF.
        // The final callback publishes the complete result set.
        if matches.count == 1 || matches.count.isMultiple(of: 25) {
            state?.searchDidReceivePartialResults(matches, generation: generation)
        }
    }

    private func handleEnd(_ notification: Notification, sessionID: UUID, generation: Int) {
        guard self.sessionID == sessionID,
              let object = notification.object as AnyObject?, object === document else { return }
        let finalMatches = matches
        self.sessionID = nil
        removeObservers()
        state?.searchDidFinish(finalMatches, generation: generation)
    }
}
