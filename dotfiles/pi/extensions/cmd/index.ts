import { spawn } from "node:child_process";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

/** Per-stream capture limit; scripts get up to this much, the model sees MODEL_OUTPUT_CHARS. */
export const MAX_CAPTURE_CHARS = 1024 * 1024;
export const MODEL_OUTPUT_CHARS = 50_000;

export type CmdParams = { command: string; args?: string[]; cwd?: string; stdin?: string; timeout: number };
export type CmdResult = {
  exit_code: number | null;
  signal: string | null;
  timed_out: boolean;
  stdout: string;
  stderr: string;
  truncated: boolean;
  json?: unknown;
};

function validate(p: CmdParams): void {
  if (typeof p.command !== "string" || p.command === "") throw new Error("command must be a non-empty string");
  const args = p.args ?? [];
  if (!Array.isArray(args) || args.some((a) => typeof a !== "string")) throw new Error("args must be an array of strings");
  if (typeof p.timeout !== "number" || !(p.timeout > 0)) throw new Error("timeout must be a positive number of seconds");
}

/** Runs `command` with `args` as argv, never through a shell; stdin is closed unless given. */
export async function runCmd(p: CmdParams, defaultCwd: string, signal?: AbortSignal): Promise<CmdResult> {
  validate(p);
  return new Promise((resolve, reject) => {
    const child = spawn(p.command, p.args ?? [], {
      cwd: p.cwd ?? defaultCwd,
      stdio: [p.stdin === undefined ? "ignore" : "pipe", "pipe", "pipe"],
      signal,
    });
    const out = { stdout: "", stderr: "", truncated: false };
    for (const name of ["stdout", "stderr"] as const) {
      child[name]!.setEncoding("utf8").on("data", (chunk: string) => {
        const room = MAX_CAPTURE_CHARS - out[name].length;
        if (chunk.length > room) out.truncated = true;
        if (room > 0) out[name] += chunk.slice(0, room);
      });
    }
    // A program that exits without reading stdin closes the pipe; that is not an error.
    child.stdin?.on("error", () => {});
    child.stdin?.end(p.stdin);
    let timed_out = false;
    let hardKill: NodeJS.Timeout | undefined;
    const timer = setTimeout(() => {
      timed_out = true;
      child.kill("SIGTERM");
      hardKill = setTimeout(() => child.kill("SIGKILL"), 5000); // for programs ignoring SIGTERM
    }, p.timeout * 1000);
    child.on("error", (error: NodeJS.ErrnoException) => {
      if (error.name === "AbortError") return; // close follows with the signal
      clearTimeout(timer);
      reject(error.code === "ENOENT" ? new Error(`command not found: ${p.command}`) : error);
    });
    child.on("close", (code, sig) => {
      clearTimeout(timer);
      clearTimeout(hardKill);
      const result: CmdResult = { exit_code: code, signal: sig, timed_out, ...out };
      const trimmed = out.stdout.trim();
      if (!out.truncated && /^[[{]/.test(trimmed)) {
        try {
          result.json = JSON.parse(trimmed);
        } catch {}
      }
      resolve(result);
    });
  });
}

/** The model's view: output streams plus a status line when the run was not a clean exit 0. */
export function formatForModel(r: CmdResult, timeout: number): string {
  let text = [r.stdout, r.stderr].filter((s) => s.trim() !== "").join("\n");
  if (text.length > MODEL_OUTPUT_CHARS) text = `${text.slice(0, MODEL_OUTPUT_CHARS)}\n[output truncated; codemode scripts get up to 1 MiB per stream]`;
  else if (r.truncated) text += "\n[output truncated at 1 MiB per stream]";
  const status = r.timed_out
    ? `[timed out after ${timeout}s]`
    : r.exit_code !== 0
      ? `[exit ${r.exit_code ?? `signal ${r.signal}`}]`
      : "";
  return [text, status].filter((s) => s !== "").join("\n") || "(no output)";
}

const outputSchema = {
  type: "object",
  properties: {
    exit_code: { type: ["integer", "null"], description: "null when killed by a signal" },
    signal: { type: ["string", "null"] },
    timed_out: { type: "boolean" },
    stdout: { type: "string" },
    stderr: { type: "string" },
    truncated: { type: "boolean", description: "a stream exceeded 1 MiB and was cut" },
    json: { description: "stdout parsed as JSON, when it is a JSON object or array" },
  },
  required: ["exit_code", "signal", "timed_out", "stdout", "stderr", "truncated"],
};

export default function cmd(pi: ExtensionAPI): void {
  pi.registerTool({
    name: "cmd",
    label: "cmd",
    executionMode: "sequential", // later calls in the same message see its result (see sequential-tools)
    description:
      "Run one program with an argv array, without a shell. Each array element is one argument passed " +
      "verbatim, so text may contain backticks, $, quotes and newlines. No pipes, redirects, globs, " +
      "&& or ~ expansion. Optional stdin text replaces heredocs. A nonzero exit is an error result. " +
      'Example: {"command": "git", "args": ["commit", "-m", "fix: `foo` uses $BAR"], "timeout": 60}.',
    promptSnippet: "Run a program with argv arguments, no shell (git, gh, bd, ...)",
    promptGuidelines: [
      "Use cmd instead of bash for commands whose arguments carry free text (commit messages, issue bodies, notes), so backticks, $ and quotes reach the program verbatim; pass long text through stdin (e.g. --body-file -) instead of heredocs.",
      "When free text needs shell features (pipes, &&), keep the script fixed and pass the text as positional arguments: {\"command\": \"sh\", \"args\": [\"-c\", \"git log --grep=\\\"$1\\\" | head -20\", \"_\", \"<free text>\"]}.",
    ],
    parameters: {
      type: "object",
      properties: {
        command: { type: "string", description: "Program name (looked up in PATH) or path" },
        args: { type: "array", items: { type: "string" }, description: "Arguments, one element per argument" },
        cwd: { type: "string", description: "Working directory (defaults to the session cwd)" },
        stdin: { type: "string", description: "Text written to the program's stdin; stdin is closed when omitted" },
        timeout: { type: "number", description: "Seconds until the program is killed (SIGTERM, then SIGKILL after 5s)" },
      },
      required: ["command", "timeout"],
      additionalProperties: false,
    } as any,
    outputSchema,
    async execute(_toolCallId, params: CmdParams, signal, _onUpdate, ctx) {
      const result = await runCmd(params, ctx.cwd, signal);
      return {
        content: [{ type: "text", text: formatForModel(result, params.timeout) }],
        structuredContent: result,
        isError: result.exit_code !== 0,
        details: { command: params.command, args: params.args ?? [] },
      };
    },
  } as any);
}
