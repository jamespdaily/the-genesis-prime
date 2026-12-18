//// The player's target as the unit holds it (genesis_prime/unit/sight/held_target), run
//// through the unit's `take`, the news it takes from the units its client shows and the
//// effects of its own life. Expected values come from these places.
//// - SetPlayerTarget 0x14055b0e0 (`opcode.0x185`): it returns when the id is the held one,
////   looks the unit up with FindUnit 0x1403d90d0 (at 0x14055b106) and checks the found unit
////   only: a found unit whose word 0x28, the Creature2 row's `uiFlags`, has bit 0x4000 is
////   stopped, and an id it cannot find is sent unchecked. It has no check against the
////   player's own unit, which FindUnit finds. A 0 is the id of no unit.
//// - The client's clears: SetUnitDead 0x14045ec90 (a unit that dies), RemoveUnit 0x1403d9590
////   (a unit that leaves), SetUnitDeathState 0x14045e740 (the player's own coming back). The
////   recorded sitting 2026-11-16-041106 holds 26 deaths of a held target, each followed by a
////   client 0 within 99 ms.
//// - Opcode 0x937 marks a unit dead only when the dead bit is set and the health is 0.
//// - The rows: Creature2 4148 is a creature the client takes as a target and 4064 has 0x4000
////   in its `uiFlags` (`target_join_test`).

import character/world_entry_support
import genesis_prime/character/message as character_message
import genesis_prime/data/message/client_set_target.{ClientSetTarget}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/creature/creature_combat.{Hostile}
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/shared/unit/unit_news.{type News, PeerNews}
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/life/life as connection_life
import genesis_prime/unit/life/player_life
import genesis_prime/unit/out
import genesis_prime/unit/sight/shown.{ShownCreature, ShownObject, ShownPlayer}
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import root/unit_take_support
import support/place_support
import support/player_state_support
import support/shown_creature_support
import tools/owned_test

const a_creature = 40

const a_player = 41

const an_object = 42

const not_shown = 99

const taken_creature_row = 4148

const refused_creature_row = 4064

fn the_place() -> Place {
  place_support.at(world_id: 3460, world_zone_id: 5967, x: 1.0, y: 2.0, z: 3.0)
}

/// A creature of the Creature2 row.
fn creature_of(creature_id creature_id: Int) -> shown.Shown {
  let assert ShownCreature(..) as creature =
    shown_creature_support.a_creature(
      at: the_place(),
      face: None,
      faced_yaw: None,
    )
    as "the support's creature is a ShownCreature"
  ShownCreature(..creature, creature_id: Creature2Id(creature_id))
}

/// An object of the Creature2 row.
fn object_of(creature_id creature_id: Int) -> shown.Shown {
  ShownObject(
    spawn_id: SpawnId(2),
    creature_id: Creature2Id(creature_id),
    faction_id: 0,
    checklist_index: 0,
    place: the_place(),
    hit_radius: 1.0,
    hostile_to: Hostile(exile: False, dominion: False),
  )
}

/// The begun unit with a creature, a player and an object in its picture, holding `held`.
fn seeing(held held: Option(Int)) -> unit_state.State {
  unit_state.State(
    ..unit_take_support.entered(),
    shown: dict.from_list([
      #(a_creature, creature_of(creature_id: taken_creature_row)),
      #(a_player, ShownPlayer(state: player_state_support.a_player())),
      #(an_object, object_of(creature_id: taken_creature_row)),
    ]),
    held_target: held,
  )
}

fn chooses(unit_id unit_id: Int) -> unit_input.Input {
  unit_input.Intended(
    intent: intent_unit.TargetChosen(chosen: ClientSetTarget(unit_id:)),
  )
}

/// The unit after it takes the client's choice of `unit_id`, and what it made.
fn after_choosing(
  unit unit: unit_state.State,
  unit_id unit_id: Int,
) -> #(Option(Int), List(out.Out)) {
  let #(after, outs) =
    unit_take_support.take(state: unit, input: chooses(unit_id:))
  #(after.held_target, outs)
}

