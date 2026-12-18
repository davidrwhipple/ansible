#!/usr/bin/env python3
"""usage-to-md.py - makes docs/USAGE.md from usage.txt (the same guide, formatted).

usage.txt is the one to edit; then run:  python3 tools/usage-to-md.py
Section headings (a line + dashes) become "## ...", step
headings ("  STEP 1  ...", "  THE VCENTER ACCOUNT") become "### ...".
Plain paragraphs stay text; anything with commands, examples or columns
goes in a fixed-width block, exactly as in usage.txt.
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SUBHEAD = re.compile(r"^  (STEP \d+|BEFORE YOU START|OPTIONAL|THE [A-Z0-9 ]+)")
FIXES = {"Vcenter": "vCenter", "Pdf": "PDF", "Ssh": "SSH"}


def sentence_case(text):
    """'FIRST-TIME SETUP (do once)' -> 'First-time setup (do once)'."""
    words = []
    for word in text.split(" "):
        words.append(word.lower() if word.isupper() else word)
    out = " ".join(words)
    out = out[:1].upper() + out[1:]
    for wrong, right in FIXES.items():
        out = re.sub(r"\b%s\b" % wrong, right, out)
        out = re.sub(r"\b%s\b" % wrong.lower(), right, out)
    return out


def is_prose(lines):
    """A paragraph of plain sentences: indent 2, no lined-up columns."""
    for line in lines:
        if not line.startswith("  ") or line.startswith("   "):
            return False
        if re.search(r"\S {2,}\S", line.strip()) or line.strip().startswith("$"):
            return False
    return True


def main():
    with open(os.path.join(HERE, "usage.txt")) as handle:
        lines = handle.read().split("\n")
    # The title: the tool's name, the first word of usage.txt's first line.
    name = lines[0].split()[0].lower()
    out = ["# " + name[:1].upper() + name[1:] + ": how to use it", "",
           "<!-- Made from usage.txt by tools/usage-to-md.py: edit usage.txt"
           " instead. -->", ""]
    i = 2  # skip the title and its ===== line
    paragraph = []
    block = []  # lines of the current fixed-width block

    def flush_block():
        if block:
            while block and not block[-1].strip():
                block.pop()
            indent = min(len(l) - len(l.lstrip()) for l in block if l.strip())
            out.extend(["```text"] + [l[indent:] for l in block] + ["```", ""])
            block.clear()

    def flush_paragraph():
        if not paragraph:
            return
        if is_prose(paragraph):
            flush_block()
            out.extend([l.strip() for l in paragraph] + [""])
        else:
            if block:
                block.append("")
            block.extend(paragraph)
        paragraph.clear()

    while i < len(lines):
        line = lines[i]
        following = lines[i + 1] if i + 1 < len(lines) else ""
        if line and not line.startswith(" ") and re.match(r"^-+$", following) \
                and len(following) == len(line):
            flush_paragraph()
            flush_block()
            out.extend(["## " + sentence_case(line), ""])
            i += 2
            continue
        if SUBHEAD.match(line) and not following.strip():
            flush_paragraph()
            flush_block()
            title = re.sub(r" {2,}", ": ", line.strip(), count=1)
            title = re.sub(r" {2,}", " ", title)
            head = title.split(":")[0]
            title = sentence_case(head) + title[len(head):]
            out.extend(["### " + title, ""])
            i += 1
            continue
        if line.strip():
            paragraph.append(line)
        else:
            flush_paragraph()
        i += 1
    flush_paragraph()
    flush_block()
    while out and not out[-1]:
        out.pop()
    with open(os.path.join(HERE, "docs", "USAGE.md"), "w") as handle:
        handle.write("\n".join(out) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
