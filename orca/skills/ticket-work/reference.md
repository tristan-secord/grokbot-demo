# Ticket work: rare cases

Read this only when `SKILL.md` sends you here. Same rules as `SKILL.md`; `orca` is `"${ORCA_CLI_COMMAND:-orca}"`.

## A. `--repo grokbot-demo` is refused

Run `orca repo list` and use the selector it prints for grokbot-demo.

## B. The worker start fails (state `failed`)

Reply to the EM with the one-line reason (`orca orchestration reply --id <msg> --body 'Failed <ID>: could not start a worker: <reason>'`), tell your owner here, and stop.

## C. The worker stops at a permission prompt

That prompt is for your owner (it shows under **Needs you**). Do not approve it yourself.

## D. The PR body lacks the Ticket link or `Open questions / answers`

Send the worker one follow-up and wait: `orca orchestration send --to dispatch:<dispatchId> --subject 'PR body' --body 'Add the Ticket link and Open questions / answers.'`

## E. The worker succeeded without a PR, or failed

Reply to the EM with `Failed <ID>: <one-line reason>` and the worker's last output summary, tell your owner here what is needed, and set the item to Needs you (`orca bot item set <n> --status needs-you --note '<reason>'`). Do not start a second worker for the same ticket unless your owner says so (then `worker-start --task <taskId> --retry-of <dispatchId>`).
