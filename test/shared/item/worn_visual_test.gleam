//// How worn items are drawn (`genesis_prime/shared/item/worn_visual`): the visuals
//// of a list of items in slot order, and the slot mask the character list gives
//// the client for them. Expected values come from these places.
//// - The Novice sets and what they wear: `novice_tables` (`Item2.novice_set`,
////   `opcode.0x262.worn_visuals`, `Item2.novice_visuals`).
//// - The select screen's draw, `LuaApplyCharacterToActor` 0x140027380: a slot
////   from 1 to 6 or 20 is drawn from the item its mask bit names (bit slot - 1;
////   bit 6 for slot 20), and a clear bit draws nothing.
//// - The rows an edge case needs are changed rows of the committed Item2 rows.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{HeldCostume}
import genesis_prime/shared/item/worn_visual.{
  type Worn, NoDisplaySource, SlotMask, Worn,
}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import qcheck
import support/fixture_tables
import support/novice_tables
import support/planted_table.{Integer}
import tools/owned_test

/// The Warrior set of faction 167 (CharacterCreation row 466), each the item of
/// the bag index its Item2Type is worn at: chest 81359, legs 81344, shoulder
/// 81381, shield 8534, weapon 81346, feet 81345 and hands 81380
/// (opcode.0x111.equipped_set).
const chest = 81_359

const legs = 81_344

const shoulder = 81_381

const shield = 8534

const weapon = 81_346

const feet = 81_345

const hands = 81_380

/// The slot and display of each drawn visual.
fn slots_and_displays(worn: Worn) -> List(#(Int, Int)) {
  list.map(worn.drawn, fn(drawn) {
    #(drawn.visual.slot.value, drawn.visual.display.value)
  })
}

fn worn_of(tables tables: table_store.Tables, items items: List(Int)) -> Worn {
  worn_visual.of_items(tables:, item2_ids: list.map(items, Item2Id))
}

