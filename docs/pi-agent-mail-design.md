# Pi agent mail design

Status: implemented in `bin/pi-mail` and `dotfiles/pi/extensions/agent-mail`; design and
code were reviewed. Facts marked *(tested)* were checked on 2026-12-22 with Pi 1.10.0,
zellij 0.46.1 and herdr 0.9.5. The acceptance test at the end passed on the live machines.
Not tested yet: an agent that keeps running after logout (`linger`).

For an introduction, open [`pi-mail.html`](pi-mail.html) in a browser.

Tests: `python3 tests/test_pi_mail.py` and
`node --test 'dotfiles/pi/extensions/agent-mail/*.test.ts'`.

## Goal

Send a message to a persistent, named Pi agent such as `nixos-config@nixos-home`
from any Pi session on nixos-work or nixos-home. If the agent is not running, the
message starts it. The user can open the agent in a terminal at any time.

Requirements:

1. A name keeps working after Pi restarts, `/new`, and reboots.
2. A message is on disk before the sender is told that it was accepted.
3. Starting needs no open terminal or attached client.
4. The agent can reply, also to a session without a name.
5. The sender gets an honest result. "Stored" is not reported as "read".
6. Both machines can start agents on each other (user decision, 2026-12-22).

Not in scope: other people's machines, other coding agents, group chat, task
tracking, automatic shutdown of idle agents, sending while the target machine is
offline.

## Decision

Use files as mailboxes, SSH between the machines, systemd plus zellij to run Pi,
and a small Pi extension that reads the mailbox. There is no new daemon.

```
send_agent_message (Pi tool)
  -> pi-mail send nixos-config@nixos-home
       -> ssh nixos-home pi-mail serve nixos-work     (local target: no ssh)
            1. write the message to inbox/
            2. start pi-nixos-config.service if it is not active
            3. wait for the extension to accept the message, then report
  Pi extension in the agent: inbox/ -> pi.sendMessage() -> transcript
```

### Why this and not the always-on iroh listener

The earlier idea was a listener per machine that owns iroh addresses derived from
the names. It was needed because nixos-work had no sshd. Since `de8a29d` both
machines run sshd on the tailnet, and `bin/bd-remote` already has the pattern:
JSON on stdin to a forced command. With SSH:

- Authentication exists. No second allowlist is needed.
- A name is not a secret. This repository is public, and an iroh address is a
  capability, so addresses could not be stored here. Names can.
- No process has to run while nobody sends.

Cost: this works only between machines that have SSH access to each other.
`pi-peer-messages` stays installed for all other cases.

## Parts

### 1. Agent list: `dotfiles/pi/hosts/<host>/agents.json`

```json
{ "nixos-config": "~/nixos" }
```

Name to directory. Only the machine that runs the agent reads it, linked to
`~/.pi/agent/agents.json` by `home-modules/pi.nix`. Names match
`[a-z][a-z0-9-]{0,31}`. Listing a name here allows every machine that may call `serve` to
start it.

### 2. `bin/pi-mail` (Python, standard library only)

| Command | Use |
|---|---|
| `pi-mail send NAME@HOST` | Called by the extension. Text and sender come as JSON on stdin. Creates the message ID. |
| `pi-mail serve FROM_HOST` | Receiving side. Reads one JSON message on stdin and prints one JSON result. |
| `pi-mail open NAME` | For the user. Starts the agent if needed and waits for an old unit that is still stopping, then runs `zellij attach pi-NAME`, or `zellij action switch-session` inside zellij. From nixos-work: `ssh -t nixos-home pi-mail open NAME`. The other direction needs a wider SSH key. |

State is in `~/.local/state/pi-mail/<name or session id>/`, mode 0700:

- `inbox/`: stored, not yet seen by Pi
- `accepted/`: handed to Pi, not yet answered
- `session`: path of the agent's current session file
- `reader`: PID of the Pi process that reads this mailbox

and one `log.jsonl` for all mailboxes with time, sender, target and message ID.

`serve` prints `ready` before it reads. If `send` does not see that line within 10 s,
nothing can have been stored, and the result is `not delivered`. Then `serve` does this:

1. Read at most 64 KiB from stdin and parse it. Before any path is built, check the
   target and the sender's part before `@`: a name as above, or a UUID. The message ID
   must be a UUID too. A target must be a listed name or an existing session mailbox.
   An unknown name returns the known names.
2. If the ID is already in `log.jsonl`, do not store it again; continue with step 4.
3. Refuse if the target got 30 messages in the last hour. Every message is a paid turn,
   and two agents can answer each other forever. Otherwise write a temporary file,
   `fsync`, rename to `inbox/<ms>-<id>.json`, `fsync` the directory, and append to the log.
4. For a name, start the agent if its unit is down. systemd refuses a second start of
   the same unit, so senders at the same time are safe *(tested with five)*.
   For a session mailbox without a live `reader`, report `stored` at once.
5. Wait up to 25 s for the file to leave `inbox/`. If the unit stops while waiting,
   start it once more. This covers a message that arrives while Pi is quitting.

