# Proxy Auto Settings — Switch WSL2 proxy settings automatically to match the connected network

[日本語](./README.md) | English

> This is a translation of the Japanese [README.md](./README.md). If the two differ, the Japanese version is authoritative.

## Issue

None (no issue created)

## Purpose (Why)

On a campus or corporate LAN you cannot reach the outside without going through a proxy, while on networks such as your home network the proxy setting prevents connections. Switching by hand every time you open a WSL2 terminal takes time, and if you forget, `apt`, `git`, `curl` and others fail. These scripts detect the connected network when a terminal opens and apply or remove the proxy settings automatically.

## What It Does (What)

### Files

| File | Role |
|:---|:---|
| `proxy.env` | Settings file with the proxy connection information (user name, password, host, port, and the domain used for detection) |
| `proxy_user.sh` | Switches the settings of the user who runs it (environment variables, `~/.curlrc`, Git). Used with `source` from `.bashrc` |
| `proxy_system.sh` | Switches system-wide settings (`/etc/environment`, `apt`, `wget`). Run with `sudo` |

### How Detection Works

If any of the domains on the `search` line of `/etc/resolv.conf`, which WSL2 generates, equals `PROXY_DNS` in `proxy.env`, the network is treated as a proxy network and the settings are **applied**; otherwise they are **removed**.

* Upper and lower case and a trailing `.` are not distinguished (`CORP.EXAMPLE.JP.` matches `corp.example.jp`).
* A partial match of a domain is not treated as a proxy network (with `PROXY_DNS="corp.example.jp"`, the settings are removed for `xcorp.example.jp` and `corp.example.jp.other`). This prevents the proxy from being applied by mistake on another network.

### Settings Switched

| Target | When applying | When removing |
|:---|:---|:---|
| Environment variables `http_proxy` `https_proxy` `ftp_proxy` (and the 3 upper-case ones) | Set to the proxy URL | Removed |
| `~/.curlrc` | Writes a `proxy = "<URL>"` line and makes the file readable and writable only by you (600) | Removes the lines starting with `proxy = "` written by this script and the lines starting with `proxy-user = "` written by the first version. Other lines are kept |
| Git global settings (only if `git` is installed) | Sets `http.proxy` | Removes `http.proxy`, and `https.proxy` set by earlier versions |
| `/etc/environment` | Writes lines for the 6 environment variables above in the form `name="<URL>"` | Removes lines starting with `http_proxy="`, `https_proxy="` or `ftp_proxy="` (case-insensitive). Other lines are kept |
| `/etc/apt/apt.conf.d/99proxy` | Writes the http / https proxy for `apt` | Deletes the file |
| `/etc/wgetrc` (only if it exists) | Writes 3 lines such as `http_proxy = <URL>` | Removes lines starting with `http_proxy = `, `https_proxy = ` or `ftp_proxy = `. Other lines are kept |

* The proxy URL is `http://<user>:<password>@<host>:<port>/`. If `PROXY_USER` is empty, it is `http://<host>:<port>/` without authentication.
* Symbols in the user name and password (`@`, `:`, spaces and others) are converted into a form usable in URLs (percent-encoding).
* When applying, the settings written last time are removed first, so lines are never duplicated no matter how often it runs.

### Writing `proxy.env`

```text
PROXY_USER="user name"
PROXY_PASS="password"
PROXY_HOST="proxy host name"
PROXY_PORT="port number"
PROXY_DNS="domain used for detection (shown on the search line on the campus or corporate LAN)"
```

* Write one `KEY="value"` per line. Values are read as they are; symbols such as `$` are not expanded. `proxy.env` is never run as a shell script.
* For a proxy that needs no authentication, set `PROXY_USER=""`.
* Because it contains a password, make it readable only by you with `chmod 600 ~/proxy.env`.

### Setup

1. Get the scripts: `git clone` the repository, or extract `proxy-auto-settings-<version>.zip` from [Releases](../../../releases). Run the following commands in the `proxy-auto-settings/` folder you got.
2. Put `proxy.env` in your home directory (without overwriting an existing one), edit it for your environment, and restrict its permissions.
   ```bash
   [ -f ~/proxy.env ] || cp proxy.env ~/proxy.env
   vim ~/proxy.env
   chmod 600 ~/proxy.env
   ```
