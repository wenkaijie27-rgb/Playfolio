import AppKit
import Foundation
import HakuCore

@MainActor
public enum AppearanceManager {
    public static func apply(_ mode: AppAppearanceMode, iconStyle: AppIconStyle = .system) {
        let appearance = mode.nsAppearance
        NSApp.appearance = appearance
        for window in NSApp.windows {
            window.appearance = appearance
        }
        syncDockIcon(style: iconStyle, appearanceMode: mode)
    }

    public static func syncDockIcon(style: AppIconStyle, appearanceMode: AppAppearanceMode) {
        if style == .system {
            // When Assets.car is bundled, macOS 26/27 manages all 6 Liquid Glass icon appearances natively.
            if Bundle.main.url(forResource: "Assets", withExtension: "car") != nil {
                NSApp.applicationIconImage = nil
                return
            }
            let isDark: Bool
            switch appearanceMode {
            case .dark: isDark = true
            case .light: isDark = false
            case .system: isDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            }
            let fallbackName = isDark ? "AppIconNight" : "AppIcon"
            if let url = Bundle.main.url(forResource: fallbackName, withExtension: "icns"),
               let icon = NSImage(contentsOf: url) {
                NSApp.applicationIconImage = icon
            }
            return
        }

        if let name = style.resourceImageName, let icon = PlayfolioIconLoader.load(named: name) {
            NSApp.applicationIconImage = icon
        }
    }
}
