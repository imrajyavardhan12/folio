import AppKit
import PDFKit
import SwiftUI

struct PDFReaderRepresentable: NSViewRepresentable {
    @ObservedObject var document: PDFEditorDocument
    @ObservedObject var state: DocumentViewState

    func makeNSView(context: Context) -> PDFView {
        let view = FolioPDFView(frame: .zero)
        view.translatesAutoresizingMaskIntoConstraints = false
        state.connect(pdfView: view)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        state.connect(pdfView: view)
        state.pdfViewModel.applyReadingMode(state.readingMode)
        state.pdfViewModel.applyZoom(state.zoomMode)
        if view.document !== document.pdfDocument {
            view.document = document.pdfDocument
            view.layoutDocumentView()
        }
    }
}
