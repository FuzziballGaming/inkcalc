import SwiftUI
import NotebookCore

struct NotebookCard: View {
    let summary: NotebookSummary
    let thumbnail: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Rectangle().fill(Color(uiColor: .secondarySystemBackground))
                if let img = thumbnail {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    Image(systemName: "pencil.and.outline").font(.largeTitle).foregroundStyle(.tertiary)
                }
            }
            .aspectRatio(0.77, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.primary.opacity(0.08)))
            .shadow(color: .black.opacity(0.08), radius: 3, y: 1)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(summary.title).font(.subheadline.weight(.medium)).lineLimit(1)
                if summary.isFavorite {
                    Image(systemName: "star.fill").font(.caption2).foregroundStyle(.secondary)
                        .accessibilityLabel("Favorite")
                }
            }
            Text("\(summary.modifiedAt.formatted(date: .abbreviated, time: .shortened)) · \(summary.pageCount) \(summary.pageCount == 1 ? "page" : "pages")")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the notebook")
    }
}
