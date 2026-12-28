//// The requests that shape an item's rune slots: add a slot (0x0859), take a rune out
//// (0x085A) and reroll the type of an empty slot (0x085C). Each gives the change the store
//// is asked to save (`rune_install.Change`) or why it is refused, and a refusal takes
//// nothing. The codes are `CodeEnumTradeskillResult`.
////
//// ```
//// 0x0859, 0x085C ─▶ Draw ─▶ plan ─▶ Change ─▶ store.ChangeItemRunes ─▶ rune_install.installed
//// 0x085A ─────────────────▶ plan      └─▶ Refusal ─▶ 0x085D, or the bags' 0x0106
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
////   RuneExists, and a slot the item lacks or a Fusion slot InvalidSlot, both guesses.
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
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/random
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/rune_cost.{type Costs}
import genesis_prime/shared/item/sent_words.{type SentWords}
import gleam/bool
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string

/// The types a slot the server rolls may take: the six elements, never Fusion.
const elements = [1, 2, 3, 4, 5, 6]

const fusion = 7

/// The most a word's count of added slots holds (0x14040bcd0).
const most_added = 7

/// What the client asks of one of an item's rune slots.
pub type Asked {
  /// `chosen` when the request names an element.
  Add(item_guid: Int, chosen: Bool)
  /// The rune of the slot counted from 0, recovered or destroyed.
  Clear(item_guid: Int, slot: Int, recover: Bool, service_token: Bool)
  /// `element` 0 for a random one.
  Reroll(item_guid: Int, slot: Int, element: Int)
}

/// The bytes of entropy the request's roll takes: a word for an element.
pub fn entropy_needed(asked asked: Asked) -> Int {
  case asked {
    Add(..) | Reroll(..) -> random.word_bytes
    Clear(..) -> 0
  }
}

/// The item of a request as it is held, with its row, the words it is sent with and the
/// costs of its slots.
type Shaped {
  Shaped(
    item: HeldItem,
    row: Item2,
    sent: SentWords,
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
  now_unix_ms now_unix_ms: Int,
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
  use <- bool.guard(when: by_token(asked), return: refused(InsufficentFund))
  let level =
    sent_words.power_level(tables:, item: row, crafted: item.words.crafted)
  let shaped =
    Shaped(
      item:,
      row:,
      sent: sent_words.of(
        tables:,
        item2_id: item.item2_id,
        item_guid: item.item_guid,
        words: item.words,
      ),
      level:,
      costs: rune_cost.of(tables:, quality: row.item_quality_id, level:),
      credits: currency.credits(currencies:),
    )
  case asked {
    Add(..) -> add(tables:, shaped:, entropy:)
    Clear(slot:, recover:, ..) ->
      clear(tables:, items:, shaped:, slot:, recover:, now_unix_ms:)
    Reroll(slot:, ..) -> reroll(shaped:, slot:, entropy:)
  }
}

/// Whether the request is paid with service tokens: the client chooses an element only for
/// tokens.
fn by_token(asked: Asked) -> Bool {
  case asked {
    Add(chosen:, ..) -> chosen
    Clear(service_token:, ..) -> service_token
    Reroll(element:, ..) -> element != 0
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
        Some(store.Debit(
          currency_type_id: currency.credits_type,
          held: shaped.credits,
          cost:,
        ))
    },
    made: None,
  ))
}

/// The rune in each slot of the item, 0 in an empty one.
fn runes_held(shaped: Shaped) -> List(Int) {
  case shaped.sent.rune_item_ids {
    [] ->
      list.repeat(
        0,
        list.length(sent_words.rune_types(word: shaped.sent.rune_slots)),
      )
    ids -> ids
  }
}

/// The element a roll of `entropy` takes among `choices`.
fn rolled(choices choices: List(Int), entropy entropy: BitArray) -> Int {
  let word = case random.words(bytes: entropy) {
    [word, ..] -> word
    [] -> panic as "an element's roll takes a word"
  }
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
  let word = shaped.sent.rune_slots
  let #(_, most) =
    sent_words.slot_range(tables:, item: shaped.row, level: shaped.level)
  use <- bool.guard(
    when: list.length(sent_words.rune_types(word:)) >= most
      || sent_words.added(word:) >= most_added,
    return: refused(RuneSlotLimit),
  )
  change(
    shaped:,
    word: sent_words.with_slot(word:, kind: rolled(choices: elements, entropy:)),
    ids: list.append(runes_held(shaped), [0]),
    cost: shaped.costs.add,
  )
}

/// The type and the rune of the slot counted from 0, `Error` for a slot the item lacks.
fn slot_of(
  shaped shaped: Shaped,
  slot slot: Int,
) -> Result(#(Int, Int), Refusal) {
  sent_words.rune_types(word: shaped.sent.rune_slots)
  |> list.zip(runes_held(shaped))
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
  now_unix_ms now_unix_ms: Int,
) -> Result(Change, Refusal) {
  use #(_, rune_id) <- result.try(slot_of(shaped:, slot:))
  use <- bool.guard(when: rune_id == 0, return: refused(MissingRune))
  let ids =
    list.index_map(runes_held(shaped), fn(id, index) {
      case index == slot {
        True -> 0
        False -> id
      }
    })
  let cost = case recover {
    True -> shaped.costs.recover
    False -> 0
  }
  use emptied <- result.try(change(
    shaped:,
    word: shaped.sent.rune_slots,
    ids:,
    cost:,
  ))
  use <- bool.guard(when: !recover, return: Ok(emptied))
  let item2_id = Item2Id(rune_id)
  let size = case inventory.size(items:, tables:) {
    Ok(size) -> size
    Error(reason) ->
      panic as { "a worn bag has its Item2 row: " <> string.inspect(reason) }
  }
  // The rune is one an install took, so its row exists.
  case
    inventory.placed(
      items:,
      item2_id:,
      size:,
      limit: 1,
      wanted: 1,
      words: store.plain_words,
      now_unix_ms:,
      joins: False,
    )
  {
    Ok(#(_, [stack])) ->
      Ok(Change(..emptied, made: Some(store.Returned(item2_id:, stack:))))
    _ -> Error(BagsFull(guid: shaped.item.item_guid))
  }
}

fn reroll(
  shaped shaped: Shaped,
  slot slot: Int,
  entropy entropy: BitArray,
) -> Result(Change, Refusal) {
  use #(kind, rune_id) <- result.try(slot_of(shaped:, slot:))
  use <- bool.guard(when: rune_id != 0, return: refused(RuneExists))
  use <- bool.guard(when: kind == fusion, return: refused(InvalidSlot))
  let choices = list.filter(elements, fn(element) { element != kind })
  change(
    shaped:,
    word: sent_words.retyped(
      word: shaped.sent.rune_slots,
      slot:,
      kind: rolled(choices:, entropy:),
    ),
    ids: runes_held(shaped),
    cost: shaped.costs.reroll,
  )
}
