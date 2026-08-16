import AppKit
import Foundation
import UniformTypeIdentifiers

extension UTType {
    static let folioPageIndex = UTType(exportedAs: "com.rvs.folio.page-index")
}

extension Notification.Name {
    static let folioToggleSearch = Notification.Name("Folio.ToggleSearch")
    static let folioToggleSidebar = Notification.Name("Folio.ToggleSidebar")
    static let folioFitWidth = Notification.Name("Folio.FitWidth")
    static let folioFitPage = Notification.Name("Folio.FitPage")
    static let folioActualSize = Notification.Name("Folio.ActualSize")
    static let folioZoomIn = Notification.Name("Folio.ZoomIn")
    static let folioZoomOut = Notification.Name("Folio.ZoomOut")
    static let folioNextPage = Notification.Name("Folio.NextPage")
    static let folioPreviousPage = Notification.Name("Folio.PreviousPage")
    static let folioGoToPage = Notification.Name("Folio.GoToPage")
    static let folioNextSearchResult = Notification.Name("Folio.NextSearchResult")
    static let folioPreviousSearchResult = Notification.Name("Folio.PreviousSearchResult")
    static let folioPrint = Notification.Name("Folio.Print")
    static let folioRecognizeText = Notification.Name("Folio.RecognizeText")
    static let folioDocumentDidOpen = Notification.Name("Folio.DocumentDidOpen")
    static let folioDocumentDidClose = Notification.Name("Folio.DocumentDidClose")
    static let folioDocumentContentDidChange = Notification.Name("Folio.DocumentContentDidChange")
}

enum FolioError: LocalizedError {
    case noPDFData
    case unreadablePDF
    case cannotWritePDF
    case documentChangedDuringOperation
    case invalidPage
    case emptyExtraction

    var errorDescription: String? {
        switch self {
        case .noPDFData:
            return "Folio could not create PDF data for this document."
        case .unreadablePDF:
            return "The file does not contain a readable PDF document."
        case .cannotWritePDF:
            return "Folio could not safely write the PDF. Your original file was not changed."
        case .documentChangedDuringOperation:
            return "The document changed while Folio was processing it. The current document was kept unchanged."
        case .invalidPage:
            return "That page is no longer available."
        case .emptyExtraction:
            return "Select at least one page to extract."
        }
    }
}

@MainActor
func presentError(_ error: Error, informativeText: String? = nil, in window: NSWindow? = nil) {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = (error as? LocalizedError)?.errorDescription ?? "Something went wrong."
    alert.informativeText = informativeText ?? error.localizedDescription
    if let window, window.isVisible {
        alert.beginSheetModal(for: window)
    } else {
        alert.runModal()
    }
}
