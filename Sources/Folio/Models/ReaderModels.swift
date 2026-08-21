import AppKit
import PDFKit
import SwiftUI

enum SidebarMode: String, CaseIterable, Identifiable {
    case pages
    case outline

    var id: Self { self }

    var title: String {
        switch self {
        case .pages: return "Pages"
        case .outline: return "Outline"
        }
    }

    var symbolName: String {
        switch self {
        case .pages: return "rectangle.split.3x1"
        case .outline: return "list.bullet.indent"
        }
    }
}

enum ReadingMode: String, CaseIterable, Identifiable {
    case continuous
    case singlePage
    case twoPage

    var id: Self { self }

    var title: String {
        switch self {
        case .continuous: return "Continuous"
        case .singlePage: return "Single Page"
        case .twoPage: return "Two Pages"
        }
    }

    var symbolName: String {
        switch self {
        case .continuous: return "rectangle.topthird.inset.filled"
        case .singlePage: return "rectangle.portrait"
        case .twoPage: return "rectangle.split.2x1"
        }
    }
}

enum ZoomMode: Equatable {
    case fitWidth
    case fitPage
    case actualSize
    case custom(CGFloat)

    var title: String {
        switch self {
        case .fitWidth: return "Fit Width"
        case .fitPage: return "Fit Page"
        case .actualSize: return "Actual Size"
        case .custom(let scale): return "\(Int(scale * 100))%"
        }
    }
}

enum MarkupTool: String, CaseIterable, Identifiable {
    case highlight
    case underline
    case strikeOut
    case text
    case signature
    case note

    var id: Self { self }

    var title: String {
        switch self {
        case .highlight: return "Highlight"
        case .underline: return "Underline"
        case .strikeOut: return "Strikethrough"
        case .text: return "Add Text Box"
        case .signature: return "Draw Signature"
        case .note: return "Add Note"
        }
    }

    var symbolName: String {
        switch self {
        case .highlight: return "highlighter"
        case .underline: return "underline"
        case .strikeOut: return "strikethrough"
        case .text: return "textformat"
        case .signature: return "signature"
        case .note: return "note.text.badge.plus"
        }
    }
}

enum MarkupColor: String, CaseIterable, Identifiable {
    case yellow
    case orange
    case red
    case green
    case blue
    case purple
    case black

    var id: Self { self }

    var title: String {
        rawValue.capitalized
    }

    var color: NSColor {
        switch self {
        case .yellow: return .systemYellow
        case .orange: return .systemOrange
        case .red: return .systemRed
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .purple: return .systemPurple
        case .black: return .black
        }
    }
}

struct OutlineEntry: Identifiable {
    let id: UUID
    let title: String
    let pageIndex: Int?
    let depth: Int
}

@MainActor
final class DocumentViewState: ObservableObject {
    let document: PDFEditorDocument
    let pdfViewModel = PDFViewModel()

    @Published var sidebarMode: SidebarMode = .pages
    @Published var isSidebarVisible = true
    @Published var readingMode: ReadingMode = .continuous
    @Published var zoomMode: ZoomMode = .fitWidth
    @Published var markupColor: MarkupColor = .yellow
    @Published var currentPageIndex = 0
    @Published var pageInput = "1"
    @Published var selectedPages: Set<Int> = [0]
    @Published var isSearchVisible = false
    @Published var searchQuery = ""
    @Published private(set) var searchFocusRequest = 0
    @Published private(set) var searchResults: [PDFSelection] = []
    @Published private(set) var searchResultIndex = 0
    @Published private(set) var isSearching = false
    @Published private(set) var searchMessage: String?
    @Published private(set) var isRecognizingText = false
    @Published private(set) var isCancellingOCR = false

    private var searchTask: Task<Void, Never>?
    private var ocrTask: Task<Void, Never>?
    private var formFieldsPanelController: FormFieldsPanelController?
    private let searchCoordinator: PDFSearchCoordinator
    private var searchGeneration = 0

    init(document: PDFEditorDocument) {
        self.document = document
        self.searchCoordinator = PDFSearchCoordinator()
        pdfViewModel.state = self
        searchCoordinator.state = self
    }

    deinit {
        searchTask?.cancel()
        ocrTask?.cancel()
    }

    var pageCount: Int { document.pageCount }
    var hasSearchResults: Bool { !searchResults.isEmpty }
    var searchCountLabel: String {
        guard !isSearching else { return "Searching…" }
        guard !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
        guard !searchResults.isEmpty else { return "No matches" }
        return "\(searchResultIndex + 1) of \(searchResults.count)"
    }

    func connect(pdfView: PDFView) {
        pdfViewModel.connect(pdfView: pdfView, document: document)
        applySearchHighlights()
    }

