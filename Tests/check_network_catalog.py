#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

"""Catch duplicate JSON members before Foundation coalesces them. Apply the
same punctuation checks as the Swift catalogs to every supplied translation.
"""
import json
from pathlib import Path

source = Path(__file__).resolve().parents[1] / "Resources/Network.xcstrings"


def unique_members(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise SystemExit(f"{source.name}: duplicate member {key!r}")
        result[key] = value
    return result


catalog = json.loads(source.read_text(encoding="utf-8"), object_pairs_hook=unique_members)
for key, entry in catalog["strings"].items():
    for language, translation in entry["localizations"].items():
        unit = translation.get("stringUnit") if isinstance(translation, dict) else None
        text = unit.get("value") if isinstance(unit, dict) else None
        if not isinstance(text, str) or not text.strip():
            raise SystemExit(f"{source.name}: expected a plain label in {key} ({language})")
        if "'" in text:
            raise SystemExit(f"{source.name}: use a typographic apostrophe in {key} ({language})")
        if language == "fr" and any(mark in text for mark in (" ;", " :", " !", " ?", " »", "« ")):
            raise SystemExit(f"{source.name}: use a nonbreaking space in {key} (fr)")
