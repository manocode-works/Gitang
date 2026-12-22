import AppKit
import SwiftUI

struct CommitComparison: Identifiable {
    let id = UUID()
    let title: String
    let patch: String
}

private final class BranchCreateDialogController: NSObject {
    private let checkout: NSButton
    private let radios: [NSButton]
    private let createButton: NSButton
    private let hasChanges: Bool

    init(checkout: NSButton, radios: [NSButton], createButton: NSButton, hasChanges: Bool) {
        self.checkout = checkout
        self.radios = radios
        self.createButton = createButton
        self.hasChanges = hasChanges
        super.init()
        checkout.target = self
        checkout.action = #selector(checkoutChanged(_:))
        for radio in radios {
            radio.target = self
            radio.action = #selector(radioChanged(_:))
        }
    }

    @objc private func checkoutChanged(_ sender: NSButton) {
        createButton.title = sender.state == .on ? "Create and Checkout" : "Create Branch"
        for (index, radio) in radios.enumerated() {
            radio.isEnabled = sender.state == .on && (index == 0 || hasChanges)
        }
    }

    @objc private func radioChanged(_ sender: NSButton) {
        for radio in radios { radio.state = radio === sender ? .on : .off }
    }
}

extension ContentView {
    @ViewBuilder
    func branchContextMenu(_ name: String, remote: Bool) -> some View {
        Button(remote ? "Check Out Tracking Branch…" : "Check Out \(name)") {
            checkoutBranch(name, remote: remote)
        }
        .disabled(model.busy || (!remote && name == model.branch))
        Button("Checkout as Worktree…") { checkoutAsWorktree(name, remote: remote) }
            .disabled(model.busy || (remote && (name == "origin" || name.hasSuffix("/HEAD"))))

        Divider()
        if remote {
            if let localName = matchingLocalBranch(for: name) {
                Button("Fast-Forward Local '\(localName)' to '\(name)'…") {
                    if confirm("Fast-Forward Branch?", message: "Check out '\(localName)' and fast-forward it to the fetched '\(name)'? This requires a clean working tree.") {
                        model.fastForwardBranch(localName, to: name)
                    }
                }
                .disabled(model.busy || model.rebaseInProgress)
                if model.branchTracking[localName]?.upstream == name {
                    Button("Pull Local '\(localName)'…") {
                        if confirm("Pull Branch?", message: "Check out '\(localName)' and pull from '\(name)' using fast-forward only? This requires a clean working tree.") {
                            model.pullBranch(localName)
                        }
                    }
                    .disabled(model.busy || model.rebaseInProgress)
                }
                Button("Push Local '\(localName)'…") {
                    pushBranch(localName, preferredRemoteRef: name)
                }
                .disabled(model.busy)
                Button("Push Local and Open Pull Request…") {
                    pushBranch(localName, preferredRemoteRef: name, openPullRequest: true)
                }
                .disabled(model.busy)
            }
            Button("Merge into…") { mergeBranch(name, remote: true) }
                .disabled(model.busy || model.branches.isEmpty || name.hasSuffix("/HEAD"))
            Button("Rebase Current Branch on '\(name)'…") { rebaseCurrent(on: name, remote: true) }
                .disabled(model.busy || model.rebaseInProgress || model.branch == "Detached HEAD" || name.hasSuffix("/HEAD"))
            Button("Interactively Rebase Current Branch on '\(name)'…") { interactiveRebase(on: name, remote: true) }
                .disabled(model.busy || model.rebaseInProgress || model.branch == "Detached HEAD" || name.hasSuffix("/HEAD"))
            Divider()
        } else {
            if let tracking = model.branchTracking[name] {
                Button("Fast-Forward to '\(tracking.upstream)'…") {
                    if confirm("Fast-Forward Branch?", message: "Check out '\(name)' and fast-forward it to '\(tracking.upstream)'? This requires a clean working tree.") {
                        model.fastForwardBranch(name)
                    }
                }
                .disabled(model.busy || tracking.behind == 0 || tracking.ahead > 0)
                Button("Pull '\(tracking.upstream)'…") {
                    if confirm("Pull Branch?", message: "Check out '\(name)' and pull from '\(tracking.upstream)' using fast-forward only? This requires a clean working tree.") {
                        model.pullBranch(name)
                    }
                }
                .disabled(model.busy || tracking.isGone)
            }
            Button("Merge into…") { mergeBranch(name, remote: false) }
                .disabled(model.busy || model.branches.count < 2)
            Button("Rebase Current Branch on '\(name)'…") { rebaseCurrent(on: name, remote: false) }
                .disabled(model.busy || model.rebaseInProgress || model.branch == name || model.branch == "Detached HEAD")
            Button("Interactively Rebase Current Branch on '\(name)'…") { interactiveRebase(on: name, remote: false) }
                .disabled(model.busy || model.rebaseInProgress || model.branch == name || model.branch == "Detached HEAD")
            Button(model.branchTracking[name] == nil ? "Push Branch…" : "Push to '\(pushRemoteName(for: name))'…") {
                pushBranch(name)
            }
                .disabled(model.busy)
            Button("Push and Open Pull Request…") {
                pushBranch(name, openPullRequest: true)
            }
                .disabled(model.busy)
            Divider()
        }
        if model.rebaseInProgress {
            Button("Continue Rebase") {
                model.perform(["-c", "core.editor=true", "rebase", "--continue"])
            }
            .disabled(model.busy)
            Button("Abort Rebase") { model.perform(["rebase", "--abort"]) }
                .disabled(model.busy)
            Divider()
        }
        Button("New Branch from Here…") { createBranch(at: name) }
        Button("New Tag Here…") { createTag(at: name) }
        Divider()
        if !remote {
            Menu("Tracking") {
                ForEach(model.remoteBranches.filter { !$0.hasSuffix("/HEAD") }, id: \.self) { remoteName in
                    Button(remoteName) {
                        model.perform(["branch", "--set-upstream-to=\(remoteName)", name])
                    }
                    .disabled(model.busy || model.branchTracking[name]?.upstream == remoteName)
                }
                if model.branchTracking[name] != nil {
                    Divider()
                    Button("Stop Tracking") {
                        model.perform(["branch", "--unset-upstream", name])
                    }
                    .disabled(model.busy)
                }
            }
            .disabled(model.remoteBranches.isEmpty && model.branchTracking[name] == nil)
            Button("Rename…") { renameBranch(name) }
                .disabled(model.busy)
            Button("Delete…") { deleteBranch(name) }
                .disabled(model.busy || name == model.branch)
            Divider()
        }
        Button("Copy Branch Name") { copy(name) }
        Button("Copy Commit SHA") { copySHA(of: name) }
    }

