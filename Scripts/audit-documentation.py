#!/usr/bin/env python3
"""Checks public documentation for broken links and drifting release claims.

Release model
-------------
Two versions are tracked separately:

* the *source version* — CFBundleShortVersionString/CFBundleVersion in
  Resources/Info.plist, i.e. what this tree builds;
* the *latest published release* — the first dated `## X.Y.Z — YYYY-MM-DD`
  heading in CHANGELOG.md, i.e. what users can download.

When they differ, the source version is in development: CHANGELOG.md must
start with `## Unreleased — <source version>` and the first line of
docs/RELEASE_NOTES_<source version>.md must say "Unreleased". Documents state
both versions with the fixed phrases in `version_claims`, and download links
must point at the published release. `--require-released` (used by the
release preflight) additionally fails while the source version is unreleased.

Links
-----
Inline links and images, reference-style links and definitions, and HTML
`href`/`src` attributes are resolved outside code blocks. Local targets must
exist, `#anchors` into Markdown files must match a heading, and links to this
repository's files on GitHub must exist in the tree.
"""

from __future__ import annotations

import argparse
import plistlib
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import unquote


ROOT = Path(
    subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip()
)
REPOSITORY_URL = "https://github.com/mayankhansraj12/KeyFlow"

SEMVER = r"\d+\.\d+\.\d+"
RELEASED_HEADING = re.compile(rf"^## ({SEMVER}) — (\d{{4}}-\d{{2}}-\d{{2}})\s*$", re.M)
UNRELEASED_HEADING = re.compile(rf"^## Unreleased — ({SEMVER})\s*$", re.M)
ANY_VERSION_HEADING = re.compile(r"^## .*$", re.M)

FENCE = re.compile(r"^ {0,3}(`{3,}|~{3,}).*?^ {0,3}\1[ \t]*$", re.M | re.S)
INLINE_CODE = re.compile(r"(`+)(?:(?!\1).)+?\1", re.S)
HTML_COMMENT = re.compile(r"<!--.*?-->", re.S)
INLINE_LINK = re.compile(
    r"!?\[(?:[^\[\]\\]|\\.|\[[^\[\]]*\])*\]\(\s*(<[^>\n]*>|[^\s()<>]+(?:\([^\s()]*\)[^\s()<>]*)*)"
    r"(?:\s+(?:\"[^\"]*\"|'[^']*'|\([^)]*\)))?\s*\)"
)
REFERENCE_DEFINITION = re.compile(r"^ {0,3}\[([^\]]+)\]:\s*(<[^>\n]*>|\S+)", re.M)
REFERENCE_USE = re.compile(r"(?<!\\)\[((?:[^\[\]\\]|\\.)+)\]\[([^\[\]]*)\]")
HTML_ATTRIBUTE = re.compile(
    r"<[A-Za-z][A-Za-z0-9-]*\b[^>]*?\s(?:href|src)\s*=\s*(?:\"([^\"]*)\"|'([^']*)')", re.S
)
HTML_ANCHOR = re.compile(r"<[^>]+\s(?:id|name)\s*=\s*[\"']([^\"']+)[\"']")
HEADING = re.compile(r"^ {0,3}(#{1,6})[ \t]+(.+?)[ \t#]*$", re.M)
STATED_TEST_COUNT = re.compile(
    r"\b\d[\d,]*(?:[\s-][A-Za-z][\w/-]*){0,3}[\s-](?:tests?|test\s+cases|budget\s+cases)\b", re.I
)
VERSIONED_ASSET = re.compile(
    r"releases/download/v(" + SEMVER + r")/KeyFlow-(" + SEMVER + r")\.(?:dmg|zip)"
)


def repository_markdown() -> list[Path]:
    names = subprocess.check_output(
        ["git", "ls-files", "--cached", "--others", "--exclude-standard", "*.md"],
        cwd=ROOT,
        text=True,
    ).splitlines()
    paths = [ROOT / name for name in sorted(set(names))]
    return [path for path in paths if path.is_file()]


def relative(path: Path) -> str:
    return str(path.relative_to(ROOT))


def without_code(text: str) -> str:
    """Blanks fenced code, inline code, and HTML comments, keeping offsets."""

    def blank(match: re.Match[str]) -> str:
        return re.sub(r"[^\n]", " ", match.group(0))

    text = FENCE.sub(blank, text)
    text = HTML_COMMENT.sub(blank, text)
    return INLINE_CODE.sub(blank, text)


def normalize_label(label: str) -> str:
    return re.sub(r"\s+", " ", label.strip()).lower()


def link_targets(text: str) -> tuple[list[str], list[str]]:
    """Returns (targets, errors) for every link form in prose."""
    prose = without_code(text)
    targets: list[str] = []
    errors: list[str] = []

    for match in INLINE_LINK.finditer(prose):
        targets.append(match.group(1))
    definitions = {}
    for match in REFERENCE_DEFINITION.finditer(prose):
        definitions[normalize_label(match.group(1))] = match.group(2)
        targets.append(match.group(2))
    for match in REFERENCE_USE.finditer(prose):
        label = match.group(2) or match.group(1)
        if normalize_label(label) not in definitions:
            errors.append(f"undefined reference link [{label}]")
    for match in HTML_ATTRIBUTE.finditer(prose):
        targets.append(match.group(1) if match.group(1) is not None else match.group(2))

    return [target.strip().strip("<>") for target in targets], errors


