//// What a sitting bot says of the checks of the combat sitting that read a creature's
//// first strike and a quiet quest giver: 7 and 13.

import bots/game_client.{type FightEvent}
import bots/sitting_bot/cast_checks.{type Verdict, NotSeen}
import bots/sitting_bot/creature_book
import bots/sitting_bot/effects.{type Effect}

/// A check of the combat sitting that the fight frames and casts decide.
pub type Check {
  StrikesStandingPlayer
  QuestGiverQuiet
}

/// What the rule has read and judged.
pub opaque type State {
  State(own_unit_id: Int, own_faction_id: Int, standing: Bool)
}

/// A rule that has read nothing, for the bot with this unit id and faction, that
/// stands or walks.
pub fn new(
  own_unit_id own_unit_id: Int,
  own_faction_id own_faction_id: Int,
  standing standing: Bool,
) -> State {
  State(own_unit_id:, own_faction_id:, standing:)
}

/// The checks, in the order the sitting list numbers them.
pub fn all() -> List(Check) {
  [StrikesStandingPlayer, QuestGiverQuiet]
}

/// The state after a creature of this Creature2 id is shown with this faction.
pub fn took_creature(
  state state: State,
  creature_id _creature_id: Int,
  faction_id _faction_id: Int,
) -> State {
  state
}

/// The state after a cast effect the bot is told.
pub fn took_cast(
  state state: State,
  effect _effect: Effect,
  creatures _creatures: creature_book.Book,
) -> State {
  state
}

/// The state after a fight event the bot is told.
pub fn took_fight(
  state state: State,
  event _event: FightEvent,
  creatures _creatures: creature_book.Book,
) -> State {
  state
}

/// What a check says at `now_ms` on the bot's clock.
pub fn verdict(
  state _state: State,
  creatures _creatures: creature_book.Book,
  now_ms _now_ms: Int,
  check _check: Check,
) -> Verdict {
  NotSeen
}

/// The line a person at the sitting reads for a check at `now_ms` on the bot's clock.
pub fn line(
  state _state: State,
  creatures _creatures: creature_book.Book,
  now_ms _now_ms: Int,
  check _check: Check,
) -> String {
  ""
}

/// The line for each check, in order, that a person at the sitting reads at its end.
pub fn lines(
  state _state: State,
  creatures _creatures: creature_book.Book,
  now_ms _now_ms: Int,
) -> List(String) {
  []
}
