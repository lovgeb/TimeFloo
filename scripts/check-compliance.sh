#!/usr/bin/env bash
set -euo pipefail

# Enforces public-repository compliance hygiene rules from COMPLIANCE.md:L24-L33.
# Rejects:
#   1. Forbidden file extensions (keys, certs, provisioning profiles, databases,
#      and unexpected .sdef / .plist dumps).
#   2. Hardcoded personal home directory paths (/Users/<name> or /home/<name>).

# Explicit, narrow allowlist for future first-party TimeFloo bundle files
# planned in PLAN.md (Phase 2: optional TimeFloo .sdef dictionary & Info.plist).
is_allowlisted_path() {
  case "$1" in
    Sources/TimeFlooApp/Resources/Info.plist|\
    Sources/TimeFlooApp/Resources/TimeFloo.sdef)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

files=()
if [ "$#" -gt 0 ]; then
  files=("$@")
else
  while IFS= read -r -d '' f; do
    files+=("$f")
  done < <(git ls-files -z)
fi

violations=0

report_violation() {
  echo "COMPLIANCE VIOLATION: $1" >&2
  violations=$((violations + 1))
}

for file in "${files[@]}"; do
  # Normalize leading ./ if present
  rel="${file#./}"
  lower_rel="$(printf '%s' "$rel" | tr '[:upper:]' '[:lower:]')"

  # 1. Check forbidden file extensions (keys, certs, provisioning profiles, DBs)
  case "$lower_rel" in
    *.pem|*.key|*.p12|*.p8|*.cer|*.crt|*.mobileprovision|*.provisionprofile)
      report_violation "$rel — private key, certificate, or provisioning profile files must never be committed (see COMPLIANCE.md)."
      continue
      ;;
    *.sqlite|*.sqlite3|*.sqlite-*|*.db|*.db-*)
      report_violation "$rel — SQLite/database files must never be committed (see COMPLIANCE.md)."
      continue
      ;;
    *.sdef|*.plist)
      if ! is_allowlisted_path "$rel"; then
        report_violation "$rel — unexpected .sdef/.plist dump is forbidden (see COMPLIANCE.md). If this is a first-party TimeFloo asset, add its exact path to is_allowlisted_path() in scripts/check-compliance.sh."
        continue
      fi
      ;;
  esac

  # 2. Check inline content for personal home directory paths
  if [ -f "$file" ]; then
    # Match realistic personal home paths (/Users/<name> or /home/<name>)
    # without false-positiving on generic policy prose mentioning '/Users/' alone.
    if matches="$(grep -nEI '(^|[^A-Za-z0-9_])(/Users/|/home/)[A-Za-z0-9._-]+' "$file" || true)"; then
      if [ -n "$matches" ]; then
        report_violation "$rel — contains hardcoded personal home directory path (see COMPLIANCE.md):"
        while IFS= read -r line; do
          echo "  $rel:$line" >&2
        done <<< "$matches"
      fi
    fi
  fi
done

if [ "$violations" -gt 0 ]; then
  echo "" >&2
  echo "Compliance check failed with $violations violation(s). Remove forbidden files or redact personal paths before committing." >&2
  exit 1
fi
