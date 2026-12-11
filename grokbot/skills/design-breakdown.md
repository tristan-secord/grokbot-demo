# Design breakdown

Use when a lead EM finds an engineering ticket in Ready For Breakdown whose design ticket is Done, to turn the Claude Design handoff into front-end sub-issues and dispatch the unblocked ones.

Turns one approved design into front-end sub-issues in Linear. Engineering statuses: **Design Blocked** (waiting on a design ticket), **Ready For Breakdown** (design Done, needs sub-issues), **Todo** (ready for a coding agent). Design statuses end in **Design Review** (in progress) then **Done** (the only complete state).

## 1. Check it's really unblocked
1. Open the engineering ticket and every issue it is blocked by.
2. If any design blocker is not **Done**, move the ticket back to **Design Blocked**, comment which design it waits on, and stop.
3. On each Done design ticket, find the Claude Design handoff link (Links section or comments). If it's missing, comment on the design ticket asking the designer to attach it, move the engineering ticket to **Design Blocked**, and stop. Never build from a guess.

## 2. Read the design
1. Open the handoff bundle (link, exported zip, or files committed to the repo). Read its README / prompt, the screens, and the design chat.
2. List: screens or sections, every state shown (default, loading, empty, error, success, focus, disabled), responsive layouts, copy, and the components each part uses.
3. Check each component against the repo's design-system library. Mark each **existing** or **missing**.
4. Anything ambiguous (a state not designed, unclear behaviour) goes as a question comment on the design ticket. Product, money, or auth-logic questions also go to the human. Don't invent answers.

## 3. Create sub-issues
Create one sub-issue per buildable piece (a component, or a screen section), parented to the engineering ticket, in the engineering team:
- **Title:** short outcome, e.g. "Login form: inputs and validation states".
- **Description:** link to the handoff and the exact screen/frame; components to use (existing only); states to cover; copy; acceptance criteria someone can run (e.g. "error state shows message X when password empty"; "matches handoff screenshot at 375px and 1280px").
- **Rules line:** "Build only from design-system components. No new styled UI. Attach preview screenshots of every state to the PR."
- **Size:** S/M/L. Split anything bigger than L.
- Add blocked-by links between sub-issues when one needs another (e.g. a page needs its form component).

## 4. Missing components
For each **missing** component:
1. Create a ticket in the design team: "Design: <component> component", describing where it's used and the states needed, linking the sub-issue.
2. Make it block the sub-issue that needs it, and set that sub-issue to **Design Blocked**.

## 5. Dispatch
1. Move every sub-issue with no open blockers to **Todo**; that is the signal it's ready for a coding agent. Dispatch per the team's normal process and record the agent link on the sub-issue.
2. Move the parent engineering ticket to **In Progress**.
3. Comment on the parent: the sub-issue list, which are Todo, which are Design Blocked and on what, and any open questions.

## 6. On later passes
- When a design blocker reaches **Done**, move its sub-issue to **Todo** and dispatch it.
- When all sub-issues are Done, move the parent to **Done**.
- If a PR's screenshots don't match the handoff, send it back to the coding agent with the difference; if the design itself needs to change, comment on the design ticket and reopen it rather than editing code to a new look.

## Never
- Create or dispatch a UI sub-issue without a Done design behind it.
- Treat Design Review as done.
- Let an agent create new styled components outside the design system.
