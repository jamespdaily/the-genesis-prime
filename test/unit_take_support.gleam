//// What the tests of the unit's taker (genesis_prime/unit/take) share: a Dominion Spellslinger of
//// level 1 started, begun and taken inputs by the committed rows.

import genesis_prime/game/player_life
import genesis_prime/shared/character_address.{type CharacterAddress}
import genesis_prime/shared/copy
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/rules.{type UnitRules}
import genesis_prime/unit/start.{ArrivesFromPlay, UnitStart}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/take as unit_take
import gleam/option
import player_life_support
import world_entry_support

pub fn the_rules() -> UnitRules {
  world_entry_support.unit_rules()
}

/// A Dominion Spellslinger of level 1 that is started and not begun.
pub fn entering() -> unit_state.State {
  let #(start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 1)
  let assert Ok(unit) =
    unit_entry.start(
      start: UnitStart(..start, arrival: ArrivesFromPlay),
      placement:,
      rules: the_rules(),
    )
    as "the tables hold the level's rows"
  unit
}

/// The quest copy the unit starts with, which a `Begin` here gives it again.
pub fn loaded_quests() -> copy.Quests {
  entering().copies.quests
}

pub fn the_character() -> CharacterAddress {
  let #(start, _) = world_entry_support.start_inputs(class_id: 4, level: 1)
  start.character
}

/// The same unit begun, with no block.
pub fn entered() -> unit_state.State {
  let #(unit, _) =
    unit_entry.begin(
      state: entering(),
      from: the_character(),
      block: [],
      rules: the_rules(),
      now: world_entry_support.now(),
    )
  unit
}

pub fn take(
  state state: unit_state.State,
  input input: unit_message.Input,
) -> #(unit_state.State, List(Out)) {
  unit_take.take(
    state:,
    rules: the_rules(),
    now: world_entry_support.now(),
    input:,
  )
}

/// The life of a player that enters at the health a save kept (`saved`), at the maximum of a
/// level-1 Spellslinger.
pub fn life_entering(saved saved: option.Option(Int)) -> player_life.Life {
  player_life.entering(
    saved:,
    max_health: 736,
    shield: 450,
    regeneration: player_life_support.regeneration,
    place: player_life_support.place(),
  ).0
}
