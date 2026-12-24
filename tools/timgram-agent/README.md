# Timgram agent bridge

Lets AI agents on this Mac use the account open in Timgram for Mac, without a login of their own.

1. In Timgram, turn on **Settings → Timgram → Access for AI Agents**. It is off by default.
2. Register the MCP server, for example: `claude mcp add --scope user timgram -- /usr/bin/python3 <path>/timgram_mcp.py`.
   Dictator is not needed. To use the script outside this checkout, copy `telegram-tools.json` along with it.

- Each program asks once, in a card above the chat list. **Settings → Timgram → Programs with Access** lists the answers, with separate rules for Saved Messages and sending.
- The program is the nearest process above the MCP script that isn't a shell or an interpreter, such as Claude Code. One with a developer signature is remembered; any other has access only while it runs.
- Agents can read and search, and send messages. Every send asks in the same place; the card says what goes where. Everything else is refused, whatever Dictator's settings allow: deleting, editing, joining, admin and account actions.
- What they can send:
  - `send_message`: text with formatting, replies, quotes, effects, comments (chat and topic from `read_comments`).
  - `send_file`: photo, video, GIF, `.webp` sticker, voice, round video, music, document, or an album of 2 to 10 (`paths`).
  - `send_poll` (also quizzes), `send_checklist` (needs Premium; `done` ticks tasks right after sending), `send_location`, `send_contact`, `send_sticker`, `send_dice`. These, `send_file` and `send_message` take `reply_to`, `topic`, `silent` and `schedule_at`.
  - `forward_messages`, `share_live_location`, `saved_stickers` (favorites, saved GIFs), `send_custom_emoji`, `send_quick_reply`, `inline_query` then `send_inline_result`, `reply_story`, `start_bot`.
- `inline_query` also asks, because the query goes to the bot from your account.
- Files are absolute paths on this Mac, at most 40 MB each. Timgram follows symlinks first, shows the real name and folder, and sends a copy made before it asks. It refuses folders, empty files and its own data folders.
- An unknown parameter is refused, not ignored.
- Secret chats, hidden chats and service messages are not available, and nothing works while the passcode lock is on. Dictator's blocked chats also apply.
- The socket is `~/Library/Application Support/Timgram Agent/bridge.sock`, open to your macOS user only. The question per program keeps honest programs apart. It does not stop a hostile one running as you, which could start an approved agent itself or edit Timgram's settings.
- Sends are recorded in Dictator's action log (`telegram-actions.log`, source `timgram-bridge`).

Code: `TimgramAgent*.swift` in `packages/AIAssistantUI`, and `TimgramAgentMedia.swift` in `packages/ChatHistoryModel`. The action lists and sending parameters there and in `timgram_mcp.py` must match; `python3 test_timgram_mcp.py` checks that.
