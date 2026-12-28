//// The character's rule over the three requests that shape an item's rune slots: add a slot
//// (0x0859), clear a rune (0x085A) and reroll an empty slot (0x085C). Expected values come from
//// these places.
//// - The costs: the client's own functions (`0x140513cc0`, `0x140513f30`, `0x1405143c0`,
////   `0x140514170`), emulated with the GameFormula rows and each quality's runeCostMultiplier.
//// - The slots an item has and may have: `0x14040efb0`; the slot word: `0x14040bcd0`, whose bits
////   3 to 5 are the slots added.
//// - A chosen element and a token are paid with service tokens (`opcode.0x859`,
////   `opcode.0x85a`, `opcode.0x85c`), which the server refuses by decision.
//// - The codes are `CodeEnumTradeskillResult`. Refusing a reroll of a Fusion slot is a
////   decision; a reroll takes one of the other five elements, after the client's texts and
////   bezgelor's rule. The codes of a slot the item lacks and of a Fusion slot are this
////   project's guesses.
//// - The hosts are those `support/rune_support` names: 11642 is of quality 4 and level 10 with
////   two slots of a most of three, 84804 of quality 3 and level 5 with one of two, 69754 of
////   quality 6 and level 100 with its five.

import character/character_loot_support
import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/item/inventory
import genesis_prime/character/message as character_message
import genesis_prime/data/message/client_request
import genesis_prime/data/message/code_enum_tradeskill_result.{
  type CodeEnumTradeskillResult, InsufficentFund, InvalidItem, InvalidSlot,
  MissingRune, RuneExists, RuneSlotLimit, Success, UnknownError,
}
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_runes_changed
import genesis_prime/data/message/rune_result
import genesis_prime/data/message/rune_slot_add_request.{RuneSlotAddRequest}
import genesis_prime/data/message/rune_slot_clear_request.{RuneSlotClearRequest}
import genesis_prime/data/message/rune_slot_reroll_request.{
  RuneSlotRerollRequest,
}
import genesis_prime/data/message/rune_slots_asked
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{type HeldItem, HeldItem, ItemWords}
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/rune_cost.{Costs}
import genesis_prime/shared/item/sent_words
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/fixture_tables
import support/mail_support
import support/planted_table.{Integer}
import support/rune_support
import tools/owned_test

/// The costs of an add, a recovery and a reroll of the host 11642, 84804 and 69754.
const legs_costs = Costs(add: 3000, recover: 9000, reroll: 600)

const chest_costs = Costs(add: 1_664_300, recover: 4_992_900, reroll: 283_000)

const purse = 10_000_000

/// The message ids of the answers.
const answer_ids = [
  item_added.message_id,
  currency_changed.message_id,
  item_runes_changed.message_id,
  rune_result.message_id,
]

/// A warrior of level 50 entered holding `items` and `credits`.
fn entered(
  items items: List(HeldItem),
  credits credits: Int,
) -> #(character.State, Rules) {
  entered_on(tables: fixture_tables.shared(), items:, credits:)
}

/// A warrior of level 50 entered holding `items` and `credits`, under `tables`.
fn entered_on(
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  credits credits: Int,
) -> #(character.State, Rules) {
  let #(state, rules) =
    rune_support.entered_on(tables:, class: 1, level: 50, items:)
  #(mail_support.holding(state:, credits:), rules)
}

fn adds(
  guid guid: Int,
  chosen chosen: Int,
  element element: Int,
) -> character_message.Message {
  rune_support.sends(
    intent_character.AfterUnit(
      client_request.RuneSlots(
        rune_slots_asked.RuneSlotAddRequest(RuneSlotAddRequest(
          item_guid: guid,
          element_chosen: chosen,
          element:,
        )),
      ),
    ),
  )
}

fn clears(
  guid guid: Int,
  slot slot: Int,
  recover recover: Int,
  token token: Int,
) -> character_message.Message {
  rune_support.sends(
    intent_character.AfterUnit(
      client_request.RuneSlots(
        rune_slots_asked.RuneSlotClearRequest(RuneSlotClearRequest(
          item_guid: guid,
          slot:,
          recover:,
          service_token: token,
        )),
      ),
    ),
  )
}

