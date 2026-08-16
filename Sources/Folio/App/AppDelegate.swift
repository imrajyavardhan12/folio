import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    private var welcomeWindowController: WelcomeWindowController?
    private weak var recentMenu: NSMenu?
    private weak var lastActiveDocumentWindow: NSWindow?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()
        NotificationCenter.default.addObserver(self, selector: #selector(documentDidOpen(_:)), name: .folioDocumentDidOpen, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(documentDidClose(_:)), name: .folioDocumentDidClose, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(documentWindowBecameKey(_:)), name: NSWindow.didBecomeKeyNotification, object: nil)
        DispatchQueue.main.async { [weak self] in
            self?.showWelcomeIfNeeded()
        }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let documents = NSDocumentController.shared.documents.compactMap { $0 as? PDFEditorDocument }
        if let activeOCRDocument = documents.first(where: { $0.isOCRInProgress && $0.activeWindow != nil })
            ?? documents.first(where: \.isOCRInProgress) {
            let window = activeOCRDocument.activeWindow
                ?? activeOCRDocument.windowControllers.compactMap(\.window).first
            activeOCRDocument.presentOCRInProgressWarning(in: window)
            return .terminateCancel
        }
        for document in documents {
            document.flushFormStates()
            document.refreshDocumentChangeCount()
        }
        guard NSDocumentController.shared.hasEditedDocuments else { return .terminateNow }
        NSDocumentController.shared.reviewUnsavedDocuments(
            withAlertTitle: nil,
            cancellable: true,
            delegate: self,
            didReviewAllSelector: #selector(AppDelegate.documentController(_:didReviewAll:contextInfo:)),
            contextInfo: nil
        )
        return .terminateLater
    }

    @objc(documentController:didReviewAll:contextInfo:)
    private func documentController(_ controller: NSDocumentController, didReviewAll: Bool, contextInfo: UnsafeMutableRawPointer?) {
        NSApp.reply(toApplicationShouldTerminate: didReviewAll)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func application(_ application: NSApplication, openFiles filenames: [String]) {
        open(urls: filenames.map(URL.init(fileURLWithPath:)))
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        open(urls: urls)
    }

    private func buildMainMenu() {
        let mainMenu = NSMenu(title: "Main Menu")

        let appMenu = NSMenu(title: "Folio")
        appMenu.addItem(withTitle: "About Folio", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Services", action: nil, keyEquivalent: "").submenu = NSMenu(title: "Services")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Folio", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h").keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Folio", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appMenuItem = NSMenuItem()
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(menuItem("Open…", action: #selector(openDocument(_:)), key: "o"))
        let recentItem = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        let recent = NSMenu(title: "Open Recent")
        recent.delegate = self
        recentItem.submenu = recent
        recentMenu = recent
        fileMenu.addItem(recentItem)
        fileMenu.addItem(.separator())
        fileMenu.addItem(menuItem("Close Window", action: #selector(NSWindow.performClose(_:)), key: "w"))
        fileMenu.addItem(.separator())
        fileMenu.addItem(menuItem("Save", action: #selector(saveDocument(_:)), key: "s", target: self))
        fileMenu.addItem(menuItem("Save As…", action: #selector(saveDocumentAs(_:)), key: "s", modifiers: [.command, .shift], target: self))
        fileMenu.addItem(menuItem("Revert to Saved", action: #selector(revertDocument(_:)), key: "", target: self))
        fileMenu.addItem(.separator())
        fileMenu.addItem(menuItem("Save a Copy…", action: #selector(saveCopy(_:)), key: "", target: self))
        fileMenu.addItem(menuItem("Print…", action: #selector(printDocument(_:)), key: "p", target: self))
        let fileMenuItem = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(menuItem("Undo", action: #selector(undoDocument(_:)), key: "z", target: self))
        editMenu.addItem(menuItem("Redo", action: #selector(redoDocument(_:)), key: "z", modifiers: [.command, .shift], target: self))
        editMenu.addItem(.separator())
        editMenu.addItem(menuItem("Cut", action: #selector(NSText.cut(_:)), key: "x"))
        editMenu.addItem(menuItem("Copy", action: #selector(NSText.copy(_:)), key: "c"))
        editMenu.addItem(menuItem("Paste", action: #selector(NSText.paste(_:)), key: "v"))
        editMenu.addItem(menuItem("Select All", action: #selector(NSText.selectAll(_:)), key: "a"))
        let editMenuItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(menuItem("Show/Hide Sidebar", action: #selector(toggleSidebar(_:)), key: "1", modifiers: [.command, .option], target: self))
        viewMenu.addItem(.separator())
        viewMenu.addItem(menuItem("Fit Width", action: #selector(fitWidth(_:)), key: "2", modifiers: [.command, .option], target: self))
        viewMenu.addItem(menuItem("Fit Page", action: #selector(fitPage(_:)), key: "3", modifiers: [.command, .option], target: self))
        viewMenu.addItem(menuItem("Actual Size", action: #selector(actualSize(_:)), key: "0", modifiers: [.command], target: self))
        viewMenu.addItem(menuItem("Zoom In", action: #selector(zoomIn(_:)), key: "+", modifiers: [.command], target: self))
        viewMenu.addItem(menuItem("Zoom Out", action: #selector(zoomOut(_:)), key: "-", modifiers: [.command], target: self))
        let viewMenuItem = NSMenuItem(title: "View", action: nil, keyEquivalent: "")
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        let navigateMenu = NSMenu(title: "Navigate")
        navigateMenu.addItem(menuItem("Previous Page", action: #selector(previousPage(_:)), key: "[", modifiers: [.command], target: self))
        navigateMenu.addItem(menuItem("Next Page", action: #selector(nextPage(_:)), key: "]", modifiers: [.command], target: self))
        navigateMenu.addItem(menuItem("Go to Page…", action: #selector(goToPage(_:)), key: "l", target: self))
        navigateMenu.addItem(menuItem("Find…", action: #selector(find(_:)), key: "f", target: self))
        navigateMenu.addItem(menuItem("Find Next", action: #selector(findNext(_:)), key: "g", target: self))
        navigateMenu.addItem(menuItem("Find Previous", action: #selector(findPrevious(_:)), key: "g", modifiers: [.command, .shift], target: self))
        let navigateMenuItem = NSMenuItem(title: "Navigate", action: nil, keyEquivalent: "")
        navigateMenuItem.submenu = navigateMenu
        mainMenu.addItem(navigateMenuItem)

        let toolsMenu = NSMenu(title: "Tools")
        toolsMenu.addItem(menuItem("Form Fields…", action: #selector(showFormFields(_:)), key: "", target: self))
        toolsMenu.addItem(menuItem("Recognize Text in Document…", action: #selector(recognizeText(_:)), key: "", target: self))
        let toolsMenuItem = NSMenuItem(title: "Tools", action: nil, keyEquivalent: "")
        toolsMenuItem.submenu = toolsMenu
        mainMenu.addItem(toolsMenuItem)

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(menuItem("Minimize", action: #selector(NSWindow.performMiniaturize(_:)), key: "m"))
        windowMenu.addItem(menuItem("Zoom", action: #selector(NSWindow.performZoom(_:)), key: ""))
        windowMenu.addItem(.separator())
        windowMenu.addItem(menuItem("Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), key: ""))
        let windowMenuItem = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)
        NSApp.windowsMenu = windowMenu

        let helpMenu = NSMenu(title: "Help")
        helpMenu.addItem(withTitle: "Folio Help", action: #selector(openHelp(_:)), keyEquivalent: "?")
        let helpMenuItem = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
        helpMenuItem.submenu = helpMenu
        mainMenu.addItem(helpMenuItem)
        NSApp.helpMenu = helpMenu

        NSApp.mainMenu = mainMenu
    }

    private func menuItem(_ title: String, action: Selector?, key: String, modifiers: NSEvent.ModifierFlags = [.command], target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = target
        return item
    }

    @objc private func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.title = "Open PDF"
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            self?.open(urls: panel.urls)
        }
    }

    @objc private func saveDocument(_ sender: Any?) {
        guard let document = activeDocumentWindowController?.editorDocument, !document.isOCRInProgress else { return }
        document.save(sender)
    }

    @objc private func saveDocumentAs(_ sender: Any?) {
        guard let document = activeDocumentWindowController?.editorDocument, !document.isOCRInProgress else { return }
        document.saveAs(sender)
    }

    @objc private func revertDocument(_ sender: Any?) {
        guard let document = activeDocumentWindowController?.editorDocument, !document.isOCRInProgress else { return }
        document.revertToSaved(sender)
    }

    @objc private func saveCopy(_ sender: Any?) {
        guard let controller = activeDocumentWindowController else { return }
        controller.state.saveCopy()
    }

    @objc private func printDocument(_ sender: Any?) {
        guard let controller = activeDocumentWindowController,
              controller.editorDocument.canPrint else { return }
        post(.folioPrint, object: controller.window)
    }

    @objc private func undoDocument(_ sender: Any?) {
        guard let controller = activeDocumentWindowController,
              !controller.editorDocument.isOCRInProgress else { return }
        controller.editorDocument.flushFormStates()
        controller.editorDocument.undoManager?.undo()
        controller.editorDocument.refreshDocumentChangeCount()
    }

    @objc private func redoDocument(_ sender: Any?) {
        guard let controller = activeDocumentWindowController,
              !controller.editorDocument.isOCRInProgress else { return }
        controller.editorDocument.flushFormStates()
        controller.editorDocument.undoManager?.redo()
        controller.editorDocument.refreshDocumentChangeCount()
    }

    @objc private func toggleSidebar(_ sender: Any?) { post(.folioToggleSidebar) }
    @objc private func fitWidth(_ sender: Any?) { post(.folioFitWidth) }
    @objc private func fitPage(_ sender: Any?) { post(.folioFitPage) }
    @objc private func actualSize(_ sender: Any?) { post(.folioActualSize) }
    @objc private func zoomIn(_ sender: Any?) { post(.folioZoomIn) }
    @objc private func zoomOut(_ sender: Any?) { post(.folioZoomOut) }
    @objc private func previousPage(_ sender: Any?) { post(.folioPreviousPage) }
    @objc private func nextPage(_ sender: Any?) { post(.folioNextPage) }
    @objc private func goToPage(_ sender: Any?) { post(.folioGoToPage) }
    @objc private func find(_ sender: Any?) { post(.folioToggleSearch) }
    @objc private func findNext(_ sender: Any?) { post(.folioNextSearchResult) }
    @objc private func findPrevious(_ sender: Any?) { post(.folioPreviousSearchResult) }
    @objc private func recognizeText(_ sender: Any?) { post(.folioRecognizeText) }

    @objc private func showFormFields(_ sender: Any?) {
        guard let controller = activeDocumentWindowController else { return }
        controller.state.showFormFields()
    }

    @objc private func openHelp(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Folio"
        alert.informativeText = "Open a PDF to read, search, annotate, organize, save, and print it locally on your Mac."
        alert.runModal()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let controller = activeDocumentWindowController else {
            switch menuItem.action {
            case #selector(saveDocument(_:)), #selector(saveDocumentAs(_:)), #selector(revertDocument(_:)), #selector(printDocument(_:)), #selector(undoDocument(_:)), #selector(redoDocument(_:)), #selector(recognizeText(_:)), #selector(showFormFields(_:)):
                return false
            default:
                return true
            }
        }
        switch menuItem.action {
        case #selector(saveDocument(_:)):
            return controller.editorDocument.isDocumentEdited && !controller.editorDocument.isOCRInProgress
        case #selector(saveDocumentAs(_:)):
            return !controller.editorDocument.isOCRInProgress
        case #selector(revertDocument(_:)):
            return controller.editorDocument.fileURL != nil && controller.editorDocument.isDocumentEdited && !controller.editorDocument.isOCRInProgress
        case #selector(printDocument(_:)):
            return controller.editorDocument.canPrint && controller.window?.attachedSheet == nil
        case #selector(undoDocument(_:)):
            return !controller.editorDocument.isOCRInProgress && controller.editorDocument.undoManager?.canUndo == true
        case #selector(redoDocument(_:)):
            return !controller.editorDocument.isOCRInProgress && controller.editorDocument.undoManager?.canRedo == true
        case #selector(recognizeText(_:)):
            return controller.editorDocument.pdfDocument?.isLocked == false && !controller.editorDocument.isOCRInProgress
        case #selector(showFormFields(_:)):
            return controller.editorDocument.hasFormFields
        default:
            return true
        }
    }

    private var activeDocumentWindow: NSWindow? {
        var window = NSApp.keyWindow
        while let parent = window?.sheetParent {
            window = parent
        }
        if let window, isOwnedDocumentWindow(window) {
            return window
        }
        if let lastActiveDocumentWindow,
           lastActiveDocumentWindow.isVisible,
           isOwnedDocumentWindow(lastActiveDocumentWindow) {
            return lastActiveDocumentWindow
        }
        return NSDocumentController.shared.documents
            .compactMap { $0 as? PDFEditorDocument }
            .flatMap(\.windowControllers)
            .compactMap(\.window)
            .last(where: { $0.isVisible && isOwnedDocumentWindow($0) })
    }

    private func isOwnedDocumentWindow(_ window: NSWindow) -> Bool {
        guard let controller = window.windowController as? PDFWindowController,
              controller.editorDocument.windowControllers.contains(where: { $0.window === window }) else {
            return false
        }
        return NSDocumentController.shared.documents.contains { $0 === controller.editorDocument }
    }

    private var activeDocumentWindowController: PDFWindowController? {
        activeDocumentWindow?.windowController as? PDFWindowController
    }

    private func post(_ name: Notification.Name, object: Any? = nil) {
        let target: Any? = object ?? activeDocumentWindow
        NotificationCenter.default.post(name: name, object: target)
    }

    private func open(urls: [URL]) {
        for url in urls where url.isFileURL {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { [weak self] document, _, error in
                if let error {
                    presentError(error, informativeText: "Folio could not open \(url.lastPathComponent).")
                } else if document != nil {
                    self?.welcomeWindowController?.close()
                    self?.welcomeWindowController = nil
                    NotificationCenter.default.post(name: .folioDocumentDidOpen, object: document)
                }
            }
        }
    }

    private func showWelcomeIfNeeded() {
        guard NSDocumentController.shared.documents.isEmpty else { return }
        guard welcomeWindowController == nil else {
            welcomeWindowController?.showWindow(nil)
            return
        }
        let controller = WelcomeWindowController(
            onOpen: { [weak self] in self?.openDocument(nil) },
            onOpenRecent: { [weak self] url in self?.open(urls: [url]) }
        )
        welcomeWindowController = controller
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func documentDidOpen(_ notification: Notification) {
        if let document = notification.object as? PDFEditorDocument,
           let window = document.windowControllers.compactMap(\.window).first(where: { $0.isVisible })
               ?? document.windowControllers.compactMap(\.window).first {
            lastActiveDocumentWindow = window
        }
        closeWelcomeWindow()
    }

    @objc private func documentWindowBecameKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              window.windowController is PDFWindowController else { return }
        lastActiveDocumentWindow = window
        closeWelcomeWindow()
    }

    private func closeWelcomeWindow() {
        welcomeWindowController?.close()
        welcomeWindowController = nil
    }

    @objc private func documentDidClose(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.showWelcomeIfNeeded()
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === recentMenu else { return }
        menu.removeAllItems()
        let urls = NSDocumentController.shared.recentDocumentURLs
        if urls.isEmpty {
            let empty = NSMenuItem(title: "No Recent Documents", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for url in urls.prefix(10) {
                let item = NSMenuItem(title: url.lastPathComponent, action: #selector(openRecent(_:)), keyEquivalent: "")
                item.representedObject = url
                menu.addItem(item)
            }
            menu.addItem(.separator())
            menu.addItem(menuItem("Clear Menu", action: #selector(NSDocumentController.clearRecentDocuments(_:)), key: "", modifiers: [], target: NSDocumentController.shared))
        }
    }

    @objc private func openRecent(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        open(urls: [url])
    }
}
