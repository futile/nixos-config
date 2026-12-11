import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { test } from "node:test";
import { MAX_OUTPUT_CHARS, runBd } from "./index.ts";

type Call = { command: string; args: string[]; cwd?: string };

function fakeExec(result: { stdout?: string; stderr?: string; code?: number }, calls: Call[] = []) {
  return (async (command: string, args: string[], options: { cwd?: string }) => {
    calls.push({ command, args, cwd: options.cwd });
    return { stdout: result.stdout ?? "", stderr: result.stderr ?? "", code: result.code ?? 0, killed: false };
  }) as any;
}

test("args reach bd verbatim as argv", async () => {
  const calls: Call[] = [];
  const note = "Ran `just check` with $HOME and \"quotes\"\nsecond line";
  const output = await runBd(fakeExec({ stdout: "ok" }, calls), ["update", "pdo-x", "--append-notes", note], "/repo");
  assert.equal(output, "ok");
  assert.deepEqual(calls, [{ command: "bd", args: ["update", "pdo-x", "--append-notes", note], cwd: "/repo" }]);
});

test("a failing bd call is an error carrying its output", async () => {
  await assert.rejects(runBd(fakeExec({ stderr: "no issue pdo-y", code: 1 }), ["show", "pdo-y"], "/repo"), /exited with 1:\nno issue pdo-y/);
});

test("empty or non-string args are refused before running", async () => {
  const calls: Call[] = [];
  await assert.rejects(runBd(fakeExec({}, calls), [], "/repo"), /non-empty/);
  await assert.rejects(runBd(fakeExec({}, calls), [1 as any], "/repo"), /non-empty/);
  assert.equal(calls.length, 0);
});

test("huge output is truncated", async () => {
  const output = await runBd(fakeExec({ stdout: "x".repeat(MAX_OUTPUT_CHARS + 10) }), ["list"], "/repo");
  assert.ok(output.endsWith("[output truncated]"));
  assert.ok(output.length < MAX_OUTPUT_CHARS + 30);
});

test("a real process sees shell metacharacters unexpanded", async () => {
  // Same no-shell contract as pi.exec: execFile without `shell`.
  const exec = (async (_command: string, args: string[]) =>
    new Promise((resolve) =>
      execFile("printf", ["%s", ...args.slice(1)], (error, stdout, stderr) =>
        resolve({ stdout, stderr, code: error ? 1 : 0, killed: false }),
      ),
    )) as any;
  assert.equal(await runBd(exec, ["x", "`echo hi` $HOME"], "/"), "`echo hi` $HOME");
});
