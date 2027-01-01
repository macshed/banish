#!/usr/bin/env python3
"""Checks Localizable.xcstrings: valid catalog, every key present in the UI sources."""
import json
import pathlib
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

errors = []
if catalog.get("sourceLanguage") != "en":
    errors.append("sourceLanguage must be en")
strings = catalog.get("strings", {})
for key, entry in strings.items():
    if f'"{key}"' not in sources:
        errors.append(f"key not found in Sources/Banish: {key!r}")
    for language, localization in entry.get("localizations", {}).items():
        unit = localization.get("stringUnit", {})
        if unit.get("state") != "translated" or not unit.get("value"):
            errors.append(f"{key!r} [{language}] is not translated")

if errors:
    print("\n".join(errors))
    sys.exit(1)
languages = sorted({lang for entry in strings.values() for lang in entry.get("localizations", {})})
print(f"Localizable.xcstrings: {len(strings)} keys, source en, translations: {', '.join(languages)}")
