//// A request to put runes into the slots of an item (0x085B): what it changes, or the
//// result code it is refused with. The change, its refusal, the store's request and what
//// the store's answer leaves are those of every rune request: the requests that shape the
//// slots make their changes too (`rune_edit`).
////
//// ```
//// 0x085B ─▶ plan ─▶ Change ─▶ request ─▶ the store ─▶ answered ─▶ Answered
////              └─▶ Refusal ─▶ reply
//// ```
////
//// The client's sender sends a list of the item's slots that may be shorter than them
//// (`0x14059d250`). A request is taken whole or refused whole, and the codes are
//// `CodeEnumTradeskillResult`.
////
//// - The item is armor or a weapon with slots, worn or in the bags. Any other is
////   InvalidItem; refusing one in the bank is this project's guess.
//// - A list longer than the slots is InvalidSlot. A slot past the end of the list is read
////   as 0, no rune asked for it, and judged as a 0 in the list is.
//// - An entry equal to the rune its slot holds changes nothing. Any other entry for a
////   filled slot, 0 included, is RuneExists, and so is a list with no new rune (both
////   guesses but for a changed rune, which the client refuses too).
//// - An item the player may not wear takes no rune: InvalidSlot (`0x14056afb0`).
//// - New runes are judged in slot order against the item as the earlier ones leave it:
////   an id that is no rune is InvalidItem; a rune the player may not wear or that does
////   not fit its slot is InvalidSlot (`0x14056afb0`, `genesis_prime/shared/item/rune_fit`);
////   a second rune of a set is DuplicateRune; a second rune with a spell is RuneExists
////   (the code is a guess); and a unique rune for a worn item that a worn item already
////   holds is DuplicateRune (`0x14059ccb0`).
//// - A second copy of a rune with no set is taken: the client offers it (`0x14059ccb0`), sends
////   it (`0x14059d250`) and counts both (`0x14040cba0`). Its text 649016 says that no two runes
////   of an item have one name, and nothing in the client shows that text.
//// - The runes come from the bags, the lowest bag index first; a stack offered in the
////   open trade is not taken from. Bags short of any is MissingRune.
//// - The item becomes soulbound, as the client's window warns (`0x14059d250`).

import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/equip_requirement.{type Wearer}
import genesis_prime/character/item/inventory
import genesis_prime/character/item/item_placement
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/code_enum_tradeskill_result.{
  type CodeEnumTradeskillResult, DuplicateRune, InvalidItem, InvalidSlot,
  MissingRune, RuneExists, Success, UnknownError,
}
import genesis_prime/data/message/item_runes_changed.{ItemRunesChanged}
import genesis_prime/data/message/rune_result.{RuneResult}
import genesis_prime/data/table/id.{type Item2Id, Item2Id}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{LogError, LogWarning}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type SessionEpoch, HeldItem,
  ItemWords,
}
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_lookup
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/rune_fit
import genesis_prime/shared/item/sent_words
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/pair
import gleam/result
import gleam/set.{type Set}

/// What an accepted request changes: the item as it is held before, the bits set in its
/// flags byte, its slot word and runes after, what the runes take from the bags, what is
/// paid and the rune that comes out of a slot.
pub type Change {
  Change(
    item: HeldItem,
    flags_set: Int,
    runes: store.ItemRunes,
    taken: List(store.SoldStack),
    paid: Option(store.CurrencyChange),
    made: Option(store.Returned),
  )
}

/// Why a request is refused.
pub type Refusal {
  /// The result code the client is told.
  Refused(code: CodeEnumTradeskillResult)
  /// The tables cannot be read for the item or for a rune.
  Broken(item2_id: Item2Id, error: equip_requirement.CheckError)
  /// The bags have no place for the rune taken out of the item `guid`.
  BagsFull(guid: Int)
}

/// How a refused request is answered.
pub type Reply {
  /// The frame the client is told.
  Told(frame: Frame)
  /// The tables cannot be read: what the break says.
  Broke(text: String)
}

/// What the store's answer to a change leaves: the items, the amounts held and the effects,
/// in order.
pub type Answered {
  Answered(
    items: List(HeldItem),
    currencies: Currencies,
    effects: List(inventory.Effect),
  )
}

