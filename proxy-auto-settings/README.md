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

WSL2 が作る `/etc/resolv.conf` の `search` 行に、`proxy.env` の `PROXY_DNS` の文字列が含まれていればプロキシ環境と判定して設定を**適用**し、含まれていなければ設定を**解除**する。

### 切り替える設定

| 対象 | 適用するとき | 解除するとき |
|:---|:---|:---|
| 環境変数 `http_proxy` `https_proxy` `ftp_proxy`（と大文字の 3 つ） | プロキシの URL を設定する | 削除する |
| `~/.curlrc` | `proxy = "<URL>"` の行を書き、本人だけが読み書きできる権限（600）にする | `proxy` で始まる行を削除する |
| Git のグローバル設定 | `http.proxy` を設定する | `http.proxy` と、以前の版が設定していた `https.proxy` を削除する |
| `/etc/environment` | 上の 6 つの環境変数の行を書く | その行を削除する |
| `/etc/apt/apt.conf.d/99proxy` | `apt` の http / https のプロキシを書く | ファイルを削除する |
| `/etc/wgetrc`（ある場合だけ） | `http_proxy` `https_proxy` `ftp_proxy` の行を書く | その行を削除する |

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

1. `proxy.env`・`proxy_user.sh`・`proxy_system.sh` を、ホームディレクトリ `~` に置く。
2. `~/proxy.env` を、使う環境に合わせて書き換え、権限を絞る。
   ```bash
   vim ~/proxy.env
   chmod 600 ~/proxy.env
   ```
3. スクリプトを `/usr/local/bin/proxy/` に置き、実行権限を付ける。
   ```bash
   sudo mkdir -p /usr/local/bin/proxy
   sudo cp ~/proxy_user.sh /usr/local/bin/proxy/user
   sudo cp ~/proxy_system.sh /usr/local/bin/proxy/system
   sudo chmod +x /usr/local/bin/proxy/user /usr/local/bin/proxy/system
   ```
4. ターミナルを開くたびにパスワードを聞かれないよう、`sudo visudo` で末尾に次の行を足す（`ユーザー名` は `whoami` で表示される名前に置き換える）。
   ```text
   # Proxy Auto Settings
   ユーザー名 ALL=(root) NOPASSWD: /usr/local/bin/proxy/system
   ```
5. `~/.bashrc` の末尾に次の行を足す。
   ```text
   # Proxy Auto Settings
   [ -f /usr/local/bin/proxy/user ] && source /usr/local/bin/proxy/user
   [ -f /usr/local/bin/proxy/system ] && sudo /usr/local/bin/proxy/system
   ```
6. 次にターミナルを開いたとき（または `source ~/.bashrc` を実行したとき）から、自動で切り替わる。

## 受入基準

### `proxy_user.sh`（`source` で読み込む）

1. **`search` 行に `PROXY_DNS` を含むネットワークで読み込む**：6 つの環境変数・`~/.curlrc`・Git の `http.proxy` にプロキシの URL を設定し、赤字で「ユーザーのプロキシ設定を適用」と表示する。`~/.curlrc` の権限は 600 になる。
2. **`search` 行に `PROXY_DNS` を含まないネットワークで読み込む**：6 つの環境変数を削除し、`~/.curlrc` の `proxy` の行と Git の `http.proxy`・`https.proxy` を削除して、水色で「ユーザーのプロキシ設定を解除」と表示する。
3. **1 の状態で、もう一度読み込む**：`~/.curlrc` の `proxy` の行は 1 行のまま。
4. **`PROXY_USER` が空**：URL に認証情報を含めない。
5. **ユーザー名かパスワードに `@`・`:`・空白を含む**：その文字をパーセントエンコードした URL を設定する。
6. **`~/proxy.env` が無い**：黄色で警告を表示し、設定を何も変えない。
7. **`PROXY_HOST`・`PROXY_PORT`・`PROXY_DNS` のどれかが空**：黄色で警告を表示し、設定を何も変えない。
8. **読み込んだ後のシェル**：プロキシの環境変数のほかに、`PROXY_PASS` などの変数や、このスクリプトの関数が残っていない。

### `proxy_system.sh`（`sudo` で実行する）

1. **`search` 行に `PROXY_DNS` を含むネットワークで実行**：`/etc/environment` に 6 つの環境変数の行、`/etc/apt/apt.conf.d/99proxy` に `apt` の設定を書き、`/etc/wgetrc` があればその 3 行を書いて、赤字で「システムのプロキシ設定を適用」と表示する。
2. **`search` 行に `PROXY_DNS` を含まないネットワークで実行**：1 で書いた行と `99proxy` を削除し、水色で「システムのプロキシ設定を解除」と表示する。
3. **1 の状態で、もう一度実行**：各ファイルのプロキシの行は重複しない。
4. **`sudo` を付けずに実行**：エラーを表示して終了し（終了コード 1）、何も変えない。
5. **`~/proxy.env`（`sudo` を実行したユーザーのもの）が無い**：エラーを表示して終了し（終了コード 1）、何も変えない。
6. **`PROXY_HOST`・`PROXY_DNS` に英数字・`.`・`-` 以外がある、`PROXY_PORT` に数字以外がある、またはどれかが空**：エラーを表示して終了し（終了コード 1）、何も変えない。
7. **`proxy.env` に `$(...)` などのコマンドを書く**：そのコマンドは実行されない（両方のスクリプトとも）。

## 制約・関連機能

* 画面は日本語と英語に対応する（[表示言語](../README.md#表示言語日本語--english)）。受入基準に書いた画面の文言は、日本語で表示したときのもの。`.bashrc` から言語を指定する場合は、`source /usr/local/bin/proxy/user --lang en` や `sudo /usr/local/bin/proxy/system --lang en` のように書く。
* WSL2 が `/etc/resolv.conf` を作る環境が前提。判別は、`search` 行に `PROXY_DNS` の文字列が含まれるか（部分一致）で行う。
* 判別はターミナルを開いたときに 1 回だけ行う。開いたまま別のネットワークにつないでも、そのターミナルの設定は変わらない。
* `/etc/environment` の変更は、次にログインしたシェルから反映される。
* `proxy_system.sh` をパスワードなしで実行するには、設定手順 4 の `sudoers` の設定が必要。

## 変更理由

* 2026-12-22：仕様の書式をリポジトリ内で統一し、Why / What / 受入基準の形にした。
* 2026-12-22：日本以外の利用者も使えるよう、画面を日本語と英語に対応させ、英語版の README（`README.en.md`）を追加した。
