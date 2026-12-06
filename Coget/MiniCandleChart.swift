import SwiftUI

struct MiniCandleChart: View {
    let candles: [Candle]
    var bodyWidth: CGFloat = 2.2
    var gap: CGFloat = 0.8
    var axisFontSize: CGFloat = 6
    var infoFontSize: CGFloat = 7

    @State private var hoverIndex: Int?
    @State private var hoverLocation: CGPoint?
    @State private var stickToLatest = true

    private var upColor: Color { Color(red: 0.28, green: 0.72, blue: 0.42) }
    private var downColor: Color { Color(red: 0.82, green: 0.32, blue: 0.34) }
    private var wickColor: Color { Color.white.opacity(0.35) }
    private var axisColor: Color { Color.white.opacity(0.22) }
    private var gridColor: Color { Color.white.opacity(0.08) }

    private var yAxisWidth: CGFloat { axisFontSize * 4.2 }
    private var xAxisHeight: CGFloat { axisFontSize + 3 }
    private var step: CGFloat { bodyWidth + gap }

    private var minPrice: Double { candles.map(\.low).min() ?? 0 }
    private var maxPrice: Double { candles.map(\.high).max() ?? 1 }

    var body: some View {
        GeometryReader { geo in
            let plotHeight = max(geo.size.height - xAxisHeight, 1)
            let viewportWidth = max(geo.size.width - yAxisWidth, 1)
            let contentWidth = max(
                viewportWidth,
                CGFloat(max(candles.count, 1)) * step + 4
            )

            HStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            ZStack(alignment: .topLeading) {
                                chartCanvas(
                                    contentWidth: contentWidth,
                                    height: geo.size.height,
                                    plotHeight: plotHeight
                                )

                                xAxisLabels(
                                    contentWidth: contentWidth,
                                    height: geo.size.height,
                                    plotHeight: plotHeight
                                )

                                Color.clear
                                    .frame(width: 1, height: 1)
                                    .id("latest")
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                            }
                            .frame(width: contentWidth, height: geo.size.height)
                            .contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    let hit = candleIndexNear(
                                        point: location,
                                        plotHeight: plotHeight
                                    )
                                    if let hit {
                                        hoverLocation = location
                                        hoverIndex = hit
                                    } else {
                                        hoverLocation = nil
                                        hoverIndex = nil
                                    }
                                case .ended:
                                    hoverLocation = nil
                                    hoverIndex = nil
                                }
                            }
                        }
                        .frame(width: viewportWidth, height: geo.size.height)
                        .clipped()
                        .onAppear {
                            stickToLatest = true
                            scrollToLatest(proxy)
                        }
                        .onChange(of: candles.first?.openTime) { _ in
                            stickToLatest = true
                            scrollToLatest(proxy)
                        }
                        .onChange(of: candles.count) { _ in
                            if stickToLatest { scrollToLatest(proxy) }
                        }
                        .onChange(of: candles.last?.openTime) { _ in
                            if stickToLatest { scrollToLatest(proxy) }
                        }
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 6)
                                .onChanged { value in
                                    if abs(value.translation.width) > 6 {
                                        stickToLatest = false
                                    }
                                }
                        )
                    }

                    if let hoverIndex, candles.indices.contains(hoverIndex) {
                        hoverInfo(
                            candle: candles[hoverIndex],
                            containerSize: CGSize(width: viewportWidth, height: geo.size.height)
                        )
                        .frame(width: viewportWidth, height: geo.size.height)
                        .allowsHitTesting(false)
                    }
                }
                .frame(width: viewportWidth, height: geo.size.height)

                yAxisColumn(height: geo.size.height, plotHeight: plotHeight)
                    .frame(width: yAxisWidth, height: geo.size.height)
            }
        }
    }

    // MARK: - Canvas

    private func chartCanvas(contentWidth: CGFloat, height: CGFloat, plotHeight: CGFloat) -> some View {
        Canvas { context, size in
            let plot = CGRect(x: 1, y: 1, width: max(size.width - 2, 1), height: max(plotHeight - 2, 1))
            guard maxPrice > minPrice, !candles.isEmpty else { return }

            var border = Path()
            border.addRect(plot)
            context.stroke(border, with: .color(axisColor), lineWidth: 0.5)

            for fraction in [0.0, 0.5, 1.0] {
                let y = plot.minY + plot.height * fraction
                var grid = Path()
                grid.move(to: CGPoint(x: plot.minX, y: y))
                grid.addLine(to: CGPoint(x: plot.maxX, y: y))
                context.stroke(grid, with: .color(gridColor), lineWidth: 0.4)
            }

            for (index, candle) in candles.enumerated() {
                let x = candleCenterX(index)
                let color = candle.isBullish ? upColor : downColor
                let dimmed = hoverIndex != nil && hoverIndex != index
                let opacity = dimmed ? 0.35 : (candle.isClosed ? 0.95 : 0.7)

                var wick = Path()
                wick.move(to: CGPoint(x: x, y: yPrice(candle.high, plot: plot)))
                wick.addLine(to: CGPoint(x: x, y: yPrice(candle.low, plot: plot)))
                context.stroke(wick, with: .color(wickColor.opacity(dimmed ? 0.25 : 1)), lineWidth: 0.6)

                let top = yPrice(max(candle.open, candle.close), plot: plot)
                let bottom = yPrice(min(candle.open, candle.close), plot: plot)
                let rect = CGRect(
                    x: x - bodyWidth / 2,
                    y: top,
                    width: bodyWidth,
                    height: max(bottom - top, 0.8)
                )
                context.fill(Path(rect), with: .color(color.opacity(opacity)))
            }

            if let hoverIndex, candles.indices.contains(hoverIndex) {
                let candle = candles[hoverIndex]
                let x = candleCenterX(hoverIndex)
                let y = yPrice(candle.close, plot: plot)

                var v = Path()
                v.move(to: CGPoint(x: x, y: plot.minY))
                v.addLine(to: CGPoint(x: x, y: plot.maxY))
                context.stroke(v, with: .color(Color.white.opacity(0.35)), lineWidth: 0.5)

                var h = Path()
                h.move(to: CGPoint(x: plot.minX, y: y))
                h.addLine(to: CGPoint(x: plot.maxX, y: y))
                context.stroke(
                    h,
                    with: .color(Color.white.opacity(0.25)),
                    style: StrokeStyle(lineWidth: 0.5, dash: [2, 2])
                )
            }

            for item in xTickIndices() {
                let x = candleCenterX(item)
                var tick = Path()
                tick.move(to: CGPoint(x: x, y: plot.maxY))
                tick.addLine(to: CGPoint(x: x, y: plot.maxY + 2))
                context.stroke(tick, with: .color(axisColor), lineWidth: 0.5)
            }
        }
        .frame(width: contentWidth, height: height)
    }

    private func xAxisLabels(contentWidth: CGFloat, height: CGFloat, plotHeight: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(xTickIndices(), id: \.self) { index in
                Text(Self.formatTime(candles[index].openTime))
                    .font(.system(size: axisFontSize, weight: .regular, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.4))
                    .position(
                        x: candleCenterX(index),
                        y: plotHeight + xAxisHeight / 2
                    )
            }
        }
        .frame(width: contentWidth, height: height)
        .allowsHitTesting(false)
    }

    private func yAxisColumn(height: CGFloat, plotHeight: CGFloat) -> some View {
        let prices = [maxPrice, (maxPrice + minPrice) / 2, minPrice]
        let fractions: [CGFloat] = [0, 0.5, 1]
        return ZStack {
            ForEach(Array(prices.enumerated()), id: \.offset) { i, price in
                let y = 1 + (plotHeight - 2) * fractions[i]
                Text(Self.formatPrice(price))
                    .font(.system(size: axisFontSize, weight: .regular, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .position(x: yAxisWidth / 2, y: y)
            }
        }
        .frame(width: yAxisWidth, height: height)
    }

    private func hoverInfo(candle: Candle, containerSize: CGSize) -> some View {
        let change = candle.close - candle.open
        let changePct = candle.open != 0 ? (change / candle.open) * 100 : 0
        let sign = change >= 0 ? "+" : ""
        let tint = candle.isBullish ? upColor : downColor

        let text = """
        \(Self.formatTime(candle.openTime))  \(sign)\(String(format: "%.2f", changePct))%
        O \(Self.formatPrice(candle.open))  H \(Self.formatPrice(candle.high))
        L \(Self.formatPrice(candle.low))  C \(Self.formatPrice(candle.close))
        """

        let preferRight = true
        let preferBottom = (hoverLocation?.y ?? 0) < containerSize.height * 0.4

        return Text(text)
            .font(.system(size: infoFontSize, weight: .medium, design: .monospaced))
            .foregroundStyle(Color.white.opacity(0.92))
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.black.opacity(0.88))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(tint.opacity(0.55), lineWidth: 0.5)
                    )
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: {
                switch (preferBottom, preferRight) {
                case (false, false): .topLeading
                case (false, true): .topTrailing
                case (true, false): .bottomLeading
                case (true, true): .bottomTrailing
                }
            }())
            .padding(3)
            .allowsHitTesting(false)
    }

    // MARK: - Helpers

    private func scrollToLatest(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            proxy.scrollTo("latest", anchor: .trailing)
        }
    }

    private func candleCenterX(_ index: Int) -> CGFloat {
        2 + CGFloat(index) * step + bodyWidth / 2
    }

    private func yPrice(_ price: Double, plot: CGRect) -> CGFloat {
        let range = maxPrice - minPrice
        guard range > 0 else { return plot.midY }
        let t = (price - minPrice) / range
        return plot.minY + plot.height * (1 - CGFloat(t))
    }

    /// Only hit when the pointer is close to a candle body/wick — not the empty plot area.
    private func candleIndexNear(point: CGPoint, plotHeight: CGFloat) -> Int? {
        guard !candles.isEmpty, maxPrice > minPrice else { return nil }

        let plot = CGRect(x: 1, y: 1, width: 10_000, height: max(plotHeight - 2, 1))
        // Generous enough for tiny 64px panels, still tight vs full-column hover.
        let hitPadX = max(bodyWidth * 1.6, 4)
        let hitPadY: CGFloat = 3

        var best: (index: Int, distance: CGFloat)?

        for (index, candle) in candles.enumerated() {
            let x = candleCenterX(index)
            let highY = yPrice(candle.high, plot: plot)
            let lowY = yPrice(candle.low, plot: plot)
            let bodyTop = yPrice(max(candle.open, candle.close), plot: plot)
            let bodyBottom = yPrice(min(candle.open, candle.close), plot: plot)

            let wickRect = CGRect(
                x: x - hitPadX / 2,
                y: min(highY, lowY) - hitPadY,
                width: hitPadX,
                height: abs(lowY - highY) + hitPadY * 2
            )
            let bodyRect = CGRect(
                x: x - max(bodyWidth, hitPadX * 0.7) / 2,
                y: min(bodyTop, bodyBottom) - hitPadY,
                width: max(bodyWidth, hitPadX * 0.7),
                height: max(abs(bodyBottom - bodyTop), 1) + hitPadY * 2
            )

            guard wickRect.contains(point) || bodyRect.contains(point) else { continue }

            let midY = (highY + lowY) / 2
            let dx = point.x - x
            let dy = point.y - midY
            let distance = dx * dx + dy * dy
            if best == nil || distance < best!.distance {
                best = (index, distance)
            }
        }

        return best?.index
    }

    private func xTickIndices() -> [Int] {
        guard candles.count > 1 else { return candles.isEmpty ? [] : [0] }
        // More ticks when scrolled content is long.
        let last = candles.count - 1
        var indices = [0, last]
        let strideCount = max(candles.count / 4, 1)
        var i = strideCount
        while i < last {
            indices.append(i)
            i += strideCount
        }
        return Array(Set(indices)).sorted()
    }

    static func formatPrice(_ value: Double) -> String {
        if value >= 1000 { return String(format: "%.0f", value) }
        if value >= 100 { return String(format: "%.1f", value) }
        if value >= 1 { return String(format: "%.2f", value) }
        if value >= 0.1 { return String(format: "%.4f", value) }
        return String(format: "%.5f", value)
    }

    static func formatTime(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}
