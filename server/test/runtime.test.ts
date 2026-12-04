import { expect, test } from "bun:test";
import { resolve } from "node:path";

test("Bun is at least the pinned version, since Bun 1.3.1 stalls Playwright launches", async () => {
  const pkg = (await Bun.file(resolve(import.meta.dir, "../../package.json")).json()) as { packageManager: string };
  const pinned = pkg.packageManager.replace(/^bun@/, "");
  expect(Bun.semver.satisfies(Bun.version, `>=${pinned}`)).toBe(true);
});
