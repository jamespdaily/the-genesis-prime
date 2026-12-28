//// The character's rule over a request to put runes into an item (0x085B). Expected values come
//// from these places.
//// - `0x14059d250`, the client's sender: the slots in order from the first, 0 for an empty one,
////   in a list no longer than the slots.
//// - `0x14040f1b0`, the fit: the slot's element, the equipped slot flags, the required item
////   level and the PvP flags of Item2. `0x14056afb0`, the install check, asks the equip
////   requirements of the rune and of the item too.
//// - `0x14059ccb0`, the runes the client's window offers: a set rune is once on an item, an item
////   takes one rune with a spell, and a unique rune (bindFlags bit 1) is once among worn items.
//// - The codes are `CodeEnumTradeskillResult`. The code of a list longer than the slots, a
////   filled entry given 0, and the codes of a misfit and of an id that is no rune are
////   bezgelor's; a list with no new rune, and the code of a second rune with a spell, are this
////   project's guesses.
//// - Every rune's maxStackCount is 1, so two runes are two items of the bags.
//// - The items are those `support/rune_support` names; 78240 is a Fire rune, 78250 a Life rune,
////   78632 a Fire set rune, 80982 and 81037 runes with a spell, 90720 a unique Logic rune, 83331
////   a PvP rune of the class 1, 80966 a rune with Item2.flags 0x800.

import character/world_entry_support
import genesis_prime/character/character.{State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_rule.{type Out, type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/inventory
import genesis_prime/character/message as character_message
import genesis_prime/data/message/code_enum_tradeskill_result.{
  type CodeEnumTradeskillResult, DuplicateRune, InvalidItem, InvalidSlot,
  MissingRune, RuneExists, Success, UnknownError,
}
import genesis_prime/data/message/item_move
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/rune_install_request.{RuneInstallRequest}
import genesis_prime/data/message/rune_slots_asked
import genesis_prime/data/table/id.{UnitProperty2Id}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type HeldItem, AccountId, HeldItem, ItemWords,
}
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/sent_words
import gleam/dict
import gleam/float
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import support/character_rule_driver_support as driver
import support/crafted_support
import support/facts_support
import support/fixture_tables
import support/mail_support
import support/path_unlock_support
import support/rune_support
import tools/owned_test

/// The message ids of the four answers: 0x148, 0x17F, 0x567, 0x56D and 0x85D.
const answer_ids = [0x0148, 0x017F, 0x0567, 0x056D, 0x085D]

/// The code of the item error of a unique item or rune (`GameLib.CodeEnumGenericError`).
const item_unique = 30

/// A character of this class and level entered holding `items`.
fn entered_as(
  class class: Int,
  level level: Int,
  items items: List(HeldItem),
) -> #(character.State, Rules) {
  let tables = fixture_tables.shared()
  let held = world_entry_support.character(class:, faction: 167, level:)
  let #(_, played, _) =
    world_entry_support.entry_holding_played(tables:, character: held, items:)
  let rules = world_entry_support.character_rules(character: played, tables:)
  #(State(..played, items:), rules)
}

/// A warrior of level 50 entered holding `items`.
fn entered(items items: List(HeldItem)) -> #(character.State, Rules) {
  entered_as(class: 1, level: 50, items:)
}

fn sends(intent: intent_character.Intent) -> character_message.Message {
  character_message.Forwarded(seq: 1, intent:, facts: facts_support.none())
}

fn installs(guid guid: Int, ids ids: List(Int)) -> character_message.Message {
  sends(
    intent_character.RuneSlots(
      rune_slots_asked.RuneInstallRequest(RuneInstallRequest(
        item_guid: guid,
        rune_item_ids: ids,
      )),
    ),
  )
}

fn moves_to_slot(from from: Int, to to: Int) -> character_message.Message {
  sends(
    intent_character.Inventory(
      inventory.MoveRequested(item_move.ItemMove(
        from: ItemPlace(location: 1, bag_index: from),
        to: ItemPlace(location: 0, bag_index: to),
      )),
    ),
  )
}

