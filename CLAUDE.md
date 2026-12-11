# the-genesis-prime
A server for WildStar that the original client connects to and plays on. Gleam on the BEAM (Erlang/OTP); Postgres for saved data.

## Terms
- **Step:** one sub-issue, one branch, one pull request, with a fixed test list. A step changes one client flow or one process design; a larger one is split before its test list is posted.
- **Test list:** a step's planned tests on its issue, behaviours and failure paths, each naming its evidence.
- **Evidence:** the client's code and tables, then recordings; a retail record, Jim's world database or bezgelor only where the client lacks the data or the rule.
- **Rule:** a pure function: state and input in, new state and effects (actions to carry out) out. Every game and connection decision is a rule.
- **Shell:** the process that carries out its rule's effects in order and turns all it sees into that rule's inputs; it decides nothing.
- **Full check:** `./check`; its header lists the parts and when each runs.
- **Coverage measure:** what the client's tables require, against what the server handles.

## Authority
- The client and its data files are the only authority on what the server must do; every protocol or game-rule fact in code points to its evidence.
- The client's tables set the scope; each run of the coverage measure is posted on its issue.
- Never copy another server's code, text or structure. bezgelor (github.com/jrimmer/bezgelor, in Elixir) is this project's map. A step on a mechanic bezgelor has built starts from how bezgelor does it: its rules, cases, data joins, client addresses and tests. Each fact is confirmed in the client's code or data where the client has it. Where the client lacks the data or the rule, bezgelor's value counts like a retail record, marked with its source. A value bezgelor marks as a guess is taken only as this project's own marked guess. Its records worked out from the client's tables may be brought in all at once, after a check re-reads each cited row. Content that came to bezgelor from NexusForever is judged the same way. NexusForever's own repository is still not read directly. bezgelor's bot kit (tools/botkit, MIT licence) may be run unmodified, from outside the repository, as a second client against this server; its code is never copied into the repository, and a difference it shows is settled in the client's code or data. the-eldan-experiment may be read for leads; a fact it points to is accepted only once the client confirms it.
- Retail records (Jabbithole, Dulfy, wikis) and Jim's world database (wildstar-knowledge world-data) count only for what the client lacks: data such as spawns, vendor stock and loot, and game rules such as crowd-control limits and how a forced move moves a unit. Each such value is marked with its source; where no source exists, the server picks one and marks it as a guess. The world database is data to read, never code or structure to copy.
- Read a problem's rows and evidence before calling it a bug, a decision or a fix; a search that found nothing settles nothing.

## Every change
- Handle errors you can act on; let anything else crash the process, and its supervisor rebuilds it from storage.
- Decode client bytes at the connection into typed values. Bytes the client's own reader would refuse end the connection; a whole frame the server does not know yet is logged as unhandled, and the connection goes on.
- Refuse any value the client sends that its own code or tables would not allow.
- Game tables load once at start into named records; a missing row fails the load.
- Every packet layout lives in one schema with its evidence. The generated codec states each field's size and byte order and is never edited by hand; the bit stream's field kinds and the generator are property-tested, and each message with a client vector is checked against it.
- A message the server sends has every field traced before it ships: Eldan's name for the field is the lead, and the client's reader settles the value. A field the reader cannot settle is marked open with its question, never a silent 0.
- A bug fix starts with a test that fails because of the bug.
- CI's full check passes on the commit the coordinator merges. Files are staged by name.
- No shortcut makes a check pass: no stub or hard-coded value in place of the client's behaviour, no test skipped or loosened without its reason in the test, no swallowed error. A gap is stated where it is enforced, in plain words, and the coverage measure lists it; the code never names an issue, and the gap is reported as missing or a question. A stand-in that marks a case done (a quest step completed without its rule) is allowed only as a stated, temporary guess with a counted list and an open issue that vets it class by class; a design first classifies every case from the client's data and text. (The Tower design completed 566 type 5 steps on arrival; most were not go-to steps.)
- A requirement or fact lives in the code, test, config or check that enforces it. No design documents or decision records: the issue keeps the reasoning, and a choice becomes one line in its place. Tools that gate a merge (the check script, the setup check, the table extractor) have tests that CI runs; other tools and guidance are checked by real use.
- A branch is `jimd/<issue>-<topic>`; each commit names its issue and says why.
- A lesson becomes a test, a shared function or a permission first; a written rule only for a recurring judgement, and it names the failure it fixes, seen in real work. A new rule replaces an old one where it can. A change to this file, a skill or an agent lands in a pull request naming the milestone's parent issue, once Jim approves it, and changes Jim approves together share one pull request; an approved change that waits for a step is written on that step's issue.

## Steps
Models: Sonnet builds, maps and runs the four simplify reviews (reuse, simplification, efficiency, altitude); Opus runs the result review and reads the client; Haiku only does lookups and CI-log reading whose answer can be checked. (No rule said so; Jim asked 2026-12-01. Simplify on Sonnet: Jim, 2026-12-10, after one trial on the same diff: Sonnet found 5 of Opus's 6 distinct medium findings for $0.94 a round against $2.40.)
The coordinator runs each step by the `running-a-step` skill. Jim decides only when expected game behaviour changes, an acceptance condition weakens, the evidence cannot settle a question, or authority widens: ask those as one batch of plain yes-or-no questions, each with a recommendation, in chat when Jim is at the terminal and on Discord when he is away. Never use the AskUserQuestion dialog, and never trail a question at the end of a status reply: decision asks sent that way got lost.
