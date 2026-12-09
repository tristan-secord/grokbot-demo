---
name: review-sweep
description: >-
  Use when a scheduled run says "Run the review sweep": find the next open pull
  request that has no Reviewer verdict yet, claim it, and review it once.
---
# Review sweep

Orca Cloud is not connected here, so a pull request being opened cannot wake you. A schedule wakes you every 15 minutes instead, and a precheck script has already confirmed that at least one pull request is waiting.

## Steps

1. Run the claim script from your home folder. It prints one line, `<number> <head SHA> <title>`, and records a lock so the next scheduled run does not pick the same pull request while you are still working:

   ```bash
   bash bin/pending-prs.sh --claim
   ```

2. If it prints nothing, another run took it or it was reviewed meanwhile. Reply "Nothing to review." and stop.
3. Run the `review-loop` skill on that pull request, once. Use the printed head SHA as the commit you review and put it in the hidden marker.
4. Review one pull request per run, never more. The next scheduled run takes the next one.

## What the script skips

It skips a pull request when any of these is true, so a re-run never reviews twice:

- It is a draft, or was opened before the sweep's start date (older pull requests are not swept; ask for them by chat).
- It already carries `review-round-1`, `Approved` or `Requires Human Review`.
- A review or comment already holds the marker `reviewer-bot sha=<its current head SHA>`.
- A claim lock for that number and head SHA is less than 45 minutes old.

Do not edit the script. If it fails, say what it printed to stderr and stop.
