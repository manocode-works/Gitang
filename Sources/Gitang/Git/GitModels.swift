import Foundation

struct Change: Identifiable, Hashable {
    let id: String
    let index: Character
    let worktree: Character
    let path: String
    var staged: Bool { index != " " && index != "?" }
    var unstaged: Bool { worktree != " " || index == "?" }
}

struct FileTreeNode: Identifiable {
    let id: String
    let name: String
    var children: [FileTreeNode] = []
    var change: Change?

    var filePaths: [String] {
        (change.map { [$0.path] } ?? []) + children.flatMap(\.filePaths)
    }

    static func build(_ changes: [Change]) -> [FileTreeNode] {
        var roots: [FileTreeNode] = []
        for change in changes {
            let parts = change.path.split(separator: "/").map(String.init)
            insert(parts, change: change, into: &roots, parent: "")
        }
        return sorted(roots)
    }

    private static func insert(_ parts: [String], change: Change, into nodes: inout [FileTreeNode], parent: String) {
        guard let name = parts.first else { return }
        let path = parent.isEmpty ? name : parent + "/" + name
        if let index = nodes.firstIndex(where: { $0.id == path }) {
            if parts.count == 1 { nodes[index].change = change }
            else { insert(Array(parts.dropFirst()), change: change, into: &nodes[index].children, parent: path) }
        } else {
            var node = FileTreeNode(id: path, name: name)
            if parts.count == 1 { node.change = change }
            else { insert(Array(parts.dropFirst()), change: change, into: &node.children, parent: path) }
            nodes.append(node)
        }
    }

    private static func sorted(_ nodes: [FileTreeNode]) -> [FileTreeNode] {
        nodes.map { node in
            var value = node
            value.children = sorted(value.children)
            return value
        }.sorted { a, b in
            if a.children.isEmpty != b.children.isEmpty { return !a.children.isEmpty }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}

struct Commit: Identifiable, Hashable {
    let id: String
    let subject: String
    let author: String
    let date: String
    let parents: [String]
    let refs: String
    let graph: CommitGraphRow
}

struct CommitGraphEdge: Hashable {
    let from: Int
    let to: Int
    let color: Int
}

struct CommitGraphRow: Hashable {
    let lane: Int
    let color: Int
    let width: Int
    let incoming: [CommitGraphEdge]
    let outgoing: [CommitGraphEdge]
}

struct BranchTracking: Equatable {
    let upstream: String
    let ahead: Int
    let behind: Int
    let isGone: Bool
}

struct GitWorktree: Identifiable, Equatable {
    let path: String
    let branch: String?
    var id: String { path }
    var name: String { URL(fileURLWithPath: path).lastPathComponent }
}

struct WorktreeFocus: Equatable {
    let id = UUID()
    let branch: String?
}

struct CommitFile: Identifiable {
    let id: String
    let status: String
    let path: String
}

struct LogEntry: Identifiable {
    let id = UUID()
    let command: String
    let output: String
    let code: Int32
    let duration: TimeInterval
}

struct GitOperation: Identifiable {
    let id = UUID()
    let title: String
    let command: String
    let started: Date
    var output = ""
    var finished: Date?
    var exitCode: Int32?

    var isRunning: Bool { finished == nil }
}

enum BranchChangeHandling {
    case keep
    case stashAndReapply
    case discard
}