fn rerolls(
  guid guid: Int,
  slot slot: Int,
  element element: Int,
) -> character_message.Message {
  rune_support.sends(
    intent_character.AfterUnit(
      client_request.RuneSlots(
        rune_slots_asked.RuneSlotRerollRequest(RuneSlotRerollRequest(
          item_guid: guid,
          slot:,
          element:,
        )),
      ),
    ),
  )
}

/// The host's draw of the word `word`, which a roll of an element takes.
fn drew(word word: Int) -> character_message.Message {
  character_message.Drawn(entropy: <<word:size(32)>>)
}

fn answer(answer answer: store.ItemsAnswer) -> character_message.Message {
  character_message.Answered(outcome: Answered(answer: store.ForItems(answer:)))
}

fn answers(outs outs: List(Out)) -> List(Frame) {
  rune_support.written_of(outs:, ids: answer_ids)
}

/// Whether the request is refused with `code`, after the draw an add or a reroll makes: the
/// client is told the code and nothing else, the store is not asked and nothing is taken.
fn refused(
  state state: character.State,
  rules rules: Rules,
  message message: character_message.Message,
  code code: CodeEnumTradeskillResult,
) -> Bool {
  let #(drawing, first) = driver.steps(state:, rules:, messages: [message])
  let #(after, outs) = case list.any(first, character_loot_support.is_draw) {
    True -> driver.steps(state: drawing, rules:, messages: [drew(word: 0)])
    False -> #(drawing, first)
  }
  rune_support.asked(outs:) == Error(Nil)
  && answers(outs:) == [rune_support.result_frame(result: code)]
  && after.items == state.items
  && after.currencies == state.currencies
}

fn legs() -> HeldItem {
  rune_support.worn(guid: 60, item2_id: 11_642, index: 1)
}

fn chest(ids ids: List(Int)) -> HeldItem {
  rune_support.holding(
    item: rune_support.worn(guid: 60, item2_id: 69_754, index: 0),
    types: rune_support.chest_types,
    ids:,
  )
}

/// The slot types the client is sent for the item as it is held.
fn types_of(rules rules: Rules, item item: HeldItem) -> List(Int) {
  sent_words.of(
    tables: rules.tables,
    item2_id: item.item2_id,
    item_guid: item.item_guid,
    words: item.words,
  ).rune_slots
  |> sent_words.rune_types
}

/// The slot word of these types with `added` slots added.
fn word(types types: List(Int), added added: Int) -> Int {
  int.bitwise_or(rune_support.word(types:), int.bitwise_shift_left(added, 3))
}

/// The request that changes `item`, with what it pays and gives back.
fn change(
  state state: character.State,
  rules rules: Rules,
  item item: HeldItem,
  runes runes: store.ItemRunes,
  cost cost: Int,
  made made: option.Option(store.Returned),
) -> store.Request {
  let paid = case cost {
    0 -> None
    _ ->
      Some(store.CurrencyChange(
        currency_type_id: currency.credits_type,
        held: currency.credits(currencies: state.currencies),
        after: currency.credits(currencies: state.currencies) - cost,
      ))
  }
  store.Items(store.ChangeItemRunes(
    account_id: rules.account_id,
    character_id: state.character_id,
    session_epoch: state.saves.session_epoch,
    item:,
    flags_set: 0,
    runes:,
    taken: [],
    paid:,
    made:,
  ))
}

pub fn rune_shape_costs_equal_the_clients_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // Quality, power level, add, recovery, reroll.
  list.each(
    [
      #(3, 10, 2600, 7800, 500),
      #(3, 50, 147_400, 442_200, 25_100),
      #(3, 70, 422_700, 1_268_100, 71_900),
      #(5, 10, 3300, 9900, 600),
      #(5, 50, 192_700, 578_100, 32_800),
      #(5, 70, 552_700, 1_658_100, 94_000),
      #(7, 10, 4900, 14_700, 900),
      #(7, 50, 283_300, 849_900, 48_200),
      #(7, 70, 812_800, 2_438_400, 138_200),
      #(4, 10, 3000, 9000, 600),
      #(3, 5, 1200, 3600, 300),
      #(6, 100, 1_664_300, 4_992_900, 283_000),
    ],
    fn(vector) {
      let #(quality, level, add, recover, reroll) = vector
      assert rune_cost.of(tables:, quality:, level:)
        == Costs(add:, recover:, reroll:)
        as { int.to_string(quality) <> " at " <> int.to_string(level) }
    },
  )
}

