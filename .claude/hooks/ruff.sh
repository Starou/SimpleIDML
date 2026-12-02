#!/bin/sh
# PostToolUse hook (Edit|Write|MultiEdit): format and lint the edited Python file with Ruff.
# Remaining `ruff check` errors are sent back to Claude (exit code 2) so they get fixed.

f=$(jq -r '.tool_input.file_path // .tool_response.filePath // empty')

case "$f" in
    *.py) ;;
    *) exit 0 ;;
esac
[ -f "$f" ] || exit 0
command -v ruff >/dev/null 2>&1 || exit 0

ruff format --quiet "$f"
ruff check --quiet --fix "$f" >/dev/null 2>&1

if ! out=$(ruff check --output-format concise "$f" 2>&1); then
    printf 'Ruff errors remain in %s, fix them:\n%s\n' "$f" "$out" >&2
    exit 2
fi
exit 0
