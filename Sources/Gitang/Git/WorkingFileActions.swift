import AppKit
import Foundation
import UniformTypeIdentifiers

extension RepositoryModel {
    private func workingURL(_ path: String) -> URL? {
        repository?.appendingPathComponent(path).standardizedFileURL
    }

    func workingItemExists(_ path: String) -> Bool {
        guard let url = workingURL(path) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    func openWorkingItem(_ path: String) {
        guard let url = workingURL(path) else { return }
        NSWorkspace.shared.open(url)
    }

    func openWorkingItemWithApplication(_ path: String) {
        guard let url = workingURL(path) else { return }
        let panel = NSOpenPanel()
        panel.message = "Choose an application to open \(url.lastPathComponent)"
        panel.allowedContentTypes = [.application]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let application = panel.url else { return }
        NSWorkspace.shared.open([url], withApplicationAt: application, configuration: .init()) { _, error in
            if let error { Task { @MainActor in self.errorMessage = error.localizedDescription } }
        }
    }

    func revealWorkingItem(_ path: String) {
        guard let url = workingURL(path) else { return }
        let existing = FileManager.default.fileExists(atPath: url.path) ? url : url.deletingLastPathComponent()
        NSWorkspace.shared.activateFileViewerSelecting([existing])
    }

    func copyWorkingPaths(_ paths: [String]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths.compactMap { workingURL($0)?.path }.joined(separator: "\n"), forType: .string)
    }

    func stashWorking(paths: [String], onSuccess: (() -> Void)? = nil) {
        guard !paths.isEmpty else { return }
        perform(["stash", "push", "--include-untracked", "-m", "Gitang: selected files", "--"] + paths,
                changesOnly: true, onSuccess: onSuccess)
    }

    func ignoreWorking(paths: [String], folder: String? = nil, locally: Bool, onSuccess: (() -> Void)? = nil) {
        guard let repo = repository, !busy, !paths.isEmpty else { return }
        Task {
            busy = true
            do {
                let target: URL
                if locally {
                    let relative = try await execute(["rev-parse", "--git-path", "info/exclude"])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    target = (relative.hasPrefix("/") ? URL(fileURLWithPath: relative)
                              : repo.appendingPathComponent(relative)).standardizedFileURL
                } else {
                    target = repo.appendingPathComponent(".gitignore")
                }
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                let exists = FileManager.default.fileExists(atPath: target.path)
                var contents = exists ? try String(contentsOf: target, encoding: .utf8) : ""
                for path in folder.map({ [$0] }) ?? paths {
                    let escaped = path.replacingOccurrences(of: "\\", with: "\\\\")
                        .replacingOccurrences(of: "[", with: "\\[")
                        .replacingOccurrences(of: "]", with: "\\]")
                        .replacingOccurrences(of: "*", with: "\\*")
                        .replacingOccurrences(of: "?", with: "\\?")
                    let pattern = "/" + escaped + (folder == nil ? "" : "/")
                    if !contents.split(separator: "\n").contains(Substring(pattern)) {
                        if !contents.isEmpty && !contents.hasSuffix("\n") { contents += "\n" }
                        contents += pattern + "\n"
                    }
                }
                try contents.write(to: target, atomically: true, encoding: .utf8)
                try await refreshChanges()
                onSuccess?()
            } catch { errorMessage = error.localizedDescription }
            busy = false
        }
    }

    func saveWorkingPatch(paths: [String], staged: Bool) {
        guard let repo = repository, !paths.isEmpty else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = paths.count == 1
            ? URL(fileURLWithPath: paths[0]).lastPathComponent + ".patch" : "changes.patch"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        Task {
            do {
                let untracked = staged ? [] : paths.filter { path in
                    changes.first(where: { $0.path == path })?.index == "?"
                }
                let tracked = paths.filter { !untracked.contains($0) }
                var patch = ""
                if !tracked.isEmpty {
                    patch = try await execute(["diff", "--binary", "--no-ext-diff"]
                                              + (staged ? ["--cached"] : []) + ["--"] + tracked)
                }
                for path in untracked {
                    let args = ["diff", "--no-index", "--binary", "--", "/dev/null", path]
                    let result = try await GitProcess.run(args, in: repo)
                    logs.append(LogEntry(command: display(args), output: redacted(String(result.stdout.prefix(100_000))),
                                         code: result.code, duration: result.duration))
                    guard result.code == 0 || result.code == 1 else {
                        throw GitFailure.failed(result.stderr.isEmpty ? "Could not create patch for \(path)." : result.stderr)
                    }
                    patch += result.stdout
                }
                try patch.write(to: destination, atomically: true, encoding: .utf8)
            } catch { errorMessage = error.localizedDescription }
        }
    }
}
