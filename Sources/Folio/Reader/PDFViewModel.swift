import AppKit
import Combine
import PDFKit

@MainActor
private final class FormMonitorTimerTarget: NSObject {
    weak var owner: PDFViewModel?

    init(owner: PDFViewModel) {
        self.owner = owner
    }

    @objc func tick(_ timer: Timer) {
        guard let owner else {
            timer.invalidate()
            return
        }
        owner.formMonitorTick()
    }
}

@MainActor
final class PDFViewModel: NSObject, ObservableObject, PDFViewDelegate {
    weak var state: DocumentViewState?
    weak var pdfView: PDFView?
    weak var document: PDFEditorDocument?

    @Published private(set) var currentScale: CGFloat = 1

    private var observedView: PDFView?
    private weak var observedDocument: PDFEditorDocument?
    private var appliedReadingMode: ReadingMode?
    private var appliedZoomMode: ZoomMode?
    private var formMonitor: Timer?
    private var formTimerTarget: FormMonitorTimerTarget?
    private var lastFormFingerprint: Int?
    private var lastFormSnapshot: [PDFEditorDocument.FormValueSnapshot] = []

    func setInteractionEnabled(_ enabled: Bool) {
        guard let pdfView else { return }
        if !enabled {
            pdfView.window?.makeFirstResponder(nil)
        }
        pdfView.isHidden = !enabled
    }

