import AppKit
import Foundation

@main struct BranchSwitchCheck {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("gitang-switch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        @discardableResult
        func git(_ arguments: [String]) throws -> String {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.currentDirectoryURL = root
            process.arguments = arguments
            let output = Pipe()
            process.standardOutput = output
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            precondition(process.terminationStatus == 0, "Git failed: \(arguments)")
            return String(decoding: data, as: UTF8.self)
        }

        func waitForSwitch(_ model: RepositoryModel, after previousCount: Int, succeeds: Bool = true) async throws {
            for _ in 0..<200 {
                if model.operations.count > previousCount,
                   let operation = model.operations.last, !operation.isRunning, !model.busy {
                    precondition((operation.exitCode == 0) == succeeds,
                                 "Unexpected branch switch result: \(model.errorMessage ?? operation.output)")
                    return
                }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            throw GitFailure.failed("Timed out waiting for branch switch")
        }

        try git(["init", "-q", "-b", "main"])
        try git(["config", "user.name", "Test"])
        try git(["config", "user.email", "test@example.invalid"])
        precondition(RepositoryOrganization.name(from: "git@github.com:Example-works/api.git") == "Example-works")
        precondition(RepositoryOrganization.name(from: "https://github.com/Example/web.git") == "Example")
        precondition(RepositoryOrganization.name(from: "ssh://git@bitbucket.org/team/app.git") == "bitbucket.org / team")
        precondition(RepositoryOrganization.name(from: "/local/path") == nil)
        try "base\n".write(to: root.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try git(["add", "file.txt"])
        try git(["commit", "-qm", "initial"])
        let occupiedWorktree = FileManager.default.temporaryDirectory.appendingPathComponent("gitang-occupied-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: occupiedWorktree) }
        try git(["worktree", "add", "-q", "-b", "occupied", occupiedWorktree.path, "main"])
        let worktreeModel = RepositoryModel()
        worktreeModel.repository = root
        let listedWorktrees = RepositoryModel.parseWorktrees(try git(["worktree", "list", "--porcelain"]))
        precondition(listedWorktrees.count == 2)
        precondition(listedWorktrees.contains {
            $0.branch == "occupied" && URL(fileURLWithPath: $0.path).standardizedFileURL == occupiedWorktree.standardizedFileURL
        })
        let locatedWorktree = try await worktreeModel.checkedOutWorktree(for: "occupied")
        precondition(locatedWorktree?.standardizedFileURL == occupiedWorktree.standardizedFileURL)
        let missingWorktree = try await worktreeModel.checkedOutWorktree(for: "missing")
        precondition(missingWorktree == nil)
        try git(["switch", "-q", "-c", "old"])
        try "staged\n".write(to: root.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try git(["add", "file.txt"])
        try "staged\nunstaged\n".write(to: root.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try "untracked\n".write(to: root.appendingPathComponent("new.txt"), atomically: true, encoding: .utf8)

        let model = RepositoryModel()
        model.repository = root
        await model.refresh()
        let firstCount = model.operations.count
        model.switchWithLocalChanges(["switch", "-c", "new", "main"], to: "new", handling: .stashAndReapply)
        try await waitForSwitch(model, after: firstCount)
        precondition(model.branch == "new")
        let restored = try git(["status", "--porcelain=v1"])
        precondition(restored.contains("MM file.txt") && restored.contains("?? new.txt"), "Local changes were not restored: \(restored)")
        let stashList = try git(["stash", "list"])
        precondition(stashList.isEmpty, "The temporary stash was not removed")

        try git(["reset", "--hard", "HEAD"])
        try git(["clean", "-fd"])
        try git(["switch", "-q", "main"])
        try git(["switch", "-q", "-c", "old2"])
        try "discarded\n".write(to: root.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try "untracked\n".write(to: root.appendingPathComponent("new.txt"), atomically: true, encoding: .utf8)
        await model.refresh()
        let secondCount = model.operations.count
        model.switchWithLocalChanges(["switch", "-c", "new2", "main"], to: "new2", handling: .discard)
        try await waitForSwitch(model, after: secondCount)
        precondition(model.branch == "new2")
        let discardedStatus = try git(["status", "--porcelain=v1"])
        precondition(discardedStatus.isEmpty)
        precondition(!FileManager.default.fileExists(atPath: root.appendingPathComponent("new.txt").path))

        try git(["switch", "-q", "-c", "conflict-source"])
        try "source\n".write(to: root.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try git(["add", "file.txt"])
        try git(["commit", "-qm", "source change"])
        try git(["branch", "dejan/delete-test"])
        try git(["switch", "-q", "main"])
        await model.refresh()
        var prompts = 0
        let beforeDelete = model.operations.count
        model.deleteLocalBranch("dejan/delete-test") { prompts += 1; return false }
        try await waitForSwitch(model, after: beforeDelete, succeeds: false)
        precondition(prompts == 1 && model.errorMessage == nil)
        let retained = try git(["branch", "--list", "dejan/delete-test"])
        precondition(retained.contains("dejan/delete-test"))
        model.deleteLocalBranch("dejan/delete-test") { prompts += 1; return true }
        try await waitForSwitch(model, after: beforeDelete + 2)
        precondition(prompts == 2 && !model.branches.contains("dejan/delete-test"))
        precondition(model.branch == "main" && model.branches.contains("conflict-source"))
        try git(["switch", "-q", "conflict-source"])
        try "source\nwork\n".write(to: root.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        await model.refresh()
        let conflictCount = model.operations.count
        model.switchWithLocalChanges(["switch", "-c", "new3", "main"], to: "new3", handling: .stashAndReapply)
        try await waitForSwitch(model, after: conflictCount, succeeds: false)
        precondition(model.branch == "new3")
        let preservedStash = try git(["stash", "list"])
        precondition(!preservedStash.isEmpty && model.errorMessage?.contains("stash") == true)
        print("PASS: branch creation preserves changes, discards on request, and retains a conflicting stash")
    }
}
