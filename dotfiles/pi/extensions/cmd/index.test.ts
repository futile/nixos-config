import assert from "node:assert/strict";
import { test } from "node:test";
import { formatForModel, MAX_CAPTURE_CHARS, runCmd } from "./index.ts";

test("args reach the program verbatim, without a shell", async () => {
  const text = "`echo hi` $HOME \"q\" 'q'\nline2 *";
  const r = await runCmd({ command: "printf", args: ["%s", text], timeout: 5 }, "/");
  assert.equal(r.stdout, text);
  assert.equal(r.exit_code, 0);
});

test("stdin is passed through; without it stdin is closed", async () => {
  assert.equal((await runCmd({ command: "cat", stdin: "a $b\n", timeout: 5 }, "/")).stdout, "a $b\n");
  assert.equal((await runCmd({ command: "cat", timeout: 5 }, "/")).stdout, "");
});

test("nonzero exit keeps both streams and the code", async () => {
  const r = await runCmd({ command: "sh", args: ["-s"], stdin: "echo out; echo err >&2; exit 3", timeout: 5 }, "/");
  assert.deepEqual([r.exit_code, r.stdout, r.stderr], [3, "out\n", "err\n"]);
  assert.equal(formatForModel(r, 5), "out\n\nerr\n\n[exit 3]");
});

test("JSON stdout is parsed", async () => {
  const r = await runCmd({ command: "printf", args: ['[{"id":"x"}]'], timeout: 5 }, "/");
  assert.deepEqual(r.json, [{ id: "x" }]);
  assert.equal((await runCmd({ command: "printf", args: ["{nope"], timeout: 5 }, "/")).json, undefined);
});

test("timeout kills the program", async () => {
  const r = await runCmd({ command: "sleep", args: ["10"], timeout: 0.2 }, "/");
  assert.equal(r.timed_out, true);
  assert.equal(r.signal, "SIGTERM");
  assert.match(formatForModel(r, 0.2), /timed out after 0.2s/);
});

test("huge output is capped per stream", async () => {
  const r = await runCmd({ command: "head", args: ["-c", String(MAX_CAPTURE_CHARS + 100), "/dev/zero"], timeout: 5 }, "/");
  assert.equal(r.truncated, true);
  assert.equal(r.stdout.length, MAX_CAPTURE_CHARS);
});

test("bad input and missing programs are refused", async () => {
  await assert.rejects(runCmd({ command: "true", timeout: 0 }, "/"), /timeout/);
  await assert.rejects(runCmd({ command: "true" } as any, "/"), /timeout/);
  await assert.rejects(runCmd({ command: "true", args: [1 as any], timeout: 5 }, "/"), /array of strings/);
  await assert.rejects(runCmd({ command: "no-such-program-xyz", timeout: 5 }, "/"), /command not found/);
});

test("sh -c with positional args keeps free text out of the script", async () => {
  const text = "`x` $(echo no) \"q\" 'q'";
  const r = await runCmd({ command: "sh", args: ["-c", 'printf %s "$1" | tr a-z A-Z', "_", text], timeout: 5 }, "/");
  assert.equal(r.stdout, text.toUpperCase());
});
