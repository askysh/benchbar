#!/usr/bin/env python3
"""Write the versions of scripts/tool-pins/.pre-commit-config.yaml where they are used.

    python3 -I scripts/sync-tool-pins.py           change the files that differ
    python3 -I scripts/sync-tool-pins.py --check   change nothing, exit 1 if one differs

Dependabot moves a `rev` in that file. This script takes the new version to
the shell scripts, the workflow, the docs and the tests that name it. A tool
that is downloaded has a sha256 per archive: each archive of the new version
is downloaded and hashed, and the sum must equal the digest GitHub shows for a
release asset, where it shows one. --check reads files only, no network.
"""
import hashlib
import json
import os
import re
import sys
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PINS = "scripts/tool-pins/.pre-commit-config.yaml"
CI_TOOL = "scripts/ci-install-tool.sh"
LINUX = "00-linux-system-deps.sh"
VER = r"([0-9]+\.[0-9]+\.[0-9]+)"

# repository -> the places that name its version: (file, pattern with the
# version as its one group). A pattern may match several times in a file, and
# must match at least once.
USES = {
    "koalaman/shellcheck": [(CI_TOOL, r"(?m)^SHELLCHECK_VERSION=" + VER + "$")],
    "yonaskolb/XcodeGen": [(CI_TOOL, r"(?m)^XCODEGEN_VERSION=" + VER + "$")],
    "rhysd/actionlint": [(CI_TOOL, r"(?m)^ACTIONLINT_VERSION=" + VER + "$")],
    "zizmorcore/zizmor": [(CI_TOOL, r"(?m)^ZIZMOR_VERSION=" + VER + "$")],
    "golang/vuln": [(".github/workflows/ci.yml", r"golang\.org/x/vuln/cmd/govulncheck@v" + VER)],
    "oven-sh/bun": [("site/.bun-version", r"(?m)^" + VER + "$")],
    "astral-sh/uv": [
        (LINUX, r"(?m)^UV_VERSION=" + VER + "$"),
        ("lib/frappe-local/bench.sh", r"astral\.sh/uv/" + VER + r"/install\.sh"),
        ("tests/test-install-linux.sh", r"uv/releases/download/" + VER + "/"),
    ],
    "Schniz/fnm": [
        (LINUX, r"(?m)^FNM_VERSION=" + VER + "$"),
        ("tests/test-install-linux.sh", r"Schniz/fnm/v" + VER + "/"),
        ("tests/test-install-linux.sh", r"--release v" + VER),
    ],
    # not BASELINE_BENCH of scripts/ci-real.sh: the 0.8.3 baseline never moves
    "frappe/bench": [("lib/frappe-local/ui.sh", r"(?m)^FL_PIN_FRAPPE_BENCH=" + VER + "$")]
    + [
        (f, r"frappe-bench==" + VER)
        for f in (
            "docs/reference/configuration.md",
            "docs/reference/doctor/bench-checks.md",
            "tests/test-doctor.sh",
            "tests/test-phases.sh",
            "tests/test-profile-v16.sh",
        )
    ],
    "yarnpkg/yarn": [("lib/frappe-local/ui.sh", r"(?m)^FL_PIN_YARN=" + VER + "$")]
    + [
        (f, r"yarn@" + VER)
        for f in (
            "docs/reference/doctor/bench-checks.md",
            "tests/mocks/npm",
            "tests/test-doctor-linux.sh",
            "tests/test-repair.sh",
        )
    ],
}
# the tools of ci-install-tool.sh, by the name of their case branch
CI_TOOLS = {
    "koalaman/shellcheck": "shellcheck",
    "yonaskolb/XcodeGen": "xcodegen",
    "rhysd/actionlint": "actionlint",
    "zizmorcore/zizmor": "zizmor",
}
# the installers of 00-linux-system-deps.sh: the variable prefix
INSTALLERS = {"astral-sh/uv": "UV", "Schniz/fnm": "FNM"}


def die(text):
    sys.exit("sync-tool-pins: " + text)


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8", newline="") as f:
        return f.read()


def pins():
    out = {}
    for repo, rev in re.findall(r"(?m)^  - repo: https://github\.com/(\S+)\n    rev: (\S+)$", read(PINS)):
        m = re.fullmatch(r"(?:bun-)?v?" + VER, rev)
        if not m:
            die(f"{repo}: the rev {rev} is not an X.Y.Z release tag")
        out[repo] = (rev, m.group(1))
    if set(out) != set(USES):
        die(f"{PINS} and USES of this script name different tools: {sorted(set(out) ^ set(USES))}")
    return out


