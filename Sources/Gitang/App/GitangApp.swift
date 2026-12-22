import AppKit
import Foundation
import SwiftUI

@MainActor
final class RepositoryTabs: ObservableObject {
    @Published var items: [RepositoryModel] = []
    @Published var selectedID: UUID?
    @Published var managerSelected = false
    @Published var sidebarWidth: CGFloat = 260
    @Published private(set) var recentPaths: [String] = []

    var active: RepositoryModel? { managerSelected ? nil : items.first { $0.id == selectedID } }
    var availableRecentPaths: [String] {
        recentPaths.filter { FileManager.default.fileExists(atPath: $0) }
    }

    init() {
        let savedWidth = UserDefaults.standard.double(forKey: "sidebarWidth")
        if (180...400).contains(savedWidth) { sidebarWidth = savedWidth }
        let paths = UserDefaults.standard.stringArray(forKey: "openRepositories")
            ?? UserDefaults.standard.string(forKey: "recentRepository").map { [$0] }
            ?? []
        let savedRecent = UserDefaults.standard.stringArray(forKey: "recentRepositories")
            ?? UserDefaults.standard.string(forKey: "recentRepository").map { [$0] }
            ?? []
        recentPaths = (savedRecent + paths).reduce(into: []) { result, path in
            if !result.contains(path) { result.append(path) }
        }
        for path in paths where FileManager.default.fileExists(atPath: path) {
            add(URL(fileURLWithPath: path))
        }
        if let preferred = UserDefaults.standard.string(forKey: "selectedRepository"),
           let item = items.first(where: { $0.repository?.path == preferred }) {
            selectedID = item.id
        }
    }

    private func configure(_ model: RepositoryModel) {
        model.onOpenRepository = { [weak self] url in self?.open(url) }
    }

    private func add(_ url: URL) {
        let model = RepositoryModel()
        configure(model)
        model.open(url)
        items.append(model)
        selectedID = model.id
        managerSelected = false
    }

    func open(_ url: URL) {
        let target = url.standardizedFileURL
        if let existing = items.first(where: { $0.repository?.standardizedFileURL == target }) {
            select(existing.id)
            remember(target)
            return
        }
        add(target)
        remember(target)
        save()
    }

    func showManager() {
        managerSelected = true
    }

    func closeManager() {
        managerSelected = false
    }

    func setSidebarWidth(_ width: CGFloat) {
        guard (180...400).contains(width), abs(width - sidebarWidth) > 1 else { return }
        sidebarWidth = width
        UserDefaults.standard.set(Double(width), forKey: "sidebarWidth")
    }

    func openWorktree(_ worktree: GitWorktree) {
        open(URL(fileURLWithPath: worktree.path))
        active?.worktreeFocus = WorktreeFocus(branch: worktree.branch)
    }

    func clearRecent() {
        recentPaths = []
        UserDefaults.standard.removeObject(forKey: "recentRepositories")
        UserDefaults.standard.removeObject(forKey: "recentRepository")
    }

    private func remember(_ url: URL) {
        let path = url.path
        recentPaths.removeAll { $0 == path }
        recentPaths.insert(path, at: 0)
        UserDefaults.standard.set(recentPaths, forKey: "recentRepositories")
        UserDefaults.standard.set(path, forKey: "recentRepository")
    }

    func openPicker() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    func select(_ id: UUID) {
        selectedID = id
        managerSelected = false
        save()
    }

    func close(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items.remove(at: index)
        if selectedID == id { selectedID = items.isEmpty ? nil : items[min(index, items.count - 1)].id }
        if items.isEmpty { managerSelected = true }
        save()
    }

    private func save() {
        UserDefaults.standard.set(items.compactMap { $0.repository?.path }, forKey: "openRepositories")
        UserDefaults.standard.set(items.first(where: { $0.id == selectedID })?.repository?.path, forKey: "selectedRepository")
    }
}

@main
struct GitangApp: App {
    @StateObject private var tabs = RepositoryTabs()

    var body: some Scene {
        WindowGroup {
            Group {
                if tabs.managerSelected { RepositoryManagerView(tabs: tabs) }
                else if let model = tabs.active { ContentView(model: model, tabs: tabs).id(model.id) }
                else { WelcomeView(tabs: tabs) }
            }
                .frame(minWidth: 720, minHeight: 450)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onAppear {
                    if let icon = Bundle.main.url(forResource: "Gitang", withExtension: "png"),
                       let image = NSImage(contentsOf: icon) {
                        NSApplication.shared.applicationIconImage = image
                    }
                }
        }
        .defaultSize(width: 1200, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Repository…") { tabs.openPicker() }.keyboardShortcut("o")
                Menu("Open Recent") {
                    if tabs.availableRecentPaths.isEmpty {
                        Button("No Recent Repositories") {}.disabled(true)
                    } else {
                        ForEach(Array(tabs.availableRecentPaths.prefix(75)), id: \.self) { path in
                            Button(URL(fileURLWithPath: path).lastPathComponent + " — " +
                                   URL(fileURLWithPath: path).deletingLastPathComponent().path) {
                                tabs.open(URL(fileURLWithPath: path))
                            }
                        }
                        Divider()
                        Button("Show All Repositories…") { tabs.showManager() }
                        Button("Clear Menu") { tabs.clearRecent() }
                    }
                }
                Divider()
                Button("Refresh") { if let model = tabs.active { Task { await model.refresh() } } }.keyboardShortcut("r")
            }
        }
    }
}

struct WelcomeView: View {
    @ObservedObject var tabs: RepositoryTabs

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 52)).foregroundStyle(.secondary)
            Text("Open a Git repository").font(.largeTitle).fontWeight(.semibold)
            Text("Choose a folder to start working in Gitang.")
                .foregroundStyle(.secondary)
            Button("Open Repository…") { tabs.openPicker() }
                .buttonStyle(.borderedProminent)
                .padding(.top, 6)
            if let path = tabs.availableRecentPaths.first {
                Button("Open Recent: \(URL(fileURLWithPath: path).lastPathComponent)") {
                    tabs.open(URL(fileURLWithPath: path))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
