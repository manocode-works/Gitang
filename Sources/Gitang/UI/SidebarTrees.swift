import Foundation
import SwiftUI

struct SidebarRefNode: Identifiable {
    let id: String
    let name: String
    var ref: String?
    var children: [SidebarRefNode] = []

    static func build(_ refs: [String]) -> [SidebarRefNode] {
        var roots: [SidebarRefNode] = []
        for ref in refs {
            insert(ref.split(separator: "/").map(String.init), ref: ref, into: &roots, parent: "")
        }
        return sorted(roots)
    }

    private static func insert(_ parts: [String], ref: String, into nodes: inout [SidebarRefNode], parent: String) {
        guard let name = parts.first else { return }
        let path = parent.isEmpty ? name : parent + "/" + name
        if let index = nodes.firstIndex(where: { $0.id == path }) {
            if parts.count == 1 { nodes[index].ref = ref }
            else { insert(Array(parts.dropFirst()), ref: ref, into: &nodes[index].children, parent: path) }
        } else {
            var node = SidebarRefNode(id: path, name: name)
            if parts.count == 1 { node.ref = ref }
            else { insert(Array(parts.dropFirst()), ref: ref, into: &node.children, parent: path) }
            nodes.append(node)
        }
    }

    private static func sorted(_ nodes: [SidebarRefNode]) -> [SidebarRefNode] {
        nodes.map { node in
            var copy = node
            copy.children = sorted(node.children)
            return copy
        }.sorted { a, b in
            if a.name == "main" { return true }
            if b.name == "main" { return false }
            if a.children.isEmpty != b.children.isEmpty { return !a.children.isEmpty }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}

extension ContentView {
    @ViewBuilder
    func sidebarRefs(_ nodes: [SidebarRefNode], remote: Bool) -> some View {
        ForEach(nodes) { node in
            if let ref = node.ref {
                let key = (remote ? "remote:" : "branch:") + ref
                let tracking = remote ? nil : model.branchTracking[ref]
                HStack(spacing: 5) {
                    Image(systemName: remote ? "point.topleft.down.curvedto.point.bottomright.up"
                          : ref == model.branch ? "checkmark" : "point.topleft.down.curvedto.point.bottomright.up")
                        .foregroundStyle(.secondary)
                    if tracking?.isGone == true {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9)).foregroundStyle(.yellow)
                    }
                    Text(node.name).lineLimit(1)
                        .fontWeight(!remote && ref == model.branch ? .bold : .regular)
                    Spacer(minLength: 2)
                    if let tracking, !tracking.isGone {
                        Text("\(tracking.ahead)↑  \(tracking.behind)↓")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
                .tag(key)
                .simultaneousGesture(TapGesture().onEnded { refocusBranch(key) })
                .simultaneousGesture(TapGesture(count: 2).onEnded {
                    guard NSEvent.modifierFlags.isDisjoint(with: [.shift, .command]),
                          model.sidebarSelection == [key] else { return }
                    checkoutBranch(ref, remote: remote)
                })
                .contextMenu {
                    if model.sidebarSelection.count > 1 && model.sidebarSelection.contains(key) {
                        Button("Copy Branch Names") {
                            let names = model.sidebarSelection.sorted().map { $0.dropFirst(7) }
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(names.joined(separator: "\n"), forType: .string)
                        }
                    } else {
                        branchContextMenu(ref, remote: remote)
                    }
                }
            } else {
                DisclosureGroup(isExpanded: sidebarExpansion((remote ? "remote:" : "branch:") + node.id)) {
                    AnyView(sidebarRefs(node.children, remote: remote))
                } label: {
                    Label(node.name, systemImage: remote && !node.id.contains("/") ? "cloud" : "folder")
                        .fontWeight(.semibold)
                }
            }
        }
    }

    func sidebarExpansion(_ key: String) -> Binding<Bool> {
        Binding(get: { !collapsedSidebarGroups.contains(key) }, set: { expanded in
            if expanded { collapsedSidebarGroups.remove(key) }
            else { collapsedSidebarGroups.insert(key) }
        })
    }

    @ViewBuilder
    var sidebarWorktrees: some View {
        if let main = model.worktrees.first {
            if model.worktrees.count == 1 {
                Button { tabs.openWorktree(main) } label: {
                    Label(main.name, systemImage: "folder")
                }
                .buttonStyle(.plain)
            } else {
                DisclosureGroup(isExpanded: sidebarExpansion("worktrees:" + main.path)) {
                    ForEach(model.worktrees.dropFirst()) { worktree in
                        let current = model.repository?.standardizedFileURL == URL(fileURLWithPath: worktree.path).standardizedFileURL
                        Button { tabs.openWorktree(worktree) } label: {
                            Label(worktree.name, systemImage: "folder")
                                .fontWeight(current ? .bold : .regular)
                                .foregroundStyle(current ? Color.white : Color.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 3)
                                .background(current ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .help(worktree.path)
                    }
                } label: {
                    Label(main.name, systemImage: "folder")
                        .fontWeight(model.repository?.standardizedFileURL.path == main.path ? .bold : .regular)
                        .onTapGesture { tabs.openWorktree(main) }
                }
            }
        }
    }
}
