//// The experience a development command adds to a character's active path. A pure function of
//// the tables, the path and the totals held: the totals after the gain and the active path's new
//// total, which is what the client is sent (0x1AA), or the reason nothing was added.
////
//// ```text
//// !pathxp N -> add(tables, path, held, N) -> Added(held', total) | AddedNothing(reason)
////                                               |
////                       state.path_experience = held', 0x1AA(total)
//// ```
////
//// - `opcode.0x1aa` (handler `0x14056e610`): the message carries the new total of the current
////   path, not the gain; the client derives the level from it, so none is sent.
//// - `opcode.0x6bc`, `PlayerPathLib.PlayerPathType`: the four totals are in path order, 0
////   Soldier, 1 Settler, 2 Scientist, 3 Explorer.
//// - `PathLevel.pathXP`: the level of a total is the last row of the path whose pathXP is at
////   most the total, never above 30. A path has 30 rows (level 1 at 0, level 30 at 49,470).
//// - The store keeps a total in a column that holds 0 to 2^31-1 (migration 0076's named
////   checks), and the handler works on ints, so the rule caps a total at 2,147,483,647. The
////   driver wraps a value past 2^63, so the database cannot be the cap.
//// - Two rules are the server's own guesses, marked so: a gain at path level 30 adds nothing,
////   and a gain that starts below level 30 and ends above it is added whole. The client shows
////   the same level at any total from 49,470 up, and stopping at 49,470 would make the cap at
////   2,147,483,647 unreachable. What retail did with the surplus is not in the client.

import genesis_prime/data/kind/path_kind
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_level
import genesis_prime/platform/store/store.{type PathExperience, PathExperience}
import gleam/int
import gleam/list

/// The highest level of a path: the client reads no level above it (`PathLevel.pathLevel`).
pub const highest_level = 30

/// The largest total a path holds: the column's own limit, 2^31-1.
const largest_total = 2_147_483_647

/// What a gain makes of the character's path totals.
pub type Gain {
  /// The totals after the gain, and the active path's new total.
  Added(path_experience: PathExperience, total: Int)
  /// The gain changed nothing.
  AddedNothing(reason: Nothing)
}

/// Why a gain changed nothing.
pub type Nothing {
  /// The amount is 0 or less.
  AmountIsNotPositive
  /// The path is at its highest level (a server guess, marked in the module's doc).
  PathIsAtItsHighestLevel
  /// The path is none of the client's four (`PlayerPathLib.PlayerPathType`).
  PathIsNotOneOfTheFour
}

/// The level the path's `total` reaches: the last PathLevel row of the path whose pathXP is at
/// most the total, from 1, never above 30.
pub fn level_of(
  tables tables: table_store.Tables,
  path path: Int,
  total total: Int,
) -> Int {
  let kind = path_kind.kind_of(number: path)
  path_level.all(tables)
  |> list.filter(fn(row) {
    path_kind.of_level(row) == kind && row.path_xp <= total
  })
  |> list.fold(1, fn(level, row) { int.max(level, row.path_level) })
  |> int.min(highest_level)
}

/// The totals with `amount` added to the active `path`'s, and that path's new total. Nothing is
/// added when the amount is not above 0, when the path is at level 30, or when the path is none
/// of the client's four.
pub fn add(
  tables tables: table_store.Tables,
  path path: Int,
  held held: PathExperience,
  amount amount: Int,
) -> Gain {
  case path_kind.kind_of(number: path) {
    path_kind.Soldier ->
      raised(tables:, path:, before: held.soldier, amount:, set: fn(total) {
        PathExperience(..held, soldier: total)
      })
    path_kind.Settler ->
      raised(tables:, path:, before: held.settler, amount:, set: fn(total) {
        PathExperience(..held, settler: total)
      })
    path_kind.Scientist ->
      raised(tables:, path:, before: held.scientist, amount:, set: fn(total) {
        PathExperience(..held, scientist: total)
      })
    path_kind.Explorer ->
      raised(tables:, path:, before: held.explorer, amount:, set: fn(total) {
        PathExperience(..held, explorer: total)
      })
    path_kind.Unread(_) -> AddedNothing(reason: PathIsNotOneOfTheFour)
  }
}

/// The gain on one of the four paths, whose total is `before`; `set` puts a total in the field of
/// that path.
fn raised(
  tables tables: table_store.Tables,
  path path: Int,
  before before: Int,
  amount amount: Int,
  set set: fn(Int) -> PathExperience,
) -> Gain {
  case amount > 0, level_of(tables:, path:, total: before) >= highest_level {
    False, _ -> AddedNothing(reason: AmountIsNotPositive)
    True, True -> AddedNothing(reason: PathIsAtItsHighestLevel)
    True, False -> {
      let total = int.min(before + amount, largest_total)
      Added(path_experience: set(total), total:)
    }
  }
}

/// The load's check that each path has the PathLevel row of its level 30, which the cap reads,
/// so a client without one fails the server's start. The rows' ids run in path, then level
/// order from 6 (path 0, level 1), so the level 30 row of path 0 is 35, of path 1 is 65, of
/// path 2 is 95 and of path 3 is 125.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "the server's path gain",
      column: "PathLevel id of a path's level 30",
      to_table: "PathLevel",
      missing: fn(tables) {
        [
          #(path_kind.Soldier, 35),
          #(path_kind.Settler, 65),
          #(path_kind.Scientist, 95),
          #(path_kind.Explorer, 125),
        ]
        |> list.filter_map(fn(level_30) {
          let #(kind, id) = level_30
          case
            list.any(path_level.all(tables), fn(row) {
              path_kind.of_level(row) == kind && row.path_level == highest_level
            })
          {
            True -> Error(Nil)
            False -> Ok(id)
          }
        })
      },
    ),
  ]
}
