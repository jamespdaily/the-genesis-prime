//// The rule of costumes (`genesis_prime/character/costume/costume`). Expected values come from
//// these places.
//// - `0x1403b8f00` and `0x14041c210`: what the client's unlock refuses, in its order, and the
////   price, 75 credits (GameFormula 1204) times the item's level: its power level, its power
////   core's for a crafted item, the wearer's for a level-scaled one.
//// - `0x1403ac780`: the client finds a held item at the locations 0, 1, 2, 5, 8, 9 and 10.
//// - `0x140763690`: at most 350 looks (GameFormula 1203) plus the count of entitlement 36.
//// - `0x1403b90b0`: a look one of the player's costumes holds is not forgotten.
//// - `0x14041f750`: a costume piece forgives the level, and the proficiency of all but a weapon.
//// - `0x1403b8dc0`: a wear is refused for the index worn, an index above 11 or not open, in
////   combat and within 15 seconds; the server allows 5 seconds less.
//// - `enum.CostumeSaveResult` and `enum.CostumeUnlockResult`: the results' numbers. The order of
////   a save's checks is bezgelor's.
//// - The items are client rows: 81359 a Warrior's chest (power level 2), 81344 legs, 81346 a
////   Warrior's weapon, 81348 a weapon a Warrior has no proficiency for, 81362 a light chest a
////   Warrior has no proficiency for, 69754 a chest of level 50, 13394 a level-scaled chest,
////   81404 a crafted weapon (power level 20) with the power core 84107 (power level 18), and
////   8534 a shield.

import character/item/equip_requirement_support
import genesis_prime/character/account_currency
import genesis_prime/character/costume/costume.{type Wardrobe, Wardrobe}
import genesis_prime/character/item/currency
import genesis_prime/character/item/equip_requirement.{type Wearer, Wearer}
import genesis_prime/character/item/wearer
import genesis_prime/data/message/code_enum_costume_save_result as save_result
import genesis_prime/data/message/code_enum_costume_unlock_result as look_result
import genesis_prime/data/message/costume_changed.{CostumeChanged}
import genesis_prime/data/message/costume_entry.{CostumeEntry}
import genesis_prime/data/message/costume_list.{CostumeList}
import genesis_prime/data/message/costume_look_list.{CostumeLookList}
import genesis_prime/data/message/costume_look_result.{CostumeLookResult}
import genesis_prime/data/message/costume_piece.{type CostumePiece, CostumePiece}
import genesis_prime/data/message/costume_save_request.{
  type CostumeSaveRequest, CostumeSaveRequest,
}
import genesis_prime/data/message/costume_save_result.{CostumeSaveResult}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type HeldItem, CurrencyChange, HeldAccountCurrency, HeldCostume, HeldItem,
  PaidInCredits, PaidInTokens,
}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/character_tables
import support/costume_support
import support/crafted_support
import support/fixture_tables
import support/message_support
import support/planted_table.{Integer}
import support/vendor_support
import tools/owned_test

const chest = 81_359

const legs = 81_344

const weapon = 81_346

const foreign_weapon = 81_348

const light_chest = 81_362

const level_50_chest = 69_754

const scaled_chest = 13_394

const shield = 8534

/// A Warrior of level 1, with the Warrior's proficiencies (`Class.startingItemProficiencies` 18).
fn warrior() -> Wearer {
  Wearer(
    ..equip_requirement_support.engineer()
    |> equip_requirement_support.of_class(1),
    item_proficiencies: 18,
  )
}

fn bagged(item2_id item2_id: Int) -> HeldItem {
  vendor_support.in_bag(guid: 7, item2_id:, index: 0, count: 1)
}

/// 350 looks (GameFormula 1203), none of them one of the tests' items.
fn three_hundred_fifty() -> List(Int) {
  int.range(from: 1, to: 351, with: [], run: fn(looks, look) { [look, ..looks] })
}

fn nothing_stored() -> Wardrobe {
  costume.loaded(held: store.no_wardrobe)
}

fn holding(looks looks: List(Int)) -> Wardrobe {
  Wardrobe(..nothing_stored(), looks: set.from_list(looks))
}

