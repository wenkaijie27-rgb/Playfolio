import AppKit
import HakuCore
import SwiftUI

/// Native macOS destination selector menu showing Built-in Default, saved folders,
/// auto-discovered mounted external SSDs, plus inline "Choose Folder..." & "Manage Storage...".
struct StorageDestinationMenu: View {
    @Environment(AppState.self) private var appState
    @Binding var selectedPath: String
    var onOpenSettings: (() -> Void)? = nil

    private var lang: AppLanguage { appState.settings.appLanguage }
    private func t(_ zh: String, _ en: String) -> String { L10n.t(zh, en, lang) }

    var body: some View {
        let locations = appState.storageLocations()
        let activePath = selectedPath.isEmpty ? appState.effectiveGamesInstallRootURL().path : selectedPath
        let currentLoc = locations.first(where: { $0.path == activePath })

        Menu {
            Picker(t("安装位置", "Install Location"), selection: Binding(
                get: { activePath },
                set: { newPath in
                    selectedPath = newPath
                    // If user picked an auto-discovered external SSD folder, save it lazily on explicit choice
                    let builtIn = appState.builtInGamesRootURL().standardizedFileURL.path
                    if newPath != builtIn && !appState.settings.savedGameStoragePaths.contains(newPath) {
                        appState.registerSavedStoragePath(newPath)
                    }
                }
            )) {
                ForEach(locations) { loc in
                    let name = loc.isBuiltInDefault ? t("内置默认", "Built-in Default") : loc.displayName
                    let free = loc.formattedFreeSpace.map { " · \($0)" } ?? (loc.isMounted ? "" : " · \(t("离线", "Offline"))")
                    let badge = loc.isAutoDiscovered ? " (\(t("外置盘", "External")))" : ""
                    Label {
                        Text("\(name)\(badge)\(free)")
                    } icon: {
                        Image(systemName: loc.isMounted ? (loc.isExternal ? "externaldrive.fill" : "internaldrive.fill") : "externaldrive.badge.xmark")
                    }
                    .tag(loc.path)
                }
            }
            .pickerStyle(.inline)

            Divider()

            Button {
                appState.pickCustomStorageFolderForSelection { pickedPath in
                    selectedPath = pickedPath
                }
            } label: {
                Label(t("选择其他文件夹...", "Choose Other Folder..."), systemImage: "folder.badge.plus")
            }

            Button {
                onOpenSettings?()
                appState.openSettings(.general)
            } label: {
                Label(t("管理存储位置...", "Manage Storage..."), systemImage: "gearshape")
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: currentLoc?.isExternal == true ? "externaldrive.fill" : "internaldrive.fill")
                    .font(.caption2)
                Text(labelText(for: currentLoc, fallbackPath: activePath))
                    .lineLimit(1)
            }
            .font(.caption.weight(.medium))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private func labelText(for loc: StorageVolumeStatus?, fallbackPath: String) -> String {
        guard let loc else {
            return URL(fileURLWithPath: fallbackPath).lastPathComponent
        }
        let name = loc.isBuiltInDefault ? t("内置默认", "Built-in") : loc.displayName
        if let free = loc.formattedFreeSpace {
            return "\(name) · \(free)"
        }
        if !loc.isMounted {
            return "\(name) · \(t("离线", "Offline"))"
        }
        return name
    }
}
