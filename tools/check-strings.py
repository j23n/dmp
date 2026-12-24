#!/usr/bin/env python3
"""Checks that every text in the app has a German translation (App/Resources/Localizable.xcstrings).

Xcode adds missing texts to the catalog when it builds, but doesn't complain about them, so this does.
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CATALOG = ROOT / "App/Resources/Localizable.xcstrings"
# Strings that look like a text but aren't shown, or aren't translated, such as a mailbox folder's name.
NOT_TEXT = {"Library", "Library locked %@", "Copies", "XCTest", "Deletemeplease", "%@.eml", "%@.jpg", "Helvetica", "Privacy requests", "%@: %@", "%@: %@\n", "%@.refresh", "%@ %@.pdf", "%@ %@", "SSL/TLS", "STARTTLS", "%lld", "%@", "%@, %@", "%@: %@, %@"}
# The interpolations that are numbers, whose keys say %lld instead of %@.
NUMBER = re.compile(r"(-?model\.rules\.daysLeft\(.*|min\(.*|.*\.count( \{.*\})?|(model\.)?(erased|company)Count|(clock\.|summary\.)?(1|days( \+ 1)?|daysLate|gone|total|left|count|added|needing|waiting|mails))$", re.DOTALL)
# Made-up names, and what the model reads.
SKIPPED_FILES = {"Demo.swift", "Feedback.swift", "OnDeviceLabeler.swift"}


def literals(source):
    """The string literals of a Swift file, with interpolations as format specifiers."""
    index = 0
    while (index := source.find('"', index)) >= 0:
        line = source[source.rfind("\n", 0, index) + 1:index]
        if line.lstrip().startswith("//"):
            index = source.find("\n", index)
            continue
        is_text = source.endswith(("localized: ", "Text("), 0, index)
        index += 1
        text = ""
        while source[index] != '"':
            if source.startswith("\\(", index):
                start = index = index + 2
                depth = 1
                while depth:
                    if source[index] == '"':
                        index = source.index('"', index + 1)
                    depth += {"(": 1, ")": -1}.get(source[index], 0)
                    index += 1
                number = NUMBER.match(source[start:index - 1])
                text += "%lld" if number else "%@"
            elif source[index] == "\\":
                text += {"n": "\n"}.get(source[index + 1], source[index + 1])
                index += 2
            else:
                text += source[index]
                index += 1
        index += 1
        yield text, is_text


def texts():
    for path in sorted((ROOT / "App/Sources").rglob("*.swift")):
        if path.name in SKIPPED_FILES:
            continue
        for text, is_text in literals(path.read_text()):
            if (is_text or " " in text or re.match(r"[A-Z“%0-9]", text)) and text not in NOT_TEXT and not re.fullmatch(r"[A-Z]{2}|\d+|Outlook\.com|.*\\b.*", text):
                yield text


def main():
    catalog = json.loads(CATALOG.read_text())["strings"]
    used = set(texts())
    missing = sorted(text for text in used if "de" not in catalog.get(text, {}).get("localizations", {}))
    unused = sorted(set(catalog) - used)
    for text in missing:
        print(f"No German translation: {text!r}")
    for text in unused:
        print(f"No longer used: {text!r}")
    return 1 if missing or unused else 0


if __name__ == "__main__":
    sys.exit(main())
