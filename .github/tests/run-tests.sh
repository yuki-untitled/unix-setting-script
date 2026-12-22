#!/bin/bash
# 仕様: github-setup/README.md#受入基準 / proxy-auto-settings/README.md#受入基準 / README.md#受入基準
# 各スクリプトの受入基準を、一時フォルダの中で確かめる。
# root 権限やシステムのファイルを使う部分は、書き込み先・/etc/resolv.conf・ホームを一時フォルダに
# 差し替えたコピーを作って実行する (元のスクリプトは変更しない)。
# 使い方: bash .github/tests/run-tests.sh  (失敗があれば終了コード 1)
set -uo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf -- "${TMP:?}"' EXIT

pass=0
fail=0

# --- 結果を記録する (引数: 説明, 確かめるコマンド...) ---
check() {
    local desc="$1"
    shift
    if "$@"; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        echo "[FAIL] $desc"
    fi
}

contains() { grep -qF -- "$2" "$1"; }
not_contains() { ! grep -qF -- "$2" "$1"; }
count_is() { [ "$(grep -cE -- "$2" "$1")" -eq "$3" ]; }

# ============================================================
# github-setup/github.sh
# ============================================================
GH="$ROOT/github-setup/github.sh"

# --- github.sh を一時ホームで実行する (引数: ホーム, 標準入力の内容, スクリプトの引数...) ---
run_github() {
    local home="$1" input="$2"
    shift 2
    mkdir -p "$home"
    printf '%b' "$input" | HOME="$home" GIT_CONFIG_GLOBAL="$home/gitconfig" bash "$GH" "$@" > "$home/out" 2>&1
}

h="$TMP/gh1"
run_github "$h" 'alice\n\nalice@example.invalid\n' --lang en
check "github: 正常終了する" [ $? -eq 0 ]
check "github: 空欄なら聞き直し、user.name を登録する" contains "$h/gitconfig" "name = alice"
check "github: user.email を登録する" contains "$h/gitconfig" "email = alice@example.invalid"
check "github: 鍵を作る" [ -f "$h/.ssh/id_ed25519" ]
check "github: 公開鍵のコメントがメールアドレス" contains "$h/.ssh/id_ed25519.pub" "alice@example.invalid"
check "github: ~/.ssh の権限が 700" [ "$(stat -c %a "$h/.ssh")" = 700 ]
check "github: 最後に公開鍵を表示する" contains "$h/out" "$(cat "$h/.ssh/id_ed25519.pub")"

h="$TMP/gh2"
run_github "$h" 'bob\n'
check "github: 入力が終わると終了コード 1" [ $? -eq 1 ]
check "github: 中止した旨を表示する" contains "$h/out" "Aborted"
check "github: 中止したら Git の設定を変えない" [ ! -e "$h/gitconfig" ]
check "github: 中止したら鍵を作らない" [ ! -e "$h/.ssh" ]

h="$TMP/gh1"
key_before=$(cat "$h/.ssh/id_ed25519")
rm -f "$h/.ssh/id_ed25519.pub"
run_github "$h" 'carol\ncarol@example.invalid\n' --lang en
check "github: 既存の鍵は作り直さない" [ "$(cat "$h/.ssh/id_ed25519")" = "$key_before" ]
check "github: 既存の鍵を使う旨を表示する" contains "$h/out" "Using the existing SSH key"
check "github: .pub が無ければ秘密鍵から作り直す" [ "$(cat "$h/.ssh/id_ed25519.pub")" = "$(ssh-keygen -y -f "$h/.ssh/id_ed25519")" ]

# 表示言語 (仕様: README.md#受入基準)
h="$TMP/gh3"
LANG=ja_JP.UTF-8 run_github "$h" ''
check "lang: ja_JP.UTF-8 なら日本語" contains "$h/out" "[GitHub設定スクリプト]"
LANG=C.UTF-8 LC_ALL='' LC_MESSAGES='' run_github "$h" ''
check "lang: C.UTF-8 なら英語" contains "$h/out" "[GitHub setup script]"
LANG=ja_JP.UTF-8 run_github "$h" '' --lang en
check "lang: --lang en で英語" contains "$h/out" "[GitHub setup script]"
LANG=C.UTF-8 run_github "$h" '' --lang ja
check "lang: --lang ja で日本語" contains "$h/out" "[GitHub設定スクリプト]"
LANG=ja_JP.UTF-8 run_github "$h" '' --lang fr
check "lang: --lang fr は無視して既定" contains "$h/out" "[GitHub設定スクリプト]"
LANG=C.UTF-8 run_github "$h" '' --lang
check "lang: --lang の後に値が無ければ既定" contains "$h/out" "[GitHub setup script]"

# ============================================================
# proxy-auto-settings/proxy_user.sh
# ============================================================
P="$TMP/proxy"
mkdir -p "$P/home" "$P/apt"
sed "s#/etc/resolv.conf#$P/resolv.conf#" "$ROOT/proxy-auto-settings/proxy_user.sh" > "$P/user.sh"

