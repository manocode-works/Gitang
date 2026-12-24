# Contributing to Gitang

Gitang is a macOS-only Git client under active development. Bug reports and focused pull requests are welcome.

## Before changing code

- Check existing issues before opening a new one. Include your macOS version, Mac architecture, Git version, steps to reproduce, and the expected and actual behavior.
- For a larger feature, open an issue first so the proposed workflow and scope can be discussed.
- Do not include repository credentials, private Git output, or customer data in issues, screenshots, or test fixtures.

## Build and test

Gitang builds for the current architecture on Intel and Apple Silicon Macs running macOS 14 or later. Install Xcode or Apple's Command Line Tools with Swift, and Git. From the repository root:

```sh
./build-app.sh
./Tools/test-status-refresh.sh
./Tools/test-branch-switch.sh
./Tools/test-merge-message.sh
./Tools/test-working-file-actions.sh
```

The checks create disposable repositories. Test destructive Git behavior only in disposable repositories, never in a working project.

## Prepare a Homebrew release

1. Set the release version in `CFBundleShortVersionString` in `build-app.sh`. Run the checks above.
2. Run `python3 Tools/package-source.py` with Python 3.9 or later. It packages the Swift sources, build script, package manifest, icon, and license and prints the SHA-256 digest.
3. Attach the resulting `dist/gitang-<version>.tar.gz` to the matching GitHub release tagged `v<version>`. The formula uses this exact file. GitHub’s automatic source archive has a different checksum.
4. In the separate `manocode-works/homebrew-tap` repository, set the URL and SHA-256 in `Formula/gitang.rb` to match the uploaded asset. Publish the formula once the asset is accessible.
5. On a clean Mac, run `brew install manocode-works/tap/gitang`, `brew test manocode-works/tap/gitang`, and `gitang`.

Homebrew runs `./build-app.sh --homebrew` for an optimized local build. The optional `--release` mode produces a universal ZIP with both arm64 and x86_64 executables. Verify both architectures with `lipo -archs Gitang.app/Contents/MacOS/Gitang` after extracting the ZIP.

## Pull requests

- Keep changes focused and explain the user-visible behavior and any risks.
- Include the commands you ran to verify the change. Add a test when the change affects Git operations or history parsing.
- Preserve the native macOS interface and the command log's visibility into Git operations.
- Use original code and assets. Identify any third-party material and its license before adding it.
