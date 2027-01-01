#!/usr/bin/env python3
"""Validate TimeFloo schema/v1 JSON Schemas (Draft 2020-12) and fixture cases."""

from __future__ import annotations

import datetime
import json
import re
import sys
from pathlib import Path

from jsonschema import Draft202012Validator, FormatChecker
from referencing import Registry, Resource

ROOT = Path(__file__).resolve().parent.parent
SCHEMA_DIR = ROOT / "schema" / "v1"
FIXTURES_PATH = SCHEMA_DIR / "fixtures" / "activity-session-cases.json"

RFC3339_DATETIME_RE = re.compile(
    r"^\d{4}-\d{2}-\d{2}[Tt ]\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:[Zz]|[+-]\d{2}:\d{2})$"
)


def build_format_checker() -> FormatChecker:
    checker = FormatChecker()

    @checker.checks("date-time", ValueError)
    def check_datetime(value: object) -> bool:
        if not isinstance(value, str):
            return True
        if not RFC3339_DATETIME_RE.match(value):
            return False
        normalized = value[:-1] + "+00:00" if value.endswith(("Z", "z")) else value
        datetime.datetime.fromisoformat(normalized)
        return True

    return checker


def load_schemas() -> tuple[dict[str, dict], Registry]:
    schemas: dict[str, dict] = {}
    registry = Registry()

    for path in sorted(SCHEMA_DIR.glob("*.schema.json")):
        schema = json.loads(path.read_text(encoding="utf-8"))
        Draft202012Validator.check_schema(schema)
        schemas[path.name] = schema
        resource = Resource.from_contents(schema)
        if "$id" in schema:
            registry = registry.with_resource(schema["$id"], resource)
        registry = registry.with_resource(path.name, resource)

    return schemas, registry


def main() -> int:
    schemas, registry = load_schemas()
    format_checker = build_format_checker()

    for name in sorted(schemas):
        print(f"SCHEMA OK: schema/v1/{name}")

    fixtures = json.loads(FIXTURES_PATH.read_text(encoding="utf-8"))
    failures = 0

    for case in fixtures["cases"]:
        case_name = case["name"]
        schema_name = case["schema"]
        expect_valid = case["expectValid"]
        payload = case["payload"]

        validator = Draft202012Validator(
            schemas[schema_name],
            registry=registry,
            format_checker=format_checker,
        )
        errors = list(validator.iter_errors(payload))
        is_valid = len(errors) == 0

        if is_valid == expect_valid:
            status = "valid" if is_valid else f"rejected ({errors[0].message})"
            print(f"CASE PASS: {case_name} -> {status}")
        else:
            failures += 1
            detail = "unexpectedly valid" if is_valid else f"unexpected error: {errors[0].message}"
            print(f"CASE FAIL: {case_name} -> {detail}", file=sys.stderr)

    if failures:
        print(f"\n{failures} fixture case(s) failed.", file=sys.stderr)
        return 1

    print(f"\nAll {len(fixtures['cases'])} fixture cases passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
