# Working on the public Loom branch

Read [CONTRIBUTING.md](CONTRIBUTING.md) for the architecture rules, build and pull request checks. Follow [START_HERE](docs/START_HERE.md) for the screen structure and [HOW_TO](docs/HOW_TO.md) for package recipes. Use `tools/tgdocs/tgdocs search "topic"` to find relevant code.

Work in a topic branch from `loom`. Use only isolated Debug profiles and one Debug app build at a time. Keep generated outputs, credentials, local Xcode adjustments and unintended submodule changes out of the diff. Never publish, sign or upload a build as part of a contribution.

## Keep Timgram changes portable across Telegram-macOS releases

Timgram's own branch is `main` of the fork: branch from it, not from `loom`.

- Prefer existing hooks and extension points. Keep Timgram-specific logic and helpers in dedicated files whenever possible.
- Keep unavoidable edits to Telegram-owned files small. Mark each separate change with a nearby `// TIMGRAM:` comment explaining why it is needed and what must survive an upstream update. Use the file's comment syntax, such as `# TIMGRAM:` in shell scripts. Mark the original location of moved or removed code too.
- These markers are the exception to the rule against comments in code ([START_HERE](docs/START_HERE.md)).
- Never edit `packages/Loom` or another submodule for a Timgram change: the fork can't publish it. Put the change in this repository.
- Before submitting or updating a PR, review the full diff against its base, including build files. Check each upstream hunk for a relevant marker and move separable logic into Timgram files. When updating Telegram, search the previous tree for `TIMGRAM:`, verify each integration point, drop fixes already covered upstream, and test the affected paths.
- **Commits:** no `Co-Authored-By` or "Generated with" lines. Stage explicit paths, never `git add -A`.