def github_slug(heading: str) -> str:
    text = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", heading)
    text = re.sub(r"<[^>]+>", "", text)
    text = text.replace("`", "").lower()
    text = re.sub(r"[^\w\- ]", "", text)
    return text.replace(" ", "-")


def anchors_for(path: Path, cache: dict[Path, set[str]]) -> set[str]:
    if path not in cache:
        text = path.read_text(encoding="utf-8")
        prose = FENCE.sub(lambda match: re.sub(r"[^\n]", " ", match.group(0)), text)
        anchors: set[str] = set()
        seen: dict[str, int] = {}
        for match in HEADING.finditer(prose):
            slug = github_slug(match.group(2))
            count = seen.get(slug, 0)
            seen[slug] = count + 1
            anchors.add(slug if count == 0 else f"{slug}-{count}")
        anchors.update(HTML_ANCHOR.findall(text))
        cache[path] = anchors
    return cache[path]


def check_target(source: Path, raw_target: str, anchor_cache: dict[Path, set[str]]) -> str | None:
    target = raw_target
    if not target or target.startswith("mailto:"):
        return None
    if target.startswith(REPOSITORY_URL + "/blob/") or target.startswith(REPOSITORY_URL + "/tree/"):
        parts = target[len(REPOSITORY_URL) + 1 :].split("/", 2)
        if len(parts) < 3:
            return None
        local = unquote(parts[2].split("#", 1)[0].split("?", 1)[0])
        if not (ROOT / local).exists():
            return f"repository URL points at a missing file: {target}"
        return None
    if re.match(r"^[A-Za-z][A-Za-z0-9+.-]*:", target) or target.startswith("//"):
        return None

    path_part, _, anchor = target.partition("#")
    path_part = unquote(path_part.split("?", 1)[0])
    if ".keyflow/" in path_part or path_part.startswith(".keyflow"):
        return "public documentation links to ignored internal state"
    resolved = (source.parent / path_part).resolve() if path_part else source
    if not resolved.exists():
        return f"missing local link {target}"
    if anchor and resolved.suffix.lower() == ".md":
        if unquote(anchor).lower() not in {value.lower() for value in anchors_for(resolved, anchor_cache)}:
            return f"missing anchor #{anchor} in {relative(resolved)}"
    return None


def parse_version(value: str) -> tuple[int, ...]:
    return tuple(int(part) for part in value.split("."))


def version_claims(version: str, build: str, published: str, unreleased: bool) -> dict[str, list[str]]:
    state = "unreleased" if unreleased else "released"
    return {
        "README.md": [
            f"Latest published release: KeyFlow `{published}`",
            f"This source tree: KeyFlow `{version}` ({state})",
        ],
        "docs/FEATURES.md": [
            f"This guide describes KeyFlow `{version}` ({state})",
            f"Latest published release: `{published}`",
        ],
        "docs/IMPLEMENTATION_STATUS.md": [
            f"Source version: `{version}` (`{build}`), {state}",
            f"Latest published release: `{published}`",
        ],
        "docs/PRODUCT_PLAN.md": [f"Latest published release: `{published}`"],
        "docs/SUPPORT.md": [f"Latest published release: KeyFlow `{published}`"],
        "docs/UPDATE_POLICY.md": [f"Latest published release: KeyFlow `{published}`"],
    }


def audit_release_model(version: str, build: str, require_released: bool) -> tuple[str, bool, list[str]]:
    errors: list[str] = []
    changelog = (ROOT / "CHANGELOG.md").read_text(encoding="utf-8")
    released = RELEASED_HEADING.findall(changelog)
    unreleased_versions = UNRELEASED_HEADING.findall(changelog)
    headings = ANY_VERSION_HEADING.findall(changelog)

    if not released:
        errors.append("CHANGELOG.md: no dated '## X.Y.Z — YYYY-MM-DD' release heading")
        return version, False, errors
    published = released[0][0]
    unreleased = version != published

    if len(unreleased_versions) > 1:
        errors.append("CHANGELOG.md: more than one '## Unreleased — X.Y.Z' section")
    if unreleased:
        if parse_version(version) <= parse_version(published):
            errors.append(
                f"Resources/Info.plist: source version {version} must be newer than the "
                f"latest published release {published}"
            )
        expected = f"## Unreleased — {version}"
        if not headings or headings[0].strip() != expected:
            errors.append(f"CHANGELOG.md: the first section must be '{expected}'")
        if require_released:
            errors.append(f"source version {version} is still unreleased (latest published: {published})")
    elif unreleased_versions:
        errors.append(f"CHANGELOG.md: version {version} is published but still has an Unreleased section")

    for notes_version, must_be_unreleased in ((version, unreleased), (published, False)):
        notes = ROOT / f"docs/RELEASE_NOTES_{notes_version}.md"
        if not notes.is_file():
            errors.append(f"missing release notes {relative(notes)}")
            continue
        title = notes.read_text(encoding="utf-8").splitlines()[0] if notes.stat().st_size else ""
        if must_be_unreleased and "unreleased" not in title.lower():
            errors.append(f"{relative(notes)}: the title must say 'Unreleased' until {notes_version} ships")
        if not must_be_unreleased and "unreleased" in title.lower():
            errors.append(f"{relative(notes)}: published release notes are still titled unreleased")

    for name, claims in version_claims(version, build, published, unreleased).items():
        text = (ROOT / name).read_text(encoding="utf-8")
        for claim in claims:
            if claim not in text:
                errors.append(f"{name}: missing version claim {claim!r}")

    return published, unreleased, errors


