import { PortfolioError } from "./domain/errors.js";
import { loadDemoDigest, loadDemoSnapshot } from "./app/demo.js";
import { DEMO_AS_OF } from "./providers/fixture/data.js";
import { renderPnl, renderPositions } from "./render.js";

export type CliCommand = "digest" | "positions" | "pnl" | "help";

export interface CliSuccess {
  ok: true;
  command: CliCommand;
  asOf?: string;
}

export interface CliFailure {
  ok: false;
  message: string;
}

export function parseCliArgs(argv: readonly string[]): CliSuccess | CliFailure {
  let command: CliCommand | undefined;
  let asOf: string | undefined;

  for (let index = 0; index < argv.length; index += 1) {
    const arg = argv[index];
    if (arg === undefined) continue;

    if (arg === "--as-of") {
      const value = argv[index + 1];
      if (value === undefined || value.startsWith("-")) {
        return { ok: false, message: "Option --as-of needs a YYYY-MM-DD date." };
      }
      if (asOf !== undefined) {
        return { ok: false, message: "Repeat option --as-of." };
      }
      asOf = value;
      index += 1;
      continue;
    }

    if (arg === "--help" || arg === "-h" || arg === "help") {
      if (command !== undefined && command !== "help") {
        return { ok: false, message: "help cannot be combined with another command." };
      }
      command = "help";
      continue;
    }

    if (arg.startsWith("-")) {
      return { ok: false, message: `Unknown option ${arg}.` };
    }

    if (command !== undefined) {
      return { ok: false, message: `Unexpected argument ${arg}.` };
    }

    if (arg === "digest" || arg === "positions" || arg === "pnl") {
      command = arg;
      continue;
    }

    return { ok: false, message: `Unknown command ${arg}.` };
  }

  return { ok: true, command: command ?? "digest", ...(asOf === undefined ? {} : { asOf }) };
}

export function helpText(): string {
  return [
    "Usage: npm start -- [command] [--as-of YYYY-MM-DD]",
    "",
    "Commands:",
    "  digest       Daily markdown digest (default)",
    "  positions    Open positions, allocation, and P&L",
    "  pnl          Realized and unrealized P&L by symbol",
    "  help         Show this help",
    "",
    "Options:",
    `  --as-of      Value the sample book on this date (default ${DEMO_AS_OF})`,
    "",
    "Examples:",
    "  npm start",
    "  npm start -- positions",
    "  npm start -- pnl --as-of 2026-08-01",
    "",
  ].join("\n");
}

export async function run(
  argv: readonly string[],
): Promise<{ exitCode: number; stdout: string; stderr: string }> {
  const parsed = parseCliArgs(argv);
  if (!parsed.ok) {
    return { exitCode: 1, stdout: "", stderr: `${parsed.message}\n\n${helpText()}` };
  }
  if (parsed.command === "help") {
    return { exitCode: 0, stdout: helpText(), stderr: "" };
  }

  const asOf = parsed.asOf ?? DEMO_AS_OF;
  try {
    if (parsed.command === "digest") {
      const digest = await loadDemoDigest({ asOf });
      return { exitCode: 0, stdout: digest.markdown, stderr: "" };
    }
    const snapshot = await loadDemoSnapshot(asOf);
    const stdout = parsed.command === "positions" ? renderPositions(snapshot) : renderPnl(snapshot);
    return { exitCode: 0, stdout, stderr: "" };
  } catch (error) {
    if (error instanceof PortfolioError) {
      return { exitCode: 1, stdout: "", stderr: `${error.message}\n` };
    }
    throw error;
  }
}

const invokedDirectly = process.argv[1]?.endsWith("/src/cli.ts") || process.argv[1]?.endsWith("/src/cli.js");

if (invokedDirectly) {
  run(process.argv.slice(2))
    .then((result) => {
      if (result.stdout !== "") {
        process.stdout.write(result.stdout.endsWith("\n") ? result.stdout : `${result.stdout}\n`);
      }
      if (result.stderr !== "") {
        process.stderr.write(result.stderr.endsWith("\n") ? result.stderr : `${result.stderr}\n`);
      }
      process.exitCode = result.exitCode;
    })
    .catch((error: unknown) => {
      const message = error instanceof Error ? error.message : String(error);
      process.stderr.write(`${message}\n`);
      process.exitCode = 1;
    });
}
