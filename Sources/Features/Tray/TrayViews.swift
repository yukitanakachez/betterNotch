import AppKit
import QuickLookThumbnailing
import SwiftUI

struct TrayPanel: View {
    @ObservedObject var store: TrayStore
    let isDropTargeted: Bool

    var body: some View {
        Group {
            if store.items.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: isDropTargeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                        .font(.system(size: 18, weight: .light))
                        .foregroundStyle(.white.opacity(isDropTargeted ? 0.85 : 0.35))
                    Text("Drop files here to keep them handy.")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    // Top-aligned so a two-line name doesn't lift its icon out of line.
                    LazyHStack(alignment: .top, spacing: 4) {
                        ForEach(store.items) { item in
                            TrayCell(item: item, store: store)
                        }
                    }
                    .padding(.vertical, 2)
                }
                // Widen the scroll area past the panel edge by the cell's inner
                // margin, so the first icon lines up with the header title and the
                // hover highlight uses the margin outside.
                .padding(.horizontal, -TrayCell.iconInset)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                .foregroundStyle(Color.white.opacity(isDropTargeted ? 0.45 : (store.items.isEmpty ? 0.15 : 0)))
        )
    }
}

struct TrayCell: View {
    let item: TrayItem
    @ObservedObject var store: TrayStore
    @State private var hovering = false

    private static let iconSize: CGFloat = 44
    private static let labelWidth: CGFloat = 66
    private static let horizontalPadding: CGFloat = 3
    /// Gap between the cell's edge and its icon.
    static let iconInset = horizontalPadding + (labelWidth - iconSize) / 2

    var body: some View {
        VStack(spacing: 3) {
            FileThumbnail(url: item.url, size: Self.iconSize)
            Text(item.name)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .truncationMode(.middle)
                .frame(width: Self.labelWidth, alignment: .top)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, Self.horizontalPadding)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.1 : 0))
        )
        .overlay(alignment: .topTrailing) {
            if hovering {
                NotchIconButton(symbol: "xmark", size: 8, hoverColor: Color(red: 1, green: 0.4, blue: 0.4), help: "Remove from tray") { store.remove(item) }
                    .background(Circle().fill(Color.black.opacity(0.75)))
                    .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .onTapGesture(count: 2) { store.open(item) }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .contextMenu {
            Button("Open") { store.open(item) }
            Button("Show in Finder") { store.reveal(item) }
            Button("AirDrop") { store.airDrop([item]) }
            Divider()
            Button("Remove from Tray") { store.remove(item) }
        }
        .help(item.path)
    }
}

struct TrayHeaderAccessory: View {
    @ObservedObject var store: TrayStore

    var body: some View {
        if !store.items.isEmpty {
            HStack(spacing: 10) {
                Button { store.airDrop(store.items) } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help("AirDrop everything in the tray")
                Button("Clear") { store.clear() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.white.opacity(0.55))
        }
    }
}

/// Quick Look thumbnail with the Finder icon as an instant placeholder.
struct FileThumbnail: View {
    let url: URL
    let size: CGFloat
    @State private var thumbnail: NSImage?

    var body: some View {
        Image(nsImage: thumbnail ?? NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .task(id: url) {
                let scale = NSScreen.main?.backingScaleFactor ?? 2
                let request = QLThumbnailGenerator.Request(fileAt: url,
                                                           size: CGSize(width: size, height: size),
                                                           scale: scale,
                                                           representationTypes: .thumbnail)
                if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                    thumbnail = rep.nsImage
                }
            }
    }
}
