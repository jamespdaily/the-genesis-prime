//// The creatures and objects a player's unit stands among, as a place-counted objective
//// reads them: the unit as the client's group test reads it, its checklist index and where
//// it stands.
////
//// ```
//// the facts ─▶ of_facts ─▶ the Creature2-backed units, in unit id order
//// a unit and its place ─▶ at ─▶ Standing
//// ```

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Faction2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group.{type Unit, Unit}
import genesis_prime/shared/unit/unit_facts.{
  type Facts, AnotherPlayer, Creature, Object,
}
import gleam/dict
import gleam/int
import gleam/list
import gleam/result

/// A creature or object the picture shows, as a place counts it: the unit as the
/// client's group test reads it, its checklist index, where it stands and its display's hit
/// radius.
pub type Standing {
  Standing(
    unit: Unit,
    checklist_index: Int,
    world_id: Int,
    x: Float,
    z: Float,
    hit_radius: Float,
  )
}

/// The units of the facts, which hold where each stands already, in unit id
/// order: the creatures and objects with a Creature2 row in the tables.
pub fn of_facts(
  tables tables: table_store.Tables,
  facts facts: Facts,
) -> List(Standing) {
  dict.to_list(facts.units)
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
  |> list.filter_map(fn(entry) {
    case entry.1 {
      Creature(talkable:) | Object(talkable:) ->
        creature2.get(tables, talkable.creature_id)
        |> result.map(fn(row) {
          at(
            unit: Unit(
              creature_id: talkable.creature_id,
              faction_id: Faction2Id(talkable.faction_id),
              unit_race_id: creature2.unit_race_id(row),
              // A talkable unit keeps no creature set, so it carries 0 and no TargetGroup of
              // type 9 holds it (genesis_prime/shared/creature/creature_set).
              set_id: 0,
            ),
            checklist_index: talkable.checklist_index,
            place: talkable.place,
            hit_radius: talkable.hit_radius,
          )
        })
      AnotherPlayer(..) -> Error(Nil)
    }
  })
}

/// A unit standing at `place`, as a place counts it.
pub fn at(
  unit unit: Unit,
  checklist_index checklist_index: Int,
  place place: Place,
  hit_radius hit_radius: Float,
) -> Standing {
  Standing(
    unit:,
    checklist_index:,
    world_id: start_place.world_id(place),
    x: start_place.x(place),
    z: start_place.z(place),
    hit_radius:,
  )
}