pub fn rune_slot_add_puts_one_slot_and_keeps_the_others_test() -> Nil {
  use <- owned_test.run(60_000)
  let host = legs()
  let #(state, rules) = entered(items: [host], credits: purse)
  let held = types_of(rules:, item: host)
  assert list.length(held) == 2
  // The highest bit alone is the middle of the six elements' range: Fire.
  let #(drawing, outs) =
    driver.steps(state:, rules:, messages: [
      adds(guid: 60, chosen: 0, element: 0),
    ])
  assert list.contains(outs, character_out.Draw(count: 4))
  let #(waiting, outs) =
    driver.steps(state: drawing, rules:, messages: [drew(word: 0x80000000)])
  let runes =
    store.ItemRunes(
      slot_word: word(types: list.append(held, [rune_support.fire]), added: 1),
      rune_item_ids: [0, 0, 0],
    )
  assert rune_support.asked(outs:)
    == Ok(change(
      state:,
      rules:,
      item: host,
      runes:,
      cost: legs_costs.add,
      made: None,
    ))
  assert answers(outs:) == []
  let #(added, outs) =
    driver.steps(state: waiting, rules:, messages: [
      answer(answer: store.ItemsSaved),
    ])
  assert answers(outs:)
    == [
      currency.changed_frame(
        currency_type_id: currency.credits_type,
        total: purse - legs_costs.add,
      ),
      rune_support.runes_frame(guid: 60, word: runes.slot_word, ids: [0, 0, 0]),
      rune_support.result_frame(result: Success),
    ]
  assert added.items
    == [HeldItem(..host, words: ItemWords(..host.words, runes: Some(runes)))]
  assert currency.credits(currencies: added.currencies)
    == purse - legs_costs.add
}

pub fn rune_slot_add_is_refused_and_takes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let add = adds(guid: 60, chosen: 0, element: 0)
  let #(state, rules) = entered(items: [chest([0, 0, 0, 0, 0])], credits: purse)
  assert refused(state:, rules:, message: add, code: RuneSlotLimit)
    as "the chest has its most"
  // The legs take one slot, and then hold their most.
  let #(state, rules) = entered(items: [legs()], credits: purse)
  let #(full, _) =
    driver.steps(state:, rules:, messages: [
      add,
      drew(word: 0),
      answer(answer: store.ItemsSaved),
    ])
  assert refused(state: full, rules:, message: add, code: RuneSlotLimit)
    as "the added slot counts"
  let #(state, rules) = entered(items: [legs()], credits: legs_costs.add - 1)
  assert refused(state:, rules:, message: add, code: InsufficentFund)
  let #(state, rules) = entered(items: [legs()], credits: legs_costs.add)
  let #(_, outs) = driver.steps(state:, rules:, messages: [add, drew(word: 0)])
  assert rune_support.asked(outs:) != Error(Nil) as "the exact amount pays"
  let banked = HeldItem(..legs(), location: 2, bag_index: 0)
  let #(state, rules) = entered(items: [banked], credits: purse)
  assert refused(state:, rules:, message: add, code: InvalidItem)
    as "an item in the bank is not shaped"
  let rune = rune_support.in_bag(guid: 60, item2_id: 78_240, index: 0)
  let #(state, rules) = entered(items: [rune], credits: purse)
  assert refused(state:, rules:, message: add, code: InvalidItem)
    as "a rune is neither armor nor a weapon"
  use tables <- fixture_tables.changed(table: "Item2", id: 11_642, with: [
    #("powerLevel", Integer(4)),
  ])
  let #(state, rules) = entered_on(tables:, items: [legs()], credits: purse)
  assert refused(state:, rules:, message: add, code: RuneSlotLimit)
    as "below level 5 an item has no slot"
}

pub fn rune_shape_by_service_token_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let held = chest([78_240, 0, 0, 0, 0])
  let #(state, rules) = entered(items: [held], credits: purse)
  list.each(
    [
      adds(guid: 60, chosen: 1, element: 7),
      adds(guid: 60, chosen: 0, element: 7),
      clears(guid: 60, slot: 0, recover: 1, token: 1),
      clears(guid: 60, slot: 0, recover: 0, token: 1),
      rerolls(guid: 60, slot: 1, element: 7),
    ],
    fn(message) {
      assert refused(state:, rules:, message:, code: InsufficentFund)
    },
  )
}

