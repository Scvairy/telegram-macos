#!/bin/sh
set -eu

scripts_dir=$(CDPATH= cd "$(dirname "$0")" && pwd)
ios="$scripts_dir/../submodules/telegram-ios"
patch="$scripts_dir/telegram-ios-macos.patch"
# TIMGRAM: apply recents independently to already-prepared Telegram checkouts.
recents="$scripts_dir/timgram-recents.patch"
recovery="$scripts_dir/timgram-postbox-recovery.patch"
# TIMGRAM: the submodule is Ghostgram; this links its core into TelegramCore's SwiftPM target.
ghostgram="$scripts_dir/timgram-ghostgram.patch"
engine="$ios/third-party/mtproto-engine"
engine_revision=f2807beb89bc0d33dd4613a1d6297fa1096f7362

if [ ! -f "$ios/submodules/TelegramCore/Package.swift" ] || [ ! -e "$engine/.git" ]; then
    printf '%s\n' 'Initialize Telegram-iOS with git submodule update --init --recursive before preparing the macOS build.' >&2
    exit 1
fi

case "$#:${1-}" in
    0:) ;;
    1:--reverse)
        # TIMGRAM: reverse the independent Ghostgram, Postbox and recents patches before the base patch.
        if git -C "$ios" apply --reverse --check "$ghostgram" 2>/dev/null; then
            git -C "$ios" apply --reverse --whitespace=nowarn "$ghostgram"
        fi
        if git -C "$ios" apply --reverse --check "$recovery" 2>/dev/null; then
            git -C "$ios" apply --reverse --whitespace=nowarn "$recovery"
        fi
        if git -C "$ios" apply --reverse --check "$recents" 2>/dev/null; then
            git -C "$ios" apply --reverse --whitespace=nowarn "$recents"
        fi
        if ! git -C "$ios" apply --check "$patch" 2>/dev/null; then
            git -C "$ios" apply --reverse --whitespace=nowarn "$patch"
        fi
        exit 0
        ;;
    *)
        printf 'Usage: %s [--reverse]\n' "$0" >&2
        exit 2
        ;;
esac

if ! git -C "$ios" apply --reverse --check "$patch" 2>/dev/null; then
    git -C "$ios" apply --whitespace=nowarn "$patch"
fi

# TIMGRAM: the iCloud entitlement must ship with the local-only token policy.
if ! git -C "$ios" apply --reverse --check "$recents" 2>/dev/null; then
    git -C "$ios" apply --whitespace=nowarn "$recents"
fi

# TIMGRAM: recover stale merged operation queues on prepared and new checkouts.
if ! git -C "$ios" apply --reverse --check "$recovery" 2>/dev/null; then
    git -C "$ios" apply --whitespace=nowarn "$recovery"
fi

# TIMGRAM: only a Ghostgram checkout has the GGCore package; plain Telegram-iOS builds without it.
if [ -f "$ios/Ghostgram/GGCore/Package.swift" ] && ! git -C "$ios" apply --reverse --check "$ghostgram" 2>/dev/null; then
    git -C "$ios" apply --whitespace=nowarn "$ghostgram"
fi

if [ "$(git -C "$engine" rev-parse HEAD)" != "$engine_revision" ]; then
    if ! git -C "$engine" cat-file -e "$engine_revision^{commit}" 2>/dev/null; then
        git -C "$engine" fetch --no-tags --depth=1 https://github.com/TelegramMessenger/mtproto-engine "$engine_revision"
    fi
    git -C "$engine" switch --quiet --detach "$engine_revision"
fi
