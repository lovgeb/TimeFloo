#!/usr/bin/env python3
"""Validate TimeFloo schema/v1/ JSON Schemas (Draft 2020-12) and fixtures."""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any

from jsonschema import Draft202012Validator
from referencing import Registry, Resource

REPO_ROOT = Path(__file__).resolve().parent.parent
SCHEMA_DIR = REPO_ROOT / "schema" / "v1"
FIXTURES_DIR = SCHEMA_DIR / "fixtures"


def load_json(path: Path) -> Any:
    with path.open("r", encoding="utf-8") as handle:
        return json.load(handle)


def build_registry() -> tuple[Registry, dict[str, dict[str, Any]]]:
    schemas: dict[str, dict[str, Any]] = {}
    registry = Registry()

    for schema_path in sorted(SCHEMA_DIR.glob("*.schema.json")):
        schema = load_json(schema_path)
        Draft202012Validator.check_schema(schema)
        schema_id = schema.get("$id")
        if not schema_id:
            raise ValueError(f"Schema {schema_path} is missing $id")
        schemas[schema_path.name] = schema
        registry = registry.with_resource(schema_id, Resource.from_contents(schema))

    return registry, schemas


def make_validator(
    registry: Registry,
    schemas: dict[str, dict[str, Any]],
    schema_name: str,
    def_name: str | None = None,
) -> Draft202012Validator:
    if def_name is None:
        schema = schemas[schema_name]
    else:
        schema_id = schemas[schema_name]["$id"]
        schema = {
            "$schema": "https://json-schema.org/draft/2020-12/schema",
            "$ref": f"{schema_id}#/$defs/{def_name}",
        }
    return Draft202012Validator(schema, registry=registry)


def target_for_fixture(path: Path) -> tuple[str, str | None]:
    name = path.name
    if name.startswith("import-batch-"):
        return ("import-batch.schema.json", None)
    if name.startswith("project-"):
        return ("activity-session.schema.json", "Project")
    if name.startswith("filter-"):
        return ("activity-session.schema.json", "Filter")
    raise ValueError(f"Cannot infer target schema from fixture filename: {name}")


def format_pointer(error: Any) -> str:
    if not error.absolute_path:
        return "/"
    return "/" + "/".join(str(part) for part in error.absolute_path)


def main() -> int:
    registry, schemas = build_registry()
    print(f"OK: {len(schemas)} schemas validated against Draft 2020-12 metaschema:")
    for name in sorted(schemas):
        print(f"  - schema/v1/{name}")

    failures = 0

    valid_files = sorted((FIXTURES_DIR / "valid").glob("*.json"))
    if not valid_files:
        print("FAIL: no valid fixtures found", file=sys.stderr)
        return 1

    print(f"\nValidating {len(valid_files)} valid fixtures:")
    for fixture_path in valid_files:
        schema_name, def_name = target_for_fixture(fixture_path)
        validator = make_validator(registry, schemas, schema_name, def_name)
        payload = load_json(fixture_path)
        errors = sorted(validator.iter_errors(payload), key=lambda e: list(e.absolute_path))
        if errors:
            failures += 1
            print(f"  FAIL (expected valid): {fixture_path.relative_to(REPO_ROOT)}", file=sys.stderr)
            for err in errors:
                print(f"    at {format_pointer(err)}: {err.message}", file=sys.stderr)
        else:
            print(f"  PASS: {fixture_path.relative_to(REPO_ROOT)}")

    invalid_files = sorted((FIXTURES_DIR / "invalid").glob("*.json"))
    if not invalid_files:
        print("FAIL: no invalid fixtures found", file=sys.stderr)
        return 1

    print(f"\nValidating {len(invalid_files)} invalid fixtures:")
    for fixture_path in invalid_files:
        schema_name, def_name = target_for_fixture(fixture_path)
        validator = make_validator(registry, schemas, schema_name, def_name)
        payload = load_json(fixture_path)
        errors = sorted(validator.iter_errors(payload), key=lambda e: list(e.absolute_path))
        if not errors:
            failures += 1
            print(f"  FAIL (expected invalid): {fixture_path.relative_to(REPO_ROOT)}", file=sys.stderr)
        else:
            first = errors[0]
            print(
                f"  PASS (rejected at {format_pointer(first)}): "
                f"{fixture_path.relative_to(REPO_ROOT)}"
            )

    if failures:
        print(f"\nValidation failed with {failures} error(s).", file=sys.stderr)
        return 1

    print("\nAll schema and fixture checks passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
