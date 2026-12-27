//// Which dungeons hold a boss with a kit of its own, which effect rows each kit spell is
//// cast without and which children it starts, so the coverage measure shows what a boss fight
//// still leaves out.
////
//// ```
//// MatchingGameMap worlds of a dungeon match type ─┐
//// boss_ability rows ──▶ the bosses with a kit     ├─▶ dungeons with such a boss spawned
//// spawn rows        ──▶ the world each stands in ─┘
//// each kit spell ──▶ creature_attack.left_out(BossKit) ──▶ the rows its cast goes without
////              └──▶ creature_attack.proxies(BossKit) ──▶ the children it starts, and the
////                   Proxy rows it starts nothing by
//// ```
////
//// - **The dungeons** are the worlds a MatchingGameMap row names under a MatchingGameType of
////   match type 1, 10 or 14, which together name the seven. The client's names for the
////   numbers are not read.
//// - **No count of bosses.** The client names no list of a dungeon's bosses, so the bosses
////   with a kit are listed and not measured against one.

import genesis_prime/data/table/loader/store
import genesis_prime/data/table/matching_game_map
import genesis_prime/data/table/matching_game_type
import genesis_prime/root/content/boss_ability as content_boss_ability
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/shared/creature/boss_ability
import genesis_prime/shared/creature/creature_attack
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/spell/spell_plan
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import pog
import tools/coverage/creature_set_reach
import tools/coverage/play_row

/// The match types of a dungeon's queues (`MatchingGameType.matchTypeEnum`).
const dungeon_match_types = [1, 10, 14]

/// The row of the measure for the play database.
pub fn measure(
  tables tables: store.Tables,
  pool pool: play_row.Pool,
) -> String {
  play_row.report(
    pool:,
    what: "boss fight",
    reads: "read the boss_ability table and the spawns",
    tables: "boss_ability and spawn tables",
    row: fn(db) { row(db:, tables:) },
  )
}

fn row(
  db db: pog.Connection,
  tables tables: store.Tables,
) -> Result(String, pog.QueryError) {
  use kits <- result.map(content_boss_ability.rows(db))
  case content_spawn.rows(db) {
    Error(failure) ->
      "The boss fight coverage needs the spawn table: "
      <> content_spawn.describe_failure(failure)
    Ok(spawns) -> report(tables:, kits:, spawns:)
  }
}

/// The lines of the measure for these kits and stored spawns.
pub fn report(
  tables tables: store.Tables,
  kits kits: List(boss_ability.Row),
  spawns spawns: List(spawn.Row),
) -> String {
  let bosses = boss_ability.creature_ids(rows: kits) |> list.sort(int.compare)
  let worlds = dungeon_worlds(tables:)
  let with_kit =
    list.filter_map(worlds, fn(world) {
      let stand =
        list.filter(bosses, fn(boss) {
          list.any(spawns, fn(row) {
            row.creature_id == boss && row.world_id == world
          })
        })
      case stand {
        [] -> Error(Nil)
        _ -> Ok(#(world, stand))
      }
    })
  let sources = spell_plan.sources_of(tables:)
  let spells =
    list.map(kits, fn(kit) { kit.spell4_id })
    |> list.unique
    |> list.sort(int.compare)
    |> list.map(fn(spell4_id) {
      #(
        spell4_id,
        creature_attack.left_out(
          sources:,
          spell4_id:,
          reading: creature_attack.BossKit(casts: []),
        ),
      )
    })
  let #(whole, short) = list.partition(spells, fn(spell) { spell.1 == [] })
  let children =
    list.flat_map(spells, child_lines(tables:, sources:, kits:, spell: _))
  string.join(
    list.flatten([
      [
        "Boss fights (a boss's kit is its boss_ability rows):",
        "- dungeons with a boss that has a kit: "
          <> int.to_string(list.length(with_kit))
          <> " of "
          <> int.to_string(list.length(worlds)),
      ],
      list.map(with_kit, fn(dungeon) {
        "- world "
        <> int.to_string(dungeon.0)
        <> ": Creature2 "
        <> creature_set_reach.numbers(dungeon.1)
      }),
      list.map(short, fn(spell) {
        "- Spell4 "
        <> int.to_string(spell.0)
        <> " is cast without "
        <> int.to_string(list.length(spell.1))
        <> " effect rows: "
        <> creature_set_reach.numbers(spell.1)
      }),
      children,
      [
        "- kit spells cast with every row: "
        <> int.to_string(list.length(whole)),
      ],
    ]),
    "\n",
  )
}

/// The lines of one kit spell's children, by the reading of the boss that casts it: the spells
/// it starts and the Proxy rows it starts none by. No line for a spell with no Proxy row, or
/// one the load refuses.
fn child_lines(
  tables tables: store.Tables,
  sources sources: spell_plan.Sources,
  kits kits: List(boss_ability.Row),
  spell spell: #(Int, List(Int)),
) -> List(String) {
  let spell4_id = spell.0
  let proxies =
    list.find(kits, fn(kit) { kit.spell4_id == spell4_id })
    |> result.try(fn(kit) {
      creature_attack.proxies(
        tables:,
        sources:,
        spell4_id:,
        reading: boss_ability.reading_of(
          rows: kits,
          creature_id: kit.creature_id,
        ),
      )
      |> result.replace_error(Nil)
    })
  let #(started, left) = result.unwrap(proxies, #([], []))
  let line = fn(verb, ids) {
    case ids {
      [] -> []
      _ -> [
        "- Spell4 "
        <> int.to_string(spell4_id)
        <> verb
        <> creature_set_reach.numbers(ids),
      ]
    }
  }
  list.append(
    line(
      " starts Spell4 ",
      list.map(started, fn(proxy) { proxy.spell4_id }) |> list.unique,
    ),
    line(" starts no child of rows ", left),
  )
}

/// The worlds of the dungeons, in order.
fn dungeon_worlds(tables tables: store.Tables) -> List(Int) {
  matching_game_map.all(tables)
  |> list.filter(fn(map) {
    case
      matching_game_type.get(
        tables:,
        id: matching_game_map.matching_game_type_id(map),
      )
    {
      Ok(found) -> list.contains(dungeon_match_types, found.match_type_enum)
      Error(Nil) -> False
    }
  })
  |> list.map(fn(map) { map.world_id })
  |> list.unique
  |> list.sort(int.compare)
}
