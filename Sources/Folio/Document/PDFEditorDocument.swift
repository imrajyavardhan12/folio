import AppKit
import Foundation
import PDFKit
import SwiftUI

private struct PDFDocumentTransfer: @unchecked Sendable {
    let document: PDFDocument
}

@objc(PDFEditorDocument)
final class PDFEditorDocument: NSDocument, ObservableObject {
    @Published private(set) var pdfDocument: PDFDocument?
    @Published private(set) var pageCount = 0
    @Published private(set) var revision = 0
    @Published private(set) var loadingError: Error?

    override init() {
        super.init()
        hasUndoManager = true
    }

    required init?(coder: NSCoder) {
        super.init()
        hasUndoManager = true
    }

    override class var autosavesInPlace: Bool { true }

    nonisolated override func read(from url: URL, ofType typeName: String) throws {
        guard let loaded = PDFDocument(url: url) else {
            throw FolioError.unreadablePDF
        }
        installLoadedDocument(loaded)
    }

    nonisolated override func read(from data: Data, ofType typeName: String) throws {
        guard let loaded = PDFDocument(data: data) else {
            throw FolioError.unreadablePDF
        }
        installLoadedDocument(loaded)
    }

    private nonisolated func installLoadedDocument(_ loaded: PDFDocument) {
        let transfer = PDFDocumentTransfer(document: loaded)
        let apply: @MainActor @Sendable () -> Void = {
            self.install(transfer.document)
            self.loadingError = nil
            self.updateChangeCount(.changeCleared)
        }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                apply()
            }
        } else {
            DispatchQueue.main.sync(execute: apply)
        }
    }

    override func data(ofType typeName: String) throws -> Data {
        try serializedData()
    }

    override func canClose(withDelegate delegate: Any, shouldClose selector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        flushFormStates()
        super.canClose(withDelegate: delegate, shouldClose: selector, contextInfo: contextInfo)
    }

    func flushFormStates() {
        let flush = {
            for controller in self.windowControllers {
                (controller as? PDFWindowController)?.state.pdfViewModel.flushFormState()
            }
        }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                flush()
            }
        } else {
            DispatchQueue.main.sync(execute: flush)
        }
    }

    override func makeWindowControllers() {
        let controller = PDFWindowController(document: self)
        addWindowController(controller)
    }

    override func windowControllerDidLoadNib(_ windowController: NSWindowController) {
        super.windowControllerDidLoadNib(windowController)
    }

    func serializedData() throws -> Data {
        flushFormStates()
        guard let pdf = pdfDocument, let data = pdf.dataRepresentation() else {
            throw FolioError.noPDFData
        }
        guard let reopened = PDFDocument(data: data), reopened.pageCount == pdf.pageCount else {
            throw FolioError.cannotWritePDF
        }
        return data
    }

    func writeCopy(to url: URL) throws {
        let data = try serializedData()
        do {
            try data.write(to: url, options: [.atomic])
        } catch {
            throw FolioError.cannotWritePDF
        }
    }

    func recognizedTextData() async throws -> Data {
        let sourceData = try serializedData()
        return try await Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled,
                  let workingDocument = PDFDocument(data: sourceData) else {
                throw FolioError.unreadablePDF
            }
            let options: [PDFDocumentWriteOption: Any] = [.saveTextFromOCROption: true]
            guard let recognizedData = workingDocument.dataRepresentation(options: options),
                  let verified = PDFDocument(data: recognizedData),
                  verified.pageCount == workingDocument.pageCount else {
                throw FolioError.cannotWritePDF
            }
            return recognizedData
        }.value
    }

    func replace(with data: Data, actionName: String) throws {
        guard let replacement = PDFDocument(data: data), replacement.pageCount == pageCount else {
            throw FolioError.cannotWritePDF
        }
        guard let before = pdfDocument?.dataRepresentation() else { throw FolioError.noPDFData }
        install(replacement)
        updateChangeCount(.changeDone)
        undoManager?.registerUndo(withTarget: self) { target in
            target.restore(snapshot: before, actionName: actionName)
        }
        undoManager?.setActionName(actionName)
    }

    func formValueFingerprint(for pages: [PDFPage]? = nil) -> Int? {
        guard let pdf = pdfDocument else { return nil }
        let pagesToInspect = pages ?? (0..<pdf.pageCount).compactMap { pdf.page(at: $0) }
        var hasWidgets = false
        var hasher = Hasher()
        for page in pagesToInspect {
            for annotation in page.annotations where annotation.type == "Widget" {
                hasWidgets = true
                hasher.combine(annotation.fieldName ?? "")
                hasher.combine(annotation.widgetFieldType.rawValue)
                hasher.combine(annotation.widgetStringValue ?? "")
                hasher.combine(annotation.buttonWidgetState.rawValue)
                hasher.combine(annotation.buttonWidgetStateString)
            }
        }
        return hasWidgets ? hasher.finalize() : nil
    }

    func markFormEdited() {
        guard !isDocumentEdited else { return }
        revision &+= 1
        updateChangeCount(.changeDone)
    }

    var canEditPages: Bool {
        guard let pdf = pdfDocument, !pdf.isLocked else { return false }
        return !pdf.isEncrypted || pdf.allowsDocumentAssembly
    }

    var canAnnotate: Bool {
        guard let pdf = pdfDocument, !pdf.isLocked else { return false }
        return !pdf.isEncrypted || pdf.allowsCommenting
    }

    var canEditForms: Bool {
        guard let pdf = pdfDocument, !pdf.isLocked else { return false }
        return !pdf.isEncrypted || pdf.allowsFormFieldEntry
    }

    var canExtractPages: Bool {
        guard let pdf = pdfDocument, !pdf.isLocked else { return false }
        return !pdf.isEncrypted || pdf.allowsCopying
    }

    func install(_ document: PDFDocument) {
        pdfDocument = document
        pageCount = document.pageCount
        revision &+= 1
        NotificationCenter.default.post(name: .folioDocumentContentDidChange, object: self)
    }

    @discardableResult
    func deletePages(at indices: Set<Int>) -> Bool {
        guard let pdf = pdfDocument, canEditPages else { return false }
        let valid = indices.filter { (0..<pdf.pageCount).contains($0) }
        guard !valid.isEmpty, valid.count < pdf.pageCount else { return false }
        performMutation(named: valid.count == 1 ? "Delete Page" : "Delete Pages") {
            for index in valid.sorted(by: >) {
                pdf.removePage(at: index)
            }
        }
        return true
    }

    func rotatePages(at indices: Set<Int>, by degrees: Int) {
        guard let pdf = pdfDocument, canEditPages else { return }
        let valid = indices.filter { (0..<pdf.pageCount).contains($0) }
        guard !valid.isEmpty else { return }
        performMutation(named: valid.count == 1 ? "Rotate Page" : "Rotate Pages") {
            for index in valid {
                guard let page = pdf.page(at: index) else { continue }
                page.rotation = (page.rotation + degrees + 360) % 360
            }
            for index in valid {
                if let page = pdf.page(at: index) {
                    // PDFView observes this explicit refresh after page geometry changes.
                    page.displaysAnnotations = true
                }
            }
        }
    }

    func duplicatePages(at indices: Set<Int>) {
        guard let pdf = pdfDocument, canEditPages else { return }
        let valid = indices.sorted().filter { (0..<pdf.pageCount).contains($0) }
        guard !valid.isEmpty else { return }
        performMutation(named: valid.count == 1 ? "Duplicate Page" : "Duplicate Pages") {
            var insertionIndex = (valid.last ?? 0) + 1
            for index in valid {
                guard let copy = pdf.page(at: index)?.copy() as? PDFPage else { continue }
                let safeIndex = min(insertionIndex, pdf.pageCount)
                pdf.insert(copy, at: safeIndex)
                insertionIndex = safeIndex + 1
            }
        }
    }

    @discardableResult
    func insertPages(from source: PDFDocument, at index: Int) -> Bool {
        guard let pdf = pdfDocument, canEditPages, !source.isLocked, source.pageCount > 0 else { return false }
        let copies = (0..<source.pageCount).compactMap { source.page(at: $0)?.copy() as? PDFPage }
        guard copies.count == source.pageCount else { return false }
        let insertionIndex = min(max(index, 0), pdf.pageCount)
        performMutation(named: copies.count == 1 ? "Insert Page" : "Insert Pages") {
            for (offset, page) in copies.enumerated() {
                pdf.insert(page, at: min(insertionIndex + offset, pdf.pageCount))
            }
        }
        return true
    }

    func movePage(from source: Int, to target: Int) {
        guard let pdf = pdfDocument, canEditPages else { return }
        guard (0..<pdf.pageCount).contains(source), (0..<pdf.pageCount).contains(target), source != target else { return }
        let destination = target > source ? target - 1 : target
        guard let page = pdf.page(at: source) else { return }
        performMutation(named: "Reorder Pages") {
            pdf.removePage(at: source)
            pdf.insert(page, at: min(max(destination, 0), pdf.pageCount))
        }
    }

    func makeExtractedDocument(from indices: Set<Int>) throws -> PDFDocument {
        guard let source = pdfDocument, canExtractPages else { throw FolioError.cannotWritePDF }
        let valid = indices.sorted().filter { (0..<source.pageCount).contains($0) }
        guard !valid.isEmpty else { throw FolioError.emptyExtraction }
        let extracted = PDFDocument()
        for index in valid {
            guard let page = source.page(at: index)?.copy() as? PDFPage else { continue }
            extracted.insert(page, at: extracted.pageCount)
        }
        guard extracted.pageCount == valid.count else { throw FolioError.cannotWritePDF }
        return extracted
    }

    func performMutation(named actionName: String, _ mutation: () -> Void) {
        guard let pdf = pdfDocument, let before = pdf.dataRepresentation() else { return }
        mutation()
        revision &+= 1
        pageCount = pdf.pageCount
        updateChangeCount(.changeDone)
        undoManager?.registerUndo(withTarget: self) { target in
            target.restore(snapshot: before, actionName: actionName)
        }
        undoManager?.setActionName(actionName)
    }

    private func restore(snapshot: Data, actionName: String) {
        guard let current = pdfDocument?.dataRepresentation(), let restored = PDFDocument(data: snapshot) else { return }
        undoManager?.registerUndo(withTarget: self) { target in
            target.restore(snapshot: current, actionName: actionName)
        }
        install(restored)
        updateChangeCount(.changeDone)
        undoManager?.setActionName(actionName)
    }
}
