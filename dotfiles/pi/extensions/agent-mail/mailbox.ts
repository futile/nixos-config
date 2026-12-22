/**
 * The mailbox of one Pi session: files written by bin/pi-mail become messages in the session.
 * inbox/ holds messages Pi has not seen, accepted/ those it has not answered yet.
 * Design: docs/pi-agent-mail-design.md
 */
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

export const MAIL_TYPE = "agent-mail";
const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;

export type Mail = { id: string; from: string; text: string };
type Session = Pick<ExtensionContext, "sessionManager" | "ui" | "isIdle">;

export const stateDir = () => path.join(os.homedir(), ".local/state/pi-mail");

/** PID and start time, so that a reused PID is not taken for this process (pi-mail does the same). */
function processId(pid: number | string): string | undefined {
  try {
    const stat = fs.readFileSync(`/proc/${pid}/stat`, "utf8");
    return `${pid} ${stat.slice(stat.lastIndexOf(")") + 2).split(" ")[19]}`;
  } catch {
    return undefined;
  }
}

function read(file: string): string {
  try {
    return fs.readFileSync(file, "utf8");
  } catch {
    return "";
  }
}

const isMail = (entry: any, id: string) =>
  entry.type === "custom_message" && entry.customType === MAIL_TYPE && entry.details?.id === id;

/**
 * Being in the transcript is not enough: when a run is aborted by a stop or /new, Pi still writes
 * queued messages there without a model call. Only a finished answer after it counts.
 */
export function progress(branch: readonly any[], id: string): "absent" | "unanswered" | "answered" {
  const at = branch.findLastIndex((entry) => isMail(entry, id));
  if (at < 0) return "absent";
  const answered = branch
    .slice(at + 1)
    .some((e) => e.type === "message" && e.message.role === "assistant" && ["stop", "length"].includes(e.message.stopReason));
  return answered ? "answered" : "unanswered";
}

export class Mailbox {
  private watcher: fs.FSWatcher | undefined;
  private readonly pi: Pick<ExtensionAPI, "sendMessage">;
  private readonly ctx: Session;
  private readonly name: string | undefined;
  private readonly dir: string;
  /** Files that started a run of their own instead of joining Pi's queue, which Escape clears. */
  private readonly started = new Set<string>();

  /** `name` is set for a named agent; other sessions use their session ID. */
  constructor(pi: Pick<ExtensionAPI, "sendMessage">, ctx: Session, name: string | undefined) {
    this.pi = pi;
    this.ctx = ctx;
    this.name = name;
    this.dir = path.join(stateDir(), this.address);
  }

  /** The part of this session's address before the @. */
  get address(): string {
    return this.name ?? this.ctx.sessionManager.getSessionId();
  }

  exists(): boolean {
    return fs.existsSync(path.join(this.dir, "inbox"));
  }

  /** Create the mailbox if needed and start reading it. */
  open(): void {
    if (this.watcher) return;
    // `pi --session-id` accepts any text, also the name of an agent or "..".
    if (!this.name && !UUID.test(this.address)) throw new Error("a session with a custom ID cannot receive agent mail");
    for (const box of ["inbox", "accepted"]) fs.mkdirSync(path.join(this.dir, box), { recursive: true, mode: 0o700 });
    const reader = read(path.join(this.dir, "reader"));
    const pid = reader.split(" ")[0];
    if (pid !== String(process.pid) && reader !== "" && processId(pid) === reader) {
      this.ctx.ui.notify(`agent-mail: process ${pid} already reads the mail of ${this.address}`, "warning");
      return;
    }
    fs.writeFileSync(path.join(this.dir, "reader"), processId(process.pid) ?? "");
    // Tells pi-mail which conversation to continue at the next start.
    if (this.name) fs.writeFileSync(path.join(this.dir, "session"), this.ctx.sessionManager.getSessionFile() ?? "");
    // Watch before reading: a message that arrives in between is then seen by one of the two.
    this.watcher = fs.watch(path.join(this.dir, "inbox"), () => this.accept());
    this.removeAnswered();
    this.each("accepted", (file) => this.deliver(file, true));
    this.accept();
  }

  close(): void {
    if (!this.watcher) return;
    this.watcher.close();
    this.watcher = undefined;
    fs.rmSync(path.join(this.dir, "reader"), { force: true });
  }

  removeAnswered(): void {
    this.each("accepted", (file) => {
      if (this.progress(file) === "answered") fs.rmSync(path.join(this.dir, "accepted", file));
    });
  }

  /** Escape clears Pi's queue; give those messages back, but without undoing the Escape. */
  settled(aborted: boolean): void {
    this.removeAnswered();
    this.each("accepted", (file) => {
      // Pi delays a run that is requested while it settles, so a started message can still be absent.
      if (this.progress(file) === "absent" && !this.started.has(file)) this.deliver(file, !aborted);
    });
  }

  private each(box: "inbox" | "accepted", action: (file: string) => void): void {
    // Without a watcher this process is not the reader, and the files belong to another one.
    if (!this.watcher) return;
    // An exception in the watcher would end Pi, and one bad file must not hide the others.
    const attempt = (step: () => void) => {
      try {
        step();
      } catch (error) {
        this.ctx.ui.notify(`agent-mail: ${error}`, "error");
      }
    };
    attempt(() => {
      const files = fs.readdirSync(path.join(this.dir, box)).filter((file) => file.endsWith(".json"));
      for (const file of files.sort()) attempt(() => action(file));
    });
  }

  private mail(file: string): Mail {
    return JSON.parse(fs.readFileSync(path.join(this.dir, "accepted", file), "utf8"));
  }

  private progress(file: string) {
    return progress(this.ctx.sessionManager.getBranch(), this.mail(file).id);
  }

  private accept(): void {
    this.each("inbox", (file) => {
      fs.renameSync(path.join(this.dir, "inbox", file), path.join(this.dir, "accepted", file));
      this.deliver(file, true);
    });
  }

  private deliver(file: string, triggerTurn: boolean): void {
    const mail = this.mail(file);
    if (this.ctx.isIdle()) this.started.add(file);
    this.pi.sendMessage(
      {
        customType: MAIL_TYPE,
        // As a JSON string the text stays on one line and cannot fake a second header.
        content: `[message from ${mail.from}]: ${JSON.stringify(mail.text)}`,
        display: true,
        details: mail,
      },
      { triggerTurn, deliverAs: "steer" },
    );
  }
}
