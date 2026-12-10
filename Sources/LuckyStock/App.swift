import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.migrateSupportFolder()
        NSApp.setActivationPolicy(.accessory)
        AppStore.shared.start()
        IslandController.shared.install()
        installStatusItem()
        installMenu()
        if !UserDefaults.standard.bool(forKey: "launchedBefore") {
            UserDefaults.standard.set(true, forKey: "launchedBefore")
            MainWindowController.shared.show()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainWindowController.shared.show()
        return true
    }

    /// Small fallback icon on the right of the menu bar (e.g. when the island is hidden).
    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = item.button {
            b.image = NSImage(systemSymbolName: "chart.line.uptrend.xyaxis", accessibilityDescription: "LuckyStock")
            b.target = self
            b.action = #selector(statusClicked)
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
    }

    @objc private func statusClicked() {
        let L = AppStore.shared.L
        let menu = NSMenu()
        menu.addItem(withTitle: L.t("打开看板", "Open Dashboard"), action: #selector(openMain), keyEquivalent: "o").target = self
        menu.addItem(withTitle: L.t("设置…", "Settings…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        let toggle = NSMenuItem(title: L.t("显示菜单栏灵动岛", "Show Menu Bar Island"), action: #selector(toggleIsland), keyEquivalent: "")
        toggle.state = AppStore.shared.showIsland ? .on : .off
        toggle.target = self
        menu.addItem(toggle)
        menu.addItem(.separator())
        menu.addItem(withTitle: L.t("退出 LuckyStock", "Quit LuckyStock"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func openMain() { MainWindowController.shared.show() }
    @objc private func openSettings() { MainWindowController.shared.show(settings: true) }
    @objc private func toggleIsland() { AppStore.shared.showIsland.toggle() }

    private func installMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide LuckyStock", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit LuckyStock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let winItem = NSMenuItem()
        let win = NSMenu(title: "Window")
        win.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winItem.submenu = win
        main.addItem(winItem)
        NSApp.mainMenu = main
    }
}

extension AppDelegate {
    /// The app was called StockBar before; carry its cached AI reports and logos over once.
    static func migrateSupportFolder() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let fm = FileManager.default
        let old = base.appendingPathComponent("StockBar"), new = base.appendingPathComponent("LuckyStock")
        try? fm.createDirectory(at: new, withIntermediateDirectories: true)
        // Only our own items: other apps may share the "StockBar" folder name.
        for name in ["ai-reports.json", "logos"] {
            let from = old.appendingPathComponent(name), to = new.appendingPathComponent(name)
            if fm.fileExists(atPath: from.path), !fm.fileExists(atPath: to.path) { try? fm.moveItem(at: from, to: to) }
        }
    }
}

@main
@MainActor
enum LuckyStockMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
