//// What a character's join tells the map to hide (`genesis_prime/character/world_entry`
//// `loaded`, `genesis_prime/shared/quest/visibility` `hidden_at_entry`). Expected values come
//// from these places (`table_rows -- Prerequisite 19 41795 41803`):
//// - Prerequisite 19: type 250 (the base faction) equal to 167, the Exiles
////   (Faction2 167; 166 is the Dominion, the faction of a Dominion character's row in
////   CharacterCreation). It fails for a Dominion character and passes for an Exile.
//// - Prerequisite 41803: an OR of type 43 on quests 10527 and 10532, objective 3: it
////   fails for a character whose quest log holds neither quest open.
//// - Prerequisite 41795: type 15 (under the spell 85562), comparison 2 (not under): it
////   passes for a character that is under no cast, which is every character at its
////   entry, so it is not in the join's hidden set.
//// - Prerequisite 15881, the visibility of Creature2 39904: it shows the unit of a list
////   place once quest 7898's goal 0, or 8042's, counts that place, and until goal 1 does.
//// - World 3460's index is the first three: the Creature2 rows of the world's started
////   spawns name 19 (the EXILE mount displays 74781 to 74784), 41803 (the Start Arrow
////   73707) and 41795 (the hologram 73619).

import character/world_entry_support
import genesis_prime/character/world_entry
import genesis_prime/data/table/id.{PrerequisiteId}
import genesis_prime/map/message as map_message
import genesis_prime/platform/store/store.{type QuestRow}
import genesis_prime/shared/quest/visibility
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}
import shared/quest/prerequisite_support
import support/character_tables
import support/quest_support
import tools/owned_test

/// World 3460's visibility prerequisites, each once, in id order.
fn world_3460_index() -> dict.Dict(Int, List(visibility.Gate)) {
  dict.from_list([
    #(
      3460,
      list.map([19, 41_795, 41_803], fn(number) {
        visibility.of_no_unit(prerequisite_support.from_client(number:))
      }),
    ),
  ])
}

/// The numbers of the prerequisites the join tells the map to hide, for a
/// character of the faction (Faction2 id) with an empty quest log.
fn join_hidden(faction faction: Int) -> Set(Int) {
  join_hidden_by(faction:, index: world_3460_index())
}

/// The same when the content load holds this index of visibility prerequisites.
fn join_hidden_by(
  faction faction: Int,
  index index: dict.Dict(Int, List(visibility.Gate)),
) -> Set(Int) {
  join_hidden_saved_at(faction:, index:, saved_health: None)
}

/// The same for a character whose last save kept this health (None: no save).
fn join_hidden_saved_at(
  faction faction: Int,
  index index: dict.Dict(Int, List(visibility.Gate)),
  saved_health saved_health: Option(Int),
) -> Set(Int) {
  join_keys(faction:, index:, saved_health:, quests: [])
  |> set.map(fn(found) { found.prerequisite_id.value })
}

/// The sight keys the join tells the map to hide, for a character who saved these quests.
fn join_keys(
  faction faction: Int,
  index index: dict.Dict(Int, List(visibility.Gate)),
  saved_health saved_health: Option(Int),
  quests quests: List(QuestRow),
) -> Set(visibility.SightKey) {
  let tables = character_tables.shared()
  let #(_state, loaded) =
    world_entry_support.loaded_seeing(
      tables:,
      character: world_entry_support.character(class: 1, faction:, level: 3),
      items: [],
      saved_health:,
      saved_experience: None,
      quests:,
      visibility: index,
    )
  let assert world_entry.Join(effects:, ..) = loaded
    as "the play of a character with a saved place joins its map"
  let asked =
    list.filter_map(effects, fn(effect) {
      case effect {
        world_entry.AskMap(message: map_message.Join(hidden:, ..), ..) ->
          Ok(hidden)
        world_entry.AskMap(..)
        | world_entry.AskStore(..)
        | world_entry.AskCopy(..)
        | world_entry.AskHome(..)
        | world_entry.Send(..)
        | world_entry.Warn(..) -> Error(Nil)
      }
    })
  let assert [hidden] = asked
    as "the join asks the map once, and the ask names what to hide"
  hidden
}

