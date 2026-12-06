import SwiftUI
import AppKit

@main
struct CogetApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // No Settings scene — EmptyView Settings caused menu/prefs flicker.
        MenuBarExtra("coget", systemImage: "chart.xyaxis.line") {
            Button("Show Chart") {
                appDelegate.showPanel()
            }
            Button("Search…") {
                appDelegate.searchSymbol()
            }
            Divider()
            Menu("Size") {
                ForEach(PanelSize.allCases) { size in
                    Button("\(size.label)×\(size.label)") {
                        appDelegate.setPanelSize(size)
                    }
                }
            }
            Divider()
            Button("Quit coget") {
                NSApp.terminate(nil)
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let windowController = FloatingWindowController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        windowController.show()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func showPanel() {
        windowController.show()
    }

    func searchSymbol() {
        windowController.show()
        windowController.showSearch()
    }

    func setPanelSize(_ size: PanelSize) {
        windowController.panelSize = size
    }
}
