import SwiftUI

struct SymbolSearchView: View {
    @ObservedObject var catalog: SymbolCatalog
    @ObservedObject var viewModel: ChartViewModel
    var onSelect: (MarketSymbol) -> Void
    var onClose: () -> Void

    @State private var query = ""
    @State private var kind: AssetKind = .crypto
    @FocusState private var isFocused: Bool

    private var results: [MarketSymbol] {
        catalog.results(for: kind, query: query)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.3)
            kindPicker
            Divider().opacity(0.2)
            searchField
            Divider().opacity(0.2)
            resultList
        }
        .frame(width: 280, height: 320)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.96))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
                )
        )
        .onAppear {
            catalog.ensureLoaded()
            kind = viewModel.symbol.kind
            isFocused = true
        }
        .onChange(of: query) { newValue in
            catalog.refreshSearch(kind: kind, query: newValue)
        }
        .onChange(of: kind) { newKind in
            catalog.clearSearch()
            catalog.refreshSearch(kind: newKind, query: query)
            isFocused = true
        }
    }

    private var header: some View {
        HStack {
            Text("Search")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.8))
            Spacer()
            if catalog.isLoading || catalog.isSearching {
                ProgressView()
                    .controlSize(.mini)
            }
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var kindPicker: some View {
        Picker("", selection: $kind) {
            ForEach(AssetKind.allCases) { value in
                Text(value.shortLabel).tag(value)
            }
        }
        .pickerStyle(.segmented)
        .controlSize(.mini)
        .labelsHidden()
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .focused($isFocused)
                .onSubmit { selectFirst() }
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var placeholder: String {
        switch kind {
        case .crypto: "TLM, ACE, PUMP…"
        case .stock: "AAPL, 005930…"
        case .index: "KOSPI, S&P…"
        case .fx: "USDKRW, EURUSD…"
        case .metal: "GOLD, GLD…"
        }
    }

    private var resultList: some View {
        Group {
            if kind == .crypto,
               let error = catalog.lastError,
               catalog.cryptoSymbols.count <= MarketSymbol.cryptoFavorites.count,
               !catalog.didLoadCrypto {
                VStack(spacing: 8) {
                    Text("Failed to load markets")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Button("Retry") {
                        Task { await catalog.reloadCrypto() }
                    }
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if results.isEmpty {
                Text(emptyMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(results) { symbol in
                    Button {
                        select(symbol)
                    } label: {
                        resultRow(symbol)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    @ViewBuilder
    private func resultRow(_ symbol: MarketSymbol) -> some View {
        if let name = symbol.displayName {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(symbol.ticker)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(symbol.quoteLabel)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Text(name)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if symbol == viewModel.symbol {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.green)
                        .padding(.top, 2)
                }
            }
        } else {
            HStack {
                Text(symbol.ticker)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(symbol.quoteLabel)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                if symbol == viewModel.symbol {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.green)
                }
            }
        }
    }

    private var emptyMessage: String {
        if catalog.isSearching { return "Searching…" }
        if query.isEmpty {
            return kind == .crypto && !catalog.didLoadCrypto ? "Loading…" : "No favorites"
        }
        return "No match"
    }

    private func selectFirst() {
        if let first = results.first {
            select(first)
        } else if kind == .crypto, let typed = MarketSymbol(cryptoTicker: query) {
            select(typed)
        }
    }

    private func select(_ symbol: MarketSymbol) {
        viewModel.select(symbol)
        onSelect(symbol)
    }
}

typealias CoinSearchView = SymbolSearchView
