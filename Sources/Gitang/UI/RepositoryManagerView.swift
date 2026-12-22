import AppKit
import Charts
import Foundation
import SwiftUI

private struct CommitActivity: Identifiable {
    let id: Int
    let month: Date
    let author: String
}

private struct Contributor: Identifiable {
    let name: String
    let count: Int
    var id: String { name }
}

private struct MonthlyActivity: Identifiable {
    let month: Date
    let author: String
    let count: Int
    var id: String { "\(month.timeIntervalSince1970):\(author)" }
}

private struct RepositoryOverview {
    let path: String
    let changedFiles: Int
    let gitDataKB: Int
    let commitCount: Int
    let firstCommit: Date?
    let lastCommit: Date?
    let remoteURL: String?
    let readme: String?
    let activity: [CommitActivity]

    var contributors: [Contributor] {
        Dictionary(grouping: activity, by: \.author)
            .map { Contributor(name: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }
    }

    var monthly: [MonthlyActivity] {
        guard let first = activity.map(\.month).min(), let last = activity.map(\.month).max() else { return [] }
        let top = Array(contributors.prefix(4).map(\.name))
        let counts = Dictionary(grouping: activity, by: { "\($0.month.timeIntervalSince1970):\($0.author)" })
        var result: [MonthlyActivity] = []
        var month = first
        while month <= last {
            for author in top {
                result.append(MonthlyActivity(month: month, author: author,
                                              count: counts["\(month.timeIntervalSince1970):\(author)"]?.count ?? 0))
            }
            guard let next = Calendar.current.date(byAdding: .month, value: 1, to: month) else { break }
            month = next
        }
        return result
    }

    static func load(_ path: String) async throws -> RepositoryOverview {
        let repo = URL(fileURLWithPath: path)
        func git(_ arguments: [String]) async throws -> String {
            let result = try await GitProcess.run(arguments, in: repo)
            guard result.code == 0 else { throw GitFailure.failed(result.stderr.isEmpty ? "Git could not read this repository." : result.stderr) }
            return result.stdout
        }
        let status = try await git(["status", "--porcelain=v1", "-z", "--untracked-files=all"])
        let objects = try await git(["count-objects", "-v"])
        let commitCount = Int(try await git(["rev-list", "--count", "--all"])
            .trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        let history = commitCount == 0 ? "" : try await git(["log", "--all", "--format=%aI%x09%an"])
        let remote = try? await git(["remote", "get-url", "origin"])
        let size = objects.split(separator: "\n").reduce(0) { sum, line in
            let parts = line.split(separator: " ")
            return parts.count == 2 && (parts[0] == "size:" || parts[0] == "size-pack:")
                ? sum + (Int(parts[1]) ?? 0) : sum
        }
        let iso = ISO8601DateFormatter()
        let rawActivity = history.split(separator: "\n").enumerated().compactMap { index, line -> CommitActivity? in
            let fields = line.split(separator: "\t", maxSplits: 1)
            guard fields.count == 2, let date = iso.date(from: String(fields[0])),
                  let month = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: date)) else { return nil }
            return CommitActivity(id: index, month: month, author: String(fields[1]))
        }
        let dates = history.split(separator: "\n").compactMap { line -> Date? in
            guard let field = line.split(separator: "\t", maxSplits: 1).first else { return nil }
            return iso.date(from: String(field))
        }
        let readmeURL = ["README.md", "Readme.md", "readme.md", "README"]
            .map { repo.appendingPathComponent($0) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
        let readme = readmeURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        return RepositoryOverview(path: path,
                                  changedFiles: RepositoryModel.parseStatus(status).count,
                                  gitDataKB: size, commitCount: commitCount,
                                  firstCommit: dates.min(), lastCommit: dates.max(),
                                  remoteURL: remote?.trimmingCharacters(in: .whitespacesAndNewlines)
                                      .replacingOccurrences(of: "(?<=://)[^/@\\s]+:[^/@\\s]+@", with: "[credentials]@", options: .regularExpression),
                                  readme: readme.map { String($0.prefix(150_000)) }, activity: rawActivity)
    }
}

struct RepositoryManagerView: View {
    @ObservedObject var tabs: RepositoryTabs
    @State private var selectedPath: String?
    @State private var overview: RepositoryOverview?
    @State private var error: String?
    @State private var page = 0
    @State private var dateRange = 0
    @State private var organizations: [String: String]?

