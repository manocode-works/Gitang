# Gitang v0.1.2 Preview

**Rename Branch** now opens with the full branch name selected, including any folder prefix. Press **⌘C** to copy it or start typing to replace it. You can also edit just part of the name. The confirmation button now says **Rename**.

## Upgrade an existing Homebrew installation

Quit Gitang first, then run these commands in Terminal.

```sh
brew update
brew upgrade manocode-works/tap/gitang
gitang
```

## Install for the first time or switch from a manual build

Quit any standalone copy before launching the Homebrew version. You’ll need an Apple Silicon Mac running macOS 14 or later, Git, Homebrew, and Xcode or its Command Line Tools.

```sh
brew install manocode-works/tap/gitang
gitang
```

If Homebrew asks for the tap, run `brew tap manocode-works/tap` and retry. See the [README](https://github.com/manocode-works/Gitang/tree/v0.1.2#install) for manual installation and the [license](https://github.com/manocode-works/Gitang/blob/v0.1.2/LICENSE) for usage and branding terms.
