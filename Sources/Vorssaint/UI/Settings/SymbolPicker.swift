// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// One choice in a row or grid of icons, the same wherever an icon is chosen.
struct SymbolTile<Content: View>: View {
    let selected: Bool
    /// Nil shares the row's width between its tiles.
    var width: CGFloat? = 34
    var height: CGFloat = 30
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        Button(action: action) {
            content()
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: width, height: height)
                .frame(maxWidth: width == nil ? .infinity : nil)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(selected ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(selected ? Color.accentColor.opacity(0.75) : Color.secondary.opacity(0.13),
                                      lineWidth: selected ? 1.2 : 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The last tile of a row of suggested icons: it opens every other one, and
/// shows the chosen icon while the row does not have it.
struct SymbolMoreTile: View {
    /// The chosen icon that the row lacks, or empty.
    let symbol: String
    var suggested: [String] = []
    var width: CGFloat? = 34
    var height: CGFloat = 30
    let choose: (String) -> Void
    @ObservedObject private var l10n = L10n.shared
    @State private var picking = false

    var body: some View {
        let title = SymbolPickerStrings.localized(l10n.language).more
        // A name from a newer macOS has nothing to draw here.
        let drawable = !symbol.isEmpty && SymbolGrid.exists(symbol)
        SymbolTile(selected: !symbol.isEmpty, width: width, height: height) { picking = true } content: {
            Image(systemName: drawable ? symbol : "ellipsis")
        }
        .help(title)
        .accessibilityLabel(title)
        .popover(isPresented: $picking, arrowEdge: .bottom) {
            SymbolGrid(symbol: symbol, suggested: suggested) { choose($0); picking = false }
        }
    }
}

/// The chosen icon as a button that opens the grid, for a form's row.
struct SymbolPickerButton: View {
    @Binding var symbol: String
    var suggested: [String] = []
    @ObservedObject private var l10n = L10n.shared
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).frame(width: 22)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(SymbolPickerStrings.localized(l10n.language).icon)
        .accessibilityValue(Text(Image(systemName: symbol)))
        .popover(isPresented: $picking, arrowEdge: .bottom) {
            SymbolGrid(symbol: symbol, suggested: suggested) { symbol = $0; picking = false }
        }
    }
}

/// Every icon this Mac has, behind a search field.
struct SymbolGrid: View {
    let symbol: String
    let suggested: [String]
    let choose: (String) -> Void
    @ObservedObject private var l10n = L10n.shared
    @State private var query = ""
    @State private var catalog: SymbolCatalog?
    @State private var results: [String] = []
    @FocusState private var searching: Bool

    static func exists(_ name: String) -> Bool {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    }

    var body: some View {
        let text = SymbolPickerStrings.localized(l10n.language)
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(text.search, text: $query, prompt: Text(text.search))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    // A form around the picker would push it to the far end.
                    .multilineTextAlignment(.leading)
                    .autocorrectionDisabled()
                    .focused($searching)
                    // Return takes the first match, as a search field does.
                    .onSubmit { if !query.isEmpty, let first = results.first { choose(first) } }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(14)
            Divider()
            if catalog == nil {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if results.isEmpty {
                Text(text.noResults).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 6), count: 8), spacing: 6) {
                        ForEach(results, id: \.self) { choice in
                            SymbolTile(selected: choice == symbol) { choose(choice) } content: {
                                // Wide symbols shrink to their tile.
                                Image(systemName: choice).resizable().scaledToFit()
                                    .frame(width: 22, height: 17)
                            }
                            // The name is how an icon is told from its look-alikes.
                            .help(choice)
                            .accessibilityLabel(choice)
                        }
                    }
                    .padding(14)
                }
                // A new search starts at its best match, not where the last one was left.
                .id(query)
            }
        }
        .frame(width: 342, height: 360)
        .task {
            // The popover's window is not key yet while it appears.
            DispatchQueue.main.async { searching = true }
            // The chosen icon leads, so opening the grid shows it.
            let leading = ([symbol] + suggested).filter { !$0.isEmpty && Self.exists($0) }
            let loaded = await Task.detached(priority: .userInitiated) { SymbolCatalog.system(suggested: leading) }.value
            catalog = loaded
            results = loaded.matches(query)
        }
        .onChange(of: query) { _, query in results = catalog?.matches(query) ?? [] }
    }
}
