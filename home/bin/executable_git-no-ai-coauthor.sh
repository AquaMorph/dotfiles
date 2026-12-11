#!/bin/bash
# Git commit-msg hook that rejects AI co-author trailers such as Claude's.

message_file="$1"

if [[ -z "${message_file}" || ! -f "${message_file}" ]]; then
  echo "git-no-ai-coauthor: missing commit message file" >&2
  exit 1
fi

# Ignore comment lines git strips before committing.
matches=$(grep -v '^#' "${message_file}" \
  | grep -inE '^[[:space:]]*co-authored-by:.*(claude|anthropic)')

if [[ -n "${matches}" ]]; then
  echo "Commit rejected: remove the AI co-author trailer:" >&2
  echo "${matches}" >&2
  exit 1
fi
