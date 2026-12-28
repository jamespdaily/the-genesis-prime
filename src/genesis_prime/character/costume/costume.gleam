//// The rule of a player's costumes: the looks an account unlocks from held items, the costumes a
//// character saves from them and the costume it wears.
////
//// ```
//// 0x090F (an item's place) ─▶ unlock ─▶ Unlocked   the item is bound, the credits paid, the look kept
//// 0x038B (an Item2 id)     ─▶ forget ─▶ Forgot
//// 0x0255 (one costume)     ─▶ save   ─▶ Saved
//// 0x0256 (an index)        ─▶ wear   ─▶ Wore
////            each refused with the client's own result, or with nothing where it has none
//// ```
////
//// - **The unlock** refuses in the client's order (`0x1403b8f00`): no item at the place or a slot
////   other than the seven (12), a look unlocked already (1), then the price (7). The price is 75
////   credits (GameFormula 1204) times the item's level: its power level, its power core's for a
////   crafted item, the wearer's for a level-scaled one (`0x14041c210`, `0x14040d5d0`). The server
////   also holds the account to 350 looks (GameFormula 1203) plus its count of entitlement 36
////   (`0x140763690`), refused with 2.
//// - The server's rules: an item in the realm bank, which takes no soulbound item, and an item
////   offered in a trade are refused with 3; an unlock binds the item (client text 682744) and
////   ends its refund, so that no player keeps a look and takes the price back.
//// - **A save** checks the kind, the index, that the index is open, then each piece: the item
////   exists, it fits the slot, it is unlocked or the stored costume holds it there already, and the
////   player may wear it (the order is bezgelor's). A piece forgives the level and, for all but a
////   weapon, the proficiency (`0x14041f750`). Its dyes come last (`costume/dye`), then the
////   price is held or the save is refused with 11 (credits) or 10 (service tokens).
//// - **A wear** follows the client's `0x1403b8dc0`, but waits 10 seconds where the client waits
////   15, the server's rule: a first message that came late makes an honest second one look early.
////   A wardrobe a play loaded holds no time of a change.

import genesis_prime/character/account_currency
import genesis_prime/character/costume/dye
import genesis_prime/character/item/currency
import genesis_prime/character/item/equip_requirement
import genesis_prime/character/path_window
import genesis_prime/character/tradeskill/circuit_craft
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/code_enum_costume_save_result as save_result
import genesis_prime/data/message/code_enum_costume_unlock_result as look_result
import genesis_prime/data/message/costume_changed.{CostumeChanged}
import genesis_prime/data/message/costume_entry.{type CostumeEntry, CostumeEntry}
import genesis_prime/data/message/costume_list.{CostumeList}
import genesis_prime/data/message/costume_look_list.{CostumeLookList}
import genesis_prime/data/message/costume_look_result.{CostumeLookResult}
import genesis_prime/data/message/costume_piece.{type CostumePiece}
import genesis_prime/data/message/costume_save_request.{type CostumeSaveRequest}
import genesis_prime/data/message/costume_save_result.{CostumeSaveResult}
import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/table/id.{Item2Id, Item2TypeId}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/item2_type
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{
  type CostumePayment, type CurrencyChange, type HeldCostume, type HeldItem,
  type HeldWardrobe, CurrencyChange, HeldCostume, PaidInCredits, PaidInTokens,
}
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/item_lookup
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/item_refund
import genesis_prime/shared/item/sent_words
import genesis_prime/shared/item/worn_visual
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// GameFormula: the most looks an account unlocks (dataint0).
const most_looks_formula = 1203

/// GameFormula: the credits an unlock costs for each item level (dataint0).
const price_formula = 1204

/// The client keeps 12 costumes of a player's own.
const costume_count = 12

/// The server's wait between two changes of the costume worn, in milliseconds.
const wear_wait_ms = 10_000

/// A player's own costume; 1 is a mannequin's (`opcode.0x255`).
const own_kind = 0

/// What the character process keeps of the player's costumes.
pub type Wardrobe {
  Wardrobe(
    /// The Item2 ids of the looks the account has unlocked.
    looks: Set(Int),
    /// The costumes the character saved, by index.
    costumes: Dict(Int, HeldCostume),
    /// The index of the costume worn.
    worn: Option(Int),
    /// The monotonic time of the last change of the worn index since the play, in milliseconds.
    changed_at_ms: Option(Int),
  )
}