    func selectPage(_ index: Int, extendingSelection: Bool = false, togglingSelection: Bool = false) {
        guard pageCount > 0, (0..<pageCount).contains(index) else { return }
        if togglingSelection {
            if selectedPages.contains(index), selectedPages.count > 1 {
                selectedPages.remove(index)
            } else {
                selectedPages.insert(index)
            }
        } else if extendingSelection, let anchor = selectedPages.sorted().first {
            let range = min(anchor, index)...max(anchor, index)
            selectedPages = Set(range)
        } else {
            selectedPages = [index]
        }
        goToPage(index)
    }

    func goToPage(_ index: Int) {
        guard pageCount > 0 else { return }
        let clamped = min(max(index, 0), pageCount - 1)
        currentPageIndex = clamped
        pageInput = "\(clamped + 1)"
        pdfViewModel.goToPage(clamped)
    }

    func commitPageInput() {
        let normalized = pageInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let requested = Int(normalized) else {
            pageInput = "\(currentPageIndex + 1)"
            return
        }
        goToPage(requested - 1)
    }

    func goToNextPage() { pdfViewModel.goToNextPage() }
    func goToPreviousPage() { pdfViewModel.goToPreviousPage() }

    func setZoom(_ mode: ZoomMode) {
        zoomMode = mode
        pdfViewModel.applyZoom(mode)
    }

    func zoomIn() {
        pdfViewModel.zoomIn()
        zoomMode = .custom(pdfViewModel.currentScale)
    }

    func zoomOut() {
        pdfViewModel.zoomOut()
        zoomMode = .custom(pdfViewModel.currentScale)
    }

    func setReadingMode(_ mode: ReadingMode) {
        readingMode = mode
        pdfViewModel.applyReadingMode(mode)
        if mode == .continuous {
            setZoom(.fitWidth)
        } else {
            setZoom(.fitPage)
        }
    }

    func setMarkupColor(_ color: MarkupColor) {
        markupColor = color
    }

    func toggleSearch() {
        isSearchVisible.toggle()
        if !isSearchVisible {
            searchQuery = ""
            clearSearch()
        }
    }

    func focusSearch() {
        searchFocusRequest &+= 1
        isSearchVisible = true
    }

