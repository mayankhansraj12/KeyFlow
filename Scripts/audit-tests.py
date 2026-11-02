#!/usr/bin/env python3

"""Rejects committed tests that cannot fail or never run.

Every `@Test` must contain a direct assertion or recorded issue in its own
body. `withKnownIssue` is not an assertion: it marks expected failures, so only
the assertions inside it count. Disabled tests and suites (`.disabled`, or the
constant `.enabled(if: false)`) and constant assertions such as
`#expect(true)` or `#require(true)` are rejected.

The scanner masks comments and every Swift string-literal form (including
raw `#"…"#` strings, multi-line strings, interpolations, and `#/…/#` regex
literals) before matching, so code-like text inside literals is ignored.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
TEST_ROOT = ROOT / "Tests"
ASSERTION_PATTERN = re.compile(
    r"#expect\b|#require\b|\bIssue\.record\b|\bconfirmation\s*\(|"
    r"\bXCTAssert\w*\s*\(|\bXCTFail\s*\("
)
TRIVIAL_ASSERTION_PATTERN = re.compile(
    r"(?:#expect|#require|\bXCTAssert(?:True|False)?)\s*\(\s*(?:true|false)\s*[,)]"
)
DISABLING_TRAIT_PATTERN = re.compile(
    r"\.disabled\b|\.enabled\s*\(\s*if\s*:\s*false\s*[,)]"
)
FUNCTION_PATTERN = re.compile(r"\bfunc\s+([A-Za-z_][A-Za-z0-9_]*)")
SUITE_PATTERN = re.compile(r"@Suite\b")


class SwiftMasker:
    """Replaces comments and literals with spaces while preserving offsets."""

    def __init__(self, source: str) -> None:
        self.source = source
        self.masked = list(source)
        self.length = len(source)

    def blank(self, start: int, end: int) -> None:
        for offset in range(start, min(end, self.length)):
            if self.masked[offset] != "\n":
                self.masked[offset] = " "

    def mask(self) -> str:
        self.scan_code(0, None)
        return "".join(self.masked)

    def scan_code(self, index: int, closing: str | None) -> int:
        """Scans code until `closing` (an interpolation's `)`) at depth zero."""
        source = self.source
        depth = 0
        while index < self.length:
            if source.startswith("//", index):
                end = source.find("\n", index + 2)
                end = self.length if end == -1 else end
                self.blank(index, end)
                index = end
                continue

            if source.startswith("/*", index):
                index = self.scan_block_comment(index)
                continue

            literal_end = self.scan_literal(index)
            if literal_end is not None:
                self.blank(index, literal_end)
                index = literal_end
                continue

            character = source[index]
            if closing is not None:
                if character == "(":
                    depth += 1
                elif character == ")":
                    if depth == 0:
                        return index + 1
                    depth -= 1
            index += 1
        return index

    def scan_block_comment(self, start: int) -> int:
        source = self.source
        depth = 1
        index = start + 2
        while index < self.length and depth > 0:
            if source.startswith("/*", index):
                depth += 1
                index += 2
            elif source.startswith("*/", index):
                depth -= 1
                index += 2
            else:
                index += 1
        self.blank(start, index)
        return index

    def scan_literal(self, index: int) -> int | None:
        """Returns the end of a string or `#/…/#` regex literal at `index`."""
        source = self.source
        hashes = 0
        while index + hashes < self.length and source[index + hashes] == "#":
            hashes += 1
        opening = index + hashes
        if opening >= self.length:
            return None
        if source[opening] == '"':
            return self.scan_string(opening, hashes)
        if hashes > 0 and source[opening] == "/":
            terminator = "/" + "#" * hashes
            end = source.find(terminator, opening + 1)
            return self.length if end == -1 else end + len(terminator)
        return None

    def scan_string(self, opening: int, hashes: int) -> int:
        source = self.source
        multiline = source.startswith('"""', opening)
        delimiter = '"""' if multiline else '"'
        terminator = delimiter + "#" * hashes
        escape = "\\" + "#" * hashes
        index = opening + len(delimiter)
        while index < self.length:
            if source.startswith(escape, index):
                after = index + len(escape)
                if after < self.length and source[after] == "(":
                    index = self.scan_code(after + 1, ")")
                else:
                    index = after + 1
                continue
            if source.startswith(terminator, index):
                return index + len(terminator)
            if not multiline and source[index] == "\n":
                # Unterminated single-line literal: stop at the line end so a
                # stray quote cannot mask the rest of the file.
                return index
            index += 1
        return self.length


def mask_non_code(source: str) -> str:
    return SwiftMasker(source).mask()


def line_number(source: str, offset: int) -> int:
    return source.count("\n", 0, offset) + 1


def matching_delimiter(source: str, opening: int, open_char: str, close_char: str) -> int | None:
    depth = 0
    for offset in range(opening, len(source)):
        if source[offset] == open_char:
            depth += 1
        elif source[offset] == close_char:
            depth -= 1
            if depth == 0:
                return offset
    return None


def attribute_arguments(code: str, end_of_name: int) -> str:
    """Returns the parenthesized argument list directly after an attribute."""
    index = end_of_name
    while index < len(code) and code[index] in " \t":
        index += 1
    if index >= len(code) or code[index] != "(":
        return ""
    closing = matching_delimiter(code, index, "(", ")")
    return code[index : (closing + 1 if closing is not None else len(code))]


def audit_file(path: Path) -> tuple[int, int, list[str]]:
    source = path.read_text(encoding="utf-8")
    code = mask_non_code(source)
    annotations = list(re.finditer(r"@Test\b", code))
    failures: list[str] = []
    assertion_count = 0

    for suite in SUITE_PATTERN.finditer(code):
        if DISABLING_TRAIT_PATTERN.search(attribute_arguments(code, suite.end())):
            location = f"{path.relative_to(ROOT)}:{line_number(source, suite.start())}"
            failures.append(f"{location}: disabled suites are not allowed in the committed suite")

    for position, annotation in enumerate(annotations):
        next_annotation = annotations[position + 1].start() if position + 1 < len(annotations) else len(code)
        function = FUNCTION_PATTERN.search(code, annotation.end(), next_annotation)
        location = f"{path.relative_to(ROOT)}:{line_number(source, annotation.start())}"

        if function is None:
            failures.append(f"{location}: @Test is not followed by a test function")
            continue

        annotation_code = code[annotation.start() : function.start()]
        if DISABLING_TRAIT_PATTERN.search(annotation_code):
            failures.append(f"{location}: disabled tests are not allowed in the committed suite")

        opening = code.find("{", function.end())
        if opening == -1 or opening >= next_annotation:
            failures.append(f"{location}: test function has no body")
            continue

        closing = matching_delimiter(code, opening, "{", "}")
        if closing is None:
            failures.append(f"{location}: test function body is unbalanced")
            continue

        body = code[opening + 1 : closing]
        assertions = list(ASSERTION_PATTERN.finditer(body))
        assertion_count += len(assertions)
        function_name = function.group(1)

        if not assertions:
            failures.append(f"{location}: {function_name} has no direct assertion or recorded issue")
        if TRIVIAL_ASSERTION_PATTERN.search(body):
            failures.append(f"{location}: {function_name} contains a constant true/false assertion")

    return len(annotations), assertion_count, failures


def main() -> int:
    test_files = sorted(TEST_ROOT.rglob("*.swift"))
    failures: list[str] = []
    test_count = 0
    assertion_count = 0

    if not test_files:
        print("ERROR: no Swift test sources were found", file=sys.stderr)
        return 1

    for path in test_files:
        if path.stat().st_size == 0:
            failures.append(f"{path.relative_to(ROOT)}: test source is empty")
            continue
        file_tests, file_assertions, file_failures = audit_file(path)
        test_count += file_tests
        assertion_count += file_assertions
        failures.extend(file_failures)

    if failures:
        for failure in failures:
            print(f"ERROR: {failure}", file=sys.stderr)
        return 1

    print(
        f"Test quality audit passed "
        f"({test_count} @Test functions, {assertion_count} direct assertion primitives)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
