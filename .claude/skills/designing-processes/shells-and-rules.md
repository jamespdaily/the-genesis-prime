# Shells and rules

OTP plumbing (supervisors, registries, worker factories) makes no game decision and is not a shell. The decisions are in the rule, so a test drives it with inputs alone and a recorded session replays through the whole server. `test/code_rule/purity.gleam` checks that a rule module imports no process, OTP, database or logging module.

- A recording holds only what crossed the wire (`src/genesis_prime/platform/recording/wire_recording.gleam`), so a change to a rule's types replays as before. A replay that differs after a change meant to alter what the client receives is recorded again live. Editing a recording to match is a shortcut that makes a check pass.
- The shell turns everything that reaches the process into the rule's inputs: socket reads, other processes' messages, a monitor's down, a late reply, a failed write, the server stopping. Each input carries the monotonic time and the system time, read once as the shell takes it.
- A branch on a message's content belongs in the rule, never in the shell.
- Asking another process is an effect that ends the rule's step: the shell asks, waits up to the deadline and feeds back the outcome, which is the reply, not running, timed out or ended. Work the rule had not finished stays in its state.
- Watching a process and starting a timer are effects, named by role or id, so the rule's types hold no process id, monitor or subject.
- A rule's input and output types hold no function, so a recording and a test can build and compare them.
- A tell to another process carries that process's own message type, built where the rule decides it and sent as it is; no layer between re-wraps it into a type of its own. The process's module owns the type, and the shell adds only what a rule may not hold (a reply address). Seen: a unit's request to the map crossed five types, and one new request touched 10 to 20 files.
- A shell does the work its message needs and no more: it does not preload data a rule might read.
