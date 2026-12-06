import AppKit
import SwiftUI

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private struct RootPanelView: View {
    @ObservedObject var controller: FloatingWindowController
    @ObservedObject var viewModel: ChartViewModel

    var body: some View {
        ContentView(
            viewModel: viewModel,
            panelSize: $controller.panelSize,
            onSearch: { controller.showSearch() }
        )
    }
}

@MainActor
final class FloatingWindowController: NSObject, ObservableObject {
    @Published var panelSize: PanelSize = .normal {
        didSet {
            guard oldValue != panelSize else { return }
            applySize()
        }
    }

    private var panel: FloatingPanel?
    private var searchPanel: FloatingPanel?
    private var rightClickMonitor: Any?
    let viewModel = ChartViewModel()

    private let searchSize = NSSize(width: 280, height: 320)

    func show() {
        guard panel == nil else {
            panel?.orderFrontRegardless()
            return
        }

        let panel = FloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: panelSize.rawValue, height: panelSize.rawValue),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isMovableByWindowBackground = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true

        let host = NSHostingView(rootView: RootPanelView(controller: self, viewModel: viewModel))
        host.frame = NSRect(origin: .zero, size: NSSize(width: panelSize.rawValue, height: panelSize.rawValue))
        panel.contentView = host

        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            let origin = NSPoint(
                x: frame.maxX - panelSize.rawValue - 24,
                y: frame.maxY - panelSize.rawValue - 24
            )
            panel.setFrameOrigin(origin)
        }

        panel.orderFrontRegardless()
        self.panel = panel
        installRightClickMonitor()
        viewModel.start()
    }

    func showSearch() {
        if let searchPanel {
            positionSearch(searchPanel)
            searchPanel.makeKeyAndOrderFront(nil)
            return
        }

        let searchPanel = FloatingPanel(
            contentRect: NSRect(origin: .zero, size: searchSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        searchPanel.isFloatingPanel = true
        searchPanel.level = .floating
        searchPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        searchPanel.isMovableByWindowBackground = true
        searchPanel.isOpaque = false
        searchPanel.backgroundColor = .clear
        searchPanel.hasShadow = true
        searchPanel.hidesOnDeactivate = false
        searchPanel.titleVisibility = .hidden
        searchPanel.titlebarAppearsTransparent = true

        let root = SymbolSearchView(
            catalog: SymbolCatalog.shared,
            viewModel: viewModel,
            onSelect: { [weak self] _ in
                self?.hideSearch()
            },
            onClose: { [weak self] in
                self?.hideSearch()
            }
        )
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: searchSize)
        searchPanel.contentView = host

        positionSearch(searchPanel)
        searchPanel.makeKeyAndOrderFront(nil)
        self.searchPanel = searchPanel
    }

    func hideSearch() {
        searchPanel?.orderOut(nil)
        searchPanel = nil
        panel?.orderFrontRegardless()
    }

    func applySize() {
        guard let panel else { return }
        let size = NSSize(width: panelSize.rawValue, height: panelSize.rawValue)
        var frame = panel.frame
        frame.origin.y += frame.size.height - size.height
        frame.size = size
        panel.setFrame(frame, display: true, animate: false)
        panel.contentView?.frame = NSRect(origin: .zero, size: size)
    }

    private func positionSearch(_ searchPanel: NSPanel) {
        guard let chart = panel else {
            searchPanel.center()
            return
        }
        let chartFrame = chart.frame
        var origin = NSPoint(
            x: chartFrame.maxX + 8,
            y: chartFrame.maxY - searchPanel.frame.height
        )
        if let screen = chart.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            if origin.x + searchPanel.frame.width > visible.maxX {
                origin.x = chartFrame.minX - searchPanel.frame.width - 8
            }
            if origin.y < visible.minY {
                origin.y = visible.minY + 8
            }
        }
        searchPanel.setFrameOrigin(origin)
    }

    private func installRightClickMonitor() {
        if let rightClickMonitor {
            NSEvent.removeMonitor(rightClickMonitor)
        }
        rightClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown]) { [weak self] event in
            guard let self, let panel = self.panel, event.window === panel else {
                return event
            }
            self.presentChartMenu(at: event)
            return nil
        }
    }

    private func presentChartMenu(at event: NSEvent) {
        let menu = NSMenu()

        let search = NSMenuItem(title: "Search…", action: #selector(menuSearch), keyEquivalent: "")
        search.target = self
        menu.addItem(search)
        menu.addItem(.separator())

        let favorites = NSMenuItem(title: "Favorites", action: nil, keyEquivalent: "")
        let favMenu = NSMenu()
        for kind in AssetKind.allCases {
            let kindItem = NSMenuItem(title: kind.label, action: nil, keyEquivalent: "")
            let kindMenu = NSMenu()
            for symbol in MarketSymbol.favorites(for: kind) {
                let item = NSMenuItem(
                    title: symbol.menuTitle,
                    action: #selector(menuSelectSymbol(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = symbol.id
                item.state = viewModel.symbol == symbol ? .on : .off
                kindMenu.addItem(item)
            }
            kindItem.submenu = kindMenu
            favMenu.addItem(kindItem)
        }
        favorites.submenu = favMenu
        menu.addItem(favorites)

        let recent = NSMenuItem(title: "Recent", action: nil, keyEquivalent: "")
        let recentMenu = NSMenu()
        for symbol in viewModel.recentSymbols {
            let item = NSMenuItem(
                title: "\(symbol.menuTitle) · \(symbol.kind.shortLabel)",
                action: #selector(menuSelectSymbol(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = symbol.id
            item.state = viewModel.symbol == symbol ? .on : .off
            recentMenu.addItem(item)
        }
        recent.submenu = recentMenu
        menu.addItem(recent)

        let interval = NSMenuItem(title: "Interval", action: nil, keyEquivalent: "")
        let intervalMenu = NSMenu()
        var lastGroup: Int?
        for value in ChartInterval.allCases {
            if let lastGroup, value.menuGroup != lastGroup {
                intervalMenu.addItem(.separator())
            }
            lastGroup = value.menuGroup
            let item = NSMenuItem(
                title: value.rawValue,
                action: #selector(menuSelectInterval(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = value.rawValue
            item.state = viewModel.interval == value ? .on : .off
            intervalMenu.addItem(item)
        }
        interval.submenu = intervalMenu
        menu.addItem(interval)

        let size = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        let sizeMenu = NSMenu()
        for value in PanelSize.allCases {
            let item = NSMenuItem(
                title: "\(value.label)×\(value.label)",
                action: #selector(menuSelectSize(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = value.rawValue
            item.state = panelSize == value ? .on : .off
            sizeMenu.addItem(item)
        }
        size.submenu = sizeMenu
        menu.addItem(size)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit", action: #selector(menuQuit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        NSMenu.popUpContextMenu(menu, with: event, for: panel?.contentView ?? NSView())
    }

    @objc private func menuSearch() {
        showSearch()
    }

    @objc private func menuSelectSymbol(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let symbol = MarketSymbol.from(id: id)
        else { return }
        viewModel.select(symbol)
    }

    @objc private func menuSelectInterval(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let value = ChartInterval(rawValue: raw)
        else { return }
        viewModel.interval = value
    }

    @objc private func menuSelectSize(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? CGFloat,
              let value = PanelSize(rawValue: raw)
        else { return }
        panelSize = value
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
