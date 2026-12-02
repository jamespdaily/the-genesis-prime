//// The crafting recipes a character has learned: the rule that decides a learn, and the
//// 0x085F that tells the client of a new one.
////
//// ```
//// learn(known, tables, schematic) ─▶ NoRow          the table has no row: the client would ignore the message
////                                  ─▶ AlreadyKnown  the set holds it: no frame
////                                  ─▶ Learned(0x85F's fields)  the store is asked, then the set and the frame follow
//// judged(tables, stored) ─▶ the set the character enters with, and the ids that lost their row
//// ```
////
//// - **The set** is the TradeskillSchematic2 ids the character learned, kept as the store holds them
////   (character_schematic) and added to once the store has saved them.
//// - **A recipe is told when the set lacks it, whether or not the store held it**: the client's
////   learned list holds only what a 0x085F told it in this login, because the server sends no login
////   list (0x856), so a recipe the set lacks is one the client lacks (`opcode.0x85f`, 0x1405e4cd0).
////   A recipe the set holds is told nothing: the set holds only recipes this login told the client
////   or the entry loaded, and the client's list appends with no check for a duplicate
////   (0x140003460), so a second frame would double its entry.
//// - **The frame** is 0x085F with the row's tradeSkillId, the recipe and the row's vectorX and
////   vectorY: the client's own Lua documentation of a schematic names them its position on the
////   crafting map, and the table holds non-zero values on the 507 variant rows and 0.0 on the
////   base rows. The client's reader of the two floats was not traced; they stay open in the
////   schema (`opcode.0x85f`, 0x1403b6760).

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
import gleam/list
import gleam/result
import gleam/set.{type Set}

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

/// What a learn of `schematic` comes to for a character that holds `known`.
pub fn learn(
  known known: Set(Int),
  tables tables: table_store.Tables,
  schematic schematic: Int,
) -> Learn {
  case
    tradeskill_schematic2.get(tables:, id: TradeskillSchematic2Id(schematic))
  {
    Error(Nil) -> NoRow
    Ok(row) ->
      case set.contains(known, schematic) {
        True -> AlreadyKnown
        False ->
          Learned(message: SchematicLearned(
            tradeskill_id: row.trade_skill_id,
            tradeskill_schematic2_id: schematic,
            field_3: float32.to_bits(row.vector_x),
            field_4: float32.to_bits(row.vector_y),
          ))
      }
  }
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
      missing: "the client's login list of learned recipes (0x856): a recipe learned in an earlier login is not shown in the client's tradeskill window until the list is sent",
    ),
    gap.Entry(
      area: "Crafting recipes",
      missing: "what the client does with the two floats of the learned-recipe message (0x85F): the server writes the schematic row's vectorX and vectorY, and no reader of the floats was traced",
    ),
    gap.Entry(
      area: "Crafting recipes",
      missing: "a GiveSchematic row (Spell4Effects type 38) of a spell no item casts, or of a child spell of an item's: an objective's or an ability's cast leaves it unread, and the recipe is not taught",
    ),
    gap.Entry(
      area: "Crafting recipes",
      missing: "the tradeskill tier and profession a recipe requires: the server holds no tradeskill progress, so no recipe is refused for either",
    ),
  ]
}