fn saved() -> character_message.Message {
  character_message.Answered(
    outcome: Answered(answer: store.ForItems(answer: store.ItemsSaved)),
  )
}

/// The request the outs ask the store, `Error` when they ask none.
fn asked(outs outs: List(Out)) -> Result(store.Request, Nil) {
  list.first(path_unlock_support.asked(outs:))
}

/// The frames of the answers among those the outs write.
fn answers(outs outs: List(Out)) -> List(Frame) {
  mail_support.written(outs:)
  |> list.filter(fn(frame) { list.contains(answer_ids, frame.message_id) })
}

/// Whether the request for `ids` in the item `guid` is refused with `code`: the client is told
/// the code and nothing else, the store is not asked and no item changes.
fn refused(
  items items: List(HeldItem),
  guid guid: Int,
  ids ids: List(Int),
  code code: CodeEnumTradeskillResult,
) -> Bool {
  let #(state, rules) = entered(items:)
  refused_by(state:, rules:, guid:, ids:, code:)
}

fn refused_by(
  state state: character.State,
  rules rules: Rules,
  guid guid: Int,
  ids ids: List(Int),
  code code: CodeEnumTradeskillResult,
) -> Bool {
  let #(after, outs) =
    driver.steps(state:, rules:, messages: [installs(guid:, ids:)])
  asked(outs:) == Error(Nil)
  && answers(outs:) == [rune_support.result_frame(result: code)]
  && after.items == state.items
}

/// Whether the request for `ids` in the item `guid` asks the store.
fn taken(
  items items: List(HeldItem),
  guid guid: Int,
  ids ids: List(Int),
) -> Bool {
  let #(state, rules) = entered(items:)
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [installs(guid:, ids:)])
  result.is_ok(asked(outs:))
}

pub fn a_fitting_rune_fills_an_empty_slot_test() -> Nil {
  use <- owned_test.run(60_000)
  // The shoulder piece has one slot, of Life, and holds the bit that ends its refund.
  let plain = rune_support.worn(guid: 60, item2_id: 84_804, index: 3)
  let host = HeldItem(..plain, words: ItemWords(..plain.words, item_flags: 8))
  let rune = rune_support.in_bag(guid: 61, item2_id: 78_250, index: 0)
  let #(state, rules) = entered(items: [host, rune])
  let slot_word =
    sent_words.of(
      tables: rules.tables,
      item2_id: host.item2_id,
      item_guid: host.item_guid,
      words: host.words,
    ).rune_slots
  assert slot_word == rune_support.word(types: [rune_support.life])
    as "the row gives one Life slot"
  let runes = store.ItemRunes(slot_word:, rune_item_ids: [78_250])
  let #(waiting, outs) =
    driver.steps(state:, rules:, messages: [installs(guid: 60, ids: [78_250])])
  assert asked(outs:)
    == Ok(
      store.Items(
        store.ChangeItemRunes(
          account_id: AccountId(7),
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          item: host,
          flags_set: 1,
          runes:,
          taken: [
            store.SoldStack(
              item_guid: 61,
              location: 1,
              held_count: 1,
              sold_count: 1,
            ),
          ],
          paid: None,
          made: None,
        ),
      ),
    )
  assert answers(outs:) == [] as "nothing is told before the store answers"
  let #(filled, outs) =
    driver.steps(state: waiting, rules:, messages: [saved()])
  assert answers(outs:)
    == [
      item_frame.item_removed_frame(guid: 61, reason: item_frame.crafting),
      inventory.item_flags_changed_frame(guid: 60, item_flags: 9),
      rune_support.runes_frame(guid: 60, word: slot_word, ids: [78_250]),
      rune_support.result_frame(result: Success),
    ]
  assert filled.items
    == [
      HeldItem(
        ..host,
        words: ItemWords(..host.words, item_flags: 9, runes: Some(runes)),
      ),
    ]
}

