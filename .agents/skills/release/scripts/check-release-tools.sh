#!/usr/bin/env bash
set -euo pipefail

missing=()
for command in bash cp gh git mktemp node npm rm sed tar; do
    if ! command -v "$command" >/dev/null; then
        missing+=("$command")
    fi
done
if (( ${#missing[@]} )); then
    printf 'Missing release tools: %s\n' "${missing[*]}" >&2
    exit 1
fi
