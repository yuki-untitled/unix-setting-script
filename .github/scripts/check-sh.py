#!/usr/bin/env python3
# 仕様: README.md#-開発時の決まり
# シェルスクリプトの文字コード・改行と、日英メッセージの定義を検査する。
# 使い方: python3 .github/scripts/check-sh.py [リポジトリのルート]  (問題があれば終了コード 1)
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
errors = []


def err(path, msg):
    errors.append(f"{path.relative_to(root)}: {msg}")


DEF_RE = re.compile(r"^\s*(ja|en):(\w+)\)\s*fmt='(.*)'\s*;;\s*$")
CALL_RE = re.compile(r"\b(?:msg|__proxy_msg|prompt)\s+(\w+)|\b(?:say|__proxy_say)\s+\d+\s+(\w+)")
PLACEHOLDER_RE = re.compile(r"%[sd]")


def check(path):
    data = path.read_bytes()
    if data.startswith(b"\xef\xbb\xbf"):
        err(path, "BOM 付きになっている (BOM なしにする)")
    if b"\r" in data:
        err(path, "CR を含んでいる (改行は LF にする)")
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError as e:
        err(path, f"UTF-8 として読めない ({e})")
        return
    if not text.startswith("#!/bin/bash\n"):
        err(path, "1 行目が #!/bin/bash ではない")

    defs = {"ja": {}, "en": {}}
    other_lines = []
    for no, line in enumerate(text.split("\n"), 1):
        m = DEF_RE.match(line)
        if m:
            lang, key, fmt = m.groups()
            if key in defs[lang]:
                err(path, f"{no}行: {lang}:{key} が重複している")
            defs[lang][key] = fmt
        else:
            other_lines.append(line)

    if not defs["ja"] and not defs["en"]:
        err(path, "日英のメッセージ定義 (ja:キー / en:キー) が無い")
        return
    ja, en = set(defs["ja"]), set(defs["en"])
    for key in sorted(ja - en):
        err(path, f"{key} が en に無い")
    for key in sorted(en - ja):
        err(path, f"{key} が ja に無い")
    for key in sorted(ja & en):
        if len(PLACEHOLDER_RE.findall(defs["ja"][key])) != len(PLACEHOLDER_RE.findall(defs["en"][key])):
            err(path, f"{key} の埋め込み (%s) の数が ja と en で違う")

    # コメントと、関数を消す unset -f の行は呼び出しではないので除く
    body = "\n".join(l for l in other_lines if not l.lstrip().startswith(("#", "unset ")))
    for m in CALL_RE.finditer(body):
        key = m.group(1) or m.group(2)
        if key not in ja | en:
            err(path, f"{key} を使っているが定義されていない")
    for key in sorted(ja | en):
        if not re.search(rf"\b{re.escape(key)}\b", body):
            err(path, f"{key} を定義しているが使っていない")


scripts = sorted(p for p in root.rglob("*.sh") if ".git" not in p.parts and ".github" not in p.parts)
if not scripts:
    errors.append("検査対象の .sh が見つからない")
for path in scripts:
    check(path)

for e in errors:
    print(f"[NG] {e}")
print(f"{len(scripts)} files checked, {len(errors)} problem(s)")
sys.exit(1 if errors else 0)
