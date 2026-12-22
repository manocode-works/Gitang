# Gitang v0.1.0 Preview

Gitang is a free, source-available Git client for macOS. Review changes, stage files, and follow branch history while seeing the Git commands behind each action.

## Highlights

- Open multiple repositories in tabs and switch between worktrees.
- Select local and remote branches to highlight their tips in the commit graph.
- Review diffs, stage files or folders, and commit from the same window.
- Track incoming and outgoing commits and inspect the command log.

## Install

Requires Apple Silicon, macOS 14 or later, Git, Homebrew, and Xcode or the Xcode Command Line Tools.

```sh
brew install manocode-works/tap/gitang
gitang
```

Homebrew checks the SHA-256 digest of `gitang-0.1.0.tar.gz` and builds the app locally. Press **⌘O** to open a repository. For a manual build, see the [source instructions](https://github.com/manocode-works/Gitang#build-from-source).

## Preview limitations

Gitang opens existing repositories. Clone or initialize a repository with Git before opening it. Remote operations use your existing Git credentials.

The app bundle includes the [MIT License with Commons Clause v1.0 and branding terms](https://github.com/manocode-works/Gitang/blob/main/LICENSE).
