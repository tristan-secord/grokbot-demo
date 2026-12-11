# Managed Agents templates

Request bodies for the Claude Managed Agents objects that run coding work.
Decisions are in `grokbot/plans/january-grokbot-managed-agents.md`.
The lead EM follows `grokbot/skills/agent-dispatch.md`.
No file here holds a secret.

| File | What it is |
| --- | --- |
| `environment.json` | Body for `POST /v1/environments`. Cloud, limited networking, no extra hosts, package managers on, MCP servers off. |
| `agent.json` | Body for `POST /v1/agents`. `claude-opus-5-5`, medium effort, `agent_toolset_20260401` with `auto` permissions, web fetch and web search off. The system prompt forbids push and merge and requires a patch in `/mnt/session/outputs/`. |
| `session.json` | Template for `POST /v1/sessions`. One session per ticket. Replace every `<...>` placeholder. Budget is 1000 USD minor units ($10). The first user message is the ticket prompt. |

## Placeholders in `session.json`

| Placeholder | Value |
| --- | --- |
| `<agent_id>`, `<environment_id>` | Ids returned when you create the agent and the environment. |
| `<ticket id> <title>` | Linear id and title, for example `ENG-80 Add fee column`. |
| `<developer first name>` | The developer who asked for the dispatch. |
| `<requester vault_id>` | That developer's vault. In the POC there is none: send `"vault_ids": []`. |
| `<owner>/<repo>` | The GitHub repository. |
| `<ticket url>`, `<service path>`, `<acceptance criteria ...>`, `<description>` | From the Linear ticket. |

Do not change `budget`.
Do not add a GitHub token to the session.

## Create the objects

The key comes from an environment variable.
Never paste it into a chat, a ticket, a file or a command line.
The helper below sends it through a process substitution, so it does not show in `ps` or in the shell history.

```bash
export MA_API_KEY   # set from the bot secret, for example ANTHROPIC_HARNESS_BUILD_KEY
ma() {
  curl -sS --fail-with-body \
    -H @<(printf 'x-api-key: %s\n' "$MA_API_KEY") \
    -H 'anthropic-version: 2026-10-21' \
    -H 'anthropic-beta: managed-agents-2026-04-01' \
    -H 'content-type: application/json' "$@"
}
base=https://api.anthropic.com/v1

env_id=$(ma -X POST "$base/environments" --data-binary @grokbot/managed-agents/environment.json | jq -r .id)
agent_id=$(ma -X POST "$base/agents" --data-binary @grokbot/managed-agents/agent.json | jq -r .id)
```

Create the environment and the agent once, then reuse their ids.
For each ticket, fill the template and create the session:

```bash
jq --arg agent "$agent_id" --arg env "$env_id" --arg title "ENG-80 Add fee column" \
   --arg ticket ENG-80 --arg requester Tristan --arg em "Trading Core EM BOT" --arg text "$prompt" \
   '.agent = $agent | .environment_id = $env | .title = $title
    | .metadata = {ticket_id: $ticket, requester: $requester, lead_em: $em}
    | .vault_ids = []
    | .resources[0].url = "https://github.com/tristan-secord/grokbot-demo"
    | .initial_events[0].content[0].text = $text' \
   grokbot/managed-agents/session.json > /tmp/session.json
ma -X POST "$base/sessions" --data-binary @/tmp/session.json | jq -r .id
```

`$prompt` is the `text` from `session.json` with the ticket's values filled in.

## Patches

The session has no GitHub token.
It writes `<ticket id>-<n>.patch` and `<ticket id>-pr.md` to `/mnt/session/outputs/`.
List them with `GET /v1/files?scope_id=<session id>` and download each with `GET /v1/files/<file id>/content`.
The EM applies the patch with `git am` on branch `<ticket id>-<description>`, pushes with `gh` and opens the PR.

## Clean up

Do this after the PR merges or closes.

| Object | How | Note |
| --- | --- | --- |
| Session | `POST /v1/sessions/<id>/archive`, then `DELETE /v1/sessions/<id>` | Every session, every ticket. |
| Environment | `DELETE /v1/environments/<id>` | Only when no session uses it. |
| Agent | `POST /v1/agents/<id>/archive` | Agents cannot be deleted or un-archived. Recreate from `agent.json` as a new agent. |

Guardrails while sessions run: `scripts/managed-agents/watchdog.sh`.
Emergency stop: `docs/grokbot/kill-switch.md`.
