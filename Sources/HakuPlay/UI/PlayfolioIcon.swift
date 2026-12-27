import AppKit
import HakuCore
import SwiftUI

@MainActor
enum PlayfolioIconLoader {
    private static var cache: [String: NSImage] = [:]

    static func load(named name: String) -> NSImage? {
        if let hit = cache[name] { return hit }
        let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "icons")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Resources/icons/\(name).png")
        guard let img = NSImage(contentsOf: url) else { return nil }
        cache[name] = img
        return img
    }

    static func loadFallbackICNS(dark: Bool) -> NSImage? {
        let key = dark ? "AppIconNight" : "AppIcon"
        if let hit = cache[key] { return hit }
        let url = Bundle.main.url(forResource: key, withExtension: "icns")
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Resources/\(key).icns")
        guard let img = NSImage(contentsOf: url) else { return nil }
        cache[key] = img
        return img
    }
}

struct PlayfolioIcon: View {
    @Environment(\.colorScheme) private var scheme
    let size: CGFloat
    var style: AppIconStyle = .system

    var body: some View {
        let resolved: NSImage? = {
            if let overrideName = style.resourceImageName {
                return PlayfolioIconLoader.load(named: overrideName)
            }
            let isDark = (scheme == .dark)
            return PlayfolioIconLoader.load(named: isDark ? "Playfolio-Dark" : "Playfolio-Default")
                ?? PlayfolioIconLoader.loadFallbackICNS(dark: isDark)
        }()
        Image(nsImage: resolved ?? NSApp.applicationIconImage)
            .resizable().interpolation(.high).scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
