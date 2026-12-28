//// The requests that shape an item's rune slots: add a slot (0x0859), take a rune out
//// (0x085A) and reroll the type of an empty slot (0x085C). Each gives the change the store
//// is asked to save (`rune_install.Change`) or why it is refused, and a refusal takes
//// nothing. The codes are `CodeEnumTradeskillResult`. The messages of these and of a fill
//// (0x085B) are read here (`received`).
////
//// ```
//// a message ─▶ received ─▶ Fill (0x085B) ─▶ rune_install.plan
////                       └▶ Shape ─▶ Draw (0x0859, 0x085C) ─▶ plan ─▶ Change or Refusal
////
//// Either plan's Change ─▶ rune_install.request ─▶ the store ─▶ rune_install.answered
//// ```
////
//// - The item is armor or a weapon, worn or in the bags, else InvalidItem. No request of
////   these binds it.
//// - A chosen element and a payment in service tokens are refused with InsufficentFund: the
////   server takes no token for a rune.
//// - **Add**: one slot more, of one of the six elements, never Fusion, up to the most the
////   item may have (0x14040efb0), else RuneSlotLimit. An item below the level of rune slots
////   has none to add.
//// - **Clear**: an empty slot is MissingRune. The rune is destroyed for nothing, or comes
////   back to the bags for credits; bags with no place for it are refused with the item error
////   of a full inventory, a guess, as no result code says it.
//// - **Reroll**: an empty slot takes one of the other five elements. A filled slot is
////   RuneExists, and a slot the item lacks or a Fusion slot InvalidSlot, both guesses. A
////   slot whose type the item's row fixes is rerolled as any other, because the client
////   allows every slot with no rune (0x1405a24f0).
//// - The costs are the client's (`rune_cost`), in credits, else InsufficentFund.

import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/inventory
import genesis_prime/character/item/rune_install.{
  type Change, type Refusal, BagsFull, Change, Refused,
}
import genesis_prime/data/message/code_enum_tradeskill_result.{
  type CodeEnumTradeskillResult, InsufficentFund, InvalidItem, InvalidSlot,
  MissingRune, RuneExists, RuneSlotLimit,
}
import genesis_prime/data/message/rune_install_request.{type RuneInstallRequest}
import genesis_prime/data/message/rune_slots_asked
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/random
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/rune_cost.{type Costs}
import genesis_prime/shared/item/sent_words
import gleam/bool
import gleam/list
import gleam/option.{None, Some}
import gleam/result

/// What a message of the client about rune slots asks for.
pub type Received {
  /// Runes put into the slots, which `rune_install.plan` judges.
  Fill(message: RuneInstallRequest)
  /// A change of the slots themselves, which `plan` judges.
  Shape(asked: Asked)
}

/// What the client asks of one of an item's rune slots. `by_token`: paid with service
/// tokens; the client chooses an element only for them.
pub type Asked {
  Add(item_guid: Int, by_token: Bool)
  /// The rune of the slot counted from 0, recovered or destroyed.
  Clear(item_guid: Int, by_token: Bool, slot: Int, recover: Bool)
  /// The slot counted from 0, its element rolled.
  Reroll(item_guid: Int, by_token: Bool, slot: Int)
}

/// What the client's message asks.
pub fn received(asked asked: rune_slots_asked.RuneSlotsAsked) -> Received {
  case asked {
    rune_slots_asked.RuneInstallRequest(message:) -> Fill(message:)
    rune_slots_asked.RuneSlotAddRequest(message:) ->
      Shape(Add(
        item_guid: message.item_guid,
        // A request whose bit is 0 and whose element is not is none the client sends.
        by_token: message.element_chosen == 1 || message.element != 0,
      ))
    rune_slots_asked.RuneSlotClearRequest(message:) ->
      Shape(Clear(
        item_guid: message.item_guid,
        by_token: message.service_token == 1,
        slot: message.slot,
        recover: message.recover == 1,
      ))
    rune_slots_asked.RuneSlotRerollRequest(message:) ->
      Shape(Reroll(
        item_guid: message.item_guid,
        by_token: message.element != 0,
        slot: message.slot,
      ))
  }
}

/// The bytes of entropy the request's roll takes: a word for an element.
pub fn entropy_needed(asked asked: Asked) -> Int {
  case asked {
    Add(..) | Reroll(..) -> random.word_bytes
    Clear(..) -> 0
  }
}

/// The item of a request as it is held, with its row, the rune slot word it is sent with,
/// the rune in each of its slots, 0 in an empty one, and the costs of its slots.
type Shaped {
  Shaped(
    item: HeldItem,
    row: Item2,
    word: Int,
    runes: List(Int),
    level: Int,
    costs: Costs,
    credits: Int,
  )
}