    @ViewBuilder
    func commitContextMenu(_ commit: Commit) -> some View {
        ForEach(commitRefNames(commit), id: \.self) { name in
            Menu(name) {
                if model.branches.contains(name) || model.remoteBranches.contains(name) {
                    branchContextMenu(name, remote: model.remoteBranches.contains(name))
                } else {
                    Button("Copy Name") { copy(name) }
                    Button("Copy Commit SHA") { copy(commit.id) }
                }
            }
        }
        if !commit.refs.isEmpty { Divider() }
        Button("New Branch…") { createBranch(at: commit.id) }
        Button("New Tag…") { createTag(at: commit.id) }
        Divider()
        Button("Check Out Commit…") {
            if confirm("Check Out Commit?", message: "This checks out \(String(commit.id.prefix(7))) in detached HEAD mode.") {
                model.perform(["switch", "--detach", commit.id])
            }
        }
        Button("Cherry-pick Commit…") {
            if confirm("Cherry-pick Commit?", message: "Apply \(String(commit.id.prefix(7))) to the current branch?") {
                model.perform(["cherry-pick", commit.id])
            }
        }
        .disabled(commit.parents.count > 1 || model.busy)
        Button("Revert Commit…") {
            if confirm("Revert Commit?", message: "Create a new commit that reverses \(String(commit.id.prefix(7)))?") {
                model.perform(["revert", "--no-edit", commit.id])
            }
        }
        .disabled(commit.parents.count > 1 || model.busy)
        Button("Save as Patch…") { savePatch(for: commit) }
            .disabled(commit.parents.count > 1 || model.busy)
        Divider()
        Button("Compare to Local Changes") { compareToLocalChanges(commit) }
        Divider()
        Button("Copy Commit SHA") { copy(commit.id) }
    }

