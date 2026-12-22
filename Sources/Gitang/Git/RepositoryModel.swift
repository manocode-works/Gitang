import AppKit
import Foundation
import SwiftUI

@MainActor
final class RepositoryModel: ObservableObject {
    let id = UUID()
    var onOpenRepository: ((URL) -> Void)?
    @Published var repository: URL?
    @Published var branch = ""
    @Published var changes: [Change] = []
    @Published var commits: [Commit] = []
    @Published var branches: [String] = []
    @Published var remoteBranches: [String] = []
    @Published var worktrees: [GitWorktree] = []
    @Published var worktreeFocus: WorktreeFocus?
    @Published var branchTracking: [String: BranchTracking] = [:]
    @Published var rebaseInProgress = false
    @Published var mergeInProgress = false
    @Published var unresolvedConflictCount = 0
    @Published var mergeSummary = ""
    @Published var selectedCommitMessage = ""
    @Published var selectedCommitFiles: [CommitFile] = []
    @Published var selectedFilePatch = ""
    @Published var logs: [LogEntry] = []
    @Published var operations: [GitOperation] = []
    @Published var errorMessage: String?
    @Published var busy = false
    @Published var commitMessage = ""
    @Published var commitDescription = ""
    @Published var workingPatch = ""
    @Published var showLog = true
    @Published private(set) var sidebarSelection: Set<String> = ["History"]
    @Published private(set) var branchTips: [String: String] = [:]

    var selectedSection: String {
        get { sidebarSelection.count == 1 ? sidebarSelection.first! : "History" }
        set { sidebarSelection = [newValue] }
    }

    func selectSidebarRows(_ rows: Set<String>) {
        // Navigation rows are exclusive, even on a modified click.
        let added = rows.subtracting(sidebarSelection)
        let refs = rows.filter { $0.hasPrefix("branch:") || $0.hasPrefix("remote:") }
        if added.contains("Changes") || added.contains("History") {
            selectedSection = added.contains("History") ? "History" : "Changes"
        } else if !refs.isEmpty || rows.isEmpty {
            sidebarSelection = refs
        }
    }

    @Published var identityName = ""
    @Published var identityEmail = ""
    @Published var identityNameScope = ""
    @Published var identityEmailScope = ""
    @Published var editName = ""
    @Published var editEmail = ""
    @Published var remoteURL = ""
    @Published var authSummary = ""
    private var generation = 0
    private var historyRequest = 0
    private var statusPollInFlight = false
    private var lastTrackingPoll = Date.distantPast
    private var mergeHeadPath: URL?
    private var mergeMessagePath: URL?
    private var populatedMergeHead: String?
    private var populatedMergeSubject: String?
    private var populatedMergeDescription: String?
    private var previewPath: String?
    private var previewStaged = false
    private var commitMessageHistory: [(subject: String, description: String)] = []
    private var commitMessageCursor: Int?
    private var commitMessageDraft: (subject: String, description: String)?
    private var commitMessageHistoryLoading = false
    var currentTracking: BranchTracking? { branchTracking[branch] }
    var activeOperation: GitOperation? { operations.last(where: \.isRunning) }

