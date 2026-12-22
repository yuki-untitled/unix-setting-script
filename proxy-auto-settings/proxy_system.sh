#!/bin/bash
# sudo（root 権限）で実行するスクリプト。
# proxy.env はユーザーが自由に書き換えられるファイルなので、
# root として source（実行）せず、値だけを読み取って厳密に検証する。
# 仕様: proxy-auto-settings/README.md
# 表示言語: README.md#表示言語日本語--english (メッセージは msg() の中)
set -euo pipefail

readonly ENVIRONMENT_FILE="/etc/environment"
readonly APT_PROXY_CONF="/etc/apt/apt.conf.d/99proxy"
readonly WGETRC="/etc/wgetrc"
readonly PROXY_ENV_VARS=(http_proxy https_proxy ftp_proxy HTTP_PROXY HTTPS_PROXY FTP_PROXY)

# ============================================================
# 共通処理 (proxy_user.sh と本体を同じにする。関数名の __proxy_ を除いて CI で一致を検査する)
# 仕様: README.md#-開発時の決まり
# ============================================================

# --- 表示言語の決定 (引数: スクリプトの引数)。呼び出し元の変数 UI_LANG に設定する ---
# 仕様: README.md#表示言語日本語--english
init_lang() {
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
load_env() {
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
urlencode() {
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
build_url() {
    local credentials=""
    if [ -n "$PROXY_USER" ]; then
        credentials="$(urlencode "$PROXY_USER"):$(urlencode "$PROXY_PASS")@"
    fi
    printf 'http://%s%s:%s/' "$credentials" "$PROXY_HOST" "$PROXY_PORT"
}

# --- resolv.conf の search 行のドメインのどれかが、指定したドメインと一致すれば 0 を返す (引数: ドメイン) ---
# 仕様: proxy-auto-settings/README.md#自動判別の仕組み (大文字・小文字と末尾の . は区別しない)
in_proxy_network() {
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
msg() {
    local key="$1" fmt=""
    shift
    case "$UI_LANG:$key" in
        ja:need_sudo) fmt='[System] エラー: sudo を付けて実行してください。' ;;
        en:need_sudo) fmt='[System] Error: run this script with sudo.' ;;
        ja:no_env) fmt='[System] エラー: %s が見つかりません。' ;;
        en:no_env) fmt='[System] Error: %s not found.' ;;
        ja:invalid) fmt='[System] エラー: %s の PROXY_HOST / PROXY_PORT / PROXY_DNS が空か、使えない文字を含んでいます。' ;;
        en:invalid) fmt='[System] Error: PROXY_HOST / PROXY_PORT / PROXY_DNS in %s is empty or contains invalid characters.' ;;
        ja:set) fmt='[System] システムのプロキシ設定を適用' ;;
        en:set) fmt='[System] Set system proxy settings' ;;
        ja:unset) fmt='[System] システムのプロキシ設定を解除' ;;
        en:unset) fmt='[System] Unset system proxy settings' ;;
        *) fmt="$key" ;;
    esac
    # shellcheck disable=SC2059 # 書式はこの関数の中で定義した固定の文字列
    printf "$fmt\n" "$@"
}

# --- 色付きでメッセージを標準エラーに出す (引数: 色の番号, キー, 書式に埋め込む値...) ---
say() {
    local color="$1"
    shift
    printf '\e[%sm%s\e[m\n' "$color" "$(msg "$@")" 1>&2
}

# --- エラーを表示して終了する (引数: キー, 書式に埋め込む値...) ---
die() {
    msg "$@" 1>&2
    exit 1
}

# --- このスクリプト (と以前の版) が書いたプロキシ設定の行だけを削除する ---
# 仕様: proxy-auto-settings/README.md#切り替える設定
remove_system_proxy() {
    sed -i -E '/^(https?|ftp)_proxy="/Id' "$ENVIRONMENT_FILE"
    rm -f "$APT_PROXY_CONF"
    if [ -f "$WGETRC" ]; then
        sed -i -E '/^(https?|ftp)_proxy = /d' "$WGETRC"
    fi
}

# --- 適用: /etc/environment・apt・wget (引数: URL)。前回の設定を消してから書く ---
apply_system_proxy() {
    local url="$1" name
    remove_system_proxy
    for name in "${PROXY_ENV_VARS[@]}"; do
        printf '%s="%s"\n' "$name" "$url" >> "$ENVIRONMENT_FILE"
    done
    # apt (独立したファイルで管理する)
    printf 'Acquire::http::proxy "%s";\nAcquire::https::proxy "%s";\n' "$url" "$url" > "$APT_PROXY_CONF"
    if [ -f "$WGETRC" ]; then
        printf 'http_proxy = %s\nhttps_proxy = %s\nftp_proxy = %s\n' "$url" "$url" "$url" >> "$WGETRC"
    fi
}

# --- root で書き込む値なので、想定外の文字があれば何もせずに終了する (引数: proxy.env のパス) ---
validate_proxy_settings() {
    if ! [[ "$PROXY_HOST" =~ ^[A-Za-z0-9.-]+$ && "$PROXY_PORT" =~ ^[0-9]+$ && "$PROXY_DNS" =~ ^[A-Za-z0-9.-]+$ ]]; then
        die invalid "$1"
    fi
}

main() {
    local UI_LANG="" target_user user_home env_file url
    local PROXY_USER="" PROXY_PASS="" PROXY_HOST="" PROXY_PORT="" PROXY_DNS=""

    init_lang "$@"
    if [ "$(id -u)" -ne 0 ]; then
        die need_sudo
    fi

    # sudo で実行しても、sudo を実行したユーザーのホームにある設定ファイルを読む
    target_user="${SUDO_USER:-$(id -un)}"
    user_home=$(getent passwd "$target_user" | cut -d: -f6) || user_home=""
    env_file="$user_home/proxy.env"
    if [ -z "$user_home" ] || [ ! -f "$env_file" ]; then
        die no_env "$env_file"
    fi

    load_env "$env_file"
    validate_proxy_settings "$env_file"
    if in_proxy_network "$PROXY_DNS"; then
        # 変数に入れてから渡す (引数の中の $(...) が失敗しても set -e では止まらないため)
        url=$(build_url)
        say 31 set
        apply_system_proxy "$url"
    else
        say 36 unset
        remove_system_proxy
    fi
}

main "$@"
