//// The Soldier events of one map, as a pure rule. The map owns them: it holds the players'
//// places and lives and the creatures a wave brings.

import genesis_prime/data/gap
import genesis_prime/data/table/id.{type PathSoldierEventId}
import genesis_prime/data/world/soldier_event.{type Attacker, type Event}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message.{type SoldierNews}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import gleam/option.{type Option, None}

/// The name of one brought creature: its event, which run of the map's and its number in it.
pub type Key {
  Key(event_id: PathSoldierEventId, run: Int, attacker: Int)
}

/// A player who hit an attacker, as the map sees it at the kill.
pub type Hitter {
  Hitter(player: UnitAddress, place: Place, alive: Bool)
}

/// What happens to the events.
pub type Input {
  /// `player` pressed the starter of `event`, the unit `starter_unit_id` at `centre`.
  Pressed(
    player: UnitAddress,
    event: Event,
    starter_unit_id: Int,
    centre: Place,
  )
  /// A brought creature was killed, and these players hit it.
  Killed(key: Key, hitters: List(Hitter))
  /// A brought creature ended.
  Lost(key: Key)
  /// A brought creature did not start.
  NotStarted(key: Key)
  Died(player: UnitAddress)
  Revived(player: UnitAddress)
  Moved(player: UnitAddress, place: Place)
  /// The player left the map.
  Left(player: UnitAddress)
  /// The timer fired.
  Due
}

/// What the map carries out.
pub type Effect {
  Tell(to: UnitAddress, news: SoldierNews)
  /// Make the attacker's creature.
  Bring(key: Key, attacker: Attacker)
  /// The creature of the key leaves.
  Retire(key: Key)
  /// The player joined or was dropped, so its rings are decided again.
  Rering(player: UnitAddress)
  Log(player: UnitAddress, text: String)
}

/// The runs of a map.
pub opaque type Runs {
  Runs
}

/// No event runs.
pub fn new() -> Runs {
  Runs
}

/// One input in, the runs and what the map carries out.
pub fn step(
  runs runs: Runs,
  input _input: Input,
  now_ms _now_ms: Int,
) -> #(Runs, List(Effect)) {
  #(runs, [])
}

/// The earliest time a run has something due.
pub fn next_deadline(runs _runs: Runs) -> Option(Int) {
  None
}

/// Whether the player is in a run.
pub fn holds(runs _runs: Runs, player _player: UnitAddress) -> Bool {
  False
}

/// Whether the player is in the run of the attacker.
pub fn participates(
  runs _runs: Runs,
  key _key: Key,
  player _player: UnitAddress,
) -> Bool {
  False
}

/// What the rule leaves out, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  []
}
