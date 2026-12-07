//// The window of a tradeskill trainer: the tradeskills it lists, and the check that a learn
//// comes from an open window that lists the tradeskill.
////
//// - **The client opens its own window** when the player clicks a unit marked with kind 43
////   (`0x1403a71f0`), and lists the unit's tradeskills itself (`Unit:GetTrainerTradeskills`,
////   `0x14065efc0`). The server answers the click with nothing and holds what the window lists,
////   so a learn (0x0857) can be judged: the client's sender of a learn
////   (`CraftingLib.LearnTradeskill`) names no unit and tests no trainer, so the gate is the
////   server's own (`opcode.0x857`).
//// - **The list** follows the value of the unit's Creature2 `tradeSkillIdTrainer`: 0 lists
////   nothing, -1 lists the Tradeskill rows with neither the hobby nor the learned-at-once flag in
////   the table's row order, and a positive value lists that one tradeskill, whatever its flags.
////   The client reads no value below -1 (no row of the tables holds one), so the server lists
////   nothing for one, a marked guess; a positive value with no Tradeskill row lists nothing.
//// - **The window stays** after a learn: the client sends its own close (0x07EA {0, 0x65}) after
////   each Learn and Swap (`TradeskillTrainer.lua`), and the server does not close it.

import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/table/id.{type TradeskillId, TradeskillId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill
import gleam/list
import gleam/option.{type Option, None, Some}

/// The window a character holds open: the unit it is open on and what it lists, in the order
/// the client's window shows it.
pub type Opened {
  Opened(unit_id: Int, listed: List(TradeskillId))
}

/// Why a learn is not taken from the window the character holds.
pub type NotTaken {
  /// The character holds no trainer window.
  NoTrainerWindow
  /// The window does not list the tradeskill.
  NotListed
}

/// The tradeskills a trainer lists, for the value of its Creature2 row's `tradeSkillIdTrainer`
/// (`0x14065efc0`).
pub fn listed(
  tables tables: table_store.Tables,
  trainer_column trainer_column: Int,
) -> List(TradeskillId) {
  case trainer_column {
    0 -> []
    -1 ->
      tradeskill.all(tables)
      |> list.filter(fn(row) { tradeskill_book.trainable(row:) })
      |> list.map(tradeskill.id)
    one if one > 0 ->
      case tradeskill.get(tables:, id: TradeskillId(one)) {
        Ok(row) -> [tradeskill.id(row)]
        Error(Nil) -> []
      }
    _ -> []
  }
}

/// Whether a learn of `learn` is taken from the window `opened`.
pub fn admits(
  opened opened: Option(Opened),
  learn learn: TradeskillId,
) -> Result(Nil, NotTaken) {
  case opened {
    None -> Error(NoTrainerWindow)
    Some(Opened(listed:, ..)) ->
      case list.contains(listed, learn) {
        True -> Ok(Nil)
        False -> Error(NotListed)
      }
  }
}

/// The words a refused learn is logged with.
pub fn refusal_words(reason reason: NotTaken) -> tradeskill_book.RefusalWords {
  case reason {
    NoTrainerWindow ->
      tradeskill_book.RefusalWords(
        key: "tradeskill learn: no trainer window",
        text: "the character holds no tradeskill trainer window",
      )
    NotListed ->
      tradeskill_book.RefusalWords(
        key: "tradeskill learn: not listed",
        text: "the open trainer window does not list it",
      )
  }
}
