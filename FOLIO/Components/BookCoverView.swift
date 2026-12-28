import SwiftUI

/// Cover art when available; otherwise a deterministic typographic cover
/// (initials + title) in the accent palette — never a broken-image placeholder.
struct BookCoverView: View {
    let title: String
    let author: String
    let coverURL: URL?
    var width: CGFloat = 72

    var body: some View {
        Group {
            if let coverURL {
                AsyncImage(url: coverURL) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    default: fallback
                    }
                }
            } else { fallback }
        }
        .frame(width: width, height: width * 1.42)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.hairline, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.45), radius: 6, y: 3)
    }

    private var fallback: some View {
        ZStack {
            LinearGradient(colors: [Palette.surface2, Palette.accentDim.opacity(0.35)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 6) {
                Text(initials)
                    .font(FolioFont.serif(width * 0.32, weight: .bold))
                    .foregroundStyle(Palette.accent)
                Text(title)
                    .font(FolioFont.serif(10, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .padding(.horizontal, 8)
                if !author.isEmpty {
                    Text(author).font(FolioFont.ui(8)).foregroundStyle(Palette.secondary)
                        .lineLimit(1).padding(.horizontal, 8)
                }
            }
            .padding(6)
        }
    }

    private var initials: String {
        title.split(separator: " ").prefix(2)
            .compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
}

struct MetaChip: View {
    let text: String
    var body: some View {
        Text(text)
            .font(FolioFont.ui(11, weight: .medium))
            .foregroundStyle(Palette.secondary)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Palette.surface2)
            .clipShape(Capsule())
    }
}

struct ProgressBar: View {
    let fraction: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3).fill(Palette.surface2)
                RoundedRectangle(cornerRadius: 3).fill(Palette.accent)
                    .frame(width: max(0, min(1, fraction)) * geo.size.width)
            }
        }
        .frame(height: 5)
    }
}
