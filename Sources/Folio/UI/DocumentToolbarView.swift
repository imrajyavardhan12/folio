import SwiftUI

struct DocumentToolbarView: View {
    @ObservedObject var document: PDFEditorDocument
    @ObservedObject var state: DocumentViewState

    var body: some View {
        HStack(spacing: 5) {
            Button {
                state.isSidebarVisible.toggle()
            } label: {
                Image(systemName: state.isSidebarVisible ? "sidebar.leading" : "sidebar.leading")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .help(state.isSidebarVisible ? "Hide Sidebar" : "Show Sidebar")
            .accessibilityLabel(state.isSidebarVisible ? "Hide Sidebar" : "Show Sidebar")

            Menu {
                Button {
                    state.sidebarMode = .pages
                    state.isSidebarVisible = true
                } label: { Label("Pages", systemImage: "rectangle.split.3x1") }
                Button {
                    state.sidebarMode = .outline
                    state.isSidebarVisible = true
                } label: { Label("Outline", systemImage: "list.bullet.indent") }
                Divider()
                ForEach(ReadingMode.allCases) { mode in
                    Button {
                        state.setReadingMode(mode)
                    } label: {
                        Label(mode.title, systemImage: mode.symbolName)
                    }
                }
            } label: {
                Image(systemName: "rectangle.split.3x1")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Sidebar and reading mode")
            .accessibilityLabel("Sidebar and reading mode")

            Divider().frame(height: 20)

            HStack(spacing: 2) {
                Button { state.goToPreviousPage() } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.borderless)
                .disabled(state.currentPageIndex <= 0)
                .help("Previous Page")
                .accessibilityLabel("Previous Page")

                TextField("", text: $state.pageInput, onCommit: state.commitPageInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 42)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 11, design: .monospaced))
                    .help("Page number")
                Text("of \(document.pageCount)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize()

                Button { state.goToNextPage() } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(.borderless)
                .disabled(state.currentPageIndex >= document.pageCount - 1)
                .help("Next Page")
                .accessibilityLabel("Next Page")
            }

            Divider().frame(height: 20)

            Menu {
                Button { state.setZoom(.fitWidth) } label: { Label("Fit Width", systemImage: "arrow.left.and.right") }
                Button { state.setZoom(.fitPage) } label: { Label("Fit Page", systemImage: "arrow.up.left.and.arrow.down.right") }
                Button { state.setZoom(.actualSize) } label: { Label("Actual Size", systemImage: "1.square") }
                Divider()
                Button { state.zoomOut() } label: { Label("Zoom Out", systemImage: "minus.magnifyingglass") }
                Button { state.zoomIn() } label: { Label("Zoom In", systemImage: "plus.magnifyingglass") }
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Zoom")
            .accessibilityLabel("Zoom")

            Button {
                state.focusSearch()
            } label: {
                Image(systemName: "text.magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Search (⌘F)")
            .accessibilityLabel("Search document")

            Menu {
                ForEach(MarkupTool.allCases) { tool in
                    Button {
                        state.applyMarkup(tool)
                    } label: {
                        Label(tool.title, systemImage: tool.symbolName)
                    }
                    .disabled(!document.canAnnotate)
                }
            } label: {
                Image(systemName: "highlighter")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Annotate")
            .accessibilityLabel("Annotate document")

            Menu {
                Button { state.insertPagesFromPDF() } label: { Label("Insert Pages from PDF…", systemImage: "doc.badge.plus") }
                Button { state.recognizeText() } label: { Label("Recognize Text in Document…", systemImage: "text.viewfinder") }
                    .disabled(document.pdfDocument?.isLocked != false || state.isRecognizingText)
                Divider()
                Button { state.rotateSelectedPages(by: 90) } label: { Label("Rotate Clockwise", systemImage: "rotate.right") }
                    .disabled(!document.canEditPages || state.selectedPages.isEmpty)
                Button { state.rotateSelectedPages(by: -90) } label: { Label("Rotate Counterclockwise", systemImage: "rotate.left") }
                    .disabled(!document.canEditPages || state.selectedPages.isEmpty)
                Button { state.duplicateSelectedPages() } label: { Label("Duplicate Pages", systemImage: "plus.square.on.square") }
                    .disabled(!document.canEditPages || state.selectedPages.isEmpty)
                Button { state.extractSelectedPages() } label: { Label("Extract Pages…", systemImage: "arrow.up.doc") }
                    .disabled(state.selectedPages.isEmpty)
                Divider()
                Button("Save a Copy…") {
                    state.saveCopy()
                }
                Button("Print…") {
                    NotificationCenter.default.post(name: .folioPrint, object: nil)
                }
                Divider()
                Button("Delete Pages", role: .destructive) {
                    state.deleteSelectedPages()
                }
                .disabled(!document.canEditPages || document.pageCount <= 1 || state.selectedPages.count >= document.pageCount)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("More actions")
            .accessibilityLabel("More document actions")
        }
        .padding(.horizontal, 4)
        .frame(height: 30)
        .frame(minWidth: 590)
    }
}