    func connect(pdfView: PDFView, document: PDFEditorDocument) {
        if let folioPDFView = pdfView as? FolioPDFView {
            folioPDFView.editorDocument = document
        }
        if observedView !== pdfView {
            removeObservers()
            observedView = pdfView
            self.pdfView = pdfView
            self.document = document
            appliedReadingMode = nil
            appliedZoomMode = nil
            NotificationCenter.default.addObserver(self, selector: #selector(pageChanged(_:)), name: .PDFViewPageChanged, object: pdfView)
            NotificationCenter.default.addObserver(self, selector: #selector(scaleChanged(_:)), name: .PDFViewScaleChanged, object: pdfView)
            NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged(_:)), name: .PDFViewSelectionChanged, object: pdfView)
            NotificationCenter.default.addObserver(self, selector: #selector(annotationHit(_:)), name: .PDFViewAnnotationHit, object: pdfView)
        }

        if observedDocument !== document {
            if let observedDocument {
                NotificationCenter.default.removeObserver(self, name: .folioDocumentContentDidChange, object: observedDocument)
            }
            observedDocument = document
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(documentContentDidChange(_:)),
                name: .folioDocumentContentDidChange,
                object: document
            )
        }

        if pdfView.document !== document.pdfDocument {
            stopFormMonitoring()
            pdfView.document = document.pdfDocument
            pdfView.layoutDocumentView()
            DispatchQueue.main.async { [weak self, weak pdfView] in
                guard let self, let pdfView else { return }
                self.configureInitialScale(in: pdfView)
                self.syncCurrentPage()
            }
        }
        setInteractionEnabled(!document.isOCRInProgress)
        startFormMonitorIfNeeded()
        configureAppearance(of: pdfView)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func removeObservers() {
        if let observedView {
            NotificationCenter.default.removeObserver(self, name: .PDFViewPageChanged, object: observedView)
            NotificationCenter.default.removeObserver(self, name: .PDFViewScaleChanged, object: observedView)
            NotificationCenter.default.removeObserver(self, name: .PDFViewSelectionChanged, object: observedView)
            NotificationCenter.default.removeObserver(self, name: .PDFViewAnnotationHit, object: observedView)
        }
        if let observedDocument {
            NotificationCenter.default.removeObserver(self, name: .folioDocumentContentDidChange, object: observedDocument)
        }
        stopFormMonitoring()
        observedView = nil
        observedDocument = nil
    }

    @objc private func documentContentDidChange(_ notification: Notification) {
        guard let changedDocument = notification.object as? PDFEditorDocument,
              changedDocument === document,
              let pdfView else { return }
        for page in pdfView.visiblePages {
            pdfView.annotationsChanged(on: page)
        }
        pdfView.needsDisplay = true
    }

    private func configureAppearance(of view: PDFView) {
        view.delegate = self
        view.displayDirection = .vertical
        view.displaysPageBreaks = true
        view.pageBreakMargins = NSEdgeInsets(top: 20, left: 12, bottom: 20, right: 12)
        view.pageShadowsEnabled = true
        view.interpolationQuality = .high
        view.backgroundColor = NSColor.windowBackgroundColor
        view.acceptsDraggedFiles = false
        view.minScaleFactor = 0.1
        view.maxScaleFactor = 8.0
        if view.document != nil, appliedReadingMode == nil {
            applyReadingMode(state?.readingMode ?? .continuous)
        }
    }

    private func configureInitialScale(in view: PDFView) {
        applyReadingMode(state?.readingMode ?? .continuous)
        applyZoom(state?.zoomMode ?? .fitWidth)
    }

    func applyReadingMode(_ mode: ReadingMode) {
        guard let view = pdfView, appliedReadingMode != mode else { return }
        appliedReadingMode = mode
        switch mode {
        case .continuous:
            view.displayMode = .singlePageContinuous
            view.displaysAsBook = false
        case .singlePage:
            view.displayMode = .singlePage
            view.displaysAsBook = false
        case .twoPage:
            view.displayMode = .twoUpContinuous
            view.displaysAsBook = true
        }
        view.layoutDocumentView()
    }

    func applyZoom(_ mode: ZoomMode) {
        guard let view = pdfView, appliedZoomMode != mode else { return }
        appliedZoomMode = mode
        switch mode {
        case .fitWidth:
            view.autoScales = true
        case .fitPage:
            view.autoScales = false
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view else { return }
                let fitted = view.scaleFactorForSizeToFit
                view.scaleFactor = min(max(fitted, view.minScaleFactor), view.maxScaleFactor)
                self.updateCurrentScaleIfNeeded(view.scaleFactor)
            }
        case .actualSize:
            view.autoScales = false
            view.scaleFactor = 1
            updateCurrentScaleIfNeeded(1)
        case .custom(let scale):
            view.autoScales = false
            view.scaleFactor = min(max(scale, view.minScaleFactor), view.maxScaleFactor)
            updateCurrentScaleIfNeeded(view.scaleFactor)
        }
        if view.autoScales {
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view else { return }
                self.updateCurrentScaleIfNeeded(view.scaleFactor)
            }
        }
    }

    func zoomIn() {
        guard let view = pdfView else { return }
        let base = view.autoScales ? view.scaleFactorForSizeToFit : view.scaleFactor
        view.autoScales = false
        view.scaleFactor = min(base * sqrt(2), view.maxScaleFactor)
        updateCurrentScaleIfNeeded(view.scaleFactor)
    }

    func zoomOut() {
        guard let view = pdfView else { return }
        let base = view.autoScales ? view.scaleFactorForSizeToFit : view.scaleFactor
        view.autoScales = false
        view.scaleFactor = max(base / sqrt(2), view.minScaleFactor)
        updateCurrentScaleIfNeeded(view.scaleFactor)
    }

    private func updateCurrentScaleIfNeeded(_ scale: CGFloat) {
        guard abs(currentScale - scale) > 0.001 else { return }
        currentScale = scale
    }

    func goToPage(_ index: Int) {
        guard let pdfView, let document, let page = document.pdfDocument?.page(at: index) else { return }
        pdfView.go(to: page)
        syncCurrentPage()
    }

    func goToNextPage() {
        pdfView?.goToNextPage(nil)
        syncCurrentPage()
    }

    func goToPreviousPage() {
        pdfView?.goToPreviousPage(nil)
        syncCurrentPage()
    }

    func goToSelection(_ selection: PDFSelection) {
        guard let pdfView else { return }
        pdfView.setCurrentSelection(selection, animate: true)
        pdfView.go(to: selection)
        syncCurrentPage()
    }

    func setSearchHighlights(_ selections: [PDFSelection]) {
        selections.forEach { $0.color = NSColor.systemYellow.withAlphaComponent(0.38) }
        pdfView?.highlightedSelections = selections
    }

    func clearSearchHighlights() {
        pdfView?.highlightedSelections = nil
        pdfView?.clearSelection()
    }

    func applyMarkup(_ tool: MarkupTool) {
        guard let document, document.canAnnotate, let pdfView else { return }
        if tool == .note {
            addNote(to: document, pdfView: pdfView)
            return
        }
        if tool == .text {
            addTextBox(to: document, pdfView: pdfView)
            return
        }
        if tool == .signature {
            addSignature(to: document, pdfView: pdfView)
            return
        }
        guard let selection = pdfView.currentSelection, !(selection.string ?? "").isEmpty else {
            NSSound.beep()
            return
        }

        let subtype: PDFAnnotationSubtype
        switch tool {
        case .highlight:
            subtype = .highlight
        case .underline:
            subtype = .underline
        case .strikeOut:
            subtype = .strikeOut
        case .text, .signature, .note:
            return
        }
        let color = state?.markupColor.color ?? .systemYellow

        let lineSelections = selection.selectionsByLine()
        let selections = lineSelections.isEmpty ? [selection] : lineSelections
        document.performMutation(named: tool.title) {
            for line in selections {
                for page in line.pages {
                    let bounds = line.bounds(for: page).insetBy(dx: -1, dy: -1)
                    guard bounds.width > 0, bounds.height > 0 else { continue }
                    let annotation = PDFAnnotation(bounds: bounds, forType: subtype, withProperties: nil)
                    annotation.color = color.withAlphaComponent(tool == .highlight ? 0.45 : 0.9)
                    page.addAnnotation(annotation)
                }
            }
        }
        pdfView.clearSelection()
        pdfView.layoutDocumentView()
    }

    private func addSignature(to document: PDFEditorDocument, pdfView: PDFView) {
        guard let page = pdfView.currentPage,
              let window = pdfView.window else { return }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 470, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Draw Signature"
        panel.isFloatingPanel = true
        panel.contentView = SignaturePanelView(
            onCancel: { [weak window, weak panel] in
                guard let window, let panel else { return }
                window.endSheet(panel)
            },
            onUse: { [weak self, weak window, weak panel] drawing in
                guard let self, let window, let panel else { return }
                window.endSheet(panel)
                self.insertSignature(drawing, on: page, in: document, pdfView: pdfView)
            }
        )
        window.beginSheet(panel, completionHandler: nil)
    }

    private func insertSignature(_ drawing: SignatureDrawing, on page: PDFPage, in document: PDFEditorDocument, pdfView: PDFView) {
        guard let pdf = document.pdfDocument, pdf.index(for: page) != NSNotFound else { return }
        let pageBounds = page.bounds(for: .cropBox)
        let box = CGRect(
            x: pageBounds.minX + 40,
            y: pageBounds.midY - 40,
            width: min(260, pageBounds.width - 80),
            height: min(100, pageBounds.height - 80)
        )
        document.performMutation(named: "Add Signature") {
            let annotation = PDFAnnotation(bounds: box, forType: .ink, withProperties: nil)
            annotation.color = state?.markupColor.color ?? .black
            let scaleX = box.width / drawing.canvasSize.width
            let scaleY = box.height / drawing.canvasSize.height
            for stroke in drawing.strokes {
                guard let first = stroke.first else { continue }
                let path = NSBezierPath()
                path.move(to: CGPoint(x: first.x * scaleX, y: box.height - first.y * scaleY))
                for point in stroke.dropFirst() {
                    path.line(to: CGPoint(x: point.x * scaleX, y: box.height - point.y * scaleY))
                }
                annotation.add(path)
            }
            page.addAnnotation(annotation)
        }
        pdfView.layoutDocumentView()
    }

    private func addTextBox(to document: PDFEditorDocument, pdfView: PDFView) {
        guard let page = pdfView.currentPage else { return }
        let alert = NSAlert()
        alert.messageText = "Add Text Box"
        alert.informativeText = "Write text to place on this page."
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: "")
        field.placeholderString = "Text"
        field.frame.size = NSSize(width: 300, height: 24)
        alert.accessoryView = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let contents = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !contents.isEmpty else { return }
        let pageBounds = page.bounds(for: .cropBox)
        let box = CGRect(x: pageBounds.minX + 40, y: pageBounds.midY, width: min(360, pageBounds.width - 80), height: 44)
        document.performMutation(named: "Add Text Box") {
            let annotation = PDFAnnotation(bounds: box, forType: .freeText, withProperties: nil)
            annotation.contents = contents
            annotation.font = NSFont.systemFont(ofSize: 14)
            annotation.fontColor = state?.markupColor.color ?? .labelColor
            annotation.color = .clear
            page.addAnnotation(annotation)
        }
        pdfView.layoutDocumentView()
    }

    private func addNote(to document: PDFEditorDocument, pdfView: PDFView) {
        guard let page = pdfView.currentPage else { return }
        let alert = NSAlert()
        alert.messageText = "Add Note"
        alert.informativeText = "Write a note for this page."
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: "")
        field.placeholderString = "Note"
        field.frame.size = NSSize(width: 300, height: 24)
        alert.accessoryView = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let contents = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !contents.isEmpty else { return }
        let pageBounds = page.bounds(for: .cropBox)
        let noteBounds = CGRect(x: pageBounds.minX + 28, y: pageBounds.maxY - 56, width: 24, height: 24)
        document.performMutation(named: "Add Note") {
            let note = PDFAnnotation(bounds: noteBounds, forType: .text, withProperties: nil)
            note.color = state?.markupColor.color ?? .systemYellow
            note.contents = contents
            page.addAnnotation(note)
        }
        pdfView.layoutDocumentView()
    }

    private func syncCurrentPage() {
        guard let pdfView, let document, let page = pdfView.currentPage, let pdf = document.pdfDocument else { return }
        let index = pdf.index(for: page)
        guard index != NSNotFound else { return }
        if state?.currentPageIndex != index {
            state?.currentPageIndex = index
        }
        let pageLabel = "\(index + 1)"
        if state?.pageInput != pageLabel {
            state?.pageInput = pageLabel
        }
        if state?.selectedPages.isEmpty == true {
            state?.selectedPages = [index]
        }
    }

    @objc private func pageChanged(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.syncCurrentPage()
        }
    }

    @objc private func scaleChanged(_ notification: Notification) {
        guard let pdfView else { return }
        DispatchQueue.main.async { [weak self, weak pdfView] in
            guard let self, let pdfView else { return }
            self.updateCurrentScaleIfNeeded(pdfView.scaleFactor)
        }
    }

    @objc private func selectionChanged(_ notification: Notification) {
        objectWillChange.send()
    }

    @objc private func annotationHit(_ notification: Notification) {
        startFormMonitorIfNeeded()
    }

    private func startFormMonitorIfNeeded() {
        guard formMonitor == nil,
              let document,
              document.canEditForms,
              let fingerprint = document.formValueFingerprint() else { return }
        lastFormFingerprint = fingerprint
        lastFormSnapshot = document.formValueSnapshot()
        let target = FormMonitorTimerTarget(owner: self)
        formTimerTarget = target
        formMonitor = Timer.scheduledTimer(timeInterval: 0.25, target: target, selector: #selector(FormMonitorTimerTarget.tick(_:)), userInfo: nil, repeats: true)
    }

    private func stopFormMonitoring() {
        formMonitor?.invalidate()
        formMonitor = nil
        formTimerTarget = nil
        lastFormFingerprint = nil
        lastFormSnapshot = []
    }

    func resetFormMonitoring() {
        stopFormMonitoring()
        startFormMonitorIfNeeded()
    }

    fileprivate func formMonitorTick() {
        guard let document, document.canEditForms else {
            stopFormMonitoring()
            return
        }
        guard let current = document.formValueFingerprint() else {
            stopFormMonitoring()
            return
        }
        if lastFormFingerprint == nil {
            lastFormFingerprint = current
        } else if current != lastFormFingerprint {
            let before = lastFormSnapshot
            lastFormFingerprint = current
            lastFormSnapshot = document.formValueSnapshot()
            document.recordFormEdit(before: before)
        }
    }

    func flushFormState() {
        formMonitorTick()
    }

    func selectedText() -> String? {
        pdfView?.currentSelection?.string
    }
}