pub fn an_item_that_takes_no_rune_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let rune = rune_support.in_bag(guid: 61, item2_id: 78_250, index: 0)
  let host = rune_support.worn(guid: 60, item2_id: 84_804, index: 3)
  assert refused(
    items: [host, rune],
    guid: 99,
    ids: [78_250],
    code: InvalidItem,
  )
    as "no held item has the guid"
  assert refused(
    items: [host, rune],
    guid: 61,
    ids: [78_250],
    code: InvalidItem,
  )
    as "a rune is neither armor nor a weapon"
  let banked = HeldItem(..host, location: 2, bag_index: 0)
  assert refused(
    items: [banked, rune],
    guid: 60,
    ids: [78_250],
    code: InvalidItem,
  )
    as "an item in the bank is not filled"
}

pub fn a_list_that_changes_a_filled_slot_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let host =
    rune_support.holding(
      item: rune_support.worn(guid: 60, item2_id: 69_754, index: 0),
      types: rune_support.chest_types,
      ids: [78_240, 0, 0, 0, 0],
    )
  let items = [host, rune_support.in_bag(guid: 61, item2_id: 78_240, index: 0)]
  let is = fn(ids, code) { refused(items:, guid: 60, ids:, code:) }
  let #(state, rules) = entered(items:)
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [
      installs(guid: 60, ids: [78_240, 78_240]),
    ])
  let assert Ok(store.Items(store.ChangeItemRunes(runes:, ..))) = asked(outs:)
    as "a list shorter than the slots asks the store"
  assert runes.rune_item_ids == [78_240, 78_240, 0, 0, 0]
    as "a slot past the end of the list asks for no rune"
  assert is([], RuneExists) && is([0], RuneExists)
    as "a filled slot with no entry is emptied, as one given 0"
  assert is([78_240, 0, 0, 0, 0, 0], InvalidSlot) as "it is longer"
  assert is([78_320, 0, 0, 0, 0], RuneExists) as "a filled slot is changed"
  assert is([0, 78_240, 0, 0, 0], RuneExists) as "a filled slot is emptied"
  assert is([78_240, 0, 0, 0, 0], RuneExists) as "the list has no new rune"
  assert taken(items:, guid: 60, ids: [78_240, 78_240, 0, 0, 0])
    as "the held rune is restated beside a new one"
}

pub fn a_rune_the_bags_lack_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let host =
    rune_support.holding(
      item: rune_support.worn(guid: 60, item2_id: 69_754, index: 0),
      types: rune_support.chest_types,
      ids: [0, 0, 0, 0, 0],
    )
  let one = rune_support.in_bag(guid: 61, item2_id: 78_240, index: 0)
  assert refused(
    items: [host, one],
    guid: 60,
    ids: [11_642, 0, 0, 0, 0],
    code: InvalidItem,
  )
    as "the id is no rune"
  assert refused(
    items: [host, one],
    guid: 60,
    ids: [78_320, 0, 0, 0, 0],
    code: MissingRune,
  )
    as "the bags hold no such rune"
  assert refused(
    items: [host, one],
    guid: 60,
    ids: [78_240, 78_240, 0, 0, 0],
    code: MissingRune,
  )
    as "two entries of one id need two runes, and nothing is taken"
  let more = fn(guid, index) {
    rune_support.in_bag(guid:, item2_id: 78_240, index:)
  }
  let #(state, rules) = entered(items: [host, more(63, 2), one, more(62, 1)])
  let #(waiting, outs) =
    driver.steps(state:, rules:, messages: [
      installs(guid: 60, ids: [78_240, 78_240, 0, 0, 0]),
    ])
  let assert Ok(store.Items(store.ChangeItemRunes(taken:, ..))) = asked(outs:)
    as "the store is asked"
  assert taken
    == list.map([61, 62], fn(item_guid) {
      store.SoldStack(item_guid:, location: 1, held_count: 1, sold_count: 1)
    })
    as "the runes of the lowest bag indexes are taken"
  let #(filled, outs) =
    driver.steps(state: waiting, rules:, messages: [saved()])
  assert list.map(filled.items, fn(item) { item.item_guid }) == [60, 63]
  assert list.take(answers(outs:), 2)
    == list.map([61, 62], fn(guid) {
      item_frame.item_removed_frame(guid:, reason: item_frame.crafting)
    })
}