/// A planted prerequisite of type 15 (`TargetOfLiveCast`), comparison 1, which passes
/// only while a live cast of the Spell4 has the unit as a target.
const needs_a_cast = 900_002

pub fn a_unit_whose_visibility_prerequisite_needs_a_cast_the_player_is_not_casting_is_not_written_at_join_test() -> Nil {
  use <- owned_test.run(60_000)
  let index =
    dict.from_list([
      #(3460, [
        visibility.of_no_unit(
          prerequisite_support.single(id: needs_a_cast, condition: #(
            15,
            1,
            0,
            46_073,
          )),
        ),
      ]),
    ])
  assert join_hidden_by(faction: 167, index:) == set.from_list([needs_a_cast])
    as "Prerequisite.prerequisiteTypeId.15, comparison 1: it passes only while a live cast of Spell4 46073 has the unit as a target, and a player entering the world casts nothing, so the join names it hidden and its units are not written"
}

pub fn the_join_names_the_hidden_set_by_faction_test() -> Nil {
  use <- owned_test.run(60_000)
  assert join_hidden(faction: 167) == set.from_list([41_803])
    as "an Exile with no quest in World 3460 fails 41803 (neither quest open) and is under no cast, so it passes 41795 and 19 (the Exiles)"
  assert join_hidden(faction: 166) == set.from_list([19, 41_803])
    as "a Dominion character with no quest fails 19 (the base faction is not 167) as well as 41803"
}

/// A planted prerequisite of type 73 (`VitalCurrent`) on vital 1, Health, comparison 4
/// (at least), value 11: it passes while the unit's current health is 11 or more.
const needs_eleven_health = 900_003

pub fn a_unit_whose_visibility_prerequisite_reads_health_is_hidden_from_a_player_entering_below_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let index =
    dict.from_list([
      #(3460, [
        visibility.of_no_unit(
          prerequisite_support.single(id: needs_eleven_health, condition: #(
            73,
            4,
            1,
            11,
          )),
        ),
      ]),
    ])
  assert join_hidden_saved_at(faction: 167, index:, saved_health: Some(10))
    == set.from_list([needs_eleven_health])
    as "Prerequisite.prerequisiteTypeId.73 compares the current health, cut to a whole number, with the value: a player whose last save kept 10 health enters at 10 (player_life.entering), which is below 11, so the join names it hidden"
  assert join_hidden_saved_at(faction: 167, index:, saved_health: Some(0))
    == set.from_list([needs_eleven_health])
    as "a player saved dead enters at 0 health, below 11"
  assert join_hidden_saved_at(faction: 167, index:, saved_health: None)
    == set.new()
    as "a player with no save enters at its maximum health, the Base Health of CreatureLevel row 3, which is above 11, so the unit is shown"
}

pub fn a_relog_with_a_marker_counted_shows_the_explosive_of_that_place_alone_test() -> Nil {
  use <- owned_test.run(60_000)
  let explosive = prerequisite_support.from_client(number: 15_881)
  let keys =
    list.map([0, 1, 2, 3], visibility.ListPlace(PrerequisiteId(15_881), _))
  let index =
    dict.from_list([#(3460, [visibility.Gate(prerequisite: explosive, keys:)])])
  // Quest 7898 accepted, goal 0 counting the marker at place 2 and goal 1 nothing.
  let saved =
    quest_support.active(
      quest_id: 7898,
      state: 1,
      placeholder: 0,
      tracked: False,
      done_mask: 0,
      progress: [0b100, 0],
    )
  assert join_keys(faction: 166, index:, saved_health: None, quests: [saved])
    == set.from_list(
      list.map([0, 1, 3], visibility.ListPlace(PrerequisiteId(15_881), _)),
    )
    as "the saved mask alone shows place 2, as at the step that counted it"
}
