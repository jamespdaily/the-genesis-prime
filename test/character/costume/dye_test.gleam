//// The rule of a costume's dyes (`genesis_prime/character/costume/dye`). Expected values come
//// from these places.
//// - `0x14070c8c0`: one channel costs its base (GameFormula 602: 384, 256, 128) times the slot's
////   factor (GameFormula 1326: 1.0 chest and legs, 0.7 head and shoulder, 0.8 feet and hands)
////   times the ramp's costMultiplier times 5 to the power (level - 10) / 10, rounded up, at least
////   1; a weapon is free.
//// - `0x14073faf0`: only a channel that differs from the saved costume is paid for, the shown
////   item's display must hold the channel (ItemDisplay dyeChannelFlags), and in service tokens the
////   save costs 10 (GameFormula 1176) when its credit price is not 0.
//// - `0x14073f5c0`: a packed dye is a set top bit and three 10-bit rampIndex values, channel 0
////   lowest.
//// - `enum.CostumeSaveResult` and `Prerequisite.prerequisiteTypeId.245`.
//// - The rows: DyeColorRamp 2 (rampIndex 1, multiplier 0.35, GenericUnlockEntry 101), 3 (2,
////   0.55, entry 65), 4 (3, 1.0, entry 186) and 355 (172, entry 98, behind Prerequisite 39265 of
////   one type 270 condition). Item2 81359 (chest, channels 0 to 2), 81344 (legs, 0 and 1), 81334
////   (head, 0), 81381 (shoulder, 2), 81345 (feet), 81380 (hands), 81346 (a weapon with no
////   channel) and 39208 (a weapon with channels 0 to 2).

import character/item/equip_requirement_support
import genesis_prime/character/costume/dye.{Credits, Dyed, Free, Piece, Tokens}
import genesis_prime/character/item/equip_requirement.{type Wearer, Wearer}
import genesis_prime/data/message/code_enum_costume_save_result as save_result
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/quest/prerequisite.{Checker}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/fixture_tables
import support/planted_table.{Float, Integer}
import tools/owned_test

const chest = 81_359

const legs = 81_344

const head = 81_334

const shoulder = 81_381

const feet = 81_345

const hands = 81_380

const bare_weapon = 81_346

const dyed_weapon = 39_208

/// The GenericUnlockEntry ids of ramps 2, 3, 4 and 355.
const unlocked = [101, 65, 186, 98]

/// A player of `level` whose account holds the entries.
fn dyer(level level: Int, entries entries: List(Int)) -> Wearer {
  let engineer =
    equip_requirement_support.engineer()
    |> equip_requirement_support.at_level(level)
  Wearer(
    ..engineer,
    checker: Checker(
      ..engineer.checker,
      generic_unlocks: Some(set.from_list(entries)),
    ),
  )
}

fn piece(
  item_slot item_slot: Int,
  shown shown: Int,
  asked asked: #(Int, Int, Int),
) -> dye.Piece {
  Piece(item_slot:, shown: Some(shown), asked:, saved: 0)
}

/// The packed dye of three rampIndex values (`0x14073f5c0`).
fn packed(first: Int, second: Int, third: Int) -> Int {
  0x8000_0000 + first + second * 1024 + third * 1_048_576
}

fn judged(
  tables tables: table_store.Tables,
  wearer wearer: Wearer,
  pieces pieces: List(dye.Piece),
  in_tokens in_tokens: Bool,
) {
  dye.judged(tables:, wearer:, pieces:, in_tokens:)
}

fn price_of(
  tables tables: table_store.Tables,
  level level: Int,
  pieces pieces: List(dye.Piece),
) {
  let assert Ok(Dyed(price:, ..)) =
    judged(
      tables:,
      wearer: dyer(level:, entries: unlocked),
      pieces:,
      in_tokens: False,
    )
    as "the dyes are taken"
  price
}

