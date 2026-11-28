"""Dependency-free PO editing pipeline and standard GNU MO compiler for HQJP."""
from __future__ import annotations
import argparse
import ast
import base64
from collections import Counter
import csv
from dataclasses import dataclass, field
import json
from pathlib import Path
import re
import struct


@dataclass
class Entry:
    context: str = ""
    msgid: str = ""
    msgstr: str = ""
    flags: set[str] = field(default_factory=set)
    comments: list[str] = field(default_factory=list)
    obsolete: bool = False


def read_po(path: Path) -> list[Entry]:
    entries, current, active, seen = [], Entry(), None, False
    def finish():
        nonlocal current, active, seen
        if seen:
            entries.append(current)
        current, active, seen = Entry(), None, False
    for number, raw in enumerate(path.read_text(encoding="utf-8-sig").splitlines(), 1):
        line = raw.strip()
        if not line:
            finish()
            continue
        if line.startswith("#~"):
            current.obsolete = True
            line = line[2:].lstrip()
        if line.startswith("#, "):
            current.flags.update(x.strip() for x in line[3:].split(","))
            continue
        if line.startswith("#"):
            if line.startswith("#. "):
                current.comments.append(line[3:])
            continue
        match = re.match(r'^(msgctxt|msgid|msgstr)\s+(".*")$', line)
        if match:
            active = {"msgctxt": "context", "msgid": "msgid", "msgstr": "msgstr"}[match[1]]
            if active == "context" and seen:
                finish()
                active = "context"
            elif active == "msgid" and seen:
                finish()
                active = "msgid"
            setattr(current, active, ast.literal_eval(match[2]))
            seen |= active == "msgid"
        elif line.startswith('"') and active:
            setattr(current, active, getattr(current, active) + ast.literal_eval(line))
        else:
            raise ValueError(f"{path}:{number}: unsupported PO syntax (singular entries only): {line}")
    finish()
    keys = [(e.context, e.msgid) for e in entries if not e.obsolete]
    if len(keys) != len(set(keys)):
        raise ValueError("Duplicate active msgctxt/msgid in PO")
    return entries


def quote(value: str) -> str:
    return json.dumps(value, ensure_ascii=False)


def write_po(entries: list[Entry], path: Path):
    path.parent.mkdir(parents=True, exist_ok=True)
    blocks = []
    for e in entries:
        lines = ["#. " + c.replace("\n", " ") for c in e.comments]
        if e.flags:
            lines.append("#, " + ", ".join(sorted(e.flags)))
        prefix = "#~ " if e.obsolete else ""
        if e.context:
            lines.append(prefix + "msgctxt " + quote(e.context))
        lines += [prefix + "msgid " + quote(e.msgid), prefix + "msgstr " + quote(e.msgstr)]
        blocks.append("\n".join(lines))
    path.write_text("\n\n".join(blocks) + "\n", encoding="utf-8")


HEADER = ("Project-Id-Version: HellishQuartJP 2.0\nLanguage: ja\nMIME-Version: 1.0\n"
          "Content-Type: text/plain; charset=UTF-8\nContent-Transfer-Encoding: 8bit\n"
          "Plural-Forms: nplurals=1; plural=0;\n")


def placeholders(text: str) -> Counter:
    # Preserve I2 parameters and .NET format items, while allowing their order to change.
    pattern = r"\{\[[^\]]+\]\}|\[i2p_[^\]]+\]|(?<!\{)\{(?:\d+|[A-Za-z_]\w*)(?:[,:][^{}]*)?\}(?!\})"
    return Counter(re.findall(pattern, text))


def legacy(path: Path) -> dict[str, str]:
    result = {}
    def decode(s):
        return s.replace(r"\n", "\n").replace(r"\r", "\r").replace("%3D", "=")
    for line in path.read_text(encoding="utf-8-sig").splitlines():
        if not line or line.startswith(("//", "#", "r:", "sr:")) or "=" not in line:
            continue
        english, japanese = line.split("=", 1)
        if english and japanese:
            result[decode(english)] = decode(japanese)
    return result