    func openPicker() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            if let onOpenRepository { onOpenRepository(url) }
            else { open(url) }
        }
    }

    func open(_ url: URL) {
        repository = url
        generation += 1
        changes = []
        commits = []
        branch = ""
        branchTracking = [:]
        worktrees = []
        rebaseInProgress = false
        mergeInProgress = false
        unresolvedConflictCount = 0
        mergeSummary = ""
        mergeHeadPath = nil
        mergeMessagePath = nil
        populatedMergeHead = nil
        resetCommitMessageHistory()
        lastTrackingPoll = .distantPast
        Task { await refresh() }
    }

    func openRecent() {
        guard let path = UserDefaults.standard.stringArray(forKey: "recentRepositories")?.first
            ?? UserDefaults.standard.string(forKey: "recentRepository") else { return }
        open(URL(fileURLWithPath: path))
    }

    func display(_ arguments: [String]) -> String {
        (["git"] + arguments).map { value in
            value.rangeOfCharacter(from: .whitespacesAndNewlines.union(.init(charactersIn: "'\"\\$`"))) == nil
                ? value : "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }.joined(separator: " ")
    }

    func redacted(_ value: String) -> String {
        value.replacingOccurrences(of: "(?<=://)[^/@\\s]+:[^/@\\s]+@", with: "[credentials]@", options: .regularExpression)
    }

    @discardableResult
    func execute(_ arguments: [String], in url: URL? = nil, operationID: UUID? = nil) async throws -> String {
        let location = url ?? repository
        do {
            let outputHandler: (@Sendable (String) -> Void)? = operationID.map { id in
                { @Sendable [weak self] chunk in
                    Task { @MainActor in self?.appendOperationOutput(chunk, to: id) }
                }
            }
            let result = try await GitProcess.run(arguments, in: location,
                                                  environment: arguments.starts(with: ["branch", "-d"]) ? ["LC_ALL": "C"] : nil,
                                                  lowPriority: arguments.first == "commit",
                                                  onOutput: outputHandler)
            let output = [result.stdout, result.stderr].filter { !$0.isEmpty }.joined()
            logs.append(LogEntry(command: redacted(display(arguments)), output: redacted(String(output.prefix(100_000))), code: result.code, duration: result.duration))
            if logs.count > 200 { logs.removeFirst(logs.count - 200) }
            guard result.code == 0 else {
                throw GitFailure.failed(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "Git exited with status \(result.code)." : result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return result.stdout
        } catch {
            if case GitFailure.unavailable = error {
                logs.append(LogEntry(command: display(arguments), output: error.localizedDescription, code: -1, duration: 0))
            }
            throw error
        }
    }

    func refresh() async {
        guard let repo = repository else { return }
        let current = generation
        busy = true
        defer { busy = false }
        do {
            let root = try await execute(["rev-parse", "--show-toplevel"], in: repo).trimmingCharacters(in: .whitespacesAndNewlines)
            guard current == generation else { return }
            guard URL(fileURLWithPath: root).standardizedFileURL == repo.standardizedFileURL else {
                throw GitFailure.failed("Select the repository root: \(root)")
            }
            let status = try await execute(["status", "--porcelain=v1", "-z", "--untracked-files=all"], in: repo)
            let branchText = try await execute(["branch", "--show-current"], in: repo)
            let branchList = try await execute(["branch", "--format=%(refname:short)%09%(objectname)"], in: repo)
            // Git may shorten origin/HEAD to "origin", turning the folder into a leaf.
            // Keep the remote prefix and omit symbolic aliases.
            let remoteList = try await execute([
                "for-each-ref", "--format=%(if)%(symref)%(then)%(else)%(refname:strip=2)%09%(objectname)%(end)",
                "refs/remotes/"
            ], in: repo)
            let worktreeList = try await execute(["worktree", "list", "--porcelain"], in: repo)
            let trackingList = try await execute(["for-each-ref", "--format=%(refname:short)%09%(upstream:short)%09%(upstream:track)", "refs/heads"], in: repo)
            let rebaseMerge = try await execute(["rev-parse", "--git-path", "rebase-merge"], in: repo)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rebaseApply = try await execute(["rev-parse", "--git-path", "rebase-apply"], in: repo)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let mergeHead = try await execute(["rev-parse", "--git-path", "MERGE_HEAD"], in: repo)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let mergeMessage = try await execute(["rev-parse", "--git-path", "MERGE_MSG"], in: repo)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard current == generation else { return }
            branch = branchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if branch.isEmpty { branch = "Detached HEAD" }
            changes = Self.parseStatus(status)
            mergeHeadPath = gitPath(mergeHead, in: repo)
            mergeMessagePath = gitPath(mergeMessage, in: repo)
            updateMergeState()
            var tips: [String: String] = [:]
            func names(_ list: String, prefix: String) -> [String] {
                list.split(separator: "\n").compactMap { row in
                    let fields = row.split(separator: "\t")
                    guard fields.count == 2 else { return nil }
                    let name = String(fields[0])
                    tips[prefix + name] = String(fields[1])
                    return name
                }
            }
            branches = names(branchList, prefix: "branch:")
            remoteBranches = names(remoteList, prefix: "remote:")
            branchTips = tips
            sidebarSelection = sidebarSelection.filter {
                $0 == "Changes" || $0 == "History" || tips[$0] != nil
            }
            worktrees = Self.parseWorktrees(worktreeList)
            branchTracking = Self.parseTracking(trackingList)
            rebaseInProgress = [rebaseMerge, rebaseApply].contains {
                FileManager.default.fileExists(atPath: URL(fileURLWithPath: $0, relativeTo: repo).standardizedFileURL.path)
            }
            try await loadHistory(for: selectedSection)
            await loadIdentity()
            errorMessage = nil
        } catch {
            if current == generation { errorMessage = error.localizedDescription }
        }
    }

    func refreshChanges() async throws {
        guard let repo = repository else { return }
        let current = generation
        let status = try await execute(["status", "--porcelain=v1", "-z", "--untracked-files=all"], in: repo)
        if current == generation {
            changes = Self.parseStatus(status)
            updateMergeState()
        }
    }

    private func gitPath(_ path: String, in repo: URL) -> URL {
        (path.hasPrefix("/") ? URL(fileURLWithPath: path) : repo.appendingPathComponent(path)).standardizedFileURL
    }

    private func updateMergeState() {
        guard let mergeHeadPath,
              let head = try? String(contentsOf: mergeHeadPath, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines), !head.isEmpty else {
            if let populatedMergeSubject, commitMessage == populatedMergeSubject,
               commitDescription == populatedMergeDescription {
                commitMessage = ""
                commitDescription = ""
            }
            populatedMergeHead = nil
            populatedMergeSubject = nil
            populatedMergeDescription = nil
            mergeInProgress = false
            unresolvedConflictCount = 0
            mergeSummary = ""
            return
        }
        mergeInProgress = true
        let message = mergeMessagePath.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        let lines = message?.split(separator: "\n", omittingEmptySubsequences: false) ?? []
        let summarySubject = lines.first.map(String.init) ?? "Merge in progress"
        mergeSummary = summarySubject.contains(" into ") ? summarySubject : "\(summarySubject) into '\(branch)'"
        let conflicts: Set<String> = ["DD", "AU", "UD", "UA", "DU", "AA", "UU"]
        unresolvedConflictCount = changes.filter { conflicts.contains(String([$0.index, $0.worktree])) }.count
        guard unresolvedConflictCount == 0, populatedMergeHead != head,
              commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              commitDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              message != nil else { return }
        guard let first = lines.first, !first.isEmpty else { return }
        let subject = String(first)
        let description = lines.dropFirst().joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        commitMessage = subject
        commitDescription = description
        populatedMergeHead = head
        populatedMergeSubject = subject
        populatedMergeDescription = description
    }

    static func parseTracking(_ text: String) -> [String: BranchTracking] {
        var result: [String: BranchTracking] = [:]
        for line in text.split(separator: "\n") {
            let fields = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard fields.count == 3, !fields[1].isEmpty else { continue }
            let status = String(fields[2])
            func count(after label: String) -> Int {
                guard let range = status.range(of: label) else { return 0 }
                return Int(status[range.upperBound...].prefix(while: \.isNumber)) ?? 0
            }
            result[String(fields[0])] = BranchTracking(
                upstream: String(fields[1]), ahead: count(after: "ahead "),
                behind: count(after: "behind "), isGone: status.contains("[gone]")
            )
        }
        return result
    }

    static func parseWorktrees(_ text: String) -> [GitWorktree] {
        text.components(separatedBy: "\n\n").compactMap { block in
            let lines = block.split(separator: "\n")
            guard let pathLine = lines.first(where: { $0.hasPrefix("worktree ") }) else { return nil }
            let path = String(pathLine.dropFirst("worktree ".count))
            let branch = lines.first(where: { $0.hasPrefix("branch refs/heads/") })
                .map { String($0.dropFirst("branch refs/heads/".count)) }
            return GitWorktree(path: path, branch: branch)
        }
    }

    nonisolated static func parseStatus(_ status: String) -> [Change] {
        let records = status.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
        var parsed: [Change] = []
        var position = 0
        while position < records.count {
            let raw = records[position]
            guard raw.count >= 3 else { position += 1; continue }
            let index = raw[raw.startIndex]
            let worktree = raw[raw.index(after: raw.startIndex)]
            let path = String(raw.dropFirst(3))
            parsed.append(Change(id: path, index: index, worktree: worktree, path: path))
            position += (index == "R" || index == "C" || worktree == "R" || worktree == "C") ? 2 : 1
        }
        return parsed
    }

    func pollStatus() async {
        guard let repo = repository, !busy, !statusPollInFlight else { return }
        statusPollInFlight = true
        defer { statusPollInFlight = false }
        let current = generation
        let arguments = ["status", "--porcelain=v1", "-z", "--untracked-files=all"]
        guard let result = try? await GitProcess.run(arguments, in: repo), result.code == 0,
              current == generation else { return }
        let updated = Self.parseStatus(result.stdout)
        if updated != changes {
            changes = updated
            logs.append(LogEntry(command: display(arguments), output: result.stdout.replacingOccurrences(of: "\0", with: "\n"), code: 0, duration: result.duration))
            if logs.count > 200 { logs.removeFirst(logs.count - 200) }
        }
        updateMergeState()
        if let head = try? await GitProcess.run(["branch", "--show-current"], in: repo),
           head.code == 0, current == generation {
            let currentBranch = head.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedBranch = currentBranch.isEmpty ? "Detached HEAD" : currentBranch
            if resolvedBranch != branch { branch = resolvedBranch }
        }
        if Date().timeIntervalSince(lastTrackingPoll) >= 6 {
            lastTrackingPoll = Date()
            let worktreeArguments = ["worktree", "list", "--porcelain"]
            if let listed = try? await GitProcess.run(worktreeArguments, in: repo),
               listed.code == 0, current == generation {
                let latest = Self.parseWorktrees(listed.stdout)
                if latest != worktrees { worktrees = latest }
            }
            let trackingArguments = ["for-each-ref", "--format=%(refname:short)%09%(upstream:short)%09%(upstream:track)", "refs/heads"]
            if let tracking = try? await GitProcess.run(trackingArguments, in: repo),
               tracking.code == 0, current == generation {
                let latest = Self.parseTracking(tracking.stdout)
                if latest != branchTracking {
                    branchTracking = latest
                    logs.append(LogEntry(command: display(trackingArguments), output: tracking.stdout,
                                         code: 0, duration: tracking.duration))
                    if logs.count > 200 { logs.removeFirst(logs.count - 200) }
                }
            }
        }
        guard let path = previewPath,
              let change = updated.first(where: { $0.path == path && (previewStaged ? $0.staged : $0.unstaged) }) else { return }
        let latest: String
        if change.index == "?" {
            guard let data = try? Data(contentsOf: repo.appendingPathComponent(path)) else { return }
            latest = String(decoding: data.prefix(100_000), as: UTF8.self)
        } else {
            let diffArgs = ["diff", "--no-ext-diff"] + (previewStaged ? ["--cached"] : []) + ["--", path]
            guard let diff = try? await GitProcess.run(diffArgs, in: repo), diff.code == 0 else { return }
            latest = diff.stdout
        }
        if current == generation && latest != workingPatch { workingPatch = latest }
    }

    private func configValue(_ key: String) async -> (value: String, scope: String) {
        guard let raw = try? await execute(["config", "--show-scope", "--get", key]) else { return ("", "") }
        let fields = raw.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\t", maxSplits: 1)
        guard fields.count == 2 else { return (raw.trimmingCharacters(in: .whitespacesAndNewlines), "") }
        return (String(fields[1]), String(fields[0]))
    }

    func loadIdentity() async {
        guard repository != nil else { return }
        let current = generation
        let name = await configValue("user.name")
        let email = await configValue("user.email")
        let helper = await configValue("credential.helper")
        let remote = (try? await execute(["remote", "get-url", "origin"]))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard current == generation else { return }
        identityName = name.value
        identityEmail = email.value
        identityNameScope = name.scope
        identityEmailScope = email.scope
        editName = name.value
        editEmail = email.value
        // Never display credentials embedded in a remote URL.
        remoteURL = remote.replacingOccurrences(of: "(?<=://)[^/@]+:[^/@]+@", with: "[credentials]@", options: .regularExpression)
        if remote.isEmpty { authSummary = "No origin remote configured" }
        else if remote.hasPrefix("git@") || remote.hasPrefix("ssh://") { authSummary = "SSH key selected by your SSH configuration" }
        else if remote.hasPrefix("https://") || remote.hasPrefix("http://") {
            authSummary = helper.value.isEmpty ? "HTTPS credentials supplied by Git" : "HTTPS via Git credential helper: \(helper.value)"
        } else { authSummary = "Authentication handled by Git" }
    }

    func saveLocalIdentity() {
        guard repository != nil else { return }
        let name = editName.trimmingCharacters(in: .whitespacesAndNewlines)
        let email = editEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty && !email.isEmpty else {
            errorMessage = "Enter both a commit name and email."
            return
        }
        Task {
            do {
                try await execute(["config", "--local", "user.name", name])
                try await execute(["config", "--local", "user.email", email])
                await loadIdentity()
            } catch { errorMessage = error.localizedDescription }
        }
    }

    func loadHistory(for section: String) async throws {
        guard let repo = repository else { return }
        historyRequest += 1
        let request = historyRequest
        let current = generation
        let ref: String?
        if section.hasPrefix("branch:") { ref = String(section.dropFirst("branch:".count)) }
        else if section.hasPrefix("remote:") { ref = String(section.dropFirst("remote:".count)) }
        else { ref = nil }
        let count = try await execute(["rev-list", "--count", "--all"], in: repo)
        let hasCommits = count.trimmingCharacters(in: .whitespacesAndNewlines) != "0"
        let format = ["log", "--topo-order", "-n", "300", "--date=short", "--pretty=format:%H%x09%P%x09%D%x09%s%x09%an%x09%ad"]
        var history = hasCommits ? try await execute(format + ["--all"], in: repo) : ""
        if let ref, hasCommits {
            let tip = try await execute(["rev-parse", "--verify", "\(ref)^{commit}"], in: repo)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !history.split(separator: "\n").contains(where: { $0.hasPrefix(tip + "\t") }) {
                history = try await execute(format + [ref], in: repo)
            }
        }
        guard current == generation && request == historyRequest else { return }
        var graph = CommitGraphLayout()
        commits = history.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: "\t", maxSplits: 5, omittingEmptySubsequences: false)
            guard fields.count == 6 else { return nil }
            let hash = String(fields[0])
            let parents = fields[1].split(separator: " ").map(String.init)
            return Commit(id: hash, subject: String(fields[3]), author: String(fields[4]),
                          date: String(fields[5]), parents: parents, refs: String(fields[2]),
                          graph: graph.row(for: hash, parents: parents))
        }
    }

    func tipCommitID(for section: String) async throws -> String? {
        guard let repo = repository else { return nil }
        let ref: String
        if section.hasPrefix("branch:") { ref = String(section.dropFirst("branch:".count)) }
        else if section.hasPrefix("remote:") { ref = String(section.dropFirst("remote:".count)) }
        else { return nil }
        return try await execute(["rev-parse", "--verify", "\(ref)^{commit}"], in: repo)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func checkedOutWorktree(for branchName: String) async throws -> URL? {
        guard let repo = repository else { return nil }
        let output = try await execute(["worktree", "list", "--porcelain"], in: repo)
        var path: String?
        for line in output.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.isEmpty {
                path = nil
            } else if line.hasPrefix("worktree ") {
                path = String(line.dropFirst("worktree ".count))
            } else if line == "branch refs/heads/\(branchName)", let path {
                let url = URL(fileURLWithPath: path).standardizedFileURL
                return FileManager.default.fileExists(atPath: url.path) ? url : nil
            }
        }
        return nil
    }

    func perform(_ arguments: [String], clearMessage: Bool = false, changesOnly: Bool = false,
                 onSuccess: (() -> Void)? = nil, onFailure: ((String) -> Void)? = nil) {
        guard repository != nil, !busy else { return }
        Task {
            busy = true
            let operationID = startOperation(arguments)
            do {
                try await execute(arguments, operationID: operationID)
                finishOperation(operationID, code: 0)
                if clearMessage {
                    commitMessage = ""
                    commitDescription = ""
                    resetCommitMessageHistory()
                }
                if changesOnly { try await refreshChanges() }
                else { await refresh() }
                onSuccess?()
            } catch {
                finishOperation(operationID, code: 1, error: error.localizedDescription)
                busy = false
                if let onFailure { onFailure(error.localizedDescription) }
                else { errorMessage = error.localizedDescription }
                return
            }
            busy = false
        }
    }

    func switchWithLocalChanges(_ arguments: [String], to target: String,
                                handling: BranchChangeHandling, onSuccess: (() -> Void)? = nil) {
        guard repository != nil, !busy else { return }
        if handling == .keep {
            perform(arguments, onSuccess: onSuccess)
            return
        }
        Task {
            busy = true
            let operationID = startOperation(arguments)
            var stashHash: String?
            var switched = false
            do {
                if handling == .stashAndReapply {
                    let status = try await execute(["status", "--porcelain=v1", "-z", "--untracked-files=all"])
                    if !status.isEmpty {
                        let previous = (try? await execute(["rev-parse", "-q", "--verify", "refs/stash"]))?
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        try await execute(["stash", "push", "--include-untracked", "-m", "Gitang: before switching to \(target)"], operationID: operationID)
                        let created = try await execute(["rev-parse", "refs/stash"])
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        guard created != previous else { throw GitFailure.failed("Git did not create a new stash. The branch was not switched.") }
                        stashHash = created
                    }
                } else if handling == .discard {
                    try await execute(["reset", "--hard", "HEAD"], operationID: operationID)
                    try await execute(["clean", "-fd"], operationID: operationID)
                }

                try await execute(arguments, operationID: operationID)
                switched = true
                if let stashHash {
                    try await execute(["stash", "apply", "--index", stashHash], operationID: operationID)
                    try await dropStashIfCurrent(stashHash, operationID: operationID)
                }
                finishOperation(operationID, code: 0)
                await refresh()
                onSuccess?()
            } catch {
                var message = error.localizedDescription
                if let stashHash, !switched {
                    do {
                        try await execute(["stash", "apply", "--index", stashHash], operationID: operationID)
                        try await dropStashIfCurrent(stashHash, operationID: operationID)
                    } catch {
                        message += "\nYour changes remain in stash \(stashHash.prefix(8)); reapply them manually after resolving the error."
                    }
                } else if let stashHash {
                    message = "Switched to '\(target)', but could not reapply all local changes. Resolve the Git error; the changes remain in stash \(stashHash.prefix(8)).\n" + message
                }
                finishOperation(operationID, code: 1, error: message)
                await refresh()
                if switched { onSuccess?() }
                errorMessage = message
            }
            busy = false
        }
    }

    private func dropStashIfCurrent(_ hash: String, operationID: UUID) async throws {
        let current = try await execute(["rev-parse", "stash@{0}"])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard current == hash else {
            throw GitFailure.failed("The new stash is no longer at the top of the stash list. It was kept for safety.")
        }
        try await execute(["stash", "drop", "stash@{0}"], operationID: operationID)
    }

    private func startOperation(_ arguments: [String]) -> UUID {
        let action = arguments.first ?? "Git"
        let title: String
        switch action {
        case "commit": title = "Commit"
        case "fetch": title = "Fetch"
        case "pull": title = "Pull"
        case "push": title = "Push"
        case "add": title = "Stage"
        case "restore": title = "Unstage"
        case "switch": title = "Checkout"
        case "merge": title = "Merge"
        case "rebase": title = "Rebase"
        case "worktree": title = "Worktree"
        default: title = action.capitalized
        }
        let operation = GitOperation(title: title, command: redacted(display(arguments)), started: Date())
        operations.append(operation)
        if operations.count > 50 { operations.removeFirst(operations.count - 50) }
        return operation.id
    }

    private func appendOperationOutput(_ chunk: String, to id: UUID) {
        guard let index = operations.firstIndex(where: { $0.id == id }) else { return }
        var operation = operations[index]
        operation.output = String((operation.output + redacted(chunk)).suffix(100_000))
        operations[index] = operation
    }

    private func finishOperation(_ id: UUID, code: Int32, error: String = "") {
        guard let index = operations.firstIndex(where: { $0.id == id }) else { return }
        var operation = operations[index]
        operation.finished = Date()
        operation.exitCode = code
        if !error.isEmpty && !operation.output.contains(error) {
            operation.output += "\n" + error
        }
        operations[index] = operation
    }

    func stage(_ change: Change) { perform(["add", "--", change.path], changesOnly: true) }
    func unstage(_ change: Change) { perform(["restore", "--staged", "--", change.path], changesOnly: true) }
    func stage(paths: [String], onSuccess: (() -> Void)? = nil) { perform(["add", "--"] + paths, changesOnly: true, onSuccess: onSuccess) }
    func unstage(paths: [String], onSuccess: (() -> Void)? = nil) { perform(["restore", "--staged", "--"] + paths, changesOnly: true, onSuccess: onSuccess) }
    func stageAll(onSuccess: (() -> Void)? = nil) { perform(["add", "-A"], changesOnly: true, onSuccess: onSuccess) }
    func unstageAll(onSuccess: (() -> Void)? = nil) { perform(["restore", "--staged", "."], changesOnly: true, onSuccess: onSuccess) }

    func discardWorking(paths: [String], onSuccess: (() -> Void)? = nil) {
        guard repository != nil, !busy, !paths.isEmpty else { return }
        let tracked = paths.filter { path in changes.first(where: { $0.path == path })?.index != "?" }
        let untracked = paths.filter { path in changes.first(where: { $0.path == path })?.index == "?" }
        Task {
            busy = true
            let operationID = startOperation(tracked.isEmpty
                ? ["clean", "-f", "--"] + untracked : ["restore", "--worktree", "--"] + tracked)
            do {
                if !tracked.isEmpty { try await execute(["restore", "--worktree", "--"] + tracked, operationID: operationID) }
                if !untracked.isEmpty { try await execute(["clean", "-f", "--"] + untracked, operationID: operationID) }
                try await refreshChanges()
                finishOperation(operationID, code: 0)
                onSuccess?()
            } catch {
                finishOperation(operationID, code: 1, error: error.localizedDescription)
                errorMessage = error.localizedDescription
            }
            busy = false
        }
    }

    func inspectWorking(_ change: Change?, staged: Bool) {
        workingPatch = ""
        previewPath = change?.path
        previewStaged = staged
        guard let change, let repo = repository else { return }
        let current = generation
        Task {
            do {
                if change.index == "?" {
                    let url = repo.appendingPathComponent(change.path)
                    let data = try Data(contentsOf: url)
                    if current == generation && previewPath == change.path && previewStaged == staged {
                        workingPatch = String(decoding: data.prefix(100_000), as: UTF8.self)
                    }
                } else {
                    let args = ["diff", "--no-ext-diff"] + (staged ? ["--cached"] : []) + ["--", change.path]
                    let patch = try await execute(args, in: repo)
                    if current == generation && previewPath == change.path && previewStaged == staged {
                        workingPatch = patch
                    }
                }
            } catch { errorMessage = error.localizedDescription }
        }
    }

    func inspect(_ commit: Commit?) {
        selectedCommitMessage = ""
        selectedCommitFiles = []
        selectedFilePatch = ""
        guard let commit, let repo = repository else { return }
        let current = generation
        Task {
            do {
                let message = try await execute(["show", "-s", "--format=%B", commit.id], in: repo)
                let fileArguments = commit.parents.first.map { ["diff", "--name-status", "-z", $0, commit.id] }
                    ?? ["diff-tree", "--root", "--no-commit-id", "--name-status", "-r", "-z", commit.id]
                let files = try await execute(fileArguments, in: repo)
                guard current == generation else { return }
                selectedCommitMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
                let fields = files.split(separator: "\0").map(String.init)
                var parsed: [CommitFile] = []
                var i = 0
                while i + 1 < fields.count {
                    let status = fields[i]
                    let path = fields[i + 1]
                    parsed.append(CommitFile(id: path, status: status, path: path))
                    i += status.hasPrefix("R") || status.hasPrefix("C") ? 3 : 2
                }
                selectedCommitFiles = parsed
            } catch { errorMessage = error.localizedDescription }
        }
    }

    func inspectFile(_ file: CommitFile?, in commit: Commit?) {
        selectedFilePatch = ""
        guard let file, let commit, let repo = repository else { return }
        let current = generation
        Task {
            do {
                let arguments = commit.parents.first.map { ["diff", "--no-ext-diff", $0, commit.id, "--", file.path] }
                    ?? ["show", "--format=", "--no-ext-diff", commit.id, "--", file.path]
                let patch = try await execute(arguments, in: repo)
                if current == generation { selectedFilePatch = patch }
            } catch { errorMessage = error.localizedDescription }
        }
    }
    func commit() {
        let message = commitMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        let description = commitDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        perform(["commit", "-m", message] + (description.isEmpty ? [] : ["-m", description]), clearMessage: true)
    }

    func recallOlderCommitMessage() {
        if let cursor = commitMessageCursor {
            showCommitMessage(at: min(cursor + 1, commitMessageHistory.count - 1))
            return
        }
        guard repository != nil, !commitMessageHistoryLoading else { return }
        let current = generation
        let draft = (subject: commitMessage, description: commitDescription)
        commitMessageHistoryLoading = true
        Task {
            defer { commitMessageHistoryLoading = false }
            guard let output = try? await execute(["log", "-n", "20", "--format=%B%x00", "HEAD"]),
                  current == generation,
                  commitMessage == draft.subject,
                  commitDescription == draft.description else { return }
            commitMessageHistory = output.split(separator: "\0").compactMap { raw in
                let message = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !message.isEmpty else { return nil }
                let parts = message.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
                return (subject: String(parts[0]),
                        description: parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : "")
            }
            guard !commitMessageHistory.isEmpty else { return }
            commitMessageDraft = draft
            showCommitMessage(at: 0)
        }
    }

    func recallNewerCommitMessage() {
        guard let cursor = commitMessageCursor else { return }
        if cursor == 0 {
            commitMessageCursor = nil
            commitMessage = commitMessageDraft?.subject ?? ""
            commitDescription = commitMessageDraft?.description ?? ""
            commitMessageDraft = nil
        } else {
            showCommitMessage(at: cursor - 1)
        }
    }

    private func showCommitMessage(at index: Int) {
        guard commitMessageHistory.indices.contains(index) else { return }
        commitMessageCursor = index
        commitMessage = commitMessageHistory[index].subject
        commitDescription = commitMessageHistory[index].description
    }

    private func resetCommitMessageHistory() {
        commitMessageHistory = []
        commitMessageCursor = nil
        commitMessageDraft = nil
        commitMessageHistoryLoading = false
    }
}
