import AppKit
import Foundation
import SwiftUI

extension ContentView {
    var changesView: some View {
        VStack(spacing: 0) {
        if model.mergeInProgress {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                Text(model.mergeSummary + (model.unresolvedConflictCount == 0
                     ? ": All conflicts resolved"
                     : ": \(model.unresolvedConflictCount) unresolved \(model.unresolvedConflictCount == 1 ? "conflict" : "conflicts")"))
                Spacer()
            }
            .padding(.horizontal, 12).frame(height: 34)
            .background(Color(nsColor: .controlBackgroundColor))
            Divider()
        }
        HSplitView {
            VSplitView {
                changeSection(staged: false).frame(minHeight: 130)
                changeSection(staged: true).frame(minHeight: 130)
            }
            .frame(minWidth: 240, idealWidth: 440)
            VStack(spacing: 0) {
                if activeWorking != nil {
                    workingPreview
                } else {
                    Spacer()
                    if let icon = Bundle.main.url(forResource: "Gitang", withExtension: "png"),
                       let image = NSImage(contentsOf: icon) {
                        Image(nsImage: image).resizable().frame(width: 94, height: 94).opacity(0.32)
                    }
                    Text("Select a changed file").foregroundStyle(.secondary)
                    Spacer()
                }
                Divider()
                VStack(spacing: 6) {
                    CommitSubjectField(text: $model.commitMessage,
                                       onUp: { model.recallOlderCommitMessage() },
                                       onDown: { model.recallNewerCommitMessage() })
                    TextField("Description (optional)", text: $model.commitDescription, axis: .vertical)
                        .lineLimit(2...(model.mergeInProgress ? 8 : 4))
                    HStack {
                        Text("\(model.changes.filter(\.staged).count) staged files")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Commit") { model.commit() }
                            .disabled(model.commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !model.changes.contains(where: \.staged) || model.unresolvedConflictCount > 0 || model.busy)
                    }
                }
                .padding(10)
            }
            .frame(minWidth: 260)
        }
        }
    }

    private func changeSection(staged: Bool) -> some View {
        let files = model.changes.filter { staged ? $0.staged : $0.unstaged }
        let prefix = staged ? "staged:" : "unstaged:"
        let nodes = FileTreeNode.build(files)
        let visibleOrder = FileSelection.visibleKeys(in: nodes, prefix: prefix, collapsed: collapsedWorkingFolders)
        let selected = files.filter { workingSelection.contains(prefix + $0.path) }
        let focusSection: WorkingFileSection = staged ? .staged : .unstaged
        return VStack(spacing: 0) {
            HStack {
                Text(staged ? "Staged" : "Unstaged").font(.headline)
                Text("\(files.count)").foregroundStyle(.secondary)
                Spacer()
                Button(staged ? "Unstage" : "Stage") {
                    let paths = selected.isEmpty ? files.map(\.path) : selected.map(\.path)
                    applyStageAction(paths: paths, staged: staged, visibleOrder: visibleOrder)
                }
                .disabled(files.isEmpty || model.busy)
            }
            .padding(.horizontal, 10).frame(height: 34)
            .background(Color(nsColor: .controlBackgroundColor))
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        FileTreeRows(nodes: nodes, prefix: prefix, visibleOrder: visibleOrder, model: model,
                                     selection: $workingSelection, anchor: $workingSelectionAnchor,
                                     collapsed: $collapsedWorkingFolders) { change in
                            activeWorking = prefix + change.path
                            model.inspectWorking(change, staged: staged)
                        } onFolderSelect: {
                            activeWorking = nil
                            model.inspectWorking(nil, staged: staged)
                        } onFocus: {
                            focusedWorkingSection = focusSection
                        } onStage: { paths in
                            applyStageAction(paths: paths, staged: staged, visibleOrder: visibleOrder)
                        } onStageAll: {
                            let afterSuccess = { clearWorkingSelection(staged: staged) }
                            if staged { model.unstageAll(onSuccess: afterSuccess) }
                            else { model.stageAll(onSuccess: afterSuccess) }
                        } onRemove: {
                            clearWorkingSelection(staged: staged)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .focusable()
                .focused($focusedWorkingSection, equals: focusSection)
                .onMoveCommand { direction in
                    moveWorkingSelection(direction, staged: staged, visibleOrder: visibleOrder)
                }
                .onChange(of: activeWorking) { _, key in
                    if let key, key.hasPrefix(prefix) { proxy.scrollTo(key, anchor: .center) }
                }
                .background(Color(nsColor: .textBackgroundColor))
            }
        }
    }

    private func moveWorkingSelection(_ direction: MoveCommandDirection, staged: Bool, visibleOrder: [String]) {
        let step: Int
        switch direction {
        case .up: step = -1
        case .down: step = 1
        default: return
        }
        guard !visibleOrder.isEmpty else { return }
        let current = activeWorking.flatMap { visibleOrder.firstIndex(of: $0) }
        let selectedVisible = visibleOrder.filter { workingSelection.contains($0) }
        let next: String
        if let current {
            next = visibleOrder[min(max(current + step, 0), visibleOrder.count - 1)]
        } else if step > 0 {
            next = selectedVisible.first ?? visibleOrder[0]
        } else {
            next = selectedVisible.last ?? visibleOrder[visibleOrder.count - 1]
        }
        let prefix = staged ? "staged:" : "unstaged:"
        guard let change = model.changes.first(where: { prefix + $0.path == next }) else { return }
        workingSelection = [next]
        workingSelectionAnchor = next
        activeWorking = next
        model.inspectWorking(change, staged: staged)
    }

    private func applyStageAction(paths: [String], staged: Bool, visibleOrder: [String]) {
        let prefix = staged ? "staged:" : "unstaged:"
        let removed = Set(paths.map { prefix + $0 })
        let nextKey = FileSelection.nextKey(in: visibleOrder, removing: removed)
        let afterSuccess = {
            focusedWorkingSection = staged ? .staged : .unstaged
            if let nextKey,
               let change = model.changes.first(where: {
                   nextKey == prefix + $0.path && (staged ? $0.staged : $0.unstaged)
               }) {
                workingSelection = [nextKey]
                workingSelectionAnchor = nextKey
                activeWorking = nextKey
                model.inspectWorking(change, staged: staged)
            } else {
                clearWorkingSelection(staged: staged)
            }
        }
        if staged { model.unstage(paths: paths, onSuccess: afterSuccess) }
        else { model.stage(paths: paths, onSuccess: afterSuccess) }
    }

    private func clearWorkingSelection(staged: Bool) {
        workingSelection.removeAll()
        workingSelectionAnchor = nil
        activeWorking = nil
        model.inspectWorking(nil, staged: staged)
    }

    private var workingPreview: some View {
        VStack(spacing: 0) {
            HStack {
                Text(activeWorking?.components(separatedBy: ":").dropFirst().joined(separator: ":") ?? "")
                    .font(.caption).lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 10).frame(height: 28)
            Divider()
            DiffPreview(text: model.workingPatch)
        }
    }

    private var branchView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.selectedSection.replacingOccurrences(of: "branch:", with: "").replacingOccurrences(of: "remote:", with: ""))
                .font(.title2)
            Text("Current branch: \(model.branch)").foregroundStyle(.secondary)
            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

}

