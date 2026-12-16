#!/usr/bin/env bash
# Password policy gate (variant: min length 13, symbol NOT required).
# Calls POST /api/admin/check-password of a running app and fails if any weak
# example is accepted or any strong example is rejected.
#
# Usage: check-password-policy.sh <base-url> [min-length]
#   e.g. check-password-policy.sh http://127.0.0.1:8000 13
set -euo pipefail

usage() {
  echo "usage: $0 <base-url> [min-length]" >&2
  exit 2
}

[[ $# -ge 1 ]] || usage
BASE_URL="${1%/}"
MIN_LENGTH="${2:-13}"

# Examples are public test values, not credentials.
# Must be REJECTED: one rule broken each.
WEAK=(
  "Tram12Route4"   # 12 chars: shorter than 13
  "tram12route45"  # no upper case
  "TRAM12ROUTE45"  # no lower case
  "TramRouteBusX"  # no digit
  "Password123"    # common + short
  "qwerty123"      # common
)
# Must be ACCEPTED: 13+ chars, mixed case, digit; a symbol is optional.
STRONG=(
  "Tram12Route45"  # exactly 13, no symbol
  "Bus!Line2026x"  # 13 with a symbol
  "Metro7LineAlmaty2026"
)

check() {
  local value="$1" body
  body=$(jq -cn --arg p "$value" '{password: $p}')
  curl -fsS -X POST "$BASE_URL/api/admin/check-password" \
    -H 'content-type: application/json' -d "$body"
}

fail=0

policy=$(check "${STRONG[0]}")
if [[ "$(jq -r '.min_length' <<<"$policy")" != "$MIN_LENGTH" ]]; then
  echo "FAIL: app min_length is $(jq -r '.min_length' <<<"$policy"), expected $MIN_LENGTH"
  fail=1
fi
if [[ "$(jq -r '.require_symbol' <<<"$policy")" != "false" ]]; then
  echo "FAIL: app requires a symbol, the variant does not"
  fail=1
fi

for value in "${WEAK[@]}"; do
  if [[ "$(check "$value" | jq -r '.ok')" == "true" ]]; then
    echo "FAIL: weak example accepted (length ${#value})"
    fail=1
  else
    echo "ok:   weak example rejected (length ${#value})"
  fi
done

for value in "${STRONG[@]}"; do
  if [[ "$(check "$value" | jq -r '.ok')" == "true" ]]; then
    echo "ok:   strong example accepted (length ${#value})"
  else
    echo "FAIL: strong example rejected (length ${#value})"
    fail=1
  fi
done

if [[ $fail -ne 0 ]]; then
  echo "password policy check FAILED" >&2
  exit 1
fi
echo "password policy check passed (min length $MIN_LENGTH, symbol not required)"
