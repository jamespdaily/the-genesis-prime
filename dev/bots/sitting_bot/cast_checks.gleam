//// What a sitting bot says of the checks of the combat sitting that read the casts a
//// creature sends: 16 (punching and the rifle), 17 (real damage from a guard), 21 (from
//// an Exile guard) and 23 (from a Grimvault guard).
////
//// ```
//// creature shown ─▶ shown
//// 0x07FF started ─▶ took ─▶ findings ─▶ lines (one per check, at the end)
//// 0x07F4 went    ─▶ took
//// ```

import bots/sitting_bot/ability.{type SpellName}
import bots/sitting_bot/creature_book
import bots/sitting_bot/effects.{type Effect}
import gleam/option.{type Option}

/// A check of the combat sitting that the casts decide.
pub type Check {
  PunchingAndTheRifle
  GuardDamage
  ExileGuardDamage
  GrimvaultGuardDamage
}

/// What a check says: a case it judges passed or failed, or it saw no case.
pub type Verdict {
  Pass
  Fail
  NotSeen
}

/// One case a check judged: the creature's unit that cast, the unit the cast hit
/// (none for a check that reads only a cast's start), and the sentence that says
/// what was found.
pub type Finding {
  Finding(
    check: Check,
    verdict: Verdict,
    caster_unit_id: Int,
    target_unit_id: Option(Int),
    what: String,
  )
}

/// What the rule has read and judged.
pub opaque type State {
  State(
    own_unit_id: Int,
    name_of: fn(Int) -> SpellName,
    findings: List(Finding),
  )
}

/// A rule that has read nothing, for the bot with this unit id, finding a spell's name
/// by `name_of`.
pub fn new(
  own_unit_id own_unit_id: Int,
  name_of name_of: fn(Int) -> SpellName,
) -> State {
  State(own_unit_id:, name_of:, findings: [])
}

/// The checks, in the order the sitting list numbers them.
pub fn all() -> List(Check) {
  [PunchingAndTheRifle, GuardDamage, ExileGuardDamage, GrimvaultGuardDamage]
}

/// The state after a creature of this Creature2 id is shown to the bot.
pub fn shown(state state: State, creature_id _creature_id: Int) -> State {
  state
}

/// The state after an effect the bot is told, judging the cases it completes.
pub fn took(
  state state: State,
  effect _effect: Effect,
  creatures _creatures: creature_book.Book,
) -> State {
  state
}

/// The cases judged so far, the newest first.
pub fn findings(state state: State) -> List(Finding) {
  state.findings
}

/// What a check says of the cases judged.
pub fn verdict(state _state: State, check _check: Check) -> Verdict {
  NotSeen
}

/// The line for each check, in order, that a person at the sitting reads at its end.
pub fn lines(state _state: State) -> List(String) {
  []
}
