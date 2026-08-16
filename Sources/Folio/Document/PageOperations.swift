import AppKit
import PDFKit

@MainActor
extension DocumentViewState {
    func extractSelectedPages() {
        guard document.canExtractPages else { return }
        let originWindow = pdfViewModel.pdfView?.window ?? document.activeWindow
        do {
            let extracted = try document.makeExtractedDocument(from: selectedPages)
            let panel = NSSavePanel()
            panel.title = "Extract Pages"
            panel.nameFieldStringValue = suggestedExtractionName
            panel.allowedContentTypes = [.pdf]
            panel.canCreateDirectories = true
            panel.begin { [originWindow] response in
                guard response == .OK, let url = panel.url else { return }
                do {
                    guard let data = extracted.dataRepresentation() else { throw FolioError.noPDFData }
                    try data.write(to: url, options: [.atomic])
                } catch {
                    presentError(error, informativeText: "The extracted PDF was not written.", in: originWindow)
                }
            }
        } catch {
            presentError(error, in: originWindow)
        }
    }

    func insertPagesFromPDF() {
        guard document.canEditPages else { return }
        let panel = NSOpenPanel()
        panel.title = "Insert Pages from PDF"
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.begin { [weak self] response in
            guard let self, response == .OK else { return }
            self.clearSearch()
            let insertionIndex = self.selectedPages.sorted().first ?? self.currentPageIndex
            var nextIndex = insertionIndex
            for url in panel.urls {
                guard let source = PDFDocument(url: url), self.document.insertPages(from: source, at: nextIndex) else { continue }
                nextIndex += source.pageCount
            }
            self.normalizeSelection()
        }
    }

    func saveCopy() {
        let originWindow = pdfViewModel.pdfView?.window ?? document.activeWindow
        let panel = NSSavePanel()
        panel.title = "Save a Copy"
        panel.nameFieldStringValue = document.displayName.isEmpty ? "Document.pdf" : document.displayName
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.begin { [weak self, originWindow] response in
            guard let self, response == .OK, let url = panel.url else { return }
            do {
                try self.document.writeCopy(to: url)
            } catch {
                presentError(error, informativeText: "The copy was not written.", in: originWindow)
            }
        }
    }

    private var suggestedExtractionName: String {
        let base = document.displayName.replacingOccurrences(of: ".pdf", with: "", options: [.caseInsensitive])
        let pages = selectedPages.sorted().map { String($0 + 1) }.joined(separator: "-")
        return "\(base)-pages-\(pages).pdf"
    }
}
