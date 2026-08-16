import PDFKit
import SwiftUI

struct SearchResultsView: View {
    @ObservedObject var state: DocumentViewState

    var body: some View {
        Group {
            if state.isSearchVisible && !state.searchQuery.isEmpty {
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Text(state.searchCountLabel)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Search status, \(state.searchCountLabel)")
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
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 4)

                    if state.hasSearchResults {
                        Divider()
                        ScrollViewReader { proxy in
                            ScrollView {
                                LazyVStack(spacing: 0) {
                                    ForEach(state.searchResults.indices, id: \.self) { index in
                                        SearchResultRow(selection: state.searchResults[index], index: index, state: state)
                                            .id(index)
                                    }
                                }
                            }
                            .frame(maxHeight: 160)
                            .scrollIndicators(.automatic)
                            .onChange(of: state.searchResultIndex) { _, index in
                                withAnimation(.easeOut(duration: 0.18)) {
                                    proxy.scrollTo(index, anchor: .center)
                                }
                            }
                        }
                    }
                }
                .background(.regularMaterial)
                .overlay(alignment: .bottom) { Divider() }
            }
        }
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
        .accessibilityLabel("Search result \(index + 1), \(state.searchResultPage(selection).map { "page \($0 + 1)" } ?? "page unavailable")")
    }
}
