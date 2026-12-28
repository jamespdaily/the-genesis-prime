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
import support/decor_entry_support
import support/routed_message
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

/// The messages whose rule, or whose store answer, reads the units of the picture, so each is
/// carried it.
const read_the_picture = [
  // A trade's offer and commit are refused with no partner in the picture
  // (genesis_prime/character/trade/trade `beside_partner`).
  "trade_item_add", "trade_money_set", "trade_commit",
  // Their store answer changes what is held, and the quests then count the units that stand
  // at a place (genesis_prime/character/item/holding_step `items_left`).
  "item_auction_cancel", "commodity_order_cancel", "housing_plug_update",
]

/// Every message the character takes after its unit carries the player's own facts, and the
/// units of its picture exactly when its route names them.
pub fn every_message_after_the_unit_carries_the_facts_its_route_names_test() {
  use <- owned_test.run(60_000)
  let entered = a_unit_that_sees_an_object()
  let own = unit_state.own_facts_of(entered:)
  list.each(routed_message.bodies(), fn(sample) {
    let #(message, body) = sample
    let assert Ok(route) =
      list.find(client_request.after_unit, fn(route) {
        route.message_id == message.id
      })
      as { message.name <> " has a route" }
    let assert Ok(intent) = intent.for_character(message_id: message.id, body:)
      as { message.name <> " is the character's" }
    let facts = forwarded_facts(entered:, intent:)
    let seen = case list.contains(route.reads, client_request.PictureFact) {
      True -> [20]
      False -> []
    }
    assert #(message.name, dict.keys(facts.units)) == #(message.name, seen)
    assert unit_facts.Facts(..facts, units: own.units) == own as message.name
  })
  let carried =
    list.filter_map(routed_message.bodies(), fn(sample) {
      let #(message, body) = sample
      let assert Ok(intent) =
        intent.for_character(message_id: message.id, body:)
        as { message.name <> " is the character's" }
      case dict.keys(forwarded_facts(entered:, intent:).units) {
        [20] -> Ok(message.name)
        _ -> Error(Nil)
      }
    })
  list.each(read_the_picture, fn(name) {
    assert list.contains(carried, name) as { name <> " carries the picture" }
  })
}