/// What an unlock of the item held at its place makes of a purse of `credits`.
fn unlock(
  tables tables: table_store.Tables,
  item item: HeldItem,
  wardrobe wardrobe: Wardrobe,
  credits credits: Int,
  level level: Int,
  offered offered: List(Int),
  extra_looks extra_looks: Int,
) -> Result(costume.Change, costume.Refusal) {
  costume.unlock(
    tables:,
    wardrobe:,
    items: [item],
    offered: set.from_list(offered),
    currencies: currency.Currencies(dict.from_list([#(1, credits)])),
    level:,
    extra_looks:,
    place: ItemPlace(location: item.location, bag_index: item.bag_index),
  )
}

fn paid(
  item item: HeldItem,
  level level: Int,
) -> Result(costume.Change, costume.Refusal) {
  unlock(
    tables: character_tables.shared(),
    item:,
    wardrobe: nothing_stored(),
    credits: 100_000,
    level:,
    offered: [],
    extra_looks: 0,
  )
}

pub fn a_look_costs_75_credits_for_each_item_level_test() -> Nil {
  use <- owned_test.run(60_000)
  let crafted =
    crafted_support.held(
      guid: 7,
      item2_id: 81_404,
      crafted: Some(crafted_support.crafted(
        property_ids: [0, 0, 0, 0, 0],
        charges: [0, 0, 0, 0, 0],
        split: 0,
        maker: 1,
      )),
    )
  list.each(
    [
      #("a plain item, by its power level 2", bagged(chest), 30, 150),
      #(
        "a level-scaled item, by the wearer's level 30",
        bagged(scaled_chest),
        30,
        2250,
      ),
      #("a crafted item, by its power core's level 18", crafted, 30, 1350),
    ],
    fn(row) {
      let #(name, item, level, price) = row
      let assert Ok(costume.Unlocked(paid: Some(change), ..)) =
        paid(item:, level:)
        as { name <> ": is unlocked for credits" }
      assert change
        == CurrencyChange(
          currency_type_id: 1,
          held: 100_000,
          after: 100_000 - price,
        )
        as name
    },
  )
}

pub fn an_unlock_is_refused_with_the_clients_code_test() -> Nil {
  use <- owned_test.run(60_000)
  let many = three_hundred_fifty()
  let item = bagged(chest)
  let refused = fn(name, got, result, item2_id) {
    assert got == Error(costume.LookRefused(result:, item2_id:)) as name
  }
  let ask = fn(item, looks, credits, offered) {
    unlock(
      tables: character_tables.shared(),
      item:,
      wardrobe: holding(looks),
      credits:,
      level: 1,
      offered:,
      extra_looks: 0,
    )
  }
  refused("a shield's slot", ask(bagged(shield), [], 1000, []), 12, shield)
  // A copy of the chest with the flags of a proxy item.
  fixture_tables.added(
    table: "Item2",
    copy_of: chest,
    id: 99_001,
    with: [#("flags", Integer(0x4000))],
    body: fn(tables) {
      refused(
        "a proxy item",
        unlock(
          tables:,
          item: bagged(99_001),
          wardrobe: nothing_stored(),
          credits: 1000,
          level: 1,
          offered: [],
          extra_looks: 0,
        ),
        12,
        99_001,
      )
    },
  )
  refused("a look already unlocked", ask(item, [chest], 1000, []), 1, chest)
  refused("a full wardrobe", ask(item, many, 1000, []), 2, chest)
  refused("a credit short of 150", ask(item, [], 149, []), 7, chest)
  refused("full and poor: full", ask(item, many, 0, []), 2, chest)
  refused(
    "an item in the realm bank",
    ask(HeldItem(..item, location: store.realm_bank_location), [], 1000, []),
    3,
    chest,
  )
  refused("an item offered in a trade", ask(item, [], 1000, [7]), 3, chest)
  // An item in the bank (location 2) is taken: both bits, soulbound (1) and no refund, and the
  // price of 150 credits.
  let banked = HeldItem(..item, location: 2)
  assert ask(banked, [], 150, [])
    == Ok(costume.Unlocked(
      item: banked,
      flags_set: int.bitwise_or(1, store.no_refund_bit),
      paid: Some(CurrencyChange(currency_type_id: 1, held: 150, after: 0)),
    ))
    as "an item in the bank is unlocked"
  assert ask(HeldItem(..item, location: 4), [], 1000, [])
    == Error(costume.NotSent)
    as "a location the client's lookup never finds an item at"
  assert costume.refusal_frames(costume.LookRefused(result: 7, item2_id: chest))
    == [look_frame(item2_id: chest, result: look_result.InsufficientCredits)]
    as "a refusal is answered with 0x259"
  // An unlock the store did not take.
  let unsaved = fn(constraint) {
    costume.unsaved_frames(
      change: costume.Unlocked(item:, flags_set: 1, paid: None),
      constraint:,
    )
  }
  assert unsaved(Some("account_costume_item_pkey"))
    == [look_frame(item2_id: chest, result: look_result.AlreadyKnown)]
    as "a look the store holds already is answered with 1"
  assert unsaved(None)
    == [look_frame(item2_id: chest, result: look_result.UnknownFailure)]
    as "an unlock not saved is answered with 3"
}

fn look_frame(
  item2_id item2_id: Int,
  result result: look_result.CodeEnumCostumeUnlockResult,
) -> Frame {
  message_support.encoded_frame(
    costume_look_result.message_id,
    costume_look_result.encode(CostumeLookResult(item2_id:, result:)),
  )
}

pub fn entitlement_36_makes_room_for_more_looks_test() -> Nil {
  use <- owned_test.run(60_000)
  let full = holding(three_hundred_fifty())
  let ask = fn(extra_looks) {
    unlock(
      tables: character_tables.shared(),
      item: bagged(chest),
      wardrobe: full,
      credits: 1000,
      level: 1,
      offered: [],
      extra_looks:,
    )
  }
  assert ask(0) == Error(costume.LookRefused(result: 2, item2_id: chest))
    as "look 351 is refused with no extra look"
  let assert Ok(costume.Unlocked(..)) = ask(1)
    as "look 351 is taken with one extra look"
  Nil
}

pub fn a_look_a_costume_uses_is_not_forgotten_test() -> Nil {
  use <- owned_test.run(60_000)
  let wearing = fn(item2_id) {
    Wardrobe(
      ..holding([chest]),
      costumes: dict.from_list([
        #(2, costume_support.chest_only(index: 2, shown_slots: 127, item2_id:)),
      ]),
    )
  }
  assert costume.forget(wardrobe: wearing(chest), item2_id: chest)
    == Error(costume.LookRefused(result: 8, item2_id: chest))
    as "a costume holds the look"
  assert costume.forget(wardrobe: wearing(0), item2_id: chest)
    == Ok(costume.Forgot(item2_id: chest))
    as "no costume holds the look"
  assert costume.answer_frames(costume.Forgot(item2_id: chest))
    == [look_frame(item2_id: chest, result: look_result.ForgetItemSuccess)]
    as "a forget is answered with the result 4"
  assert costume.forget(wardrobe: holding([chest]), item2_id: legs)
    == Error(costume.LookRefused(result: 9, item2_id: legs))
    as "a look that is not unlocked"
  assert costume.unsaved_frames(
      change: costume.Forgot(item2_id: chest),
      constraint: None,
    )
    == [look_frame(item2_id: chest, result: look_result.ForgetItemFailed)]
    as "a forget not saved is answered with 5"
}

fn piece(item2_id item2_id: Int) -> CostumePiece {
  CostumePiece(item2_id:, dye_1: 0, dye_2: 0, dye_3: 0)
}

/// A save of the costume at index 0 with these chest, legs and weapon pieces.
fn request(chest chest: Int, legs legs: Int, weapon weapon: Int) {
  CostumeSaveRequest(
    index: 0,
    kind: 0,
    mannequin_decor_id: 0,
    chest: piece(chest),
    legs: piece(legs),
    head: piece(0),
    shoulder: piece(0),
    feet: piece(0),
    hands: piece(0),
    weapon: piece(weapon),
    shown_slots: 0x7F,
    service_token: 0,
  )
}

fn save(
  wardrobe wardrobe: Wardrobe,
  request request: CostumeSaveRequest,
) -> Result(costume.Change, costume.Refusal) {
  costume.save(
    tables: character_tables.shared(),
    wardrobe:,
    wearer: warrior(),
    items: [],
    currencies: currency.Currencies(dict.new()),
    account_currencies: account_currency.from_held(held: []),
    open: 4,
    request:,
  )
}

/// A save of the chest with DyeColorRamp 2 (rampIndex 1) on its channel 0.
fn dyed(item2_id: Int) -> CostumeSaveRequest {
  CostumeSaveRequest(
    ..request(chest: item2_id, legs: 0, weapon: 0),
    chest: CostumePiece(item2_id:, dye_1: 2, dye_2: 0, dye_3: 0),
  )
}

pub fn a_save_is_refused_with_the_clients_code_test() -> Nil {
  use <- owned_test.run(60_000)
  let wardrobe = holding([chest, legs, weapon, foreign_weapon])
  let good = request(chest:, legs: 0, weapon: 0)
  list.each(
    [
      #("a mannequin's costume", CostumeSaveRequest(..good, kind: 1), 4),
      #("the index 12", CostumeSaveRequest(..good, index: 12), 1),
      #("the index 4 with four open", CostumeSaveRequest(..good, index: 4), 2),
      #("an item no row names", request(chest: 262_000, legs: 0, weapon: 0), 6),
      #("legs in the chest slot", request(chest: legs, legs: 0, weapon: 0), 7),
      #(
        "a look not unlocked",
        request(chest: light_chest, legs: 0, weapon: 0),
        5,
      ),
      #(
        "a weapon the class cannot use",
        request(chest: 0, legs: 0, weapon: foreign_weapon),
        7,
      ),
      #("a look not unlocked is judged before its dye", dyed(light_chest), 5),
      #(
        "a mannequin and an index of 12: the kind is first",
        CostumeSaveRequest(..good, kind: 1, index: 12),
        4,
      ),
      #(
        "an unknown chest and legs not unlocked: the chest is first",
        request(chest: 262_000, legs: light_chest, weapon: 0),
        6,
      ),
    ],
    fn(row) {
      let #(name, asked, result) = row
      assert save(wardrobe:, request: asked)
        == Error(costume.CostumeRefused(
          result:,
          index: asked.index,
          kind: asked.kind,
        ))
        as name
    },
  )
  assert save(wardrobe:, request: good)
    == Ok(costume.Saved(
      costume: costume_support.chest_only(
        index: 0,
        shown_slots: 0x7F,
        item2_id: chest,
      ),
      paid: None,
    ))
    as "a costume of unlocked looks is saved"
  // A look forgotten since the save stays in that costume, and a new use of it is refused.
  let kept =
    Wardrobe(
      ..nothing_stored(),
      costumes: dict.from_list([
        #(
          0,
          costume_support.chest_only(
            index: 0,
            shown_slots: 0x7F,
            item2_id: chest,
          ),
        ),
      ]),
    )
  // The chest with a prerequisite of a type the server does not read (Prerequisite 39240, one
  // condition of type 270): refused as unusable, and the log is told why.
  fixture_tables.changed(
    table: "Item2",
    id: chest,
    with: [#("prerequisiteId", Integer(39_240))],
    body: fn(tables) {
      let assert Error(
        costume.PieceUnchecked(why:, index: 0, kind: 0) as refusal,
      ) =
        costume.save(
          tables:,
          wardrobe:,
          wearer: warrior(),
          items: [],
          currencies: currency.Currencies(dict.new()),
          account_currencies: account_currency.from_held(held: []),
          open: 4,
          request: good,
        )
        as "a piece the server cannot judge is refused"
      assert why
        == "Item2 81359 asks a prerequisite of type 270, which the server does not read"
      assert costume.refusal_frames(refusal)
        == [
          message_support.encoded_frame(
            costume_save_result.message_id,
            costume_save_result.encode(CostumeSaveResult(
              index: 0,
              kind: 0,
              result: save_result.UnusableItem,
            )),
          ),
        ]
        as "and the client is told it is unusable"
    },
  )
  let assert Ok(costume.Saved(..)) = save(wardrobe: kept, request: good)
    as "the costume that holds it keeps it"
  assert save(wardrobe: kept, request: CostumeSaveRequest(..good, index: 1))
    == Error(costume.CostumeRefused(result: 5, index: 1, kind: 0))
    as "another costume cannot take it"
  assert costume.refusal_frames(costume.CostumeRefused(
      result: 9,
      index: 1,
      kind: 0,
    ))
    == [
      message_support.encoded_frame(
        costume_save_result.message_id,
        costume_save_result.encode(CostumeSaveResult(
          index: 1,
          kind: 0,
          result: save_result.DyeNotUnlocked,
        )),
      ),
    ]
    as "a refusal is answered with 0x257"
  assert costume.unsaved_frames(
      change: costume.Saved(
        costume: costume_support.chest_only(
          index: 1,
          shown_slots: 0x7F,
          item2_id: chest,
        ),
        paid: None,
      ),
      constraint: None,
    )
    == [
      message_support.encoded_frame(
        costume_save_result.message_id,
        costume_save_result.encode(CostumeSaveResult(
          index: 1,
          kind: 0,
          result: save_result.UnknownError,
        )),
      ),
    ]
    as "a save not saved is answered with 12"
}