/// One change of the wardrobe the store is asked to keep.
pub type Change {
  /// The look of this held item, which gains the bits `flags_set` and costs `paid`.
  Unlocked(item: HeldItem, flags_set: Int, paid: Option(CurrencyChange))
  Forgot(item2_id: Int)
  /// The costume, with what its dyes cost.
  Saved(costume: HeldCostume, paid: Option(CostumePayment))
  Wore(index: Option(Int))
}

/// Why an ask changes nothing.
pub type Refusal {
  /// An unlock of a place the client's own lookup never finds an item at.
  NotSent
  /// An unlock or a forget, refused with the client's result of 0x0259.
  LookRefused(result: Int, item2_id: Int)
  /// A save, refused with the client's result of 0x0257.
  CostumeRefused(result: Int, index: Int, kind: Int)
  /// A save whose piece could not be checked for a row the tables lack: refused as unusable.
  PieceUnchecked(why: String, index: Int, kind: Int)
  /// A wear the client's own check refuses; it is answered with nothing.
  WearRefused(why: String)
  /// The index is the one worn already.
  WornAlready
}

/// The wardrobe of a player with nothing stored.
pub fn new() -> Wardrobe {
  Wardrobe(
    looks: set.new(),
    costumes: dict.new(),
    worn: None,
    changed_at_ms: None,
  )
}

/// The wardrobe a play loads.
pub fn loaded(held held: HeldWardrobe) -> Wardrobe {
  Wardrobe(
    looks: set.from_list(held.looks),
    costumes: list.fold(held.costumes, dict.new(), fn(costumes, costume) {
      dict.insert(costumes, costume.index, costume)
    }),
    worn: held.worn,
    changed_at_ms: None,
  )
}

/// The costume the player wears, `None` for none and for an index with none saved.
pub fn worn_costume(wardrobe wardrobe: Wardrobe) -> Option(HeldCostume) {
  option.then(wardrobe.worn, fn(index) {
    dict.get(wardrobe.costumes, index) |> option.from_result
  })
}

/// The load's requirement of the two GameFormula rows the rule reads.
pub fn requirements() -> List(table_store.Requirement) {
  list.map([most_looks_formula, price_formula], fn(id) {
    formula_requirement.row_present(from_table: "the costume looks", id:)
  })
}

/// What the costumes leave undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "a mannequin's costume (0x255 kind 1) is refused: a plot's mannequins are not drawn",
      "costume slots bought with entitlement 3 are not opened: 0x92C sends the 4 of the premium system",
      "a dye on an item itself, outside a costume, is never set: the client reads one from the held item (0x111), and no client message that sets it was found among the senders read",
      "the two dyes behind a prerequisite of type 270 (DyeColorRamp 355 and 371) are refused: the server reads no condition of that type",
      "a proxy item (Item2 flags 0x4000), which the client allows in a costume, is never unlocked: the server gives no player one and draws none",
      "0x258, the answer for many looks at once, is never sent",
    ],
    fn(missing) { gap.Entry(area: "Costumes", missing:) },
  )
}

