//// The creature set the server gives a creature, as the content load checks it: the
//// 18-bit value a creature's 0x262 carries as `field_20` and the client's TargetGroup
//// type 9 tests (`TargetGroup.type.9`, `opcode.0x262.unit_fields`). The client keeps no
//// table of sets, so which creature has which value is the server's own choice, marked
//// in each row's source.
////
//// ```
//// creature_set rows (genesis_prime/root/content/creature_set) ─▶ select(rows, tables)
////   a row of a Creature2 id the client does not hold      ─▶ Refusal
////   a set of 0, or of 19 bits or more                     ─▶ Refusal
////   a set no type 9 word of the client's TargetGroup has  ─▶ Refusal
////   a creature named in two rows                          ─▶ Refusal for each row
////   otherwise ─▶ Sets ─▶ value_of(sets, creature2 id)
////                        a spawn's start (spawn.started_in) and the kill credit
//// ```
////
//// - **The value** is what the client compares with each non-zero word of a type 9 group
////   (`TargetGroupContainsUnit` `0x1403b4a20`), so a unit with no row carries 0, which no
////   group holds.
//// - **A set no word holds** is one no group can ever test, so a row that gives it is a
////   mistake and is refused, as a value the 18 bits cannot hold is.

import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowId}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/target_group
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// The table's name in a refusal and in the log.
pub const table = "creature_set"

/// The 18 bits of the 0x262's `field_20`: the number of values it holds.
const values_in_18_bits = 262_144

/// A row of the creature_set table: a Creature2 id and the set value the server gives it.
pub type Row {
  Row(creature_id: Int, set_id: Int)
}

/// The set value of each creature that has one, by Creature2 id.
pub type Sets {
  Sets(by_creature: Dict(Int, Int))
}

/// No creature has a set value.
pub fn none() -> Sets {
  Sets(by_creature: dict.new())
}

/// The sets of the rows, or every row the load refuses: a Creature2 id the client's table
/// does not hold, a set of 0 or of 19 bits or more, a set no type 9 word holds, or a
/// creature named in more than one row.
pub fn select(
  rows rows: List(Row),
  tables tables: table_store.Tables,
) -> Result(Sets, List(Refusal)) {
  let words = target_group.set_words(tables)
  let refused =
    list.filter_map(rows, fn(row) {
      refusal_of(row:, rows:, tables:, words:)
      |> result.map(fn(rule) {
        Refusal(table:, row: RowId(row.creature_id), rule:)
      })
    })
  case refused {
    [] -> Ok(taken(rows:))
    refusals -> Error(refusals)
  }
}

/// The sets of the rows `select` takes, leaving out the ones it refuses.
pub fn taken_of(
  rows rows: List(Row),
  tables tables: table_store.Tables,
) -> Sets {
  let words = target_group.set_words(tables)
  taken(
    rows: list.filter(rows, fn(row) {
      result.is_error(refusal_of(row:, rows:, tables:, words:))
    }),
  )
}

fn taken(rows rows: List(Row)) -> Sets {
  Sets(
    by_creature: dict.from_list(
      list.map(rows, fn(row) { #(row.creature_id, row.set_id) }),
    ),
  )
}

/// The first rule the row breaks, or `Error(Nil)` for a row the load takes.
fn refusal_of(
  row row: Row,
  rows rows: List(Row),
  tables tables: table_store.Tables,
  words words: Set(Int),
) -> Result(String, Nil) {
  case creature2.get(tables:, id: Creature2Id(row.creature_id)) {
    Error(Nil) -> Ok("the client's Creature2 table has no such creature")
    Ok(..) ->
      case row.set_id {
        0 ->
          Ok(
            "a set of 0 is the value of a unit with no set, which no group holds",
          )
        set_id if set_id >= values_in_18_bits ->
          Ok(
            "the set "
            <> int.to_string(set_id)
            <> " does not fit the 18 bits of the 0x262's field_20",
          )
        set_id ->
          case set.contains(words, set_id) {
            False ->
              Ok(
                "no type 9 word of the client's TargetGroup table is "
                <> int.to_string(set_id)
                <> ", so no group can test it",
              )
            True ->
              case
                list.count(rows, fn(other) {
                  other.creature_id == row.creature_id
                })
              {
                1 -> Error(Nil)
                _ ->
                  Ok(
                    "the creature is named in more than one row, and neither is the one the table means",
                  )
              }
          }
      }
  }
}

/// The set value of a creature, or 0 for one without a row: a unit of value 0 is in no
/// type 9 group.
pub fn value_of(sets sets: Sets, creature2_id creature2_id: Int) -> Int {
  dict.get(sets.by_creature, creature2_id) |> result.unwrap(or: 0)
}
