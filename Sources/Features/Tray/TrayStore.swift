import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct TrayItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var path: String
    var addedAt: Date
    /// True when the tray created the file itself (dropped text or image data),
    /// so removing the item also deletes the file.
    var ownedByTray: Bool

    var url: URL { URL(fileURLWithPath: path) }
    var name: String { url.lastPathComponent }
}

/// A shelf for files: drop them on the notch, drag them out later.
/// Dropped files stay where they are and the tray keeps a reference.
/// Dropped text or images become files in the tray's own folder.
@MainActor
final class TrayStore: ObservableObject {
    @Published private(set) var items: [TrayItem] = []

    private let storeURL = AppPaths.file("tray.json")
    private let filesDir = AppPaths.directory("Tray")

    init() {
        let saved = JSONStore.load([TrayItem].self, from: storeURL) ?? []
        // Drop references to files that were moved or deleted while we weren't running.
        items = saved.filter { FileManager.default.fileExists(atPath: $0.path) }
        if items.count != saved.count { save() }
    }

    // MARK: - Adding

    func add(providers: [NSItemProvider]) {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = provider.loadObject(ofClass: URL.self) { [weak self] url, _ in
                    guard let url, url.isFileURL else { return }
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { self?.add(urls: [url]) }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] data, _ in
                    guard let data, let image = NSImage(data: data),
                          let tiff = image.tiffRepresentation,
                          let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
                    else { return }
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { self?.addOwnedFile(data: png, baseName: "Image", ext: "png") }
                    }
                }
            } else if provider.canLoadObject(ofClass: String.self) {
                _ = provider.loadObject(ofClass: String.self) { [weak self] string, _ in
                    guard let string, let data = string.data(using: .utf8) else { return }
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { self?.addOwnedFile(data: data, baseName: "Text", ext: "txt") }
                    }
                }
            }
        }
    }

    func add(urls: [URL]) {
        var changed = false
        for url in urls where !items.contains(where: { $0.path == url.path }) {
            items.append(TrayItem(path: url.path, addedAt: Date(), ownedByTray: false))
            changed = true
        }
        if changed { save() }
    }

    private func addOwnedFile(data: Data, baseName: String, ext: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        var url = filesDir.appendingPathComponent("\(baseName) \(formatter.string(from: Date())).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = filesDir.appendingPathComponent("\(baseName) \(formatter.string(from: Date())) \(counter).\(ext)")
            counter += 1
        }
        guard (try? data.write(to: url, options: .atomic)) != nil else { return }
        items.append(TrayItem(path: url.path, addedAt: Date(), ownedByTray: true))
        save()
    }

    // MARK: - Actions

    func remove(_ item: TrayItem) {
        if item.ownedByTray { try? FileManager.default.removeItem(at: item.url) }
        items.removeAll { $0.id == item.id }
        save()
    }

    func clear() {
        for item in items where item.ownedByTray { try? FileManager.default.removeItem(at: item.url) }
        items.removeAll()
        save()
    }

    func open(_ item: TrayItem) {
        NSWorkspace.shared.open(item.url)
    }

    func reveal(_ item: TrayItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func airDrop(_ items: [TrayItem]) {
        guard !items.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: items.map(\.url))
    }

    private var persistenceEnabled = true

    private func save() {
        guard persistenceEnabled else { return }
        JSONStore.save(items, to: storeURL)
    }

    #if DEBUG
    /// Shows sample items for `--render-previews` without touching the saved tray.
    func setPreview(items: [TrayItem]) {
        persistenceEnabled = false
        self.items = items
    }
    #endif
}