    func searchQueryChanged() {
        searchTask?.cancel()
        searchGeneration &+= 1
        let generation = searchGeneration
        searchCoordinator.cancel()
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            clearSearch()
            return
        }
        isSearching = true
        searchMessage = nil
        searchResults = []
        searchResultIndex = 0
        pdfViewModel.clearSearchHighlights()
        searchTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(140))
            } catch {
                return
            }
            guard let self, !Task.isCancelled,
                  let pdf = self.document.pdfDocument,
                  self.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) == query,
                  generation == self.searchGeneration else { return }
            // PDFKit performs this search asynchronously and reports matches on the
            // main queue, keeping typing and scrolling responsive in long documents.
            self.searchCoordinator.start(query: query, in: pdf, generation: generation)
        }
    }

    func searchDidReceivePartialResults(_ matches: [PDFSelection], generation: Int) {
        guard generation == searchGeneration, !matches.isEmpty else { return }
        if searchResults.isEmpty || matches.count.isMultiple(of: 25) {
            let preservedIndex = searchResults.isEmpty ? nil : min(searchResultIndex, matches.count - 1)
            searchResults = matches
            searchResultIndex = preservedIndex ?? 0
            pdfViewModel.setSearchHighlights(matches)
            if preservedIndex == nil, let first = matches.first {
                pdfViewModel.goToSelection(first)
            }
        }
    }

    func searchDidFinish(_ matches: [PDFSelection], generation: Int) {
        guard generation == searchGeneration else { return }
        let preservedIndex = searchResults.isEmpty ? nil : min(searchResultIndex, max(matches.count - 1, 0))
        searchResults = matches
        searchResultIndex = preservedIndex ?? 0
        isSearching = false
        searchMessage = matches.isEmpty ? "No matches" : nil
        applySearchHighlights()
        if preservedIndex == nil, let first = matches.first {
            pdfViewModel.goToSelection(first)
        }
    }

    func clearSearch() {
        searchTask?.cancel()
        searchGeneration &+= 1
        searchCoordinator.cancel()
        searchResults = []
        searchResultIndex = 0
        isSearching = false
        searchMessage = nil
        pdfViewModel.clearSearchHighlights()
    }

    func selectSearchResult(_ index: Int) {
        guard searchResults.indices.contains(index) else { return }
        searchResultIndex = index
        pdfViewModel.goToSelection(searchResults[index])
    }

    func searchResultSnippet(_ selection: PDFSelection) -> String {
        guard let page = selection.pages.first,
              let text = page.string,
              selection.numberOfTextRanges(on: page) > 0 else {
            return selection.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Match"
        }
        let range = selection.range(at: 0, on: page)
        guard range.location != NSNotFound else { return selection.string ?? "Match" }
        let utf16 = text.utf16
        let start = max(0, range.location - 38)
        let end = min(utf16.count, range.location + max(range.length, 1) + 54)
        let startIndex = utf16.index(utf16.startIndex, offsetBy: start)
        let endIndex = utf16.index(utf16.startIndex, offsetBy: end)
        let context = String(decoding: utf16[startIndex..<endIndex], as: UTF16.self)
        return context.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func searchResultPage(_ selection: PDFSelection) -> Int? {
        guard let page = selection.pages.first, let pdf = document.pdfDocument else { return nil }
        let index = pdf.index(for: page)
        return index == NSNotFound ? nil : index
    }

    func selectNextSearchResult() {
        guard !searchResults.isEmpty else { return }
        searchResultIndex = (searchResultIndex + 1) % searchResults.count
        pdfViewModel.goToSelection(searchResults[searchResultIndex])
    }

    func selectPreviousSearchResult() {
        guard !searchResults.isEmpty else { return }
        searchResultIndex = (searchResultIndex - 1 + searchResults.count) % searchResults.count
        pdfViewModel.goToSelection(searchResults[searchResultIndex])
    }

    private func applySearchHighlights() {
        pdfViewModel.setSearchHighlights(searchResults)
    }

    func applyMarkup(_ tool: MarkupTool) {
        pdfViewModel.applyMarkup(tool)
    }

    func showFormFields() {
        guard document.hasFormFields,
              let parent = pdfViewModel.pdfView?.window else { return }
        if let existing = formFieldsPanelController, existing.window?.isVisible == true {
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        let controller = FormFieldsPanelController(document: document)
        formFieldsPanelController = controller
        controller.present(from: parent)
    }

    func recognizeText() {
        guard !isRecognizingText,
              document.pdfDocument != nil,
              document.beginOCR() else { return }
        clearSearch()
        isRecognizingText = true
        isCancellingOCR = false
        pdfViewModel.setInteractionEnabled(false)
        let editorDocument = document
        editorDocument.flushFormStates()
        let sourceRevision = editorDocument.revision
        let presentationWindow = pdfViewModel.pdfView?.window ?? editorDocument.activeWindow
        ocrTask = Task { @MainActor [weak self, editorDocument] in
            defer {
                editorDocument.endOCR()
                self?.pdfViewModel.setInteractionEnabled(true)
                self?.isCancellingOCR = false
            }
            guard let self else { return }
            do {
                let recognizedData = try await editorDocument.recognizedTextData()
                try Task.checkCancellation()
                try editorDocument.replace(
                    with: recognizedData,
                    actionName: "Recognize Text",
                    expectedRevision: sourceRevision
                )
                self.isRecognizingText = false
            } catch is CancellationError {
                self.isRecognizingText = false
            } catch {
                self.isRecognizingText = false
                presentError(error, informativeText: "Folio kept the current document unchanged.", in: presentationWindow)
            }
        }
    }

    func cancelOCR() {
        guard isRecognizingText else { return }
        isCancellingOCR = true
        ocrTask?.cancel()
    }

    func deleteSelectedPages() {
        guard selectedPages.count < pageCount else { return }
        clearSearch()
        let deleted = document.deletePages(at: selectedPages)
        guard deleted else { return }
        normalizeSelection()
    }

    func rotateSelectedPages(by degrees: Int) {
        guard !selectedPages.isEmpty else { return }
        clearSearch()
        document.rotatePages(at: selectedPages, by: degrees)
    }

    func duplicateSelectedPages() {
        guard !selectedPages.isEmpty else { return }
        clearSearch()
        document.duplicatePages(at: selectedPages)
        normalizeSelection()
    }

    func movePage(from source: Int, to target: Int) {
        guard document.canEditPages, source != target else { return }
        clearSearch()
        document.movePage(from: source, to: target)
        let adjustedTarget = target > source ? target - 1 : target
        selectedPages = [max(0, min(adjustedTarget, max(0, pageCount - 1)))]
        goToPage(adjustedTarget)
    }

    func normalizeSelection() {
        guard pageCount > 0 else {
            selectedPages = []
            currentPageIndex = 0
            pageInput = "0"
            return
        }
        let valid = selectedPages.filter { (0..<pageCount).contains($0) }
        selectedPages = valid.isEmpty ? [min(currentPageIndex, pageCount - 1)] : Set(valid)
        goToPage(min(currentPageIndex, pageCount - 1))
    }

    func outlineEntries() -> [OutlineEntry] {
        guard let root = document.pdfDocument?.outlineRoot else { return [] }
        var result: [OutlineEntry] = []
        appendOutlineChildren(of: root, depth: 0, into: &result)
        return result
    }

    private func appendOutlineChildren(of outline: PDFOutline, depth: Int, into result: inout [OutlineEntry]) {
        for index in 0..<outline.numberOfChildren {
            guard let child = outline.child(at: index) else { continue }
            let destinationPage = child.destination?.page
            let pageIndex = destinationPage.flatMap { document.pdfDocument?.index(for: $0) }
            result.append(OutlineEntry(id: UUID(), title: child.label ?? "Untitled", pageIndex: pageIndex, depth: depth))
            appendOutlineChildren(of: child, depth: depth + 1, into: &result)
        }
    }
}