/// The target held after the news of `unit_id`.
fn after_news(
  unit unit: unit_state.State,
  unit_id unit_id: Int,
  news news: News,
) -> Option(Int) {
  unit_take_support.with_news(
    state: unit,
    news: [PeerNews(unit_id:, news:)],
    monotonic_ms: 0,
  ).held_target
}

pub fn a_target_in_the_picture_is_held_test() -> Nil {
  use <- owned_test.run(20_000)
  assert after_choosing(unit: seeing(held: None), unit_id: a_creature)
    == #(Some(a_creature), [])
    as "a creature in the picture is held, and the unit writes nothing"
  assert after_choosing(unit: seeing(held: None), unit_id: a_player)
    == #(Some(a_player), [])
    as "a player in the picture is held"
  assert after_choosing(unit: seeing(held: None), unit_id: an_object)
    == #(Some(an_object), [])
    as "an object in the picture is held"
  assert after_choosing(unit: seeing(held: Some(a_creature)), unit_id: 0)
    == #(None, [])
    as "0 holds none"
  assert after_choosing(unit: seeing(held: None), unit_id: 0) == #(None, [])
    as "0 with none held holds none"
  let held = seeing(held: Some(a_creature))
  assert unit_take_support.take(
      state: held,
      input: chooses(unit_id: a_creature),
    )
    == #(held, [])
    as "the id already held changes nothing"
  assert after_choosing(unit: held, unit_id: a_player) == #(Some(a_player), [])
    as "a new id replaces the held one with no 0 between"
  Nil
}

pub fn a_target_not_in_the_picture_holds_none_test() -> Nil {
  use <- owned_test.run(20_000)
  assert after_choosing(unit: seeing(held: None), unit_id: not_shown)
    == #(None, [])
    as "an id the picture does not hold holds none, and the connection goes on"
  assert after_choosing(
      unit: seeing(held: Some(a_creature)),
      unit_id: not_shown,
    )
    == #(None, [])
    as "it replaces the target held before it, which the client has left"
  Nil
}

/// SetPlayerTarget 0x14055b0e0 has no check against the player's own unit, and FindUnit
/// 0x1403d90d0 finds it, so the client holds a click on its own portrait or the target-self
/// key. The picture never holds the player's own unit.
pub fn a_target_on_the_players_own_unit_is_held_test() -> Nil {
  use <- owned_test.run(20_000)
  let alive = seeing(held: None)
  assert after_choosing(unit: alive, unit_id: alive.unit_id)
    == #(Some(alive.unit_id), [])
    as "the player's own unit is held, though the picture does not show it"
  let dead =
    unit_state.State(
      ..seeing(held: None),
      life: unit_take_support.life_entering(saved: Some(0)),
    )
  assert after_choosing(unit: dead, unit_id: dead.unit_id)
    == #(Some(dead.unit_id), [])
    as "the body of a dead player is its own unit still"
  let ghost = unit_id_range.ghost_unit_id(unit_id: dead.unit_id)
  assert after_choosing(unit: dead, unit_id: ghost) == #(Some(ghost), [])
    as "the ghost, a unit of the dead player's client, is held"
  assert after_choosing(unit: alive, unit_id: ghost) == #(None, [])
    as "the ghost does not exist while the player is alive: the client sends the id and holds none"
  Nil
}

pub fn a_target_the_client_refuses_ends_the_connection_test() -> Nil {
  use <- owned_test.run(20_000)
  let picture = fn(shown) {
    unit_state.State(
      ..seeing(held: None),
      shown: dict.from_list([#(a_creature, shown)]),
    )
  }
  let refused =
    unit_take_support.take(
      state: picture(creature_of(creature_id: refused_creature_row)),
      input: chooses(unit_id: a_creature),
    )
  let assert #(
    after,
    [out.ToCharacter(character_message.UnitFailed(text:, notice: None, ..))],
  ) = refused
    as "a creature whose uiFlags have 0x4000 ends the connection with no notice"
  assert string.contains(text, "0x0185") && string.contains(text, "0x4000")
    as "the reason names the message and the bit"
  assert after.held_target == None as "and it holds none"
  let object =
    unit_take_support.take(
      state: picture(object_of(creature_id: refused_creature_row)),
      input: chooses(unit_id: a_creature),
    )
  let assert #(
    _,
    [out.ToCharacter(character_message.UnitFailed(notice: None, ..))],
  ) = object
    as "an object whose row has the bit is refused as a creature is"
  Nil
}

