#!/bin/bash
# sudo（root 権限）で実行するスクリプト。
# proxy.env はユーザーが自由に書き換えられるファイルなので、
# root として source（実行）せず、値だけを読み取って厳密に検証する。
# 仕様: proxy-auto-settings/README.md
# 表示言語: README.md#表示言語日本語--english (メッセージは msg() の中)

ENVIRONMENT_FILE="/etc/environment"
APT_PROXY_CONF="/etc/apt/apt.conf.d/99proxy"
WGETRC="/etc/wgetrc"
PROXY_ENV_VARS=(http_proxy https_proxy ftp_proxy HTTP_PROXY HTTPS_PROXY FTP_PROXY)

# --- 表示言語の決定 (引数: スクリプトの引数) ---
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

init_lang "$@"

if [ "$(id -u)" -ne 0 ]; then
    msg need_sudo 1>&2
    exit 1
fi

# sudo実行時でも元のユーザーのホームにある設定ファイルを参照
TARGET_USER="${SUDO_USER:-$USER}"
USER_HOME=$(getent passwd "$TARGET_USER" | cut -d: -f6)
ENV_FILE="$USER_HOME/proxy.env"

# proxy.env を「KEY=VALUE」形式として読み込む（シェルスクリプトとしては実行しない）
load_env() {
    local file="$1" key value
    while IFS='=' read -r key value || [ -n "$key" ]; do
        key="${key//[[:space:]]/}"
        case "$key" in
            PROXY_USER|PROXY_PASS|PROXY_HOST|PROXY_PORT|PROXY_DNS) ;;
            *) continue ;;
        esac
        value="${value%$'\r'}"
        if [[ "$value" == \"*\" || "$value" == \'*\' ]]; then
            value="${value:1:${#value}-2}"
        fi
        printf -v "$key" '%s' "$value"
    done < "$file"
}

# URL に含められない文字（@ : / など）をパーセントエンコードする
urlencode() {
    local LC_ALL=C s="$1" out="" c i
    for ((i = 0; i < ${#s}; i++)); do
        c="${s:i:1}"
        case "$c" in
            [A-Za-z0-9._~-]) out+="$c" ;;
            *) printf -v c '%%%02X' "'$c"; out+="$c" ;;
        esac
    done
    printf '%s' "$out"
}

# resolv.conf の search 行に PROXY_DNS が含まれていればプロキシ環境と判定
in_proxy_network() {
    awk -v dns="$PROXY_DNS" '$1 == "search" && index($0, dns) { found = 1 } END { exit !found }' /etc/resolv.conf
}

# 以前に書き込んだプロキシ設定を削除する
remove_system_proxy() {
    sed -i -E '/^(https?|ftp)_proxy=/Id' "$ENVIRONMENT_FILE"
    rm -f "$APT_PROXY_CONF"
    if [ -f "$WGETRC" ]; then
        sed -i -E '/^(https?|ftp)_proxy/d' "$WGETRC"
    fi
}

set_system_proxy() {
    say 31 set
    remove_system_proxy

    local name
    for name in "${PROXY_ENV_VARS[@]}"; do
        echo "${name}=\"${PROXY_URL}\"" >> "$ENVIRONMENT_FILE"
    done

    # apt設定 (独立ファイルで管理)
    printf 'Acquire::http::proxy "%s";\nAcquire::https::proxy "%s";\n' "$PROXY_URL" "$PROXY_URL" \
        > "$APT_PROXY_CONF"

    if [ -f "$WGETRC" ]; then
        printf 'http_proxy = %s\nhttps_proxy = %s\nftp_proxy = %s\n' "$PROXY_URL" "$PROXY_URL" "$PROXY_URL" \
            >> "$WGETRC"
    fi
}

unset_system_proxy() {
    say 36 unset
    remove_system_proxy
}

# root で書き込む値なので、想定外の文字が入っていたら何もせず終了する
validate_proxy_settings() {
    if ! [[ "$PROXY_HOST" =~ ^[A-Za-z0-9.-]+$ && "$PROXY_PORT" =~ ^[0-9]+$ && "$PROXY_DNS" =~ ^[A-Za-z0-9.-]+$ ]]; then
        msg invalid "$ENV_FILE" 1>&2
        exit 1
    fi
}

build_proxy_url() {
    local credentials=""
    if [ -n "$PROXY_USER" ]; then
        credentials="$(urlencode "$PROXY_USER"):$(urlencode "$PROXY_PASS")@"
    fi
    PROXY_URL="http://${credentials}${PROXY_HOST}:${PROXY_PORT}/"
}

main() {
    if [ ! -f "$ENV_FILE" ]; then
        msg no_env "$ENV_FILE" 1>&2
        exit 1
    fi

    PROXY_USER="" PROXY_PASS="" PROXY_HOST="" PROXY_PORT="" PROXY_DNS=""
    load_env "$ENV_FILE"
    validate_proxy_settings
    build_proxy_url

    if in_proxy_network; then
        set_system_proxy
    else
        unset_system_proxy
    fi
}

main
