//// A faction's level toward another, 0 to 10, as the client works it out
//// (GetFactionLevelTo `0x140787760`), and whether that level is Hostile
//// (FactionDispositionFromLevel `0x140787830`: 0 to 2 Hostile, 3 to 7 Neutral, 8 to
//// 10 Friendly).
////
//// ```
//// Faction2 and Faction2Relationship ─▶ build ─▶ Levels(parents, levels)
//// Levels, a faction, another         ─▶ level / hostile / disposition (Hostile, Neutral, Friendly)
//// ```
////
//// - **The lineage** of a faction is the faction and its parents, nearest first
////   (`0x140717560`). A faction with no parent, a parent that is 0 and a parent
////   already met end it, so a cycle cannot loop.
//// - **The level** is the first relationship found, for the other faction and then each
////   of its parents, between it and this faction or, failing that, any of this
////   faction's parents in turn; with none, 10 when the other is this faction and 5
////   otherwise. A relationship is filed under both orders, as the client files it.
//// - **A held reputation** comes first (`level_with`): a standing the player holds over the
////   other faction or its nearest parent that has one makes the level by the client's
////   ladder (`of_reputation`), and no relationship is read.
//// - **Built once**, when the tables load (genesis_prime/root/table_loader/derivation), for the
////   rules that read a faction's level per request (genesis_prime/character/quest/communicator);
////   `build` is the same walk's input for a reader that has the tables and no load
////   (genesis_prime/shared/creature/spawn).

import genesis_prime/data/table/faction2
import genesis_prime/data/table/faction2_relationship
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/creature/creature_combat
import gleam/dict.{type Dict}
import gleam/list
import gleam/result

/// Each faction's parent and the level of each pair of factions that has a relationship.
pub opaque type Levels {
  Levels(parents: Dict(Int, Int), levels: Dict(#(Int, Int), Int))
}

/// The highest level the client calls Hostile (FactionDispositionFromLevel `0x140787830`,
/// `world_data.creature_disposition`).
const highest_hostile_level = 2

/// The highest level the client calls Neutral (FactionDispositionFromLevel `0x140787830`).
const highest_neutral_level = 7

/// The key of the levels in the tables' store.
const levels_key: table_store.DerivedKey(Levels) =
  table_store.DerivedKey("FactionLevels")

/// The levels as a value the tables' load builds once, under the tables' key.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: levels_key, build: fn(tables) {
    Ok(build(tables:))
  })
}

/// The levels the load built, for rules that ask per request.
pub fn of(tables tables: table_store.Tables) -> Levels {
  table_store.derived(tables:, key: levels_key)
}

/// The levels worked out from the Faction2 and Faction2Relationship rows of the tables.
pub fn build(tables tables: table_store.Tables) -> Levels {
  Levels(
    parents: list.fold(faction2.all(tables), dict.new(), fn(found, faction) {
      dict.insert(found, faction.id, faction.faction2_id_parent)
    }),
    levels: list.fold(
      faction2_relationship.all(tables),
      dict.new(),
      fn(found, relationship) {
        found
        |> dict.insert(
          #(relationship.faction_id0, relationship.faction_id1),
          relationship.faction_level,
        )
        |> dict.insert(
          #(relationship.faction_id1, relationship.faction_id0),
          relationship.faction_level,
        )
      },
    ),
  )
}

/// A faction and its parents, nearest first: the chain the client walks.
fn lineage(levels levels: Levels, faction faction: Int) -> List(Int) {
  lineage_loop(levels:, faction:, met: [])
}

fn lineage_loop(
  levels levels: Levels,
  faction faction: Int,
  met met: List(Int),
) -> List(Int) {
  case faction == 0 || list.contains(met, faction) {
    True -> list.reverse(met)
    False ->
      lineage_loop(
        levels:,
        faction: dict.get(levels.parents, faction) |> result.unwrap(0),
        met: [faction, ..met],
      )
  }
}

