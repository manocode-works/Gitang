<img src="Assets/Gitang.png" width="88" alt="Gitang app icon">

# Gitang

Gitang is a free, source-available Git client for macOS. Review changes, stage files, and follow branches in a native Mac app. Open the **Git Command Log** to see the commands Gitang runs, their output, and how long they take.

[Install](#install) · [Review changes](#review-changes) · [Explore history](#explore-history) · [License](#license-and-branding)

![Gitang in dark mode showing its own branch graph and a change to HistoryView.swift](Docs/Screenshots/history.png)

## Install

Gitang requires **an Intel or Apple Silicon Mac running macOS 14 or later** and Git. Press **⌘O** to open an existing repository. Gitang uses your Mac’s Git configuration and credentials.

### Install with Homebrew

[Homebrew](https://brew.sh/) verifies the source archive and compiles Gitang on your Mac. If you need the Xcode Command Line Tools, run `xcode-select --install` and finish the installer first.

```sh
brew install manocode-works/tap/gitang
gitang
```

The first build can take a few minutes. After that, run `gitang` to launch the app. To add a Finder shortcut that follows Homebrew upgrades, run these commands if you don’t already have a Gitang app in your personal Applications folder.

```sh
mkdir -p ~/Applications
ln -s "$(brew --prefix manocode-works/tap/gitang)/libexec/Gitang.app" ~/Applications/Gitang.app
```

Quit Gitang before updating.

```sh
brew update
brew upgrade manocode-works/tap/gitang
```

To uninstall, run `brew uninstall manocode-works/tap/gitang` and remove the Finder shortcut if you created it.

### Build from source

Install Xcode or the Xcode Command Line Tools for Swift and Git.

```sh
git clone https://github.com/manocode-works/Gitang.git
cd Gitang
./build-app.sh
open Gitang.app
```

The script creates a locally signed `Gitang.app` in the project folder. To install it, quit Gitang, run `open .` from that folder, then drag **Gitang.app** into **Applications** in Finder. To update, pull the latest source, rerun `./build-app.sh`, and replace the installed copy.

Click the person icon to check the commit name, email, and remote before your first commit.

## Review changes

![Gitang in light mode showing staged files, a diff of SidebarTrees.swift, and the Git Command Log](Docs/Screenshots/changes.png)

1. Open **Local Changes** and select a file to review its diff. Use **↑** and **↓** to move between files.
2. Select files or folders with **⌘-click** or a range with **Shift-click**. Choose **Stage** or **Unstage**. With no selection, the button applies to every file in that section.
3. Enter a commit subject and choose **Commit**. Press **↑** in the subject field to recall an earlier message.
4. Check the **Push** count for outgoing commits. **Fetch** updates the incoming count shown on **Pull**.

Click the terminal icon to show or hide the log. Drag its top edge to resize it.

## Explore history

- **Branches** — Click a local or remote branch to find its tip in the graph. Double-click to check it out. The checked-out branch stays bold with a checkmark.
- **Commits** — Select a commit, then a changed file to inspect its patch. The graph shows up to 300 commits at a time.
- **Worktrees** — Open a worktree from the sidebar to inspect its branch in a separate tab.
- **Repositories** — Click **+** to browse recent projects, read a repository’s README, or view contributor statistics.

Gitang follows your Mac’s appearance settings. The screenshots show Gitang’s own source files with illustrative branches, commits, and local changes.

## License and branding

Gitang is available under the [MIT License with the Commons Clause v1.0](LICENSE). You can use it for free at home and at work, including on paid client projects. You can inspect and modify the code and share copies for free. Keep the copyright notice and full license, including the Commons Clause, with copies you distribute.

You need separate permission to sell Gitang or a rebranded version. The restriction also covers paid products or services whose value comes entirely or substantially from Gitang’s functionality. This can include paid hosting, consulting, or support.

Dejan Mančić reserves the Gitang name and logo. You can credit Gitang and share the original app with its icon. If you distribute a modified app, use your own name and icon unless you have written permission.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for build, test, and pull request guidance.
