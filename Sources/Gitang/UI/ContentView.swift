import AppKit
import Foundation
import SwiftUI

enum WorkingFileSection: Hashable {
    case unstaged
    case staged
}

struct CommitScrollRequest: Equatable {
    let id = UUID()
    let commitID: String
}

struct ContentView: View {
    @ObservedObject var model: RepositoryModel
    @ObservedObject var tabs: RepositoryTabs
    @State var selectedCommit: String?
    @State var requestedCommitScroll: CommitScrollRequest?
    @State var selectedFile: String?
    @State var filter = ""
    @State var showIdentity = false
    @State private var showOperations = false
    @State var workingSelection: Set<String> = []
    @State var workingSelectionAnchor: String?
    @State var collapsedWorkingFolders: Set<String> = []
    @State var collapsedSidebarGroups: Set<String> = []
    @State var comparison: CommitComparison?
    @State var activeWorking: String?
    @FocusState var focusedWorkingSection: WorkingFileSection?
    @State private var logHeight: CGFloat?
    @State private var logResizeStart: CGFloat?

    var currentCommit: Commit? { model.commits.first { $0.id == selectedCommit } }
    var currentFile: CommitFile? { model.selectedCommitFiles.first { $0.id == selectedFile } }
    var visibleCommits: [Commit] {
        filter.isEmpty ? model.commits : model.commits.filter {
            $0.subject.localizedCaseInsensitiveContains(filter) ||
            $0.author.localizedCaseInsensitiveContains(filter) ||
            $0.id.localizedCaseInsensitiveContains(filter)
        }
    }

