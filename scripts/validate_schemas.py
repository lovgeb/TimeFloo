#!/usr/bin/env python3
"""Validate TimeFloo JSON Schemas (Draft 2020-12) and test fixtures offline.

Checks performed:
1. JSON syntax across all schema/v1/*.json and fixture files.
2. JSON Schema Draft 2020-12 meta-schema compliance.
3. Local cross-file $ref resolution using an in-memory referencing.Registry
   with network retrieval disabled.
4. Valid and invalid fixture payloads under schema/v1/fixtures/.
"""

from __future__ import annotations

import argparse
from datetime import datetime
import json
from pathlib import Path
import sys
from typing import Any

try:
    from jsonschema import Draft202012Validator, FormatChecker
    from jsonschema.exceptions import SchemaError
    from referencing import Registry, Resource
    from referencing.exceptions import NoSuchResource, Unresolvable
    from referencing.jsonschema import DRAFT202012
except ImportError as exc:
    print(
        f"ERROR: Missing required dependency ({exc}). "
        'Install with: python3 -m pip install "jsonschema>=4.23,<5"',
        file=sys.stderr,
    )
    sys.exit(1)


def _forbid_network_retrieve(uri: str) -> Resource[Any]:
    raise NoSuchResource(ref=uri)


def _build_format_checker() -> FormatChecker:
    checker = FormatChecker()
    if "date-time" not in checker.checkers:

        @checker.checks("date-time", ValueError)
        def _check_date_time(value: object) -> bool:
            if not isinstance(value, str):
                return True
            normalized = value[:-1] + "+00:00" if value.endswith(("Z", "z")) else value
            parsed = datetime.fromisoformat(normalized)
            return parsed.tzinfo is not None and ("T" in value or "t" in value)

    return checker


def _iter_refs(node: Any, path: str = "$") -> list[tuple[str, str]]:
    refs: list[tuple[str, str]] = []
    if isinstance(node, dict):
        for key, value in node.items():
            child_path = f"{path}.{key}"
            if key == "$ref" and isinstance(value, str):
                refs.append((child_path, value))
            else:
                refs.extend(_iter_refs(value, child_path))
    elif isinstance(node, list):
        for idx, item in enumerate(node):
            refs.extend(_iter_refs(item, f"{path}[{idx}]"))
    return refs


def _load_json(path: Path) -> tuple[Any | None, str | None]:
    try:
        with path.open("r", encoding="utf-8") as handle:
            return json.load(handle), None
    except json.JSONDecodeError as exc:
        return None, f"{path}: invalid JSON syntax ({exc})"
    except OSError as exc:
        return None, f"{path}: unable to read file ({exc})"


def _schema_stem(schema_path: Path) -> str:
    name = schema_path.name
    if name.endswith(".schema.json"):
        return name[: -len(".schema.json")]
    return schema_path.stem


def _match_schema_for_fixture(
    fixture_path: Path, schema_stems: list[str]
) -> tuple[str, str | None] | None:
    name = fixture_path.name
    if "activity-session" in schema_stems:
        if name.startswith("project-"):
            return ("activity-session", "Project")
        if name.startswith("filter-"):
            return ("activity-session", "Filter")
    for stem in sorted(schema_stems, key=len, reverse=True):
        if name.startswith(f"{stem}.") or name.startswith(f"{stem}-"):
            return (stem, None)
    return None


def _validator_for_target(
    registry: Registry[Any],
    schema_doc: dict[str, Any],
    def_name: str | None,
    format_checker: FormatChecker,
) -> Draft202012Validator:
    if def_name is None:
        target_schema: dict[str, Any] = schema_doc
    else:
        schema_id = schema_doc.get("$id")
        target_schema = {
            "$schema": "https://json-schema.org/draft/2020-12/schema",
            "$ref": f"{schema_id}#/$defs/{def_name}",
        }
    return Draft202012Validator(
        target_schema,
        registry=registry,
        format_checker=format_checker,
    )


