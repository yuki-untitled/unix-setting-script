# Proxy Auto Settings — 接続中のネットワークに合わせた、WSL2 のプロキシ設定の自動切り替え

日本語 | [English](./README.en.md)

## Issue

なし（Issue 未作成）

## 目的（Why）

学内・社内 LAN ではプロキシを通さないと外部に接続できず、自宅などのネットワークではプロキシがあると接続できない。WSL2 のターミナルを開くたびに手で切り替えるのは手間がかかり、切り替えを忘れると `apt`・`git`・`curl` などが失敗する。ターミナルを開いたときに接続中のネットワークを判別し、プロキシ設定を自動で適用・解除する。

## 実現内容（What）

### 構成ファイル

| ファイル | 役割 |
|:---|:---|
| `proxy.env` | プロキシの接続情報（ユーザー名・パスワード・ホスト・ポート・判別用のドメイン）を書く設定ファイル |
| `proxy_user.sh` | 実行したユーザーの設定（環境変数・`~/.curlrc`・Git）を切り替える。`.bashrc` から `source` して使う |
| `proxy_system.sh` | OS 全体の設定（`/etc/environment`・`apt`・`wget`）を切り替える。`sudo` で実行する |

### 自動判別の仕組み

WSL2 が作る `/etc/resolv.conf` の `search` 行に並ぶドメインのどれかが、`proxy.env` の `PROXY_DNS` と一致すればプロキシ環境と判定して設定を**適用**し、一致しなければ設定を**解除**する。

* 大文字・小文字と、末尾の `.` は区別しない（`CORP.EXAMPLE.JP.` は `corp.example.jp` と一致する）。
* ドメインの一部だけが一致しても、プロキシ環境とは判定しない（`PROXY_DNS="corp.example.jp"` のとき、`xcorp.example.jp` や `corp.example.jp.other` では解除する）。別のネットワークで誤ってプロキシを適用しないため。

### 切り替える設定

| 対象 | 適用するとき | 解除するとき |
|:---|:---|:---|
| 環境変数 `http_proxy` `https_proxy` `ftp_proxy`（と大文字の 3 つ） | プロキシの URL を設定する | 削除する |
| `~/.curlrc` | `proxy = "<URL>"` の行を書き、本人だけが読み書きできる権限（600）にする | このスクリプトが書いた `proxy = "` で始まる行と、最初の版が書いていた `proxy-user = "` で始まる行を削除する。ほかの行は残す |
| Git のグローバル設定（`git` がある場合だけ） | `http.proxy` を設定する | `http.proxy` と、以前の版が設定していた `https.proxy` を削除する |
| `/etc/environment` | 上の 6 つの環境変数の行を `名前="<URL>"` の形で書く | `http_proxy="`・`https_proxy="`・`ftp_proxy="`（大文字・小文字を区別しない）で始まる行を削除する。ほかの行は残す |
| `/etc/apt/apt.conf.d/99proxy` | `apt` の http / https のプロキシを書く | ファイルを削除する |
| `/etc/wgetrc`（ある場合だけ） | `http_proxy = <URL>` など 3 行を書く | `http_proxy = `・`https_proxy = `・`ftp_proxy = ` で始まる行を削除する。ほかの行は残す |

* プロキシの URL は `http://<ユーザー名>:<パスワード>@<ホスト>:<ポート>/`。`PROXY_USER` が空なら、認証なしの `http://<ホスト>:<ポート>/` にする。
* ユーザー名とパスワードに含まれる記号（`@`・`:`・空白など）は、URL で使える形（パーセントエンコード）に変換する。
* 適用するときは、前回書いた設定を消してから書くので、何度実行しても行が重複しない。

### `proxy.env` の書き方

```text
PROXY_USER="ユーザー名"
PROXY_PASS="パスワード"
PROXY_HOST="プロキシのホスト名"
PROXY_PORT="ポート番号"
PROXY_DNS="判別に使うドメイン（学内・社内 LAN の search 行に出るもの）"
```

* `KEY="値"` の形で 1 行に 1 つ書く。値はそのまま読み取り、`$` などの記号も展開しない。`proxy.env` をシェルスクリプトとして実行することはない。
* 認証が不要なプロキシなら、`PROXY_USER=""` にする。
* パスワードを含むため、`chmod 600 ~/proxy.env` で本人だけが読めるようにしておく。

### 設定手順

1. スクリプトを入手する。リポジトリを `git clone` するか、[Releases](../../../releases) の `proxy-auto-settings-<バージョン>.zip` を展開する。以降のコマンドは、入手した `proxy-auto-settings/` フォルダで実行する。
2. `proxy.env` をホームディレクトリに置き（すでにあれば上書きしない）、使う環境に合わせて書き換えて、権限を絞る。
   ```bash
   [ -f ~/proxy.env ] || cp proxy.env ~/proxy.env
   vim ~/proxy.env
   chmod 600 ~/proxy.env
   ```
