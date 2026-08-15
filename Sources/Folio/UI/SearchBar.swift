import SwiftUI

struct SearchBar: View {
    @ObservedObject var state: DocumentViewState
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search in document", text: $state.searchQuery)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .onSubmit { state.selectNextSearchResult() }
                .onChange(of: state.searchQuery) { _, _ in state.searchQueryChanged() }
                .accessibilityLabel("Search document")

            if !state.searchQuery.isEmpty {
                Text(state.searchCountLabel)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .fixedSize()
                Button {
                    state.selectPreviousSearchResult()
                } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.borderless)
                .disabled(!state.hasSearchResults)
                .help("Previous match")
                .accessibilityLabel("Previous match")
                Button {
                    state.selectNextSearchResult()
                } label: {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(.borderless)
                .disabled(!state.hasSearchResults)
                .help("Next match")
                .accessibilityLabel("Next match")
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
            }
            Divider()
                .frame(height: 18)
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
        .padding(.vertical, 8)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) { Divider() }
        .onAppear {
            DispatchQueue.main.async { isFocused = true }
        }
    }
}
