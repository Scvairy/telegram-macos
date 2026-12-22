# Timgram agent bridge

Lets AI agents on this Mac use the account open in Timgram for Mac, without a login of their own.

1. In Timgram, turn on **Settings → Timgram → Access for AI Agents**. It is off by default.
2. Register the MCP server, for example: `claude mcp add --scope user timgram -- /usr/bin/python3 <path>/timgram_mcp.py`.
   It needs `telegram-tools.json` next to it, this checkout, or Dictator.app in `/Applications`.

- Each program asks once, in a card above the chat list. **Settings → Timgram → Programs with Access** lists the answers, with separate rules for Saved Messages and sending.
- The program is the nearest process above the MCP script that isn't a shell or an interpreter, such as Claude Code. One with a developer signature is remembered; any other has access only while it runs.
- Agents can read and search. `send_message` always asks in the same place. Everything else is refused, whatever Dictator's settings allow.
- Secret chats, hidden chats and service messages are not available, and nothing works while the passcode lock is on. Dictator's blocked chats also apply.
- The socket is `~/Library/Application Support/Timgram Agent/bridge.sock`, open to your macOS user only. The question per program keeps honest programs apart. It does not stop a hostile one running as you, which could start an approved agent itself or edit Timgram's settings.
- Sends are recorded in Dictator's action log (`telegram-actions.log`, source `timgram-bridge`).

Code: `TimgramAgentBridge*.swift` in `packages/AIAssistantUI`. The action lists there and in `timgram_mcp.py` must match; `python3 test_timgram_mcp.py` checks that.
