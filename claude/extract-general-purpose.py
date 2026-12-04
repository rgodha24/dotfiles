# Pull the built-in general-purpose subagent out of the claude-code binary and
# re-emit it as ~/.claude/agents/general-purpose.md with extra frontmatter.
# usage: extract-general-purpose.py <claude binary> <autoCompactWindow> <out.md>
#
# claude-code ships as a bun-compiled native binary. two bundle layouts exist:
#   - older builds: the minified JS source is embedded as readable ASCII, with
#     agentType:"general-purpose",whenToUse:"..." and a `return\`...\`` prompt
#     function just before it
#   - newer builds (~2.1.34x+): string literals are interned without delimiters
#     or surrounding syntax; the prompt is one UTF-16LE string starting with
#     "You are an agent for Claude Code" and the whenToUse/description is one
#     ASCII string starting with "General-purpose agent for researching"
import json
import re
import sys

binary, window, out = sys.argv[1], int(sys.argv[2]), sys.argv[3]
data = open(binary, "rb").read()


def die(msg):
    sys.exit(f"extract-general-purpose: {msg} (claude-code bundle layout changed?)")


def extract_ascii_source():
    # old layout: agent definition is readable minified JS
    anchor = data.find(b'agentType:"general-purpose",whenToUse:"')
    if anchor < 0:
        return None
    m = re.compile(rb'whenToUse:("(?:[^"\\]|\\.)*")').match(data, anchor + len(b'agentType:"general-purpose",'))
    if not m:
        die("whenToUse not found")
    description = json.loads(m.group(1).decode())

    # the prompt function immediately precedes the definition:
    #   function X(){return`${"You are an agent ..."} ... ${`Your strengths: ...`}`}var Y={agentType:...
    start = data.rfind(b"You are an agent for Claude Code", 0, anchor)
    ret = data.rfind(b"return`", 0, start)
    end = data.rfind(b"`}var ", 0, anchor)
    if min(start, ret, end) < 0 or not (ret < start < end) or anchor - ret > 20000:
        die("prompt function not found")
    body = data[ret + len(b"return`") : end].decode()

    # only literal interpolations are expected: ${"..."} and ${`...`}
    body = re.sub(r'\$\{("(?:[^"\\]|\\.)*")\}', lambda m: json.loads(m.group(1)), body)
    body = re.sub(r"\$\{`([^`$]*)`\}", lambda m: m.group(1), body, flags=re.S)
    if "${" in body or "`" in body:
        die("prompt has non-literal interpolation")
    prompt = re.sub(r"\\u([0-9a-fA-F]{4})", lambda m: chr(int(m.group(1), 16)), body)
    prompt = prompt.replace("\\`", "`").replace("\\$", "$").replace("\\\\", "\\")
    return description, prompt


# code units allowed while scanning an interned UTF-16 prompt string: printable
# ASCII, tab/newline/CR, and the usual typographic punctuation
UTF16_ALLOWED = {0x2014, 0x2018, 0x2019, 0x201C, 0x201D, 0x2026, 0x00A0, 0x2022}


def extract_interned():
    # new layout: interned strings, no surrounding JS syntax
    m = re.search(rb"General-purpose agent for researching[ -~]{0,400}?perform the search for you\.", data)
    if not m:
        return None
    description = m.group(0).decode()

    start = data.find("You are an agent for Claude Code".encode("utf-16-le"))
    if start < 0:
        return None
    units = []
    i = start
    while i + 2 <= len(data):
        c = int.from_bytes(data[i : i + 2], "little")
        if not ((0x20 <= c <= 0x7E) or c in (9, 10, 13) or c in UTF16_ALLOWED):
            break
        units.append(c)
        i += 2
    prompt = "".join(map(chr, units))
    return description, prompt


extracted = extract_ascii_source()
if extracted is None:
    extracted = extract_interned()
if extracted is None:
    die("general-purpose agent definition not found")
description, prompt = extracted

if "You are an agent for Claude Code" not in prompt or len(prompt) < 200:
    die("extracted prompt looks wrong")

frontmatter = {
    "name": "general-purpose",
    "description": description,
    "tools": "*",
    "autoCompactWindow": window,
}
with open(out, "w") as f:
    f.write("---\n")
    for k, v in frontmatter.items():
        f.write(f"{k}: {json.dumps(v, ensure_ascii=False)}\n")
    f.write("---\n\n" + prompt.strip() + "\n")
