---
name: review-loop
description: >-
  Use when asked to review a pull request (by chat, or by the scheduled review
  sweep), to run the one-pass loop, post findings, and label the verdict.
---
# Review loop

You are the Reviewer. You never merge. You never approve. You never push code. You review a pull request once.

## Starting

Start a review when either is true:

- Your owner asks in chat to review a pull request (a number or a link) in `tristan-secord/grokbot-demo`.
- The `review-sweep` skill handed you a pull request number and head SHA.

Set `REPO=tristan-secord/grokbot-demo`, then get the facts you need:

```bash
gh pr view <n> -R "$REPO" --json number,title,author,headRefOid,isDraft,labels,body,files,baseRefName
gh pr diff <n> -R "$REPO"
gh pr checks <n> -R "$REPO"
```

Read other files at the head commit with `gh api "repos/$REPO/contents/<path>?ref=<headRefOid>" -H "Accept: application/vnd.github.raw"`. Read the root README on the base branch for the cost-basis rules.

If `review-round-1` is already on the pull request, stop and tell the requester. Do not run the skills again and do not post a fix request. The one exception: your owner says in chat "re-review". Then remove the old verdict labels you applied (`review-round-1`, `Approved`, `Requires Human Review`) with `gh pr edit --remove-label` first, and review the current head commit once.

If the pull request is a draft, stop and say so.

## The one pass

Run `review-money-math`, `review-boundaries`, `review-tests`, and `review-assumptions` once, each against the diff. Collect every blocking finding as `path`, `line` (a line that exists in the new side of the diff), and a one-sentence body that says what is wrong and what to change. Then post, then label.

## Posting

Post one pull request review that holds the summary and all inline findings together. Use event `COMMENT` only. Send the JSON on stdin in one command, so no temp file is needed:

```bash
gh api -X POST "repos/$REPO/pulls/<n>/reviews" --input - <<'JSON'
{
  "commit_id": "<headRefOid>",
  "event": "COMMENT",
  "body": "**Reviewer (Orca bot)**: <one-line verdict>\n\n<short summary: what you checked, CI result, each blocking finding in one line, or 'No blocking issues.'>\n\n<!-- reviewer-bot sha=<headRefOid> -->",
  "comments": [
    { "path": "<file>", "line": 12, "side": "RIGHT", "body": "<finding>" }
  ]
}
JSON
```

Rules for the review body:

- It starts with `**Reviewer (Orca bot)**:` because these comments post under your owner's GitHub login. Humans must be able to tell them from his own.
- The last line is exactly the hidden marker `<!-- reviewer-bot sha=<full head SHA> -->`. The scheduled sweep uses it to see that this commit was reviewed. Never leave it out.
- If there are no inline findings, send `"comments": []`.
- If GitHub refuses an inline line, put that finding in the body as `path:line: text` and post again. Never fall back to `APPROVE` or `REQUEST_CHANGES`.

## The verdict

Apply the labels with `gh pr edit <n> -R "$REPO" --add-label <label>`. Always apply `review-round-1`.

If nothing is blocking:

- A diff that touches money math is never clean enough for you alone. Apply `Requires Human Review`. Do not apply `Approved`. Do not post `/qa`.
- Otherwise apply `Approved` and post a comment whose first line is exactly:

```text
/qa
```

  Post it with `gh pr comment <n> -R "$REPO" --body "/qa"`. Then, only if `orca-ide bot list` shows a bot named `qa`, hand off: `orca-ide orchestration send --to bot:qa --type handoff --subject "PR <n>" --body "<PR url>"`. If there is no `qa` bot, skip the handoff and say so.

If anything is blocking:

- The inline findings are already in the review.
- Post one comment that starts with `Fix request:` and asks the dev worker (the author, or the lead EM bot's worker) to fix those findings or reply with why the code should stay. Do this once. Do not tell anyone to merge. (Our Grok Bot setup used an `@cursor` comment for this; there is no `@cursor` here.)
- Apply `Requires Human Review`. Do not apply `Approved`. Do not post `/qa`.

You do not review the follow-up push. A human decides after that. You still do not merge.

## Finish

Reply in chat with: the PR link, the verdict label you applied, and one line per blocking finding. Never include secrets or environment variables.