Results: `accepted` (Pi has it, which does not mean answered), `stored` plus the reason
(the session is not open, the unit failed, the unit is active but nothing reads the mailbox), `not
delivered` (nothing was written), `unknown`. If SSH fails after the text was sent, `send`
retries once with the same ID, which cannot duplicate the message. `unknown` means that
the retry failed too.

`FROM_HOST` is fixed by the forced command on nixos-work. On nixos-home it is an
argument from nixos-work, which already has a full shell there. The part of the
sender address before `@` is a claim by that host. `serve` builds the address itself
from that checked part and `FROM_HOST`.

### 3. Launch

```sh
systemd-run --user --unit=pi-NAME --collect -p Type=forking \
  -p WorkingDirectory=DIR \
  --setenv=PI_IMAGE_PROTOCOL=kitty --setenv=COLORTERM=truecolor \
  -p "ExecStartPre=-ZELLIJ delete-session pi-NAME" \
  ZELLIJ attach --create-background pi-NAME --close-on-exit -- \
  fish -lc 'exec direnv exec . pi $argv' -- --agent-name NAME [--session FILE]
```

- `ZELLIJ` is the absolute path. **`delete-session` is required.** After about a minute
  zellij saves a session, and later restores it instead of running the new command. The
  unit is then active, but the pane waits for Enter and Pi never starts. With this line
  the new command runs *(both tested)*. It does not delete a live session.
- `--setenv`: Pi guesses image and colour support from the environment of the terminal,
  which a background session does not have. Without `PI_IMAGE_PROTOCOL` Pi shows no
  inline images *(tested)*. Both values are wrong for a terminal without that support.
- The login shell sets `PATH` and the session variables. The user manager may lack them,
  and those of the sender can come from the dev shell of another project.
- `--session FILE` is used only if `session` names an existing file. Pi saves a
  session only after its first reply *(tested)*, so the file can be missing.
- One unit per agent. zellij lives in the cgroup of the unit that starts it, so
  `systemctl --user stop pi-NAME` ends exactly one agent *(tested)*.
- `direnv exec` works with and without an `.envrc`. With a blocked `.envrc` it fails
  and the unit becomes inactive *(tested)*, so `serve` reports `stored`.
- The name is a Pi flag, not an environment variable. A nested `pi` that the agent
  starts must not inherit the mailbox.
- It runs plain `pi`, not `pi-restartable`, which does not carry unknown flags over a
  restart. `/restart-in-dir` therefore does not work in a named agent.
- `systemctl --user list-units 'pi-*'` shows the running agents.

### 4. Extension `dotfiles/pi/extensions/agent-mail`

- Registers the flag `--agent-name` and the tool
  `send_agent_message({ to, text })`.
- The mailbox is the name, or else the session ID if it is a UUID (`pi --session-id`
  allows any text). An unnamed session gets a
  mailbox when it first sends, so that it can receive replies. It never gets
  started by a message; a reply waits until that session is resumed.
- On `session_start` it writes `session` (names only) and `reader`. If a live Pi process
  already reads this mailbox, it warns and does not read. Otherwise it watches `inbox/`
  first and scans second.
- Scan: move each file to `accepted/` and call `pi.sendMessage` with
  `triggerTurn: true` and `deliverAs: "steer"`. The content is
  `[message from <address>]: <JSON string>`, so text cannot fake a second header.
  Control characters are removed for display.
- A message is **answered** when a later assistant message on the current branch has stop
  reason `stop` or `length`. Being in the transcript is not enough: on `systemctl stop`,
  reboot or `/new`, Pi still writes queued messages there without a model call. On
  `turn_end`, delete answered files from `accepted/`.
- On `session_start`, send everything that is still in `accepted/` again. After a stop in
  the middle of a task, the agent continues the task when it is next started. It can see
  a message twice then.
- On `agent_settled`, send files again that are not in the transcript, because Escape
  clears Pi's queue. After an abort use `triggerTurn: false`: the agent stays stopped,
  and the model reads the message with the user's next prompt. Skip messages that were
  sent while Pi was idle: Pi delays a run that is requested while it settles, so such a
  message can be missing from the transcript without being lost.
- Errors in the file watcher are shown, not thrown. An exception there would end Pi.
- It is not added to `childExtensions`, so subagents cannot send agent mail.

*(Tested)* with real Pi: cold start, idle agent, busy agent, stop while a message is queued,
stop in the middle of a tool call, `/new` while busy, Escape with a queued message, restart
after more than a minute, and a deleted mailbox. No message was lost.

### 5. Nix changes

- `home-modules/pi.nix`: the extension link and the `agents.json` link. `pi-mail` is on `PATH`
  through `~/bin`.
- `hosts/nixos-home/home.nix`: install `zellij`.
- `modules/workstation.nix`: `users.users.felix.linger = true`. Otherwise a message that arrives without
  a login starts the agent inside the sender's SSH login, and logind ends it about 10 s
  after SSH disconnects.