pub fn the_held_target_clears_when_it_dies_test() -> Nil {
  use <- owned_test.run(20_000)
  let holding = seeing(held: Some(a_creature))
  assert after_news(
      unit: holding,
      unit_id: a_creature,
      news: unit_news.Health(health: 0, dead: True),
    )
    == None
    as "health news with the dead bit and health 0 clears it"
  assert after_news(unit: holding, unit_id: a_creature, news: unit_news.Died)
    == None
    as "the Died news clears it"
  assert after_news(
      unit: seeing(held: Some(a_player)),
      unit_id: a_player,
      news: unit_news.Died,
    )
    == None
    as "a player that dies clears it as a creature does"
  assert after_news(
      unit: holding,
      unit_id: a_creature,
      news: unit_news.Health(health: 5, dead: True),
    )
    == Some(a_creature)
    as "the dead bit with health above 0 does not mark the unit dead (0x937)"
  assert after_news(
      unit: holding,
      unit_id: a_creature,
      news: unit_news.Health(health: 0, dead: False),
    )
    == Some(a_creature)
    as "health 0 without the dead bit does not either"
  let told =
    unit_take_support.with_news(
      state: holding,
      news: [
        PeerNews(
          unit_id: a_creature,
          news: unit_news.Health(health: 5, dead: True),
        ),
      ],
      monotonic_ms: 0,
    )
  let assert Ok(ShownCreature(alive:, ..)) = dict.get(told.shown, a_creature)
    as "the creature stays in the picture"
  assert alive as "the picture keeps it alive too: one rule marks a unit dead"
  assert after_news(unit: holding, unit_id: a_player, news: unit_news.Died)
    == Some(a_creature)
    as "another unit's death leaves the target"
  let dead =
    after_news(unit: holding, unit_id: a_creature, news: unit_news.Died)
  assert dead == None
  let revived =
    unit_take_support.with_news(
      state: unit_state.State(..holding, held_target: dead),
      news: [PeerNews(unit_id: a_creature, news: unit_news.CameBack)],
      monotonic_ms: 0,
    )
  assert revived.held_target == None as "a revived target stays none"
  Nil
}

pub fn the_players_own_revive_clears_the_target_test() -> Nil {
  use <- owned_test.run(20_000)
  let carried = fn(dead) {
    connection_life.carried(
      entered: seeing(held: Some(a_creature)),
      unit_settings: unit_take_support.the_unit_settings(),
      now: world_entry_support.now(),
      effects: [player_life.ToClient(player_life.OwnDeathState(dead:))],
    ).0.held_target
  }
  assert carried(False) == None as "the own revive clears the target"
  assert carried(True) == Some(a_creature)
    as "the own death keeps it: the client clears none at it"
  Nil
}

pub fn a_death_the_map_is_told_is_told_to_the_character_once_and_a_waking_is_not_test() -> Nil {
  use <- owned_test.run(20_000)
  let died_told = fn(alive) {
    let #(_, outs, _) =
      connection_life.carried(
        entered: unit_take_support.entered(),
        unit_settings: unit_take_support.the_unit_settings(),
        now: world_entry_support.now(),
        effects: [player_life.TellMap(alive:)],
      )
    list.filter(outs, fn(out) {
      case out {
        out.ToCharacter(message: character_message.Event(
          event: character_message.Died,
          ..,
        )) -> True
        _ -> False
      }
    })
    |> list.length
  }
  assert died_told(False) == 1
    as "the death is told to the character once, which stands a seated player"
  assert died_told(True) == 0 as "the coming back is not a death"
  Nil
}
