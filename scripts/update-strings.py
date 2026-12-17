#!/usr/bin/env python3
"""Syncs each module's Localizable.xcstrings with the strings its code uses.

Run after an Xcode build (it reads the build's .stringsdata files):
    xcodebuild build -scheme GroceryKit -destination 'generic/platform=iOS Simulator' -derivedDataPath build/dd
    python3 scripts/update-strings.py

Keys come from the code; Dutch comes from scripts/translations-nl.json. English plurals for keys with %lld are
generated. Exits non-zero if any key has no Dutch translation, so CI can catch it.
"""
import glob, json, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODULES = ["DesignSystem", "SearchFeature", "ProductDetailFeature", "CartFeature", "CheckoutFeature", "OrderHistoryFeature"]
ENGLISH_PLURALS = {
    "%lld items": {"one": "%lld item", "other": "%lld items"},
    "Only %lld left": {"one": "Only %lld left", "other": "Only %lld left"},
    "Added to your cart. %lld items in your cart.": {"one": "Added to your cart. %lld item in your cart.",
                                                     "other": "Added to your cart. %lld items in your cart."},
}
nl = json.load(open(os.path.join(ROOT, "scripts/translations-nl.json")))


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


def localization(value):
    if isinstance(value, dict):
        return {"variations": {"plural": {form: unit(text) for form, text in value.items()}}}
    return unit(value)


missing = []
for module in MODULES:
    keys = set()
    pattern = os.path.join(ROOT, f"build/dd/Build/Intermediates.noindex/GroceryKit.build/*/{module}-t.build/Objects-normal/*/*.stringsdata")
    for path in glob.glob(pattern):
        data = json.load(open(path))
        if not data.get("source", "").startswith(os.path.join(ROOT, "Sources") + "/"):
            continue
        keys.update(entry["key"] for entry in data.get("tables", {}).get("Localizable", []))
    if not keys:
        sys.exit(f"No strings found for {module}: build first (see the top of this file).")

    strings = {}
    for key in sorted(keys):
        localizations = {}
        if key in ENGLISH_PLURALS:
            localizations["en"] = localization(ENGLISH_PLURALS[key])
        if key in nl:
            localizations["nl"] = localization(nl[key])
        else:
            missing.append(f"{module}: {key}")
        strings[key] = {"extractionState": "manual", "localizations": localizations}

    catalog = {"sourceLanguage": "en", "strings": strings, "version": "1.0"}
    with open(os.path.join(ROOT, f"Sources/{module}/Resources/Localizable.xcstrings"), "w") as file:
        json.dump(catalog, file, indent=2, ensure_ascii=False, sort_keys=True)
        file.write("\n")
    print(f"{module}: {len(keys)} strings")

if missing:
    print("Missing Dutch translations:\n  " + "\n  ".join(missing))
    sys.exit(1)
