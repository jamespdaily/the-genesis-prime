//// The five energy shards of Wilderrun for the tests: the goal they count for, the places
//// the world database of this server stores for them and a player beside them. Expected
//// values come from these places.
//// - Quest2 7759 "Tresayne's Late Arrival": objective slot 0 is QuestObjective 14247 (press
////   Creature2 58866), slot 1 is 18016 (type 32, count 5, no reward pane, "Jump through
////   [58900]") and slot 2 is 18011 (type 14, hidden, TargetGroup 8911, count 3).
//// - Creature2 58900 "Eldan Energy Shard": no activate spell and no quest link; its
////   visibility prerequisite 28688 names quest 7759 slot 1 as open (type 43, comparison 1).
//// - The five places are this server's stored spawns of 58900 (`priv/places/wilderrun.sql`).

import genesis_prime/character/quest/standing_creature
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/touch_goal.{type TouchGoal, TouchGoal}
import genesis_prime/root/content/standing_creature as content_standing_creature
import genesis_prime/shared/combat/rating
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/unit/copy
import genesis_prime/unit/movement/movement
import genesis_prime/unit/player/copies
import genesis_prime/unit/sight/shown
import genesis_prime/unit/state as unit_state
import gleam/dict
import gleam/list
import gleam/option.{None}
import gleam/set
import shared/creature/spawn_support
import support/content_support
import support/place_support
import support/portal_support
import support/quest_support

pub const quest = 7759

/// The shard goal's index among the quest's objectives, and its QuestObjective id.
pub const slot = 1

pub const objective = 18_016

/// The hidden goal of the capacitors, slot 2.
pub const capacitors_slot = 2

pub const shard = 58_900

pub const charger = 58_866

pub const capacitor = 58_867

/// The stored shards' places, as x, y and z in World 22, zone 2076.
pub const stored = [
  #(1430.952, -685.33, -3471.563),
  #(1430.952, -685.33, -3457.456),
  #(1444.369, -685.33, -3475.922),
  #(1444.369, -685.31, -3453.097),
  #(1452.66, -685.33, -3464.51),
]

/// The touch goals of quest 7759.
pub fn goals() -> List(TouchGoal) {
  [
    TouchGoal(
      creature_id: Creature2Id(shard),
      quest_id: quest,
      index: slot,
      objective_id: objective,
    ),
  ]
}

/// The standing_creature rows the database of these migrations holds.
pub fn standing_rows(database database: String) -> List(standing_creature.Row) {
  let assert Ok(rows) =
    content_standing_creature.rows(content_support.connect(database:))
    as "the load's query runs"
  rows
}

/// The shards the load starts from this server's stored places and rows, over these
/// tables.
pub fn started(
  database database: String,
  tables tables: table_store.Tables,
) -> List(creature_spawn.Spawn) {
  let assert Ok(standing) =
    standing_creature.select(rows: standing_rows(database:), tables:)
    as "the load takes every row"
  let selection =
    spawn.select_routed(
      rows: list.filter(content_support.stored_spawns(database:), fn(row) {
        row.creature_id == shard
      }),
      tables:,
      kills: set.new(),
      formulas: rating.formulas(tables:),
      kinds: spawn_support.kinds(),
      factions: creature_faction.none(),
      sets: creature_set.none(),
      vendor_creatures: set.new(),
      standing_creatures: standing,
      bound_of: spawn.no_bound,
      grounds: dict.new(),
    )
  spawn_support.started_spawns(selection)
}

/// A place of World 22, zone 2076.
pub fn at(x x: Float, y y: Float, z z: Float) -> Place {
  place_support.at(world_id: 22, world_zone_id: 2076, x:, y:, z:)
}

/// The place of the first stored shard moved by these metres.
pub fn beside(dx dx: Float, dz dz: Float) -> Place {
  let assert [#(x, y, z), ..] = stored as "five shards are stored"
  at(x: x +. dx, y:, z: z +. dz)
}

/// A ready level 40 player at `place` who holds quest 7759 with the charger pressed and
/// this many shards counted, and is shown the creature `creature` as unit 70 at the first
/// stored shard.
pub fn player(
  place place: Place,
  counted counted: Int,
  creature creature: Int,
) -> unit_state.State {
  let player = portal_support.player(level: 40)
  let view =
    quest_support.view_of([
      quest_support.active(
        quest_id: quest,
        state: 1,
        placeholder: 0,
        tracked: False,
        done_mask: case counted >= 5 {
          True -> 3
          False -> 1
        },
        progress: [1, counted, 0],
      ),
    ])
  let assert [#(x, y, z), ..] = stored as "five shards are stored"
  unit_state.State(
    ..player,
    movement: movement.placed(state: player.movement, place:),
    copies: copies.Copies(
      ..player.copies,
      quests: copy.Quests(view:, held_buttons: set.new()),
    ),
    shown: dict.from_list([
      #(
        70,
        shown.ShownCreature(
          spawn_id: SpawnId(700),
          creature_id: Creature2Id(creature),
          faction_id: 219,
          checklist_index: 0,
          path: creature_path.Standing(at: at(x:, y:, z:)),
          life: 4,
          alive: True,
          hit_radius: 1.0,
          attackable: creature_combat.Attackable(exile: False, dominion: False),
          hostile_to: creature_combat.Hostile(exile: False, dominion: False),
          in_combat: False,
          held: [],
          unit_states: [],
          face: None,
          faced_yaw: None,
          area_pickable: True,
        ),
      ),
    ]),
  )
}
