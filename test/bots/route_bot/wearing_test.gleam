//// What a route bot wears (`wearing`), over the client's rows. Expected values come from these
//// places.
//// - The rewards of Quest2 4749 (Quest2Reward 2364, 4232 and 7613 to 7617): Item2 76813 to
////   76815 are medium armor for the feet, 76816 light armor for the chest, and 76817 and 13523
////   heavy armor for the hands, all of power level 15 and quality 3.
//// - Each other item's row (Item2): 9497 (feet, 15, quality 4), 7382 (feet, 13), 13332 (feet,
////   4), 30459 and 1375 (medium, hands, 3), 81374 (medium, hands, 2), 8524 (chest, 3, for
////   classes 1 and 2), 52325 (hands, 70, from level 50), 8144 (no equipped slot) and 6912 (a
////   quest item, Item2Family 24).
//// - A slot is the lowest bit of the item's slot flags (`ItemSlot`): chest 0, feet 4, hands 5.
//// - Whether a character may wear an item is the server's own check (`equip_requirement`),
////   and the codes of a refused move are `GameLib.CodeEnumGenericError` as `inventory` and
////   `equip_requirement` name them.
//// - A swap is message 0x568: the moved item at the destination, then the other item at the
////   place the moved one left (`opcode.0x568`).

import bots/item_bot
import bots/quest_walk/gear
import bots/route_bot/wearing.{type Move, type Wearing, Move}
import genesis_prime/character/item/equip_requirement.{type Wearer, Wearer}
import genesis_prime/data/message/item_action_failed.{ItemActionFailed}
import genesis_prime/data/message/item_moved.{ItemMoved}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/items_swapped.{ItemsSwapped}
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/data/table/id.{Quest2RewardId}
import genesis_prime/data/table/quest2_reward.{type Quest2Reward, Quest2Reward}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import support/fixture_tables
import support/loadout_support
import support/message_support
import tools/owned_test

/// The Medic (Class 4), whose proficiency is medium armor, of the Exile at this level.
fn medic(level level: Int) -> Wearer {
  let assert Ok(wearer) =
    gear.wearer_of(
      tables: fixture_tables.shared(),
      class_id: 4,
      race_id: 1,
      faction_id: 167,
      level:,
    )
    as "the Exile Medic is a character"
  wearer
}

/// The Medic with every armor proficiency, so that the rows of 4749 for other classes' armor
/// weights are compared by their slots.
fn any_armor(level level: Int) -> Wearer {
  Wearer(..medic(level:), item_proficiencies: 0xFFFFFF)
}

/// A choice row of Quest2 4749 that gives the item: row 7613 with its item changed.
fn choice(item2_id: Int) -> Quest2Reward {
  let assert Ok(row) =
    quest2_reward.get(tables: fixture_tables.shared(), id: Quest2RewardId(7613))
    as "Quest2Reward 7613 is a choice of 4749"
  Quest2Reward(..row, object_id: item2_id)
}

/// An item in the bags (location 1) at this bag index.
fn bagged(index index: Int, id id: Int) -> SharedItem {
  loadout_support.item(location: 1, index:, id:)
}

