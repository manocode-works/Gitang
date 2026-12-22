import AppKit
import Foundation

@main struct RefreshCheck {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("gitang-refresh-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func git(_ args: [String]) throws {
            let p = Process()
            p.executableURL = GitProcess.executable()
            p.currentDirectoryURL = root
            p.arguments = args
            try p.run()
            p.waitUntilExit()
            precondition(p.terminationStatus == 0, "Git failed: \(args)")
        }
        try git(["init", "-q", "-b", "main"])
        try git(["config", "user.name", "Test"])
        try git(["config", "user.email", "test@example.invalid"])
        let tracked = root.appendingPathComponent("tracked.txt")
        try "before\n".write(to: tracked, atomically: true, encoding: .utf8)
        try git(["add", "tracked.txt"])
        try git(["commit", "-qm", "initial"])
        let model = RepositoryModel()
        model.repository = root
        await model.pollStatus()
        precondition(model.changes.isEmpty)
        precondition(model.branch == "main")
        try git(["switch", "-q", "-c", "feature"])
        await model.pollStatus()
        precondition(model.branch == "feature")
        try git(["switch", "-q", "main"])
        await model.pollStatus()
        precondition(model.branch == "main")
        try git(["update-ref", "refs/remotes/origin/main", "HEAD"])
        try git(["update-ref", "refs/remotes/origin/dejan/nested/topic", "HEAD"])
        try git(["symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main"])
        await model.refresh()
        precondition(Set(model.remoteBranches) == ["origin/main", "origin/dejan/nested/topic"])
        precondition(model.branchTips["remote:origin/dejan/nested/topic"] == model.branchTips["branch:main"])
        let pair: Set<String> = ["branch:main", "branch:feature"]
        model.selectSidebarRows(["branch:feature"])
        model.selectSidebarRows(pair)
        await model.refresh()
        precondition(model.sidebarSelection == pair && model.selectedSection == "History")
        precondition(model.branch == "main" && model.branchTips["branch:feature"] != nil)
        precondition(model.branchTips["branch:main"] == model.branchTips["branch:feature"])
        model.selectSidebarRows(["branch:feature"])
        precondition(model.selectedSection == "branch:feature")
        model.selectSidebarRows(["branch:feature", "Changes"])
        precondition(model.sidebarSelection == ["Changes"])
        model.selectedSection = "History"
        let nested = root.appendingPathComponent("folder/nested/new.txt")
        try FileManager.default.createDirectory(at: nested.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "new\n".write(to: nested, atomically: true, encoding: .utf8)
        try "another\n".write(to: root.appendingPathComponent("folder/nested/another.txt"), atomically: true, encoding: .utf8)
        try "after\n".write(to: tracked, atomically: true, encoding: .utf8)
        await model.pollStatus()
        precondition(model.changes.contains { $0.path == "folder/nested/new.txt" && $0.unstaged })
        precondition(model.changes.contains { $0.path == "tracked.txt" && $0.unstaged })
        let folder = FileTreeNode.build(model.changes).first { $0.id == "folder" }
        precondition(Set(folder?.filePaths ?? []) == ["folder/nested/new.txt", "folder/nested/another.txt"])
        let order = FileSelection.visibleKeys(in: FileTreeNode.build(model.changes), prefix: "unstaged:", collapsed: [])
        precondition(order.count == 3)
        precondition(FileSelection.range(in: order, from: order[0], to: order[1]) == Set(order[0...1]))
        precondition(FileSelection.range(in: order, from: order[1], to: order[0]) == Set(order[0...1]))
        var graph = CommitGraphLayout()
        let merge = graph.row(for: "merge", parents: ["main-parent", "feature-parent"])
        precondition(merge.outgoing.contains { $0.from == 0 && $0.to == 1 })
        let mainParent = graph.row(for: "main-parent", parents: ["base"])
        precondition(mainParent.incoming.contains { $0.from == 1 && $0.to == 1 })
        let featureParent = graph.row(for: "feature-parent", parents: ["base"])
        precondition(featureParent.outgoing.contains { $0.from == 1 && $0.to == 0 })
        let collapsedOrder = FileSelection.visibleKeys(in: FileTreeNode.build(model.changes), prefix: "unstaged:", collapsed: ["unstaged:folder"])
        precondition(collapsedOrder == ["unstaged:tracked.txt"])
        let logCount = model.logs.count
        await withCheckedContinuation { continuation in
            model.stage(paths: ["folder/nested/new.txt", "folder/nested/another.txt"]) {
                continuation.resume()
            }
        }
        precondition(model.changes.contains { $0.path == "folder/nested/new.txt" && $0.staged })
        precondition(model.changes.contains { $0.path == "folder/nested/another.txt" && $0.staged })
        precondition(model.logs.count == logCount + 2, "Staging should run add and status only")
        await withCheckedContinuation { continuation in
            model.unstage(paths: ["folder/nested/new.txt", "folder/nested/another.txt"]) {
                continuation.resume()
            }
        }
        precondition(model.changes.contains { $0.path == "folder/nested/new.txt" && $0.unstaged })
        precondition(model.logs.count == logCount + 4, "Unstaging should run restore and status only")
        try git(["add", "folder/nested/new.txt"])
        await model.pollStatus()
        precondition(model.changes.contains { $0.path == "folder/nested/new.txt" && $0.staged })
        print("PASS: branch switching, nested new file, tracked edit, and external staging refresh")
    }
}
