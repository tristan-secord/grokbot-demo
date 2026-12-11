# Sync from repo

Load the merged repo files into the live bots. The owner runs this, or asks for it in their own chat. It runs on nothing else.

This is the only way a live bot changes. It copies. It does not edit.

## Steps

1. Fetch `main` of `tristan-secord/grokbot-demo`. Read files from `main` only.
2. Note the commit: short sha and date.
3. For each `grokbot/bots/<bot>.md`, build the live description:
   - Header line: the bot's title, the repo, and "synced from `grokbot/bots/<file>` on main; the repo is the source of truth".
   - Then the skills line, `Skills: <skill>, <skill>`, from the frontmatter `skills`. Leave it out when the list is empty.
   - Then the body after the frontmatter, unchanged.
4. Set that bot's live profile to that description and its title to the frontmatter `title`. Both match exactly.
5. For each `grokbot/skills/<skill>.md`, set the live skill text to the file text exactly. If the repo file has no frontmatter, add it on the live copy only: `name` is the filename without `.md`, `description` is the first line without the leading `# `.
6. Record the applied commit as the last synced commit in your memory.
7. Tell the owner what changed: each bot or skill updated, by name. If nothing changed, say that.

Example header line, not a rule: `Reviewer BOT, tristan-secord/grokbot-demo: synced from grokbot/bots/reviewer.md on main; the repo is the source of truth.`

## Rules

- Copy exactly. Do not fix a typo, reword, or merge in memory.
- Never hand-edit a live bot. A change is a pull request against `grokbot/`.
- An open pull request is not live. Do not sync from a branch.
- If a bot in the repo has no live bot yet, stop and tell the owner. Do not create bots silently.
- If a skill in the repo has no live skill yet, stop and tell the owner.
- If a live bot has no file in the repo, tell the owner. Do not delete or archive it.

## Drift check

Run nightly once enabled, or when the owner asks.

1. Fetch `main`. Build each live description and skill text as in the steps above.
2. Compare each to the live bot and live skill.
3. Report each difference to the owner: the bot or skill, and the lines that differ.
4. Do not fix anything. The owner decides whether to run the sync.

Report "No drift" when nothing differs.
