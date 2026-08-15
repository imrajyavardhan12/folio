import AppKit
import Combine
import PDFKit

@MainActor
final class NativeDocumentToolbarView: NSView, NSTextFieldDelegate {
    private let document: PDFEditorDocument
    private let state: DocumentViewState

    private let sidebarButton: NSButton
    private let navigationMenuButton: NSPopUpButton
    private let previousPageButton: NSButton
    private let pageField: NSTextField
    private let pageCountLabel: NSTextField
    private let nextPageButton: NSButton
    private let zoomMenuButton: NSPopUpButton
    private let searchButton: NSButton
    private let searchField: NSSearchField
    private let annotationMenuButton: NSPopUpButton
    private let moreMenuButton: NSPopUpButton
    private let navigationMenu = NSMenu(title: "Sidebar and Reading Mode")
    private let zoomMenu = NSMenu(title: "Zoom")
    private let annotationMenu = NSMenu(title: "Annotate")
    private let moreMenu = NSMenu(title: "More Actions")
    private var stateSubscription: AnyCancellable?
    private var isShowingSearchField = false

    init(document: PDFEditorDocument, state: DocumentViewState) {
        self.document = document
        self.state = state
        sidebarButton = Self.iconButton("sidebar.leading", label: "Hide Sidebar")
        navigationMenuButton = Self.menuButton("rectangle.split.3x1", label: "Sidebar and reading mode")
        previousPageButton = Self.iconButton("chevron.left", label: "Previous Page")
        pageField = NSTextField(string: "1")
        pageCountLabel = NSTextField(labelWithString: "of 0")
        nextPageButton = Self.iconButton("chevron.right", label: "Next Page")
        zoomMenuButton = Self.menuButton("magnifyingglass", label: "Zoom")
        searchButton = Self.iconButton("text.magnifyingglass", label: "Search document")
        searchField = NSSearchField()
        annotationMenuButton = Self.menuButton("highlighter", label: "Annotate document")
        moreMenuButton = Self.menuButton("ellipsis.circle", label: "More document actions")
        super.init(frame: .zero)

        setAccessibilityElement(false)
        translatesAutoresizingMaskIntoConstraints = false
        buildMenus()
        configureControls()
        buildLayout()
        stateSubscription = state.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.refreshControls()
            }
        }
        refreshControls()
    }

    required init?(coder: NSCoder) {
        fatalError("Toolbar is created programmatically")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 650, height: 30)
    }

    private static func iconButton(_ symbolName: String, label: String) -> NSButton {
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: label) ?? NSImage()
        let button = NSButton(image: image, target: nil, action: nil)
        configureButton(button, label: label)
        return button
    }

    private static func menuButton(_ symbolName: String, label: String) -> NSPopUpButton {
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: label) ?? NSImage()
        let button = NSPopUpButton(frame: .zero, pullsDown: true)
        button.image = image
        configureButton(button, label: label)
        return button
    }

    private static func configureButton(_ button: NSButton, label: String) {
        button.isBordered = false
        button.imageScaling = .scaleProportionallyDown
        button.setAccessibilityLabel(label)
        button.toolTip = label
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 26).isActive = true
        button.heightAnchor.constraint(equalToConstant: 26).isActive = true
    }

    private func configureControls() {
        sidebarButton.target = self
        sidebarButton.action = #selector(toggleSidebar(_:))
        previousPageButton.target = self
        previousPageButton.action = #selector(previousPage(_:))
        nextPageButton.target = self
        nextPageButton.action = #selector(nextPage(_:))
        searchButton.target = self
        searchButton.action = #selector(find(_:))
        searchField.placeholderString = "Search in document"
        searchField.sendsSearchStringImmediately = true
        searchField.setAccessibilityLabel("Search document")
        searchField.toolTip = "Search in document"
        searchField.target = self
        searchField.action = #selector(searchFieldChanged(_:))
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.widthAnchor.constraint(equalToConstant: 180).isActive = true
        searchField.heightAnchor.constraint(equalToConstant: 22).isActive = true
        searchField.isHidden = true
        pageField.isBezeled = true
        pageField.bezelStyle = .roundedBezel
        pageField.isEditable = true
        pageField.isSelectable = true
        pageField.usesSingleLineMode = true
        pageField.alignment = .center
        pageField.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        pageField.placeholderString = "Page"
        pageField.setAccessibilityLabel("Page number")
        pageField.toolTip = "Page number"
        pageField.target = self
        pageField.action = #selector(commitPage(_:))
        pageField.delegate = self
        pageField.translatesAutoresizingMaskIntoConstraints = false
        pageField.widthAnchor.constraint(equalToConstant: 42).isActive = true
        pageField.heightAnchor.constraint(equalToConstant: 22).isActive = true

        pageCountLabel.font = NSFont.systemFont(ofSize: 11)
        pageCountLabel.textColor = .secondaryLabelColor
        pageCountLabel.setAccessibilityLabel("Page count")
        pageCountLabel.setContentHuggingPriority(.required, for: .horizontal)
        pageCountLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        navigationMenuButton.menu = navigationMenu
        zoomMenuButton.menu = zoomMenu
        annotationMenuButton.menu = annotationMenu
        moreMenuButton.menu = moreMenu
    }

    private func buildLayout() {
        let pageGroup = NSStackView(views: [previousPageButton, pageField, pageCountLabel, nextPageButton])
        pageGroup.orientation = .horizontal
        pageGroup.alignment = .centerY
        pageGroup.spacing = 2
        pageGroup.translatesAutoresizingMaskIntoConstraints = false

        let separatorOne = Self.separator()
        let separatorTwo = Self.separator()
        let stack = NSStackView(views: [sidebarButton, navigationMenuButton, separatorOne, pageGroup, separatorTwo, zoomMenuButton, searchButton, searchField, annotationMenuButton, moreMenuButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 30)
        ])
    }

    private static func separator() -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.separatorColor.cgColor
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalToConstant: 1).isActive = true
        view.heightAnchor.constraint(equalToConstant: 18).isActive = true
        return view
    }

    private func buildMenus() {
        navigationMenu.autoenablesItems = false
        addMenuHeader(to: navigationMenu, title: "Sidebar and Reading Mode", symbol: "rectangle.split.3x1")
        addMenuItem(to: navigationMenu, title: "Pages", symbol: "rectangle.split.3x1", action: #selector(selectSidebarMode(_:)), value: SidebarMode.pages.rawValue)
        addMenuItem(to: navigationMenu, title: "Outline", symbol: "list.bullet.indent", action: #selector(selectSidebarMode(_:)), value: SidebarMode.outline.rawValue)
        navigationMenu.addItem(.separator())
        for mode in ReadingMode.allCases {
            addMenuItem(to: navigationMenu, title: mode.title, symbol: mode.symbolName, action: #selector(selectReadingMode(_:)), value: mode.rawValue)
        }

        zoomMenu.autoenablesItems = false
        addMenuHeader(to: zoomMenu, title: "Zoom", symbol: "magnifyingglass")
        addMenuItem(to: zoomMenu, title: "Fit Width", symbol: "arrow.left.and.right", action: #selector(selectZoom(_:)), value: "fitWidth")
        addMenuItem(to: zoomMenu, title: "Fit Page", symbol: "arrow.up.left.and.arrow.down.right", action: #selector(selectZoom(_:)), value: "fitPage")
        addMenuItem(to: zoomMenu, title: "Actual Size", symbol: "1.square", action: #selector(selectZoom(_:)), value: "actualSize")
        zoomMenu.addItem(.separator())
        addMenuItem(to: zoomMenu, title: "Zoom Out", symbol: "minus.magnifyingglass", action: #selector(zoomOut(_:)))
        addMenuItem(to: zoomMenu, title: "Zoom In", symbol: "plus.magnifyingglass", action: #selector(zoomIn(_:)))

        annotationMenu.autoenablesItems = false
        addMenuHeader(to: annotationMenu, title: "Annotate", symbol: "highlighter")
        for tool in MarkupTool.allCases {
            addMenuItem(to: annotationMenu, title: tool.title, symbol: tool.symbolName, action: #selector(applyMarkup(_:)), value: tool.rawValue)
        }

        moreMenu.autoenablesItems = false
        addMenuHeader(to: moreMenu, title: "More Actions", symbol: "ellipsis.circle")
        addMenuItem(to: moreMenu, title: "Insert Pages from PDF…", symbol: "doc.badge.plus", action: #selector(insertPages(_:)))
        addMenuItem(to: moreMenu, title: "Recognize Text in Document…", symbol: "text.viewfinder", action: #selector(recognizeText(_:)))
        moreMenu.addItem(.separator())
        addMenuItem(to: moreMenu, title: "Rotate Clockwise", symbol: "rotate.right", action: #selector(rotateClockwise(_:)))
        addMenuItem(to: moreMenu, title: "Rotate Counterclockwise", symbol: "rotate.left", action: #selector(rotateCounterclockwise(_:)))
        addMenuItem(to: moreMenu, title: "Duplicate Pages", symbol: "plus.square.on.square", action: #selector(duplicatePages(_:)))
        addMenuItem(to: moreMenu, title: "Extract Pages…", symbol: "arrow.up.doc", action: #selector(extractPages(_:)))
        moreMenu.addItem(.separator())
        addMenuItem(to: moreMenu, title: "Save a Copy…", action: #selector(saveCopy(_:)))
        addMenuItem(to: moreMenu, title: "Print…", action: #selector(printDocument(_:)))
        moreMenu.addItem(.separator())
        addMenuItem(to: moreMenu, title: "Delete Pages", action: #selector(deletePages(_:)))
    }

    private func addMenuHeader(to menu: NSMenu, title: String, symbol: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        menu.addItem(item)
    }

    private func addMenuItem(to menu: NSMenu, title: String, symbol: String? = nil, action: Selector, value: String? = nil) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        if let symbol {
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        }
        item.target = self
        item.representedObject = value
        menu.addItem(item)
    }

    private func refreshControls() {
        sidebarButton.setAccessibilityLabel(state.isSidebarVisible ? "Hide Sidebar" : "Show Sidebar")
        sidebarButton.toolTip = state.isSidebarVisible ? "Hide Sidebar" : "Show Sidebar"
        sidebarButton.contentTintColor = state.isSidebarVisible ? .controlAccentColor : .secondaryLabelColor
        let showingSearch = state.isSearchVisible
        searchButton.isHidden = showingSearch
        searchField.isHidden = !showingSearch
        if searchField.stringValue != state.searchQuery {
            searchField.stringValue = state.searchQuery
        }
        if showingSearch != isShowingSearchField {
            isShowingSearchField = showingSearch
            if showingSearch {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.state.isSearchVisible else { return }
                    self.window?.makeFirstResponder(self.searchField)
                }
            }
        }
        pageField.stringValue = state.pageInput
        pageCountLabel.stringValue = "of \(document.pageCount)"
        previousPageButton.isEnabled = state.currentPageIndex > 0
        nextPageButton.isEnabled = state.currentPageIndex < document.pageCount - 1
        setMenuState(
            navigationMenu,
            matching: state.sidebarMode.rawValue,
            allowedValues: Set(SidebarMode.allCases.map(\.rawValue))
        )
        setMenuState(
            navigationMenu,
            matching: state.readingMode.rawValue,
            allowedValues: Set(ReadingMode.allCases.map(\.rawValue))
        )
        switch state.zoomMode {
        case .fitWidth: setMenuState(zoomMenu, matching: "fitWidth", allowedValues: ["fitWidth", "fitPage", "actualSize"])
        case .fitPage: setMenuState(zoomMenu, matching: "fitPage", allowedValues: ["fitWidth", "fitPage", "actualSize"])
        case .actualSize: setMenuState(zoomMenu, matching: "actualSize", allowedValues: ["fitWidth", "fitPage", "actualSize"])
        case .custom: setMenuState(zoomMenu, matching: nil, allowedValues: ["fitWidth", "fitPage", "actualSize"])
        }
        for item in annotationMenu.items where item.action != nil { item.isEnabled = document.canAnnotate }
        moreMenu.items.first(where: { $0.title == "Insert Pages from PDF…" })?.isEnabled = document.canEditPages
        if let recognize = moreMenu.items.first(where: { $0.title == "Recognize Text in Document…" }) {
            recognize.isEnabled = document.pdfDocument?.isLocked == false && !state.isRecognizingText
        }
        let pageEditEnabled = document.canEditPages && !state.selectedPages.isEmpty
        for title in ["Rotate Clockwise", "Rotate Counterclockwise", "Duplicate Pages"] {
            moreMenu.items.first(where: { $0.title == title })?.isEnabled = pageEditEnabled
        }
        moreMenu.items.first(where: { $0.title == "Extract Pages…" })?.isEnabled = document.canExtractPages && !state.selectedPages.isEmpty
        moreMenu.items.first(where: { $0.title == "Delete Pages" })?.isEnabled = pageEditEnabled && document.pageCount > 1 && state.selectedPages.count < document.pageCount
    }

    private func setMenuState(_ menu: NSMenu, matching value: String?, allowedValues: Set<String>) {
        for item in menu.items {
            guard let represented = item.representedObject as? String, allowedValues.contains(represented) else { continue }
            item.state = represented == value ? .on : .off
        }
    }

    @objc private func toggleSidebar(_ sender: Any?) { state.isSidebarVisible.toggle() }
    @objc private func previousPage(_ sender: Any?) { state.goToPreviousPage() }
    @objc private func nextPage(_ sender: Any?) { state.goToNextPage() }
    @objc private func commitPage(_ sender: Any?) { state.commitPageInput() }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard (notification.object as AnyObject?) === pageField else { return }
        state.commitPageInput()
    }

    @objc private func find(_ sender: Any?) { state.focusSearch() }
    @objc private func searchFieldChanged(_ sender: NSSearchField) {
        state.searchQuery = sender.stringValue
        state.searchQueryChanged()
    }
    @objc private func selectSidebarMode(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String, let mode = SidebarMode(rawValue: value) else { return }
        state.sidebarMode = mode
        state.isSidebarVisible = true
    }
    @objc private func selectReadingMode(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String, let mode = ReadingMode(rawValue: value) else { return }
        state.setReadingMode(mode)
    }
    @objc private func selectZoom(_ sender: NSMenuItem) {
        switch sender.representedObject as? String {
        case "fitWidth": state.setZoom(.fitWidth)
        case "fitPage": state.setZoom(.fitPage)
        case "actualSize": state.setZoom(.actualSize)
        default: break
        }
    }
    @objc private func zoomIn(_ sender: Any?) { state.zoomIn() }
    @objc private func zoomOut(_ sender: Any?) { state.zoomOut() }
    @objc private func applyMarkup(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String, let tool = MarkupTool(rawValue: value) else { return }
        state.applyMarkup(tool)
    }
    @objc private func insertPages(_ sender: Any?) { state.insertPagesFromPDF() }
    @objc private func recognizeText(_ sender: Any?) { state.recognizeText() }
    @objc private func rotateClockwise(_ sender: Any?) { state.rotateSelectedPages(by: 90) }
    @objc private func rotateCounterclockwise(_ sender: Any?) { state.rotateSelectedPages(by: -90) }
    @objc private func duplicatePages(_ sender: Any?) { state.duplicateSelectedPages() }
    @objc private func extractPages(_ sender: Any?) { state.extractSelectedPages() }
    @objc private func saveCopy(_ sender: Any?) { state.saveCopy() }
    @objc private func printDocument(_ sender: Any?) { NotificationCenter.default.post(name: .folioPrint, object: nil) }
    @objc private func deletePages(_ sender: Any?) { state.deleteSelectedPages() }
}