3. Put the scripts in `/usr/local/bin/proxy/`. `install` creates the folder if it is missing (`-D`) and copies the files and sets the executable permission (`-m 755`) in one step.
   ```bash
   sudo install -D -m 755 proxy_user.sh   /usr/local/bin/proxy/user
   sudo install -D -m 755 proxy_system.sh /usr/local/bin/proxy/system
   ```
4. So that you are not asked for a password every time a terminal opens, allow only `proxy_system.sh` to run with `sudo` without a password. Instead of `/etc/sudoers` itself, a dedicated file `/etc/sudoers.d/proxy-auto-settings` is used (deleting it undoes the setting). A mistake in sudoers makes `sudo` unusable, so the syntax is checked with `visudo -cf` before the file is put in place.
   ```bash
   tmp=$(mktemp)
   echo "$(whoami) ALL=(root) NOPASSWD: /usr/local/bin/proxy/system" > "$tmp"
   sudo visudo -cf "$tmp" && sudo install -m 440 "$tmp" /etc/sudoers.d/proxy-auto-settings
   rm -f "$tmp"
   ```
5. Add lines at the end of `~/.bashrc` that run the scripts when a terminal opens. If the `# Proxy Auto Settings` line already exists, nothing is added, so running it again never duplicates the lines.
   ```bash
   grep -q '# Proxy Auto Settings' ~/.bashrc || cat >> ~/.bashrc <<'EOF'

   # Proxy Auto Settings
   [ -f /usr/local/bin/proxy/user ] && source /usr/local/bin/proxy/user
   [ -f /usr/local/bin/proxy/system ] && sudo /usr/local/bin/proxy/system
   EOF
   ```
6. From the next time you open a terminal (or run `source ~/.bashrc`), the settings switch automatically.

### Updating

When a new version is released, replace only the 2 scripts in `/usr/local/bin/proxy/`. Their location and file names do not change, so the `~/proxy.env`, `~/.bashrc` and `sudoers` settings keep working as they are.

1. Get the new version: `git pull` if you cloned the repository, otherwise extract `proxy-auto-settings-<version>.zip` from [Releases](../../../releases).
2. In the folder you got (`proxy-auto-settings/`), run the same commands as in step 3 of Setup to replace the scripts.
   ```bash
   sudo install -D -m 755 proxy_user.sh   /usr/local/bin/proxy/user
   sudo install -D -m 755 proxy_system.sh /usr/local/bin/proxy/system
   ```
3. Check that they were replaced (no output means the contents are the same).
   ```bash
   diff proxy_user.sh   /usr/local/bin/proxy/user
   diff proxy_system.sh /usr/local/bin/proxy/system
   ```
4. Open a new terminal or run `source ~/.bashrc`, and the new version switches the settings.

* Some versions change how `proxy.env` is written. Before updating, read "Change History" and fix `~/proxy.env` if needed.

## Acceptance Criteria

### `proxy_user.sh` (loaded with `source`)

1. **Load it on a network where one of the domains on the `search` line equals `PROXY_DNS`**: the proxy URL is set in the 6 environment variables, `~/.curlrc` and Git's `http.proxy`, and "Set user proxy settings" is shown in red. The permissions of `~/.curlrc` become 600.
2. **Load it on a network where none of the domains on the `search` line equals `PROXY_DNS`**: the 6 environment variables are removed, the `proxy = "` and `proxy-user = "` lines of `~/.curlrc` and Git's `http.proxy` and `https.proxy` are removed, and "Unset user proxy settings" is shown in cyan.
3. **Load it again in the state of 1**: `~/.curlrc` still has a single `proxy` line.
4. **The `search` line is `CORP.EXAMPLE.JP.` and `PROXY_DNS="corp.example.jp"`**: the settings are applied, as in 1.
5. **The `search` line is `xcorp.example.jp corp.example.jp.other` and `PROXY_DNS="corp.example.jp"`**: the settings are removed, as in 2.
6. **`~/.curlrc` has lines you wrote yourself (such as `proxy-insecure`)**: those lines remain whether the settings are applied or removed.
7. **`git` is not installed**: no error is shown, and the settings other than Git are switched.
8. **`PROXY_USER` is empty**: the URL contains no credentials.
9. **The user name or password contains `@`, `:` or a space**: the URL is set with those characters percent-encoded.
10. **`~/proxy.env` does not exist**: a warning is shown in yellow, and no setting is changed.
11. **Any of `PROXY_HOST`, `PROXY_PORT` or `PROXY_DNS` is empty**: a warning is shown in yellow, and no setting is changed.
12. **The shell after loading**: apart from the proxy environment variables, no variables such as `PROXY_PASS` and no functions of this script remain.

