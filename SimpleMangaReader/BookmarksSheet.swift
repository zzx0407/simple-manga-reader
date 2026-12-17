import SwiftUI

struct BookmarksSheet: View {
    let documentKey: String
    let totalPages: Int
    let onSelect: (Int) -> Void

    @EnvironmentObject private var bookmarks: BookmarkStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                let pages = bookmarks.pages(for: documentKey)
                if pages.isEmpty {
                    ContentUnavailableView(
                        "还没有书签",
                        systemImage: "bookmark",
                        description: Text("阅读时点书签按钮，把当前页加入这里")
                    )
                } else {
                    List {
                        ForEach(pages, id: \.self) { page in
                            Button {
                                dismiss()
                                onSelect(page)
                            } label: {
                                HStack {
                                    Image(systemName: "bookmark.fill")
                                        .foregroundStyle(.orange)
                                    Text(pageLabel(page))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.footnote)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    bookmarks.remove(key: documentKey, page: page)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("书签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func pageLabel(_ page: Int) -> String {
        "第 \(page + 1) 页 / 共 \(max(totalPages, 1)) 页"
    }
}