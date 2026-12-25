//// Where a drop or a given item goes when it is a crafting material: the supply satchel before the
//// bags (`genesis_prime/character/vendor/vendor_purchase`, `genesis_prime/character/item/supply_satchel`).
//// Expected values come from these places.
//// - Jim's decision of 2026-12-13: looted crafting materials go to the satchel, not the bag slots.
////   The rule that the satchel takes first, up to its limit, and the rest goes to the bags is
////   bezgelor's (`zone/loot.ex`, marked retail by it), taken as this project's marked guess.
//// - The client's loot toast follows the count's rise in 0x0199 (`opcode.0x199`, handler
////   0x1403c0d70), so a routed drop sends the 0x0199 and no 0x017F or 0x0111 for the part the
////   satchel took; the part that goes to the bags is a 0x0111 as any drop (`opcode.0x111`).
//// - Material 11 is TradeskillMaterial row 11, whose `item2IdStatRevolution` is Item2 14781
////   (`TradeskillMaterial.tsv`); Item2 14838 (the stimpack) is no material's item. The limit is the
////   Hybrid value of RewardProperty 25, 250 (`reward_property_test`).

import genesis_prime/character/character_frame
import genesis_prime/character/vendor/vendor_purchase.{Asks, Refused}
import genesis_prime/character/vendor/vendor_trade.{type Effect, Log, Send}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/item_count_changed
import genesis_prime/data/table/id.{type Item2Id, Item2Id}
import genesis_prime/platform/step/step.{LogInfo}
import genesis_prime/platform/store/store.{
  type HeldItem, type HeldMaterial, Bought, HeldMaterial, ItemsNotSaved,
  MaterialChange, SaveRefused,
}
import genesis_prime/shared/item/buyback.{Buyback}
import gleam/list
import gleam/set
import gleam/string
import support/character_tables
import support/vendor_support
import tools/owned_test

const omniplasm = 14_781

const omniplasm_material = 11

const stimpack = 14_838

const limit = 250

/// The purchase the taking of `count` of the item asks the store for, with these satchel rows and
/// bags, or the effects that refuse it.
fn taken(
  item2_id item2_id: Item2Id,
  count count: Int,
  materials materials: List(HeldMaterial),
  items items: List(HeldItem),
) -> Result(vendor_purchase.Purchase, List(Effect)) {
  let assert Ok(taken) =
    vendor_purchase.taking(
      loot_id: 7,
      item2_id:,
      count:,
      materials:,
      items:,
      currencies: vendor_support.credits(total: 0),
      tables: character_tables.shared(),
      now_unix_ms: 0,
      logged: set.new(),
    )
    as "the Item2 rows are in the tables"
  case taken {
    Asks(purchase:, ..) -> Ok(purchase)
    Refused(effects:, ..) -> Error(effects)
  }
}

fn omniplasm_in_the_satchel(count count: Int) -> List(HeldMaterial) {
  [HeldMaterial(material_id: omniplasm_material, count:)]
}

pub fn a_taken_material_goes_to_the_satchel_before_the_bags_test() -> Nil {
  use <- owned_test.run(10_000)
  // A bag that already holds a stack of the item still has room, and the satchel takes first.
  let bag =
    vendor_support.in_bag(guid: 12, item2_id: omniplasm, index: 0, count: 10)
  let assert Ok(purchase) =
    taken(
      item2_id: Item2Id(omniplasm),
      count: 3,
      materials: omniplasm_in_the_satchel(count: 4),
      items: [bag],
    )
  assert purchase.satchel
    == [MaterialChange(material_id: omniplasm_material, held: 4, after: 7)]
    as "the satchel's count rises by the whole drop"
  assert purchase.grow == [] && purchase.make == []
    as "no bag stack grows or is made for a drop the satchel took"
}

pub fn a_taken_material_over_the_limit_puts_the_rest_in_the_bags_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(purchase) =
    taken(
      item2_id: Item2Id(omniplasm),
      count: 5,
      materials: omniplasm_in_the_satchel(count: limit - 2),
      items: [],
    )
  assert purchase.satchel
    == [
      MaterialChange(
        material_id: omniplasm_material,
        held: limit - 2,
        after: limit,
      ),
    ]
    as "the satchel takes up to its limit, RewardProperty 25"
  let assert [stack] = purchase.make
    as "the rest is one new stack, placed as any drop is (inventory.placed)"
  assert stack.stack_count == 3 && stack.bag_index == 0
    as "5 dropped less the 2 the satchel took, at the first slot"
  assert purchase.grow == []
}

