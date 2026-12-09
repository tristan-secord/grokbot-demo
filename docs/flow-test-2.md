# Bot flow test 2

1. Ticket created: the Alerts EM writes the Linear ticket and delegates it.
2. Developer opens PR: the Developer implements the ticket on its branch and opens a pull request into `main`.
3. Reviewer comments: the Reviewer checks the pull request against the review checklists and leaves a comment review.
4. Fix pushed: the Developer pushes fixes for blocking comments to the same branch.
5. Human merges: a human reviews and merges the pull request.
