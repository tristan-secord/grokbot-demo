import { readdirSync, readFileSync, statSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

const root = fileURLToPath(new URL("..", import.meta.url));
const servicesDir = path.join(root, "services");

function walk(dir: string): string[] {
  const files: string[] = [];
  for (const entry of readdirSync(dir)) {
    if (entry === "node_modules" || entry === "dist") continue;
    const full = path.join(dir, entry);
    if (statSync(full).isDirectory()) {
      files.push(...walk(full));
    } else if (full.endsWith(".ts")) {
      files.push(full);
    }
  }
  return files;
}

function serviceName(file: string): string | null {
  const relative = path.relative(servicesDir, file);
  if (relative.startsWith("..") || path.isAbsolute(relative)) return null;
  const [name] = relative.split(path.sep);
  return name && name.length > 0 ? name : null;
}

function resolveImport(fromFile: string, specifier: string): string | null {
  if (!specifier.startsWith(".")) return null;
  const target = path.resolve(path.dirname(fromFile), specifier);
  const candidates = [target, target.replace(/\.js$/, ".ts"), `${target}.ts`];
  for (const candidate of candidates) {
    if (candidate.endsWith(".ts") && exists(candidate)) return candidate;
  }
  return target;
}

function exists(file: string): boolean {
  try {
    return statSync(file).isFile();
  } catch {
    return false;
  }
}

function specifiers(source: string): string[] {
  const found: string[] = [];
  const patterns = [
    /\bfrom\s+["']([^"']+)["']/g,
    /^\s*import\s+["']([^"']+)["']/gm,
    /\bimport\s*\(\s*["']([^"']+)["']\s*\)/g,
  ];
  for (const pattern of patterns) {
    for (const match of source.matchAll(pattern)) {
      if (match[1] !== undefined) found.push(match[1]);
    }
  }
  return found;
}

/** Cross-service imports must land on `services/<name>/index.ts`. */
export function boundaryViolations(files: readonly string[]): string[] {
  const violations: string[] = [];
  for (const file of files) {
    const source = readFileSync(file, "utf8");
    const importer = serviceName(file);
    for (const specifier of specifiers(source)) {
      const resolved = resolveImport(file, specifier);
      if (resolved === null) continue;
      const target = serviceName(resolved);
      if (target === null || target === importer) continue;
      const publicApi = path.join(servicesDir, target, "index.ts");
      if (path.resolve(resolved) !== path.resolve(publicApi)) {
        const from = path.relative(root, file);
        violations.push(`${from} imports ${specifier} (${target} internals)`);
      }
    }
  }
  return violations;
}

describe("service boundaries", () => {
  it("imports other services only through index.ts", () => {
    const files = [...walk(servicesDir), ...walk(path.join(root, "apps")), ...walk(path.join(root, "test"))];
    expect(boundaryViolations(files)).toEqual([]);
  });
});