pub fn a_taken_item_that_is_no_material_goes_to_the_bags_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(purchase) =
    taken(
      item2_id: Item2Id(stimpack),
      count: 3,
      materials: omniplasm_in_the_satchel(count: 4),
      items: [],
    )
  assert purchase.satchel == [] as "no material row names the stimpack"
  let assert [stack] = purchase.make
  assert stack.stack_count == 3 as "the bags take the whole drop, as before"
  let assert Ok(material) =
    taken(
      item2_id: Item2Id(omniplasm),
      count: 3,
      materials: omniplasm_in_the_satchel(count: 4),
      items: [],
    )
  assert material.satchel != [] && material.make == []
    as "the same drop of a material goes to the satchel instead"
}

pub fn a_taken_material_with_no_room_in_satchel_or_bags_leaves_the_drop_held_test() -> Nil {
  use <- owned_test.run(10_000)
  // A full satchel and full bags: nothing takes the drop.
  let assert Error(effects) =
    taken(
      item2_id: Item2Id(omniplasm),
      count: 1,
      materials: omniplasm_in_the_satchel(count: limit),
      items: vendor_support.full_bag(item2_id: stimpack),
    )
    as "a drop nothing can hold is refused, so the holder keeps it"
  let assert [Log(level: LogInfo, text:)] = effects
    as "the existing no-room rule: one log line and nothing sent to the client"
  assert text != "" as "the line says why"
  // The satchel has room for 1 of the 3, the bags for none of the 2 left: all or nothing, so the
  // satchel is not changed and the drop stays held whole.
  let assert Error(partial) =
    taken(
      item2_id: Item2Id(omniplasm),
      count: 3,
      materials: omniplasm_in_the_satchel(count: limit - 1),
      items: vendor_support.full_bag(item2_id: stimpack),
    )
    as "a drop only partly placed is refused whole"
  assert list.length(partial) == 1
  // With room in the satchel the same bags take nothing and the drop is not refused.
  let assert Ok(purchase) =
    taken(
      item2_id: Item2Id(omniplasm),
      count: 1,
      materials: omniplasm_in_the_satchel(count: limit - 1),
      items: vendor_support.full_bag(item2_id: stimpack),
    )
    as "a drop the satchel holds whole needs no bag room"
  assert purchase.make == [] && purchase.satchel != []
}

pub fn a_drop_split_between_the_satchel_and_full_bags_is_lost_whole_and_the_log_names_the_whole_count_test() -> Nil {
  use <- owned_test.run(10_000)
  // The satchel has room for 2 of the 5, the bags for none of the 3 left: all 5 are lost, so the
  // line names 5, not the bags' 3.
  let held = omniplasm_in_the_satchel(count: limit - 2)
  let assert Ok(Refused(effects: lost, ..)) =
    vendor_purchase.looted(
      item2_id: Item2Id(omniplasm),
      count: 5,
      materials: held,
      items: vendor_support.full_bag(item2_id: stimpack),
      currencies: vendor_support.credits(total: 0),
      tables: character_tables.shared(),
      now_unix_ms: 0,
      logged: set.new(),
    )
    as "a drop only partly placed is refused whole"
  let assert [Log(level: LogInfo, text:)] = lost
    as "the lost drop is one log line"
  assert string.contains(text, "the drop of 5 x Item2 14781 was lost")
    as "the whole drop is named, not the bags' part"
  let assert Ok(Refused(effects: [Send(frame:)], ..)) =
    vendor_purchase.given(
      item2_id: Item2Id(omniplasm),
      count: 5,
      materials: held,
      items: vendor_support.full_bag(item2_id: stimpack),
      currencies: vendor_support.credits(total: 0),
      tables: character_tables.shared(),
      now_unix_ms: 0,
      logged: set.new(),
    )
    as "a given item only partly placed is refused whole, with one system line"
  let assert Ok(line) = chat_line.decode(frame.body)
  assert line.text
    == bit_stream.utf16_units("bag full: no room for 5 x Item2 14781")
    as "the line names the whole count"
}

/// The purchase a rule's answer asks the store for.
fn asked(
  answer answer: Result(vendor_purchase.Taken, vendor_trade.Refusal),
) -> vendor_purchase.Purchase {
  let assert Ok(Asks(purchase:, ..)) = answer
    as "the Item2 rows are in the tables and the bags have room"
  purchase
}