3. スクリプトを `/usr/local/bin/proxy/` に置く。`install` は、フォルダが無ければ作り（`-D`）、コピーと実行権限の設定（`-m 755`）を一度に行う。
   ```bash
   sudo install -D -m 755 proxy_user.sh   /usr/local/bin/proxy/user
   sudo install -D -m 755 proxy_system.sh /usr/local/bin/proxy/system
   ```
4. ターミナルを開くたびにパスワードを聞かれないよう、`proxy_system.sh` だけをパスワードなしの `sudo` で実行できるようにする。`/etc/sudoers` 本体ではなく、専用のファイル `/etc/sudoers.d/proxy-auto-settings` を置く（消せば元に戻る）。書き間違いがあると `sudo` が使えなくなるため、`visudo -cf` で文法を確かめてから置く。
   ```bash
   tmp=$(mktemp)
   echo "$(whoami) ALL=(root) NOPASSWD: /usr/local/bin/proxy/system" > "$tmp"
   sudo visudo -cf "$tmp" && sudo install -m 440 "$tmp" /etc/sudoers.d/proxy-auto-settings
   rm -f "$tmp"
   ```
5. `~/.bashrc` の末尾に、ターミナルを開いたときにスクリプトを実行する行を足す。`# Proxy Auto Settings` の行がすでにあれば何もしないので、何度実行しても重複しない。
   ```bash
   grep -q '# Proxy Auto Settings' ~/.bashrc || cat >> ~/.bashrc <<'EOF'

   # Proxy Auto Settings
   [ -f /usr/local/bin/proxy/user ] && source /usr/local/bin/proxy/user
   [ -f /usr/local/bin/proxy/system ] && sudo /usr/local/bin/proxy/system
   EOF
   ```
6. 次にターミナルを開いたとき（または `source ~/.bashrc` を実行したとき）から、自動で切り替わる。

### 更新手順

新しい版が出たら、`/usr/local/bin/proxy/` のスクリプト 2 本だけを差し替える。置き場所とファイル名は変わらないので、`~/proxy.env`・`~/.bashrc`・`sudoers` の設定はそのまま使える。

1. 新しい版を入手する。リポジトリを clone している場合は `git pull`、そうでなければ [Releases](../../../releases) の `proxy-auto-settings-<バージョン>.zip` を展開する。
2. 入手したフォルダ（`proxy-auto-settings/`）で、設定手順 3 と同じコマンドを実行して、スクリプトを差し替える。
   ```bash
   sudo install -D -m 755 proxy_user.sh   /usr/local/bin/proxy/user
   sudo install -D -m 755 proxy_system.sh /usr/local/bin/proxy/system
   ```
3. 差し替わったことを確かめる（何も表示されなければ同じ内容）。
   ```bash
   diff proxy_user.sh   /usr/local/bin/proxy/user
   diff proxy_system.sh /usr/local/bin/proxy/system
   ```
4. 新しいターミナルを開くか、`source ~/.bashrc` を実行すると、新しい版で切り替わる。

* 版によっては `proxy.env` の書き方が変わる。更新の前に「変更理由」を見て、必要なら `~/proxy.env` を直す。

## 受入基準

### `proxy_user.sh`（`source` で読み込む）

1. **`search` 行のドメインのどれかが `PROXY_DNS` と一致するネットワークで読み込む**：6 つの環境変数・`~/.curlrc`・Git の `http.proxy` にプロキシの URL を設定し、赤字で「ユーザーのプロキシ設定を適用」と表示する。`~/.curlrc` の権限は 600 になる。
2. **`search` 行のどのドメインも `PROXY_DNS` と一致しないネットワークで読み込む**：6 つの環境変数を削除し、`~/.curlrc` の `proxy = "`・`proxy-user = "` の行と Git の `http.proxy`・`https.proxy` を削除して、水色で「ユーザーのプロキシ設定を解除」と表示する。
3. **1 の状態で、もう一度読み込む**：`~/.curlrc` の `proxy` の行は 1 行のまま。
4. **`search` 行が `CORP.EXAMPLE.JP.` で、`PROXY_DNS="corp.example.jp"`**：1 と同じく適用する。
5. **`search` 行が `xcorp.example.jp corp.example.jp.other` で、`PROXY_DNS="corp.example.jp"`**：2 と同じく解除する。
6. **`~/.curlrc` に自分で書いた行（`proxy-insecure` など）がある**：適用しても解除しても、その行は残る。
7. **`git` がインストールされていない**：エラーを出さずに、Git 以外の設定を切り替える。
8. **`PROXY_USER` が空**：URL に認証情報を含めない。
9. **ユーザー名かパスワードに `@`・`:`・空白を含む**：その文字をパーセントエンコードした URL を設定する。
10. **`~/proxy.env` が無い**：黄色で警告を表示し、設定を何も変えない。
11. **`PROXY_HOST`・`PROXY_PORT`・`PROXY_DNS` のどれかが空**：黄色で警告を表示し、設定を何も変えない。
12. **読み込んだ後のシェル**：プロキシの環境変数のほかに、`PROXY_PASS` などの変数や、このスクリプトの関数が残っていない。