pub fn the_slots_of_worn_items_are_drawn_in_slot_order_and_an_undrawn_item_is_left_out_with_its_reason_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let whole_set = [weapon, shield, hands, chest, feet, legs, shoulder]
  assert slots_and_displays(worn_of(tables:, items: whole_set))
    == novice_tables.worn_visuals(class_id: 1, faction_id: 167)
    as "Item2.novice_visuals: the set held in any order is drawn in slots 1, 2, 4, 5, 6 and 20, in slot order"
  assert worn_of(tables:, items: whole_set).undrawn == []
    as "the Novice items are all dressed or have no display"
  assert worn_of(tables:, items: [shield]) == Worn(drawn: [], undrawn: [])
    as "0x140444130: a shield has no display source, so it is not drawn and is no error"
  assert worn_of(tables:, items: []) == Worn(drawn: [], undrawn: [])
    as "no items, no visuals"
  // A copy of the chest with the flags 0x4000.
  fixture_tables.added(
    table: "Item2",
    copy_of: chest,
    id: 99_001,
    with: [#("flags", Integer(0x4001))],
    body: fn(tables) {
      assert worn_of(tables:, items: [99_001]) == Worn(drawn: [], undrawn: [])
        as "0x140444130: an item whose flags hold 0x4000 is never dressed, and that is no error"
      Nil
    },
  )
  // A copy of the weapon at a power level no ItemDisplaySourceEntry of its source holds.
  fixture_tables.added(
    table: "Item2",
    copy_of: weapon,
    id: 99_002,
    with: [#("powerLevel", Integer(9999))],
    body: fn(tables) {
      let worn = worn_of(tables:, items: [chest, 99_002])
      assert slots_and_displays(worn) == [#(1, 3838)]
        as "the other item is still drawn"
      assert worn.undrawn
        == [
          #(
            Item2Id(99_002),
            NoDisplaySource(
              item2_id: 99_002,
              item_source_id: 75,
              item2_type_id: 51,
              power_level: 9999,
            ),
          ),
        ]
        as "0x140444130: no ItemDisplaySourceEntry of source 75 and type 51 holds power level 9999, so the item is listed undrawn with that reason"
      Nil
    },
  )
}

pub fn the_select_screens_slot_mask_has_a_bit_for_each_worn_armour_and_weapon_slot_and_the_item_in_its_place_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let none = SlotMask(mask: 0, item2_ids: [], dyes: [])
  let seven_dyes = [0, 0, 0, 0, 0, 0, 0]
  let in_place = fn(items) { list.map(items, Item2Id) }
  let rows = [
    #(
      [weapon, shield, hands, chest, feet, legs, shoulder],
      SlotMask(
        mask: 0x7B,
        item2_ids: in_place([chest, legs, 0, shoulder, feet, hands, weapon]),
        dyes: seven_dyes,
      ),
      "the full set: bits 0, 1, 3, 4, 5 and 6, the item of each in its place and 0 where no bit is set (0x140027380)",
    ),
    #(
      [chest],
      SlotMask(
        mask: 0x01,
        item2_ids: in_place([chest, 0, 0, 0, 0, 0, 0]),
        dyes: seven_dyes,
      ),
      "a chest: slot 1 is bit 0",
    ),
    #(
      [weapon],
      SlotMask(
        mask: 0x40,
        item2_ids: in_place([0, 0, 0, 0, 0, 0, weapon]),
        dyes: seven_dyes,
      ),
      "a weapon: slot 20 is bit 6",
    ),
    #([shield], none, "a shield (slot 43) has no mask bit"),
    #([], none, "no items"),
  ]
  list.each(rows, fn(row) {
    let #(items, expected, reason) = row
    assert worn_visual.slot_mask(drawn: worn_of(tables:, items:).drawn)
      == expected
      as reason
  })
  // A copy of the chest in an Item2Type of ItemSlot 47 (a bag), with its own display.
  fixture_tables.added(
    table: "Item2",
    copy_of: chest,
    id: 99_003,
    with: [#("item2TypeId", Integer(134)), #("itemDisplayId", Integer(3838))],
    body: fn(tables) {
      let worn = worn_of(tables:, items: [99_003])
      assert slots_and_displays(worn) == [#(47, 3838)]
        as "the bag is drawn in slot 47 from the list"
      assert worn_visual.slot_mask(drawn: worn.drawn) == none
        as "a worn bag (slot 47) has no mask bit"
      Nil
    },
  )
}

/// The mask bit of a Novice item's bag index: chest 0, legs 1, shoulder 3, feet
/// 4, hands 5 and the weapon 16 are bits 0, 1, 3, 4, 5 and 6; the shield has none
/// (`novice_tables.bag_index_of`, 0x140027380).
fn bit_of(bag_index bag_index: Int) -> Result(Int, Nil) {
  case bag_index {
    0 -> Ok(0)
    1 -> Ok(1)
    3 -> Ok(3)
    4 -> Ok(4)
    5 -> Ok(5)
    16 -> Ok(6)
    _ -> Error(Nil)
  }
}

pub fn a_slot_mask_bit_is_set_only_for_a_slot_with_a_drawn_visual_and_names_the_item_that_gave_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let sets = novice_tables.sets()
  qcheck.given(
    qcheck.tuple2(
      qcheck.bounded_int(from: 0, to: list.length(sets) - 1),
      qcheck.bounded_int(from: 0, to: 127),
    ),
    fn(drawn) {
      let #(set_index, subset) = drawn
      let assert Ok(set) = list.first(list.drop(sets, set_index))
        as "the set index is in range"
      let held =
        list.index_map(novice_tables.equipped_of(set:), fn(pair, index) {
          #(
            pair,
            int.bitwise_and(subset, int.bitwise_shift_left(1, index)) != 0,
          )
        })
        |> list.filter(fn(pair) { pair.1 })
        |> list.map(fn(pair) { pair.0 })
      let worn = worn_of(tables:, items: list.map(held, fn(pair) { pair.0 }))
      let mask = worn_visual.slot_mask(drawn: worn.drawn)
      let expected =
        list.filter_map(held, fn(pair) {
          case bit_of(bag_index: pair.1) {
            Ok(bit) -> Ok(#(bit, pair.0))
            Error(Nil) -> Error(Nil)
          }
        })
      let expected_mask =
        list.fold(expected, 0, fn(sum, pair) {
          int.bitwise_or(sum, int.bitwise_shift_left(1, pair.0))
        })
      let in_place =
        list.map([0, 1, 2, 3, 4, 5, 6], fn(bit) {
          Item2Id(result.unwrap(list.key_find(expected, bit), 0))
        })
      assert mask
        == case expected {
          [] -> SlotMask(mask: 0, item2_ids: [], dyes: [])
          _ ->
            SlotMask(mask: expected_mask, item2_ids: in_place, dyes: [
              0,
              0,
              0,
              0,
              0,
              0,
              0,
            ])
        }
    },
  )
}