/// What an unlock of the look of the item at `place` changes, for a player of `level` who holds
/// `items`, offers the guids `offered` in a trade and has `extra_looks` of entitlement 36.
pub fn unlock(
  tables tables: table_store.Tables,
  wardrobe wardrobe: Wardrobe,
  items items: List(HeldItem),
  offered offered: Set(Int),
  currencies currencies: currency.Currencies,
  level level: Int,
  extra_looks extra_looks: Int,
  place place: ItemPlace,
) -> Result(Change, Refusal) {
  use <- bool.guard(
    !list.contains(item_lookup.searched_locations, place.location),
    Error(NotSent),
  )
  use item <- result.try(
    item_lookup.held_at(items:, place:)
    |> result.replace_error(look_refusal(look_result.InvalidItem, 0)),
  )
  let id = item.item2_id.value
  let refused = fn(why) { Error(look_refusal(why, id)) }
  use #(row, slot) <- result.try(
    dressed_row(tables:, item2_id: id)
    |> result.replace_error(look_refusal(look_result.InvalidItem, id)),
  )
  use <- bool.guard(
    !list.contains(worn_visual.costume_slots, slot)
      || item_property.is_proxy(row),
    refused(look_result.InvalidItem),
  )
  use <- bool.guard(
    place.location == bank_place.realm_bank_location
      || set.contains(offered, item.item_guid),
    refused(look_result.UnknownFailure),
  )
  use <- bool.guard(
    set.contains(wardrobe.looks, id),
    refused(look_result.AlreadyKnown),
  )
  let most =
    formula_requirement.required_row(tables:, id: most_looks_formula).dataint0
  use <- bool.guard(
    set.size(wardrobe.looks) >= most + extra_looks,
    refused(look_result.OutOfSpace),
  )
  let item_level = case item_property.is_level_scaled(flags: row.flags) {
    True -> level
    False ->
      sent_words.power_level(tables:, item: row, crafted: item.words.crafted)
  }
  let price =
    formula_requirement.required_row(tables:, id: price_formula).dataint0
    * item_level
  let held = currency.credits(currencies:)
  use <- bool.guard(held < price, refused(look_result.InsufficientCredits))
  Ok(
    Unlocked(
      item:,
      flags_set: int.bitwise_or(
        item_property.soulbound_bit,
        item_refund.no_refund_bit,
      ),
      paid: case price {
        0 -> None
        _ ->
          Some(CurrencyChange(
            currency_type_id: currency.credits_type,
            held:,
            after: held - price,
          ))
      },
    ),
  )
}

fn look_refusal(
  why: look_result.CodeEnumCostumeUnlockResult,
  item2_id: Int,
) -> Refusal {
  LookRefused(result: look_result.to_value(why), item2_id:)
}

