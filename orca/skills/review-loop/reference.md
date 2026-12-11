# Review loop: rare cases

Read this only when `SKILL.md` sends you here. `REPO=tristan-secord/grokbot-demo`.

## A. Your owner says "re-review"

This is the only exception to "one review per pull request". Remove the old verdict labels you applied (`review-round-1`, `Approved`, `Requires Human Review`) with `gh pr edit <n> -R "$REPO" --remove-label <label>` first, then review the current head commit once.

## B. GitHub refuses an inline line

Put that finding in the review body as `path:line: text` and post again. Never fall back to `APPROVE` or `REQUEST_CHANGES`.

## C. Hand off to QA

Only after posting `/qa`, and only if `orca-ide bot list` shows a bot named `qa`: `orca-ide orchestration send --to bot:qa --type handoff --subject "PR <n>" --body "<PR url>"`. If there is no `qa` bot, skip the handoff and say so.
