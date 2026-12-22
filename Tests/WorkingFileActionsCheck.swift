import AppKit
import Foundation

@main struct WorkingFileActionsCheck {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("gitang-actions-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        func git(_ args: [String]) async throws -> String {
            let result = try await GitProcess.run(args, in: root)
            precondition(result.code == 0, "Git failed: \(args)\n\(result.stderr)")
            return result.stdout
        }
        func completed(_ model: RepositoryModel, _ action: (@escaping () -> Void) -> Void) async throws {
            var done = false
            action { done = true }
            for _ in 0..<200 {
                if done { return }
                if let error = model.errorMessage { throw GitFailure.failed(error) }
                try await Task.sleep(nanoseconds: 25_000_000)
            }
            throw GitFailure.failed("Timed out waiting for the file action")
        }

        _ = try await git(["init", "-q", "-b", "main"])
        _ = try await git(["config", "user.name", "Test"])
        _ = try await git(["config", "user.email", "test@example.invalid"])
        let tracked = root.appendingPathComponent("tracked.txt")
        try "original\n".write(to: tracked, atomically: true, encoding: .utf8)
        _ = try await git(["add", "tracked.txt"])
        _ = try await git(["commit", "-qm", "initial"])

        let model = RepositoryModel()
        model.repository = root
        let newFile = root.appendingPathComponent("folder/new.txt")
        try FileManager.default.createDirectory(at: newFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "new\n".write(to: newFile, atomically: true, encoding: .utf8)
        try "edited\n".write(to: tracked, atomically: true, encoding: .utf8)
        await model.pollStatus()
        try await completed(model) { model.discardWorking(paths: ["tracked.txt", "folder/new.txt"], onSuccess: $0) }
        let restored = try String(contentsOf: tracked, encoding: .utf8)
        precondition(restored == "original\n")
        precondition(!FileManager.default.fileExists(atPath: newFile.path))
        precondition(model.changes.isEmpty)

        try "new\n".write(to: newFile, atomically: true, encoding: .utf8)
        await model.pollStatus()
        try await completed(model) { model.ignoreWorking(paths: ["folder/new.txt"], folder: "folder", locally: true, onSuccess: $0) }
        let excluded = try await git(["check-ignore", "folder/new.txt"])
        precondition(excluded.trimmingCharacters(in: .whitespacesAndNewlines) == "folder/new.txt")
        precondition(model.changes.isEmpty)

        try "stashed\n".write(to: tracked, atomically: true, encoding: .utf8)
        await model.pollStatus()
        try await completed(model) { model.stashWorking(paths: ["tracked.txt"], onSuccess: $0) }
        let stashedFile = try String(contentsOf: tracked, encoding: .utf8)
        let stashes = try await git(["stash", "list"])
        precondition(stashedFile == "original\n")
        precondition(stashes.contains("Gitang: selected files"))

        let stagedFile = root.appendingPathComponent("staged.txt")
        try "staged\n".write(to: stagedFile, atomically: true, encoding: .utf8)
        _ = try await git(["add", "staged.txt"])
        await model.pollStatus()
        try await completed(model) { model.stashWorking(paths: ["staged.txt"], onSuccess: $0) }
        precondition(!FileManager.default.fileExists(atPath: stagedFile.path))
        precondition(!model.changes.contains(where: { $0.path == "staged.txt" }))
        print("PASS: discard, local ignore, and unstaged/staged file stash")
    }
}