- `hosts/nixos-work/default.nix`: the forced command for the key of nixos-home
  becomes a small dispatcher on `$SSH_ORIGINAL_COMMAND`:
  `pi-mail serve ...` runs `pi-mail serve nixos-home`; everything else runs
  `bd-remote serve` as today. No new key is needed. The user is open to wider access
  from nixos-home, but this design does not need it: a full shell would save only the
  dispatcher, and `bd-remote` would have to change.

## Security

- **nixos-home to nixos-work is a real extension of access.** Today that key can only
  run `bd-remote`. With this design it can put text into an agent that has a shell
  on nixos-work. The forced command cannot limit what the agent does with it.
  The user accepts this. So treat nixos-home as able to act as the user on nixos-work;
  the forced command only prevents accidents. The names in the `agents.json` of
  nixos-work limit which agents it can start.
- A named agent runs unattended with the user's full permissions. A prompt injection
  in one agent can now reach agents in other directories and on the other machine.
- The hourly limit in `serve` bounds cost, not damage.

## Known limits

- The target machine must be online. The sender gets `not delivered`.
- With `linger`, a running agent also survives logout. It keeps the environment of its
  start, for example an old `NIRI_SOCKET`.
- After a stop or reboot, unanswered messages wait until something starts the agent: the
  next message or `pi-mail open`.
- Each agent directory must be trusted in Pi and its `.envrc` allowed. Otherwise every
  message stays `stored`. Do this once with `pi-mail open`.
- Old session mailboxes and `log.jsonl` are never cleaned up. They are small text files.
- An idle agent uses about 190 MB at start and more with a long conversation. The user
  ends it with `/quit`.
- zellij 0.46.1: the session manager deletes a background session if the user opened
  it, pressed Enter in no pane, and switched away
  ([#6192](https://github.com/zellij-org/zellij/issues/6192), confirmed in source).
  The message files and the saved conversation survive, and the next message starts
  the agent again. Detach instead of switching.
- zellij background sessions are 50 columns wide until the first attach. Pi redraws
  correctly afterwards *(tested)*.

## Alternatives

| Tool | Stable names | Between machines | Starts a stopped agent | Verdict |
|---|---|---|---|---|
| [herdr](https://github.com/herdrdev/herdr) | Live agents only | Yes, SSH | By script | Good overview, does not solve this. See below. |
| [pi-intercom](https://github.com/nicobailon/pi-intercom) | Yes | Yes, `name@machine` over SSH, `send` only | Local only, new herdr or Rex pane | Closest Pi extension. Its queue is in memory. |
| [open-cross-session](https://github.com/leeguooooo/open-cross-session) | Yes | Yes, own encrypted LAN protocol | Not described | Useful if Claude Code or Codex must join. |
| [Gas City](https://github.com/gastownhall/gascity) | Yes | Not checked | Yes, `gc mail send --notify` | Has mail and wake, but brings a whole orchestration system. |
| [Agent Deck](https://github.com/asheshgoplani/agent-deck) | Yes | Yes, SSH | Not checked | Session manager on tmux. Types messages into the terminal. |
| [pi-peer-messages](https://github.com/fdietze/pi-peer-messages) | No | Yes, iroh | No | Installed. Keep for sessions outside these machines. |

[Rex](https://www.superlogical.com/rex/), Agent of Empires and Claude Squad are
session managers as well; they were not examined in detail.

### herdr in more detail

What is good *(tested)*: `herdr server` runs under systemd without a client, and
`herdr agent start NAME --kind pi` returned after 3.4 s with a confirmed
"ready for input" state. From its docs: one window shows local and SSH machines
and marks each agent as working, blocked or idle.

Why it does not replace this design:

- It delivers a prompt by typing into the terminal. A half-typed draft and the
  incoming prompt were merged and submitted as one input *(tested)*.
- It has no mailbox.
- After a server restart the agent name was gone and Pi was not running *(tested,
  without herdr's Pi integration)*. With the integration herdr resumes Pi, but its docs
  say only after a client attaches.
- All agents share one server process. With zellij each agent has its own unit.
- `herdr --machine` needs normal SSH access, which nixos-home does not have on
  nixos-work today. The user would allow it, so this is a setup step, not a blocker.

So herdr could replace zellij in the launch step, but mailbox, extension, SSH command
and start logic would all remain. Adopting it is a separate decision about the daily
terminal, worth making if the overview of all agents is wanted. Only the launch command
and `pi-mail open` would change.

Also considered: one `pi -p --session-id NAME` run per message. It needs neither zellij
nor an extension, but the user cannot watch or join the agent while it works.

If zellij causes more trouble, `tmux new-session -d` has neither session restore nor the
session manager problem. Only the launch command and `pi-mail open` would change.

## Acceptance

Passed on 2026-12-22, on the live machines: a message from nixos-work starts `nixos-config` on
nixos-home, the reply arrives in the sending session, a second message reaches the
same conversation after `systemctl --user stop`, `pi-mail open` shows it, and a
message from nixos-home starts an agent on nixos-work.

First agents: `nixos-config` and `pale-darks-online`, on both machines.