pub fn a_dye_channel_has_the_clients_price_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let one = fn(item_slot, shown, asked, level) {
    price_of(tables:, level:, pieces: [piece(item_slot:, shown:, asked:)])
  }
  list.each(
    [
      #("a chest, channel 0, level 10", 1, chest, #(4, 0, 0), 10, 384),
      #("channel 1", 1, chest, #(0, 4, 0), 10, 256),
      #("channel 2", 1, chest, #(0, 0, 4), 10, 128),
      #("legs: 1.0", 2, legs, #(4, 0, 0), 10, 384),
      #("a head: 0.7, 268.8 rounded up", 3, head, #(4, 0, 0), 10, 269),
      #("a shoulder: 0.7", 4, shoulder, #(0, 0, 4), 10, 90),
      #("feet: 0.8, 307.2 rounded up", 5, feet, #(4, 0, 0), 10, 308),
      #("hands: 0.8", 6, hands, #(4, 0, 0), 10, 308),
      #("level 20: 5 times", 1, chest, #(4, 0, 0), 20, 1920),
      #("level 50: 625 times", 1, chest, #(4, 0, 0), 50, 240_000),
      #("a cheap ramp: 0.35", 1, chest, #(2, 0, 0), 10, 135),
      #("a cheap ramp at level 20", 1, chest, #(2, 0, 0), 20, 672),
      #("three channels add up", 1, chest, #(4, 4, 4), 10, 768),
    ],
    fn(row) {
      let #(name, item_slot, shown, asked, level, price) = row
      assert one(item_slot, shown, asked, level) == Credits(price) as name
    },
  )
  assert price_of(tables:, level: 10, pieces: [
      piece(item_slot: 1, shown: chest, asked: #(4, 0, 0)),
      piece(item_slot: 2, shown: legs, asked: #(0, 4, 0)),
    ])
    == Credits(640)
    as "two pieces add up"
  assert one(20, dyed_weapon, #(4, 4, 4), 50) == Free as "a weapon is free"
  // No ramp of the client's costs nothing: a changed row, so that the least price shows.
  fixture_tables.changed(
    table: "DyeColorRamp",
    id: 4,
    with: [#("costMultiplier", Float(0.0))],
    body: fn(tables) {
      assert price_of(tables:, level: 10, pieces: [
          piece(item_slot: 1, shown: chest, asked: #(4, 0, 0)),
        ])
        == Credits(1)
        as "a channel costs at least 1"
      Nil
    },
  )
}

pub fn only_a_changed_channel_is_paid_for_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let saved = packed(1, 2, 3)
  let asked = fn(asked) {
    judged(
      tables:,
      wearer: dyer(level: 10, entries: unlocked),
      pieces: [Piece(item_slot: 1, shown: Some(chest), asked:, saved:)],
      in_tokens: False,
    )
  }
  assert asked(#(2, 3, 4)) == Ok(Dyed(dyes: [saved], price: Free))
    as "the same dyes again are free"
  assert asked(#(0, 0, 0)) == Ok(Dyed(dyes: [0], price: Free))
    as "a dye taken off is free"
  assert asked(#(0, 3, 4)) == Ok(Dyed(dyes: [packed(0, 2, 3)], price: Free))
    as "one taken off beside two kept"
  assert asked(#(4, 3, 4))
    == Ok(Dyed(dyes: [packed(3, 2, 3)], price: Credits(384)))
    as "only the changed channel 0 is paid for"
}

pub fn tokens_pay_10_for_a_priced_save_and_nothing_for_a_free_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let in_tokens = fn(asked, saved) {
    judged(
      tables:,
      wearer: dyer(level: 50, entries: unlocked),
      pieces: [Piece(item_slot: 1, shown: Some(chest), asked:, saved:)],
      in_tokens: True,
    )
  }
  assert in_tokens(#(4, 4, 4), 0)
    == Ok(Dyed(dyes: [packed(3, 3, 3)], price: Tokens(10)))
    as "GameFormula 1176: 10 tokens whatever the credit price"
  assert in_tokens(#(4, 4, 4), packed(3, 3, 3))
    == Ok(Dyed(dyes: [packed(3, 3, 3)], price: Free))
    as "nothing changed: no token"
}

pub fn a_dye_is_refused_with_the_clients_code_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let refused = fn(shown, item_slot, asked, entries) {
    judged(
      tables:,
      wearer: dyer(level: 10, entries:),
      pieces: [Piece(item_slot:, shown:, asked:, saved: 0)],
      in_tokens: False,
    )
  }
  list.each(
    [
      #("no row", Some(chest), 1, #(9999, 0, 0), save_result.InvalidDye),
      #(
        "legs hold no channel 2",
        Some(legs),
        2,
        #(0, 0, 4),
        save_result.InvalidDye,
      ),
      #(
        "a weapon with no channel",
        Some(bare_weapon),
        20,
        #(4, 0, 0),
        save_result.InvalidDye,
      ),
      #("no item shown", None, 1, #(4, 0, 0), save_result.InvalidDye),
      #(
        "a dye not learned",
        Some(chest),
        1,
        #(5, 0, 0),
        save_result.DyeNotUnlocked,
      ),
      #(
        "a ramp no entry unlocks",
        Some(chest),
        1,
        #(1, 0, 0),
        save_result.DyeNotUnlocked,
      ),
      #(
        "a learned dye behind a prerequisite of a type that is not read",
        Some(chest),
        1,
        #(355, 0, 0),
        save_result.DyeNotUnlocked,
      ),
    ],
    fn(row) {
      let #(name, shown, item_slot, asked, result) = row
      assert refused(shown, item_slot, asked, unlocked) == Error(result) as name
    },
  )
  assert refused(Some(chest), 1, #(4, 0, 0), [])
    == Error(save_result.DyeNotUnlocked)
    as "an account with no entry"
  // No ramp names a prerequisite the server reads: a changed row, ramp 4 behind Prerequisite 3,
  // which only a Warrior passes.
  fixture_tables.changed(
    table: "DyeColorRamp",
    id: 4,
    with: [#("prerequisiteId", Integer(3))],
    body: fn(tables) {
      let pieces = [piece(item_slot: 1, shown: chest, asked: #(4, 0, 0))]
      let engineer = dyer(level: 10, entries: unlocked)
      assert judged(tables:, wearer: engineer, pieces:, in_tokens: False)
        == Error(save_result.DyeNotUnlocked)
        as "its prerequisite fails"
      let warrior =
        dyer(level: 10, entries: unlocked)
        |> equip_requirement_support.of_class(1)
      let assert Ok(_) =
        judged(tables:, wearer: warrior, pieces:, in_tokens: False)
        as "its prerequisite passes"
      Nil
    },
  )
}

pub fn a_saved_dye_stays_when_the_worn_piece_changes_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let saved = packed(0, 0, 3)
  // The head holds channel 0 alone, and the account no longer holds the dye's entry.
  let shown = fn(shown, asked) {
    judged(
      tables:,
      wearer: dyer(level: 10, entries: []),
      pieces: [Piece(item_slot: 1, shown:, asked:, saved:)],
      in_tokens: False,
    )
  }
  assert shown(Some(head), #(0, 0, 4)) == Ok(Dyed(dyes: [saved], price: Free))
    as "the channel and the entry are gone, and the dye is kept"
  assert shown(None, #(0, 0, 4)) == Ok(Dyed(dyes: [saved], price: Free))
    as "kept with no item shown"
  assert shown(Some(chest), #(0, 0, 3)) == Error(save_result.DyeNotUnlocked)
    as "another dye in the channel is judged as new"
}

pub fn three_ramps_are_packed_as_the_client_unpacks_them_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let packed_of = fn(asked) {
    let assert Ok(Dyed(dyes:, ..)) =
      judged(
        tables:,
        wearer: dyer(level: 10, entries: unlocked),
        pieces: [piece(item_slot: 1, shown: chest, asked:)],
        in_tokens: False,
      )
      as "the dyes are taken"
    dyes
  }
  assert packed_of(#(2, 3, 4)) == [0x8000_0000 + 1 + 2 * 1024 + 3 * 1_048_576]
    as "the rampIndexes 1, 2 and 3 of the ramps 2, 3 and 4, channel 0 lowest"
  assert packed_of(#(0, 0, 4)) == [0x8030_0000] as "channel 2 alone"
  assert packed_of(#(0, 0, 0)) == [0] as "no dye is 0, with the top bit clear"
}
