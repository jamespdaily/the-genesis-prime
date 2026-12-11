//// What a sitting bot says of a quest item's drop against its quest's faction (check 15 of the
//// combat sitting): the bot kills a creature that drops a quest item and reads the item the
//// server grants for it.
////
//// ```
//// the bot presses at a unit ─▶ pressed ─▶ its death (0x088C) ─▶ took ─▶ a kill counted
////                                          a grant (0x0111, reason 15) ─▶ took ─▶ outcome
//// ```
////
//// - The client lets a player use a quest-start item only when the quest allows the player's
////   faction, its check 0x1405529c0: Quest2 `questPlayerFactionEnum` 0 is Exile only (faction 167),
////   1 Dominion only (166), 2 both, 3 or more none. The server withholds such an item from a
////   drop (`quest_start_item`); this rule reads the same two tables apart from it, so the
////   server's function does not judge itself.
//// - A grant is a 0x0111 of the reason 15, Loot (`opcode.0x111`, the reason the server gives a
////   drop); an item added at entry, bought or given has another reason and is no drop.
//// - **PASS** is an item of a quest for the bot's faction alone arriving. **FAIL** is an item
////   arriving that the quest withholds from the bot: a quest of the other faction alone, or of no
////   faction. **NOT SEEN** is everything else, whatever the kills: a drop is chance, and an
////   absence in a few kills proves nothing, so no kill count passes the check. A grant of an item
////   that starts no quest, or whose quest is for either faction, says nothing of the faction check
////   and is not counted as evidence.
//// - A death counts as a kill when the bot pressed at that unit; a unit told dead is not pressed at
////   again until a 0x088C marks it alive. `kills_wanted` is the number of
////   kills the bot makes before it stops pressing, this tool's own marked guess.

import bots/sitting_bot/cast_checks.{type Verdict, Fail, NotSeen, Pass}
import bots/sitting_bot/effects.{type DropEffect}
import genesis_prime/shared/unit/faction_level
import gleam/dict.{type Dict}
import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// How many kills the bot makes before it stops pressing, a marked guess of this tooling: the
/// client gives no drop rate, so no number of kills proves an absence, and the check is a pass
/// or a fail only on an item that arrives.
pub const kills_wanted = 10

/// What the rule has read: the bot's faction, the quest enum of each quest-start item, the
/// units the bot pressed at and has not seen die, the units it has seen die and not live again,
/// the kills counted, and the first granted quest-start item that the quest allows the bot and
/// the first that it withholds.
///
/// The rule keeps every death it is told: the shell tells it the deaths of the target
/// creature's units alone.
pub opaque type State {
  State(
    own_faction_id: Int,
    quest_items: Dict(Int, Int),
    pressed: Set(Int),
    dead: Set(Int),
    kills: Int,
    first_allowed: Option(Int),
    first_withheld: Option(Int),
  )
}

/// What the check says: a verdict and the reason a person reads.
pub type Outcome {
  Outcome(verdict: Verdict, reason: String)
}

/// A rule that has seen nothing, for a bot of this faction and the Quest2
/// `questPlayerFactionEnum` of each Item2 that starts a quest.
pub fn new(
  own_faction_id own_faction_id: Int,
  quest_items quest_items: Dict(Int, Int),
) -> State {
  State(
    own_faction_id:,
    quest_items:,
    pressed: set.new(),
    dead: set.new(),
    kills: 0,
    first_allowed: None,
    first_withheld: None,
  )
}

/// The state after the bot presses at the unit: its death counts as a kill.
pub fn pressed(state state: State, unit_id unit_id: Int) -> State {
  State(..state, pressed: set.insert(state.pressed, unit_id))
}

/// The state after the bot reads a drop message: the death of a unit it pressed at is a kill,
/// and a grant of a quest-start item is kept.
pub fn took(state state: State, effect effect: DropEffect) -> State {
  case effect {
    effects.DropDied(unit_id:) -> {
      let state = State(..state, dead: set.insert(state.dead, unit_id))
      case set.contains(state.pressed, unit_id) {
        True ->
          State(
            ..state,
            pressed: set.delete(state.pressed, unit_id),
            kills: state.kills + 1,
          )
        False -> state
      }
    }
    effects.DropRevived(unit_id:) ->
      State(..state, dead: set.delete(state.dead, unit_id))
    effects.DropGranted(item2_id:) ->
      case
        result.try(dict.get(state.quest_items, item2_id), allowed(
          state.own_faction_id,
          _,
        ))
      {
        Ok(True) ->
          State(
            ..state,
            first_allowed: option.or(state.first_allowed, Some(item2_id)),
          )
        Ok(False) ->
          State(
            ..state,
            first_withheld: option.or(state.first_withheld, Some(item2_id)),
          )
        Error(Nil) -> state
      }
  }
}

/// Whether the bot has not been told the unit is dead: a unit it was never told of is alive.
pub fn alive(state state: State, unit_id unit_id: Int) -> Bool {
  !set.contains(state.dead, unit_id)
}

/// How many kills the rule has counted.
pub fn kills(state state: State) -> Int {
  state.kills
}

/// Whether the quest allows the faction an item that starts it: `Ok(True)` for a quest of that
/// faction alone, `Ok(False)` for a quest that withholds it, and `Error` for a quest for either
/// faction, which tells nothing about the faction check.
fn allowed(own_faction_id: Int, faction_enum: Int) -> Result(Bool, Nil) {
  case faction_enum {
    2 -> Error(Nil)
    0 -> Ok(own_faction_id == faction_level.exile_faction)
    1 -> Ok(own_faction_id == faction_level.dominion_faction)
    _ -> Ok(False)
  }
}

/// The outcome of the check.
pub fn outcome(state state: State) -> Outcome {
  let faction = "faction " <> int.to_string(state.own_faction_id)
  case state.first_allowed, state.first_withheld {
    _, Some(first) ->
      Outcome(
        verdict: Fail,
        reason: "item "
          <> int.to_string(first)
          <> " arrived as a drop, though its quest withholds it from "
          <> faction
          <> " (client check 0x1405529c0)",
      )
    Some(first), None ->
      Outcome(
        verdict: Pass,
        reason: "item "
          <> int.to_string(first)
          <> " arrived as a drop, and its quest is for "
          <> faction
          <> " alone (client check 0x1405529c0)",
      )
    None, None ->
      Outcome(verdict: NotSeen, reason: case state.kills {
        0 -> "no kill was made, so no drop was waited for"
        1 -> "1 kill made, and no quest item of one faction arrived"
        kills ->
          int.to_string(kills)
          <> " kills made, and no quest item of one faction arrived"
      })
  }
}

/// The line a person reads for the outcome.
pub fn line(outcome outcome: Outcome) -> String {
  "quest item drop: "
  <> cast_checks.word(verdict: outcome.verdict)
  <> ". "
  <> outcome.reason
}

/// Whether the bot should press at a creature again: while fewer kills than `kills_wanted` are
/// counted.
pub fn wants_a_press(state state: State) -> Bool {
  state.kills < kills_wanted
}
