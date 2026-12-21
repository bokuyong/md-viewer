import SwiftUI

struct TOCEntry: Decodable, Identifiable {
    let level: Int
    let text: String
    let id: String
}

/// 목차 시트(mdview.toc() 결과).
struct TOCView: View {
    let entries: [TOCEntry]
    let onSelect: (TOCEntry) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if entries.isEmpty {
                    Text(L("viewer.tocEmpty")).foregroundStyle(.secondary)
                } else {
                    List(entries) { e in
                        Button { onSelect(e) } label: {
                            Text(e.text)
                                .font(e.level <= 1 ? .headline : (e.level == 2 ? .body : .subheadline))
                                .foregroundStyle(e.level <= 2 ? .primary : .secondary)
                                .padding(.leading, CGFloat(max(0, e.level - 1)) * 14)
                                .lineLimit(2)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle(L("viewer.toc"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
