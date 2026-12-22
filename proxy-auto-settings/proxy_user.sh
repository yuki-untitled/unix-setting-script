#!/bin/bash
# .bashrc から source して使うスクリプト。
# 呼び出し元のシェルに変数（特にパスワード）や関数を残さないよう、
# 処理はすべて関数内のローカル変数で行い、最後に関数自体も削除する。
# 呼び出し元のシェルの動作を変えないよう、set -e などのシェルオプションは使わない。
# 仕様: proxy-auto-settings/README.md
# 表示言語: README.md#表示言語日本語--english (メッセージは __proxy_msg() の中)

# ============================================================
# 共通処理 (proxy_system.sh と本体を同じにする。関数名の __proxy_ を除いて CI で一致を検査する)
# 仕様: README.md#-開発時の決まり
# ============================================================

# --- 表示言語の決定 (引数: スクリプトの引数)。呼び出し元の変数 UI_LANG に設定する ---
# 仕様: README.md#表示言語日本語--english
__proxy_init_lang() {
    UI_LANG=""
    while [ $# -gt 0 ]; do
        if [ "$1" = "--lang" ] && [ $# -ge 2 ]; then
            case "$2" in ja | en) UI_LANG="$2" ;; esac
            shift 2
        else
            shift
        fi
    done
    if [ -z "$UI_LANG" ]; then
        case "${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}" in
            ja*) UI_LANG=ja ;;
            *) UI_LANG=en ;;
        esac
    fi
}

# --- proxy.env を「KEY=VALUE」形式として読み込む (引数: ファイル)。シェルスクリプトとしては実行しない ---
# 呼び出し元の変数 PROXY_USER / PROXY_PASS / PROXY_HOST / PROXY_PORT / PROXY_DNS に設定する
__proxy_load_env() {
    local file="$1" key value
    while IFS='=' read -r key value || [ -n "$key" ]; do
        key="${key//[[:space:]]/}"
        case "$key" in
            PROXY_USER | PROXY_PASS | PROXY_HOST | PROXY_PORT | PROXY_DNS) ;;
            *) continue ;;
        esac
        value="${value%$'\r'}"
        if [[ "$value" == \"*\" || "$value" == \'*\' ]]; then
            value="${value:1:${#value}-2}"
        fi
        printf -v "$key" '%s' "$value"
    done < "$file"
}

# --- URL に含められない文字 (@ : / 空白など) をパーセントエンコードして出力する (引数: 文字列) ---
__proxy_urlencode() {
    local LC_ALL=C s="$1" out="" c i
    for ((i = 0; i < ${#s}; i++)); do
        c="${s:i:1}"
        case "$c" in
            [A-Za-z0-9._~-]) out+="$c" ;;
            *)
                printf -v c '%%%02X' "'$c"
                out+="$c"
                ;;
        esac
    done
    printf '%s' "$out"
}

# --- 呼び出し元の PROXY_* からプロキシの URL を組み立てて出力する。PROXY_USER が空なら認証情報を付けない ---
__proxy_build_url() {
    local credentials=""
    if [ -n "$PROXY_USER" ]; then
        credentials="$(__proxy_urlencode "$PROXY_USER"):$(__proxy_urlencode "$PROXY_PASS")@"
    fi
    printf 'http://%s%s:%s/' "$credentials" "$PROXY_HOST" "$PROXY_PORT"
}

# --- resolv.conf の search 行のドメインのどれかが、指定したドメインと一致すれば 0 を返す (引数: ドメイン) ---
# 仕様: proxy-auto-settings/README.md#自動判別の仕組み (大文字・小文字と末尾の . は区別しない)
__proxy_in_proxy_network() {
    awk -v dns="$1" '
        function norm(s) { s = tolower(s); sub(/\.$/, "", s); return s }
        $1 == "search" { for (i = 2; i <= NF; i++) if (norm($i) == norm(dns)) found = 1 }
        END { exit !found }
    ' /etc/resolv.conf 2> /dev/null
}

# ============================================================
# このスクリプトだけの処理
# ============================================================

# --- メッセージを 1 行表示する (日本語 / English)。両方に同じキーを定義する (引数: キー, 書式に埋め込む値...) ---
__proxy_msg() {
    local key="$1" fmt=""
    shift
    case "$UI_LANG:$key" in
        ja:warn_no_env) fmt='[ User ] 警告: %s が見つかりません。プロキシ設定をスキップします。' ;;
        en:warn_no_env) fmt='[ User ] Warning: %s not found. Skipping proxy settings.' ;;
        ja:warn_missing) fmt='[ User ] 警告: %s に PROXY_HOST / PROXY_PORT / PROXY_DNS を設定してください。' ;;
        en:warn_missing) fmt='[ User ] Warning: PROXY_HOST / PROXY_PORT / PROXY_DNS must be set in %s.' ;;
        ja:set) fmt='[ User ] ユーザーのプロキシ設定を適用' ;;
        en:set) fmt='[ User ] Set  user  proxy settings' ;;
        ja:unset) fmt='[ User ] ユーザーのプロキシ設定を解除' ;;
        en:unset) fmt='[ User ] Unset  user  proxy settings' ;;
        *) fmt="$key" ;;
    esac
    # shellcheck disable=SC2059 # 書式はこの関数の中で定義した固定の文字列
    printf "$fmt\n" "$@"
}