pub fn rune_destroy_empties_the_slot_for_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let held = chest([78_240, 78_250, 0, 0, 0])
  let #(state, rules) = entered(items: [held], credits: 0)
  let destroy = fn(slot) { clears(guid: 60, slot:, recover: 0, token: 0) }
  assert refused(state:, rules:, message: destroy(2), code: MissingRune)
    as "the slot is empty"
  assert refused(state:, rules:, message: destroy(5), code: InvalidSlot)
    as "the item has five"
  assert refused(state:, rules:, message: destroy(8), code: InvalidSlot)
  let #(waiting, outs) = driver.steps(state:, rules:, messages: [destroy(1)])
  let runes =
    store.ItemRunes(
      slot_word: rune_support.word(types: rune_support.chest_types),
      rune_item_ids: [78_240, 0, 0, 0, 0],
    )
  assert rune_support.asked(outs:)
    == Ok(change(state:, rules:, item: held, runes:, cost: 0, made: None))
  let #(emptied, outs) =
    driver.steps(state: waiting, rules:, messages: [
      answer(answer: store.ItemsSaved),
    ])
  assert answers(outs:)
    == [
      rune_support.runes_frame(
        guid: 60,
        word: runes.slot_word,
        ids: runes.rune_item_ids,
      ),
      rune_support.result_frame(result: Success),
    ]
  assert emptied.items
    == [HeldItem(..held, words: ItemWords(..held.words, runes: Some(runes)))]
}

pub fn rune_recover_places_the_rune_and_takes_credits_test() -> Nil {
  use <- owned_test.run(60_000)
  let held = chest([78_240, 0, 0, 0, 0])
  let other = rune_support.in_bag(guid: 61, item2_id: 78_250, index: 0)
  let recover = clears(guid: 60, slot: 0, recover: 1, token: 0)
  let #(state, rules) = entered(items: [held, other], credits: purse)
  let runes =
    store.ItemRunes(
      slot_word: rune_support.word(types: rune_support.chest_types),
      rune_item_ids: [0, 0, 0, 0, 0],
    )
  let made =
    store.Returned(
      item2_id: Item2Id(78_240),
      stack: store.NewStack(
        location: 1,
        bag_index: 1,
        stack_count: 1,
        words: store.plain_words,
      ),
    )
  let #(waiting, outs) = driver.steps(state:, rules:, messages: [recover])
  assert rune_support.asked(outs:)
    == Ok(change(
      state:,
      rules:,
      item: held,
      runes:,
      cost: chest_costs.recover,
      made: Some(made),
    ))
  let #(recovered, outs) =
    driver.steps(state: waiting, rules:, messages: [
      answer(answer: store.ItemMade(item_guid: 900)),
    ])
  let rune = rune_support.in_bag(guid: 900, item2_id: 78_240, index: 1)
  let rune = HeldItem(..rune, words: store.plain_words)
  assert answers(outs:)
    == [
      item_frame.held_item_frame(
        tables: rules.tables,
        item: rune,
        now_unix_ms: step.unix_milliseconds(now: world_entry_support.now()),
        reason: item_frame.crafting,
      ),
      currency.changed_frame(
        currency_type_id: currency.credits_type,
        total: purse - chest_costs.recover,
      ),
      rune_support.runes_frame(
        guid: 60,
        word: runes.slot_word,
        ids: runes.rune_item_ids,
      ),
      rune_support.result_frame(result: Success),
    ]
  assert recovered.items
    == [
      HeldItem(..held, words: ItemWords(..held.words, runes: Some(runes))),
      other,
      rune,
    ]
  assert currency.credits(currencies: recovered.currencies)
    == purse - chest_costs.recover
  let #(state, rules) = entered(items: [held], credits: chest_costs.recover - 1)
  assert refused(state:, rules:, message: recover, code: InsufficentFund)
  // The 16 slots of the bags are full: no rune comes out.
  let filling =
    int.range(from: 0, to: 16, with: [], run: fn(items, index) {
      [
        rune_support.in_bag(guid: 100 + index, item2_id: 78_250, index:),
        ..items
      ]
    })
  let #(state, rules) = entered(items: [held, ..filling], credits: purse)
  let #(after, outs) = driver.steps(state:, rules:, messages: [recover])
  assert rune_support.asked(outs:) == Error(Nil)
  assert mail_support.written(outs:)
    |> list.contains(inventory.failed(guid: 60, code: inventory.inventory_full))
  assert after.items == state.items && after.currencies == state.currencies
}

