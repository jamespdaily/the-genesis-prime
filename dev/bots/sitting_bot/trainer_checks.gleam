//// What a sitting bot says of the trainer checks of the sitting list (the 26-check list, comment
//// 7537196600 on #1690: a trainer stands, and a click on it opens its window).
////
//// Stub: the rule is not built yet.

import bots/sitting_bot/cast_checks.{type Verdict}
import bots/sitting_bot/creature_book
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/unit/faction_level
import gleam/option.{type Option}

/// The Creature2 ids of the eight trainers the sitting list names.
pub const trainer_ids = [
  36_168, 36_447, 71_171, 36_167, 41_107, 41_115, 36_457, 71_172,
]

/// The level the client marks a trainer's unit from.
pub const trainer_level = 10

/// How long after the learn is sent the bot waits for a 0x0860, in milliseconds.
pub const reply_window_ms = 5000

/// One of the sitting list's trainers, as the client's tables hold it.
pub type Trainer {
  Trainer(creature_id: Int, faction_id: Int, listed: List(Int))
}

/// The trainers, and the faction levels that say which of them a player may click.
pub type Rows {
  Rows(levels: faction_level.Levels, trainers: List(Trainer))
}

/// What the bot sends next.
pub type Step {
  Click(unit_id: Int, creature_id: Int)
  Learn(tradeskill_id: Int)
}

/// What the rule has read and sent.
pub opaque type State {
  State(placeholder: Int)
}

/// The eight trainers' rows from the client's tables, or the Creature2 id of the first the
/// tables lack.
pub fn rows_of(tables _tables: table_store.Tables) -> Result(Rows, Int) {
  panic as "stub: the trainer rows are not read yet"
}

/// A rule that has read and sent nothing, for a bot of this faction.
pub fn new(rows _rows: Rows, own_faction_id _own_faction_id: Int) -> State {
  State(placeholder: 0)
}

/// The state after the bot's level is told.
pub fn took_level(state _state: State, level _level: Int) -> State {
  panic as "stub: the rule is not built yet"
}

/// The state after the tradeskills the bot holds active are told.
pub fn took_held(state _state: State, held _held: List(Int)) -> State {
  panic as "stub: the rule is not built yet"
}

/// What to send next, from the creatures in sight.
pub fn next_step(
  state _state: State,
  creatures _creatures: creature_book.Book,
) -> Option(Step) {
  panic as "stub: the rule is not built yet"
}

/// The state after a step is sent at `at_ms` on the bot's clock.
pub fn sent(state _state: State, step _step: Step, at_ms _at_ms: Int) -> State {
  panic as "stub: the rule is not built yet"
}

/// The state after a 0x0860 for a tradeskill is read.
pub fn took_update(
  state _state: State,
  tradeskill_id _tradeskill_id: Int,
) -> State {
  panic as "stub: the rule is not built yet"
}

/// Whether the reply to the learn has been read.
pub fn replied(state _state: State) -> Bool {
  panic as "stub: the rule is not built yet"
}

/// What the check says at `now_ms` on the bot's clock.
pub fn verdict(state _state: State, now_ms _now_ms: Int) -> Verdict {
  panic as "stub: the rule is not built yet"
}

/// The line a person at the sitting reads.
pub fn line(
  state _state: State,
  creatures _creatures: creature_book.Book,
  now_ms _now_ms: Int,
) -> String {
  panic as "stub: the rule is not built yet"
}