/// The fill of a worn item that the store refuses, by its answer.
pub fn a_fill_the_store_does_not_save_changes_nothing_and_is_told_test() -> Nil {
  use <- owned_test.run(60_000)
  let host = rune_support.worn(guid: 60, item2_id: 84_804, index: 3)
  let rune = rune_support.in_bag(guid: 61, item2_id: 78_250, index: 0)
  let #(state, rules) = entered(items: [host, rune])
  let #(waiting, _) =
    driver.steps(state:, rules:, messages: [installs(guid: 60, ids: [78_250])])
  list.each(
    [store.ItemsNotSaved, store.SaveRefused(constraint: "any")],
    fn(answer) {
      let #(after, outs) =
        driver.answered(
          state: waiting,
          rules:,
          outcome: Answered(answer: store.ForItems(answer:)),
        )
      assert answers(outs:) == [rune_support.result_frame(result: UnknownError)]
      assert after.items == state.items
      // The next request is taken, so the character waits for no answer.
      let #(_, outs) =
        driver.steps(state: after, rules:, messages: [
          installs(guid: 60, ids: [78_250]),
        ])
      assert result.is_ok(asked(outs:))
    },
  )
}

pub fn a_rune_of_another_element_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let host = rune_support.worn(guid: 60, item2_id: 84_804, index: 3)
  assert refused(
    items: [host, rune_support.in_bag(guid: 61, item2_id: 78_240, index: 0)],
    guid: 60,
    ids: [78_240],
    code: InvalidSlot,
  )
    as "a Fire rune does not fit a Life slot"
  let fusion_host = rune_support.worn(guid: 60, item2_id: 69_754, index: 0)
  list.each(
    [
      #(rune_support.air, 78_247),
      #(rune_support.water, 78_242),
      #(rune_support.earth, 78_244),
      #(rune_support.fire, 78_240),
      #(rune_support.logic, 78_253),
      #(rune_support.life, 78_250),
    ],
    fn(element) {
      let #(_, rune) = element
      assert taken(
        items: [
          fusion_host,
          rune_support.in_bag(guid: 61, item2_id: rune, index: 0),
        ],
        guid: 60,
        ids: [rune, 0, 0, 0, 0],
      )
        as "the Fusion slot takes each element"
    },
  )
}