### `proxy_system.sh` (run with `sudo`)

1. **Run on a network where one of the domains on the `search` line equals `PROXY_DNS`**: lines for the 6 environment variables are written to `/etc/environment`, the `apt` setting to `/etc/apt/apt.conf.d/99proxy`, and, if `/etc/wgetrc` exists, its 3 lines; "Set system proxy settings" is shown in red.
2. **Run on a network where none of the domains on the `search` line equals `PROXY_DNS`**: the lines written in 1 and `99proxy` are removed, and "Unset system proxy settings" is shown in cyan.
3. **Run again in the state of 1**: the proxy lines in each file are not duplicated.
4. **`/etc/environment` or `/etc/wgetrc` has lines in a different form from what this script writes (such as `http_proxy=mine` or `https_proxy=mine`)**: those lines remain whether the settings are applied or removed.
5. **Run without `sudo`**: an error is shown and it exits (exit code 1) without changing anything.
6. **`~/proxy.env` (of the user who ran `sudo`) does not exist**: an error is shown and it exits (exit code 1) without changing anything.
7. **`PROXY_HOST` or `PROXY_DNS` contains characters other than letters, digits, `.` and `-`, `PROXY_PORT` contains non-digits, or any of them is empty**: an error is shown and it exits (exit code 1) without changing anything.
8. **`proxy.env` contains a command such as `$(...)`**: the command is not run (for both scripts).

## Constraints and Related Features

* The messages are available in Japanese and English ([Display Language](../README.en.md#display-language-japanese--english)). Screen text quoted in the acceptance criteria is what is shown in English. To choose the language from `.bashrc`, write for example `source /usr/local/bin/proxy/user --lang en` or `sudo /usr/local/bin/proxy/system --lang en`.
* Assumes an environment where WSL2 generates `/etc/resolv.conf`. If `/etc/resolv.conf` cannot be read, the network is treated as not being a proxy network (the settings are removed).
* The acceptance criteria are checked automatically by `.github/tests/run-tests.sh` (run by GitHub Actions on every push and pull request).
* Detection runs only once, when a terminal opens. If you connect to another network while it is open, that terminal's settings do not change.
* Changes to `/etc/environment` take effect in shells started from the next login.
* Running `proxy_system.sh` without a password requires the `sudoers` setting in step 4 of the setup.

## Change History

* 2026-12-22: Unified the spec format across the repository into Why / What / acceptance criteria.
* 2026-12-22: Added Japanese and English messages so that people outside Japan can use the scripts, and added the English README (`README.en.md`).
* 2026-12-22: Detection used a substring match, so the proxy was also applied on other domains containing `PROXY_DNS` (such as `xcorp.example.jp`). It now matches whole domains on the `search` line (How Detection Works; `proxy_user.sh` acceptance criteria 4 and 5).
* 2026-12-22: Removing the settings also deleted lines you wrote yourself in `~/.curlrc`, `/etc/environment` and `/etc/wgetrc` (such as `proxy-insecure`), so only lines in the form this script writes are now removed (`proxy_user.sh` acceptance criterion 6, `proxy_system.sh` acceptance criterion 4).
* 2026-12-22: Editing `sudoers` and `~/.bashrc` by hand easily led to typos and duplicates, so these steps now write them with commands (Setup steps 4 and 5). The `sudoers` rule is placed in a dedicated file in `/etc/sudoers.d/`.
* 2026-12-22: There was no procedure for moving an existing setup to a new version of the scripts, so "Updating" was added. The script installation in Setup now uses the same 2 `install` lines as updating.
* 2026-12-22: Without `git`, an error was shown every time a terminal opened, so the Git setting is now skipped (`proxy_user.sh` acceptance criterion 7).