    private func commitRefNames(_ commit: Commit) -> [String] {
        commit.refs.components(separatedBy: ", ").compactMap { raw in
            let name = raw.replacingOccurrences(of: "HEAD -> ", with: "")
            return name.isEmpty || name == "HEAD" ? nil : name
        }
    }

    private func createBranch(at ref: String) {
        guard let request = promptCreateBranch(at: ref) else { return }
        Task {
            do {
                try await model.execute(["check-ref-format", "--branch", request.name])
                let selected = { model.selectedSection = "branch:\(request.name)" }
                if request.checkout {
                    switchBranch(["switch", "-c", request.name, ref], to: request.name,
                                 handling: request.handling, onSuccess: selected)
                } else {
                    model.perform(["branch", request.name, ref], onSuccess: selected)
                }
            } catch { model.errorMessage = error.localizedDescription }
        }
    }

    func checkoutBranch(_ name: String, remote: Bool) {
        guard !model.busy else { return }
        let localName = remote
            ? remoteBranchName(name)
            : name
        guard !localName.isEmpty, !(remote && name.hasSuffix("/HEAD")) else { return }
        if localName == model.branch {
            model.selectedSection = "branch:\(localName)"
            return
        }
        let arguments: [String]
        if remote && !model.branches.contains(localName) {
            arguments = ["switch", "--track", name]
        } else {
            arguments = ["switch", localName]
        }
        let repository = model.repository
        Task {
            do {
                if let worktree = try await model.checkedOutWorktree(for: localName) {
                    guard model.repository == repository else { return }
                    tabs.open(worktree)
                    return
                }
                guard model.repository == repository else { return }
                switchBranch(arguments, to: localName, handling: .keep) {
                    model.selectedSection = "branch:\(localName)"
                }
            } catch { model.errorMessage = error.localizedDescription }
        }
    }

    private func switchBranch(_ arguments: [String], to target: String,
                              handling: BranchChangeHandling, onSuccess: @escaping () -> Void) {
        if handling == .discard && !confirmDiscardBeforeSwitch() { return }
        if handling == .keep {
            model.perform(arguments, onSuccess: onSuccess, onFailure: { message in
                guard message.contains("would be overwritten by checkout") else {
                    model.errorMessage = message
                    return
                }
                guard let recovery = promptCheckoutRecovery() else { return }
                switchBranch(arguments, to: target, handling: recovery, onSuccess: onSuccess)
            })
        } else {
            model.switchWithLocalChanges(arguments, to: target, handling: handling, onSuccess: onSuccess)
        }
    }

    private func confirmDiscardBeforeSwitch() -> Bool {
        confirm("Discard Local Changes?", message: "This permanently removes tracked changes and untracked files in this repository before switching branches. This cannot be undone.")
    }