pub fn a_rune_the_item_may_not_hold_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let chest = rune_support.worn(guid: 60, item2_id: 69_754, index: 0)
  let one = fn(rune) { [rune, 0, 0, 0, 0] }
  let with = fn(host, rune) {
    [host, rune_support.in_bag(guid: 61, item2_id: rune, index: 0)]
  }
  // A rune of the chest slot (equippedSlotFlags 1) on a shoulder piece.
  let shoulder = rune_support.worn(guid: 60, item2_id: 84_804, index: 3)
  assert refused(
    items: with(shoulder, 80_982),
    guid: 60,
    ids: [80_982],
    code: InvalidSlot,
  )
  assert taken(items: with(chest, 80_982), guid: 60, ids: one(80_982))
  // A rune of required item level 70 on legs of item level 10, then on the chest of 100.
  let legs =
    rune_support.holding(
      item: rune_support.worn(guid: 60, item2_id: 11_642, index: 1),
      types: [rune_support.fire, rune_support.fire],
      ids: [0, 0],
    )
  assert refused(
    items: with(legs, 78_320),
    guid: 60,
    ids: [78_320, 0],
    code: InvalidSlot,
  )
  assert taken(items: with(chest, 78_320), guid: 60, ids: one(78_320))
  // A crafted item has the item level of its power core: 84107's is 18.
  let crafted =
    HeldItem(
      ..chest,
      words: ItemWords(
        ..chest.words,
        crafted: Some(crafted_support.crafted(
          property_ids: [0, 0, 0, 0, 0],
          charges: [0, 0, 0, 0, 0],
          split: 0,
          maker: 1,
        )),
      ),
    )
  assert refused(
    items: with(crafted, 78_320),
    guid: 60,
    ids: one(78_320),
    code: InvalidSlot,
  )
  // The player's equip requirements: the rune's class, then the item's required level.
  let pvp = rune_support.worn(guid: 60, item2_id: 84_303, index: 0)
  let pvp =
    rune_support.holding(
      item: pvp,
      types: [rune_support.fire, rune_support.fire],
      ids: [0, 0],
    )
  assert taken(items: with(pvp, 83_331), guid: 60, ids: [83_331, 0])
    as "a PvP rune fits a PvP item of its item level for its class"
  let #(state, rules) =
    entered_as(class: 2, level: 50, items: with(pvp, 83_331))
  assert refused_by(
    state:,
    rules:,
    guid: 60,
    ids: [83_331, 0],
    code: InvalidSlot,
  )
    as "another class may not wear the rune"
  let #(state, rules) =
    entered_as(class: 1, level: 40, items: with(chest, 78_247))
  assert refused_by(
    state:,
    rules:,
    guid: 60,
    ids: one(78_247),
    code: InvalidSlot,
  )
    as "the item asks level 50"
  // The PvP pair, both ways.
  assert refused(
    items: with(chest, 83_331),
    guid: 60,
    ids: one(83_331),
    code: InvalidSlot,
  )
    as "a PvP rune fits no other item"
  let high_pvp =
    HeldItem(
      ..pvp,
      words: ItemWords(
        ..pvp.words,
        crafted: Some(
          store.Crafted(
            ..crafted_support.crafted(
              property_ids: [0, 0, 0, 0, 0],
              charges: [0, 0, 0, 0, 0],
              split: 0,
              maker: 1,
            ),
            core_item2_id: id.Item2Id(69_754),
          ),
        ),
      ),
    )
  assert refused(
    items: with(high_pvp, 80_966),
    guid: 60,
    ids: [80_966, 0],
    code: InvalidSlot,
  )
    as "a rune with the flag 0x800 fits no PvP item, whatever its level"
  assert taken(items: with(chest, 80_966), guid: 60, ids: one(80_966))
}

pub fn a_set_rune_is_once_on_an_item_and_a_plain_rune_is_not_test() -> Nil {
  use <- owned_test.run(60_000)
  let types = rune_support.chest_types
  let empty =
    rune_support.holding(
      item: rune_support.worn(guid: 60, item2_id: 69_754, index: 0),
      types:,
      ids: [
        0,
        0,
        0,
        0,
        0,
      ],
    )
  let runes = fn(rune) {
    [
      rune_support.in_bag(guid: 61, item2_id: rune, index: 0),
      rune_support.in_bag(guid: 62, item2_id: rune, index: 1),
    ]
  }
  assert refused(
    items: [empty, ..runes(78_632)],
    guid: 60,
    ids: [78_632, 78_632, 0, 0, 0],
    code: DuplicateRune,
  )
    as "both new in one request"
  let held =
    rune_support.holding(item: empty, types:, ids: [78_632, 0, 0, 0, 0])
  assert refused(
    items: [held, ..runes(78_632)],
    guid: 60,
    ids: [78_632, 78_632, 0, 0, 0],
    code: DuplicateRune,
  )
    as "the item holds it"
  let #(state, rules) = entered(items: [empty, ..runes(78_240)])
  let #(waiting, _) =
    driver.steps(state:, rules:, messages: [
      installs(guid: 60, ids: [78_240, 78_240, 0, 0, 0]),
    ])
  let #(filled, _) = driver.steps(state: waiting, rules:, messages: [saved()])
  let fire_property = fn(state: character.State) {
    dict.get(state.gear.properties.budget, UnitProperty2Id(34))
    |> result.unwrap(0.0)
  }
  // The items are summed in 32-bit steps, so the difference of two sums is near 160.
  assert float.loosely_equals(
    fire_property(filled) -. fire_property(state),
    with: 160.0,
    tolerating: 0.001,
  )
    as "both copies of a plain rune give their stats"
}

