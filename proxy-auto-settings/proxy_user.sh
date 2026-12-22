#!/bin/bash
# .bashrc から source して使うスクリプト。
# 呼び出し元のシェルに変数（特にパスワード）や関数を残さないよう、
# 処理はすべて関数内のローカル変数で行い、最後に関数自体も削除する。
# 仕様: proxy-auto-settings/README.md
# 表示言語: README.md#表示言語日本語--english (メッセージは __proxy_msg() の中)

# --- 表示言語の決定 (引数: source に渡された引数)。呼び出し元のローカル変数 UI_LANG に設定する ---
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

# proxy.env を「KEY=VALUE」形式として読み込む（シェルスクリプトとしては実行しない）
__proxy_load_env() {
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
__proxy_urlencode() {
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
__proxy_in_proxy_network() {
    awk -v dns="$1" '$1 == "search" && index($0, dns) { found = 1 } END { exit !found }' /etc/resolv.conf
}

__proxy_user_main() {
    local env_file="$HOME/proxy.env"
    local curlrc="$HOME/.curlrc"
    local proxy_env_vars=(http_proxy https_proxy ftp_proxy HTTP_PROXY HTTPS_PROXY FTP_PROXY)
    local PROXY_USER="" PROXY_PASS="" PROXY_HOST="" PROXY_PORT="" PROXY_DNS=""
    local proxy_url credentials="" UI_LANG=""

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

    if [ -n "$PROXY_USER" ]; then
        credentials="$(__proxy_urlencode "$PROXY_USER"):$(__proxy_urlencode "$PROXY_PASS")@"
    fi
    proxy_url="http://${credentials}${PROXY_HOST}:${PROXY_PORT}/"

    # .curlrc の既存プロキシ設定は、適用・解除どちらの場合も一旦削除する
    if [ -f "$curlrc" ]; then
        sed -i '/^proxy/d' "$curlrc"
    fi

    local name
    if __proxy_in_proxy_network "$PROXY_DNS"; then
        __proxy_say 31 set

        # 環境変数
        for name in "${proxy_env_vars[@]}"; do
            export "$name=$proxy_url"
        done

        # Git（https 通信にも http.proxy が使われる）
        git config --global http.proxy "$proxy_url"

        # curl（パスワードを含むので本人のみ読み書き可能にする）
        echo "proxy = \"$proxy_url\"" >> "$curlrc"
        chmod 600 "$curlrc"
    else
        __proxy_say 36 unset
        unset "${proxy_env_vars[@]}"
        git config --global --unset http.proxy
        # 旧バージョンが設定していた値も掃除する
        git config --global --unset https.proxy
    fi
}

__proxy_user_main "$@"
unset -f __proxy_init_lang __proxy_msg __proxy_say __proxy_load_env __proxy_urlencode __proxy_in_proxy_network __proxy_user_main