def validate_all(schema_dir: Path, fixtures_dir: Path) -> int:
    errors: list[str] = []

    if not schema_dir.is_dir():
        print(f"ERROR: Schema directory not found: {schema_dir}", file=sys.stderr)
        return 1

    all_json_files = sorted(schema_dir.glob("*.json"))
    schema_files = sorted(schema_dir.glob("*.schema.json"))
    if not schema_files:
        print(f"ERROR: No *.schema.json files found in {schema_dir}", file=sys.stderr)
        return 1

    # 1. JSON syntax check for every *.json file in schema_dir.
    parsed_docs: dict[Path, Any] = {}
    for json_path in all_json_files:
        doc, err = _load_json(json_path)
        if err is not None:
            errors.append(err)
            continue
        parsed_docs[json_path] = doc
        print(f"OK (syntax): {json_path}")

    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        return 1

    # 2. Draft 2020-12 meta-schema validation and local in-memory registry build.
    registry: Registry[Any] = Registry(retrieve=_forbid_network_retrieve)
    schemas_by_stem: dict[str, tuple[Path, dict[str, Any]]] = {}

    for schema_path in schema_files:
        schema_doc = parsed_docs[schema_path]
        if not isinstance(schema_doc, dict):
            errors.append(f"{schema_path}: top-level schema must be a JSON object")
            continue

        try:
            Draft202012Validator.check_schema(schema_doc)
            print(f"OK (meta-schema): {schema_path}")
        except SchemaError as exc:
            errors.append(f"{schema_path}: meta-schema error: {exc.message}")
            continue

        resource = Resource.from_contents(schema_doc, default_specification=DRAFT202012)
        schema_id = schema_doc.get("$id")
        if isinstance(schema_id, str) and schema_id:
            registry = registry.with_resource(schema_id, resource)
        registry = registry.with_resource(schema_path.name, resource)
        registry = registry.with_resource(schema_path.resolve().as_uri(), resource)
        schemas_by_stem[_schema_stem(schema_path)] = (schema_path, schema_doc)

    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        return 1

    # 3. Verify all local and cross-file $ref targets resolve offline.
    for schema_path, schema_doc in schemas_by_stem.values():
        base_uri = schema_doc.get("$id")
        if not isinstance(base_uri, str) or not base_uri:
            base_uri = schema_path.resolve().as_uri()
        resolver = registry.resolver(base_uri=base_uri)
        refs = _iter_refs(schema_doc)
        schema_ref_ok = True
        for location, ref_value in refs:
            try:
                resolver.lookup(ref_value)
            except Unresolvable as exc:
                errors.append(
                    f"{schema_path} ({location}): unresolvable $ref '{ref_value}' ({exc})"
                )
                schema_ref_ok = False
        if schema_ref_ok:
            print(f"OK ($ref resolution, {len(refs)} refs): {schema_path}")

    # 4. Validate valid and invalid fixtures.
    format_checker = _build_format_checker()
    valid_dir = fixtures_dir / "valid"
    invalid_dir = fixtures_dir / "invalid"

    if not valid_dir.is_dir():
        errors.append(f"Missing valid fixtures directory: {valid_dir}")
    if not invalid_dir.is_dir():
        errors.append(f"Missing invalid fixtures directory: {invalid_dir}")

    if not errors:
        valid_files = sorted(valid_dir.glob("*.json"))
        invalid_files = sorted(invalid_dir.glob("*.json"))
        if not valid_files:
            errors.append(f"No valid fixture JSON files found in {valid_dir}")
        if not invalid_files:
            errors.append(f"No invalid fixture JSON files found in {invalid_dir}")

        schema_stems = list(schemas_by_stem.keys())
        covered_valid: set[str] = set()
        covered_invalid: set[str] = set()

        def _mark_covered(target: set[str], stem: str, def_name: str | None) -> None:
            target.add(stem)
            if stem == "activity-session" and def_name in {"Project", "Filter"}:
                if "predicate-ast" in schemas_by_stem:
                    target.add("predicate-ast")

        for fixture_path in valid_files:
            match = _match_schema_for_fixture(fixture_path, schema_stems)
            if match is None:
                errors.append(
                    f"{fixture_path}: filename must start with one of "
                    f"{', '.join(f'{s}.' for s in sorted(schema_stems))} "
                    "or a project-/filter- prefix"
                )
                continue
            stem, def_name = match
            payload, err = _load_json(fixture_path)
            if err is not None:
                errors.append(err)
                continue

            _, schema_doc = schemas_by_stem[stem]
            validator = _validator_for_target(registry, schema_doc, def_name, format_checker)
            try:
                validation_errors = sorted(
                    validator.iter_errors(payload), key=lambda e: list(e.path)
                )
            except Unresolvable as exc:
                errors.append(f"{fixture_path}: unresolvable $ref during validation ({exc})")
                continue

            if validation_errors:
                for v_err in validation_errors:
                    loc = ".".join(str(p) for p in v_err.path) or "$"
                    errors.append(
                        f"{fixture_path}: expected valid for {stem}.schema.json"
                        f"{f'#/{def_name}' if def_name else ''}, "
                        f"failed at {loc}: {v_err.message}"
                    )
            else:
                _mark_covered(covered_valid, stem, def_name)
                print(f"OK (valid fixture -> {stem}.schema.json): {fixture_path}")

        for fixture_path in invalid_files:
            match = _match_schema_for_fixture(fixture_path, schema_stems)
            if match is None:
                errors.append(
                    f"{fixture_path}: filename must start with one of "
                    f"{', '.join(f'{s}.' for s in sorted(schema_stems))} "
                    "or a project-/filter- prefix"
                )
                continue
            stem, def_name = match
            payload, err = _load_json(fixture_path)
            if err is not None:
                errors.append(err)
                continue

            _, schema_doc = schemas_by_stem[stem]
            validator = _validator_for_target(registry, schema_doc, def_name, format_checker)
            try:
                validation_errors = list(validator.iter_errors(payload))
            except Unresolvable as exc:
                errors.append(f"{fixture_path}: unresolvable $ref during validation ({exc})")
                continue

            if not validation_errors:
                errors.append(
                    f"{fixture_path}: expected invalid for {stem}.schema.json"
                    f"{f'#/{def_name}' if def_name else ''}, "
                    "but payload passed validation"
                )
            else:
                _mark_covered(covered_invalid, stem, def_name)
                print(
                    f"OK (invalid fixture rejected -> {stem}.schema.json): {fixture_path}"
                )

        for stem in sorted(schema_stems):
            if stem not in covered_valid:
                errors.append(f"Missing valid fixture coverage for {stem}.schema.json")
            if stem not in covered_invalid:
                errors.append(f"Missing invalid fixture coverage for {stem}.schema.json")

    case_file = fixtures_dir / "activity-session-cases.json"
    if case_file.exists() and not errors:
        case_doc, err = _load_json(case_file)
        if err is not None:
            errors.append(err)
        elif not isinstance(case_doc, dict) or not isinstance(case_doc.get("cases"), list):
            errors.append(f"{case_file}: expected an object with a 'cases' array")
        else:
            for case in case_doc["cases"]:
                case_name = case.get("name", "<unnamed>")
                schema_ref = case.get("schema", "")
                stem = schema_ref[:-len(".schema.json")] if schema_ref.endswith(".schema.json") else schema_ref
                if stem not in schemas_by_stem:
                    errors.append(f"{case_file}: case '{case_name}' references unknown schema '{schema_ref}'")
                    continue
                _, schema_doc = schemas_by_stem[stem]
                validator = Draft202012Validator(
                    schema_doc,
                    registry=registry,
                    format_checker=format_checker,
                )
                validation_errors = list(validator.iter_errors(case.get("payload")))
                expect_valid = bool(case.get("expectValid"))
                is_valid = len(validation_errors) == 0
                if is_valid != expect_valid:
                    detail = "unexpectedly valid" if is_valid else f"unexpected error: {validation_errors[0].message}"
                    errors.append(f"{case_file}: case '{case_name}' {detail}")
                else:
                    print(f"OK (case '{case_name}' -> {'valid' if is_valid else 'rejected'})")

    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        return 1

    print("All schema and fixture checks passed.")
    return 0


def main() -> int:
    repo_root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(
        description="Validate TimeFloo schema/v1 JSON Schemas and fixtures offline."
    )
    parser.add_argument(
        "--schema-dir",
        type=Path,
        default=repo_root / "schema" / "v1",
        help="Directory containing *.schema.json files (default: schema/v1).",
    )
    parser.add_argument(
        "--fixtures-dir",
        type=Path,
        default=repo_root / "schema" / "v1" / "fixtures",
        help="Directory containing valid/ and invalid/ fixture subdirectories.",
    )
    args = parser.parse_args()
    return validate_all(args.schema_dir, args.fixtures_dir)


if __name__ == "__main__":
    sys.exit(main())
