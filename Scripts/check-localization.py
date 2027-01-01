#!/usr/bin/env python3
"""Checks Localizable.xcstrings: valid catalog, every key present in the UI sources,
every required language complete with matching format specifiers."""
import json
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent
catalog_path = root / "Sources/Banish/Resources/Localizable.xcstrings"
catalog = json.loads(catalog_path.read_text(encoding="utf-8"))
# BanishCore contributes raw values (category and confidence names) shown via the catalog.
sources = "\n".join(
    p.read_text(encoding="utf-8")
    for folder in ("Sources/Banish", "Sources/BanishCore")
    for p in (root / folder).glob("*.swift")
)

REQUIRED_LANGUAGES = ("es", "de", "fr", "ja")
SPECIFIER = re.compile(r"%(?:\d+\$)?(?:@|lld|ld|lu|llu|d|u|f|s|%)")

errors = []
if catalog.get("sourceLanguage") != "en":
    errors.append("sourceLanguage must be en")
strings = catalog.get("strings", {})
for key, entry in strings.items():
    if f'"{key}"' not in sources:
        errors.append(f"key not found in Sources/Banish: {key!r}")
    localizations = entry.get("localizations", {})
    wanted = SPECIFIER.findall(key)
    for language in REQUIRED_LANGUAGES:
        if language not in localizations:
            errors.append(f"{key!r} [{language}] is missing")
            continue
        unit = localizations[language].get("stringUnit", {})
        value = unit.get("value")
        if unit.get("state") != "translated" or not value:
            errors.append(f"{key!r} [{language}] is not translated")
        elif SPECIFIER.findall(value) != wanted:
            errors.append(f"{key!r} [{language}] format specifiers differ from key")

if errors:
    print("\n".join(errors))
    sys.exit(1)
print(
    f"Localizable.xcstrings: {len(strings)} keys, source en, "
    f"translations: {', '.join(REQUIRED_LANGUAGES)} "
    f"({len(strings)}/{len(strings)} each)"
)
