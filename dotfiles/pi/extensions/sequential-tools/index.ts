import {
  createBashToolDefinition,
  createEditToolDefinition,
  createWriteToolDefinition,
  type ExtensionAPI,
} from "@earendil-works/pi-coding-agent";

/**
 * Workaround for pi#11950: Pi starts all tool calls of one message at once, so a `read` could run
 * before the `bash` that writes its file. One sequential tool makes Pi run the whole message in
 * order; messages with only reads stay parallel. Our own `cmd` and `bd` tools set the same flag.
 */
export default function sequentialTools(pi: ExtensionAPI): void {
  const cwd = process.cwd(); // only a fallback, the tools use the session's cwd
  // shortcut: ignores the shellPath and shellCommandPrefix settings, pass them on if we ever set them
  pi.registerTool({ ...createBashToolDefinition(cwd), executionMode: "sequential" });
  pi.registerTool({ ...createEditToolDefinition(cwd), executionMode: "sequential" });
  pi.registerTool({ ...createWriteToolDefinition(cwd), executionMode: "sequential" });
}