def audit_version_mentions(path: Path, text: str, version: str, published: str) -> list[str]:
    errors: list[str] = []
    name = relative(path)
    for match in re.finditer(r"Latest published release: (?:KeyFlow )?`([^`]+)`", text):
        if match.group(1) != published:
            errors.append(f"{name}: states latest published release {match.group(1)} instead of {published}")
    for match in re.finditer(r"(?:Source version: |This source tree: KeyFlow |describes KeyFlow )`([^`]+)`", text):
        if match.group(1) != version:
            errors.append(f"{name}: states source version {match.group(1)} instead of {version}")
    if "releases/latest/download/" in text:
        errors.append(
            f"{name}: 'releases/latest/download/<asset>' breaks when the asset name changes; "
            "link to releases/latest or to a versioned tag asset"
        )
    for match in VERSIONED_ASSET.finditer(text):
        tag_version, asset_version = match.groups()
        if tag_version != asset_version:
            errors.append(f"{name}: release asset {match.group(0)} mixes versions")
        elif name in {"README.md", "docs/GETTING_STARTED.md", "docs/BUILDING.md"} and tag_version != published:
            errors.append(f"{name}: download link targets {tag_version}, not the published {published}")
    return errors


def is_living_document(path: Path) -> bool:
    name = relative(path)
    return not (
        name == "CHANGELOG.md"
        or re.fullmatch(r"docs/RELEASE_NOTES_.*\.md", name)
        or name.startswith("docs/decisions/")
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--require-released",
        action="store_true",
        help="fail unless the source version is the latest published release (release preflight)",
    )
    arguments = parser.parse_args()

    errors: list[str] = []
    markdown = repository_markdown()
    anchor_cache: dict[Path, set[str]] = {}

    with (ROOT / "Resources/Info.plist").open("rb") as handle:
        info = plistlib.load(handle)
    version = str(info["CFBundleShortVersionString"])
    build = str(info["CFBundleVersion"])
    if not re.fullmatch(SEMVER, version):
        errors.append(f"Resources/Info.plist: CFBundleShortVersionString {version!r} must be numeric X.Y.Z")

    published, unreleased, release_errors = audit_release_model(version, build, arguments.require_released)
    errors.extend(release_errors)

    for path in markdown:
        text = path.read_text(encoding="utf-8")
        targets, link_errors = link_targets(text)
        errors.extend(f"{relative(path)}: {error}" for error in link_errors)
        for target in targets:
            problem = check_target(path, target, anchor_cache)
            if problem:
                errors.append(f"{relative(path)}: {problem}")
        errors.extend(audit_version_mentions(path, text, version, published))
        if is_living_document(path):
            for match in STATED_TEST_COUNT.finditer(without_code(text)):
                errors.append(
                    f"{relative(path)}:{text.count(chr(10), 0, match.start()) + 1}: hard-coded test count "
                    f"{match.group(0)!r} drifts; describe how to count instead"
                )

    for key in ("KeyFlowPrivacyPolicyURL", "KeyFlowSupportURL"):
        problem = check_target(ROOT / "Resources/Info.plist", str(info.get(key, "")), anchor_cache)
        if problem or not str(info.get(key, "")).startswith(REPOSITORY_URL + "/blob/"):
            errors.append(f"Resources/Info.plist: {key} must link to an existing file in this repository")

    index = (ROOT / "docs/README.md").read_text(encoding="utf-8")
    for path in sorted((ROOT / "docs").glob("*.md")):
        if path.name != "README.md" and f"({path.name})" not in index:
            errors.append(f"docs/README.md: does not index {path.name}")
    if "(decisions/README.md)" not in index:
        errors.append("docs/README.md: does not index architecture decisions")
    decisions_index = (ROOT / "docs/decisions/README.md").read_text(encoding="utf-8")
    for path in sorted((ROOT / "docs/decisions").glob("[0-9][0-9][0-9][0-9]-*.md")):
        if path.name != "0000-template.md" and f"({path.name})" not in decisions_index:
            errors.append(f"docs/decisions/README.md: does not index {path.name}")

    state = "unreleased" if unreleased else "released"
    print(
        f"public_markdown={len(markdown)} version={version} build={build} "
        f"state={state} latest_published={published}"
    )
    if errors:
        for error in errors:
            print(f"ERROR: {error}", file=sys.stderr)
        return 1
    print("Documentation audit passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
