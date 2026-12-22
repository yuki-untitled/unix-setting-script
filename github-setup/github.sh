#!/bin/bash
# Git のユーザー情報を登録し、GitHub 用の SSH キーを用意する。
# 1 回だけ実行すればいいので、その場でユーザーに入力させる (ファイルにトークンを残さない)。
# 仕様: github-setup/README.md
# 表示言語: README.md#表示言語日本語--english (メッセージは msg() の中)
set -euo pipefail

readonly KEY_FILE="$HOME/.ssh/id_ed25519"

# ============================================================
# 共通処理 (proxy-auto-settings のスクリプトと本体を同じにする。CI で一致を検査する)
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

# ============================================================
# このスクリプトだけの処理
# ============================================================

# --- メッセージを 1 行表示する (日本語 / English)。両方に同じキーを定義する (引数: キー, 書式に埋め込む値...) ---
msg() {
    local key="$1" fmt=""
    shift
    case "$UI_LANG:$key" in
        ja:title) fmt='[GitHub設定スクリプト]' ;;
        en:title) fmt='[GitHub setup script]' ;;
        ja:ask_user) fmt='GitHubユーザー名を入力: ' ;;
        en:ask_user) fmt='GitHub user name: ' ;;
        ja:ask_mail) fmt='GitHubメールアドレスを入力: ' ;;
        en:ask_mail) fmt='GitHub email address: ' ;;
        ja:aborted) fmt='入力が終了したため、中止しました。' ;;
        en:aborted) fmt='Input ended. Aborted.' ;;
        ja:git_done) fmt='Gitの基本情報をシステムに登録しました。' ;;
        en:git_done) fmt='Registered the Git user name and email address.' ;;
        ja:key_exists) fmt='既存のSSHキー (%s) を使用します。' ;;
        en:key_exists) fmt='Using the existing SSH key (%s).' ;;
        ja:pub_restored) fmt='公開鍵 (%s) が無かったため、秘密鍵から作り直しました。' ;;
        en:pub_restored) fmt='The public key (%s) was missing, so it was recreated from the private key.' ;;
        ja:key_creating) fmt='安全な通信のためのSSHキーを生成します...' ;;
        en:key_creating) fmt='Generating an SSH key for secure communication...' ;;
        ja:copy_key1) fmt='【重要】以下の文字列（公開鍵）をすべてコピーし、' ;;
        en:copy_key1) fmt='IMPORTANT: copy the whole string below (the public key)' ;;
        ja:copy_key2) fmt='GitHubの設定（ https://github.com/settings/keys ）に登録してください。' ;;
        en:copy_key2) fmt='and add it in the GitHub settings ( https://github.com/settings/keys ).' ;;
        *) fmt="$key" ;;
    esac
    # shellcheck disable=SC2059 # 書式はこの関数の中で定義した固定の文字列
    printf "$fmt\n" "$@"
}

# --- 空欄のまま進まないよう、入力されるまで聞き直して、入力を出力する (引数: メッセージのキー) ---
# 入力が終わった (Ctrl-D など) ときは、聞き直さずに中止する
prompt() {
    local answer=""
    while [ -z "$answer" ]; do
        # $(...) で、msg が付ける末尾の改行を落として使う
        if ! read -rp "$(msg "$1")" answer; then
            echo 1>&2
            msg aborted 1>&2
            exit 1
        fi
    done
    printf '%s' "$answer"
}

# --- SSH キーを用意する (引数: メールアドレス)。既存の鍵は作り直さない ---
# 仕様: github-setup/README.md#変更する設定
ensure_ssh_key() {
    local mail="$1"
    if [ ! -f "$KEY_FILE" ]; then
        msg key_creating
        mkdir -p "$HOME/.ssh"
        chmod 700 "$HOME/.ssh"
        ssh-keygen -t ed25519 -C "$mail" -N "" -f "$KEY_FILE"
        return 0
    fi
    msg key_exists "$KEY_FILE"
    if [ ! -f "$KEY_FILE.pub" ]; then
        ssh-keygen -y -f "$KEY_FILE" > "$KEY_FILE.pub"
        msg pub_restored "$KEY_FILE.pub"
    fi
}

show_public_key() {
    echo "--------------------------------------------------------"
    msg copy_key1
    msg copy_key2
    echo "--------------------------------------------------------"
    cat "$KEY_FILE.pub"
    echo "--------------------------------------------------------"
}

main() {
    local UI_LANG="" git_user git_mail
    init_lang "$@"

    msg title
    # 中止したとき (prompt が exit 1) は、set -e によりここで終了する
    git_user=$(prompt ask_user)
    git_mail=$(prompt ask_mail)

    # 1. Git の基本設定 (シェルの設定ファイルには書き込まない)
    git config --global user.name "$git_user"
    git config --global user.email "$git_mail"
    msg git_done

    # 2. SSH キー (パスワードなしで GitHub と通信するため)
    ensure_ssh_key "$git_mail"
    show_public_key
}

main "$@"
