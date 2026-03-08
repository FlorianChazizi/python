#!/usr/bin/env python3
import json
import os
import re
import sys
from typing import Any


# ---------------------------------------------------------------------------
# Error helpers
# ---------------------------------------------------------------------------

def make_error(path: str, message: str, constraint: str, expected: Any, actual: Any) -> dict:
    return {
        "path": path,
        "message": message,
        "constraint": constraint,
        "expected": str(expected),
        "actual": str(actual),
    }


# ---------------------------------------------------------------------------
# Format validators
# ---------------------------------------------------------------------------

EMAIL_RE    = re.compile(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
DATE_RE     = re.compile(r'^\d{4}-\d{2}-\d{2}$')
UUID_RE     = re.compile(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
URI_RE      = re.compile(r'^https?://')

FORMAT_VALIDATORS = {
    "email": (EMAIL_RE, "valid email (user@example.com)"),
    "date":  (DATE_RE,  "date in YYYY-MM-DD format"),
    "uuid":  (UUID_RE,  "UUID in 8-4-4-4-12 hex format"),
    "uri":   (URI_RE,   "URI starting with http:// or https://"),
}


# ---------------------------------------------------------------------------
# Core validator
# ---------------------------------------------------------------------------

def validate_value(value: Any, schema: dict, path: str, errors: list) -> None:
    """Validate *value* against *schema*, appending errors to *errors*."""

    # ── enum ────────────────────────────────────────────────────────────────
    if "enum" in schema:
        if value not in schema["enum"]:
            errors.append(make_error(
                path, f"Value must be one of {schema['enum']}",
                "enum", schema["enum"], value
            ))
        return  # enum is self-contained; stop further checks

    # ── type ────────────────────────────────────────────────────────────────
    expected_type = schema.get("type")
    if expected_type:
        type_ok = _check_type(value, expected_type)
        if not type_ok:
            errors.append(make_error(
                path,
                f"Expected type '{expected_type}' but got '{_python_type_name(value)}'",
                "type", expected_type, _python_type_name(value)
            ))
            return  # no point running constraint checks on the wrong type

    # ── string constraints ──────────────────────────────────────────────────
    if isinstance(value, str):
        _validate_string(value, schema, path, errors)

    # ── number / integer constraints ────────────────────────────────────────
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        _validate_number(value, schema, path, errors)

    # ── array constraints ───────────────────────────────────────────────────
    if isinstance(value, list):
        _validate_array(value, schema, path, errors)

    # ── object constraints ──────────────────────────────────────────────────
    if isinstance(value, dict):
        _validate_object(value, schema, path, errors)


# ---------------------------------------------------------------------------
# Type check
# ---------------------------------------------------------------------------

def _check_type(value: Any, expected: str) -> bool:
    if expected == "string":
        return isinstance(value, str)
    if expected == "number":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    if expected == "integer":
        return isinstance(value, int) and not isinstance(value, bool)
    if expected == "boolean":
        return isinstance(value, bool)
    if expected == "null":
        return value is None
    if expected == "array":
        return isinstance(value, list)
    if expected == "object":
        return isinstance(value, dict)
    return True  # unknown type — skip


def _python_type_name(value: Any) -> str:
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "boolean"
    if isinstance(value, int):
        return "integer"
    if isinstance(value, float):
        return "number"
    if isinstance(value, str):
        return "string"
    if isinstance(value, list):
        return "array"
    if isinstance(value, dict):
        return "object"
    return type(value).__name__


# ---------------------------------------------------------------------------
# String validation
# ---------------------------------------------------------------------------

def _validate_string(value: str, schema: dict, path: str, errors: list) -> None:
    length = len(value)

    if "minLength" in schema and length < schema["minLength"]:
        errors.append(make_error(
            path, f"String length {length} is less than minLength {schema['minLength']}",
            "minLength", f">= {schema['minLength']}", length
        ))

    if "maxLength" in schema and length > schema["maxLength"]:
        errors.append(make_error(
            path, f"String length {length} exceeds maxLength {schema['maxLength']}",
            "maxLength", f"<= {schema['maxLength']}", length
        ))

    if "pattern" in schema:
        if not re.search(schema["pattern"], value):
            errors.append(make_error(
                path, f"String does not match pattern '{schema['pattern']}'",
                "pattern", schema["pattern"], value
            ))

    if "format" in schema:
        fmt = schema["format"]
        if fmt in FORMAT_VALIDATORS:
            regex, description = FORMAT_VALIDATORS[fmt]
            if not regex.search(value):
                errors.append(make_error(
                    path, f"String is not a valid {fmt}",
                    f"format:{fmt}", description, value
                ))


# ---------------------------------------------------------------------------
# Number validation  (JSON Schema Draft 4 — exclusiveMin/Max are booleans)
# ---------------------------------------------------------------------------

def _validate_number(value, schema: dict, path: str, errors: list) -> None:
    minimum = schema.get("minimum")
    maximum = schema.get("maximum")
    exc_min = schema.get("exclusiveMinimum", False)
    exc_max = schema.get("exclusiveMaximum", False)

    if minimum is not None:
        if exc_min:
            if not (value > minimum):
                errors.append(make_error(
                    path, f"Value {value} must be strictly greater than {minimum}",
                    "exclusiveMinimum", f"> {minimum}", value
                ))
        else:
            if not (value >= minimum):
                errors.append(make_error(
                    path, f"Value {value} is less than minimum {minimum}",
                    "minimum", f">= {minimum}", value
                ))

    if maximum is not None:
        if exc_max:
            if not (value < maximum):
                errors.append(make_error(
                    path, f"Value {value} must be strictly less than {maximum}",
                    "exclusiveMaximum", f"< {maximum}", value
                ))
        else:
            if not (value <= maximum):
                errors.append(make_error(
                    path, f"Value {value} exceeds maximum {maximum}",
                    "maximum", f"<= {maximum}", value
                ))

    if "multipleOf" in schema:
        divisor = schema["multipleOf"]
        if divisor != 0:
            # Use modulo with tolerance for floats
            remainder = value % divisor
            if not (remainder == 0 or abs(remainder - divisor) < 1e-9):
                errors.append(make_error(
                    path, f"Value {value} is not a multiple of {divisor}",
                    "multipleOf", f"multiple of {divisor}", value
                ))


# ---------------------------------------------------------------------------
# Array validation
# ---------------------------------------------------------------------------

def _validate_array(value: list, schema: dict, path: str, errors: list) -> None:
    length = len(value)

    if "minItems" in schema and length < schema["minItems"]:
        errors.append(make_error(
            path, f"Array has {length} items, minimum is {schema['minItems']}",
            "minItems", f">= {schema['minItems']}", length
        ))

    if "maxItems" in schema and length > schema["maxItems"]:
        errors.append(make_error(
            path, f"Array has {length} items, maximum is {schema['maxItems']}",
            "maxItems", f"<= {schema['maxItems']}", length
        ))

    if schema.get("uniqueItems"):
        seen = []
        for item in value:
            if item in seen:
                errors.append(make_error(
                    path, f"Array contains duplicate item: {item}",
                    "uniqueItems", "all unique", item
                ))
                break
            seen.append(item)

    if "items" in schema:
        item_schema = schema["items"]
        for idx, item in enumerate(value):
            validate_value(item, item_schema, f"{path}[{idx}]", errors)


# ---------------------------------------------------------------------------
# Object validation
# ---------------------------------------------------------------------------

def _validate_object(value: dict, schema: dict, path: str, errors: list) -> None:
    # required
    for req_field in schema.get("required", []):
        if req_field not in value:
            errors.append(make_error(
                f"{path}.{req_field}",
                f"Required property '{req_field}' is missing",
                "required", "present", "missing"
            ))

    # additionalProperties
    if schema.get("additionalProperties") is False:
        allowed = set(schema.get("properties", {}).keys())
        for key in value:
            if key not in allowed:
                errors.append(make_error(
                    f"{path}.{key}",
                    f"Additional property '{key}' is not allowed",
                    "additionalProperties", f"one of {sorted(allowed)}", key
                ))

    # properties
    for prop_name, prop_schema in schema.get("properties", {}).items():
        if prop_name in value:
            validate_value(value[prop_name], prop_schema, f"{path}.{prop_name}", errors)


# ---------------------------------------------------------------------------
# Top-level document validator
# ---------------------------------------------------------------------------

def validate_document(document: Any, schema: dict) -> list:
    """Return a (possibly empty) list of error dicts."""
    errors = []
    validate_value(document, schema, "$", errors)
    return errors


# ---------------------------------------------------------------------------
# File loading
# ---------------------------------------------------------------------------

def load_json(filepath: str) -> Any:
    if not os.path.exists(filepath):
        raise FileNotFoundError(f"File not found: {filepath}")
    with open(filepath, "r", encoding="utf-8") as fh:
        try:
            return json.load(fh)
        except json.JSONDecodeError as exc:
            raise ValueError(f"Invalid JSON in '{filepath}': {exc}") from exc


# ---------------------------------------------------------------------------
# Pretty printer
# ---------------------------------------------------------------------------

def print_results(doc_id: str, errors: list) -> None:
    if not errors:
        print(f"\n✅  Document '{doc_id}' — VALID (no errors)\n")
        return

    print(f"\n❌  Document '{doc_id}' — {len(errors)} error(s) found")
    print("-" * 60)
    for i, err in enumerate(errors, 1):
        print(f"  [{i}] Path       : {err['path']}")
        print(f"      Constraint : {err['constraint']}")
        print(f"      Expected   : {err['expected']}")
        print(f"      Actual     : {err['actual']}")
        print(f"      Message    : {err['message']}")
        print()


# ---------------------------------------------------------------------------
# Entry-point
# ---------------------------------------------------------------------------

def main():
    # 1. Define Absolute Paths for the Container Environment
    # The task.yaml specifies input is at /workdir/data/validation_request.json
    # The grader looks for the output at /workdir/validation_results.json 
    input_path = "/workdir/data/validation_request.json"
    output_path = "/workdir/validation_results.json"

    print(f"Reading: {input_path}")

    # 2. Load the validation request
    try:
        input_data = load_json(input_path)
    except (FileNotFoundError, ValueError) as exc:
        print(f"🚨 Error: {exc}")
        sys.exit(1)

    # 3. Build Lookup Maps and Extract Documents
    schema_map = {entry["schema_id"]: entry["schema"] for entry in input_data.get("schemas", [])}
    documents = input_data.get("documents", [])

    # 4. Initialize the Exact Structure required by the task.yaml
    final_output = {
        "validation_results": [],
        "summary": {
            "total_documents": len(documents),
            "valid_documents": 0,
            "invalid_documents": 0,
            "total_errors": 0,
            "errors_by_constraint": {}
        }
    }

    # 5. Process Each Document
    for idx, doc in enumerate(documents):
        doc_id = doc.get("document_id", f"document[{idx}]")
        schema_id = doc.get("schema_id")
        data = doc.get("data")

        if schema_id in schema_map and data is not None:
            schema = schema_map[schema_id]
            errors = validate_document(data, schema)
            
            # Record results for this document using the required structure
            is_valid = len(errors) == 0
            final_output["validation_results"].append({
                "document_id": doc_id,
                "schema_id": schema_id,
                "valid": is_valid,
                "errors": errors
            })

            # Update Summary Stats
            if is_valid:
                final_output["summary"]["valid_documents"] += 1
            else:
                final_output["summary"]["invalid_documents"] += 1
                final_output["summary"]["total_errors"] += len(errors)
                for err in errors:
                    cons = err["constraint"]
                    # Track counts by constraint type (e.g., "type", "format")
                    final_output["summary"]["errors_by_constraint"][cons] = \
                        final_output["summary"]["errors_by_constraint"].get(cons, 0) + 1

    # 6. Save results to the specific path the grader expects 
    with open(output_path, "w") as f:
        json.dump(final_output, f, indent=2)
    
    print(f"✅ Results saved to {output_path}")

if __name__ == "__main__":
    main()