def merge_dump(dump: Path, old: list[Entry], manual: dict[str, str]) -> list[Entry]:
    prior = {(e.context, e.msgid): e for e in old if not e.obsolete and e.msgid}
    by_context = {e.context: e for e in old if not e.obsolete and e.context.startswith("i2:")}
    result = [Entry(msgstr=HEADER)]
    seen = set()
    def add(e: Entry):
        key = (e.context, e.msgid)
        if key in seen:
            return
        seen.add(key)
        previous = prior.get(key)
        if previous:
            e.msgstr, e.flags = previous.msgstr, previous.flags.copy()
        elif e.context in by_context:
            previous = by_context[e.context]
            e.msgstr = previous.msgstr
            if e.msgstr:
                e.flags.add("fuzzy")
                e.comments.append("Previous English: " + quote(previous.msgid))
        if e.msgstr and placeholders(e.msgid) != placeholders(e.msgstr):
            e.flags.add("fuzzy")
            e.comments.append("Review format parameters before compiling.")
        result.append(e)
    with dump.open(encoding="utf-8-sig", newline="") as stream:
        for row in csv.DictReader(stream, delimiter="\t"):
            values = {k: base64.b64decode(v, validate=True).decode("utf-8") for k, v in row.items()}
            en, ja = values["english"], values["japanese"]
            translated = manual.get(en)
            e = Entry(values["context"], en, translated if translated is not None else ja)
            if translated is None and ja:
                e.flags.add("fuzzy")
                e.comments.append("Existing game Japanese; review and remove fuzzy to use.")
            if values["description"]:
                e.comments.append(values["description"])
            add(e)
    fallback = dict(manual)
    # I2 exports cannot observe hard-coded UI strings. Keep their PO entries on
    # later imports even when the one-time legacy seed is no longer supplied.
    for e in prior.values():
        if e.context == "text":
            fallback.setdefault(e.msgid, e.msgstr)
    for en, ja in sorted(fallback.items()):
        add(Entry("text", en, ja, comments=["Exact UI text fallback; imported from the existing project dictionary."]))
    for key, e in prior.items():
        if key not in seen:
            result.append(Entry(e.context, e.msgid, e.msgstr, e.flags, e.comments, obsolete=True))
    return result


def compile_mo(entries: list[Entry], path: Path, include_fuzzy: bool = False):
    messages = {"": HEADER}
    for e in entries:
        if e.obsolete or ("fuzzy" in e.flags and not include_fuzzy) or not e.msgid or not e.msgstr:
            continue
        if "\0" in e.context + e.msgid + e.msgstr or "\x04" in e.context + e.msgid:
            raise ValueError("NUL/EOT cannot occur in MO keys or values")
        if placeholders(e.msgid) != placeholders(e.msgstr):
            raise ValueError(f"Format parameters differ: {e.context}: {e.msgid!r}")
        key = e.context + "\x04" + e.msgid if e.context else e.msgid
        if key in messages:
            raise ValueError("Duplicate MO key: " + key)
        messages[key] = e.msgstr
    items = sorted((k.encode("utf-8"), v.encode("utf-8")) for k, v in messages.items())
    n, originals, translated = len(items), bytearray(), bytearray()
    ot, tt, strings = 28, 28 + len(items) * 8, 28 + len(items) * 16
    original_table, translated_table = [], []
    for key, _ in items:
        original_table.append((len(key), strings + len(originals)))
        originals += key + b"\0"
    for _, value in items:
        translated_table.append((len(value), strings + len(originals) + len(translated)))
        translated += value + b"\0"
    header = struct.pack("<7I", 0x950412DE, 0, n, ot, tt, 0, 0)
    tables = b"".join(struct.pack("<2I", *x) for x in original_table + translated_table)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(header + tables + originals + translated)
    return n - 1


def main():
    parser = argparse.ArgumentParser(__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    extract = sub.add_parser("import", help="Merge runtime English/Japanese dump into editable PO")
    extract.add_argument("dump", type=Path)
    extract.add_argument("po", type=Path)
    extract.add_argument("--legacy", type=Path)
    build = sub.add_parser("compile", help="Compile translations into standard GNU MO")
    build.add_argument("po", type=Path)
    build.add_argument("mo", type=Path)
    build.add_argument("--include-fuzzy", action="store_true", help="Include fuzzy translations without changing PO flags")
    args = parser.parse_args()
    if args.command == "import":
        old = read_po(args.po) if args.po.exists() else []
        entries = merge_dump(args.dump, old, legacy(args.legacy) if args.legacy else {})
        write_po(entries, args.po)
        print(f"PO: {len(entries)-1} entries; {sum('fuzzy' in e.flags for e in entries)} fuzzy; {args.po}")
    else:
        count = compile_mo(read_po(args.po), args.mo, include_fuzzy=args.include_fuzzy)
        print(f"MO: {count} translations; {args.mo}")


if __name__ == "__main__":
    main()
