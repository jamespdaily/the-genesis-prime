//// The crafting recipes a character has learned: the rule that decides a learn, and the
//// 0x085F that tells the client of a new one.
////
//// ```
//// learn(known, tables, schematic) ─▶ NoRow          the table has no row: the client would ignore the message
////                                  ─▶ AlreadyKnown  the set holds it: no frame
////                                  ─▶ Learned(0x85F's fields)  the store is asked, then the set and the frame follow
//// taught(known, tables, recipes) ─▶ the set with the new ones, a 0x85F for each, the ids with no row
//// judged(tables, stored) ─▶ the set the character enters with, and the ids that lost their row
//// learned_by_the_client(tables, measured) ─▶ the recipes the client adds for itself at those tiers
//// ```
////
//// - **The set** is the TradeskillSchematic2 ids the character learned, kept as the store holds them
////   (character_schematic) and added to once the store has saved them.
//// - **A recipe is told when the set lacks it, whether or not the store held it**: the client's
////   learned list holds what the login list (0x856) names, what it learns for itself and what a
////   0x085F told it in this login, so a recipe the set lacks is one the client lacks
////   (`opcode.0x85f`, 0x1405e4cd0). The set holds those the client learns for itself
////   (`learned_by_the_client`, derived from the book and never stored: the login at each record,
////   a 0x0860 tier change in `0x1405e52f0`), the ones the entry loaded and the ones told. A recipe
////   the set holds is told nothing, and the client's list appends with no check for a duplicate
////   (0x140003460), so a second frame would double its entry.
//// - **The frame** is 0x085F with the row's tradeSkillId, the recipe and the centre of its
////   circle (`discovery.floats`): the client reads the two floats back for a discoverable variant
////   and uses the row's vectorX and vectorY for any other recipe (`opcode.0x85f.floats`).

