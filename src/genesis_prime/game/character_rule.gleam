//// The character's rule (the Design of #1483, 4.2): a message in, the new state and what to
//// carry out, in order. Part 7a1 decides experience, level and the bars; the later parts add
//// the rest.
////
////
//// ```
//// step(State, now, Rules, Message) ─▶ #(State, List(Out))
////   Forwarded(seq, ActionSetSaved, facts) ─▶ the builder's rule judges it
////        bars changed ─▶ ToUnit(Copy(r+1, BarsChanged, before: the answer's frames)); Settled
////                        at the unit's Applied
////        unchanged    ─▶ ToLink(Settled(seq, the answer's frames)) at once
////   Event(from, Killed(credit)), Credited(credited) ─▶ experience.credited, then
////        no rise ─▶ ToLink(Frames([0x1ac]))   (held while a Level is unapplied)
////        a rise  ─▶ ToUnit(Copy(r+1, LevelChanged(level, after_stat), before: [0x1ac])), and
////                   the character's own frames are held until `Applied`
////   Applied(from, kind, revision), Attached(address, revisions) ─▶ genesis_prime/game/barrier
//// ```
////
//// - **The character decides and the unit applies.** The level, the experience, the bars and
////   the points spent are the character's; the unit reads the level as its stat 10 and the
////   bars as a copy (genesis_prime/game/copies).
//// - **Every effect is an `Out` in the order made**; the host carries each out at once and
////   takes the unit's `Applied` before the next input.

import genesis_prime/character/message as character_message
import genesis_prime/game/character.{type State}
import genesis_prime/link/message as link_message
import genesis_prime/shared/loadout.{type Loadout}
import genesis_prime/step.{type LogLevel, type Now}
import genesis_prime/table/loader/store as table_store
import genesis_prime/unit/message as unit_message
import genesis_prime/world_map/game_number.{type GameNumbers}

/// What the rule reads besides the state: the client's tables and the game numbers, and the
/// loadout the character entered with (the bag slots the abilities of a level go into),
/// none of which a step changes.
pub type Rules {
  Rules(tables: table_store.Tables, numbers: GameNumbers, loadout: Loadout)
}

/// What one step decided, in order, for the host to carry out.
pub type Out {
  /// A message for the link.
  ToLink(message: link_message.Message)
  /// A message for the unit.
  ToUnit(message: unit_message.Message)
  /// A log line; the host says whom it is about.
  Log(level: LogLevel, text: String)
}

// nolint: unused_exports -- a stub of the shape commit; its tests call it in phase 2
/// One message in, the new state and what to carry out, in order.
pub fn step(
  state _state: State,
  now _now: Now,
  rules _rules: Rules,
  message _message: character_message.Message,
) -> #(State, List(Out)) {
  panic as "part 7a1, phase 2"
}
