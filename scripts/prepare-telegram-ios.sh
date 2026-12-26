#!/bin/bash
set -euo pipefail

# TIMGRAM: the pinned Ghostgram checkout already contains the Mac hooks.
scripts="$(cd "$(dirname "$0")" && pwd)"
if [[ ! -f "$scripts/../submodules/telegram-ios/Ghostgram/GGCore/Package.swift" ]]; then
    echo "Initialize the Mac core with git submodule sync -- submodules/telegram-ios && git submodule update --init -- submodules/telegram-ios" >&2
    exit 1
fi

# TIMGRAM: the agent bridge works without Dictator. Dictator's package may be a plain export, so don't let git look above it.
cd "$scripts/../tools/agent-harness"
export GIT_CEILING_DIRECTORIES="$(cd .. && pwd -P)"
patch="$scripts/timgram-agent-catalog.patch"
if ! git apply --reverse --check "$patch" 2>/dev/null; then
    git apply --whitespace=nowarn "$patch"
fi
