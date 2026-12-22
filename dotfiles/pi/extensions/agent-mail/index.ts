/** Pi entry point: the flag, the tool, and one mailbox per session. See mailbox.ts. */
import { spawn } from "node:child_process";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { Box, Text } from "@earendil-works/pi-tui";
import { MAIL_TYPE, Mailbox, type Mail } from "./mailbox.ts";

/** Other agents write this text; escape sequences must not reach the terminal. */
const terminalSafe = (text: string) => text.replace(/[\x00-\x08\x0b-\x1f\x7f-\x9f]/g, "\uFFFD");

function piMail(address: string, message: { from: string; text: string }, signal?: AbortSignal): Promise<string> {
  return new Promise((resolve, reject) => {
    const child = spawn("pi-mail", ["send", address], { signal });
    let output = "";
    for (const stream of [child.stdout, child.stderr]) stream.setEncoding("utf8").on("data", (chunk) => (output += chunk));
    child.stdin.on("error", () => {});
    child.stdin.end(JSON.stringify(message));
    child.on("error", reject);
    child.on("close", (code) => (code === 0 ? resolve(output.trim()) : reject(new Error(output.trim() || `pi-mail: exit ${code}`))));
  });
}

export default function agentMail(pi: ExtensionAPI) {
  let mailbox: Mailbox | undefined;

  pi.registerFlag("agent-name", { type: "string", description: "Mailbox name; set by pi-mail when it starts an agent" });

  pi.on("session_start", (_event, ctx) => {
    const name = pi.getFlag("agent-name") as string | undefined;
    mailbox = new Mailbox(pi, ctx, name || undefined);
    // Other sessions get a mailbox when they first send, because nobody knows their address before.
    if (name || mailbox.exists()) mailbox.open();
  });
  pi.on("turn_end", () => mailbox?.removeAnswered());
  pi.on("agent_settled", (event) => mailbox?.settled(event.aborted === true));
  pi.on("session_shutdown", () => mailbox?.close());

  pi.registerMessageRenderer(MAIL_TYPE, (message, options, theme) => {
    const mail = message.details as Mail;
    const box = new Box(options.outputPad, 1, (text) => theme.bg("customMessageBg", text));
    box.addChild(new Text(theme.fg("customMessageLabel", theme.bold(`message from ${terminalSafe(mail.from)}`)), 0, 0));
    box.addChild(new Text(terminalSafe(mail.text), 0, 0));
    return box;
  });

  pi.registerTool({
    name: "send_agent_message",
    label: "Send Agent Message",
    description:
      "Send a text message to a named Pi agent on nixos-work or nixos-home, for example nixos-config@nixos-home, " +
      "or to the address in a received '[message from <address>]' header. " +
      "A named agent that is not running is started. An unknown name returns the names that exist on that machine. " +
      "The receiver sees only this text, so include the context it needs. " +
      "Result: 'accepted' means the agent has the message, not that it answered; " +
      "'stored' means it is saved but not read yet, do not send it again; " +
      "'not delivered' means it was not saved; 'unknown' means it may have arrived. " +
      "A reply arrives later as a message: end your turn instead of waiting.",
    promptSnippet: "Message a named Pi agent on nixos-work or nixos-home, starting it if needed",
    parameters: {
      type: "object",
      properties: {
        to: { type: "string", description: "Address, NAME@HOST" },
        text: { type: "string", description: "Message text" },
      },
      required: ["to", "text"],
      additionalProperties: false,
    } as any,
    async execute(_toolCallId: string, params: any, signal: AbortSignal | undefined) {
      if (!mailbox) throw new Error("this session is not running");
      // Before sending, so that a fast reply finds the mailbox.
      mailbox.open();
      const text = await piMail(params.to, { from: mailbox.address, text: params.text }, signal);
      return { content: [{ type: "text", text }], details: {} };
    },
  } as any);
}
