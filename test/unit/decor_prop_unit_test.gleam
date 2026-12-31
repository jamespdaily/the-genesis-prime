//// What a unit does with its plot's building and with a use of its own decor's prop, and the
//// facts it forwards with a message of the character. Expected values come from these places.
//// - `opcode.0x262.plug`: the plot's building is a unit of type 15.
//// - `0x1403d9590`: the client removes a unit on 0x0355, so a unit whose picture holds the
////   building writes it one when the map says it is gone.
//// - A use of any prop counts for no objective, since the picture does not hold a prop's
////   owner; only a residence's owner is on its map. For one's own prop it is a marked guess:
////   quests 9732, 9772, 10459 and 10460 (texts 623391, 631199, 735351, 735385) ask for a use
////   "on different housing sky plots".
//// - `opcode.0x4e6`: the client reports each prop of a plot by itself, up to 1,000 of them, so
////   a report that carried the picture would copy it once for each prop.

import character/world_entry_support
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/connection/intent
import genesis_prime/data/message/client_request
import genesis_prime/data/message/housing_decor_asked
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/quest/objective_event.{SpawnedUnit}
import genesis_prime/shared/unit/unit_facts
import genesis_prime/shared/unit/unit_frame
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/out
import genesis_prime/unit/player/forward
import genesis_prime/unit/sight/shown
import genesis_prime/unit/sight/viewers
import genesis_prime/unit/spell/casting
import genesis_prime/unit/start.{Placement}
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/list
import gleam/option.{Some}
import support/decor_entry_support
import support/routed_message
import tools/message_schema
import tools/owned_test

pub fn a_building_that_goes_is_told_to_the_client_that_saw_it_test() {
  use <- owned_test.run(20_000)
  let #(start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 1)
  let building =
    static_object.plug_create(
      plug: static_object.Plug(world_socket_id: 1159, world_id: 3281),
      unit_id: 900,
      server_time_estimate_start: 0,
    )
  let unit_settings = world_entry_support.unit_settings()
  let assert Ok(unit) =
    unit_entry.start(
      start:,
      placement: Placement(..placement, buildings: [building]),
      unit_settings:,
    )
    as "the tables hold the level's rows"
  let #(entered, _) =
    unit_entry.begin(
      state: unit,
      from: start.character,
      block: [],
      unit_settings:,
      now: world_entry_support.now(),
    )
  let #(_, outs) =
    viewers.map_sent(
      entered:,
      unit_settings:,
      now: step.Now(monotonic_ms: 4000, filetime: 0),
      notice: map_message.ObjectsUnseen(unit_ids: [900]),
    )
  assert list.contains(
    outs,
    out.Write(unit_frame.unit_removed_frame(unit_id: 900)),
  )
}

/// A static object of the picture under this spawn id.
fn object(spawn_id spawn_id: Int) -> shown.Shown {
  shown.ShownObject(
    spawn_id: SpawnId(spawn_id),
    creature_id: Creature2Id(65_812),
    faction_id: 219,
    checklist_index: 0,
    place: world_entry_support.skyplot_place(),
    hit_radius: 0.5,
    hostile_to: creature_combat.Hostile(exile: False, dominion: False),
  )
}

pub fn a_use_of_an_own_prop_counts_for_no_objective_test() {
  use <- owned_test.run(5000)
  // A prop is the map's run-only object, a spawn of the tables is stored.
  assert casting.spawned_unit(shown: object(spawn_id: -1), unit_id: 20)
    == Error(Nil)
    as "a prop, here the player's own"
  assert casting.spawned_unit(shown: object(spawn_id: 21), unit_id: 20)
    == Ok(SpawnedUnit(unit_id: 20, spawn_id: SpawnId(21)))
    as "a stored object"
}

/// A unit of a level 1 warrior whose picture holds one object, unit 20.
fn a_unit_that_sees_an_object() -> unit_state.State {
  let #(start, placement) =
    world_entry_support.start_inputs(class_id: 4, level: 1)
  let assert Ok(unit) =
    unit_entry.start(
      start:,
      placement:,
      unit_settings: world_entry_support.unit_settings(),
    )
    as "the tables hold the level's rows"
  unit_state.State(..unit, shown: dict.from_list([#(20, object(spawn_id: -1))]))
}

/// The facts the unit forwards to the character with this intent.
fn forwarded_facts(
  entered entered: unit_state.State,
  intent intent: intent_character.Intent,
) -> unit_facts.Facts {
  let assert #(
    _,
    [out.ToCharacter(message: character_message.Forwarded(facts:, ..))],
  ) =
    forward.forwarded(
      entered:,
      tables: world_entry_support.unit_settings().tables,
      now: world_entry_support.now(),
      seq: 1,
      intent:,
    )
    as "one message for the character"
  facts
}

pub fn the_props_report_carries_the_players_own_facts_alone_test() {
  use <- owned_test.run(20_000)
  let entered = a_unit_that_sees_an_object()
  let report =
    decor_entry_support.prop_report(
      realm: 1,
      residence_id: 1,
      decor_id: 1,
      info: 49,
      state: 0,
    )
  assert forwarded_facts(
      entered:,
      intent: intent_character.AfterUnit(
        client_request.HousingDecor(
          asked: housing_decor_asked.HousingDecorPropReport(message: report),
        ),
      ),
    )
    == unit_state.own_facts_of(entered:)
  assert dict.keys(
      forwarded_facts(entered:, intent: intent_character.LootVacuum).units,
    )
    == [20]
    as "an intent whose rule reads the units"
}

/// Every message the character takes after its unit carries the player's own facts and the units
/// of its picture, but the prop's report alone: a rule sent no picture finds no partner, vendor
/// or quest place, and refuses what it should take.
pub fn every_message_after_the_unit_but_the_props_report_carries_the_picture_test() {
  use <- owned_test.run(60_000)
  let entered = a_unit_that_sees_an_object()
  let own = unit_state.own_facts_of(entered:)
  let bare =
    list.filter(routed_message.bodies(), fn(sample) {
      let #(message, _) = sample
      option.map(message.route, fn(route) { route.process })
      == Some(message_schema.CharacterProcess)
    })
    |> list.filter_map(fn(sample) {
      let #(message, body) = sample
      let assert Ok(intent) =
        intent.for_character(message_id: message.id, body:)
        as { message.name <> " is the character's" }
      let facts = forwarded_facts(entered:, intent:)
      assert unit_facts.Facts(..facts, units: own.units) == own as message.name
      case dict.keys(facts.units) {
        [20] -> Error(Nil)
        _ -> Ok(message.name)
      }
    })
  assert bare == ["housing_decor_prop_report"]
}
