//// The rule of a costume's dyes: what a save may dye and what it costs.
////
//// ```
//// for each channel of each piece
////   asked 0 ─────────────────────────▶ no dye, free
////   asked the saved dye ─────────────▶ kept, free, whatever else changed
////   else the ramp has a row,
////        the shown item's display holds the channel ─▶ 8 InvalidDye
////        the dye is unlocked ───────────────────────▶ 9 DyeNotUnlocked
////        paid: the channel's price, free on a weapon
//// ```
////
//// - **A channel's price** (`0x14070c8c0`) is its base (GameFormula 602: dataint0, dataint01
////   and dataint02 by channel) times the slot's factor (GameFormula 1326) times the ramp's
////   costMultiplier times GameFormula 602's datafloat0 to the power (level + datafloat01) /
////   datafloat02, in 32-bit floats, rounded up, at least 1. The client's power and the server's
////   can differ in the last bit, so a price can differ by 1 credit: the server charges its own.
//// - **What the client pays for** (`0x14073faf0`): the channels whose ramp differs from the
////   saved costume's, whether or not the slot is shown; in service tokens a save costs
////   GameFormula 1176's dataint0 when its price in credits is not 0.
//// - **The packed dye** (`0x14073f5c0`): 0 for none, else a set top bit and the three ramps'
////   rampIndex in 10 bits each, channel 0 lowest.

import genesis_prime/character/item/equip_requirement
import genesis_prime/data/message/code_enum_costume_save_result as save_result
import genesis_prime/data/message/float32
import genesis_prime/data/table/dye_color_ramp.{type DyeColorRamp}
import genesis_prime/data/table/game_formula.{type GameFormula}
import genesis_prime/data/table/id.{DyeColorRampId, GameFormulaId}
import genesis_prime/data/table/item_display
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/item/worn_visual
import genesis_prime/shared/quest/prerequisite
import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The GameFormula row of the channels' bases and of the level's factor.
const price_formula = 602

/// The GameFormula row of the slots' factors.
const slot_formula = 1326

/// The GameFormula row of the service tokens a dye save costs.
const tokens_formula = 1176

/// The bit a packed dye with any channel holds.
const any_dye = 0x8000_0000

/// The bits of one channel's rampIndex in a packed dye.
const index_bits = 10

/// The mask of one channel's rampIndex.
const index_mask = 0x3ff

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

/// What one channel comes to: the rampIndex it holds and the credits it costs.
type Channel {
  Channel(ramp_index: Int, credits: Int)
}

/// The load's requirement of the GameFormula rows the rule reads.
pub fn requirements() -> List(table_store.Requirement) {
  list.map([price_formula, slot_formula, tokens_formula], fn(id) {
    formula_requirement.row_present(from_table: "the costume dyes", id:)
  })
}

/// The dyes of a save and their price, or the client's result that refuses them.
pub fn judged(
  tables tables: table_store.Tables,
  wearer wearer: equip_requirement.Wearer,
  pieces pieces: List(Piece),
  in_tokens in_tokens: Bool,
) -> Result(Dyed, save_result.CodeEnumCostumeSaveResult) {
  use judged <- result.map(
    list.try_map(pieces, fn(piece) {
      let #(first, second, third) = piece.asked
      list.index_map([first, second, third], fn(ramp_id, channel) {
        #(ramp_id, channel)
      })
      |> list.try_map(fn(asked) {
        channel_judged(
          tables:,
          wearer:,
          piece:,
          ramp_id: asked.0,
          channel: asked.1,
        )
      })
    }),
  )
  let credits =
    list.flatten(judged)
    |> list.fold(0, fn(total, channel) { total + channel.credits })
  let price = case credits, in_tokens {
    0, _ -> Free
    _, False -> Credits(credits)
    _, True -> Tokens(formula(tables:, id: tokens_formula).dataint0)
  }
  Dyed(dyes: list.map(judged, packed), price:)
}