/// What the request to make the slots of the item `guid` hold `ids` changes for the
/// character that holds `items`.
pub fn plan(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  offered offered: Set(Int),
  wearer wearer: Wearer,
  guid guid: Int,
  ids ids: List(Int),
) -> Result(Change, Refusal) {
  use #(host, row) <- result.try(host(tables:, items:, guid:))
  let sent =
    sent_words.of(
      tables:,
      item2_id: host.item2_id,
      item_guid: host.item_guid,
      words: host.words,
    )
  let types = sent_words.rune_types(word: sent.rune_slots)
  let slots = list.length(types)
  use <- bool.guard(when: slots == 0, return: Error(Refused(InvalidItem)))
  use <- bool.guard(
    when: list.length(ids) > slots,
    return: Error(Refused(InvalidSlot)),
  )
  let held = padded(ids: sent.rune_item_ids, slots:)
  let asked = padded(ids:, slots:)
  use new <- result.try(new_runes(held:, asked:, types:))
  use _ <- result.try(wearable(
    tables:,
    wearer:,
    item2_id: host.item2_id,
    crafted: host.words.crafted,
  ))
  use _ <- result.try(
    list.try_fold(new, held, fn(filled, rune) {
      let #(slot_type, rune_id) = rune
      use _ <- result.map(judge(
        tables:,
        items:,
        wearer:,
        host:,
        row:,
        filled:,
        slot_type:,
        rune_id:,
      ))
      [rune_id, ..filled]
    }),
  )
  use taken <- result.map(drawn(
    items:,
    offered:,
    wanted: list.map(new, pair.second),
  ))
  Change(
    item: host,
    flags_set: item_property.soulbound_bit,
    runes: store.ItemRunes(slot_word: sent.rune_slots, rune_item_ids: asked),
    taken:,
    paid: None,
    made: None,
  )
}

/// `ids`, one for each of the `slots` slots of an item in slot order: each slot past the end
/// of the list holds 0, no rune.
pub fn padded(ids ids: List(Int), slots slots: Int) -> List(Int) {
  list.append(ids, list.repeat(0, slots - list.length(ids)))
}

