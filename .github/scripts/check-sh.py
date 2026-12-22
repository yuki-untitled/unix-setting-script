#!/usr/bin/env python3
# 仕様: README.md#-開発時の決まり
# シェルスクリプトの文字コード・改行、日英メッセージの定義、共通処理の一致を検査する。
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
FUNC_RE = re.compile(r"^(\w+)\(\) \{\n(.*?)^\}$", re.S | re.M)
# 複数のスクリプトに同じ本体で置く関数 (proxy_user.sh では名前の先頭に __proxy_ が付く)
SHARED = {
    "init_lang": 3,
    "load_env": 2,
    "urlencode": 2,
    "build_url": 2,
    "in_proxy_network": 2,
}
shared_bodies = {}  # 関数名 -> [(パス, 本体)]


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

    for m in FUNC_RE.finditer(text):
        name = m.group(1).removeprefix("__proxy_")
        if name in SHARED:
            # 直前のコメント行 (説明) も含めて比べる
            before = text[: m.start()].split("\n")[:-1]
            comments = []
            while before and before[-1].startswith("#"):
                comments.insert(0, before.pop())
            body = "\n".join(comments) + "\n" + m.group(2)
            shared_bodies.setdefault(name, []).append((path, body.replace("__proxy_", "")))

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

    # コメントと、関数を消す unset -f の行 (\ で続けた行を含む) は呼び出しではないので除く
    joined = "\n".join(other_lines).replace("\\\n", " ")
    body = "\n".join(l for l in joined.split("\n") if not l.lstrip().startswith(("#", "unset ")))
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

for name, expected in SHARED.items():
    found = shared_bodies.get(name, [])
    if len(found) != expected:
        errors.append(f"共通処理 {name} が {expected} 本のスクリプトにあるはずが、{len(found)} 本にある")
    first_path, first_body = found[0] if found else (None, None)
    for path, body in found[1:]:
        if body != first_body:
            errors.append(
                f"共通処理 {name} の本体 (説明のコメントを含む) が "
                f"{first_path.relative_to(root)} と {path.relative_to(root)} で違う"
            )

for e in errors:
    print(f"[NG] {e}")
print(f"{len(scripts)} files checked, {len(errors)} problem(s)")
sys.exit(1 if errors else 0)
