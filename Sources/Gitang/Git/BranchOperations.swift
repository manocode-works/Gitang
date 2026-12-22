import Foundation

extension RepositoryModel {
    func deleteLocalBranch(_ name: String, confirmForce: @escaping () -> Bool) {
        guard let repo = repository, name != branch, branches.contains(name) else { return }
        perform(["branch", "-d", "--", name], onFailure: { [self] message in
            guard repository == repo else { return }
            guard message.contains("branch '\(name)' is not fully merged") else {
                errorMessage = message
                return
            }
            guard confirmForce(), repository == repo, name != branch else { return }
            perform(["branch", "-D", "--", name])
        })
    }

    func openPullRequest(for branchName: String) {
        guard let repo = repository else { return }
        let paths = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"]
        guard let executable = paths.first(where: FileManager.default.isExecutableFile(atPath:)) else {
            errorMessage = "Install GitHub CLI (gh) to open the pull request page."
            return
        }
        Task {
            do {
                let arguments = ["pr", "create", "--web", "--head", branchName]
                let result = try await GitProcess.run(arguments, in: repo, executable: URL(fileURLWithPath: executable))
                logs.append(LogEntry(command: "gh pr create --web --head '\(branchName)'",
                                     output: result.stdout + result.stderr, code: result.code,
                                     duration: result.duration))
                if logs.count > 200 { logs.removeFirst(logs.count - 200) }
                guard result.code == 0 else {
                    throw GitFailure.failed(result.stderr.isEmpty ? "GitHub CLI could not open the pull request page." : result.stderr)
                }
            } catch { errorMessage = error.localizedDescription }
        }
    }

    func mergeBranch(_ source: String, into target: String) {
        guard repository != nil, branches.contains(source), branches.contains(target), source != target else { return }
        integrate(into: target, arguments: ["merge", "--no-edit", "refs/heads/\(source)"])
    }

    func fastForwardBranch(_ name: String) {
        guard repository != nil, branches.contains(name),
              let upstream = branchTracking[name]?.upstream else { return }
        integrate(into: name, arguments: ["merge", "--ff-only", "refs/remotes/\(upstream)"])
    }

    func fastForwardBranch(_ name: String, to remoteBranch: String) {
        guard repository != nil, branches.contains(name), remoteBranches.contains(remoteBranch) else { return }
        integrate(into: name, arguments: ["merge", "--ff-only", "refs/remotes/\(remoteBranch)"])
    }

    func pullBranch(_ name: String) {
        guard repository != nil, branches.contains(name),
              let tracking = branchTracking[name], !tracking.isGone else { return }
        integrate(into: name, arguments: ["pull", "--ff-only"])
    }

    func mergeRemoteBranch(_ source: String, into target: String) {
        guard repository != nil, remoteBranches.contains(source), branches.contains(target),
              !source.hasSuffix("/HEAD") else { return }
        integrate(into: target, arguments: ["merge", "--no-edit", "refs/remotes/\(source)"])
    }

    func rebaseCurrentBranch(onto name: String, remote: Bool) {
        guard repository != nil, branch != "Detached HEAD", !rebaseInProgress,
              (remote ? remoteBranches.contains(name) : branches.contains(name)),
              name != branch else { return }
        let ref = remote ? "refs/remotes/\(name)" : "refs/heads/\(name)"
        integrate(into: branch, arguments: ["rebase", ref])
    }

    func interactiveRebase(onto name: String, remote: Bool, todo: String) {
        guard let repo = repository, branch != "Detached HEAD", !rebaseInProgress else { return }
        let ref = remote ? "refs/remotes/\(name)" : "refs/heads/\(name)"
        Task {
            busy = true
            let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("gitang-rebase-\(UUID().uuidString)")
            defer {
                try? FileManager.default.removeItem(at: temporary)
                busy = false
            }
            do {
                let status = try await execute(["status", "--porcelain=v1", "-z", "--untracked-files=all"])
                guard status.isEmpty else { throw GitFailure.failed("Commit or stash working changes before rebasing.") }
                try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
                let todoURL = temporary.appendingPathComponent("todo")
                let editorURL = temporary.appendingPathComponent("editor.sh")
                try todo.write(to: todoURL, atomically: true, encoding: .utf8)
                try "#!/bin/sh\n/bin/cp \"$GITANG_REBASE_TODO\" \"$1\"\n".write(to: editorURL, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: editorURL.path)
                let result = try await GitProcess.run(["-c", "core.editor=true", "rebase", "-i", ref], in: repo,
                                                      environment: ["GIT_SEQUENCE_EDITOR": editorURL.path,
                                                                    "GIT_EDITOR": "true",
                                                                    "GITANG_REBASE_TODO": todoURL.path])
                logs.append(LogEntry(command: "git rebase -i \(ref)", output: result.stdout + result.stderr,
                                     code: result.code, duration: result.duration))
                if logs.count > 200 { logs.removeFirst(logs.count - 200) }
                guard result.code == 0 else {
                    throw GitFailure.failed(result.stderr.isEmpty ? "Interactive rebase stopped. Resolve conflicts, then continue or abort." : result.stderr)
                }
                await refresh()
            } catch {
                let message = error.localizedDescription
                await refresh()
                errorMessage = message
            }
        }
    }

    private func integrate(into target: String, arguments: [String]) {
        Task {
            busy = true
            do {
                let status = try await execute(["status", "--porcelain=v1", "-z", "--untracked-files=all"])
                guard status.isEmpty else {
                    throw GitFailure.failed("Commit or stash working changes before updating branches.")
                }
                if branch != target {
                    try await execute(["switch", target])
                }
                selectedSection = "branch:\(target)"
                try await execute(arguments)
                await refresh()
            } catch {
                let message = error.localizedDescription
                await refresh()
                errorMessage = message
            }
            busy = false
        }
    }
}