/// A bot that wears these items, each as (bag index, Item2), as its entry's 0x111s told.
fn wearing_of(worn worn: List(#(Int, Int))) -> Wearing {
  wearing.heard(
    wearing.new(),
    frames: list.map(worn, fn(worn) {
      loadout_support.added(item: loadout_support.item(
        location: 0,
        index: worn.0,
        id: worn.1,
      ))
    }),
  )
}

pub fn the_reward_with_the_biggest_gain_is_chosen_test() -> Nil {
  use <- owned_test.run(5000)
  // What is worn as (bag index, Item2), the choices offered, and the one taken.
  let rows = [
    #(
      "an empty slot first",
      [#(4, 76_814), #(0, 28_331)],
      [76_813, 76_816, 13_523],
      13_523,
    ),
    #(
      "then the weaker worn slot",
      [#(4, 13_332), #(5, 13_523)],
      [76_817, 76_813],
      76_813,
    ),
    #("a tie by quality", [], [13_523, 9497], 9497),
    #("then by id", [], [76_815, 76_813], 76_813),
    #(
      "no gain gives the first",
      [#(4, 9497), #(5, 13_523), #(0, 28_331)],
      [76_816, 76_813, 76_817],
      76_816,
    ),
  ]
  list.each(rows, fn(row) {
    let #(label, worn, choices, taken) = row
    let assert Ok(chosen) =
      wearing.choose(
        tables: fixture_tables.shared(),
        wearing: wearing_of(worn:),
        wearer: Some(any_armor(level: 15)),
        choices: list.map(choices, choice),
      )
      as label
    assert chosen.object_id == taken as label
  })
}

pub fn a_reward_the_wearer_may_not_wear_is_not_chosen_test() -> Nil {
  use <- owned_test.run(5000)
  // Feet 7382 (13) are worn, so 76813 gains 2; each item it beats would gain more.
  let rows = [
    #("too high a level", [52_325, 76_813], 76_813),
    #("another class's item", [8524, 76_813], 76_813),
  ]
  list.each(rows, fn(row) {
    let #(label, choices, taken) = row
    let assert Ok(chosen) =
      wearing.choose(
        tables: fixture_tables.shared(),
        wearing: wearing_of(worn: [#(4, 7382)]),
        wearer: Some(any_armor(level: 3)),
        choices: list.map(choices, choice),
      )
      as label
    assert chosen.object_id == taken as label
  })
}

pub fn an_added_item_is_kept_only_when_better_or_a_quest_item_test() -> Nil {
  use <- owned_test.run(5000)
  let tables = fixture_tables.shared()
  let added = [
    // A quest item, a better item (empty hands), an equal one and a weaker one (feet 76813
    // are worn), a better one of another class, one with no equipped slot and one of a level
    // too high.
    bagged(index: 0, id: 6912),
    bagged(index: 1, id: 30_459),
    bagged(index: 2, id: 76_814),
    bagged(index: 3, id: 13_332),
    bagged(index: 4, id: 8524),
    bagged(index: 5, id: 8144),
    bagged(index: 6, id: 52_325),
    // An ability (location 4) is no item of the bags.
    loadout_support.item(location: 4, index: 3, id: 25_530),
  ]
  let #(state, deleted) =
    wearing.sorted(
      tables:,
      wearing: wearing_of(worn: [#(4, 76_813)]),
      wearer: Some(medic(level: 3)),
      added:,
    )
  assert deleted == list.map([2, 3, 4, 5, 6], ItemPlace(1, _))
  assert wearing.next(tables:, wearing: state, dead: False, in_combat: False)
    == Some(a_move(id: 30_459, from: 1, to: 5))
    as "the better item waits, and the quest item stays and is not put on"
}

/// The move of the item from the bags' index to the worn slot.
fn a_move(id id: Int, from from: Int, to to: Int) -> Move {
  Move(
    item_guid: id,
    item2_id: id,
    from: ItemPlace(1, from),
    to: ItemPlace(0, to),
  )
}

/// A Medic of level 3 that wears these items and was given Item2 30459 at bag index 1, with
/// the move that puts it on.
fn given_hands(worn worn: List(#(Int, Int))) -> #(Wearing, Move) {
  let tables = fixture_tables.shared()
  let #(state, _) =
    wearing.sorted(
      tables:,
      wearing: wearing_of(worn:),
      wearer: Some(medic(level: 3)),
      added: [bagged(index: 1, id: 30_459)],
    )
  let assert Some(move) =
    wearing.next(tables:, wearing: state, dead: False, in_combat: False)
    as "30459 waits to be put on"
  #(state, move)
}

pub fn nothing_is_put_on_in_a_fight_or_while_dead_test() -> Nil {
  use <- owned_test.run(5000)
  let tables = fixture_tables.shared()
  let #(state, move) = given_hands(worn: [])
  let rows = [
    #("in a fight (code 63)", False, True, None),
    #("dead (code 57)", True, False, None),
    #("neither", False, False, Some(move)),
  ]
  list.each(rows, fn(row) {
    let #(label, dead, in_combat, next) = row
    assert wearing.next(tables:, wearing: state, dead:, in_combat:) == next
      as label
  })
}

pub fn each_answer_to_an_equip_has_its_next_step_test() -> Nil {
  use <- owned_test.run(5000)
  let tables = fixture_tables.shared()
  let #(state, move) = given_hands(worn: [])
  let next = fn(state) {
    wearing.next(tables:, wearing: state, dead: False, in_combat: False)
  }
  // The answer, what became of the item, the places deleted and whether it still waits.
  let later =
    list.map([63, 57, 2], fn(code) {
      #(wearing.Refused(code:), wearing.NotNow, [], Some(move))
    })
  let given_up =
    list.map(
      [42, 39, 40, 41, 132, 144, 1, 5, 27, 30, 31, 32, 35, 37, 38],
      fn(code) {
        #(wearing.Refused(code:), wearing.GivenUp(code:), [move.from], None)
      },
    )
  list.flatten([
    [
      #(wearing.Moved, wearing.PutOn, [], None),
      #(wearing.Swapped, wearing.PutOn, [move.from], None),
    ],
    later,
    given_up,
  ])
  |> list.each(fn(row) {
    let #(answer, outcome, deleted, waits) = row
    let label =
      "the answer of row "
      <> case answer {
        wearing.Moved -> "moved"
        wearing.Swapped -> "swapped"
        wearing.Refused(code:) -> "code " <> int.to_string(code)
      }
    let answered = wearing.answered(tables:, wearing: state, move:, answer:)
    assert answered.outcome == outcome as label
    assert answered.delete == deleted as label
    assert next(answered.wearing) == waits as label
  })
  // Two better items for one slot: the stronger goes on, and the other is then no better.
  let #(two, _) =
    wearing.sorted(
      tables:,
      wearing: wearing_of(worn: []),
      wearer: Some(medic(level: 3)),
      added: [bagged(index: 1, id: 81_374), bagged(index: 2, id: 30_459)],
    )
  let assert Some(stronger) = next(two) as "one of the two waits first"
  assert stronger == a_move(id: 30_459, from: 2, to: 5)
  let answered =
    wearing.answered(
      tables:,
      wearing: two,
      move: stronger,
      answer: wearing.Moved,
    )
  assert answered.delete == [ItemPlace(1, 1)] as "the weaker one is deleted"
  assert next(answered.wearing) == None
  // The frames that answer the move, by the item each names; a 0x56A of no item names 0.
  let failed = fn(guid) {
    message_support.encoded_frame(
      item_action_failed.message_id,
      item_action_failed.encode(ItemActionFailed(unread_1: guid, code: 63)),
    )
  }
  let moved = fn(guid) {
    message_support.encoded_frame(
      item_moved.message_id,
      item_moved.encode(ItemMoved(item_guid: guid, place: 5)),
    )
  }
  assert wearing.answer_in(frames: [moved(30_459)], move:) == Ok(wearing.Moved)
  assert wearing.answer_in(frames: [moved(1), failed(1)], move:) == Error(Nil)
    as "another item's answers are not this move's"
  assert wearing.answer_in(frames: [failed(30_459)], move:)
    == Ok(wearing.Refused(code: 63))
  assert wearing.answer_in(frames: [failed(0)], move:)
    == Ok(wearing.Refused(code: 63))
}

pub fn a_swap_deletes_the_item_it_took_off_test() -> Nil {
  use <- owned_test.run(5000)
  let tables = fixture_tables.shared()
  // The Medic wears hands 81374 (2) and is given 30459 (3): the server swaps them, the old
  // item going to bag index 1, which the new one left (place 257: location 1, bag index 1).
  let #(state, move) = given_hands(worn: [#(5, 81_374)])
  let swapped =
    message_support.encoded_frame(
      items_swapped.message_id,
      items_swapped.encode(ItemsSwapped(
        first_guid: 30_459,
        first_place: 5,
        second_guid: 81_374,
        second_place: 257,
      )),
    )
  assert wearing.answer_in(frames: [swapped], move:) == Ok(wearing.Swapped)
  let answered =
    wearing.answered(tables:, wearing: state, move:, answer: wearing.Swapped)
  assert answered.delete == [item_bot.place_of(value: 257)]
    as "the item taken off is deleted where the swap put it"
  // The new item is the one worn: another of its power level is no better.
  let #(_, deleted) =
    wearing.sorted(
      tables:,
      wearing: answered.wearing,
      wearer: Some(medic(level: 3)),
      added: [bagged(index: 2, id: 1375)],
    )
  assert deleted == [ItemPlace(1, 2)]
}