pub fn an_item_holds_one_rune_with_a_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  let types = rune_support.chest_types
  let chest = rune_support.worn(guid: 60, item2_id: 69_754, index: 0)
  let empty = rune_support.holding(item: chest, types:, ids: [0, 0, 0, 0, 0])
  let bags = [
    rune_support.in_bag(guid: 61, item2_id: 80_982, index: 0),
    rune_support.in_bag(guid: 62, item2_id: 81_037, index: 1),
  ]
  assert refused(
    items: [empty, ..bags],
    guid: 60,
    ids: [80_982, 81_037, 0, 0, 0],
    code: RuneExists,
  )
    as "both new in one request"
  assert refused(
    items: [
      rune_support.holding(item: chest, types:, ids: [80_982, 0, 0, 0, 0]),
      ..bags
    ],
    guid: 60,
    ids: [80_982, 81_037, 0, 0, 0],
    code: RuneExists,
  )
    as "the item holds one"
}

pub fn a_unique_rune_is_worn_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let types = [rune_support.logic, rune_support.logic]
  let chest = fn(ids) {
    rune_support.holding(
      item: rune_support.worn(guid: 60, item2_id: 90_178, index: 0),
      types:,
      ids:,
    )
  }
  let legs = fn(ids) {
    rune_support.holding(
      item: rune_support.in_bag(guid: 62, item2_id: 90_179, index: 1),
      types:,
      ids:,
    )
  }
  let worn_legs = fn(ids) { HeldItem(..legs(ids), location: 0, bag_index: 1) }
  let rune = rune_support.in_bag(guid: 61, item2_id: 90_720, index: 0)
  // At install.
  assert refused(
    items: [chest([90_720, 0]), worn_legs([0, 0]), rune],
    guid: 62,
    ids: [90_720, 0],
    code: DuplicateRune,
  )
    as "another worn item holds it"
  assert taken(items: [chest([90_720, 0]), legs([0, 0]), rune], guid: 62, ids: [
    90_720,
    0,
  ])
    as "an item in the bags is not worn"
  // At a move.
  let #(state, rules) = entered(items: [chest([90_720, 0]), legs([90_720, 0])])
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [moves_to_slot(from: 1, to: 1)])
  assert asked(outs:) == Error(Nil) as "the move asks no store"
  assert list.contains(
    mail_support.written(outs:),
    inventory.failed(guid: 62, code: item_unique),
  )
  let moves = fn(items) {
    let #(state, rules) = entered(items:)
    let #(_, outs) =
      driver.steps(state:, rules:, messages: [moves_to_slot(from: 1, to: 1)])
    result.is_ok(asked(outs:))
  }
  // A swap: the item taken off holds the same rune.
  let taken_off = HeldItem(..worn_legs([90_720, 0]), item_guid: 63)
  assert moves([taken_off, legs([90_720, 0])])
    as "the rune leaves with the item taken off"
  // A rune that does not fit its slot counts on a worn item (0x1403af9e0), and not on the item
  // that moves (0x1403ad100).
  let misfit = fn(item) {
    rune_support.holding(
      item:,
      types: [rune_support.fire, rune_support.fire],
      ids: [90_720, 0],
    )
  }
  assert !moves([misfit(chest([])), legs([90_720, 0])])
  assert moves([chest([90_720, 0]), misfit(legs([]))])
}
