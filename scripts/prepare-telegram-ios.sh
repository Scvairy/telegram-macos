#!/bin/bash
set -euo pipefail

# TIMGRAM: keep Loom's Telegram-iOS revision and overlay the shared Ghostgram modules.
scripts="$(cd "$(dirname "$0")" && pwd)"
cd "$scripts/../submodules/telegram-ios"
revision=39f9dce5740e7c7396bbcb6f97e7fb7f401e7cb4
if ! git cat-file -e "$revision^{commit}" 2>/dev/null; then
    git fetch --no-tags --depth=1 https://github.com/Scvairy/ghostgram.git "$revision"
fi
if [[ ! -d Ghostgram ]]; then
    git archive "$revision" Ghostgram/GGCore Ghostgram/GGHooks/Core Ghostgram/Features/Shared Ghostgram/Features/Extras/Core | tar xf -
fi
for patch in "$scripts"/timgram-{ghostgram,recents,postbox-recovery}.patch; do
    if ! git apply --reverse --check "$patch" 2>/dev/null; then
        git apply --whitespace=nowarn "$patch"
    fi
done

# TIMGRAM: the agent bridge works without Dictator. Dictator's package may be a plain export, so don't let git look above it.
cd "$scripts/../tools/agent-harness"
export GIT_CEILING_DIRECTORIES="$(cd .. && pwd -P)"
patch="$scripts/timgram-agent-catalog.patch"
if ! git apply --reverse --check "$patch" 2>/dev/null; then
    git apply --whitespace=nowarn "$patch"
fi