/// `opcode.0xd8`: a costume's seven pieces are chest, legs, head, shoulder, feet, hands and weapon,
/// 0 for none, and bit n of its mask shows slot n. 69754 is a chest and 81334 a head piece.
pub fn a_costume_is_laid_over_the_worn_items_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let under = worn_of(tables:, items: [chest, legs, feet])
  let dressed = fn(shown_slots, pieces) {
    worn_visual.dressed(
      tables:,
      worn: under,
      costume: Some(
        HeldCostume(index: 0, shown_slots:, pieces:, dyes: [0, 0, 0, 0, 0, 0, 0]),
      ),
    )
  }
  // Every slot shown but the feet (bit 4).
  let laid = dressed(0x6F, [69_754, 0, 81_334, 0, 0, 0, 0])
  assert laid.drawn == worn_of(tables:, items: [69_754, legs, 81_334]).drawn
    as "the chest is replaced, the empty legs slot shows the worn piece, the head piece shows over nothing and the feet are hidden"
  assert list.map(laid.drawn, fn(drawn) {
      #(drawn.item2_id.value, drawn.visual.slot.value)
    })
    == [#(69_754, 1), #(legs, 2), #(81_334, 3)]
    as "each visual keeps the id of its Item2 row and the slot of its place"
  assert dressed(0, [69_754, 0, 81_334, 0, 0, 0, 0]).drawn == []
    as "a mask of 0 hides every slot"
  assert worn_visual.dressed(tables:, worn: under, costume: None) == under
    as "with no stored costume the worn items show"
  let unknown = dressed(0x7F, [262_000, 0, 0, 0, 0, 0, 0])
  assert unknown.drawn == under.drawn
    as "a piece no row names leaves the worn piece in its slot"
  assert list.map(unknown.undrawn, fn(pair) { { pair.0 }.value }) == [262_000]
    as "and is named for the log"
}

/// The chests 447 and 8774 name the colour sets 319 and 220; 81359 and 69754 name none.
pub fn an_item_is_sent_with_its_own_colour_set_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let colours = fn(worn: Worn) {
    list.map(worn.drawn, fn(drawn) {
      worn_visual.item_visual(drawn.visual).item_color_set_id
    })
  }
  let under = worn_of(tables:, items: [447])
  let covered = fn(piece) {
    worn_visual.dressed(
      tables:,
      worn: under,
      costume: Some(
        HeldCostume(
          index: 0,
          shown_slots: 0x7F,
          pieces: [piece, 0, 0, 0, 0, 0, 0],
          dyes: [0, 0, 0, 0, 0, 0, 0],
        ),
      ),
    )
  }
  assert colours(under) == [319] as "0x1401e4bad: the Item2 row's set is sent"
  assert colours(worn_of(tables:, items: [chest])) == [0]
    as "a row with none sends 0, the display's own"
  assert colours(covered(8774)) == [220] as "the set of the piece that shows"
  assert colours(covered(69_754)) == [0]
    as "a piece with none hides the worn item's set"
  assert colours(covered(0)) == [319] as "an empty slot shows the worn item's"
  // Every colour set a row names is in the client's table: a changed row for one that is not.
  fixture_tables.changed(
    table: "Item2",
    id: 447,
    with: [#("itemColorSetId", Integer(9999))],
    body: fn(tables) {
      assert colours(worn_of(tables:, items: [447])) == [0]
        as "a set with no row is drawn as 0"
      assert worn_visual.unknown_color_sets(tables:) == [Item2Id(447)]
        as "and the item is named for the load's warning"
      Nil
    },
  )
}

/// `0x14073faf0`: the shown item of an empty costume slot is the worn one, so the slot's dye is
/// drawn on it.
pub fn an_empty_costume_slot_dyes_the_worn_piece_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let head_dye = 0x8000_0001
  let legs_dye = 0x8000_0002
  let chest_dye = 0x8000_0003
  let drawn = fn(shown_slots) {
    worn_visual.dressed(
      tables:,
      worn: worn_of(tables:, items: [chest, legs, feet]),
      costume: Some(
        HeldCostume(
          index: 0,
          shown_slots:,
          pieces: [69_754, 0, 81_334, 0, 0, 0, 0],
          dyes: [chest_dye, legs_dye, head_dye, 0, 0, 0, 0],
        ),
      ),
    ).drawn
  }
  let dyes = fn(shown_slots) {
    list.map(drawn(shown_slots), fn(drawn) {
      let visual = worn_visual.item_visual(drawn.visual)
      #(visual.slot, visual.dye)
    })
  }
  assert dyes(0x7F)
    == [#(1, chest_dye), #(2, legs_dye), #(3, head_dye), #(5, 0)]
    as "the costume's piece and the worn piece under an empty slot both take the slot's dye"
  assert dyes(0x7D) == [#(1, chest_dye), #(3, head_dye), #(5, 0)]
    as "a hidden slot draws nothing"
  assert worn_visual.slot_mask(drawn: drawn(0x7F)).dyes
    == [chest_dye, legs_dye, head_dye, 0, 0, 0, 0]
    as "0x140027380: the list's dye of each place"
}