    private var paths: [String] { tabs.recentPaths }
    private var recent: [String] { Array(paths.prefix(5)) }
    private var groups: [(String, [String])] {
        Dictionary(grouping: paths, by: { organizations?[$0] ?? "Local repositories" })
            .map { ($0.key, $0.value.sorted { $0.localizedStandardCompare($1) == .orderedAscending }) }
            .sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Repositories").font(.headline)
                    Spacer()
                    Button { tabs.openPicker() } label: { Image(systemName: "folder.badge.plus") }
                        .buttonStyle(.plain)
                }
                .padding(12)
                Divider()
                List {
                    Section("Recent") {
                        if recent.isEmpty { Text("No recent repositories").foregroundStyle(.secondary) }
                        ForEach(recent, id: \.self) { path in repositoryRow(path) }
                    }
                    Section("Repositories") {
                        if organizations == nil {
                            ProgressView("Reading repository remotes…")
                        } else {
                            if groups.isEmpty { Text("Open a repository to add it here.").foregroundStyle(.secondary) }
                            ForEach(groups, id: \.0) { organization, repositories in
                                DisclosureGroup(organization) {
                                    ForEach(repositories, id: \.self) { path in repositoryRow(path) }
                                }
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
            }
            .frame(minWidth: 180, idealWidth: tabs.sidebarWidth, maxWidth: 400)
            .background(GeometryReader { geometry in
                Color.clear.preference(key: SidebarWidthPreferenceKey.self, value: geometry.size.width)
            })
            .onPreferenceChange(SidebarWidthPreferenceKey.self) { tabs.setSidebarWidth($0) }
            VStack(spacing: 0) {
                HStack {
                    Text("Repository Manager").font(.headline)
                    Spacer()
                    Button("Open Repository…") { tabs.openPicker() }
                }
                .padding(.horizontal, 14).frame(height: 52)
                RepositoryTabBar(tabs: tabs)
                Divider()
                if let overview {
                    repositoryDetails(overview)
                } else if let error {
                    ContentUnavailableView("Cannot read repository", systemImage: "exclamationmark.triangle", description: Text(error))
                } else {
                    ContentUnavailableView("Select a repository", systemImage: "folder", description: Text("Choose one from the sidebar to see its summary and statistics."))
                }
            }
            .frame(minWidth: 530)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { if selectedPath == nil { selectedPath = paths.first } }
        .task(id: paths) {
            organizations = nil
            var loaded: [String: String] = [:]
            for path in paths {
                if Task.isCancelled { return }
                loaded[path] = await RepositoryOrganization.forRepository(at: path)
            }
            organizations = loaded
        }
        .task(id: selectedPath) {
            overview = nil
            error = nil
            guard let selectedPath else { return }
            do { overview = try await RepositoryOverview.load(selectedPath) }
            catch { self.error = error.localizedDescription }
        }
    }

    private func repositoryRow(_ path: String) -> some View {
        let exists = FileManager.default.fileExists(atPath: path)
        return Button {
            selectedPath = path
        } label: {
            Label(URL(fileURLWithPath: path).lastPathComponent, systemImage: "list.bullet.rectangle")
                .foregroundStyle(exists ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(selectedPath == path ? Color.accentColor.opacity(0.22) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 5))
        .help(path + (exists ? "" : " (missing)"))
        .onTapGesture(count: 2) { if exists { tabs.open(URL(fileURLWithPath: path)) } }
    }

    private func repositoryDetails(_ info: RepositoryOverview) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(URL(fileURLWithPath: info.path).lastPathComponent).font(.largeTitle).fontWeight(.semibold)
                        Text(info.path).font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Spacer()
                    Button("Open") { tabs.open(URL(fileURLWithPath: info.path)) }
                        .disabled(!FileManager.default.fileExists(atPath: info.path))
                }
                HStack(alignment: .top, spacing: 60) {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
                        metric("Changed Files", "\(info.changedFiles)")
                        metric("Git Data", ByteCountFormatter.string(fromByteCount: Int64(info.gitDataKB) * 1024, countStyle: .file))
                        metric("Commits", "\(info.commitCount)")
                        metric("Initial Commit", formatted(info.firstCommit))
                        metric("Last Commit", formatted(info.lastCommit))
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Remotes").fontWeight(.semibold).foregroundStyle(.secondary)
                        Text(info.remoteURL ?? "No origin remote").textSelection(.enabled)
                            .lineLimit(3)
                    }
                }
                Picker("", selection: $page) {
                    Text("Summary").tag(0)
                    Text("Statistics").tag(1)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 250)
                Divider()
                if page == 0 { readmeView(info) }
                else { statisticsView(info) }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled)
        }
    }

    private func formatted(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    @ViewBuilder
    private func readmeView(_ info: RepositoryOverview) -> some View {
        if let readme = info.readme, !readme.isEmpty {
            Text("README").font(.title2).fontWeight(.semibold)
            Text((try? AttributedString(markdown: readme)) ?? AttributedString(readme))
                .textSelection(.enabled)
                .frame(maxWidth: 850, alignment: .leading)
        } else {
            ContentUnavailableView("No README", systemImage: "doc.text", description: Text("This repository has no README file."))
        }
    }

    private func statisticsView(_ info: RepositoryOverview) -> some View {
        let cutoff = Calendar.current.date(byAdding: .month, value: dateRange == 1 ? -6 : -12, to: Date()) ?? .distantPast
        let activity = dateRange == 0 ? info.activity : info.activity.filter { $0.month >= cutoff }
        let filtered = RepositoryOverview(path: info.path, changedFiles: info.changedFiles,
            gitDataKB: info.gitDataKB, commitCount: activity.count, firstCommit: info.firstCommit,
            lastCommit: info.lastCommit, remoteURL: info.remoteURL, readme: nil, activity: activity)
        return VStack(alignment: .leading, spacing: 20) {
            Picker("Period", selection: $dateRange) {
                Text("All time").tag(0)
                Text("Last 6 months").tag(1)
                Text("Last 12 months").tag(2)
            }
            .frame(width: 190)
            if filtered.monthly.isEmpty {
                Text("No commits in this period.").foregroundStyle(.secondary)
            } else {
                Chart(filtered.monthly) { item in
                    LineMark(x: .value("Month", item.month, unit: .month),
                             y: .value("Commits", item.count), series: .value("Author", item.author))
                        .foregroundStyle(by: .value("Author", item.author))
                    PointMark(x: .value("Month", item.month, unit: .month),
                              y: .value("Commits", item.count))
                        .foregroundStyle(by: .value("Author", item.author))
                }
                .frame(height: 300)
                .chartLegend(position: .bottom)
            }
            HStack(alignment: .top, spacing: 40) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("All contributors").font(.title3)
                    ForEach(filtered.contributors) { person in
                        HStack {
                            Text(person.name).lineLimit(1)
                            Spacer()
                            Text("\(person.count)").monospacedDigit()
                        }
                        Divider()
                    }
                }
                .frame(maxWidth: 350)
                VStack(alignment: .leading) {
                    Text("Top contributors").font(.title3)
                    Chart(Array(filtered.contributors.prefix(8))) { person in
                        SectorMark(angle: .value("Commits", person.count), innerRadius: .ratio(0.55))
                            .foregroundStyle(by: .value("Author", person.name))
                    }
                    .chartLegend(position: .bottom)
                    .frame(height: 280)
                }
                .frame(maxWidth: 350)
            }
        }
    }
}