# --- 色付きでメッセージを標準エラーに出す (引数: 色の番号, キー, 書式に埋め込む値...) ---
__proxy_say() {
    local color="$1"
    shift
    printf '\e[%sm%s\e[m\n' "$color" "$(__proxy_msg "$@")" 1>&2
}

# --- ~/.curlrc から、このスクリプト (と以前の版) が書いた行だけを削除する (引数: ファイル) ---
# 仕様: proxy-auto-settings/README.md#切り替える設定
__proxy_clean_curlrc() {
    if [ -f "$1" ]; then
        sed -i -E '/^proxy(-user)? = "/d' "$1"
    fi
}

# --- 適用: 環境変数・~/.curlrc・Git (引数: URL, ~/.curlrc のパス, 環境変数名...) ---
__proxy_user_apply() {
    local url="$1" curlrc="$2" name
    shift 2
    for name in "$@"; do
        export "$name=$url"
    done
    # curl (パスワードを含むので本人だけが読み書きできるようにする)
    printf 'proxy = "%s"\n' "$url" >> "$curlrc"
    chmod 600 "$curlrc"
    # Git (https 通信にも http.proxy が使われる)
    if command -v git > /dev/null; then
        git config --global http.proxy "$url"
    fi
}

# --- 解除: 環境変数・Git (引数: 環境変数名...)。~/.curlrc は呼び出し元で掃除済み ---
__proxy_user_remove() {
    unset "$@"
    if command -v git > /dev/null; then
        git config --global --unset http.proxy
        # 以前の版が設定していた値も掃除する
        git config --global --unset https.proxy
    fi
}

__proxy_user_main() {
    local env_file="$HOME/proxy.env" curlrc="$HOME/.curlrc"
    local proxy_env_vars=(http_proxy https_proxy ftp_proxy HTTP_PROXY HTTPS_PROXY FTP_PROXY)
    local PROXY_USER="" PROXY_PASS="" PROXY_HOST="" PROXY_PORT="" PROXY_DNS="" UI_LANG="" url

    __proxy_init_lang "$@"

    if [ ! -f "$env_file" ]; then
        __proxy_say 33 warn_no_env "$env_file"
        return 0
    fi
    __proxy_load_env "$env_file"
    if [ -z "$PROXY_HOST" ] || [ -z "$PROXY_PORT" ] || [ -z "$PROXY_DNS" ]; then
        __proxy_say 33 warn_missing "$env_file"
        return 0
    fi

    # 前回の設定は、適用・解除どちらの場合も先に消す (何度実行しても重複しないように)
    __proxy_clean_curlrc "$curlrc"
    if __proxy_in_proxy_network "$PROXY_DNS"; then
        url=$(__proxy_build_url)
        __proxy_say 31 set
        __proxy_user_apply "$url" "$curlrc" "${proxy_env_vars[@]}"
    else
        __proxy_say 36 unset
        __proxy_user_remove "${proxy_env_vars[@]}"
    fi
}

__proxy_user_main "$@"
unset -f __proxy_init_lang __proxy_load_env __proxy_urlencode __proxy_build_url __proxy_in_proxy_network \
    __proxy_msg __proxy_say __proxy_clean_curlrc __proxy_user_apply __proxy_user_remove __proxy_user_main
