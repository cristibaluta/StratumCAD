//
//  App.swift
//  StratumCAD
//
//  Created by Cristian Baluta on 11.09.2026.
//

import SwiftUI
import AppKit
import StratumCAD

/// A SwiftPM executable starts without an app bundle, so macOS treats it as a background process
/// and the window never receives keyboard input. Make it a regular app and bring it to the front.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.activate(ignoringOtherApps: true)
        NSApplication.shared.windows.first?.makeKeyAndOrderFront(nil)
    }
}

@main
struct StratumCADDemoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 960, minHeight: 560)
        }
    }
}
