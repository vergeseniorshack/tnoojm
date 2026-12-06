import SwiftUI

enum PanelSize: CGFloat, CaseIterable, Identifiable {
    case tiny = 64
    case small = 96
    case normal = 128

    var id: CGFloat { rawValue }

    var label: String {
        switch self {
        case .tiny: "64"
        case .small: "96"
        case .normal: "128"
        }
    }

    var font: Font {
        switch self {
        case .tiny: .system(size: 6, weight: .medium, design: .monospaced)
        case .small: .system(size: 7, weight: .medium, design: .monospaced)
        case .normal: .system(size: 8, weight: .medium, design: .monospaced)
        }
    }

    var priceFont: Font {
        switch self {
        case .tiny: .system(size: 7, weight: .semibold, design: .monospaced)
        case .small: .system(size: 8, weight: .semibold, design: .monospaced)
        case .normal: .system(size: 9, weight: .semibold, design: .monospaced)
        }
    }

    var candleBody: CGFloat {
        switch self {
        case .tiny: 1.4
        case .small: 1.8
        case .normal: 2.2
        }
    }

    var headerHeight: CGFloat {
        switch self {
        case .tiny: 12
        case .small: 14
        case .normal: 16
        }
    }
}

struct ContentView: View {
    @ObservedObject var viewModel: ChartViewModel
    @Binding var panelSize: PanelSize
    var onSearch: () -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 0) {
            header
            MiniCandleChart(
                candles: viewModel.candles,
                bodyWidth: panelSize.candleBody,
                gap: panelSize == .tiny ? 0.5 : 0.7,
                axisFontSize: panelSize == .tiny ? 5 : (panelSize == .small ? 5.5 : 6),
                infoFontSize: panelSize == .tiny ? 6 : (panelSize == .small ? 6.5 : 7)
            )
            .padding(.horizontal, 2)
            .padding(.bottom, 2)
        }
        .frame(width: panelSize.rawValue, height: panelSize.rawValue)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black.opacity(isHovered ? 0.78 : 0.62))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(isHovered ? 0.18 : 0.08), lineWidth: 0.5)
                )
        )
        .onHover { hovering in
            // Avoid rapid toggle republishing from transient hover glitches.
            if isHovered != hovering { isHovered = hovering }
        }
        .onTapGesture(count: 2) {
            onSearch()
        }
        .help("Drag to move · Double-click: search · Right-click: options")
    }

    private var header: some View {
        HStack(spacing: 3) {
            Circle()
                .fill(statusColor)
                .frame(width: 3, height: 3)

            Text(viewModel.symbol.ticker)
                .font(panelSize.font)
                .foregroundStyle(Color.white.opacity(0.55))
                .onTapGesture { onSearch() }

            Text(viewModel.interval.shortLabel)
                .font(panelSize.font)
                .foregroundStyle(Color.white.opacity(0.35))

            Spacer(minLength: 0)

            if let price = viewModel.lastPrice {
                Text(formatPrice(price))
                    .font(panelSize.priceFont)
                    .foregroundStyle(Color.white.opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
        .padding(.horizontal, 4)
        .frame(height: panelSize.headerHeight)
    }

    private var statusColor: Color {
        if viewModel.isConnected && !viewModel.isStale {
            return Color.green.opacity(0.7)
        }
        if viewModel.lastTickAt != nil && !viewModel.isStale {
            return Color.yellow.opacity(0.75)
        }
        return Color.orange.opacity(0.7)
    }

    private func formatPrice(_ value: Double) -> String {
        switch viewModel.symbol.kind {
        case .fx:
            if value >= 100 {
                return String(format: "%.2f", value)
            }
            return String(format: "%.4f", value)
        case .crypto, .stock, .index, .metal:
            if value >= 1000 {
                return String(format: "%.0f", value)
            }
            if value >= 100 {
                return String(format: "%.1f", value)
            }
            if value >= 1 {
                return String(format: "%.2f", value)
            }
            return String(format: "%.4f", value)
        }
    }
}