pub fn a_dev_given_material_goes_the_same_way_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = omniplasm_in_the_satchel(count: limit - 2)
  let assert Ok(taking) =
    taken(item2_id: Item2Id(omniplasm), count: 5, materials: held, items: [])
  let looted =
    asked(answer: vendor_purchase.looted(
      item2_id: Item2Id(omniplasm),
      count: 5,
      materials: held,
      items: [],
      currencies: vendor_support.credits(total: 0),
      tables: character_tables.shared(),
      now_unix_ms: 0,
      logged: set.new(),
    ))
  let given =
    asked(answer: vendor_purchase.given(
      item2_id: Item2Id(omniplasm),
      count: 5,
      materials: held,
      items: [],
      currencies: vendor_support.credits(total: 0),
      tables: character_tables.shared(),
      now_unix_ms: 0,
      logged: set.new(),
    ))
  assert taking.satchel
    == [
      MaterialChange(
        material_id: omniplasm_material,
        held: limit - 2,
        after: limit,
      ),
    ]
    as "the taken drop is routed to the satchel"
  assert looted.satchel == taking.satchel && looted.make == taking.make
    as "a drop that is looted is routed as one that is taken"
  assert given.satchel == taking.satchel && given.make == taking.make
    as "an item a command gives is routed as one that is taken"
}

fn frame_ids(effects effects: List(Effect)) -> List(Int) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Send(frame:) -> Ok(frame.message_id)
      _ -> Error(Nil)
    }
  })
}

fn answered(
  purchase purchase: vendor_purchase.Purchase,
  materials materials: List(HeldMaterial),
  answer answer: store.ItemsAnswer,
) -> vendor_purchase.Answered {
  vendor_purchase.answered(
    tables: character_tables.shared(),
    purchase:,
    items: [],
    currencies: vendor_support.credits(total: 0),
    buyback: Buyback(next_id: 1, entries: []),
    materials:,
    answer:,
    now_unix_ms: 0,
  )
}

pub fn a_routed_drop_sends_the_update_and_no_item_frame_test() -> Nil {
  use <- owned_test.run(10_000)
  // The satchel takes the whole drop: one 0x0199 and no 0x017F or 0x0111, which would show a
  // second toast beside the client's own (0x1403c0d70).
  let assert Ok(whole) =
    taken(
      item2_id: Item2Id(omniplasm),
      count: 3,
      materials: omniplasm_in_the_satchel(count: 4),
      items: [],
    )
  let vendor_purchase.Answered(effects:, ..) =
    answered(
      purchase: whole,
      materials: [],
      answer: Bought(amount: 0, made: []),
    )
  assert effects
    == [
      Send(frame: character_frame.supply_satchel_update_frame(
        material_id: omniplasm_material,
        stack_count: 7,
      )),
    ]
    as "opcode.0x199: the count after the drop, and nothing else"
  assert !list.contains(frame_ids(effects:), item_count_changed.message_id)
    as "no 0x017F for a routed drop"
  // The satchel is full but for 2: the 0x0199 for its part, the 0x0111 for the 3 the bags take.
  let assert Ok(split) =
    taken(
      item2_id: Item2Id(omniplasm),
      count: 5,
      materials: omniplasm_in_the_satchel(count: limit - 2),
      items: [],
    )
  let made =
    vendor_support.in_bag(guid: 900, item2_id: omniplasm, index: 0, count: 3)
  let vendor_purchase.Answered(items:, effects:, ..) =
    answered(
      purchase: split,
      materials: [],
      answer: Bought(amount: 0, made: [made]),
    )
  assert items == [made] as "the bags hold the part the satchel did not take"
  assert frame_ids(effects:) == [0x0199, 0x0111]
    as "the update for the satchel's part, then the item frame of the bag's part"
  let assert [Send(frame: update), ..] = effects
  assert update
    == character_frame.supply_satchel_update_frame(
      material_id: omniplasm_material,
      stack_count: limit,
    )
  // The drop of an item that is no material changes no satchel count and sends no 0x0199.
  let assert Ok(plain) =
    taken(item2_id: Item2Id(stimpack), count: 3, materials: [], items: [])
  let stack =
    vendor_support.in_bag(guid: 901, item2_id: stimpack, index: 0, count: 3)
  let vendor_purchase.Answered(effects:, ..) =
    answered(
      purchase: plain,
      materials: [],
      answer: Bought(amount: 0, made: [stack]),
    )
  assert frame_ids(effects:) == [0x0111] as "as before the satchel"
  // The satchel after the purchase is the saved counts, and the counts as they were when the
  // store did not save.
  {
    let held = omniplasm_in_the_satchel(count: 4)
    let assert Ok(purchase) =
      taken(item2_id: Item2Id(omniplasm), count: 3, materials: held, items: [])
    assert answered(
        purchase:,
        materials: held,
        answer: Bought(amount: 0, made: []),
      ).satchel
      == omniplasm_in_the_satchel(count: 7)
      as "a saved take raises the held count"
    list.each([ItemsNotSaved, SaveRefused(constraint: "any")], fn(answer) {
      assert answered(purchase:, materials: held, answer:).satchel == held
        as "a take the store did not save changes no count"
      assert !list.contains(
        frame_ids(
          effects: answered(purchase:, materials: held, answer:).effects,
        ),
        0x0199,
      )
        as "no 0x0199 for a take that was not saved"
    })
  }
}
