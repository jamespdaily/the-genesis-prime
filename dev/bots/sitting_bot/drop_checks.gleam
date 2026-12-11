//// What a sitting bot says of a quest item's drop against its quest's faction. A stub that
//// judges nothing: each test of the rule fails until the rule is built.

import bots/sitting_bot/cast_checks.{type Verdict, NotSeen}
import bots/sitting_bot/effects.{type DropEffect}
import gleam/dict.{type Dict}

/// How many kills the bot makes before it stops pressing, a marked guess of this tooling.
pub const kills_wanted = 10

/// What the rule has read: nothing yet.
pub opaque type State {
  State
}

/// What the check says.
pub type Outcome {
  Outcome(verdict: Verdict, reason: String)
}

/// A rule that has seen nothing, for a bot of this faction and the Quest2
/// `questPlayerFactionEnum` of each quest-start item.
pub fn new(
  own_faction_id _own_faction_id: Int,
  quest_items _quest_items: Dict(Int, Int),
) -> State {
  State
}

/// The state after the bot presses at the unit.
pub fn pressed(state state: State, unit_id _unit_id: Int) -> State {
  state
}

/// The state after the bot reads a drop message.
pub fn took(state state: State, effect _effect: DropEffect) -> State {
  state
}

/// How many kills the rule has counted.
pub fn kills(state _state: State) -> Int {
  0
}

/// The outcome of the check.
pub fn outcome(state _state: State) -> Outcome {
  Outcome(verdict: NotSeen, reason: "")
}

/// The line a person reads for the outcome.
pub fn line(outcome _outcome: Outcome) -> String {
  ""
}
