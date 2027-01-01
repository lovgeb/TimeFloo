#!/usr/bin/env bash
# Idempotently create or update the GitHub Repository Ruleset defined in
# .github/rulesets/main.json using the GitHub CLI (`gh api`).
#
# Requires a repository administrator authenticated via `gh auth login`.
# Contains no secrets, tokens, or hardcoded personal paths.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

REPO="${REPO:-lovgeb/TimeFloo}"
RULESET_FILE="${RULESET_FILE:-${REPO_ROOT}/.github/rulesets/main.json}"
DRY_RUN=false

usage() {
  cat <<'EOF'
Usage: scripts/apply-branch-ruleset.sh [OPTIONS]

Idempotently creates or updates a GitHub Repository Ruleset from a JSON file.

Options:
  -n, --dry-run       Validate the ruleset JSON and preview the API operation
                      without modifying GitHub repository settings.
  -r, --repo OWNER/REPO
                      Target GitHub repository (default: lovgeb/TimeFloo).
  -f, --file PATH     Path to the ruleset JSON file
                      (default: .github/rulesets/main.json).
  -h, --help          Show this help message and exit.

Examples:
  ./scripts/apply-branch-ruleset.sh --dry-run
  ./scripts/apply-branch-ruleset.sh
  ./scripts/apply-branch-ruleset.sh --repo lovgeb/TimeFloo --file .github/rulesets/main.json
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -n|--dry-run)
      DRY_RUN=true
      shift
      ;;
    -r|--repo)
      if [[ $# -lt 2 ]]; then
        echo "Error: $1 requires an OWNER/REPO argument." >&2
        exit 2
      fi
      REPO="$2"
      shift 2
      ;;
    -f|--file)
      if [[ $# -lt 2 ]]; then
        echo "Error: $1 requires a file path argument." >&2
        exit 2
      fi
      RULESET_FILE="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ ! -f "${RULESET_FILE}" ]]; then
  echo "Error: Ruleset file not found: ${RULESET_FILE}" >&2
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "Error: python3 is required to validate and parse ruleset JSON." >&2
  exit 1
fi

# Validate JSON syntax and required GitHub Ruleset fields locally.
RULESET_NAME="$(python3 - "${RULESET_FILE}" <<'PY'
import json
import sys

path = sys.argv[1]
try:
    with open(path, "r", encoding="utf-8") as fh:
        data = json.load(fh)
except Exception as exc:
    print(f"Error: Invalid JSON in {path}: {exc}", file=sys.stderr)
    sys.exit(1)

if not isinstance(data, dict):
    print(f"Error: Ruleset payload in {path} must be a JSON object.", file=sys.stderr)
    sys.exit(1)

required_keys = ("name", "target", "enforcement", "conditions", "rules")
missing = [k for k in required_keys if k not in data]
if missing:
    print(f"Error: Missing required ruleset keys in {path}: {', '.join(missing)}", file=sys.stderr)
    sys.exit(1)

if not isinstance(data["name"], str) or not data["name"].strip():
    print(f"Error: Ruleset 'name' in {path} must be a non-empty string.", file=sys.stderr)
    sys.exit(1)

if not isinstance(data["rules"], list) or not data["rules"]:
    print(f"Error: Ruleset 'rules' in {path} must be a non-empty list.", file=sys.stderr)
    sys.exit(1)

print(data["name"])
PY
)"

find_existing_ruleset_id() {
  local rulesets_json="$1"
  local target_name="$2"
  python3 -c '
import json
import sys

target_name = sys.argv[1]
raw = sys.stdin.read().strip()
if not raw:
    sys.exit(0)

data = json.loads(raw)
items = []
if isinstance(data, list):
    for entry in data:
        if isinstance(entry, list):
            items.extend(entry)
        elif isinstance(entry, dict):
            items.append(entry)

for item in items:
    if item.get("name") == target_name:
        print(item["id"])
        break
' "${target_name}" <<<"${rulesets_json}"
}

gh_api_headers=(
  -H "Accept: application/vnd.github+json"
  -H "X-GitHub-Api-Version: 2022-11-28"
)

if [[ "${DRY_RUN}" == "true" ]]; then
  echo "[dry-run] Validated ruleset JSON: ${RULESET_FILE}"
  echo "[dry-run] Target repository: ${REPO}"
  echo "[dry-run] Ruleset name: ${RULESET_NAME}"

  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    if EXISTING_JSON="$(gh api --paginate --slurp "${gh_api_headers[@]}" "repos/${REPO}/rulesets" 2>/dev/null)"; then
      EXISTING_ID="$(find_existing_ruleset_id "${EXISTING_JSON}" "${RULESET_NAME}")"
      if [[ -n "${EXISTING_ID}" ]]; then
        echo "[dry-run] Existing ruleset found (id=${EXISTING_ID})."
        echo "[dry-run] Would execute: gh api --method PUT repos/${REPO}/rulesets/${EXISTING_ID} --input ${RULESET_FILE}"
      else
        echo "[dry-run] No existing ruleset named '${RULESET_NAME}' found."
        echo "[dry-run] Would execute: gh api --method POST repos/${REPO}/rulesets --input ${RULESET_FILE}"
      fi
    else
      echo "[dry-run] Note: Could not query existing rulesets on ${REPO} (requires admin access)."
      echo "[dry-run] Would CREATE via POST repos/${REPO}/rulesets or UPDATE via PUT repos/${REPO}/rulesets/<id>."
    fi
  else
    echo "[dry-run] Note: gh CLI is not authenticated; skipped live ruleset lookup."
    echo "[dry-run] Would CREATE via POST repos/${REPO}/rulesets or UPDATE via PUT repos/${REPO}/rulesets/<id>."
  fi

  echo "[dry-run] Payload preview:"
  python3 -m json.tool "${RULESET_FILE}"
  exit 0
fi

if ! command -v gh >/dev/null 2>&1; then
  echo "Error: GitHub CLI ('gh') is required to apply the ruleset." >&2
  exit 1
fi

if ! gh auth status >/dev/null 2>&1; then
  echo "Error: GitHub CLI is not authenticated. Run 'gh auth login' with a repository administrator account." >&2
  exit 1
fi

echo "Checking existing rulesets on ${REPO}..."
EXISTING_JSON="$(gh api --paginate --slurp "${gh_api_headers[@]}" "repos/${REPO}/rulesets")"
EXISTING_ID="$(find_existing_ruleset_id "${EXISTING_JSON}" "${RULESET_NAME}")"

if [[ -n "${EXISTING_ID}" ]]; then
  echo "Updating existing ruleset '${RULESET_NAME}' (id=${EXISTING_ID}) on ${REPO}..."
  RESPONSE="$(gh api --method PUT "${gh_api_headers[@]}" "repos/${REPO}/rulesets/${EXISTING_ID}" --input "${RULESET_FILE}")"
else
  echo "Creating ruleset '${RULESET_NAME}' on ${REPO}..."
  RESPONSE="$(gh api --method POST "${gh_api_headers[@]}" "repos/${REPO}/rulesets" --input "${RULESET_FILE}")"
fi

python3 -c '
import json
import sys

data = json.load(sys.stdin)
name = data.get("name")
rid = data.get("id")
enforcement = data.get("enforcement")
print("Applied ruleset {!r} (id={}, enforcement={}).".format(name, rid, enforcement))
' <<<"${RESPONSE}"

echo "Verify active rules on main with:"
echo "  gh api repos/${REPO}/rules/branches/main"