    private func promptCheckoutRecovery() -> BranchChangeHandling? {
        let alert = NSAlert()
        alert.messageText = "Local Changes Prevent Checkout"
        alert.informativeText = "Git cannot switch branches without overwriting local files. Choose what Gitang should do with these changes."
        alert.addButton(withTitle: "Stash and Reapply")
        alert.addButton(withTitle: "Discard Changes")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .stashAndReapply
        case .alertSecondButtonReturn: return .discard
        default: return nil
        }
    }

    private func promptCreateBranch(at ref: String) -> (name: String, checkout: Bool, handling: BranchChangeHandling)? {
        let alert = NSAlert()
        alert.messageText = "Create Branch"
        alert.informativeText = "Create new branch at: \(ref)"
        let createButton = alert.addButton(withTitle: "Create and Checkout")
        alert.addButton(withTitle: "Cancel")

        let nameField = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        nameField.placeholderString = "Branch name"

        let checkout = NSButton(checkboxWithTitle: "Check out after create", target: nil, action: nil)
        checkout.state = .on
        let keep = NSButton(radioButtonWithTitle: "Don't change", target: nil, action: nil)
        let stash = NSButton(radioButtonWithTitle: "Stash and reapply", target: nil, action: nil)
        let discard = NSButton(radioButtonWithTitle: "Discard", target: nil, action: nil)
        let hasChanges = !model.changes.isEmpty
        (hasChanges ? stash : keep).state = .on
        stash.isEnabled = hasChanges
        discard.isEnabled = hasChanges
        let choices = NSStackView(views: [keep, stash, discard])
        choices.orientation = .vertical
        choices.alignment = .leading
        choices.spacing = 3
        let form = NSGridView(views: [
            [NSTextField(labelWithString: "Branch name:"), nameField],
            [NSView(), checkout],
            [NSTextField(labelWithString: "Local changes:"), choices]
        ])
        form.columnSpacing = 10
        form.rowSpacing = 8
        form.column(at: 0).width = 125
        form.column(at: 1).width = 340
        form.frame = NSRect(x: 0, y: 0, width: 480, height: 150)
        let controller = BranchCreateDialogController(checkout: checkout, radios: [keep, stash, discard],
                                                      createButton: createButton, hasChanges: hasChanges)
        alert.accessoryView = form
        alert.window.initialFirstResponder = nameField
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { model.errorMessage = "Enter a branch name."; return nil }
        let handling: BranchChangeHandling = discard.state == .on ? .discard : stash.state == .on ? .stashAndReapply : .keep
        _ = controller
        return (name, checkout.state == .on, handling)
    }

    private func remoteBranchName(_ name: String) -> String {
        name.split(separator: "/", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
    }

    private func matchingLocalBranch(for remoteName: String) -> String? {
        let localName = remoteBranchName(remoteName)
        return model.branches.contains(localName) ? localName : nil
    }

    private func checkoutAsWorktree(_ name: String, remote: Bool) {
        let localName = remote ? remoteBranchName(name) : name
        guard !localName.isEmpty else { return }
        let panel = NSSavePanel()
        panel.title = "Create Worktree"
        panel.message = "Choose a folder for the new worktree."
        panel.prompt = "Create Worktree"
        panel.nameFieldStringValue = URL(fileURLWithPath: localName).lastPathComponent + "-worktree"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let arguments: [String]
        if localName == model.branch {
            guard let newBranch = promptName("New Worktree Branch", placeholder: localName + "-worktree") else { return }
            arguments = ["worktree", "add", "-b", newBranch, url.path, name]
        } else if remote && !model.branches.contains(localName) {
            arguments = ["worktree", "add", "-b", localName, url.path, name]
        } else {
            arguments = ["worktree", "add", url.path, localName]
        }
        model.perform(arguments, onSuccess: { tabs.open(url) })
    }

    private func createTag(at ref: String) {
        guard let name = promptName("New Tag", placeholder: "Tag name") else { return }
        model.perform(["tag", name, ref])
    }

    private func mergeBranch(_ source: String, remote: Bool) {
        let targets = model.branches.filter { remote || $0 != source }
        guard let target = promptMerge(source: source, targets: targets) else { return }
        if remote { model.mergeRemoteBranch(source, into: target) }
        else { model.mergeBranch(source, into: target) }
    }

    private func rebaseCurrent(on name: String, remote: Bool) {
        guard confirm("Rebase Current Branch?", message: "Replay commits from '\(model.branch)' on top of '\(name)'? This rewrites local commit history and requires a clean working tree.") else { return }
        model.rebaseCurrentBranch(onto: name, remote: remote)
    }

    private func interactiveRebase(on name: String, remote: Bool) {
        Task {
            do {
                let ref = remote ? "refs/remotes/\(name)" : "refs/heads/\(name)"
                let history = try await model.execute(["log", "--reverse", "--format=%H%x09%s", "\(ref)..HEAD"])
                let lines = history.split(separator: "\n").compactMap { line -> String? in
                    let fields = line.split(separator: "\t", maxSplits: 1)
                    guard fields.count == 2 else { return nil }
                    return "pick \(fields[0]) \(fields[1])"
                }
                guard !lines.isEmpty else {
                    model.errorMessage = "There are no commits to rebase onto '\(name)'."
                    return
                }
                let alert = NSAlert()
                alert.messageText = "Interactive Rebase onto '\(name)'"
                alert.informativeText = "Edit the commit list from oldest to newest. Reorder lines or use pick, drop, squash, or fixup. This rewrites local history; commit or stash changes first."
                alert.addButton(withTitle: "Start Rebase")
                alert.addButton(withTitle: "Cancel")
                let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 650, height: 270))
                scroll.hasVerticalScroller = true
                let editor = NSTextView(frame: scroll.bounds)
                editor.isRichText = false
                editor.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
                editor.string = lines.joined(separator: "\n") + "\n"
                scroll.documentView = editor
                alert.accessoryView = scroll
                alert.window.initialFirstResponder = editor
                guard alert.runModal() == .alertFirstButtonReturn else { return }
                let todo = editor.string
                let commands = todo.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
                guard !commands.isEmpty,
                      commands.allSatisfy({ ["pick", "drop", "squash", "fixup"].contains($0.split(separator: " ").first.map(String.init) ?? "") }) else {
                    model.errorMessage = "Use pick, drop, squash, or fixup for each commit."
                    return
                }
                model.interactiveRebase(onto: name, remote: remote, todo: todo)
            } catch { model.errorMessage = error.localizedDescription }
        }
    }

    private func promptMerge(source: String, targets: [String]) -> String? {
        guard !targets.isEmpty else { return nil }
        let alert = NSAlert()
        alert.messageText = "Merge '\(source)' into another branch"
        alert.informativeText = "Choose the destination branch. Gitang will check it out and merge '\(source)' into it. Commit or stash working changes first."
        alert.addButton(withTitle: "Merge")
        alert.addButton(withTitle: "Cancel")
        let menu = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 330, height: 26))
        menu.addItems(withTitles: targets)
        menu.selectItem(withTitle: targets.contains(model.branch) ? model.branch : targets[0])
        alert.accessoryView = menu
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return menu.selectedItem?.title
    }

    private func renameBranch(_ oldName: String) {
        guard let newName = promptName("Rename Branch", currentName: oldName),
              newName != oldName else { return }
        model.perform(["branch", "-m", oldName, newName], onSuccess: {
            if model.selectedSection == "branch:\(oldName)" {
                model.selectedSection = "branch:\(newName)"
            }
        })
    }

    private func deleteBranch(_ name: String) {
        guard confirm("Delete Branch?", message: "Delete the local branch ‘\(name)’? Git will check for unmerged commits first.") else { return }
        model.deleteLocalBranch(name) {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Force Delete Local Branch?"
            alert.informativeText = "Git reports that ‘\(name)’ is not fully merged. Deleting it may make commits unique to this branch difficult to recover. The remote branch will be unaffected."
            alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
            let force = alert.addButton(withTitle: "Force Delete")
            force.hasDestructiveAction = true
            force.keyEquivalent = ""
            return alert.runModal() == .alertSecondButtonReturn
        }
    }

    private func pushRemoteName(for branch: String) -> String {
        model.branchTracking[branch]?.upstream.split(separator: "/", maxSplits: 1).first.map(String.init) ?? "origin"
    }

    private func pushBranch(_ branch: String, preferredRemoteRef: String? = nil,
                            openPullRequest: Bool = false) {
        Task {
            do {
                let names = try await model.execute(["remote"])
                    .split(separator: "\n").map(String.init)
                guard !names.isEmpty else {
                    model.errorMessage = "Add a Git remote before pushing this branch."
                    return
                }
                let upstream = model.branchTracking[branch]?.upstream
                    .split(separator: "/", maxSplits: 1).map(String.init)
                let chosenRemote = preferredRemoteRef?
                    .split(separator: "/", maxSplits: 1).first.map(String.init)
                let preferredRemote = chosenRemote ?? upstream?.first ?? "origin"
                let preferredBranch = preferredRemoteRef.map(remoteBranchName)
                    ?? (upstream?.count == 2 ? (upstream?.last ?? branch) : branch)
                guard let destination = promptPush(branch: branch, remotes: names,
                                                   preferredRemote: preferredRemote,
                                                   preferredBranch: preferredBranch) else { return }
                try await model.execute(["check-ref-format", "--branch", destination.branch])
                model.perform(["push", "-u", destination.remote,
                               "refs/heads/\(branch):refs/heads/\(destination.branch)"], onSuccess: {
                    if openPullRequest { model.openPullRequest(for: destination.branch) }
                })
            } catch { model.errorMessage = error.localizedDescription }
        }
    }

    private func promptPush(branch: String, remotes: [String], preferredRemote: String,
                            preferredBranch: String) -> (remote: String, branch: String)? {
        let alert = NSAlert()
        alert.messageText = "Push '\(branch)'"
        alert.informativeText = "Choose the remote branch to push to. Gitang will set it as this branch's upstream."
        alert.addButton(withTitle: "Push")
        alert.addButton(withTitle: "Cancel")
        let remoteMenu = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 320, height: 26))
        remoteMenu.addItems(withTitles: remotes)
        remoteMenu.selectItem(withTitle: remotes.contains(preferredRemote) ? preferredRemote : remotes[0])
        let branchField = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        branchField.stringValue = preferredBranch
        let fields = NSStackView(views: [
            NSTextField(labelWithString: "Remote"), remoteMenu,
            NSTextField(labelWithString: "Remote branch"), branchField
        ])
        fields.orientation = .vertical
        fields.alignment = .leading
        fields.spacing = 6
        fields.frame = NSRect(x: 0, y: 0, width: 320, height: 100)
        alert.accessoryView = fields
        alert.window.initialFirstResponder = branchField
        guard alert.runModal() == .alertFirstButtonReturn,
              let remote = remoteMenu.selectedItem?.title else { return nil }
        let target = branchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            model.errorMessage = "Enter a remote branch name."
            return nil
        }
        return (remote, target)
    }

    private func promptName(_ title: String, placeholder: String? = nil, currentName: String? = nil) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = currentName == nil ? "Enter a name for this Git ref." : "Enter a new branch name."
        alert.addButton(withTitle: currentName == nil ? "Create" : "Rename")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = placeholder
        field.stringValue = currentName ?? ""
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        if currentName != nil { field.selectText(nil) }
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    private func confirm(_ title: String, message: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func copySHA(of ref: String) {
        Task {
            do {
                let sha = try await model.execute(["rev-parse", ref]).trimmingCharacters(in: .whitespacesAndNewlines)
                copy(sha)
            } catch { model.errorMessage = error.localizedDescription }
        }
    }

    private func compareToLocalChanges(_ commit: Commit) {
        Task {
            do {
                let patch = try await model.execute(["diff", "--no-ext-diff", commit.id])
                comparison = CommitComparison(title: "Local changes since \(String(commit.id.prefix(7)))", patch: patch.isEmpty ? "No differences" : patch)
            } catch { model.errorMessage = error.localizedDescription }
        }
    }

    private func savePatch(for commit: Commit) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(String(commit.id.prefix(7))).patch"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                let patch = try await model.execute(["format-patch", "-1", "--stdout", commit.id])
                try patch.write(to: url, atomically: true, encoding: .utf8)
            } catch { model.errorMessage = error.localizedDescription }
        }
    }
}
