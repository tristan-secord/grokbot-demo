import { readFileSync, readdirSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

const root = fileURLToPath(new URL("..", import.meta.url));
const grokbot = path.join(root, "grokbot");

const LABEL_NAMES = [
  "review-round-1",
  "Approved",
  "Requires Human Review",
  "tested - pass",
  "tested - failed",
  "tested - skipped",
];

const FRONTMATTER_KEYS = ["name", "title", "role", "services", "skills", "triggers"] as const;

function frontmatter(markdown: string): string {
  expect(markdown.startsWith("---\n")).toBe(true);
  const end = markdown.indexOf("\n---\n", 4);
  expect(end).toBeGreaterThan(0);
  return markdown.slice(4, end);
}

function listUnder(front: string, key: string): string[] {
  const lines = front.split("\n");
  const start = lines.findIndex((line) => line.startsWith(`${key}:`));
  expect(start).toBeGreaterThanOrEqual(0);
  const inline = lines[start]?.slice(key.length + 1).trim() ?? "";
  if (inline === "[]") return [];
  const items: string[] = [];
  for (const line of lines.slice(start + 1)) {
    if (!line.startsWith("  - ")) break;
    items.push(line.slice(4).trim());
  }
  return items;
}

describe("grokbot config", () => {
  it("lists the review and QA labels", () => {
    const labels = JSON.parse(readFileSync(path.join(grokbot, "labels.json"), "utf8")) as {
      name: string;
      color: string;
      description: string;
    }[];
    expect(labels.map((label) => label.name)).toEqual(LABEL_NAMES);
    for (const label of labels) {
      expect(label.color).toMatch(/^[0-9a-f]{6}$/);
      expect(label.description.length).toBeGreaterThan(0);
    }
  });

  it("gives every bot the required frontmatter and real skill files", () => {
    const bots = readdirSync(path.join(grokbot, "bots")).filter((name) => name.endsWith(".md")).sort();
    expect(bots).toEqual([
      "alerts-em.md",
      "chief-of-staff.md",
      "investigator.md",
      "market-data-em.md",
      "portfolio-em.md",
      "qa.md",
      "reviewer.md",
    ]);
    const skills = new Set(readdirSync(path.join(grokbot, "skills")));
    for (const file of bots) {
      const front = frontmatter(readFileSync(path.join(grokbot, "bots", file), "utf8"));
      for (const key of FRONTMATTER_KEYS) {
        expect(front).toContain(`${key}:`);
      }
      expect(front.startsWith(`name: ${file.replace(/\.md$/, "")}\n`)).toBe(true);
      for (const skill of listUnder(front, "skills")) {
        expect(skills.has(`${skill}.md`)).toBe(true);
      }
    }
  });

  it("keeps the plan template and the Position Alerts row", () => {
    const template = readFileSync(path.join(grokbot, "plans", "_template.md"), "utf8");
    for (const heading of [
      "## Summary",
      "## Decisions log",
      "## Open Questions",
      "## Data Models",
      "## API Contracts",
      "## Per-service changes",
      "## Dependencies & Sequencing",
      "## Ticket breakdown",
      "## Risks",
      "## Testing Strategy",
      "## Rollout",
    ]) {
      expect(template).toContain(heading);
    }
    expect(template).toContain("```mermaid");
    const projects = readFileSync(path.join(grokbot, "projects.md"), "utf8");
    expect(projects).toContain("Position Alerts");
    expect(projects).toContain("Consulted EMs");
    expect(projects).toContain("Plan link");
    expect(projects).toContain("GrokBot POC");
    expect(projects).toContain("Platform EM BOT");
    expect(projects).toContain("superseded");
    expect(projects).toContain("parked");
    expect(projects).toContain("planning");
  });

  it("tells every bot not to edit profiles in place", () => {
    const botFiles = readdirSync(path.join(grokbot, "bots")).filter((name) => name.endsWith(".md"));
    expect(botFiles.length).toBeGreaterThan(0);
    for (const file of botFiles) {
      const text = readFileSync(path.join(grokbot, "bots", file), "utf8");
      expect(text, file).toContain("Never edit your own profile");
      expect(text, file).toContain("open a pull request against `grokbot/`");
    }
  });

  it("keeps project names out of bot files and the planning skills", () => {
    const banned = "Position Alerts";
    const botFiles = readdirSync(path.join(grokbot, "bots")).filter((name) => name.endsWith(".md"));
    for (const file of botFiles) {
      const text = readFileSync(path.join(grokbot, "bots", file), "utf8");
      expect(text, file).not.toContain(banned);
    }
    for (const file of ["feature-planning.md", "ticket-breakdown.md"]) {
      const text = readFileSync(path.join(grokbot, "skills", file), "utf8");
      expect(text, file).not.toContain(banned);
    }
  });
});
