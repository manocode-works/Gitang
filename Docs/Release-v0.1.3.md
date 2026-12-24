# Gitang v0.1.3 Preview

Gitang now builds on both Intel and Apple Silicon Macs running macOS 14 or later. Homebrew compiles the app for the architecture of the Mac running the build.

## First installation

Install Git, Homebrew and the Xcode Command Line Tools. If a previous installation stopped at the arm64 requirement, run these commands in Terminal.

```sh
brew update
brew install manocode-works/tap/gitang
gitang
```

If Homebrew asks you to add the tap, run `brew tap manocode-works/tap` and repeat the installation.

## Upgrade

Quit Gitang, then run these commands.

```sh
brew update
brew upgrade manocode-works/tap/gitang
gitang
```

To build a single app that you can copy between Intel and Apple Silicon Macs, run `./build-app.sh --release` from the source directory. The universal ZIP is in `dist/`.
