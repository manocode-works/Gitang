import SwiftUI

struct SidebarWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

struct RepositoryTabBar: View {
    @ObservedObject var tabs: RepositoryTabs

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 3) {
                    ForEach(tabs.items, id: \.id) { item in
                        HStack(spacing: 5) {
                            Button { tabs.select(item.id) } label: {
                                Label(item.repository?.lastPathComponent ?? "Repository", systemImage: "folder")
                                    .lineLimit(1).frame(maxWidth: 160)
                                    .frame(minWidth: 90)
                            }
                            .buttonStyle(.plain)
                            Button { tabs.close(item.id) } label: {
                                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                            }
                            .buttonStyle(.plain)
                            .help("Close repository tab")
                        }
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(item.id == tabs.selectedID && !tabs.managerSelected
                                    ? Color(nsColor: .selectedControlColor) : Color(nsColor: .controlBackgroundColor),
                                    in: RoundedRectangle(cornerRadius: 6))
                    }
                    if tabs.managerSelected {
                        HStack(spacing: 6) {
                            Label("Repository Manager", systemImage: "square.stack")
                            Button { tabs.closeManager() } label: {
                                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(Color(nsColor: .selectedControlColor), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .padding(.horizontal, 6)
            }
            .scrollIndicators(.hidden)
            Button { tabs.showManager() } label: { Image(systemName: "plus") }
                .buttonStyle(.plain)
                .help("Repository Manager")
                .padding(.horizontal, 10)
        }
        .frame(height: 34)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
