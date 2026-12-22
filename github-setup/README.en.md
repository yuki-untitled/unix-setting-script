# GitHub Setup — Register your Git user information and create an SSH key for GitHub

[日本語](./README.md) | English

> This is a translation of the Japanese [README.md](./README.md). If the two differ, the Japanese version is authoritative.

## Issue

None (no issue created)

## Purpose (Why)

Every time you set up a new development environment on WSL2, registering your Git user name and email address and creating an SSH key for GitHub by hand takes time. This script does both in one run and shows the public key so that you can copy it straight into GitHub. No password or access token is written to any file.

## What It Does (What)

### Usage

1. Make `github.sh` executable and run it.
   ```bash
   chmod +x github.sh
   ./github.sh
   ```
2. Enter your GitHub user name and email address as prompted.
3. Copy the public key shown at the end (one line starting with `ssh-ed25519 ...`), from the first character to the email address at the end.
4. Open the [GitHub SSH key settings page](https://github.com/settings/keys) in a browser, press **New SSH key**, and register it as follows.
   * **Title**: any name (for example `wsl2-ubuntu`)
   * **Key type**: `Authentication Key` (the default)
   * **Key**: the public key you copied
5. From then on, use the SSH URL instead of the HTTPS URL for `git clone`, `git push` and so on. You can talk to GitHub without entering a password.

### Settings Changed

| Target | Change |
|:---|:---|
| Git global settings | Sets `user.name` and `user.email` to the values entered |
| `~/.ssh/id_ed25519` (and `.pub`) | If missing, creates an ed25519 key without a passphrase, with the email address as its comment. `~/.ssh` is made readable and writable only by you (700) |

* If `~/.ssh/id_ed25519` already exists, no new key is created and the existing key is used. If only the public key (`.pub`) is missing, it is recreated from the private key.
* Nothing is written to shell configuration files (such as `.bashrc`).

## Acceptance Criteria

1. **Run it**: it asks for the GitHub user name and then the email address.
2. **Press `Enter` without input**: it asks the same question again.
3. **End the input partway (`Ctrl-D`)**: it shows that it was aborted and exits (exit code 1), without changing the Git settings or the SSH key.
4. **Enter both**: `user.name` and `user.email` in the Git global settings become the values entered.
5. **Run without `~/.ssh/id_ed25519`**: an ed25519 key without a passphrase is created, and the comment of the public key is the email address entered.
6. **Run with `~/.ssh/id_ed25519` present**: the key is not recreated, and it shows that the existing key is used.
7. **Run with `~/.ssh/id_ed25519` present but `~/.ssh/id_ed25519.pub` missing**: the public key is recreated from the private key, and it says so. The private key is not changed.
8. **Run to the end**: it shows the public key (the content of `~/.ssh/id_ed25519.pub`) and how to register it on GitHub.

## Constraints and Related Features

* The messages are available in Japanese and English ([Display Language](../README.en.md#display-language-japanese--english)). Screen text quoted in the acceptance criteria is what is shown in English.
* The key has no passphrase. This assumes that nobody else can read the key file.
* The public key is registered on GitHub by hand in a browser (the script does not access GitHub).
* The acceptance criteria are checked automatically by `.github/tests/run-tests.sh` (run by GitHub Actions on every push and pull request).

## Change History

* 2026-12-22: Unified the spec format across the repository into Why / What / acceptance criteria.
* 2026-12-22: Added Japanese and English messages so that people outside Japan can use the script, and added the English README (`README.en.md`).
* 2026-12-22: Pressing `Ctrl-D` partway through the input repeated the same question forever, so the script now aborts and exits (acceptance criterion 3).
* 2026-12-22: With a private key but no public key, the script ended with an error when showing the key, so the public key is now recreated from the private key (acceptance criterion 7).