# --- proxy.env を書く (引数: ユーザー名, パスワード, ホスト, ポート, ドメイン) ---
write_env() {
    printf 'PROXY_USER="%s"\nPROXY_PASS="%s"\nPROXY_HOST="%s"\nPROXY_PORT="%s"\nPROXY_DNS="%s"\n' "$@" > "$P/home/proxy.env"
}
# --- resolv.conf の search 行を書く (引数: search 行のドメイン) ---
write_resolv() { printf 'nameserver 192.0.2.1\nsearch %s\n' "$1" > "$P/resolv.conf"; }

# --- proxy_user.sh を source し、その後のシェルの状態を out に書く (引数: source に渡す引数...) ---
run_user() {
    HOME="$P/home" GIT_CONFIG_GLOBAL="$P/home/gitconfig" LANG=C.UTF-8 bash --norc -c '
        source "$0" "$@"
        echo "https_proxy=${https_proxy-<unset>}"
        echo "HTTP_PROXY=${HTTP_PROXY-<unset>}"
        echo "PROXY_PASS=${PROXY_PASS-<unset>}"
        echo "UI_LANG=${UI_LANG-<unset>}"
        echo "functions=$(declare -F | grep -c __proxy_)"
    ' "$P/user.sh" "$@" > "$P/out" 2>&1
}

URL='http://u%40x:p%3Aa%20ss@proxy.example.invalid:8080/'
write_env 'u@x' 'p:a ss' proxy.example.invalid 8080 corp.example.jp
printf 'verbose\nproxy-insecure\n' > "$P/home/.curlrc"

write_resolv 'a.example.jp corp.example.jp'
run_user
check "user: 一致すれば環境変数を設定 (記号はエンコード)" contains "$P/out" "https_proxy=$URL"
check "user: 大文字の環境変数も設定" contains "$P/out" "HTTP_PROXY=$URL"
check "user: 適用を表示" contains "$P/out" "Set  user  proxy settings"
check "user: ~/.curlrc に書く" contains "$P/home/.curlrc" "proxy = \"$URL\""
check "user: ~/.curlrc の権限が 600" [ "$(stat -c %a "$P/home/.curlrc")" = 600 ]
check "user: Git の http.proxy を設定" contains "$P/home/gitconfig" "proxy = $URL"
check "user: PROXY_PASS などの変数を残さない" contains "$P/out" "PROXY_PASS=<unset>"
check "user: UI_LANG を残さない" contains "$P/out" "UI_LANG=<unset>"
check "user: 関数を残さない" contains "$P/out" "functions=0"

run_user
check "user: もう一度読み込んでも ~/.curlrc の proxy 行は 1 行" count_is "$P/home/.curlrc" '^proxy = ' 1

write_resolv 'CORP.EXAMPLE.JP.'
run_user
check "user: 大文字・小文字と末尾の . は区別しない" contains "$P/out" "https_proxy=$URL"

printf 'proxy-user = "old:old"\n' >> "$P/home/.curlrc"
git config --file "$P/home/gitconfig" https.proxy http://old/
write_resolv 'xcorp.example.jp corp.example.jp.other'
run_user
check "user: 部分一致では適用しない (解除する)" contains "$P/out" "https_proxy=<unset>"
check "user: 解除を表示" contains "$P/out" "Unset  user  proxy settings"
check "user: 解除すると ~/.curlrc の proxy 行を消す" not_contains "$P/home/.curlrc" 'proxy = '
check "user: 以前の版の proxy-user 行も消す" not_contains "$P/home/.curlrc" 'proxy-user = '
check "user: 自分で書いた行は残す" contains "$P/home/.curlrc" "proxy-insecure"
check "user: Git の http.proxy を消す" not_contains "$P/home/gitconfig" "$URL"
check "user: 以前の版の https.proxy も消す" not_contains "$P/home/gitconfig" "http://old/"

write_env '' '' proxy.example.invalid 8080 corp.example.jp
write_resolv 'corp.example.jp'
run_user
check "user: PROXY_USER が空なら認証情報なし" contains "$P/out" "https_proxy=http://proxy.example.invalid:8080/"

# git が無い環境: スクリプトが使う sed・awk・chmod だけを置いた PATH で読み込む
mkdir -p "$P/bin"
for c in sed awk chmod; do ln -sf "$(command -v "$c")" "$P/bin/$c"; done
HOME="$P/home" PATH="$P/bin" /bin/bash --norc -c 'source "$0"' "$P/user.sh" > "$P/out" 2>&1
check "user: git が無くても正常に終わる" [ $? -eq 0 ]
check "user: git が無くてもエラーを出さない" [ "$(grep -vc 'proxy settings' "$P/out")" -eq 0 ]
check "user: git が無くても ~/.curlrc は切り替える" contains "$P/home/.curlrc" 'proxy = "http://proxy.example.invalid:8080/"'