import genesis_prime/character/tradeskill/discovery
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/schematic_learned.{
  type SchematicLearned, SchematicLearned,
}
import genesis_prime/data/table/id.{TradeskillSchematic2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// What a learn of one recipe comes to.
pub type Learn {
  /// The character does not hold the recipe and the table has a row for it: the store is asked
  /// to save it, and the client is told `message` (0x085F) once the store answers.
  Learned(message: SchematicLearned)
  /// The set holds the recipe: nothing changes and the client is told nothing, because the set
  /// holds only recipes this login told the client or the entry loaded.
  AlreadyKnown
  /// The table has no row for the recipe, which the client ignores.
  NoRow
}

/// The stored ids judged against the table at entry: the set the character keeps and the ids
/// whose row is gone, which the entry warns of once.
pub type Judged {
  Judged(known: Set(Int), dropped: List(Int))
}

/// What teaching a list of recipes comes to: the set with the ones it lacked, the 0x085F of each of
/// those in order, and the ids the table has no row for.
pub type Taught {
  Taught(known: Set(Int), told: List(SchematicLearned), dropped: List(Int))
}

/// What a learn of `schematic` comes to for a character that holds `known`.
pub fn learn(
  known known: Set(Int),
  tables tables: table_store.Tables,
  schematic schematic: Int,
  places places: discovery.Places,
) -> Learn {
  case
    tradeskill_schematic2.get(tables:, id: TradeskillSchematic2Id(schematic))
  {
    Error(Nil) -> NoRow
    Ok(row) ->
      case set.contains(known, schematic) {
        True -> AlreadyKnown
        False -> {
          let #(x, y) = discovery.floats(places:, schematic: row)
          Learned(message: SchematicLearned(
            tradeskill_id: row.trade_skill_id,
            tradeskill_schematic2_id: schematic,
            centre_x: float32.to_bits(x),
            centre_y: float32.to_bits(y),
          ))
        }
      }
  }
}

/// What teaching `recipes` in order comes to for a character that holds `known`: a recipe is
/// told once, however often the list names it.
pub fn taught(
  known known: Set(Int),
  tables tables: table_store.Tables,
  recipes recipes: List(Int),
  places places: discovery.Places,
) -> Taught {
  let so_far =
    list.fold(
      recipes,
      Taught(known:, told: [], dropped: []),
      fn(so_far, schematic) {
        case learn(known: so_far.known, tables:, schematic:, places:) {
          Learned(message:) ->
            Taught(..so_far, known: set.insert(so_far.known, schematic), told: [
              message,
              ..so_far.told
            ])
          AlreadyKnown -> so_far
          NoRow -> Taught(..so_far, dropped: [schematic, ..so_far.dropped])
        }
      },
    )
  Taught(
    ..so_far,
    told: list.reverse(so_far.told),
    dropped: list.reverse(so_far.dropped),
  )
}

/// The TradeskillSchematic2 ids the messages name, in their order.
pub fn ids(messages messages: List(SchematicLearned)) -> List(Int) {
  list.map(messages, fn(message) { message.tradeskill_schematic2_id })
}

/// The recipes as a log names them: "the recipe 374", "the recipes 374, 982".
pub fn named(recipes recipes: List(Int)) -> String {
  let numbers = string.join(list.map(recipes, int.to_string), ", ")
  case recipes {
    [_] -> "the recipe " <> numbers
    [] | [_, _, ..] -> "the recipes " <> numbers
  }
}

/// The sentence every path that drops recipes the table has no row for ends its warning with.
pub fn dropped_text(dropped dropped: List(Int)) -> String {
  "the TradeskillSchematic2 table has no row for the recipes "
  <> string.join(list.map(dropped, int.to_string), ", ")
  <> ", which were dropped"
}

/// The set a character enters with, from the ids its rows hold: an id with no
/// TradeskillSchematic2 row now is left out and named in `dropped`, as the client skips such an
/// id in its login list (0x1405e4cd0).
pub fn judged(
  tables tables: table_store.Tables,
  stored stored: List(Int),
) -> Judged {
  let #(kept, dropped) =
    list.partition(stored, fn(schematic) {
      tradeskill_schematic2.get(tables:, id: TradeskillSchematic2Id(schematic))
      |> result.is_ok
    })
  Judged(known: set.from_list(kept), dropped:)
}

/// The TradeskillSchematic2 ids the client learns for itself, given the tier it measures for each
/// tradeskill (`measured`, by tradeskill id): every row with flags bit 0 whose tier is at most the
/// measured tier of its tradeskill, and none of a tradeskill `measured` lacks (`0x1405e4cd0.auto_learn`
/// at the login, `0x1405e52f0` at a 0x0860; flags bit 0 is `TradeskillSchematic2.flags.0.counts`).
pub fn learned_by_the_client(
  tables tables: table_store.Tables,
  measured measured: Dict(Int, Int),
) -> Set(Int) {
  tradeskill_schematic2.all(tables)
  |> list.filter(fn(row) {
    case int.bitwise_and(row.flags, 1), dict.get(measured, row.trade_skill_id) {
      1, Ok(tier) -> row.tier <= tier
      _, _ -> False
    }
  })
  |> list.map(fn(row) { row.id })
  |> set.from_list
}

/// 0x085F for a recipe learned.
pub fn frame(message message: SchematicLearned) -> Frame {
  Frame(
    message_id: schematic_learned.message_id,
    body: bit_stream.must(message, schematic_learned.encode),
  )
}

/// What the server leaves undone about learned recipes.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Crafting recipes",
      missing: "a GiveSchematic row (Spell4Effects type 38) of a spell no item casts, or of a child spell of an item's: an objective's or an ability's cast leaves it unread, and the recipe is not taught",
    ),
    gap.Entry(
      area: "Crafting recipes",
      missing: "the tradeskill tier and profession a recipe requires: a learn of a recipe reads neither the character's tradeskill book nor its tier, so no recipe is refused for either",
    ),
  ]
}
