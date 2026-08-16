import AppKit
import PDFKit
import SwiftUI

struct DocumentView: View {
    @ObservedObject var document: PDFEditorDocument
    @ObservedObject var state: DocumentViewState
    @State private var hostWindow: NSWindow?

    var body: some View {
        VStack(spacing: 0) {
            SearchResultsView(state: state)

            if document.formEditingDenied {
                FormPermissionBanner()
            }

            HStack(spacing: 0) {
                if state.isSidebarVisible {
                    SidebarView(document: document, state: state)
                    Divider()
                }

                ZStack {
                    PDFReaderRepresentable(document: document, state: state)
                        .background(Color.folioCanvas)

                    if document.pdfDocument?.isLocked == true {
                        LockedDocumentOverlay(onUnlock: unlockDocument)
                    }

                    if state.isRecognizingText {
                        OCRProgressOverlay(isCancelling: state.isCancellingOCR, onCancel: state.cancelOCR)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.folioCanvas)
        .background(WindowAccessor { window in
            if hostWindow !== window {
                hostWindow = window
            }
        })
        .onReceive(NotificationCenter.default.publisher(for: .folioToggleSearch)) { notification in
            guard isTargeted(notification) else { return }
            state.focusSearch()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioToggleSidebar)) { notification in
            guard isTargeted(notification) else { return }
            state.isSidebarVisible.toggle()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioFitWidth)) { notification in
            guard isTargeted(notification) else { return }
            state.setZoom(.fitWidth)
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioFitPage)) { notification in
            guard isTargeted(notification) else { return }
            state.setZoom(.fitPage)
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioActualSize)) { notification in
            guard isTargeted(notification) else { return }
            state.setZoom(.actualSize)
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioZoomIn)) { notification in
            guard isTargeted(notification) else { return }
            state.zoomIn()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioZoomOut)) { notification in
            guard isTargeted(notification) else { return }
            state.zoomOut()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioNextPage)) { notification in
            guard isTargeted(notification) else { return }
            state.goToNextPage()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioPreviousPage)) { notification in
            guard isTargeted(notification) else { return }
            state.goToPreviousPage()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioGoToPage)) { notification in
            guard isTargeted(notification) else { return }
            state.promptForPage()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioNextSearchResult)) { notification in
            guard isTargeted(notification) else { return }
            state.selectNextSearchResult()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioPreviousSearchResult)) { notification in
            guard isTargeted(notification) else { return }
            state.selectPreviousSearchResult()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioDocumentContentDidChange, object: document)) { _ in
            state.clearSearch()
            state.normalizeSelection()
            state.pdfViewModel.resetFormMonitoring()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioPrint)) { notification in
            guard isTargeted(notification) else { return }
            printDocument()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioRecognizeText)) { notification in
            guard isTargeted(notification) else { return }
            state.recognizeText()
        }
        .frame(minWidth: 760, minHeight: 480)
    }

    private func isTargeted(_ notification: Notification) -> Bool {
        guard let hostWindow,
              let targetWindow = notification.object as? NSWindow else { return false }
        return targetWindow === hostWindow
    }

    private func unlockDocument() {
        guard let window = hostWindow else { return }
        PDFWindowController.promptForPassword(document: document, in: window)
    }

    private func printDocument() {
        guard let pdf = document.pdfDocument,
              let window = hostWindow,
              window.isKeyWindow,
              document.canPrint else { return }
        let printInfo = NSPrintInfo.shared.copy() as! NSPrintInfo
        let operation = pdf.printOperation(for: printInfo, scalingMode: .pageScaleToFit, autoRotate: true)
        operation?.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }
}

private struct WindowAccessor: NSViewRepresentable {
    let onResolve: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = WindowAccessorView()
        view.onWindowChange = onResolve
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? WindowAccessorView else { return }
        view.onWindowChange = onResolve
        DispatchQueue.main.async {
            onResolve(view.window)
        }
    }
}

private final class WindowAccessorView: NSView {
    var onWindowChange: ((NSWindow?) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            self?.onWindowChange?(self?.window)
        }
    }
}

private struct FormPermissionBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.doc")
                .foregroundStyle(.secondary)
            Text("Form filling is disabled by this PDF's permissions.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Form filling is disabled by this PDF's permissions")
    }
}

private struct OCRProgressOverlay: View {
    let isCancelling: Bool
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            Color.clear
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.small)
                Text(isCancelling ? "Cancellation requested…" : "Recognizing text…")
                    .font(.callout.weight(.semibold))
                Text("Processing stays on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Cancel", action: onCancel)
                    .buttonStyle(.bordered)
                    .disabled(isCancelling)
                    .accessibilityLabel(isCancelling ? "Stopping text recognition" : "Cancel text recognition")
                    .accessibilityHint(isCancelling ? "PDFKit is finishing its current operation." : "Stops recognition at the next safe PDFKit boundary.")
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 14, y: 5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
    }
}

private struct LockedDocumentOverlay: View {
    let onUnlock: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.fill")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(.secondary)
            Text("This PDF is locked")
                .font(.title3.weight(.semibold))
            Text("Enter the document password to read or edit it.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Unlock…", action: onUnlock)
                .buttonStyle(.borderedProminent)
        }
        .padding(34)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 18, y: 6)
        .accessibilityElement(children: .combine)
    }
}