struct FileTreeRows: View {
    let nodes: [FileTreeNode]
    let prefix: String
    let visibleOrder: [String]
    @ObservedObject var model: RepositoryModel
    @Binding var selection: Set<String>
    @Binding var anchor: String?
    @Binding var collapsed: Set<String>
    let onSelect: (Change) -> Void
    let onFolderSelect: () -> Void
    let onFocus: () -> Void
    let onStage: ([String]) -> Void
    let onStageAll: () -> Void
    let onRemove: () -> Void

    var body: some View {
        ForEach(nodes) { node in
            if node.children.isEmpty, let change = node.change {
                let key = prefix + change.path
                Button {
                    if NSEvent.modifierFlags.contains(.shift) {
                        let range = FileSelection.range(in: visibleOrder, from: anchor, to: key)
                        if NSEvent.modifierFlags.contains(.command) { selection.formUnion(range) }
                        else { selection = range }
                    } else if NSEvent.modifierFlags.contains(.command) {
                        if selection.contains(key) { selection.remove(key) }
                        else { selection.insert(key) }
                        anchor = key
                    } else {
                        selection = [key]
                        anchor = key
                    }
                    onSelect(change)
                    onFocus()
                } label: {
                    HStack(spacing: 5) {
                        Text(change.index == "?" ? "+" : change.index == "D" || change.worktree == "D" ? "−" : "M")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .frame(width: 16, height: 16)
                            .background(change.index == "?" ? Color.green : change.index == "D" || change.worktree == "D" ? Color.red : Color.orange, in: RoundedRectangle(cornerRadius: 3))
                        Image(systemName: "doc.text").foregroundStyle(.secondary)
                        Text(node.name).lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 5).frame(height: 22)
                    .background(selection.contains(key) ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                .id(key)
                .contextMenu { fileContextMenu(clicked: [key], path: change.path, isFolder: false) }
            } else {
                let keys = Set(node.filePaths.map { prefix + $0 })
                let fullySelected = !keys.isEmpty && keys.isSubset(of: selection)
                HStack(spacing: 5) {
                    Button {
                        let folderKey = prefix + node.id
                        if collapsed.contains(folderKey) { collapsed.remove(folderKey) }
                        else { collapsed.insert(folderKey) }
                        onFocus()
                    } label: {
                        Image(systemName: collapsed.contains(prefix + node.id) ? "chevron.right" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 12)
                    }
                    .buttonStyle(.plain)
                    Button {
                        if NSEvent.modifierFlags.contains(.command) {
                            if fullySelected { selection.subtract(keys) }
                            else { selection.formUnion(keys) }
                        } else { selection = keys }
                        anchor = visibleOrder.first(where: { keys.contains($0) })
                        onFolderSelect()
                        onFocus()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "folder.fill")
                            Text(node.name).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .foregroundColor(fullySelected ? .white : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 5).frame(height: 22)
                .background(fullySelected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                .contextMenu { fileContextMenu(clicked: keys, path: node.id, isFolder: true) }
                if !collapsed.contains(prefix + node.id) {
                    FileTreeRows(nodes: node.children, prefix: prefix, visibleOrder: visibleOrder, model: model,
                                 selection: $selection, anchor: $anchor, collapsed: $collapsed,
                                 onSelect: onSelect, onFolderSelect: onFolderSelect, onFocus: onFocus,
                                 onStage: onStage, onStageAll: onStageAll, onRemove: onRemove)
                        .padding(.leading, 12)
                }
            }
        }
    }

    private func pathsForContext(clicked: Set<String>) -> [String] {
        let keys = clicked.isSubset(of: selection) ? selection.filter { $0.hasPrefix(prefix) } : clicked
        return keys.map { String($0.dropFirst(prefix.count)) }.sorted()
    }

    @ViewBuilder
    private func fileContextMenu(clicked: Set<String>, path: String, isFolder: Bool) -> some View {
        let paths = pathsForContext(clicked: clicked)
        let staged = prefix == "staged:"
        let untracked = paths.allSatisfy { path in
            model.changes.first(where: { $0.path == path })?.index == "?"
        }
        let folderToIgnore = isFolder && Set(paths) == Set(clicked.map { String($0.dropFirst(prefix.count)) }) ? path : nil
        Button("Open") { model.openWorkingItem(path) }
            .disabled(!model.workingItemExists(path) || model.busy)
        Menu("Open With") {
            Button("Choose Application…") { model.openWorkingItemWithApplication(path) }
        }
        .disabled(isFolder || !model.workingItemExists(path) || model.busy)
        Button("External Diff") {}.disabled(true)
        Button("Show in Finder") { model.revealWorkingItem(path) }
        Divider()
        Button("Blame/Timeline…") {}.disabled(true)
        Button("History…") {}.disabled(true)
        Divider()
        Button(staged ? "Unstage" : "Stage") { onStage(paths) }
            .disabled(model.busy)
        if !staged {
            Button("Discard Changes…") {
                let alert = NSAlert()
                alert.messageText = "Discard changes to \(paths.count) \(paths.count == 1 ? "file" : "files")?"
                alert.informativeText = "This removes unstaged changes and untracked files. It cannot be undone."
                alert.addButton(withTitle: "Discard Changes")
                alert.addButton(withTitle: "Cancel")
                if alert.runModal() == .alertFirstButtonReturn {
                    model.discardWorking(paths: paths, onSuccess: onRemove)
                }
            }
            .disabled(model.busy)
        }
        Divider()
        Button(staged ? "Unstage All" : "Stage All") { onStageAll() }
            .disabled(model.busy)
        Divider()
        if staged {
            Button("Ignore") {}.disabled(true)
        } else {
            Menu("Ignore") {
                Button("Add to .gitignore") { model.ignoreWorking(paths: paths, folder: folderToIgnore, locally: false, onSuccess: onRemove) }
                Button("Ignore locally") { model.ignoreWorking(paths: paths, folder: folderToIgnore, locally: true, onSuccess: onRemove) }
            }
            .disabled(!untracked || model.busy)
        }
        Divider()
        Button("Stash \(paths.count) \(paths.count == 1 ? "File" : "Files")…") {
            model.stashWorking(paths: paths, onSuccess: onRemove)
        }
        .disabled(model.busy)
        Button("Save as Patch…") { model.saveWorkingPatch(paths: paths, staged: staged) }
            .disabled(model.busy)
        Divider()
        Button("Copy Path") { model.copyWorkingPaths(paths) }
    }
}