pub fn rune_reroll_gives_another_element_test() -> Nil {
  use <- owned_test.run(60_000)
  let types = [rune_support.fire, rune_support.water]
  let held = rune_support.holding(item: legs(), types:, ids: [0, 0])
  let #(state, rules) = entered(items: [held], credits: purse)
  // The lowest word takes the first of the other five, the highest the last.
  list.each(
    [
      #(0, rune_support.air),
      #(0x80000000, rune_support.earth),
      #(0xFFFFFFFF, rune_support.life),
    ],
    fn(case_) {
      let #(drawn, element) = case_
      let #(drawing, _) =
        driver.steps(state:, rules:, messages: [
          rerolls(guid: 60, slot: 0, element: 0),
        ])
      let #(waiting, outs) =
        driver.steps(state: drawing, rules:, messages: [drew(word: drawn)])
      let runes =
        store.ItemRunes(
          slot_word: rune_support.word(types: [element, rune_support.water]),
          rune_item_ids: [0, 0],
        )
      assert rune_support.asked(outs:)
        == Ok(change(
          state:,
          rules:,
          item: held,
          runes:,
          cost: legs_costs.reroll,
          made: None,
        ))
      let #(_, outs) =
        driver.steps(state: waiting, rules:, messages: [
          answer(answer: store.ItemsSaved),
        ])
      assert answers(outs:)
        == [
          currency.changed_frame(
            currency_type_id: currency.credits_type,
            total: purse - legs_costs.reroll,
          ),
          rune_support.runes_frame(guid: 60, word: runes.slot_word, ids: [0, 0]),
          rune_support.result_frame(result: Success),
        ]
    },
  )
}

pub fn rune_reroll_is_refused_and_takes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let held = chest([0, 78_240, 0, 0, 0])
  let reroll = fn(slot) { rerolls(guid: 60, slot:, element: 0) }
  let #(state, rules) = entered(items: [held], credits: purse)
  assert refused(state:, rules:, message: reroll(1), code: RuneExists)
    as "the slot holds a rune"
  assert refused(state:, rules:, message: reroll(5), code: InvalidSlot)
    as "the item has five"
  assert refused(state:, rules:, message: reroll(0), code: InvalidSlot)
    as "the first is a Fusion slot"
  let #(state, rules) = entered(items: [held], credits: chest_costs.reroll - 1)
  assert refused(state:, rules:, message: reroll(2), code: InsufficentFund)
}

pub fn a_recovery_the_store_does_not_make_takes_nothing_and_may_be_asked_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) =
    entered(items: [chest([78_240, 0, 0, 0, 0])], credits: purse)
  let recover = clears(guid: 60, slot: 0, recover: 1, token: 0)
  let #(waiting, outs) = driver.steps(state:, rules:, messages: [recover])
  let asked = rune_support.asked(outs:)
  assert asked != Error(Nil) as "the store is asked"
  list.fold(
    [
      store.ItemsNotSaved,
      store.SaveRefused(constraint: "character_item_place_key"),
    ],
    waiting,
    fn(waiting, not_made) {
      let #(after, outs) =
        driver.steps(state: waiting, rules:, messages: [
          answer(answer: not_made),
        ])
      assert answers(outs:) == [rune_support.result_frame(result: UnknownError)]
      assert after.items == state.items
      assert after.currencies == state.currencies
      let #(waiting, outs) =
        driver.steps(state: after, rules:, messages: [recover])
      assert rune_support.asked(outs:) == asked as "the same request again"
      waiting
    },
  )
  Nil
}

pub fn rune_shape_with_no_certain_answer_ends_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = entered(items: [legs()], credits: purse)
  let #(waiting, outs) =
    driver.steps(state:, rules:, messages: [
      adds(guid: 60, chosen: 0, element: 0),
      drew(word: 0),
    ])
  assert rune_support.asked(outs:) != Error(Nil) as "the store is asked"
  let #(_, outs) =
    driver.answered(
      state: waiting,
      rules:,
      outcome: character_ask.NoAnswerInTime,
    )
  assert driver.ends(outs:)
  assert answers(outs:) == [] as "nothing is told of a change not known made"
}
