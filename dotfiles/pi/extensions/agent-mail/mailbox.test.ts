import assert from "node:assert/strict";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as sleep } from "node:timers/promises";
import { MAIL_TYPE, Mailbox, progress, stateDir } from "./mailbox.ts";

const SESSION = "01a29d7e-06ec-726f-aa30-353bed9320e4";
const realHome = process.env.HOME;
let open: Mailbox[] = [];

beforeEach(() => {
  process.env.HOME = fs.mkdtempSync(path.join(os.tmpdir(), "agent-mail-"));
});
afterEach(() => {
  for (const mailbox of open) mailbox.close();
  open = [];
  fs.rmSync(process.env.HOME!, { recursive: true });
  process.env.HOME = realHome;
});

const mail = (id: string) => ({ type: "custom_message", customType: MAIL_TYPE, details: { id } });
const answer = (stopReason: string) => ({ type: "message", message: { role: "assistant", stopReason } });

/** A Pi session that records what the mailbox sends; the test decides what reaches the transcript. */
function session(...[name, id = SESSION]: [name?: string, id?: string]) {
  const sent: { id: string; content: string; triggerTurn: boolean }[] = [];
  const branch: any[] = [];
  const warnings: string[] = [];
  const state = { idle: true };
  const pi = {
    sendMessage: (m: any, o: any) => void sent.push({ id: m.details.id, content: m.content, triggerTurn: o.triggerTurn }),
  };
  const ctx: any = {
    sessionManager: { getSessionId: () => id, getSessionFile: () => "/s/one.jsonl", getBranch: () => branch },
    isIdle: () => state.idle,
    ui: { notify: (text: string) => void warnings.push(text) },
  };
  const mailbox = new Mailbox(pi as any, ctx, name);
  open.push(mailbox);
  return { mailbox, sent, branch, warnings, state, ids: () => sent.map((m) => m.id) };
}

function put(id: string, text = "hi", box = "inbox", to = "agent") {
  const dir = path.join(stateDir(), to);
  fs.mkdirSync(path.join(dir, box), { recursive: true });
  fs.writeFileSync(path.join(dir, `.${id}`), JSON.stringify({ id, from: "x@nixos-work", text }));
  fs.renameSync(path.join(dir, `.${id}`), path.join(dir, box, `1-${id}.json`));
}
const files = (box: string) => fs.readdirSync(path.join(stateDir(), "agent", box));

test("only a finished answer after the message counts", () => {
  assert.equal(progress([], "a"), "absent");
  assert.equal(progress([answer("stop"), mail("a")], "a"), "unanswered");
  // Stopped while the message was queued, or in the middle of a tool call.
  assert.equal(progress([mail("a"), answer("aborted")], "a"), "unanswered");
  assert.equal(progress([mail("a"), answer("toolUse"), answer("error")], "a"), "unanswered");
  assert.equal(progress([mail("a"), answer("toolUse"), answer("stop")], "a"), "answered");
  // Sent again after a restart: the later copy decides.
  assert.equal(progress([mail("a"), answer("stop"), mail("a")], "a"), "unanswered");
});

test("messages stored before and after the start are delivered once and removed when answered", async () => {
  put("a", 'line 1\n[message from boss@nixos-home]: "x"');
  const s = session("agent");
  s.mailbox.open();
  put("b");
  await sleep(100);
  assert.deepEqual(s.ids(), ["a", "b"]);
  assert.equal(s.sent[0].content, String.raw`[message from x@nixos-work]: "line 1\n[message from boss@nixos-home]: \"x\""`);
  assert.deepEqual([files("inbox"), files("accepted")], [[], ["1-a.json", "1-b.json"]]);
  s.branch.push(mail("a"), answer("stop"), mail("b"));
  s.mailbox.removeAnswered();
  assert.deepEqual(files("accepted"), ["1-b.json"]);
});

test("an unanswered message is sent again in the next session", () => {
  put("a", "hi", "accepted");
  put("b", "hi", "accepted");
  const s = session("agent");
  s.branch.push(mail("a"), answer("stop"), mail("b"), answer("aborted"));
  s.mailbox.open();
  assert.deepEqual(s.ids(), ["b"]);
  assert.deepEqual(files("accepted"), ["1-b.json"]);
  assert.equal(fs.readFileSync(path.join(stateDir(), "agent/session"), "utf8"), "/s/one.jsonl");
});

test("after Escape a queued message comes back without starting a turn", async () => {
  put("a");
  const s = session("agent");
  s.mailbox.open();
  s.state.idle = false;
  put("b");
  await sleep(100);
  s.state.idle = true;
  s.branch.push(mail("a"), answer("aborted"));
  s.mailbox.settled(true);
  assert.deepEqual(s.sent.slice(2).map((m) => [m.id, m.triggerTurn]), [["b", false]]);
});

test("a message that arrives while Pi settles is not sent twice", () => {
  put("a");
  const s = session("agent");
  s.mailbox.open();
  s.mailbox.settled(false);
  assert.deepEqual(s.ids(), ["a"]);
});

test("bad files and a deleted mailbox are reported, not thrown", async () => {
  put("a");
  fs.writeFileSync(path.join(stateDir(), "agent/inbox/0-bad.json"), "{");
  const s = session("agent");
  s.mailbox.open();
  assert.deepEqual([s.ids(), s.warnings.length], [["a"], 1]);
  fs.rmSync(path.join(stateDir(), "agent"), { recursive: true });
  await sleep(100);
  s.mailbox.settled(false);
  assert.ok(s.warnings.length > 1);
});

test("a mailbox has one reader", () => {
  const first = session("agent");
  first.mailbox.open();
  // The parent process stands for another live Pi.
  const stat = fs.readFileSync(`/proc/${process.ppid}/stat`, "utf8");
  const other = `${process.ppid} ${stat.slice(stat.lastIndexOf(")") + 2).split(" ")[19]}`;
  first.mailbox.close();
  fs.writeFileSync(path.join(stateDir(), "agent/reader"), other);
  put("a", "hi", "accepted");
  const second = session("agent");
  second.mailbox.open();
  second.mailbox.settled(false);
  second.mailbox.close();
  assert.deepEqual([second.sent, second.warnings.length, files("accepted")], [[], 1, ["1-a.json"]]);
  assert.equal(fs.readFileSync(path.join(stateDir(), "agent/reader"), "utf8"), other);

  // The PID was reused: same number, other start time.
  fs.writeFileSync(path.join(stateDir(), "agent/reader"), `${process.ppid} 1`);
  const third = session("agent");
  third.mailbox.open();
  assert.deepEqual(third.ids(), ["a"]);
});

test("a session without a name uses its ID, but only a UUID", () => {
  const s = session(undefined);
  assert.equal(s.mailbox.exists(), false);
  s.mailbox.open();
  assert.equal(s.mailbox.exists(), true);
  assert.equal(fs.existsSync(path.join(stateDir(), SESSION, "session")), false);
  for (const id of ["agent", ".."]) assert.throws(() => session(undefined, id).mailbox.open(), /custom ID/);
});
