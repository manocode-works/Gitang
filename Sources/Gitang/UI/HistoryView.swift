import AppKit
import Foundation
import SwiftUI

extension ContentView {
    var historyView: some View {
        VSplitView {
            VStack(spacing: 0) {
                HStack {
                    Text("All Commits").font(.headline)
                    Text("\(visibleCommits.count)").foregroundStyle(.secondary)
                    Spacer()
                    Text("Author").frame(width: 125, alignment: .leading).foregroundStyle(.secondary)
                    Text("Hash").frame(width: 70, alignment: .leading).foregroundStyle(.secondary)
                    Text("Date").frame(width: 90, alignment: .leading).foregroundStyle(.secondary)
                }
                .font(.caption).padding(.horizontal, 12).frame(height: 28)
                Divider()
                ScrollViewReader { proxy in
                let tips = model.sidebarSelection.count > 1
                    ? Set(model.sidebarSelection.compactMap { model.branchTips[$0] }) : Set<String>()
                List(visibleCommits, selection: $selectedCommit) { commit in
                    HStack(spacing: 6) {
                        graph(for: commit)
                        if !commit.refs.isEmpty {
                            Text(commit.refs.components(separatedBy: ", ").first ?? "")
                                .font(.caption).foregroundStyle(graphColor(commit.graph.color))
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(graphColor(commit.graph.color).opacity(0.7)))
                                .lineLimit(1)
                        }
                        Text(commit.subject).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(commit.author).frame(width: 125, alignment: .leading).lineLimit(1)
                            .foregroundStyle(.secondary)
                        Text(String(commit.id.prefix(7))).font(.system(.caption, design: .monospaced))
                            .frame(width: 70, alignment: .leading).foregroundStyle(.secondary)
                        Text(commit.date).frame(width: 90, alignment: .leading).foregroundStyle(.secondary)
                    }
                    .font(.system(size: 12))
                    .frame(height: 25)
                    .listRowBackground(tips.contains(commit.id) && selectedCommit != commit.id
                        ? Color(nsColor: .unemphasizedSelectedContentBackgroundColor) : nil)
                    .tag(commit.id)
                    .id(commit.id)
                    .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
                    .listRowSeparator(.hidden)
                    .contextMenu { commitContextMenu(commit) }
                }
                .listStyle(.plain)
                .onChange(of: tips, initial: true) { _, ids in
                    if let first = visibleCommits.first(where: { ids.contains($0.id) }) {
                        proxy.scrollTo(first.id)
                    }
                }
                .onChange(of: requestedCommitScroll) { _, request in
                    if let request { proxy.scrollTo(request.commitID, anchor: .top) }
                }
                .onChange(of: selectedCommit) { _, id in
                    selectedFile = nil
                    model.inspect(model.commits.first(where: { $0.id == id }))
                }
                }
            }
            .frame(minHeight: 180)
            commitInspector.frame(minHeight: 160)
        }
    }

    private func graphColor(_ index: Int) -> Color {
        let palette: [Color] = [.orange, .yellow, .red, .green, .cyan, .purple, .pink, .mint]
        return palette[index % palette.count]
    }

    private func graph(for commit: Commit) -> some View {
        Canvas { context, size in
            let graph = commit.graph
            let spacing: CGFloat = 14
            let origin: CGFloat = 8
            let middle = size.height / 2
            func x(_ lane: Int) -> CGFloat { origin + CGFloat(lane) * spacing }
            for edge in graph.incoming where edge.from < 8 {
                var path = Path()
                path.move(to: CGPoint(x: x(edge.from), y: 0))
                path.addLine(to: CGPoint(x: x(edge.to), y: middle))
                context.stroke(path, with: .color(graphColor(edge.color)), lineWidth: 2)
            }
            for edge in graph.outgoing where edge.from < 8 && edge.to < 8 {
                var path = Path()
                path.move(to: CGPoint(x: x(edge.from), y: middle))
                if edge.from == edge.to {
                    path.addLine(to: CGPoint(x: x(edge.to), y: size.height))
                } else {
                    path.addCurve(to: CGPoint(x: x(edge.to), y: size.height),
                                  control1: CGPoint(x: x(edge.from), y: size.height * 0.8),
                                  control2: CGPoint(x: x(edge.to), y: size.height * 0.8))
                }
                context.stroke(path, with: .color(graphColor(edge.color)), lineWidth: 2)
            }
            if graph.lane < 8 {
                let radius: CGFloat = commit.parents.count > 1 ? 5 : 4
                let node = Path(ellipseIn: CGRect(x: x(graph.lane) - radius, y: middle - radius,
                                                  width: radius * 2, height: radius * 2))
                context.fill(node, with: .color(graphColor(graph.color)))
            }
        }
        .frame(width: 120, height: 25)
    }

    private var commitInspector: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Commit")
                Text("Changes").fontWeight(.semibold)
                Spacer()
            }
            .font(.caption).padding(.horizontal, 12).frame(height: 29)
            Divider()
            if let commit = currentCommit {
                VStack(alignment: .leading, spacing: 3) {
                    Text(commit.subject).font(.headline).lineLimit(1)
                    Text("\(commit.author)  ·  \(commit.date)  ·  \(commit.id)")
                        .font(.caption).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(1)
                    if !model.selectedCommitMessage.isEmpty && model.selectedCommitMessage != commit.subject {
                        Text(model.selectedCommitMessage).font(.caption).textSelection(.enabled).lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                Divider()
                HSplitView {
                    List(model.selectedCommitFiles, selection: $selectedFile) { file in
                        HStack(spacing: 7) {
                            Text(file.status).font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.orange).frame(width: 28, alignment: .leading)
                            Image(systemName: "doc.text").foregroundStyle(.secondary)
                            Text(file.path).lineLimit(1)
                        }.tag(file.id)
                    }
                    .listStyle(.plain)
                    .frame(minWidth: 180, idealWidth: 310)
                    .onChange(of: selectedFile) { _, id in
                        model.inspectFile(model.selectedCommitFiles.first(where: { $0.id == id }), in: currentCommit)
                    }
                    patchView.frame(minWidth: 240)
                }
            } else {
                ContentUnavailableView("Select a commit", systemImage: "clock.arrow.circlepath", description: Text("Its message and changed files will appear here."))
            }
        }
    }

    private var patchView: some View {
        DiffPreview(text: model.selectedFilePatch)
        .overlay {
            if selectedFile == nil {
                Text("Select a changed file").foregroundStyle(.secondary)
            }
        }
    }

}
