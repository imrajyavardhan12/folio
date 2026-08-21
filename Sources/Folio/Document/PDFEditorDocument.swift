import AppKit
import FolioObjCBridge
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
    @Published private(set) var isOCRInProgress = false
    let documentIdentity = UUID().uuidString
    private var savedContentFingerprint: Int?
    private var passwordPromptInProgress = false
    private var forceDirtyAfterFormUndo = false
    private var lastRecordedFormSnapshot: [FormValueSnapshot]?
    private var inspectorUndoGroupingOpen = false
    private var inspectorUndoGroupingFieldID: String?
    private var inspectorUndoEndWorkItem: DispatchWorkItem?
    private var formDescriptorGeneration = UUID().uuidString
    private var nextFormDescriptorID = 0
    private var formDescriptorIDs: [ObjectIdentifier: String] = [:]
    private var formDescriptorTargets: [String: PDFAnnotation] = [:]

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

    private nonisolated func markCurrentContentAsSaved() {
        let update: @MainActor @Sendable () -> Void = {
            self.savedContentFingerprint = self.contentFingerprint()
            self.forceDirtyAfterFormUndo = false
        }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                update()
            }
        } else {
            DispatchQueue.main.sync(execute: update)
        }
    }

    private nonisolated func installLoadedDocument(_ loaded: PDFDocument) {
        let transfer = PDFDocumentTransfer(document: loaded)
        let apply: @MainActor @Sendable () -> Void = {
            self.install(transfer.document)
            self.savedContentFingerprint = self.contentFingerprint()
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

    override func writeSafely(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType) throws {
        try super.writeSafely(to: url, ofType: typeName, for: saveOperation)
        if saveOperation == .saveOperation || saveOperation == .saveAsOperation {
            markCurrentContentAsSaved()
        }
    }

    override func canClose(withDelegate delegate: Any, shouldClose selector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        if isOCRInProgress {
            presentOCRInProgressWarning(in: activeWindow)
            notifyShouldClose(delegate: delegate, selector: selector, contextInfo: contextInfo, shouldClose: false)
            return
        }
        flushFormStates()
        refreshDocumentChangeCount()
        super.canClose(withDelegate: delegate, shouldClose: selector, contextInfo: contextInfo)
    }

    func presentOCRInProgressWarning(in window: NSWindow?) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Text Recognition Is Still Running"
        alert.informativeText = "Wait for local text recognition to finish, or choose Cancel in the document window before closing Folio."
        alert.addButton(withTitle: "OK")
        if let window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    private func notifyShouldClose(
        delegate: Any,
        selector: Selector?,
        contextInfo: UnsafeMutableRawPointer?,
        shouldClose: Bool
    ) {
        guard let selector, let object = delegate as? NSObject else { return }
        FolioNotifyDocumentShouldClose(object, selector, self, shouldClose, contextInfo)
    }

    private func flushPendingFormEdits() {
        guard let snapshot = lastRecordedFormSnapshot else { return }
        recordFormEdit(before: snapshot)
    }

    func flushFormStates() {
        let flush = {
            self.flushInspectorUndoGrouping()
            self.flushPendingFormEdits()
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

    func refreshDocumentChangeCount() {
        if forceDirtyAfterFormUndo {
            forceDirtyAfterFormUndo = false
            updateChangeCount(.changeDone)
        } else {
            synchronizeDocumentChangeCount()
        }
    }

    func markCurrentContentAsLoaded() {
        savedContentFingerprint = contentFingerprint()
        forceDirtyAfterFormUndo = false
        updateChangeCount(.changeCleared)
    }

    var activeWindow: NSWindow? {
        windowControllers.compactMap(\.window).first(where: { $0.isKeyWindow })
    }

    func beginPasswordPrompt() -> Bool {
        guard !passwordPromptInProgress else { return false }
        passwordPromptInProgress = true
        return true
    }

    func endPasswordPrompt() {
        passwordPromptInProgress = false
    }

    func beginOCR() -> Bool {
        guard !isOCRInProgress else { return false }
        isOCRInProgress = true
        return true
    }

    func endOCR() {
        isOCRInProgress = false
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

    func replace(with data: Data, actionName: String, expectedRevision: Int? = nil) throws {
        guard let replacement = PDFDocument(data: data), replacement.pageCount == pageCount else {
            throw FolioError.cannotWritePDF
        }
        flushFormStates()
        if isOCRInProgress {
            guard let expectedRevision, expectedRevision == revision else {
                throw FolioError.documentChangedDuringOperation
            }
        } else if let expectedRevision, expectedRevision != revision {
            throw FolioError.documentChangedDuringOperation
        }
        guard let before = pdfDocument?.dataRepresentation() else { throw FolioError.noPDFData }
        install(replacement)
        updateChangeCount(.changeDone)
        undoManager?.registerUndo(withTarget: self) { target in
            target.restore(snapshot: before, actionName: actionName, changeType: .changeUndone)
        }
        undoManager?.setActionName(actionName)
    }

    enum FormFieldKind: Equatable {
        case text
        case choice
        case checkbox
        case radio
        case unsupported
    }

    struct FormFieldDescriptor: Identifiable, Equatable {
        let id: String
        let pageIndex: Int
        let annotationIndex: Int
        let label: String
        let kind: FormFieldKind
        let choices: [String]
    }

    struct FormValueSnapshot: Equatable {
        let documentGeneration: String
        let descriptorID: String
        let pageIndex: Int
        let annotationIndex: Int
        let widgetStringValue: String?
        let buttonWidgetState: Int
        let buttonWidgetStateString: String
    }

    func formFieldDescriptors() -> [FormFieldDescriptor] {
        guard let pdf = pdfDocument else { return [] }
        return (0..<pdf.pageCount).flatMap { pageIndex -> [FormFieldDescriptor] in
            guard let page = pdf.page(at: pageIndex) else { return [] }
            return page.annotations.enumerated().compactMap { (annotationIndex, annotation) -> FormFieldDescriptor? in
                guard annotation.type == "Widget" else { return nil }
                let kind = formFieldKind(for: annotation)
                let fieldName = annotation.fieldName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let baseLabel = fieldName.isEmpty ? "Field \(annotationIndex + 1)" : fieldName
                let stateLabel = annotation.buttonWidgetStateString.trimmingCharacters(in: .whitespacesAndNewlines)
                let label = kind == .radio && !stateLabel.isEmpty ? "\(baseLabel): \(stateLabel)" : baseLabel
                return FormFieldDescriptor(
                    id: formDescriptorID(for: annotation),
                    pageIndex: pageIndex,
                    annotationIndex: annotationIndex,
                    label: label,
                    kind: kind,
                    choices: annotation.choices ?? []
                )
            }
        }
    }

    func formFieldValue(for descriptor: FormFieldDescriptor) -> String {
        guard let annotation = formAnnotation(for: descriptor) else { return "" }
        return annotation.widgetStringValue ?? annotation.buttonWidgetStateString
    }

    func formFieldIsOn(_ descriptor: FormFieldDescriptor) -> Bool {
        formAnnotation(for: descriptor)?.buttonWidgetState.rawValue == 1
    }

    func updateFormField(_ descriptor: FormFieldDescriptor, stringValue: String? = nil, isOn: Bool? = nil) {
        guard canEditForms,
              descriptor.kind != .unsupported,
              (stringValue == nil || descriptor.kind == .text || descriptor.kind == .choice),
              (isOn == nil || descriptor.kind == .checkbox || descriptor.kind == .radio),
              let annotation = formAnnotation(for: descriptor),
              formFieldKind(for: annotation) == descriptor.kind else { return }
        if descriptor.kind != .text {
            flushInspectorUndoGrouping()
        }
        let before = formValueSnapshot()
        if let stringValue {
            annotation.widgetStringValue = stringValue
        }
        if let isOn {
            if isOn,
               descriptor.kind == .radio,
               let fieldName = annotation.fieldName,
               let pdf = pdfDocument {
                for pageIndex in 0..<pdf.pageCount {
                    for other in pdf.page(at: pageIndex)?.annotations ?? [] where
                        other.type == "Widget" &&
                        other.widgetFieldType == .button &&
                        other.widgetControlType.rawValue == 1 &&
                        other.fieldName == fieldName &&
                        other !== annotation {
                        other.buttonWidgetState = PDFWidgetCellState(rawValue: 0)!
                    }
                }
            }
            annotation.buttonWidgetState = PDFWidgetCellState(rawValue: isOn ? 1 : 0)!
            if isOn, descriptor.kind == .radio {
                annotation.widgetStringValue = annotation.buttonWidgetStateString
            }
        }
        guard formValueSnapshot() != before else { return }
        if descriptor.kind == .text {
            beginInspectorUndoGrouping(for: descriptor.id)
        }
        recordFormEdit(before: before)
        if descriptor.kind == .text {
            scheduleInspectorUndoGroupingEnd()
        }
    }

    private func formFieldKind(for annotation: PDFAnnotation) -> FormFieldKind {
        if annotation.widgetFieldType == .text { return .text }
        if annotation.widgetFieldType == .choice { return .choice }
        guard annotation.widgetFieldType == .button else { return .unsupported }
        switch annotation.widgetControlType.rawValue {
        case 1: return .radio
        case 2: return .checkbox
        default: return .unsupported
        }
    }

    private func formDescriptorID(for annotation: PDFAnnotation) -> String {
        let objectID = ObjectIdentifier(annotation)
        if let existing = formDescriptorIDs[objectID] {
            return existing
        }
        let id = makeFormDescriptorID()
        formDescriptorIDs[objectID] = id
        formDescriptorTargets[id] = annotation
        return id
    }

    private func makeFormDescriptorID() -> String {
        let id = "\(formDescriptorGeneration)-\(nextFormDescriptorID)"
        nextFormDescriptorID += 1
        return id
    }

    private func formAnnotationIdentityKey(_ annotation: PDFAnnotation) -> String {
        if let name = annotation.value(forAnnotationKey: .name) as? String,
           !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "name:\(name)"
        }
        let bounds = [
            annotation.bounds.origin.x,
            annotation.bounds.origin.y,
            annotation.bounds.width,
            annotation.bounds.height
        ].map { String(format: "%.4f", $0) }.joined(separator: ",")
        return [
            annotation.fieldName ?? "",
            String(describing: annotation.widgetFieldType.rawValue),
            String(annotation.widgetControlType.rawValue),
            bounds,
            annotation.buttonWidgetStateString,
            (annotation.choices ?? []).joined(separator: "\u{1F}")
        ].joined(separator: "\u{1E}")
    }

    private func rebindFormDescriptorIDs(from previousTargets: [String: PDFAnnotation]) {
        guard let pdf = pdfDocument else { return }
        var idsByKey: [String: [String]] = [:]
        for id in previousTargets.keys.sorted() {
            guard let annotation = previousTargets[id] else { continue }
            idsByKey[formAnnotationIdentityKey(annotation), default: []].append(id)
        }

        let currentAnnotations = (0..<pdf.pageCount).flatMap { pageIndex in
            pdf.page(at: pageIndex)?.annotations.filter { $0.type == "Widget" } ?? []
        }
        var currentCounts: [String: Int] = [:]
        for annotation in currentAnnotations {
            currentCounts[formAnnotationIdentityKey(annotation), default: 0] += 1
        }

        for annotation in currentAnnotations {
            let key = formAnnotationIdentityKey(annotation)
            let id: String
            if currentCounts[key] == 1, idsByKey[key]?.count == 1 {
                id = idsByKey[key]!.removeFirst()
            } else {
                // Ambiguous fallback identities are deliberately not rebound. A wrong
                // widget target is worse than requiring SwiftUI to rebuild the row.
                id = makeFormDescriptorID()
            }
            formDescriptorIDs[ObjectIdentifier(annotation)] = id
            formDescriptorTargets[id] = annotation
        }
    }

    private func formAnnotation(for descriptor: FormFieldDescriptor) -> PDFAnnotation? {
        formAnnotation(withID: descriptor.id)
    }

    private func formAnnotation(withID id: String) -> PDFAnnotation? {
        guard let target = formDescriptorTargets[id],
              let pdf = pdfDocument else { return nil }
        for pageIndex in 0..<pdf.pageCount {
            guard let page = pdf.page(at: pageIndex) else { continue }
            if page.annotations.contains(where: { $0 === target }) {
                return target
            }
        }
        return nil
    }

    func formValueSnapshot() -> [FormValueSnapshot] {
        guard let pdf = pdfDocument else { return [] }
        return (0..<pdf.pageCount).flatMap { pageIndex in
            guard let page = pdf.page(at: pageIndex) else { return [FormValueSnapshot]() }
            return page.annotations.enumerated().compactMap { annotationIndex, annotation in
                guard annotation.type == "Widget" else { return nil }
                return FormValueSnapshot(
                    documentGeneration: formDescriptorGeneration,
                    descriptorID: formDescriptorID(for: annotation),
                    pageIndex: pageIndex,
                    annotationIndex: annotationIndex,
                    widgetStringValue: annotation.widgetStringValue,
                    buttonWidgetState: annotation.buttonWidgetState.rawValue,
                    buttonWidgetStateString: annotation.buttonWidgetStateString
                )
            }
        }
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
                hasher.combine(annotation.widgetStringValue != nil)
                hasher.combine(annotation.widgetStringValue ?? "")
                hasher.combine(annotation.buttonWidgetState.rawValue)
                hasher.combine(annotation.buttonWidgetStateString)
            }
        }
        return hasWidgets ? hasher.finalize() : nil
    }

    func recordFormEdit(before snapshot: [FormValueSnapshot]) {
        let after = formValueSnapshot()
        let authoritativeBefore = lastRecordedFormSnapshot ?? snapshot
        guard authoritativeBefore != after else { return }
        lastRecordedFormSnapshot = after
        let preserveDirty = isDocumentEdited
        registerFormUndo(before: authoritativeBefore, after: after, preserveDirty: preserveDirty)
        markFormEdited()
        NotificationCenter.default.post(name: .folioDocumentContentDidChange, object: self)
    }

    private func registerFormUndo(before: [FormValueSnapshot], after: [FormValueSnapshot], preserveDirty: Bool) {
        undoManager?.registerUndo(withTarget: self) { target in
            guard target.applyFormSnapshot(before, preserveDirty: preserveDirty) else { return }
            target.registerFormRedo(before: before, after: after, preserveDirty: preserveDirty)
        }
        undoManager?.setActionName("Form Edit")
    }

    private func registerFormRedo(before: [FormValueSnapshot], after: [FormValueSnapshot], preserveDirty: Bool) {
        undoManager?.registerUndo(withTarget: self) { target in
            guard target.applyFormSnapshot(after, preserveDirty: preserveDirty) else { return }
            target.registerFormUndo(before: before, after: after, preserveDirty: preserveDirty)
        }
        undoManager?.setActionName("Form Edit")
    }

    @discardableResult
    private func applyFormSnapshot(_ snapshot: [FormValueSnapshot], preserveDirty: Bool) -> Bool {
        guard snapshot.allSatisfy({
            $0.documentGeneration == formDescriptorGeneration &&
            formAnnotation(withID: $0.descriptorID) != nil
        }) else { return false }
        for value in snapshot {
            guard let annotation = formAnnotation(withID: value.descriptorID) else { return false }
            annotation.widgetStringValue = value.widgetStringValue
            annotation.buttonWidgetState = PDFWidgetCellState(rawValue: value.buttonWidgetState) ?? .init(rawValue: 0)!
            annotation.buttonWidgetStateString = value.buttonWidgetStateString
        }
        revision &+= 1
        lastRecordedFormSnapshot = formValueSnapshot()
        forceDirtyAfterFormUndo = preserveDirty
        synchronizeDocumentChangeCount()
        NotificationCenter.default.post(name: .folioDocumentContentDidChange, object: self)
        return true
    }

    private func beginInspectorUndoGrouping(for fieldID: String) {
        if inspectorUndoGroupingOpen, inspectorUndoGroupingFieldID != fieldID {
            flushInspectorUndoGrouping()
        }
        guard !inspectorUndoGroupingOpen, let undoManager else { return }
        undoManager.beginUndoGrouping()
        inspectorUndoGroupingOpen = true
        inspectorUndoGroupingFieldID = fieldID
    }

    private func scheduleInspectorUndoGroupingEnd() {
        inspectorUndoEndWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.flushInspectorUndoGrouping()
        }
        inspectorUndoEndWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(650), execute: workItem)
    }

    private func flushInspectorUndoGrouping() {
        inspectorUndoEndWorkItem?.cancel()
        inspectorUndoEndWorkItem = nil
        guard inspectorUndoGroupingOpen else { return }
        undoManager?.endUndoGrouping()
        inspectorUndoGroupingOpen = false
        inspectorUndoGroupingFieldID = nil
    }

    func markFormEdited() {
        revision &+= 1
        updateChangeCount(.changeDone)
    }

    var canEditPages: Bool {
        guard !isOCRInProgress, let pdf = pdfDocument, !pdf.isLocked else { return false }
        return !pdf.isEncrypted || pdf.allowsDocumentAssembly
    }

    var canAnnotate: Bool {
        guard !isOCRInProgress, let pdf = pdfDocument, !pdf.isLocked else { return false }
        return !pdf.isEncrypted || pdf.allowsCommenting
    }

    private var canEditFormsByPermission: Bool {
        guard let pdf = pdfDocument, !pdf.isLocked else { return false }
        return !pdf.isEncrypted || pdf.allowsFormFieldEntry
    }

    var canEditForms: Bool {
        !isOCRInProgress && canEditFormsByPermission
    }

    var hasFormFields: Bool {
        guard let pdf = pdfDocument else { return false }
        return (0..<pdf.pageCount).contains { index in
            pdf.page(at: index)?.annotations.contains(where: { $0.type == "Widget" }) == true
        }
    }

    var formEditingDenied: Bool {
        hasFormFields && pdfDocument?.isLocked == false && !isOCRInProgress && !canEditFormsByPermission
    }

    var canPrint: Bool {
        guard let pdf = pdfDocument, !pdf.isLocked else { return false }
        return !pdf.isEncrypted || pdf.allowsPrinting
    }

    var canExtractPages: Bool {
        guard let pdf = pdfDocument, !pdf.isLocked else { return false }
        return !pdf.isEncrypted || pdf.allowsCopying
    }

    func install(_ document: PDFDocument, preservingFormIdentity: Bool = false) {
        flushFormStates()
        let previousTargets = preservingFormIdentity ? formDescriptorTargets : [:]
        if !preservingFormIdentity {
            formDescriptorGeneration = UUID().uuidString
            nextFormDescriptorID = 0
        }
        formDescriptorIDs.removeAll(keepingCapacity: false)
        formDescriptorTargets.removeAll(keepingCapacity: false)
        pdfDocument = document
        pageCount = document.pageCount
        if preservingFormIdentity {
            rebindFormDescriptorIDs(from: previousTargets)
        }
        revision &+= 1
        forceDirtyAfterFormUndo = false
        lastRecordedFormSnapshot = formValueSnapshot()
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
        guard !isOCRInProgress else { return }
        flushFormStates()
        guard let pdf = pdfDocument, let before = pdf.dataRepresentation() else { return }
        mutation()
        revision &+= 1
        pageCount = pdf.pageCount
        lastRecordedFormSnapshot = formValueSnapshot()
        updateChangeCount(.changeDone)
        undoManager?.registerUndo(withTarget: self) { target in
            target.restore(snapshot: before, actionName: actionName, changeType: .changeUndone)
        }
        undoManager?.setActionName(actionName)
        NotificationCenter.default.post(name: .folioDocumentContentDidChange, object: self)
    }

    @discardableResult
    func moveAnnotation(
        _ annotation: PDFAnnotation,
        on page: PDFPage,
        from originalBounds: CGRect,
        to bounds: CGRect,
        expectedRevision: Int? = nil
    ) -> Bool {
        guard canAnnotate,
              !isOCRInProgress,
              expectedRevision.map({ $0 == revision }) ?? true,
              let pdf = pdfDocument,
              pdf.index(for: page) != NSNotFound,
              page.annotations.contains(where: { $0 === annotation }),
              originalBounds != bounds else {
            return false
        }
        annotation.bounds = originalBounds
        performMutation(named: "Move Annotation") {
            annotation.bounds = bounds
        }
        return annotation.bounds == bounds
    }

    private func restore(snapshot: Data, actionName: String, changeType: NSDocument.ChangeType) {
        guard let current = pdfDocument?.dataRepresentation(), let restored = PDFDocument(data: snapshot) else { return }
        let inverseChangeType: NSDocument.ChangeType = changeType == .changeUndone ? .changeRedone : .changeUndone
        undoManager?.registerUndo(withTarget: self) { target in
            target.restore(snapshot: current, actionName: actionName, changeType: inverseChangeType)
        }
        install(restored, preservingFormIdentity: true)
        forceDirtyAfterFormUndo = false
        synchronizeDocumentChangeCount()
        undoManager?.setActionName(actionName)
    }

    private func synchronizeDocumentChangeCount() {
        guard let savedContentFingerprint,
              let currentContentFingerprint = contentFingerprint() else { return }
        updateChangeCount(currentContentFingerprint == savedContentFingerprint ? .changeCleared : .changeDone)
    }

    private func contentFingerprint() -> Int? {
        guard let pdf = pdfDocument else { return nil }
        var hasher = Hasher()
        hasher.combine(pdf.pageCount)
        for index in 0..<pdf.pageCount {
            guard let page = pdf.page(at: index) else { continue }
            hasher.combine(page.rotation)
            hasher.combine(page.string ?? "")
            let bounds = page.bounds(for: .mediaBox)
            hasher.combine(bounds.origin.x)
            hasher.combine(bounds.origin.y)
            hasher.combine(bounds.width)
            hasher.combine(bounds.height)
            for annotation in page.annotations {
                hasher.combine(annotation.type ?? "")
                hasher.combine(annotation.contents ?? "")
                hasher.combine(annotation.fieldName ?? "")
                hasher.combine(annotation.widgetStringValue != nil)
                hasher.combine(annotation.widgetStringValue ?? "")
                hasher.combine(annotation.buttonWidgetState.rawValue)
                hasher.combine(annotation.buttonWidgetStateString)
                let annotationBounds = annotation.bounds
                hasher.combine(annotationBounds.origin.x)
                hasher.combine(annotationBounds.origin.y)
                hasher.combine(annotationBounds.width)
                hasher.combine(annotationBounds.height)
            }
        }
        return hasher.finalize()
    }
}