pub fn a_dyed_save_is_paid_from_what_is_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let wardrobe = holding([chest])
  // The dyes are paid from what is held: ramp 2 on the chest costs 32 credits at level 1
  // (384 x 0.35 x 5 to the power -0.9, `0x14070c8c0`), or 10 service tokens.
  let learned =
    wearer.with_unlocks(
      wearer: warrior(),
      generic_unlocks: set.from_list([101]),
      looks: set.new(),
    )
  let paying = fn(in_tokens, credits, tokens) {
    costume.save(
      tables: character_tables.shared(),
      wardrobe:,
      wearer: learned,
      items: [],
      currencies: currency.Currencies(
        dict.from_list([#(currency.credits_type, credits)]),
      ),
      account_currencies: account_currency.from_held(held: [
        HeldAccountCurrency(account_currency_type_id: 9, amount: tokens),
      ]),
      open: 4,
      request: CostumeSaveRequest(..dyed(chest), service_token: in_tokens),
    )
  }
  assert paying(0, 31, 10)
    == Error(costume.CostumeRefused(result: 11, index: 0, kind: 0))
    as "a credit short"
  assert paying(1, 32, 9)
    == Error(costume.CostumeRefused(result: 10, index: 0, kind: 0))
    as "a token short"
  let paid = fn(change) {
    let assert Ok(costume.Saved(costume:, paid:)) = change
      as "the dyed costume is saved"
    #(costume.dyes, paid)
  }
  let dyes = [0x8000_0001, 0, 0, 0, 0, 0, 0]
  assert paid(paying(0, 40, 0))
    == #(
      dyes,
      Some(
        PaidInCredits(CurrencyChange(
          currency_type_id: currency.credits_type,
          held: 40,
          after: 8,
        )),
      ),
    )
    as "paid in credits"
  assert paid(paying(1, 0, 12))
    == #(
      dyes,
      Some(
        PaidInTokens(CurrencyChange(currency_type_id: 9, held: 12, after: 2)),
      ),
    )
    as "paid in service tokens"
}