/// The Item2 row and the ItemSlot id of its type.
fn dressed_row(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(#(Item2, Int), Nil) {
  use row <- result.try(item2.get(tables:, id: Item2Id(item2_id)))
  use type_row <- result.map(item2_type.get(
    tables:,
    id: Item2TypeId(row.item2_type_id),
  ))
  #(row, type_row.item_slot_id)
}

/// What a forget of the look changes. Only the player's own costumes hold it back
/// (`0x1403b90b0`): the client knows no other character's.
pub fn forget(
  wardrobe wardrobe: Wardrobe,
  item2_id item2_id: Int,
) -> Result(Change, Refusal) {
  use <- bool.guard(
    !set.contains(wardrobe.looks, item2_id),
    Error(look_refusal(look_result.ItemNotKnown, item2_id)),
  )
  use <- bool.guard(
    list.any(dict.values(wardrobe.costumes), fn(costume) {
      list.contains(costume.pieces, item2_id)
    }),
    Error(look_refusal(look_result.ItemInUse, item2_id)),
  )
  Ok(Forgot(item2_id:))
}

/// What a save of one costume changes, for a player with `open` costume slots, holding `items`,
/// the character's `currencies` and the account's `account_currencies`.
pub fn save(
  tables tables: table_store.Tables,
  wardrobe wardrobe: Wardrobe,
  wearer wearer: equip_requirement.Wearer,
  items items: List(HeldItem),
  currencies currencies: currency.Currencies,
  account_currencies account_currencies: account_currency.AccountCurrencies,
  open open: Int,
  request request: CostumeSaveRequest,
) -> Result(Change, Refusal) {
  let index = request.index
  let kind = request.kind
  let refused = fn(why) {
    Error(CostumeRefused(result: save_result.to_value(why), index:, kind:))
  }
  use <- bool.guard(
    kind != own_kind,
    refused(save_result.UnknownMannequinError),
  )
  use <- bool.guard(
    index >= costume_count,
    refused(save_result.InvalidCostumeIndex),
  )
  use <- bool.guard(index >= open, refused(save_result.CostumeIndexNotUnlocked))
  let pieces = [
    request.chest, request.legs, request.head, request.shoulder, request.feet,
    request.hands, request.weapon,
  ]
  let previous = dict.get(wardrobe.costumes, index) |> option.from_result
  let checked =
    list.zip(worn_visual.costume_slots, pieces)
    |> list.index_map(fn(entry, place) { #(entry.0, entry.1, place) })
    |> list.try_each(fn(entry) {
      let #(slot, piece, place) = entry
      let stored =
        held_at_place(previous, place, fn(costume) { costume.pieces })
      checked_piece(tables:, wardrobe:, wearer:, slot:, piece:, stored:)
    })
  case checked {
    Error(Unfit(why)) -> refused(why)
    Error(Unchecked(why)) -> Error(PieceUnchecked(why:, index:, kind:))
    Ok(Nil) -> {
      let judged =
        dye.judged(
          tables:,
          wearer:,
          pieces: dyed_pieces(tables:, items:, pieces:, previous:),
          in_tokens: request.service_token != 0,
        )
      let paid =
        result.try(judged, fn(dyed) {
          payment(price: dyed.price, currencies:, account_currencies:)
          |> result.map(fn(paid) { #(dyed.dyes, paid) })
        })
      case paid {
        Error(why) -> refused(why)
        Ok(#(dyes, paid)) ->
          Ok(Saved(
            costume: HeldCostume(
              index:,
              shown_slots: request.shown_slots,
              pieces: list.map(pieces, fn(piece) { piece.item2_id }),
              dyes:,
            ),
            paid:,
          ))
      }
    }
  }
}

/// What the stored costume holds at a place of the seven, 0 for none.
fn held_at_place(
  costume: Option(HeldCostume),
  place: Int,
  column: fn(HeldCostume) -> List(Int),
) -> Int {
  option.map(costume, column)
  |> option.unwrap([])
  |> worn_visual.at_place(place:)
}

/// The seven pieces as the dyes read them: the item shown in each place is the costume's piece,
/// else the one worn there, whether or not the costume shows the place (`0x14073faf0`).
fn dyed_pieces(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  pieces pieces: List(CostumePiece),
  previous previous: Option(HeldCostume),
) -> List(dye.Piece) {
  let worn =
    list.filter(items, fn(item) { item.location == bank_place.worn_location })
    |> list.map(fn(item) { item.item2_id })
  let drawn = worn_visual.of_items(tables:, item2_ids: worn).drawn
  list.zip(worn_visual.costume_slots, pieces)
  |> list.index_map(fn(entry, place) {
    let #(item_slot, piece) = entry
    let shown = case piece.item2_id {
      0 ->
        list.find(drawn, fn(drawn) { drawn.visual.slot.value == item_slot })
        |> result.map(fn(drawn) { drawn.item2_id.value })
        |> option.from_result
      item2_id -> Some(item2_id)
    }
    dye.Piece(
      item_slot:,
      shown:,
      asked: #(piece.dye_1, piece.dye_2, piece.dye_3),
      saved: held_at_place(previous, place, fn(costume) { costume.dyes }),
    )
  })
}

/// The payment of the dyes' price from what is held, or the client's result for too little.
fn payment(
  price price: dye.Price,
  currencies currencies: currency.Currencies,
  account_currencies account_currencies: account_currency.AccountCurrencies,
) -> Result(Option(CostumePayment), save_result.CodeEnumCostumeSaveResult) {
  case price {
    dye.Free -> Ok(None)
    dye.Credits(amount:) -> {
      let held = currency.credits(currencies:)
      use <- bool.guard(held < amount, Error(save_result.InsufficientFunds))
      Ok(
        Some(
          PaidInCredits(CurrencyChange(
            currency_type_id: currency.credits_type,
            held:,
            after: held - amount,
          )),
        ),
      )
    }
    dye.Tokens(amount:) -> {
      let held =
        account_currency.held(
          account_currencies:,
          account_currency_type_id: path_window.service_token_type,
        )
      use <- bool.guard(held < amount, Error(save_result.NotEnoughTokens))
      Ok(
        Some(
          PaidInTokens(CurrencyChange(
            currency_type_id: path_window.service_token_type,
            held:,
            after: held - amount,
          )),
        ),
      )
    }
  }
}

/// Why one piece of a save is not taken.
type Unsaved {
  Unfit(why: save_result.CodeEnumCostumeSaveResult)
  Unchecked(why: String)
}

fn checked_piece(
  tables tables: table_store.Tables,
  wardrobe wardrobe: Wardrobe,
  wearer wearer: equip_requirement.Wearer,
  slot slot: Int,
  piece piece: CostumePiece,
  stored stored: Int,
) -> Result(Nil, Unsaved) {
  let id = piece.item2_id
  use _ <- result.try(case id {
    0 -> Ok(Nil)
    _ -> {
      use #(_, fits) <- result.try(
        dressed_row(tables:, item2_id: id)
        |> result.replace_error(Unfit(save_result.InvalidItem)),
      )
      use <- bool.guard(fits != slot, Error(Unfit(save_result.UnusableItem)))
      use <- bool.guard(
        !set.contains(wardrobe.looks, id) && id != stored,
        Error(Unfit(save_result.ItemNotUnlocked)),
      )
      may_wear(tables:, wearer:, slot:, item2_id: id)
    }
  })
  Ok(Nil)
}

/// Whether the player may use the item in a costume: the equip checks with the level forgiven
/// and, for all but a weapon, the proficiency (`0x14041f750`). Both are the last checks of
/// `equip_requirement.check`, so forgiving them hides no other failure.
fn may_wear(
  tables tables: table_store.Tables,
  wearer wearer: equip_requirement.Wearer,
  slot slot: Int,
  item2_id item2_id: Int,
) -> Result(Nil, Unsaved) {
  case
    equip_requirement.check(
      tables:,
      item2_id: Item2Id(item2_id),
      crafted: None,
      wearer:,
    )
  {
    Ok(equip_requirement.Wearable) -> Ok(Nil)
    Ok(equip_requirement.Refused(code:))
      if code == equip_requirement.level_too_low
    -> Ok(Nil)
    Ok(equip_requirement.Refused(code:))
      if code == equip_requirement.failed_proficiency
      && slot != worn_visual.weapon_slot
    -> Ok(Nil)
    Ok(equip_requirement.Refused(..))
    | Ok(equip_requirement.PrerequisiteNotRead(..)) ->
      Error(Unfit(save_result.UnusableItem))
    Error(error) -> Error(Unchecked(equip_requirement.describe(error:)))
  }
}

/// A wear of the index as the client sends it (32 bits, signed, -1 for none), at `now_ms`: the
/// wardrobe it leaves, with the time of the change, and the change.
pub fn wear(
  wardrobe wardrobe: Wardrobe,
  index index: Int,
  open open: Int,
  in_combat in_combat: Bool,
  now_ms now_ms: Int,
) -> Result(#(Wardrobe, Change), Refusal) {
  let signed = circuit_craft.signed(word: index)
  let asked = case signed {
    -1 -> None
    _ -> Some(signed)
  }
  let refused = fn(why) { Error(WearRefused(why:)) }
  use <- bool.guard(asked == wardrobe.worn, Error(WornAlready))
  use <- bool.guard(signed < -1, refused("an index below -1"))
  use <- bool.guard(signed >= costume_count, refused("an index above 11"))
  use <- bool.guard(in_combat, refused("the player is in combat"))
  use <- bool.guard(signed >= open, refused("an index that is not open"))
  let early = case wardrobe.changed_at_ms {
    Some(at) -> now_ms - at < wear_wait_ms
    None -> False
  }
  use <- bool.guard(early, refused("a second change within 10 seconds"))
  Ok(#(Wardrobe(..wardrobe, changed_at_ms: Some(now_ms)), Wore(index: asked)))
}

/// The wardrobe once the store has kept the change.
pub fn applied(wardrobe wardrobe: Wardrobe, change change: Change) -> Wardrobe {
  case change {
    Unlocked(item:, ..) ->
      Wardrobe(
        ..wardrobe,
        looks: set.insert(wardrobe.looks, item.item2_id.value),
      )
    Forgot(item2_id:) ->
      Wardrobe(..wardrobe, looks: set.delete(wardrobe.looks, item2_id))
    Saved(costume:, ..) ->
      Wardrobe(
        ..wardrobe,
        costumes: dict.insert(wardrobe.costumes, costume.index, costume),
      )
    Wore(index:) -> Wardrobe(..wardrobe, worn: index)
  }
}

/// The frames that answer a change the store has kept.
pub fn answer_frames(change change: Change) -> List(Frame) {
  case change {
    Unlocked(item:, ..) -> [
      look_frame(item.item2_id.value, look_result.UnlockSuccess),
    ]
    Forgot(item2_id:) -> [
      look_frame(item2_id, look_result.ForgetItemSuccess),
    ]
    Saved(costume:, ..) -> [
      Frame(
        message_id: costume_changed.message_id,
        body: bit_stream.must(
          CostumeChanged(costume: entry(costume)),
          costume_changed.encode,
        ),
      ),
      save_frame(costume.index, own_kind, save_result.Saved),
    ]
    Wore(..) -> []
  }
}

/// The frames that answer a refused ask; none for one the client is told nothing about.
pub fn refusal_frames(refusal refusal: Refusal) -> List(Frame) {
  case refusal {
    LookRefused(result:, item2_id:) -> [
      look_frame(item2_id, look_result.from_value(result)),
    ]
    CostumeRefused(result:, index:, kind:) -> [
      save_frame(index, kind, save_result.from_value(result)),
    ]
    PieceUnchecked(index:, kind:, ..) -> [
      save_frame(index, kind, save_result.UnusableItem),
    ]
    NotSent | WearRefused(..) | WornAlready -> []
  }
}

/// The frames that answer a change the store did not keep: for the constraint that refused it,
/// or `None` when a later login holds the character or what the change takes is not held as the
/// rule read it. A wear has no result to send.
pub fn unsaved_frames(
  change change: Change,
  constraint constraint: Option(String),
) -> List(Frame) {
  case change {
    Unlocked(item:, ..) -> [
      look_frame(item.item2_id.value, case constraint {
        Some("account_costume_item_pkey") -> look_result.AlreadyKnown
        Some(_) | None -> look_result.UnknownFailure
      }),
    ]
    Forgot(item2_id:) -> [
      look_frame(item2_id, look_result.ForgetItemFailed),
    ]
    Saved(costume:, ..) -> [
      save_frame(costume.index, own_kind, save_result.UnknownError),
    ]
    Wore(..) -> []
  }
}

/// The frames a play sends of the player's costumes and unlocked looks, each only when there is
/// one: a play starts the client with no look and 12 empty costumes (`opcode.0xd9`).
pub fn play_frames(wardrobe wardrobe: Wardrobe) -> List(Frame) {
  let costumes =
    dict.values(wardrobe.costumes)
    |> list.sort(fn(first, second) { int.compare(first.index, second.index) })
  let listed = case costumes {
    [] -> []
    _ -> [
      Frame(
        message_id: costume_list.message_id,
        body: bit_stream.must(
          CostumeList(costumes: list.map(costumes, entry)),
          costume_list.encode,
        ),
      ),
    ]
  }
  let looks = set.to_list(wardrobe.looks) |> list.sort(int.compare)
  let unlocked = case looks {
    [] -> []
    item2_ids -> [
      Frame(
        message_id: costume_look_list.message_id,
        body: bit_stream.must(
          CostumeLookList(item2_ids:),
          costume_look_list.encode,
        ),
      ),
    ]
  }
  list.append(listed, unlocked)
}

fn look_frame(
  item2_id: Int,
  result: look_result.CodeEnumCostumeUnlockResult,
) -> Frame {
  Frame(
    message_id: costume_look_result.message_id,
    body: bit_stream.must(
      CostumeLookResult(item2_id:, result:),
      costume_look_result.encode,
    ),
  )
}

fn save_frame(
  index: Int,
  kind: Int,
  result: save_result.CodeEnumCostumeSaveResult,
) -> Frame {
  Frame(
    message_id: costume_save_result.message_id,
    body: bit_stream.must(
      CostumeSaveResult(index:, kind:, result:),
      costume_save_result.encode,
    ),
  )
}

/// A stored costume as 0x00D8 carries it.
fn entry(costume: HeldCostume) -> CostumeEntry {
  // A place of the seven, in the order of worn_visual.costume_slots.
  let piece = worn_visual.at_place(values: costume.pieces, place: _)
  let dye = worn_visual.at_place(values: costume.dyes, place: _)
  CostumeEntry(
    index: costume.index,
    shown_slots: costume.shown_slots,
    kind: own_kind,
    item_chest: piece(0),
    item_legs: piece(1),
    item_head: piece(2),
    item_shoulder: piece(3),
    item_feet: piece(4),
    item_hands: piece(5),
    item_weapon: piece(6),
    dye_chest: dye(0),
    dye_legs: dye(1),
    dye_head: dye(2),
    dye_shoulder: dye(3),
    dye_feet: dye(4),
    dye_hands: dye(5),
    dye_weapon: dye(6),
  )
}
