#!/bin/bash
# 仕様: github-setup/README.md
# 表示言語: README.md#表示言語日本語--english (メッセージは msg() の中)
set -eu

KEY_FILE="$HOME/.ssh/id_ed25519"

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

# 空欄のまま進まないよう、入力されるまで聞き直す (引数: メッセージのキー。$(...) で末尾の改行を落として使う)
# 入力が終わった (Ctrl-D など) ときは、聞き直さずに中止する
prompt() {
    local answer=""
    while [ -z "$answer" ]; do
        if ! read -rp "$(msg "$1")" answer; then
            echo >&2
            msg aborted >&2
            exit 1
        fi
    done
    printf '%s' "$answer"
}

init_lang "$@"

# 1回だけ実行すればいいので、その場でユーザーに入力させる（ファイルにトークンを残さない）
msg title
GIT_USER=$(prompt ask_user)
GIT_MAIL=$(prompt ask_mail)

# 1. Gitの基本設定を直接実行 (シェル設定ファイルには書き込まない)
git config --global user.name "$GIT_USER"
git config --global user.email "$GIT_MAIL"
msg git_done

# 2. SSHキーの生成（パスワードレス認証の準備）
if [ -f "$KEY_FILE" ]; then
    msg key_exists "$KEY_FILE"
else
    msg key_creating
    mkdir -p "$HOME/.ssh"
    chmod 700 "$HOME/.ssh"
    ssh-keygen -t ed25519 -C "$GIT_MAIL" -N "" -f "$KEY_FILE"
fi

echo "--------------------------------------------------------"
msg copy_key1
msg copy_key2
echo "--------------------------------------------------------"
cat "$KEY_FILE.pub"
echo "--------------------------------------------------------"