fn channel_judged(
  tables tables: table_store.Tables,
  wearer wearer: equip_requirement.Wearer,
  piece piece: Piece,
  ramp_id ramp_id: Int,
  channel channel: Int,
) -> Result(Channel, save_result.CodeEnumCostumeSaveResult) {
  use <- bool.guard(when: ramp_id == 0, return: Ok(Channel(0, 0)))
  use ramp <- result.try(
    dye_color_ramp.get(tables:, id: DyeColorRampId(ramp_id))
    |> result.replace_error(save_result.InvalidDye),
  )
  let saved =
    int.bitwise_and(
      int.bitwise_shift_right(piece.saved, channel * index_bits),
      index_mask,
    )
  // A saved dye stays, even when the dye or the channel is no longer there: the client sends
  // it back with every save of the costume.
  use <- bool.guard(
    when: saved != 0 && ramp.ramp_index == saved,
    return: Ok(Channel(saved, 0)),
  )
  use <- bool.guard(
    when: !has_channel(tables:, shown: piece.shown, channel:),
    return: Error(save_result.InvalidDye),
  )
  use <- bool.guard(
    when: !unlocked(tables:, wearer:, ramp_id:),
    return: Error(save_result.DyeNotUnlocked),
  )
  Ok(Channel(
    ramp.ramp_index,
    channel_price(
      tables:,
      level: wearer.level,
      item_slot: piece.item_slot,
      channel:,
      ramp:,
    ),
  ))
}

/// Whether the display of the item shown holds the channel (ItemDisplay dyeChannelFlags).
fn has_channel(
  tables tables: table_store.Tables,
  shown shown: Option(Int),
  channel channel: Int,
) -> Bool {
  case shown {
    None -> False
    Some(item2_id) ->
      case worn_visual.of_item(tables:, item2_id:) {
        Ok(Some(visual)) ->
          case item_display.get(tables:, id: visual.display) {
            Ok(display) ->
              int.bitwise_and(
                display.dye_channel_flags,
                int.bitwise_shift_left(1, channel),
              )
              != 0
            Error(Nil) -> False
          }
        Ok(None) | Error(_) -> False
      }
  }
}

/// Whether the wearer may use the ramp's dye: the client's own test of a type 245
/// prerequisite. A ramp no entry unlocks is not usable.
fn unlocked(
  tables tables: table_store.Tables,
  wearer wearer: equip_requirement.Wearer,
  ramp_id ramp_id: Int,
) -> Bool {
  case
    prerequisite.dye_gate(ramp_id:, lookups: prerequisite.lookups_of(tables:))
  {
    Ok(gate) ->
      prerequisite.check(
        prerequisite: gate,
        subject: equip_requirement.subject_of(wearer:),
      )
      == prerequisite.Passes
    Error(_) -> False
  }
}

fn channel_price(
  tables tables: table_store.Tables,
  level level: Int,
  item_slot item_slot: Int,
  channel channel: Int,
  ramp ramp: DyeColorRamp,
) -> Int {
  let price = formula(tables:, id: price_formula)
  let slots = formula(tables:, id: slot_formula)
  let factor = case item_slot {
    1 | 2 -> Some(slots.datafloat0)
    3 | 4 -> Some(slots.datafloat02)
    5 | 6 -> Some(slots.datafloat01)
    _ -> None
  }
  case factor {
    // A weapon's dye costs nothing.
    None -> 0
    Some(factor) -> {
      let base = case channel {
        0 -> price.dataint0
        1 -> price.dataint01
        _ -> price.dataint02
      }
      let exponent =
        float32.quotient(
          left: float32.sum(left: int.to_float(level), right: price.datafloat01),
          right: price.datafloat02,
        )
      let assert Ok(of_level) = float.power(price.datafloat0, exponent)
        as "GameFormula 602's base is above 0, so it has every power"
      float32.product(
        left: float32.product(
          left: float32.rounded(value: of_level),
          right: float32.product(left: factor, right: ramp.cost_multiplier),
        ),
        right: int.to_float(base),
      )
      |> float.ceiling
      |> float.truncate
      |> int.max(1)
    }
  }
}

/// The rows the load requires (`requirements`).
fn formula(tables tables: table_store.Tables, id id: Int) -> GameFormula {
  let assert Ok(row) = game_formula.get(tables:, id: GameFormulaId(id))
    as "the load requires the GameFormula rows of the costume dyes"
  row
}

fn packed(channels: List(Channel)) -> Int {
  let indexes =
    list.index_fold(channels, 0, fn(packed, channel, place) {
      packed + int.bitwise_shift_left(channel.ramp_index, place * index_bits)
    })
  case indexes {
    0 -> 0
    _ -> any_dye + indexes
  }
}
