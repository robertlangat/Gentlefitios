#!/usr/bin/env python3
"""
Validates a GentleFit Jigsaw catalog folder before you upload it.

Usage:  python3 tools/validate_catalog.py path/to/catalog-folder

Checks: index format, every page listed exists and parses, item counts match,
ids are unique, every item has a licence + author + image, categories are the
seven gallery categories, and every daily entry points at a real item.
Exit code 0 when the catalog is publishable.
"""
import json
import os
import sys

CATEGORIES = {"Flowers", "Nature", "Animals", "Art", "Landmarks", "Colors", "Challenging Images"}
REQUIRED = ["id", "title", "category", "imageUrl", "author", "license"]


def main(folder):
    errors, warnings = [], []
    index_path = os.path.join(folder, "index.json")
    index = json.load(open(index_path))
    if not str(index.get("format", "")).startswith("gentlefit-catalog/1"):
        errors.append("index.json: format must be 'gentlefit-catalog/1'")
    for key in ("catalogVersion", "totalCount", "categories"):
        if key not in index:
            errors.append(f"index.json: missing '{key}'")
    ids, total = set(), 0
    for cat in index.get("categories", []):
        if cat.get("name") not in CATEGORIES:
            errors.append(f"category '{cat.get('name')}' is not one of {sorted(CATEGORIES)}")
        count = 0
        for page in range(1, cat.get("pageCount", 0) + 1):
            rel = cat["pagePath"].replace("{page}", str(page))
            path = os.path.join(folder, rel)
            if not os.path.exists(path):
                errors.append(f"missing page file {rel}")
                continue
            data = json.load(open(path))
            for item in data.get("items", []):
                for k in REQUIRED:
                    if not item.get(k):
                        errors.append(f"{rel}: item {item.get('id')} missing '{k}'")
                if item.get("id") in ids:
                    errors.append(f"{rel}: duplicate id {item.get('id')}")
                ids.add(item.get("id"))
                if not item.get("licenseUrl"):
                    warnings.append(f"{rel}: item {item.get('id')} has no licenseUrl")
                if not item.get("sourceUrl"):
                    warnings.append(f"{rel}: item {item.get('id')} has no sourceUrl (where the image came from)")
                count += 1
        if count != cat.get("count"):
            errors.append(f"category {cat.get('id')}: count says {cat.get('count')} but pages hold {count}")
        total += count
    if total != index.get("totalCount"):
        errors.append(f"totalCount says {index.get('totalCount')} but pages hold {total}")
    if index.get("daily"):
        daily = json.load(open(os.path.join(folder, index["daily"])))
        embedded = {i.get("id") for i in daily.get("items", [])}
        for day, pid in daily.get("days", {}).items():
            if pid not in embedded:
                warnings.append(f"daily {day}: {pid} has no embedded record in daily.json 'items' (today's puzzle may need its page loaded first)")
            if pid not in ids:
                errors.append(f"daily {day}: unknown puzzle id {pid}")
    for w in warnings[:20]:
        print("warning:", w)
    if len(warnings) > 20:
        print(f"... and {len(warnings) - 20} more warnings")
    for e in errors:
        print("ERROR:", e)
    print(f"{total} puzzles in {len(index.get('categories', []))} categories; {len(errors)} errors, {len(warnings)} warnings")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "app/src/main/assets/sample-catalog"))