/// What `asked` changes for the character that holds `items` and `currencies`, its element
/// rolled from `entropy`, which is `entropy_needed` long.
pub fn plan(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  currencies currencies: Currencies,
  asked asked: Asked,
  entropy entropy: BitArray,
) -> Result(Change, Refusal) {
  use #(item, row) <- result.try(rune_install.host(
    tables:,
    items:,
    guid: asked.item_guid,
  ))
  use <- bool.guard(
    when: !item_property.is_armor_or_weapon(family: row.item2_family_id),
    return: refused(InvalidItem),
  )
  use <- bool.guard(when: asked.by_token, return: refused(InsufficentFund))
  let level =
    sent_words.power_level(tables:, item: row, crafted: item.words.crafted)
  let sent =
    sent_words.of(
      tables:,
      item2_id: item.item2_id,
      item_guid: item.item_guid,
      words: item.words,
    )
  let shaped =
    Shaped(
      item:,
      row:,
      word: sent.rune_slots,
      runes: rune_install.padded(
        ids: sent.rune_item_ids,
        slots: list.length(sent_words.rune_types(word: sent.rune_slots)),
      ),
      level:,
      costs: rune_cost.of(tables:, quality: row.item_quality_id, level:),
      credits: currency.credits(currencies:),
    )
  case asked {
    Add(..) -> add(tables:, shaped:, entropy:)
    Clear(slot:, recover:, ..) ->
      clear(tables:, items:, shaped:, slot:, recover:)
    Reroll(slot:, ..) -> reroll(shaped:, slot:, entropy:)
  }
}

fn refused(code: CodeEnumTradeskillResult) -> Result(Change, Refusal) {
  Error(Refused(code))
}

/// The change of `shaped` to the slot word `word` and the runes `ids`, for `cost` credits.
fn change(
  shaped shaped: Shaped,
  word word: Int,
  ids ids: List(Int),
  cost cost: Int,
) -> Result(Change, Refusal) {
  use <- bool.guard(
    when: cost > shaped.credits,
    return: refused(InsufficentFund),
  )
  Ok(Change(
    item: shaped.item,
    flags_set: 0,
    runes: store.ItemRunes(slot_word: word, rune_item_ids: ids),
    taken: [],
    paid: case cost {
      0 -> None
      _ ->
        Some(store.CurrencyChange(
          currency_type_id: currency.credits_type,
          held: shaped.credits,
          after: shaped.credits - cost,
        ))
    },
    made: None,
  ))
}

/// The element a roll of `entropy` takes among `choices`.
fn rolled(choices choices: List(Int), entropy entropy: BitArray) -> Int {
  let word = random.first_word(bytes: entropy)
  let place = random.scaled(word:, count: list.length(choices))
  case list.drop(choices, place) {
    [element, ..] -> element
    [] -> panic as "the place is below the count of the choices"
  }
}

fn add(
  tables tables: table_store.Tables,
  shaped shaped: Shaped,
  entropy entropy: BitArray,
) -> Result(Change, Refusal) {
  let word = shaped.word
  let #(_, most) =
    sent_words.slot_range(tables:, item: shaped.row, level: shaped.level)
  use <- bool.guard(
    when: list.length(sent_words.rune_types(word:)) >= most
      || sent_words.added(word:) >= sent_words.most_added,
    return: refused(RuneSlotLimit),
  )
  change(
    shaped:,
    word: sent_words.with_slot(
      word:,
      kind: rolled(choices: sent_words.elements, entropy:),
    ),
    ids: list.append(shaped.runes, [0]),
    cost: shaped.costs.add,
  )
}

/// The type and the rune of the slot counted from 0, `Error` for a slot the item lacks.
fn slot_of(
  shaped shaped: Shaped,
  slot slot: Int,
) -> Result(#(Int, Int), Refusal) {
  sent_words.rune_types(word: shaped.word)
  |> list.zip(shaped.runes)
  |> list.drop(slot)
  |> list.first
  |> result.replace_error(Refused(InvalidSlot))
}

fn clear(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  shaped shaped: Shaped,
  slot slot: Int,
  recover recover: Bool,
) -> Result(Change, Refusal) {
  use #(_, rune_id) <- result.try(slot_of(shaped:, slot:))
  use <- bool.guard(when: rune_id == 0, return: refused(MissingRune))
  let ids =
    list.index_map(shaped.runes, fn(id, index) {
      case index == slot {
        True -> 0
        False -> id
      }
    })
  let cost = case recover {
    True -> shaped.costs.recover
    False -> 0
  }
  use emptied <- result.try(change(shaped:, word: shaped.word, ids:, cost:))
  use <- bool.guard(when: !recover, return: Ok(emptied))
  let size = case inventory.size(items:, tables:) {
    Ok(size) -> size
    Error(reason) ->
      panic as {
        "a worn bag has its Item2 row: " <> inventory.describe(refusal: reason)
      }
  }
  case
    inventory.empty_slots(
      items:,
      location: bank_place.inventory_location,
      size:,
    )
  {
    [bag_index, ..] ->
      Ok(
        Change(
          ..emptied,
          made: Some(store.Returned(
            item2_id: Item2Id(rune_id),
            stack: store.NewStack(
              location: bank_place.inventory_location,
              bag_index:,
              stack_count: 1,
              words: store.plain_words,
            ),
          )),
        ),
      )
    [] -> Error(BagsFull(guid: shaped.item.item_guid))
  }
}

fn reroll(
  shaped shaped: Shaped,
  slot slot: Int,
  entropy entropy: BitArray,
) -> Result(Change, Refusal) {
  use #(kind, rune_id) <- result.try(slot_of(shaped:, slot:))
  use <- bool.guard(when: rune_id != 0, return: refused(RuneExists))
  use <- bool.guard(
    when: kind == sent_words.fusion,
    return: refused(InvalidSlot),
  )
  let choices =
    list.filter(sent_words.elements, fn(element) { element != kind })
  change(
    shaped:,
    word: sent_words.retyped(
      word: shaped.word,
      slot:,
      kind: rolled(choices:, entropy:),
    ),
    ids: shaped.runes,
    cost: shaped.costs.reroll,
  )
}
