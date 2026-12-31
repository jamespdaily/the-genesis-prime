//// What the tests of the Soldier events share: events timed as the client's PathSoldierEvent
//// rows time them, with attackers the test chooses, tables whose content key holds them, and
//// `won_alone`, which works out one player's fight through an event.
////
//// ```
//// won_alone: first_ms ─▶ wave ─▶ each attacker killed in turn, the living ones striking
////                    ─▶ pause_ms ─▶ next wave ─▶ .. ─▶ time < limit_ms, damage < health
//// ```

import bots/fight_plan
import genesis_prime/data/table/id.{Creature2Id, PathSoldierEventId, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_soldier_event
import genesis_prime/data/table/spell4
import genesis_prime/data/world/soldier_event.{
  type Attacker, type Event, type Wave, Attacker, Event, Wave,
}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/platform/address/spawn_source
import genesis_prime/root/content/creature_kind as content_creature_kind
import genesis_prime/root/content/dungeon as content_dungeon
import genesis_prime/root/content/soldier_event as content_soldier_event
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/hit
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/item/gear
import genesis_prime/shared/player/zone_exit
import genesis_prime/shared/spell/spell_area
import genesis_prime/unit/spell/passed_in_value
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/dungeon_content
import support/owned_key
import support/place_support
import support/properties_support
import support/spell_tables

/// An event with the times of its client row and the server's 5 s pause after a dead wave.
pub fn event(
  tables tables: table_store.Tables,
  id id: Int,
  starter starter: Int,
  waves waves: List(Wave),
) -> Event {
  let assert Ok(row) =
    path_soldier_event.get(tables:, id: PathSoldierEventId(id))
    as "the tables hold the PathSoldierEvent row"
  Event(
    id: PathSoldierEventId(id),
    starter: Creature2Id(starter),
    pause_ms: 5000,
    first_ms: row.initial_spawn_time,
    longest_gap_ms: row.max_time_between_waves,
    limit_ms: row.max_event_time,
    waves:,
  )
}

pub fn wave(index: Int, attackers: List(Attacker)) -> Wave {
  Wave(index:, attackers:)
}

/// A level 9 attacker `x` along the x axis of the map tests' world, not the boss.
pub fn attacker(creature_id creature_id: Int, x x: Float) -> Attacker {
  Attacker(
    creature_id: Creature2Id(creature_id),
    level: 9,
    place: place_support.at(
      world_id: 3460,
      world_zone_id: 5967,
      x:,
      y: 0.0,
      z: 0.0,
    ),
    boss: False,
  )
}

/// `base` naming a new content key that holds the built dungeons, no zone exit and these
/// events, as a load's tables name its own.
pub fn tables(
  base base: table_store.Tables,
  events events: List(Event),
) -> table_store.Tables {
  let key = owned_key.new_fixture_key()
  content_dungeon.put(key:, selected: dungeon_content.records())
  zone_exit.put(key:, exits: zone_exit.none())
  content_soldier_event.put(key:, events: soldier_event.indexed(events:))
  table_store.with_content(tables: base, key:)
}

/// The six level-1 abilities `kill_count_test` measures: the name, the Spell4 whose damage
/// rows strike and how many times one cast strikes.
const abilities = [
  #("Telekinetic Strike", 32_893, 1),
  #("Zap", 41_438, 1),
  #("Crush", 42_297, 1),
  #("Kick", 58_591, 1),
  #("Paralytic Surge", 42_352, 1),
  #("Stagger", 38_781, 4),
]

/// One player's fight through an event with one ability: how long it took from the press to
/// the last kill and what the attackers did to the player, against the event's limit and the
/// player's health.
pub type Fight {
  Fight(
    ability: String,
    took_ms: Int,
    limit_ms: Int,
    damage_taken: Int,
    health: Int,
  )
}

/// Whether the player lived and was in time.
pub fn won(fight: Fight) -> Bool {
  fight.took_ms < fight.limit_ms && fight.damage_taken < fight.health
}

/// The fight of a player of `level` with no gear through the event, once for each of the six
/// abilities. The player kills one attacker at a time, pressing at the pace of
/// `fight_plan.killer`, while every attacker of the wave that still lives strikes at its
/// attack's pace. Health and shield do not come back, the shield takes no blow and nothing
/// is dodged: each leaves the player weaker than the game does.
pub fn won_alone(
  tables tables: table_store.Tables,
  content content: table_store.Key,
  event event: Event,
  level level: Int,
) -> List(Fight) {
  let areas = spell_tables.fixture_areas()
  let properties = properties_support.fresh(level:)
  let player =
    damage.attacker_of(
      properties:,
      level:,
      passed_in: passed_in_value.of_level(tables:, level:),
    )
  let assert Ok(health) =
    gear.max_health(
      tables:,
      gear: gear.of_items(tables:, items: [], level:),
      level:,
    )
    as "the level has a health"
  let attackers =
    list.map(event.waves, fn(wave) {
      list.map(wave.attackers, fn(attacker) { foe(content:, attacker:) })
    })
  use #(name, spell4_id, hits) <- list.map(abilities)
  let spell4_id = Spell4Id(spell4_id)
  let assert Ok(area) = spell_area.of_spell(areas:, spell4_id:)
    as { name <> " has damage rows" }
  let assert Ok(phase) = spell_area.phase(spell: area, phase: 0, spent: None)
    as { name <> " has a first phase" }
  let cast_damage =
    hits
    * int.sum(
      list.map(phase.damage, fn(effect) {
        float.round(damage.value(formula: effect.formula, attacker: player))
      }),
    )
  let press_ms = press_ms(tables:, areas:, name:, spell4_id: spell4_id.value)
  let #(took_ms, damage_taken) =
    list.index_fold(attackers, #(event.first_ms, 0), fn(so_far, wave, index) {
      let pause = case index {
        0 -> 0
        _ -> event.pause_ms
      }
      let #(took_ms, taken) = fought(wave:, cast_damage:, press_ms:)
      #(so_far.0 + pause + took_ms, so_far.1 + taken)
    })
  Fight(
    ability: name,
    took_ms:,
    limit_ms: event.limit_ms,
    damage_taken:,
    health:,
  )
}

