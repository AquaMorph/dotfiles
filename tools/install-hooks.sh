#!/bin/bash
# Register tools/check.py as this clone's pre-commit and commit-msg hooks.
set -e
cd "$(git rev-parse --show-toplevel)"
git config hook.repo-check.event pre-commit
git config hook.repo-check.command 'python3 tools/check.py'
git config hook.repo-commit-msg.event commit-msg
git config hook.repo-commit-msg.command 'python3 tools/check.py commit-msg'
