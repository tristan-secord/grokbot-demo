# Bot flow test

This file exists only to test the Alerts EM, Developer and Reviewer bot flow. It was added by a harmless, docs-only ticket (ENG-27) so the flow can run end to end without touching code. Nothing in the services, the bot files under `grokbot/`, or `infra/` depends on it. It can be removed once the flow has been checked.

- **Alerts EM**: owns the alerts service, plans projects, writes the Linear tickets and delegates the work; it does not write code.
- **Developer**: implements one ticket on its own branch and opens a pull request into `main`; it asks the EM instead of guessing and never merges.
- **Reviewer**: reviews each pull request once against the review checklists, leaves a comment review, and never merges.