/// A faction's level, 0 to 10, toward another (GetFactionLevelTo `0x140787760`, the
/// reputation a player's faction may carry aside): for the other faction and then each
/// of its parents, the first relationship it has with this faction or, failing that,
/// with any of this faction's parents in turn; with none, 10 when the other is this
/// faction and 5 otherwise.
pub fn level(levels levels: Levels, from this: Int, to other: Int) -> Int {
  let own = lineage(levels:, faction: this)
  let found =
    list.find_map(lineage(levels:, faction: other), fn(candidate) {
      list.find_map(own, fn(relative) {
        dict.get(levels.levels, #(relative, candidate))
      })
    })
  case found {
    Ok(level) -> level
    Error(Nil) ->
      case this == other {
        True -> 10
        False -> 5
      }
  }
}

/// The level a held reputation makes (ReputationToLevel `0x1407a2a00`): 32000 and above is 10,
/// then 16000, 8000, 4000 and 2000 give 9 to 6 from their bound up; above -2000 is 5, above
/// -4000 is 4, above -8000 is 3, above -16000 is 2, above -32000 is 1 and anything else 0.
pub fn of_reputation(reputation reputation: Float) -> Int {
  let rows = [
    #(32_000.0, 10, True),
    #(16_000.0, 9, True),
    #(8000.0, 8, True),
    #(4000.0, 7, True),
    #(2000.0, 6, True),
    #(-2000.0, 5, False),
    #(-4000.0, 4, False),
    #(-8000.0, 3, False),
    #(-16_000.0, 2, False),
    #(-32_000.0, 1, False),
  ]
  rows
  |> list.find_map(fn(row) {
    let #(bound, level, inclusive) = row
    case reputation >. bound || { inclusive && reputation == bound } {
      True -> Ok(level)
      False -> Error(Nil)
    }
  })
  |> result.unwrap(0)
}

/// The standing a faction with no held standing starts at toward this faction (FactionStandingTo
/// `0x140787690`): the threshold of the level the relationships give (`level`), 0 for a faction
/// with no Faction2 row, which the client has no entry for. The same level makes the accept check's
/// reading of a character with no standing (`level_with`).
pub fn start_standing(
  levels levels: Levels,
  from this: Int,
  to other: Int,
) -> Float {
  case dict.has_key(levels.parents, other) {
    False -> 0.0
    True -> threshold(level: level(levels:, from: this, to: other))
  }
}

/// The standing a level starts at (ReputationLevelThreshold `0x1407a2950`): levels 0 to 4 are
/// -32000, -16000, -8000, -4000 and -2000, 5 is 0, 6 to 10 are 2000, 4000, 8000, 16000 and 32000,
/// and any other level 0.
fn threshold(level level: Int) -> Float {
  case level {
    0 -> -32_000.0
    1 -> -16_000.0
    2 -> -8000.0
    3 -> -4000.0
    4 -> -2000.0
    6 -> 2000.0
    7 -> 4000.0
    8 -> 8000.0
    9 -> 16_000.0
    10 -> 32_000.0
    _ -> 0.0
  }
}

/// `level` with the player's held reputation read first (GetFactionLevelTo `0x140787760`): the
/// first standing `held` answers over the other faction and then each of its parents gives the
/// level; with none, `level`.
pub fn level_with(
  levels levels: Levels,
  held held: fn(Int) -> Result(Float, Nil),
  from this: Int,
  to other: Int,
) -> Int {
  case list.find_map(lineage(levels:, faction: other), held) {
    Ok(reputation) -> of_reputation(reputation:)
    Error(Nil) -> level(levels:, from: this, to: other)
  }
}

/// Whether the player's faction is Hostile to the other, the level read with the player's
/// held standings first (`level_with`).
pub fn hostile_with(
  levels levels: Levels,
  held held: fn(Int) -> Result(Float, Nil),
  from this: Int,
  to other: Int,
) -> Bool {
  disposition_of_level(level: level_with(levels:, held:, from: this, to: other))
  == Hostile
}

/// Whether a faction is Hostile toward another: its level is 0 to 2.
pub fn hostile(levels levels: Levels, from this: Int, to other: Int) -> Bool {
  disposition(levels:, from: this, to: other) == Hostile
}

/// How a unit's faction sees another's, from the level (FactionDispositionFromLevel
/// `0x140787830`).
pub type Disposition {
  Hostile
  Neutral
  Friendly
}

/// The disposition a level reads as (FactionDispositionFromLevel `0x140787830`): 0 to 2
/// Hostile, 3 to 7 Neutral, 8 to 10 Friendly.
pub fn disposition_of_level(level level: Int) -> Disposition {
  case level <= highest_hostile_level, level <= highest_neutral_level {
    True, _ -> Hostile
    False, True -> Neutral
    False, False -> Friendly
  }
}

/// The disposition of a faction toward another: its level's reading.
pub fn disposition(
  levels levels: Levels,
  from this: Int,
  to other: Int,
) -> Disposition {
  disposition_of_level(level: level(levels:, from: this, to: other))
}

/// The Exile and Dominion player factions, children of faction 165
/// (`0x140787760`).
pub const exile_faction = 167

pub const dominion_faction = 166

/// Whether a unit of the faction is Friendly to the player's faction: its level is 8 to 10
/// (`0x140787830`), and a Friendly target is refused an
/// attack (`0x1403ad540`).
pub fn friendly_to(
  levels levels: Levels,
  player player: Int,
  unit unit: Int,
) -> Bool {
  disposition(levels:, from: player, to: unit) == Friendly
}

/// Whether a player of the faction may attack a unit of the other faction: the unit is not
/// Friendly to it (`0x1403ad540`: a Friendly target is refused, a Hostile or a Neutral one is
/// not).
pub fn attackable_by(
  levels levels: Levels,
  player player: Int,
  unit unit: Int,
) -> Bool {
  !friendly_to(levels:, player:, unit:)
}

/// Whether a player of either faction may attack a unit of the faction: a unit Friendly to
/// both player factions has no player to strike it (`attackable_by`).
pub fn attackable_by_either(levels levels: Levels, unit unit: Int) -> Bool {
  attackable_by(levels:, player: exile_faction, unit:)
  || attackable_by(levels:, player: dominion_faction, unit:)
}

/// Which player factions a unit of the faction fights on sight: its level toward the
/// player's faction is Hostile, 0 to 2 (`world_data.creature_disposition`).
pub fn hostile_to_players(
  levels levels: Levels,
  faction_id faction_id: Int,
) -> creature_combat.Hostile {
  creature_combat.Hostile(
    exile: hostile(levels:, from: exile_faction, to: faction_id),
    dominion: hostile(levels:, from: dominion_faction, to: faction_id),
  )
}
