import Foundation

enum FileSelection {
    static func visibleKeys(in nodes: [FileTreeNode], prefix: String, collapsed: Set<String>) -> [String] {
        nodes.flatMap { node -> [String] in
            if node.children.isEmpty { return node.change.map { [prefix + $0.path] } ?? [] }
            guard !collapsed.contains(prefix + node.id) else { return [] }
            return visibleKeys(in: node.children, prefix: prefix, collapsed: collapsed)
        }
    }

    static func range(in ordered: [String], from anchor: String?, to target: String) -> Set<String> {
        guard let anchor, let first = ordered.firstIndex(of: anchor),
              let last = ordered.firstIndex(of: target) else { return [target] }
        return Set(ordered[min(first, last)...max(first, last)])
    }

    static func nextKey(in ordered: [String], removing keys: Set<String>) -> String? {
        guard let last = ordered.lastIndex(where: { keys.contains($0) }) else {
            return ordered.first(where: { !keys.contains($0) })
        }
        return ordered.dropFirst(last + 1).first(where: { !keys.contains($0) })
            ?? ordered.prefix(last + 1).reversed().first(where: { !keys.contains($0) })
    }
}
