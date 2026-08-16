import AppKit
import PDFKit
import SwiftUI

struct DocumentView: View {
    @ObservedObject var document: PDFEditorDocument
    @ObservedObject var state: DocumentViewState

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
                        OCRProgressOverlay()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.folioCanvas)
        .onReceive(NotificationCenter.default.publisher(for: .folioToggleSearch)) { _ in
            state.focusSearch()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioToggleSidebar)) { _ in
            state.isSidebarVisible.toggle()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioFitWidth)) { _ in
            state.setZoom(.fitWidth)
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioFitPage)) { _ in
            state.setZoom(.fitPage)
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioActualSize)) { _ in
            state.setZoom(.actualSize)
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioZoomIn)) { _ in
            state.zoomIn()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioZoomOut)) { _ in
            state.zoomOut()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioNextPage)) { _ in
            state.goToNextPage()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioPreviousPage)) { _ in
            state.goToPreviousPage()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioGoToPage)) { _ in
            state.promptForPage()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioNextSearchResult)) { _ in
            state.selectNextSearchResult()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioPreviousSearchResult)) { _ in
            state.selectPreviousSearchResult()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioDocumentContentDidChange, object: document)) { _ in
            state.clearSearch()
            state.pdfViewModel.resetFormMonitoring()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioPrint, object: document)) { _ in
            printDocument()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioRecognizeText)) { _ in
            guard document.windowControllers.first?.window?.isKeyWindow == true else { return }
            state.recognizeText()
        }
        .frame(minWidth: 760, minHeight: 480)
    }

    private func unlockDocument() {
        guard let window = document.windowControllers.first?.window else { return }
        PDFWindowController.promptForPassword(document: document, in: window)
    }

    private func printDocument() {
        guard let pdf = document.pdfDocument,
              let window = document.windowControllers.first(where: { $0.window?.isKeyWindow == true })?.window,
              document.canPrint else { return }
        let printInfo = NSPrintInfo.shared.copy() as! NSPrintInfo
        let operation = pdf.printOperation(for: printInfo, scalingMode: .pageScaleToFit, autoRotate: true)
        operation?.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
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
    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.small)
            Text("Recognizing text…")
                .font(.callout.weight(.semibold))
            Text("Processing stays on this Mac.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 14, y: 5)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Recognizing text locally")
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