/// An attacker as the fight reads it: its health and what it strikes for a second.
type Foe {
  Foe(health: Int, damage_per_second: Float)
}

fn foe(content content: table_store.Key, attacker attacker: Attacker) -> Foe {
  let assert Ok(built) =
    spawn.summoned(
      checks: content_spawn.summon_checks(content),
      summoned: spawn_source.Summoned(
        id: SpawnId(-1),
        creature_id: attacker.creature_id,
        level: Some(attacker.level),
        place: attacker.place,
      ),
    )
    as "the load's checks take the attacker"
  let kind =
    creature_kind.kind_of(
      kinds: content_creature_kind.kinds(content),
      creature2_id: attacker.creature_id.value,
    )
  // Its own attack: each blow as the load worked it out.
  let blows =
    list.map(built.combat.attack.offence.blows, fn(blow) {
      case blow.damage {
        hit.Worked(amount) -> amount
        other ->
          panic as { "a creature's blow is worked: " <> string.inspect(other) }
      }
    })
  Foe(
    health: built.max_health,
    damage_per_second: int.to_float(int.sum(blows))
      *. 1000.0
      /. int.to_float(kind.attack_interval_ms),
  )
}

/// The wave's length and what the player takes of it, killing its attackers in turn.
fn fought(
  wave wave: List(Foe),
  cast_damage cast_damage: Int,
  press_ms press_ms: Int,
) -> #(Int, Int) {
  case wave {
    [] -> #(0, 0)
    [first, ..rest] -> {
      let casts = { first.health + cast_damage - 1 } / cast_damage
      let ms = casts * press_ms
      let per_second =
        list.fold(wave, 0.0, fn(sum, foe) { sum +. foe.damage_per_second })
      let taken = float.round(per_second *. int.to_float(ms) /. 1000.0)
      let #(later_ms, later) = fought(wave: rest, cast_damage:, press_ms:)
      #(ms + later_ms, taken + later)
    }
  }
}

/// The time from one press of the ability to the next, as a bot presses it.
fn press_ms(
  tables tables: table_store.Tables,
  areas areas: spell_area.Areas,
  name name: String,
  spell4_id spell4_id: Int,
) -> Int {
  let assert Ok(row) = spell4.get(tables:, id: Spell4Id(spell4_id))
    as { name <> " has a Spell4 row" }
  let assert Ok(press) =
    fight_plan.killer(
      bag: [#(0, row.spell4_base_id_base_spell)],
      rows: fight_plan.Rows(
        plans: spell_tables.fixture_plans(),
        areas:,
        aggro_range_metres: 10.0,
      ),
    )
    as { name <> " is a press a bot makes" }
  press.wait_ms
}
