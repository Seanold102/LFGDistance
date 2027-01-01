#!/usr/bin/env python3
"""Checks WoW: Forever addons against the live client and the test realm (PTR).

Usage:   python3 check_addons.py PATH [PATH ...]
PATH is a folder with a .toc file, or a folder that holds several addon folders.
Needs Python 3.8+ and, for the best results, luac5.1 (Ubuntu: apt install lua5.1).

It answers three questions for each addon:
  1. Does the .toc list the live interface number, and the PTR number?
  2. Does the addon call something the live client does not have?
  3. Does it use something that exists today but is gone on the PTR?
Exit code: 0 = nothing to do, 1 = action needed, 2 = could not check.
"""
import os, re, shutil, subprocess, sys, urllib.error, urllib.request

RAW = "https://raw.githubusercontent.com/Ketho/BlizzardInterfaceResources/{}/Resources/{}.lua"
VERSION = "https://raw.githubusercontent.com/Gethe/wow-ui-source/{}/version.txt"
SOURCE = "https://raw.githubusercontent.com/Gethe/wow-ui-source/{}/{}"
LIVE, PTR = "forever", "forever_ptr"
LISTS = ["GlobalAPI", "Events", "FrameXML", "Frames", "Mixins", "Templates", "WidgetAPI", "LuaEnum", "AtlasInfo"]
# Blizzard tables and values that the published lists leave out.
KNOWN = set("""_G assert error ipairs pairs next pcall print select string math table tonumber tostring type unpack
setmetatable getmetatable rawget rawset xpcall loadstring Enum SlashCmdList Settings ITEM_QUALITY_COLORS UIParent
GameTooltip StaticPopupDialogs hash_SlashCmdList date time""".split())


def get(url):
    with urllib.request.urlopen(url, timeout=30) as reply:
        return reply.read().decode("utf-8", "replace")


def load(branch):
    """All names the client knows, as one set, plus its version and interface number."""
    names = set()
    for item in LISTS:
        names.update(re.findall(r"[A-Za-z_][\w.\-]*", get(RAW.format(branch, item))))
    version = get(VERSION.format(branch)).strip()
    major, minor, patch = (int(n) for n in version.split(".")[:3])
    return names, version, major * 10000 + minor * 100 + patch


def find_addons(paths):
    for path in paths:
        for folder in [path] + sorted(os.path.join(path, d) for d in os.listdir(path)):
            if os.path.isdir(folder):
                tocs = sorted(f for f in os.listdir(folder) if f.endswith(".toc"))
                if tocs:
                    yield folder, os.path.join(folder, tocs[0])


def strip_comments(code):
    code = re.sub(r"--\[\[.*?\]\]", "", code, flags=re.S)
    return re.sub(r"--[^\n]*", "", code)


def used_names(folder):
    api, loose, global_reads, global_writes = set(), set(), set(), set()
    luac = shutil.which("luac5.1")
    for root, folders, files in os.walk(folder):
        folders[:] = [d for d in folders if d != "tests" and not d.startswith(".")]
        for name in files:
            if not name.endswith(".lua"):
                continue
            path = os.path.join(root, name)
            with open(path, encoding="utf-8-sig") as handle:
                code = strip_comments(handle.read())
            for alias, full in re.findall(r"local\s+(\w+)\s*=\s*(C_\w+)\s*$", code, flags=re.M):
                code = re.sub(r"(?<![\w.])%s\.(?=\w)" % alias, full + ".", code)
            api.update(re.findall(r"(?<![\w.])C_\w+\.\w+", code))
            api.update(re.findall(r"RegisterEvent\(\s*\"(\w+)\"", code))
            loose.update(re.findall(r"\"([A-Z][A-Z0-9]*_[A-Z0-9_]+)\"", code))      # event names in tables
            loose.update(re.findall(r":([A-Z]\w+)\(", code))                          # frame methods
            loose.update(re.findall(r"\"(\w+Template)\"", code))
            loose.update(re.findall(r"SetAtlas\(\"([\w\-]+)\"", code))
            if luac:
                done = subprocess.run([luac, "-l", "-l", "-p", path], capture_output=True, text=True)
                if done.returncode:
                    print("  SYNTAX ERROR:", done.stderr.strip())
                    api.add("(syntax error in %s)" % name)
                global_reads.update(re.findall(r"GETGLOBAL.*; (\w+)", done.stdout))
                global_writes.update(re.findall(r"SETGLOBAL.*; (\w+)", done.stdout))
    return api, loose, {g for g in global_reads - global_writes - KNOWN if not g.startswith("C_")}


def watched_changes(toc_text):
    """'## X-Watch: path, path' names Blizzard files the addon leans on. Reports those the PTR changes."""
    match = re.search(r"^## X-Watch:\s*(.+)$", toc_text, flags=re.M)
    changed = []
    for path in [p.strip() for p in match.group(1).split(",")] if match else []:
        texts = []
        for branch in (LIVE, PTR):
            try:
                texts.append(get(SOURCE.format(branch, path)))
            except urllib.error.HTTPError:
                texts.append(None)
        if texts[0] != texts[1]:
            changed.append(path)
    return changed


def main(paths):
    try:
        live, live_version, live_number = load(LIVE)
        ptr, ptr_version, ptr_number = load(PTR)
    except (urllib.error.URLError, ValueError) as err:
        print("Could not read the client data:", err)
        return 2
    print("Live %s = interface %d\nPTR  %s = interface %d" % (live_version, live_number, ptr_version, ptr_number))
    if not shutil.which("luac5.1"):
        print("luac5.1 not found: plain global functions are not checked")
    # After a patch goes live, the PTR branch can be older than live. Then only live counts.
    ptr_ahead = ptr_number > live_number
    action, found = False, False
    for folder, toc in find_addons(paths):
        found = True
        print("\n%s" % os.path.basename(os.path.abspath(folder)))
        with open(toc, encoding="utf-8-sig") as handle:
            text = handle.read()
        match = re.search(r"^## Interface:\s*(.+)$", text, flags=re.M)
        numbers = [int(n) for n in re.findall(r"\d+", match.group(1))] if match else []
        problems = []
        if live_number not in numbers:
            problems.append("add %d to ## Interface, the live client treats the addon as out of date" % live_number)
        if ptr_ahead and ptr_number not in numbers:
            problems.append("add %d to ## Interface before the next patch" % ptr_number)
        api, loose, global_reads = used_names(folder)
        for name in sorted(api):
            if name not in live:
                problems.append("not in the live client: " + name)
        for name in sorted(g for g in global_reads if g not in live):
            problems.append("unknown global (a typo, or from another addon): " + name)
        if ptr_ahead:
            for name in sorted(n for n in api | loose | global_reads if n in live and n not in ptr):
                problems.append("gone on the PTR: " + name)
        for problem in problems:
            print("  ACTION:", problem)
        if ptr_ahead:
            for path in watched_changes(text):
                print("  REVIEW: the next patch changes", path)
        action = action or bool(problems)
        if not problems:
            print("  OK, %d API names checked" % len(api | loose | global_reads))
    if not found:
        print("No .toc file found in:", *paths)
        return 2
    return 1 if action else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:] or ["."]))
