import PDFKit
import SwiftUI

struct SearchBar: View {
    @ObservedObject var state: DocumentViewState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: state.isSearching ? "ellipsis.magnifyingglass" : "magnifyingglass")
                    .foregroundStyle(.secondary)
                Text(searchStatus)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if state.hasSearchResults {
                    Button { state.selectPreviousSearchResult() } label: {
                        Image(systemName: "chevron.up")
                    }
                    .buttonStyle(.borderless)
                    .help("Previous match")
                    .accessibilityLabel("Previous match")
                    Button { state.selectNextSearchResult() } label: {
                        Image(systemName: "chevron.down")
                    }
                    .buttonStyle(.borderless)
                    .help("Next match")
                    .accessibilityLabel("Next match")
                }
                Button {
                    state.searchQuery = ""
                    state.clearSearch()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.borderless)
                .help("Clear search")
                .accessibilityLabel("Clear search")
                Button {
                    state.isSearchVisible = false
                    state.clearSearch()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help("Close search")
                .accessibilityLabel("Close search")
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)

            if !state.isSearching && state.hasSearchResults {
                Divider()
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(state.searchResults.prefix(6).enumerated()), id: \.offset) { index, selection in
                            SearchResultRow(selection: selection, index: index, state: state)
                        }
                    }
                }
                .frame(maxHeight: 160)
                .scrollIndicators(.automatic)
            }
        }
        .background(.regularMaterial)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var searchStatus: String {
        if state.searchQuery.isEmpty { return "Type to search this document" }
        if state.isSearching { return "Searching for \"\(state.searchQuery)\"…" }
        return "\(state.searchCountLabel) for \"\(state.searchQuery)\""
    }
}

private struct SearchResultRow: View {
    let selection: PDFSelection
    let index: Int
    @ObservedObject var state: DocumentViewState

    var body: some View {
        Button {
            state.selectSearchResult(index)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: index == state.searchResultIndex ? "arrow.right.circle.fill" : "doc.text")
                    .font(.system(size: 12))
                    .foregroundStyle(index == state.searchResultIndex ? Color.accentColor : .secondary)
                Text(state.searchResultSnippet(selection))
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                if let page = state.searchResultPage(selection) {
                    Text("p.\(page + 1)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(index == state.searchResultIndex ? Color.accentColor.opacity(0.10) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .accessibilityLabel("Search result \(index + 1), page \(state.searchResultPage(selection).map { $0 + 1 } ?? 0)")
    }
}
