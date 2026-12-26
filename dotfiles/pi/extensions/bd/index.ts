import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

/** Output beyond this is cut so a huge `bd list` cannot flood the context. */
export const MAX_OUTPUT_CHARS = 50_000;

type Exec = ExtensionAPI["exec"];

/**
 * Runs `bd` with `args` as argv, never through a shell: backticks, `$` and quotes in note or
 * description text reach bd verbatim (they once ran `just` recipes from a double-quoted note).
 */
export async function runBd(exec: Exec, args: string[], cwd: string, signal?: AbortSignal) {
  if (!Array.isArray(args) || args.length === 0 || args.some((arg) => typeof arg !== "string")) {
    throw new Error("args must be a non-empty array of strings");
  }
  const result = await exec("bd", args, { cwd, signal, timeout: 120_000 });
  let output = [result.stdout, result.stderr].filter((part) => part.trim() !== "").join("\n");
  if (output.length > MAX_OUTPUT_CHARS) output = `${output.slice(0, MAX_OUTPUT_CHARS)}\n[output truncated]`;
  if (result.code !== 0) throw new Error(`bd exited with ${result.code}${output ? `:\n${output}` : ""}`);
  return output || "(no output)";
}

export default function bd(pi: ExtensionAPI): void {
  pi.registerTool({
    name: "bd",
    label: "bd",
    executionMode: "sequential", // later calls in the same message see its result (see sequential-tools)
    description:
      "Run the beads issue tracker CLI `bd` with an argv array, without a shell. Each array element is " +
      "one argument passed verbatim, so note, description and title text may contain backticks, $, " +
      'quotes and newlines. Example: ["update", "pdo-x", "--append-notes", "Ran `just check`: green."].',
    promptSnippet: "Run bd (beads) commands with argv arguments, no shell",
    promptGuidelines: [
      "Use the bd tool instead of bash for bd commands that carry free text (titles, descriptions, notes, design, acceptance), so backticks and $ are never shell-expanded.",
    ],
    parameters: {
      type: "object",
      properties: {
        args: {
          type: "array",
          items: { type: "string" },
          minItems: 1,
          description: "Arguments after `bd`, one element per argument, e.g. [\"show\", \"--long\", \"pdo-x\"]",
        },
        cwd: { type: "string", description: "Working directory (defaults to the session cwd)" },
      },
      required: ["args"],
      additionalProperties: false,
    } as any,
    async execute(_toolCallId, params: { args: string[]; cwd?: string }, signal, _onUpdate, ctx) {
      const text = await runBd(pi.exec.bind(pi), params.args, params.cwd ?? ctx.cwd, signal);
      return { content: [{ type: "text", text }], details: { args: params.args } };
    },
  });
}