marker="$TMP/pwned"
write_env "\$(touch $marker)" "\`touch $marker\`" proxy.example.invalid 8080 corp.example.jp
run_user
check "user: proxy.env のコマンドを実行しない" [ ! -e "$marker" ]

cp "$P/home/.curlrc" "$P/curlrc.before"
write_env 'u' 'p' '' 8080 corp.example.jp
run_user
check "user: 空の項目があれば警告" contains "$P/out" "must be set in"
check "user: 空の項目があれば何も変えない" cmp -s "$P/home/.curlrc" "$P/curlrc.before"

rm -f "$P/home/proxy.env"
run_user --lang ja
check "user: proxy.env が無ければ警告 (--lang ja で日本語)" contains "$P/out" "が見つかりません"
check "user: proxy.env が無ければ何も変えない" cmp -s "$P/home/.curlrc" "$P/curlrc.before"

# ============================================================
# proxy-auto-settings/proxy_system.sh
# ============================================================
# 書き込み先・resolv.conf・ホームを差し替えたコピー。root.sh は root で動いている扱いにする
sed -e "s#/etc/environment#$P/environment#" \
    -e "s#/etc/apt/apt.conf.d/99proxy#$P/apt/99proxy#" \
    -e "s#/etc/wgetrc#$P/wgetrc#" \
    -e "s#/etc/resolv.conf#$P/resolv.conf#" \
    -e "s#^    user_home=.*#    user_home=$P/home#" \
    "$ROOT/proxy-auto-settings/proxy_system.sh" > "$P/system.sh"
# shellcheck disable=SC2016 # $(id -u) という文字列そのものを置き換える
sed 's#"$(id -u)"#0#' "$P/system.sh" > "$P/root.sh"
# shellcheck disable=SC2016
check "system: テスト用に root 判定を差し替えられた" not_contains "$P/root.sh" '"$(id -u)"'

run_system() { LANG=C.UTF-8 bash "$P/root.sh" "$@" > "$P/out" 2>&1; }
snapshot() { cat "$P/environment" "$P/wgetrc" "$P/apt/99proxy" 2> /dev/null; }

write_env 'u@x' 'p:a ss' proxy.example.invalid 8080 corp.example.jp
printf 'PATH="/usr/bin"\nhttp_proxy=mine\n' > "$P/environment"
printf 'timeout = 5\nhttps_proxy=mine\n' > "$P/wgetrc"

write_resolv 'corp.example.jp'
run_system
check "system: 一致すれば正常終了" [ $? -eq 0 ]
check "system: 適用を表示" contains "$P/out" "Set system proxy settings"
check "system: /etc/environment に 6 行" count_is "$P/environment" "^(http|https|ftp|HTTP|HTTPS|FTP)_PROXY=\"$URL\"$|^(http|https|ftp)_proxy=\"$URL\"$" 6
check "system: apt の設定を書く" contains "$P/apt/99proxy" "Acquire::https::proxy \"$URL\";"
check "system: wgetrc に 3 行" count_is "$P/wgetrc" "^(http|https|ftp)_proxy = $URL$" 3

run_system
check "system: もう一度実行しても重複しない" count_is "$P/environment" "_(proxy|PROXY)=\"" 6

write_resolv 'xcorp.example.jp'
run_system --lang ja
check "system: 解除を表示 (--lang ja で日本語)" contains "$P/out" "システムのプロキシ設定を解除"
check "system: 解除すると /etc/environment の行を消す" not_contains "$P/environment" "$URL"
check "system: 解除すると apt の設定を消す" [ ! -e "$P/apt/99proxy" ]
check "system: 解除すると wgetrc の行を消す" not_contains "$P/wgetrc" "$URL"
check "system: 自分で書いた行は残す (/etc/environment)" contains "$P/environment" "http_proxy=mine"
check "system: 自分で書いた行は残す (wgetrc)" contains "$P/wgetrc" "https_proxy=mine"

write_resolv 'corp.example.jp'
before=$(snapshot)
LANG=C.UTF-8 bash "$P/system.sh" > "$P/out" 2>&1
check "system: root でなければ終了コード 1" [ $? -eq 1 ]
check "system: root でなければ何も変えない" [ "$(snapshot)" = "$before" ]

for bad in 'proxy.example.invalid;rm' 'proxy example' '' "\$(touch $marker)"; do
    write_env u p "$bad" 8080 corp.example.jp
    run_system
    check "system: 不正なホスト [$bad] は終了コード 1" [ $? -eq 1 ]
    check "system: 不正なホスト [$bad] なら何も変えない" [ "$(snapshot)" = "$before" ]
done
write_env u p proxy.example.invalid '80 80' corp.example.jp
run_system
check "system: 不正なポートは終了コード 1" [ $? -eq 1 ]
check "system: proxy.env のコマンドを実行しない" [ ! -e "$marker" ]

rm -f "$P/home/proxy.env"
run_system
check "system: proxy.env が無ければ終了コード 1" [ $? -eq 1 ]
check "system: proxy.env が無ければ何も変えない" [ "$(snapshot)" = "$before" ]

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