def sub_group(text, pattern, value):
    """Replace group 1 of every match."""
    return re.sub(pattern, lambda m: m.group(0)[: m.start(1) - m.start()] + value + m.group(0)[m.end(1) - m.start():], text)


def download_sum(url):
    print(f"  {url}")
    h = hashlib.sha256()
    with urllib.request.urlopen(url, timeout=60) as r:
        for chunk in iter(lambda: r.read(1 << 20), b""):
            h.update(chunk)
    got = h.hexdigest()
    m = re.fullmatch(r"https://github\.com/([^/]+/[^/]+)/releases/download/([^/]+)/(.+)", url)
    if m:
        api = f"https://api.github.com/repos/{m.group(1)}/releases/tags/{m.group(2)}"
        with urllib.request.urlopen(api, timeout=60) as r:
            digests = {a["name"]: a.get("digest") for a in json.load(r)["assets"]}
        want = digests.get(m.group(3))
        if want and want != "sha256:" + got:
            die(f"{url}: the file is sha256:{got}, GitHub says {want}; nothing written")
    return got


def new_ci_tool_sums(text, tool, version):
    block = re.search(r"(?ms)^    " + tool + r"\)\n.*?(?=^    \w+\)\n|^  esac$)", text).group(0)
    base = re.search(r'(?m)^ +base="([^"]+)"$', block)

    def one(m):
        url = m.group(1).replace("${base}", base.group(1) if base else "").replace("${VERSION}", version)
        return m.group(0).replace(m.group(2), download_sum(url))

    changed, n = re.subn(r'URL="([^"]+)";?\s+SUM=([0-9a-f]{64})', one, block)
    if not n:
        die(f"no archive of {tool} found in {CI_TOOL}")
    return text.replace(block, changed)


def new_installer_sum(text, prefix, version):
    url = re.search(r'(?m)^' + prefix + r'_INSTALLER_URL="\$\{' + prefix + r'_INSTALLER_URL:-(.+)\}"$', text).group(1)
    total = download_sum(url.replace("${" + prefix + "_VERSION}", version))
    return sub_group(text, prefix + r"_INSTALLER_SHA256:-([0-9a-f]{64})", total)


def main():
    if sys.argv[1:] not in ([], ["--check"]):
        die("usage: sync-tool-pins.py [--check]")
    check = sys.argv[1:] == ["--check"]
    files, stale, bumped = {}, [], set()
    for repo, (_, version) in pins().items():
        for path, pattern in USES[repo]:
            text = files.setdefault(path, read(path))
            found = [m.group(1) for m in re.finditer(pattern, text)]
            if not found:
                die(f"{path} no longer names the version of {repo} (pattern {pattern}): update USES")
            for old in sorted(set(found) - {version}):
                stale.append(f"{path}: {repo} is {old}, {PINS} says {version}")
                bumped.add(repo)
            files[path] = sub_group(text, pattern, version)
    if check:
        if stale:
            print("\n".join(stale))
            print("run: python3 -I scripts/sync-tool-pins.py")
            sys.exit(1)
        print("tool pins: ok")
        return
    for repo in sorted(bumped):
        version = pins()[repo][1]
        print(f"{repo} {version}")
        if repo in CI_TOOLS:
            files[CI_TOOL] = new_ci_tool_sums(files[CI_TOOL], CI_TOOLS[repo], version)
        if repo in INSTALLERS:
            old = re.search(INSTALLERS[repo] + r"_INSTALLER_SHA256:-([0-9a-f]{64})", files[LINUX]).group(1)
            files[LINUX] = new_installer_sum(files[LINUX], INSTALLERS[repo], version)
            new = re.search(INSTALLERS[repo] + r"_INSTALLER_SHA256:-([0-9a-f]{64})", files[LINUX]).group(1)
            path = "tests/test-install-linux.sh"
            files[path] = files[path].replace(old, new)
    for path, text in files.items():
        if text != read(path):
            with open(os.path.join(ROOT, path), "w", encoding="utf-8", newline="") as f:
                f.write(text)
            print(f"changed {path}")
    if not bumped:
        print("unchanged: every pin matches")


if __name__ == "__main__":
    main()
