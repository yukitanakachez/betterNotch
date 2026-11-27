import AppKit
import SwiftUI

struct ClipboardPanel: View {
    @ObservedObject var store: ClipboardStore

    var body: some View {
        let items = store.sortedItems
        if items.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(.white.opacity(0.35))
                Text("Copied text, images and files show up here.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(items) { item in
                        ClipCard(item: item, store: store)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

struct ClipCard: View {
    let item: ClipItem
    @ObservedObject var store: ClipboardStore
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            preview
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            HStack(spacing: 4) {
                if let icon = AppIconCache.icon(for: item.appBundleID) {
                    Image(nsImage: icon).resizable().frame(width: 12, height: 12)
                }
                Text(item.date, format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if item.pinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .padding(8)
        .frame(width: 132, height: 80)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.13 : 0.08))
        )
        .overlay(alignment: .topTrailing) {
            if hovering {
                HStack(spacing: 2) {
                    NotchIconButton(symbol: item.pinned ? "pin.slash.fill" : "pin.fill", size: 9,
                                    hoverColor: .yellow, help: item.pinned ? "Unpin" : "Pin") { store.togglePin(item) }
                    NotchIconButton(symbol: "xmark", size: 9, hoverColor: Color(red: 1, green: 0.4, blue: 0.4), help: "Delete") { store.remove(item) }
                }
                .padding(4)
                .background(Capsule().fill(Color.black.opacity(0.7)))
                .padding(4)
                .transition(.opacity)
            }
        }
        .overlay {
            if store.lastCopiedID == item.id {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.black.opacity(0.6))
                    .overlay(Label("Copied", systemImage: "checkmark")
                        .font(.system(size: 12, weight: .semibold)))
                    .transition(.opacity)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture { store.copy(item) }
        .onDrag { dragProvider() }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .animation(.easeOut(duration: 0.2), value: store.lastCopiedID)
        .help("Click to copy")
    }

    @ViewBuilder private var preview: some View {
        switch item.kind {
        case .text:
            Text(item.previewText)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(3)
                .truncationMode(.tail)
                .multilineTextAlignment(.leading)
        case .image:
            if let image = store.image(for: item) {
                // Scale the whole image down to fit the card, whatever its shape.
                Color.clear
                    .overlay {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.black.opacity(0.25))
                    )
            } else {
                Image(systemName: "photo").foregroundStyle(.white.opacity(0.4))
            }
        case .files:
            let urls = item.fileURLs
            HStack(spacing: 6) {
                if let first = urls.first {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: first.path))
                        .resizable()
                        .frame(width: 26, height: 26)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(urls.first?.lastPathComponent ?? "")
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(2)
                        .truncationMode(.tail)
                    if urls.count > 1 {
                        Text("+\(urls.count - 1) more")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
            }
        }
    }

    private func dragProvider() -> NSItemProvider {
        switch item.kind {
        case .text:
            return NSItemProvider(object: (item.text ?? "") as NSString)
        case .image:
            return store.imageURL(for: item).flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider()
        case .files:
            return item.fileURLs.first.flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider()
        }
    }
}

struct ClipboardHeaderAccessory: View {
    @ObservedObject var store: ClipboardStore

    var body: some View {
        if store.items.contains(where: { !$0.pinned }) {
            Button("Clear") { store.clearUnpinned() }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .help("Clear history (keeps pinned items)")
        }
    }
}

extension ClipItem {
    /// Text for the card: whitespace runs collapsed so blank lines and indentation
    /// don't push the content out of view, and capped so huge copies stay cheap to lay out.
    var previewText: String {
        let head = (text ?? "").prefix(400)
        let words = head.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
        var result = words.joined(separator: " ")
        if (text?.count ?? 0) > 400 { result += "…" }
        return result
    }
}