### `proxy_system.sh`（`sudo` で実行する）

1. **`search` 行のドメインのどれかが `PROXY_DNS` と一致するネットワークで実行**：`/etc/environment` に 6 つの環境変数の行、`/etc/apt/apt.conf.d/99proxy` に `apt` の設定を書き、`/etc/wgetrc` があればその 3 行を書いて、赤字で「システムのプロキシ設定を適用」と表示する。
2. **`search` 行のどのドメインも `PROXY_DNS` と一致しないネットワークで実行**：1 で書いた行と `99proxy` を削除し、水色で「システムのプロキシ設定を解除」と表示する。
3. **1 の状態で、もう一度実行**：各ファイルのプロキシの行は重複しない。
4. **`/etc/environment` や `/etc/wgetrc` に、このスクリプトが書く形と違う行（`http_proxy=mine`・`https_proxy=mine` など）がある**：適用しても解除しても、その行は残る。
5. **`sudo` を付けずに実行**：エラーを表示して終了し（終了コード 1）、何も変えない。
6. **`~/proxy.env`（`sudo` を実行したユーザーのもの）が無い**：エラーを表示して終了し（終了コード 1）、何も変えない。
7. **`PROXY_HOST`・`PROXY_DNS` に英数字・`.`・`-` 以外がある、`PROXY_PORT` に数字以外がある、またはどれかが空**：エラーを表示して終了し（終了コード 1）、何も変えない。
8. **`proxy.env` に `$(...)` などのコマンドを書く**：そのコマンドは実行されない（両方のスクリプトとも）。

## 制約・関連機能

* 画面は日本語と英語に対応する（[表示言語](../README.md#表示言語日本語--english)）。受入基準に書いた画面の文言は、日本語で表示したときのもの。`.bashrc` から言語を指定する場合は、`source /usr/local/bin/proxy/user --lang en` や `sudo /usr/local/bin/proxy/system --lang en` のように書く。
* WSL2 が `/etc/resolv.conf` を作る環境が前提。`/etc/resolv.conf` が読めないときは、プロキシ環境ではないと判定する（解除する）。
* 受入基準は、`.github/tests/run-tests.sh` で自動で確かめる（Push と Pull Request のたびに GitHub Actions で実行する）。
* 判別はターミナルを開いたときに 1 回だけ行う。開いたまま別のネットワークにつないでも、そのターミナルの設定は変わらない。
* `/etc/environment` の変更は、次にログインしたシェルから反映される。
* `proxy_system.sh` をパスワードなしで実行するには、設定手順 4 の `sudoers` の設定が必要。

## 変更理由

* 2026-12-22：仕様の書式をリポジトリ内で統一し、Why / What / 受入基準の形にした。
* 2026-12-22：日本以外の利用者も使えるよう、画面を日本語と英語に対応させ、英語版の README（`README.en.md`）を追加した。
* 2026-12-22：判別が部分一致だったため、`PROXY_DNS` を含む別のドメイン（`xcorp.example.jp` など）でもプロキシを適用していた。`search` 行のドメイン単位の一致に変えた（自動判別の仕組み、`proxy_user.sh` の受入基準 4・5）。
* 2026-12-22：解除のときに、自分で書いた `~/.curlrc`・`/etc/environment`・`/etc/wgetrc` の行（`proxy-insecure` など）まで消していたため、このスクリプトが書く形の行だけを消すようにした（`proxy_user.sh` の受入基準 6、`proxy_system.sh` の受入基準 4）。
* 2026-12-22：`sudoers` と `~/.bashrc` を手で編集する手順は、書き間違いや重複が起きやすいため、コマンドで書き込む手順に変えた（設定手順 4・5）。`sudoers` は `/etc/sudoers.d/` の専用ファイルに置く。
* 2026-12-22：すでに設定した環境でスクリプトを新しい版にする手順が無かったため、「更新手順」を追加した。あわせて、設定手順のスクリプトの配置を、更新と同じ `install` の 2 行にそろえた。
* 2026-12-22：`git` が無い環境では、ターミナルを開くたびにエラーが出ていたため、Git の設定を飛ばすようにした（`proxy_user.sh` の受入基準 7）。