pub fn a_costume_forgives_the_level_but_not_a_weapons_proficiency_test() -> Nil {
  use <- owned_test.run(60_000)
  let wardrobe = holding([level_50_chest, light_chest, foreign_weapon, weapon])
  let asked = fn(chest, weapon) {
    save(wardrobe:, request: request(chest:, legs: 0, weapon:))
  }
  let assert Ok(costume.Saved(..)) = asked(level_50_chest, 0)
    as "a level 1 player wears the look of a level 50 chest"
  let assert Ok(costume.Saved(..)) = asked(light_chest, weapon)
    as "armor the class has no proficiency for"
  assert asked(0, foreign_weapon)
    == Error(costume.CostumeRefused(result: 7, index: 0, kind: 0))
    as "a weapon the class has no proficiency for"
}

pub fn a_costume_is_worn_once_in_15_seconds_and_not_in_combat_test() -> Nil {
  use <- owned_test.run(60_000)
  let wear = fn(wardrobe, index, in_combat, now_ms) {
    costume.wear(wardrobe:, index:, open: 4, in_combat:, now_ms:)
  }
  // After a play no time of a change is kept: the first wear is taken at once, and a costume
  // never saved is taken.
  let played =
    costume.loaded(held: store.HeldWardrobe(
      looks: [],
      costumes: [],
      worn: Some(1),
    ))
  let assert Ok(#(changed, costume.Wore(index: Some(2)))) =
    wear(played, 2, False, 100_000)
    as "a wear right after a play"
  let worn = costume.applied(wardrobe: changed, change: costume.Wore(Some(2)))
  assert worn.worn == Some(2) as "the stored change is the index worn"
  let assert Error(costume.WearRefused(_)) = wear(worn, 0, False, 109_900)
    as "9.9 seconds after the change"
  let assert Ok(#(_, costume.Wore(index: Some(0)))) =
    wear(worn, 0, False, 110_000)
    as "10 seconds after the change"
  // The index worn now writes nothing and leaves the time alone.
  assert wear(worn, 2, False, 109_900) == Error(costume.WornAlready)
    as "the index worn now"
  assert wear(nothing_stored(), 0xFFFFFFFF, False, 0)
    == Error(costume.WornAlready)
    as "none worn and -1 asked"
  let assert Ok(#(_, costume.Wore(index: None))) =
    wear(worn, 0xFFFFFFFF, False, 200_000)
    as "-1 takes the costume off"
  assert costume.unsaved_frames(change: costume.Wore(Some(2)), constraint: None)
    == []
    as "a wear not saved is only logged"
  list.each(
    [
      #("-2", 0xFFFFFFFE, False),
      #("an index of 4 with four open", 4, False),
      #("an index of 12", 12, False),
      #("in combat", 3, True),
    ],
    fn(row) {
      let #(name, index, in_combat) = row
      let assert Error(costume.WearRefused(_)) =
        wear(worn, index, in_combat, 200_000)
        as name
    },
  )
}

pub fn a_costume_is_sent_with_each_piece_in_its_own_field_test() -> Nil {
  use <- owned_test.run(60_000)
  // Seven items and seven dyes that differ, so that no two fields can change places unseen.
  let worn =
    HeldCostume(
      index: 3,
      shown_slots: 0x55,
      pieces: [11, 12, 13, 14, 15, 16, 17],
      dyes: [21, 22, 23, 24, 25, 26, 27],
    )
  let entry =
    CostumeEntry(
      index: 3,
      shown_slots: 0x55,
      kind: 0,
      item_chest: 11,
      item_legs: 12,
      item_head: 13,
      item_shoulder: 14,
      item_feet: 15,
      item_hands: 16,
      item_weapon: 17,
      dye_chest: 21,
      dye_legs: 22,
      dye_head: 23,
      dye_shoulder: 24,
      dye_feet: 25,
      dye_hands: 26,
      dye_weapon: 27,
    )
  assert costume.answer_frames(costume.Saved(costume: worn, paid: None))
    == [
      message_support.encoded_frame(
        costume_changed.message_id,
        costume_changed.encode(CostumeChanged(costume: entry)),
      ),
      message_support.encoded_frame(
        costume_save_result.message_id,
        costume_save_result.encode(CostumeSaveResult(
          index: 3,
          kind: 0,
          result: save_result.Saved,
        )),
      ),
    ]
    as "a save is answered with the costume, then its result"
  let bare = costume_support.chest_only(index: 0, shown_slots: 0, item2_id: 0)
  let bare_entry =
    CostumeEntry(
      ..entry,
      index: 0,
      shown_slots: 0,
      item_chest: 0,
      item_legs: 0,
      item_head: 0,
      item_shoulder: 0,
      item_feet: 0,
      item_hands: 0,
      item_weapon: 0,
      dye_chest: 0,
      dye_legs: 0,
      dye_head: 0,
      dye_shoulder: 0,
      dye_feet: 0,
      dye_hands: 0,
      dye_weapon: 0,
    )
  assert costume.play_frames(
      wardrobe: costume.loaded(held: store.HeldWardrobe(
        looks: [legs, 17, chest],
        costumes: [worn, bare],
        worn: None,
      )),
    )
    == [
      message_support.encoded_frame(
        costume_list.message_id,
        costume_list.encode(CostumeList(costumes: [bare_entry, entry])),
      ),
      message_support.encoded_frame(
        costume_look_list.message_id,
        costume_look_list.encode(CostumeLookList(item2_ids: [17, legs, chest])),
      ),
    ]
    as "a play sends the costumes by index and the looks by id"
  assert costume.play_frames(wardrobe: nothing_stored()) == []
    as "a play with nothing stored sends neither list"
}
