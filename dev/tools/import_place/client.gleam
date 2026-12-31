//// The facts of one place out of the client's tables, read with the server's own
//// readers, and what only the command can read: names, floors, props and sightings.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2Id, MatchingGameMapId, MatchingGameTypeId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/map_zone
import genesis_prime/data/table/map_zone_world_join
import genesis_prime/data/table/matching_game_map
import genesis_prime/data/table/matching_game_type
import genesis_prime/data/table/public_event_objective
import genesis_prime/data/table/world_location2
import genesis_prime/data/world/start_place
import genesis_prime/data/world/target_group
import genesis_prime/shared/creature/boss_ability
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/faction_level
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option}
import gleam/result
import gleam/set.{type Set}
import tools/import_place/facts.{type Facts, type Sighting, Facts}
import tools/import_place/grade
import tools/import_place/place_file.{type Event, type Place, type Point, Point}
import tools/jabbithole_location
import tools/retail_giver_spawn
import tools/retail_zone_match

/// What the client's tables do not say.
pub type Reads {
  Reads(
    /// The English text of a localized text id.
    text: fn(Int) -> String,
    floors: fn(Float, Float) -> List(Float),
    prop_at: fn(Int, Point) -> Option(String),
    stands_at: fn(Int) -> List(#(Int, Point)),
    sightings: fn(String) -> List(Sighting),
    /// The creatures of the `creature_kind` rows, which the spell check reads.
    kind_creature_ids: Set(Int),
    /// The creatures a person names on the command line.
    named: List(Int),
  )
}

/// The sightings on the maps of the world, by plain name.
pub fn sightings(
  tables: table_store.Tables,
  world_id: Int,
  pages: List(jabbithole_location.Page),
  text: fn(Int) -> String,
) -> Dict(String, List(Sighting)) {
  grade.sightings_by_name(pages:, maps: maps(tables, world_id, text))
}

/// The names of the client's maps of the world.
pub fn maps(
  tables: table_store.Tables,
  world_id: Int,
  text: fn(Int) -> String,
) -> Set(String) {
  let names =
    list.map(map_zone.all(tables), fn(row) {
      #(row.id, text(row.localized_text_id_name))
    })
    |> dict.from_list
  let joins =
    list.map(map_zone_world_join.all(tables), fn(row) {
      #(row.map_zone_id, row.world_id)
    })
  retail_giver_spawn.map_worlds_of(map_names: names, joins:)
  |> dict.filter(fn(_, worlds) { set.contains(worlds, world_id) })
  |> dict.keys
  |> set.from_list
}

/// The facts of a place and its event.
pub fn facts(
  tables tables: table_store.Tables,
  place place: Place,
  event event: Event,
  reads reads: Reads,
) -> Facts {
  let creatures =
    list.flatten([
      list.filter_map(place.stands, fn(one) {
        option.to_result(one.creature_id, Nil)
      }),
      list.map(place.doors, fn(one) { one.creature_id }),
      list.filter_map(place.entrances, fn(one) {
        option.to_result(one.creature_id, Nil)
      }),
      list.filter_map(place.encounters, fn(one) {
        option.to_result(one.creature_id, Nil)
      }),
      reads.named,
    ])
  let worlds =
    set.from_list(
      list.flatten([
        [place.world_id],
        list.map(place.entrances, fn(one) { one.world_id }),
        list.flat_map(reads.named, fn(id) {
          list.map(reads.stands_at(id), fn(one) { one.0 })
        }),
      ]),
    )
  let levels = faction_level.build(tables:)
  let sources = spell_plan.sources_of(tables:)
  Facts(
    creatures: creature_facts(tables, reads.text, list.unique(creatures)),
    locations: world_location2.all(tables)
      |> list.filter(fn(row) { set.contains(worlds, row.world_id) })
      |> list.map(fn(row) {
        #(
          row.id,
          facts.Location(
            id: row.id,
            world_id: row.world_id,
            at: Point(row.position0, row.position1, row.position2),
            radius: row.radius,
            area_id: row.world_zone_id,
          ),
        )
      })
      |> dict.from_list,
    world_id: place.world_id,
    objectives: objectives(tables, event.id),
    finder_maps: finder_maps(tables, place.finder_map_ids),
    floors: reads.floors,
    prop_at: reads.prop_at,
    stands_at: reads.stands_at,
    sightings: reads.sightings,
    cannot_attack: fn(faction) {
      list.filter([start_place.exile, start_place.dominion], fn(player) {
        !faction_level.attackable_by(levels:, player:, unit: faction)
      })
    },
    spell_refusals: fn(rows) {
      boss_ability.refusals(
        rows:,
        kind_creature_ids: reads.kind_creature_ids,
        tables:,
        sources:,
      )
    },
  )
}

/// The Creature2 rows the client holds of the ids, each with the name `text` gives.
pub fn creature_facts(
  tables: table_store.Tables,
  text: fn(Int) -> String,
  ids: List(Int),
) -> Dict(Int, facts.Creature) {
  let looks = spawn.looks(tables:)
  list.filter_map(ids, fn(id) {
    use row <- result.map(creature2.get(tables:, id: Creature2Id(id)))
    #(
      id,
      facts.Creature(
        id:,
        name: retail_zone_match.without_plural_marks(text(
          row.localized_text_id_name,
        )),
        display_info_id: spawn.first_display(
          looks:,
          group: row.creature2_display_group_id,
        )
          |> result.unwrap(0),
        outfit_info_id: spawn.first_outfit(
          looks:,
          group: row.creature2_outfit_group_id,
        )
          |> result.unwrap(0),
        faction_id: row.faction_id,
        entity_type: spawn.paired_unit_type(creature: row),
        activates: list.any(
          [
            row.spell4_id_activate00,
            row.spell4_id_activate01,
            row.spell4_id_activate02,
            row.spell4_id_activate03,
          ],
          fn(spell) { spell != 0 },
        ),
      ),
    )
  })
  |> dict.from_list
}

fn objectives(
  tables: table_store.Tables,
  event_id: Int,
) -> List(facts.Objective) {
  public_event_objective.all(tables)
  |> list.filter(fn(row) { row.public_event_id == event_id })
  |> list.map(fn(row) {
    facts.Objective(
      id: row.id,
      type_number: row.public_event_objective_type_enum,
      count: row.count,
      failure_time_ms: row.failure_time_ms,
      medal_points: row.medal_point_value,
      group: target_group.listed_creatures(tables:, group: row.object_id),
      location_id: row.world_location2_id,
    )
  })
}

fn finder_maps(
  tables: table_store.Tables,
  ids: List(Int),
) -> Dict(Int, facts.FinderMap) {
  list.filter_map(ids, fn(id) {
    use map <- result.try(matching_game_map.get(
      tables:,
      id: MatchingGameMapId(id),
    ))
    use kind <- result.map(matching_game_type.get(
      tables:,
      id: MatchingGameTypeId(map.matching_game_type_id),
    ))
    #(id, facts.FinderMap(id, map.world_id, kind.match_type_enum))
  })
  |> dict.from_list
}
