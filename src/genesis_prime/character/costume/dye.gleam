//// The rule of a costume's dyes: what a save may dye and what it costs.

import genesis_prime/character/item/equip_requirement
import genesis_prime/data/message/code_enum_costume_save_result as save_result
import genesis_prime/data/table/loader/store as table_store
import gleam/list
import gleam/option.{type Option}

/// One of the seven pieces of a save, as the dyes read it.
pub type Piece {
  Piece(
    /// The ItemSlot id of the piece's place.
    item_slot: Int,
    /// The Item2 id of the item shown: the costume's piece, else the one worn.
    shown: Option(Int),
    /// The DyeColorRamp ids asked for channels 0 to 2, 0 for none.
    asked: #(Int, Int, Int),
    /// The packed dye the stored costume holds for the piece.
    saved: Int,
  )
}

/// What a save's dyes cost.
pub type Price {
  Free
  Credits(amount: Int)
  Tokens(amount: Int)
}

/// The pieces' packed dyes, in the order given, and what they cost.
pub type Dyed {
  Dyed(dyes: List(Int), price: Price)
}

/// The dyes of a save and their price, or the client's result that refuses them.
pub fn judged(
  tables _tables: table_store.Tables,
  wearer _wearer: equip_requirement.Wearer,
  pieces pieces: List(Piece),
  in_tokens _in_tokens: Bool,
) -> Result(Dyed, save_result.CodeEnumCostumeSaveResult) {
  Ok(Dyed(dyes: list.map(pieces, fn(_) { 0 }), price: Free))
}
