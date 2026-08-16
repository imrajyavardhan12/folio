import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct SidebarView: View {
    @ObservedObject var document: PDFEditorDocument
    @ObservedObject var state: DocumentViewState

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Sidebar", selection: $state.sidebarMode) {
                    ForEach(SidebarMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.symbolName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)

            Divider()

            if state.sidebarMode == .pages {
                PageListView(document: document, state: state)
            } else {
                OutlineListView(state: state)
            }

            Divider()
            HStack(spacing: 6) {
                Image(systemName: state.sidebarMode == .pages ? "doc.on.doc" : "list.bullet")
                    .foregroundStyle(.secondary)
                Text(state.sidebarMode == .pages ? "\(document.pageCount) \(document.pageCount == 1 ? "page" : "pages")" : "Document outline")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(Color.folioSidebar)
        .frame(minWidth: 205, idealWidth: 240, maxWidth: 300)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Document sidebar")
    }
}

private struct PageListView: View {
    @ObservedObject var document: PDFEditorDocument
    @ObservedObject var state: DocumentViewState

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(0..<document.pageCount, id: \.self) { index in
                        if let page = document.pdfDocument?.page(at: index) {
                            PageRow(page: page, index: index, document: document, state: state)
                                .id(index)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.automatic)
            .onChange(of: state.currentPageIndex) { _, index in
                withAnimation(.easeOut(duration: 0.18)) {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
        }
        .accessibilityLabel("Page thumbnails")
    }
}

private struct PageRow: View {
    let page: PDFPage
    let index: Int
    @ObservedObject var document: PDFEditorDocument
    @ObservedObject var state: DocumentViewState

    private var isSelected: Bool { state.selectedPages.contains(index) }

    var body: some View {
        Button {
            let modifiers = NSEvent.modifierFlags
            state.selectPage(
                index,
                extendingSelection: modifiers.contains(.shift),
                togglingSelection: modifiers.contains(.command)
            )
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    PageThumbnailView(page: page, size: CGSize(width: 158, height: 205), revision: document.revision)
                        .frame(height: 196)
                        .padding(5)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay {
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(isSelected ? Color.accentColor : Color.black.opacity(0.12), lineWidth: isSelected ? 2 : 1)
                        }
                        .shadow(color: .black.opacity(isSelected ? 0.16 : 0.08), radius: isSelected ? 5 : 2, y: 1)

                    if state.selectedPages.count > 1, isSelected {
                        Text("✓")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 18, height: 18)
                            .background(Color.accentColor, in: Circle())
                            .padding(8)
                    }
                }
                Text(pageLabel)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Rotate Clockwise") {
                selectContextPage()
                state.rotateSelectedPages(by: 90)
            }
            .disabled(!document.canEditPages)
            Button("Rotate Counterclockwise") {
                selectContextPage()
                state.rotateSelectedPages(by: -90)
            }
            .disabled(!document.canEditPages)
            Divider()
            Button("Duplicate Page") {
                selectContextPage()
                state.duplicateSelectedPages()
            }
            .disabled(!document.canEditPages)
            Button("Extract Selected Pages…") {
                selectContextPage()
                state.extractSelectedPages()
            }
            .disabled(!document.canExtractPages)
            Divider()
            Button("Delete Page", role: .destructive) {
                selectContextPage()
                state.deleteSelectedPages()
            }
            .disabled(!document.canEditPages || document.pageCount <= 1)
        }
        .onDrag {
            guard document.canEditPages else { return NSItemProvider() }
            let payload = Data("\(document.documentIdentity)|\(index)".utf8)
            let provider = NSItemProvider()
            provider.registerDataRepresentation(forTypeIdentifier: UTType.folioPageIndex.identifier, visibility: .ownProcess) { completion in
                completion(payload, nil)
                return nil
            }
            return provider
        }
        .onDrop(of: [UTType.folioPageIndex], isTargeted: nil) { providers in
            let documentIdentity = document.documentIdentity
            guard document.canEditPages, let provider = providers.first else { return false }
            provider.loadDataRepresentation(forTypeIdentifier: UTType.folioPageIndex.identifier) { data, _ in
                guard let data,
                      let string = String(data: data, encoding: .utf8),
                      let separator = string.firstIndex(of: "|"),
                      String(string[..<separator]) == documentIdentity,
                      let source = Int(string[string.index(after: separator)...]) else { return }
                Task { @MainActor in
                    state.movePage(from: source, to: index)
                }
            }
            return true
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(pageLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func selectContextPage() {
        state.selectPage(index)
    }

    private var pageLabel: String {
        if let label = page.label, !label.isEmpty, label != "\(index + 1)" {
            return "Page \(index + 1) · \(label)"
        }
        return "Page \(index + 1)"
    }
}

private struct OutlineListView: View {
    @ObservedObject var state: DocumentViewState

    var body: some View {
        let entries = state.outlineEntries()
        if entries.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "list.bullet.indent")
                    .font(.system(size: 24))
                    .foregroundStyle(.tertiary)
                Text("No outline")
                    .font(.headline)
                Text("This document does not contain a table of contents.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
        } else {
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                        Button {
                            if let page = entry.pageIndex { state.goToPage(page) }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "bookmark")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Text(entry.title)
                                    .font(.system(size: 12))
                                    .lineLimit(2)
                                Spacer(minLength: 0)
                                if let page = entry.pageIndex {
                                    Text("\(page + 1)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.leading, CGFloat(entry.depth) * 15 + 10)
                            .padding(.trailing, 10)
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                    }
                }
                .padding(.vertical, 8)
            }
        }
    }
}
