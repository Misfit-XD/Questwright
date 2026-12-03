"""Checks addon files against Lua 5.1 limits that the tests (run on Lua 5.3
through fengari) cannot catch. WoW uses Lua 5.1: a function may use at most
60 upvalues (locals of enclosing scopes) and a scope may hold at most 200
locals. Breaking either makes the whole file fail to load in the game.

This is a text scan, not a parser: it counts file-level locals used inside
each function that starts at column 0, which is an upper bound on its
upvalues. Run: python tools/check_lua51.py Questwright
"""
import os
import re
import sys

MAX_UPVALUES = 60
MAX_LOCALS = 200
MARGIN = 6  # warn before the hard limit


def check(path):
    src = open(path, encoding="utf-8").read()
    src = re.sub(r'--\[\[.*?\]\]', '', src, flags=re.S)
    src = re.sub(r'--[^\n]*', '', src)
    src = re.sub(r'"(\\.|[^"\\])*"', '""', src)
    src = re.sub(r"'(\\.|[^'\\])*'", "''", src)
    lines = src.split("\n")
    tops = set()
    for line in lines:
        m = re.match(r'local function (\w+)', line)
        if m:
            tops.add(m.group(1))
            continue
        m = re.match(r'local ([\w, ]+?)(=|$)', line)
        if m:
            tops.update(n.strip() for n in m.group(1).split(',') if n.strip())
    problems = []
    if len(tops) > MAX_LOCALS - MARGIN:
        problems.append(f"{path}: {len(tops)} file-level locals (limit {MAX_LOCALS})")
    for i, head in enumerate(lines):
        m = re.match(r'(?:local function (\w+)|(\w+) = function|function ([\w.:]+))', head)
        if not m:
            continue
        name = m.group(1) or m.group(2) or m.group(3)
        if re.search(r'\bend\s*$', head):
            j = i
        else:
            j = i + 1
            while j < len(lines) and not re.match(r'end\b', lines[j]):
                j += 1
        body = "\n".join(lines[i + 1:j + 1]) + head.split(")", 1)[-1]
        used = set(re.findall(r'(?<![\.:\w])([A-Za-z_]\w*)', body)) & tops
        used.discard("_")
        if len(used) > MAX_UPVALUES - MARGIN:
            problems.append(f"{path}:{i + 1}: {name} uses {len(used)} file-level locals (limit {MAX_UPVALUES})")
    return problems


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "Questwright"
    problems = []
    for folder, _, files in os.walk(root):
        for file in files:
            if file.endswith(".lua") and file != "Data.lua":
                problems += check(os.path.join(folder, file))
    for problem in problems:
        print(problem)
    print("Lua 5.1 limits: " + ("ok" if not problems else f"{len(problems)} problem(s)"))
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