/// The item a rune request names, worn or in the bags, with its row.
pub fn host(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  guid guid: Int,
) -> Result(#(HeldItem, Item2), Refusal) {
  let worn_or_bagged = [bank_place.worn_location, bank_place.inventory_location]
  list.find(items, fn(item) {
    item.item_guid == guid && list.contains(worn_or_bagged, item.location)
  })
  |> result.try(fn(item) {
    item2.get(tables:, id: item.item2_id)
    |> result.map(fn(row) { #(item, row) })
  })
  |> result.replace_error(Refused(InvalidItem))
}

/// The slot type and the rune of each entry that fills an empty slot.
fn new_runes(
  held held: List(Int),
  asked asked: List(Int),
  types types: List(Int),
) -> Result(List(#(Int, Int)), Refusal) {
  let entries = list.zip(types, list.zip(held, asked))
  use new <- result.try(
    list.try_fold(entries, [], fn(new, entry) {
      case entry {
        #(_, #(holds, asks)) if holds == asks -> Ok(new)
        #(slot_type, #(0, rune_id)) -> Ok([#(slot_type, rune_id), ..new])
        _ -> Error(Refused(RuneExists))
      }
    }),
  )
  case new {
    [] -> Error(Refused(RuneExists))
    _ -> Ok(list.reverse(new))
  }
}

/// Whether the rune `rune_id` may fill an empty slot of the type `slot_type` of the item,
/// whose slots hold the runes `filled`, 0 an empty one.
fn judge(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  wearer wearer: Wearer,
  host host: HeldItem,
  row row: Item2,
  filled filled: List(Int),
  slot_type slot_type: Int,
  rune_id rune_id: Int,
) -> Result(Nil, Refusal) {
  use rune <- result.try(
    item2.get(tables:, id: Item2Id(rune_id))
    |> result.replace_error(Refused(InvalidItem)),
  )
  use <- bool.guard(
    when: !rune_fit.is_rune(rune),
    return: Error(Refused(InvalidItem)),
  )
  use _ <- result.try(wearable(
    tables:,
    wearer:,
    item2_id: Item2Id(rune_id),
    crafted: option.None,
  ))
  use fits <- result.try(
    rune_fit.fits(
      tables:,
      rune:,
      host: row,
      crafted: host.words.crafted,
      slot_type:,
    )
    |> result.map_error(broken(item2_id: Item2Id(rune_id), error: _)),
  )
  use <- bool.guard(when: !fits, return: Error(Refused(InvalidSlot)))
  use <- bool.guard(
    when: rune_fit.of_set(tables:, rune:) && list.contains(filled, rune_id),
    return: Error(Refused(DuplicateRune)),
  )
  use <- bool.guard(
    when: rune_fit.has_spell(tables:, rune:)
      && list.any(filled, fn(id) {
      case item2.get(tables:, id: Item2Id(id)) {
        Ok(other) -> rune_fit.has_spell(tables:, rune: other)
        Error(Nil) -> False
      }
    }),
    return: Error(Refused(RuneExists)),
  )
  use held_by_worn <- result.try(worn_holds(
    tables:,
    items:,
    host:,
    filled:,
    rune:,
  ))
  case held_by_worn {
    True -> Error(Refused(DuplicateRune))
    False -> Ok(Nil)
  }
}

fn broken(
  item2_id item2_id: Item2Id,
  error error: item_property.ItemPropertyError,
) -> Refusal {
  Broken(item2_id:, error: equip_requirement.NoItemProperties(error:))
}

/// The client's equip check of one row (`0x14056afb0`).
fn wearable(
  tables tables: table_store.Tables,
  wearer wearer: Wearer,
  item2_id item2_id: Item2Id,
  crafted crafted: option.Option(store.Crafted),
) -> Result(Nil, Refusal) {
  case equip_requirement.check(tables:, item2_id:, crafted:, wearer:) {
    Ok(equip_requirement.Wearable) -> Ok(Nil)
    Ok(equip_requirement.Refused(..))
    | Ok(equip_requirement.PrerequisiteNotRead(..)) ->
      Error(Refused(InvalidSlot))
    Error(error) -> Error(Broken(item2_id:, error:))
  }
}

/// Whether the rune is unique, the item worn and a worn item, the item itself as `filled`
/// leaves it among them, holds the rune (`0x14059ccb0`).
fn worn_holds(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  host host: HeldItem,
  filled filled: List(Int),
  rune rune: Item2,
) -> Result(Bool, Refusal) {
  let item2_id = Item2Id(rune.id)
  use unique <- result.try(
    item_property.is_unique_equipped(tables:, item2_id: rune.id)
    |> result.map_error(broken(item2_id:, error: _)),
  )
  use <- bool.guard(
    when: !unique || host.location != bank_place.worn_location,
    return: Ok(False),
  )
  inventory.worn_runes(items:, but: [host.item_guid])
  |> list.append(filled)
  |> list.contains(rune.id)
  |> Ok
}

/// What the runes `wanted` take from the bags' stacks that are not offered in a trade.
fn drawn(
  items items: List(HeldItem),
  offered offered: Set(Int),
  wanted wanted: List(Int),
) -> Result(List(store.SoldStack), Refusal) {
  list.unique(wanted)
  |> list.try_map(fn(rune_id) {
    let stacks =
      list.filter(item_lookup.without(items:, guids: offered), fn(item) {
        item.location == bank_place.inventory_location
        && item.item2_id == Item2Id(rune_id)
      })
    let count = list.count(wanted, fn(id) { id == rune_id })
    case inventory.drawn(held: stacks, wanted: count) {
      #(taken, 0) -> Ok(taken)
      _ -> Error(Refused(MissingRune))
    }
  })
  |> result.map(list.flatten)
}

/// The store's request for the change.
pub fn request(
  change change: Change,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  session_epoch session_epoch: SessionEpoch,
) -> store.Request {
  store.Items(store.ChangeItemRunes(
    account_id:,
    character_id:,
    session_epoch:,
    item: change.item,
    flags_set: change.flags_set,
    runes: change.runes,
    taken: change.taken,
    paid: change.paid,
    made: change.made,
  ))
}

/// The answer to a refused request.
pub fn reply(refusal refusal: Refusal) -> Reply {
  case refusal {
    Refused(code:) -> Told(result_frame(result: code))
    BagsFull(guid:) ->
      Told(inventory.failed(guid:, code: inventory.inventory_full))
    Broken(item2_id:, error:) ->
      Broke(
        "a rune request cannot read the tables for Item2 "
        <> int.to_string(item2_id.value)
        <> ": "
        <> equip_requirement.describe(error:),
      )
  }
}

/// What a log line calls a change the store is asked to save.
pub fn named(change change: Change) -> String {
  "the runes of item " <> int.to_string(change.item.item_guid)
}

/// What the store's answer to `change` leaves. A saved change is told (`installed`), and a
/// save the store did not make changes nothing and is told UnknownError. `Error` for an
/// answer no rune change settles on.
pub fn answered(
  tables tables: table_store.Tables,
  change change: Change,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  answer answer: store.ItemsAnswer,
  now_unix_ms now_unix_ms: Int,
) -> Result(Answered, Nil) {
  let saved = fn(returned) {
    Ok(installed(tables:, change:, items:, currencies:, returned:, now_unix_ms:))
  }
  let not_made = fn(level, why) {
    Ok(
      Answered(items:, currencies:, effects: [
        inventory.Log(
          level:,
          text: named(change:) <> " changed nothing: " <> why,
        ),
        inventory.Send(frame: result_frame(result: UnknownError)),
      ]),
    )
  }
  case answer, change.made {
    store.ItemsSaved, None -> saved([])
    store.ItemMade(item_guid:), Some(store.Returned(item2_id:, stack:)) ->
      item_placement.made_held(item2_id:, make: [stack])
      |> list.map(fn(item) { HeldItem(..item, item_guid:) })
      |> saved
    store.ItemsNotSaved, _ ->
      not_made(
        LogWarning,
        "a later login holds the character, or the item, the runes or the credits are not as the server held them",
      )
    store.SaveRefused(constraint:), _ ->
      not_made(
        LogError,
        "the store refused the change by the constraint " <> constraint,
      )
    store.ItemsSaved, Some(_)
    | store.ItemMade(..), None
    | store.CurrencySet(..), _
    | store.StacksMade(..), _
    | store.Bought(..), _
    | store.Sold(..), _
    | store.TurnedIn(..), _
    | store.DailyLoginClaimed(..), _
    | store.RewardTrackClaimed(..), _
    | store.RewardTrackAlreadyClaimed(..), _
    | store.DailyLoginAlreadyClaimed(..), _
    -> Error(Nil)
  }
}

/// What a saved change leaves, `returned` the rune that came out as an item, none for a
/// change that takes none out. The frames: each stack lowered or gone, the item's flags
/// when any is set, the rune that came out, what is left of the credits, the item's runes
/// and the result, in that order.
fn installed(
  tables tables: table_store.Tables,
  change change: Change,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  returned returned: List(HeldItem),
  now_unix_ms now_unix_ms: Int,
) -> Answered {
  let Change(item: host, flags_set:, runes:, taken:, paid:, ..) = change
  let item_flags = int.bitwise_or(host.words.item_flags, flags_set)
  let changed =
    inventory.lowered(items:, taken:)
    |> inventory.changed(guid: host.item_guid, with: fn(item) {
      HeldItem(
        ..item,
        words: ItemWords(..item.words, item_flags:, runes: Some(runes)),
      )
    })
    |> list.append(returned)
  let #(currencies, payment) = case paid {
    Some(store.CurrencyChange(currency_type_id:, after:, ..)) -> #(
      currency.with_amount(currencies:, currency_type_id:, total: after),
      [currency.changed_frame(currency_type_id:, total: after)],
    )
    None -> #(currencies, [])
  }
  let frames =
    list.flatten([
      list.map(taken, inventory.lowered_frame(_, reason: item_frame.crafting)),
      case flags_set {
        0 -> []
        _ -> [
          inventory.item_flags_changed_frame(guid: host.item_guid, item_flags:),
        ]
      },
      list.map(returned, fn(item) {
        item_frame.held_item_frame(
          tables:,
          item:,
          now_unix_ms:,
          reason: item_frame.crafting,
        )
      }),
      payment,
      [runes_frame(guid: host.item_guid, runes:), result_frame(result: Success)],
    ])
  Answered(
    items: changed,
    currencies:,
    effects: list.map(frames, inventory.Send),
  )
}

fn runes_frame(guid guid: Int, runes runes: store.ItemRunes) -> Frame {
  let body =
    bit_stream.must(
      ItemRunesChanged(
        item_guid: guid,
        rune_slots: runes.slot_word,
        rune_item_ids: runes.rune_item_ids,
      ),
      item_runes_changed.encode,
    )
  Frame(message_id: item_runes_changed.message_id, body:)
}

/// The 0x085D with the result code.
fn result_frame(result result: CodeEnumTradeskillResult) -> Frame {
  Frame(
    message_id: rune_result.message_id,
    body: bit_stream.must(RuneResult(result:), rune_result.encode),
  )
}
