#!/usr/bin/env bash
# 仕様: README.md#配布用-zipgithub-releases
# 配布用 ZIP (ツールごとに 1 個 + 全部入り 1 個) とリリースノートを作る。
#
# 使い方: build-release.sh <タグ (vX.Y.Z)> <出力フォルダ>
#   出力: <出力フォルダ>/*.zip と <出力フォルダ>/release-notes.md
#
# ZIP は git archive でタグの時点の保存内容から作るため、作業フォルダにある未管理ファイルは入らず、
# .sh のバイト列 (UTF-8・LF) と実行権限もそのまま入る。
set -euo pipefail

tag=${1:?タグ (vX.Y.Z) を指定してください}
out=${2:?出力フォルダを指定してください}

if [[ ! $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "::error::タグは vX.Y.Z 形式にしてください: $tag"; exit 1
fi
if ! git rev-parse -q --verify "refs/tags/$tag^{commit}" > /dev/null; then
  echo "::error::タグ $tag がありません"; exit 1
fi

mkdir -p "$out"
# ツールのフォルダ: 最上位のフォルダのうち、. で始まらないもの
mapfile -t tools < <(git ls-tree -d --name-only "$tag" | grep -v '^\.')
[ "${#tools[@]}" -gt 0 ] || { echo "::error::ツールのフォルダが見つかりません"; exit 1; }
for t in "${tools[@]}"; do
  for f in README.md README.en.md; do
    git cat-file -e "$tag:$t/$f" 2> /dev/null || { echo "::error::$t/$f がタグ $tag にありません"; exit 1; }
  done
done

# --- ZIP ---
for t in "${tools[@]}"; do
  git archive --format=zip -o "$out/$t-$tag.zip" "$tag" "$t" LICENSE
  echo "作成: $out/$t-$tag.zip"
done
all="unix-setting-script-$tag"
git archive --format=zip --prefix="$all/" -o "$out/$all.zip" "$tag"
echo "作成: $out/$all.zip"

# --- リリースノート ---
# 各ツールの説明は、フォルダの README の 1 行目「# 名前 — 要約」の要約部分を使う (引数: フォルダ, README のファイル名)
summary() { git show "$tag:$1/$2" | head -1 | sed -E 's/^# *//; s/^.* — //'; }
# 前のリリース: このタグより前の履歴にある vX.Y.Z 形式のタグのうち、バージョンが最も新しいもの
prev=$(git tag --merged "$tag^" --sort=-v:refname 2> /dev/null | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | head -1 || true)

notes="$out/release-notes.md"
{
  echo "## 日本語"
  echo
  echo "### 配布物"
  echo
  echo "| ZIP | 内容 |"
  echo "|:---|:---|"
  for t in "${tools[@]}"; do echo "| \`$t-$tag.zip\` | $(summary "$t" README.md) |"; done
  echo "| \`$all.zip\` | 全ツールの全部入り |"
  echo
  echo "### 使い方"
  echo
  echo "1. 使うツールの ZIP（またはまとめて全部入りの ZIP）をダウンロードし、WSL2（Ubuntu など）の中で展開します（\`unzip\`）。"
  echo "2. 各フォルダの \`README.md\` の手順に従って、スクリプトを実行・配置します。"
  echo "3. 画面は、\`LANG\` などのロケールが日本語（\`ja\` で始まる）なら日本語、それ以外なら英語で表示されます。\`--lang ja\` / \`--lang en\` を付けて実行すると切り替えられます。"
  echo
  echo "## English"
  echo
  echo "### Files"
  echo
  echo "| ZIP | Contents |"
  echo "|:---|:---|"
  for t in "${tools[@]}"; do echo "| \`$t-$tag.zip\` | $(summary "$t" README.en.md) |"; done
  echo "| \`$all.zip\` | All tools in one ZIP |"
  echo
  echo "### How to use"
  echo
  echo "1. Download the ZIP of the tool you want (or the all-in-one ZIP) and extract it inside WSL2 (Ubuntu and others) with \`unzip\`."
  echo "2. Run and install the scripts as described in \`README.en.md\` in each folder."
  echo "3. The messages are in Japanese if the locale (\`LANG\` and others) is Japanese (starts with \`ja\`), otherwise in English. Run with \`--lang ja\` / \`--lang en\` to switch."
  echo
  if [ -n "$prev" ]; then
    echo "## 変更内容 / Changes（$prev → $tag）"
    range="$prev..$tag"
  else
    echo "## 変更内容 / Changes（初回リリース / first release）"
    range="$tag"
  fi
  echo
  git log --no-merges --format='- %s (%h)' "$range"
} > "$notes"
echo "作成: $notes"