    var body: some View {
        HSplitView {
            sidebar
                .frame(minWidth: 180, idealWidth: tabs.sidebarWidth, maxWidth: 400)
                .background(GeometryReader { geometry in
                    Color.clear.preference(key: SidebarWidthPreferenceKey.self, value: geometry.size.width)
                })
                .onPreferenceChange(SidebarWidthPreferenceKey.self) { tabs.setSidebarWidth($0) }
            VStack(spacing: 0) {
                toolbar
                RepositoryTabBar(tabs: tabs)
                Divider()
                if model.repository == nil {
                    ContentUnavailableView("Open a Git repository", systemImage: "point.3.connected.trianglepath.dotted", description: Text("Choose a repository folder to get started."))
                } else {
                    GeometryReader { size in
                        let available = size.size.height
                        let divider: CGFloat = 7
                        let maximumLog = max(60, available - 180 - divider)
                        let currentLog = min(max(logHeight ?? available * 0.2, 60), maximumLog)
                        VStack(spacing: 0) {
                            Group {
                                if model.selectedSection == "Changes" { changesView }
                                else { historyView }
                            }
                            .frame(height: model.showLog ? max(0, available - currentLog - divider) : available)
                            if model.showLog {
                                Rectangle()
                                    .fill(Color(nsColor: .controlBackgroundColor))
                                    .frame(height: divider)
                                    .overlay {
                                        Rectangle().fill(Color(nsColor: .separatorColor)).frame(height: 1)
                                    }
                                    .contentShape(Rectangle())
                                    .help("Drag to resize Git Command Log")
                                    .gesture(
                                        DragGesture(minimumDistance: 1)
                                            .onChanged { value in
                                                if logResizeStart == nil { logResizeStart = currentLog }
                                                logHeight = min(max((logResizeStart ?? currentLog) - value.translation.height, 60), maximumLog)
                                            }
                                            .onEnded { _ in logResizeStart = nil }
                                    )
                                commandLog.frame(height: currentLog)
                            }
                        }
                    }
                }
            }
            .frame(minWidth: 530)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: model.id) {
            while !Task.isCancelled {
                await model.pollStatus()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
        .task(id: model.worktreeFocus?.id) {
            guard let request = model.worktreeFocus else { return }
            let section = request.branch.map { "branch:" + $0 } ?? "History"
            model.selectedSection = section
            do {
                try await model.loadHistory(for: section)
                let tip: String?
                if request.branch == nil {
                    tip = try await model.execute(["rev-parse", "HEAD"])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    tip = try await model.tipCommitID(for: section)
                }
                guard model.worktreeFocus?.id == request.id else { return }
                selectedCommit = tip
                requestedCommitScroll = tip.map { CommitScrollRequest(commitID: $0) }
            } catch { model.errorMessage = error.localizedDescription }
        }
        .onChange(of: model.selectedSection) { _, section in
            selectedCommit = nil
            selectedFile = nil
            if section != "Changes" {
                Task {
                    do {
                        try await model.loadHistory(for: section)
                        guard model.selectedSection == section else { return }
                        if section.hasPrefix("branch:") || section.hasPrefix("remote:") {
                            let tip = try await model.tipCommitID(for: section)
                            guard model.selectedSection == section else { return }
                            selectedCommit = tip
                            requestedCommitScroll = selectedCommit.map { CommitScrollRequest(commitID: $0) }
                        }
                    }
                    catch { model.errorMessage = error.localizedDescription }
                }
            }
        }
        .alert("Git error", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
        .sheet(item: $comparison) { comparison in
            VStack(spacing: 0) {
                HStack {
                    Text(comparison.title).font(.headline)
                    Spacer()
                    Button("Done") { self.comparison = nil }
                }
                .padding(10)
                DiffPreview(text: comparison.patch)
            }
            .frame(minWidth: 650, minHeight: 450)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(model.repository?.lastPathComponent ?? "Gitang")
                    .font(.headline).lineLimit(1)
                Spacer()
                Button { model.openPicker() } label: { Image(systemName: "folder.badge.plus") }
                    .buttonStyle(.plain).help("Open repository")
            }
            .padding(12)
            Divider()
            List(selection: Binding(get: { model.sidebarSelection }, set: { model.selectSidebarRows($0) })) {
                Label("Local Changes (\(model.changes.count))", systemImage: "doc.badge.ellipsis").tag("Changes")
                Label("All Commits", systemImage: "list.bullet.rectangle").tag("History")
                Section("Worktrees") { sidebarWorktrees }
                Section("Branches") {
                    sidebarRefs(SidebarRefNode.build(model.branches), remote: false)
                }
                Section("Remotes") {
                    sidebarRefs(SidebarRefNode.build(model.remoteBranches), remote: true)
                }
            }
            .listStyle(.sidebar)
            Divider()
            TextField("Filter commits", text: $filter)
                .textFieldStyle(.roundedBorder)
                .padding(10)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    func refocusBranch(_ section: String) {
        guard model.selectedSection == section, let tip = model.branchTips[section] else { return }
        selectedCommit = tip
        requestedCommitScroll = CommitScrollRequest(commitID: tip)
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Button { model.openPicker() } label: { Label("Open", systemImage: "folder") }
            Divider().frame(height: 22)
            Button { model.perform(["fetch", "--prune"]) } label: { Label("Fetch", systemImage: "arrow.down") }
                .disabled(model.repository == nil || model.busy)
                .help("Fetch and remove remote branches deleted on the server")
            Button { model.perform(["pull", "--ff-only"]) } label: {
                operationLabel("Pull", icon: "arrow.down.to.line", count: model.currentTracking?.behind ?? 0)
            }
                .disabled(model.repository == nil || model.busy)
            Button { model.perform(["push"]) } label: {
                operationLabel("Push", icon: "arrow.up.to.line", count: model.currentTracking?.ahead ?? 0)
            }
                .disabled(model.repository == nil || model.busy)
            Spacer(minLength: 4)
            Button { showOperations.toggle() } label: {
                VStack(spacing: 3) {
                    if let operation = model.activeOperation {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(operation.title).font(.headline)
                        }
                        Text(operation.title == "Commit"
                             ? "\(model.changes.filter(\.staged).count) files · Click for details"
                             : "Running · Click for details")
                            .font(.caption).foregroundStyle(.secondary)
                        ProgressView().progressViewStyle(.linear)
                    } else {
                        Text(model.repository?.lastPathComponent ?? "Gitang")
                            .font(.headline).lineLimit(1)
                        HStack(spacing: 4) {
                            Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                            Text(model.branch)
                            if let tracking = model.currentTracking {
                                if tracking.isGone {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(.yellow)
                                } else {
                                    if tracking.ahead > 0 { Text("\(tracking.ahead)↑") }
                                    if tracking.behind > 0 { Text("\(tracking.behind)↓") }
                                }
                            }
                        }
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
            }
            .frame(minWidth: 150, maxWidth: 300)
            .popover(isPresented: $showOperations, arrowEdge: .bottom) {
                OperationDetailsView(model: model)
            }
            Spacer(minLength: 4)
            Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                .help("Refresh")
            Button {
                showIdentity.toggle()
                if showIdentity { Task { await model.loadIdentity() } }
            } label: { Image(systemName: "person.crop.circle") }
                .help("Git identity and authentication")
                .popover(isPresented: $showIdentity, arrowEdge: .bottom) { identityPanel }
            Button { model.showLog.toggle() } label: { Image(systemName: "terminal") }
                .help("Show or hide command log")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .frame(height: 52)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func operationLabel(_ title: String, icon: String, count: Int) -> some View {
        HStack(spacing: 4) {
            Label(title, systemImage: icon)
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .frame(minHeight: 16)
                    .background(Color.accentColor, in: Capsule())
            }
        }
    }

    private var identityPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Git Identity").font(.headline)
            if model.repository == nil {
                Text("Open a repository to see its identity.").foregroundStyle(.secondary)
            } else {
                Text("Commits in this repository use:").font(.caption).foregroundStyle(.secondary)
                Text("\(model.identityName.isEmpty ? "Not set" : model.identityName) <\(model.identityEmail.isEmpty ? "not set" : model.identityEmail)>")
                    .textSelection(.enabled)
                Text("Name: \(model.identityNameScope.isEmpty ? "unknown" : model.identityNameScope) · Email: \(model.identityEmailScope.isEmpty ? "unknown" : model.identityEmailScope)")
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                Text("Set identity for this repository").font(.subheadline).fontWeight(.semibold)
                TextField("Commit name", text: $model.editName)
                TextField("Commit email", text: $model.editEmail)
                HStack {
                    Spacer()
                    Button("Save") { model.saveLocalIdentity() }
                }
                Divider()
                Text("Remote authentication").font(.subheadline).fontWeight(.semibold)
                Text(model.remoteURL.isEmpty ? "No origin remote" : model.remoteURL)
                    .font(.caption).textSelection(.enabled)
                Text(model.authSummary).font(.caption).foregroundStyle(.secondary)
                Text("The GitHub account is chosen by your SSH key or credential helper when Git connects. Gitang cannot verify the account from the commit email.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 370)
    }

}
