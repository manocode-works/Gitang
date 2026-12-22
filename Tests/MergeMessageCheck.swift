import AppKit
import Foundation

@main struct MergeMessageCheck {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("gitang-merge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        func git(_ arguments: [String], succeeds: Bool = true) async throws -> GitResult {
            let result = try await GitProcess.run(arguments, in: root)
            precondition((result.code == 0) == succeeds, "Git failed: \(arguments)\n\(result.stderr)")
            return result
        }

        _ = try await git(["init", "-q", "-b", "main"])
        _ = try await git(["config", "user.name", "Test"])
        _ = try await git(["config", "user.email", "test@example.invalid"])
        let file = root.appendingPathComponent("file.txt")
        try "base\n".write(to: file, atomically: true, encoding: .utf8)
        _ = try await git(["add", "file.txt"])
        _ = try await git(["commit", "-qm", "base"])
        _ = try await git(["switch", "-q", "-c", "feature"])
        try "feature\n".write(to: file, atomically: true, encoding: .utf8)
        _ = try await git(["commit", "-qam", "feature"])
        _ = try await git(["switch", "-q", "main"])
        try "main\n".write(to: file, atomically: true, encoding: .utf8)
        _ = try await git(["commit", "-qam", "main"])
        let model = RepositoryModel()
        model.repository = root
        await model.refresh()
        precondition(!model.mergeInProgress)
        _ = try await git(["merge", "feature"], succeeds: false)
        await model.pollStatus()
        precondition(model.mergeInProgress && model.unresolvedConflictCount == 1)
        precondition(model.mergeSummary.contains("feature"))
        precondition(model.commitMessage.isEmpty)

        try "resolved\n".write(to: file, atomically: true, encoding: .utf8)
        _ = try await git(["add", "file.txt"])
        await model.pollStatus()
        precondition(model.mergeInProgress && model.unresolvedConflictCount == 0)
        precondition(model.commitMessage.contains("Merge branch 'feature'"))
        precondition(model.commitDescription.contains("Conflicts:") && model.commitDescription.contains("file.txt"))

        model.commitMessage = "Edited merge subject"
        await model.pollStatus()
        precondition(model.commitMessage == "Edited merge subject")
        _ = try await git(["merge", "--abort"])
        await model.pollStatus()
        precondition(!model.mergeInProgress && model.commitMessage == "Edited merge subject")
        print("PASS: resolved merge fills Git message and preserves user edits")
    }
}
