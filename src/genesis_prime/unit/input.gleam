//// What the unit's rule takes, by what sent it: the host's
//// messages (genesis_prime/unit/message), what the map and the peers send (`StaySent`), the
//// unit's timers and the ends of its two watches. Types only (`code_rule/import_rule`, row
//// `MessageModule`). It sits beside `unit/message` so that the game's `Request` can name what the
//// host tells its unit (`TellUnit`) without importing a module that imports the `Request`.

import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{type TimerId}
import genesis_prime/unit/exchange.{type StaySent}
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/message.{type CharacterMessage, type LinkMessage}

/// One input of the unit's rule, by what sent it: the unit's taker (genesis_prime/unit/take)
/// takes every one. A `Sent` input names the address it was sent to, and the unit drops one
/// for an earlier unit of the connection.
pub type Input {
  FromLink(message: LinkMessage)
  /// A message of the client the unit decides itself: movement, camp, the casts, the
  /// activations, an item use, the choice at death, a replayed level, the innate and a dash
  /// (`intent_unit.Intent`), which the host reads from the client's frame.
  Intended(intent: intent_unit.Intent)
  FromCharacter(message: CharacterMessage)
  /// What the map or another unit sent it: the map's notices, the peers' news and moves, a
  /// relayed line, a creature's fight and a strike's answer, another player's tell and a kill's
  /// credit (`StaySent`).
  Sent(address: UnitAddress, sent: StaySent)
  /// One of the unit's timers fired.
  TimerFired(timer: Timer)
  /// The watch on the unit's map ended: the map's run is over.
  MapEnded
  /// The map's run crashed (its DOWN reason is no supervisor's stop): the unit gives its last
  /// report as `MapLost`.
  MapLost
  /// The watch on the unit's character ended.
  CharacterEnded
  /// The map answered the character's leave: the unit has been taken out and takes nothing more
  /// of the client; it tells the character it ended (`unit/stage` `Ended`).
  Left
}

/// A timer of the unit, by the family that owns its id (`cast_state.owns`, `strike.owns`,
/// `class_resource.owns`, `player_life.owns`, `departures.owns`, `player_control.owns`), decoded once where the timer
/// is taken.
pub type Timer {
  CastTimer(timer: TimerId)
  StrikeTimer
  ResourceTimer(timer: TimerId)
  RegenerationTimer(timer: TimerId)
  DeparturesTimer
  ControlTimer(timer: TimerId)
  GroupReportTimer
  /// The changes of a throw are over (genesis_prime/unit/movement/step_on).
  ThrowTimer(timer: TimerId)
  /// A bot's wait is over; the step that follows every input takes it.
  SummonTimer
}
