# unix-setting-script

[日本語](./README.md) | English

> This is a translation of the Japanese [README.md](./README.md). If the two differ, the Japanese version is authoritative.

Shell scripts that automate setting up a development environment on WSL2 (Ubuntu and others), switching proxy settings, and configuring GitHub. They aim to cut the manual work needed every time you build an environment, so that you can set up Linux quickly.

## 🛠 Tools

Each tool has its own folder with its own spec (`README.en.md`). See the README in each folder for details and cautions.

| Folder | What it does | Admin rights (sudo) |
|:---|:---|:---:|
| [**`github-setup`**](./github-setup/README.en.md) | Registers your Git user name and email address and creates an SSH key (ed25519) for GitHub. | Not required |
| [**`proxy-auto-settings`**](./proxy-auto-settings/README.en.md) | Detects the connected network when a terminal opens, and applies or removes the proxy settings automatically. | Partly required |

## 🚀 How to Use

1. Open the folder of the tool you want (if you do not use git, get it from "Release ZIPs" below).
2. Run and install the scripts as described in the folder's README.

## Display Language (Japanese / English)

The messages of every script are available in Japanese and English, so that people outside Japan can use them too.

* **Default**: Japanese if the locale (the first one set among `LC_ALL`, `LC_MESSAGES` and `LANG`) starts with `ja`, otherwise English.
* **Choose with an argument**: run with `--lang ja` or `--lang en` (for scripts loaded with `source`, `source <file> --lang en`) to use that language. Values other than `ja` and `en` are ignored and the default applies.
* **What the language does not change**: the settings written, the files created, and the items you enter are the same in both languages.

### Acceptance Criteria

1. **Run without arguments with the locale `ja_JP.UTF-8`**: messages are in Japanese.
2. **Run without arguments with a locale such as `C.UTF-8` or `en_US.UTF-8`**: messages are in English.
3. **Run with `--lang en`**: messages are in English regardless of the locale. With `--lang ja`, they are in Japanese.
4. **Run with a value other than `ja` or `en`, such as `--lang fr`, or with no value after `--lang`**: messages use the same default language as in 1 and 2.
5. **Do the same operation in Japanese and in English**: the changes to settings and files are the same.

## Release ZIPs (GitHub Releases)

So that each tool can be obtained separately without git, and so that you can tell which version is installed where, ZIPs are published on GitHub Releases for each version.

### Contents

| ZIP | Contents |
|:---|:---|
| `<folder>-<version>.zip` (one per tool) | The tool's folder (scripts, `README.md`, `README.en.md`; for `proxy-auto-settings` also `proxy.env`) and `LICENSE` |
| `unix-setting-script-<version>.zip` (all-in-one) | All tool folders, `README.md` and this file (`README.en.md`), and `LICENSE`. Development files such as `.github` are not included |

* The files in the ZIPs are byte-for-byte the same as those stored in the repository, and `.sh` files keep their executable permission (when extracted with `unzip`).

### Creating a Release (for maintainers)

Pushing a tag in the form `vX.Y.Z` makes GitHub Actions (`.github/workflows/release.yml`) build the ZIPs and release notes and publish the release.

```
git tag v1.0.0
git push origin v1.0.0
```

* **Versioning**: bump X for changes that break the previous way of use, such as changed setup steps or changed settings written; Y for new tools or features; Z for bug fixes.
* **Release notes**: in both Japanese and English, the list of files (each tool's description is taken from line 1 of `README.md` / `README.en.md` in its folder) and how to use them, followed by the commits since the previous tag (all commits for the first release).

### Acceptance Criteria

1. **Push a tag in the form `vX.Y.Z`**: a release titled with the tag name is created, with the per-tool ZIPs, the all-in-one ZIP and release notes.
2. **Extract a per-tool ZIP**: it contains only `<folder>/` and `LICENSE`.
3. **Extract the all-in-one ZIP**: `unix-setting-script-<version>/` contains the tool folders, `README.md`, `README.en.md` and `LICENSE`, and does not contain `.github`, `.gitignore` or `.gitattributes`.
4. **The `.sh` files in the ZIPs**: match, byte for byte, what is stored in the repository at the tag, and are executable when extracted with `unzip`.
5. **Push a tag not in the form `vX.Y.Z` (`v1.0`, `v1.0.0-rc1`, and so on)**: no release is created, and the workflow fails.
6. **A release for the same tag already exists**: it is not recreated, and the workflow fails.
7. **A tool folder has no `README.md` or `README.en.md` at the tag**: no release is created, and the workflow fails.

## 🛠 Development Rules

* Save `.sh` files as UTF-8 (without BOM) with LF line endings, and make line 1 `#!/bin/bash`. If CR characters get mixed in, bash cannot read the commands correctly. `.gitattributes` fixes them to LF.
* Define every string shown on screen in the message function of each script (`msg` and others), as both `ja:key` and `en:key`. The number of places where values are inserted (`%s`) must be the same in Japanese and English.
* Processing used by several scripts (`init_lang`, `load_env`, `urlencode`, `build_url`, `in_proxy_network`) is placed in each script with the same body (`proxy_user.sh` adds the prefix `__proxy_` to the names), so that each script can be distributed and used as a single file. When you change it, change every copy the same way.
* The English README (`README.en.md`) is a translation of the Japanese one. If they differ, the Japanese version is authoritative. When you change the Japanese version, update the English version in the same commit.
* Line 1 of each README has the form `# Name — summary` (the summary is used in the release notes; the top-level README is excluded).
* On every push and pull request, GitHub Actions (`.github/workflows/lint.yml`) checks the following and fails if any check fails.
  * ShellCheck reports no warnings.
  * No BOM, no CR characters, valid UTF-8, and line 1 is `#!/bin/bash`.
  * The same keys are defined for `ja` and `en`, the number of `%s` is the same, every key used is defined, and every key defined is used.
  * The body of processing placed in several scripts (including the comment right before it) is the same in every copy.
  * All tests that check each tool's acceptance criteria (`.github/tests/run-tests.sh`) pass. The tests run inside a temporary folder and do not change system files.

## 📝 License

This project is released under the [MIT License](./LICENSE).
