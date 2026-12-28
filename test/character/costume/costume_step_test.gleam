//// What the character does with the store's answer to a change of the costumes
//// (`genesis_prime/character/costume/costume_step` `answered`), driven from the client's ask.
//// Expected values come from these places.
//// - `CostumesAnswer` (`platform/store/store`): `CostumeNotSaved` and `CostumeRefused` both say
////   that nothing was stored, so the character holds what it held before the ask.
//// - `enum.CostumeUnlockResult` and `enum.CostumeSaveResult`: a look stored already 1, an unlock
////   not saved 3, a forget not saved 5, a save not saved 12. The client has no result for a wear.
//// - A costume is drawn over the worn items and changes with it: a save of the one worn, a rise in
////   level and -1, which takes it off, each give the unit the gear anew. The client draws nothing
////   itself on 0xD8 (`opcode.0xd8`) or on a wear (`0x1403b8dc0`).
//// - 81344 is a Warrior's legs with the display 3840; 81359 is a Warrior's chest of the power level 2, so its look costs 150 credits.

import genesis_prime/character/account_currency
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, ToLink, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/costume/costume
import genesis_prime/character/experience.{
  Credited, GainSent, LevelRose, Progress,
}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/character/path_window
import genesis_prime/data/message/client_request
import genesis_prime/data/message/code_enum_costume_save_result as save_result
import genesis_prime/data/message/code_enum_costume_unlock_result as look_result
import genesis_prime/data/message/costume_asked.{type CostumeAsked}
import genesis_prime/data/message/costume_changed
import genesis_prime/data/message/costume_look_forget_request.{
  CostumeLookForgetRequest,
}
import genesis_prime/data/message/costume_look_result.{CostumeLookResult}
import genesis_prime/data/message/costume_look_unlock_request.{
  CostumeLookUnlockRequest,
}
import genesis_prime/data/message/costume_piece.{CostumePiece}
import genesis_prime/data/message/costume_save_request.{CostumeSaveRequest}
import genesis_prime/data/message/costume_save_result.{CostumeSaveResult}
import genesis_prime/data/message/costume_wear_request.{CostumeWearRequest}
import genesis_prime/data/message/item_flags_changed
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogError, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/item/gear.{type Gear}
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/item_refund
import genesis_prime/shared/unit/copy
import genesis_prime/unit/message as unit_message
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set.{type Set}
import support/character_rule_driver_support as driver
import support/character_tables
import support/costume_support
import support/message_support
import support/rune_support
import support/vendor_support
import tools/owned_test

const chest = 81_359

const legs = 81_344

/// The ItemDisplay row of the legs.
const legs_display = 3840

/// A Warrior with the chest in the first bag slot, 1000 credits and the look of the legs.
fn holding_a_chest() -> #(State, Rules) {
  let #(state, rules) =
    rune_support.entered_on(
      tables: character_tables.shared(),
      class: 1,
      level: 3,
      items: [
        vendor_support.in_bag(guid: 7, item2_id: chest, index: 0, count: 1),
      ],
    )
  #(
    State(
      ..state,
      currencies: currency.Currencies(dict.from_list([#(1, 1000)])),
      wardrobe: costume.Wardrobe(..state.wardrobe, looks: set.from_list([legs])),
    ),
    rules,
  )
}

fn asks(asked: CostumeAsked) -> character_message.Message {
  rune_support.sends(intent_character.AfterUnit(client_request.Costume(asked:)))
}

fn save_of_the_legs() -> CostumeAsked {
  let none = CostumePiece(item2_id: 0, dye_1: 0, dye_2: 0, dye_3: 0)
  costume_asked.CostumeSaveRequest(CostumeSaveRequest(
    index: 1,
    kind: 0,
    mannequin_decor_id: 0,
    chest: none,
    legs: CostumePiece(..none, item2_id: legs),
    head: none,
    shoulder: none,
    feet: none,
    hands: none,
    weapon: none,
    shown_slots: 0x7F,
    service_token: 0,
  ))
}

fn look_frame(
  item2_id: Int,
  result: look_result.CodeEnumCostumeUnlockResult,
) -> Frame {
  message_support.encoded_frame(
    costume_look_result.message_id,
    costume_look_result.encode(CostumeLookResult(item2_id:, result:)),
  )
}

pub fn a_costume_change_the_store_did_not_keep_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let unlock =
    costume_asked.CostumeLookUnlockRequest(
      CostumeLookUnlockRequest(place: ItemPlace(location: 1, bag_index: 0)),
    )
  let forget =
    costume_asked.CostumeLookForgetRequest(CostumeLookForgetRequest(
      item2_id: legs,
    ))
  let wear = costume_asked.CostumeWearRequest(CostumeWearRequest(index: 0))
  let save_unsaved =
    message_support.encoded_frame(
      costume_save_result.message_id,
      costume_save_result.encode(CostumeSaveResult(
        index: 1,
        kind: 0,
        result: save_result.UnknownError,
      )),
    )
  let refused = store.CostumeRefused(constraint: "any")
  list.each(
    [
      #("an unlock not saved", unlock, store.CostumeNotSaved, [
        look_frame(chest, look_result.UnknownFailure),
      ]),
      #(
        "an unlock of a look stored already",
        unlock,
        store.CostumeRefused(constraint: "account_costume_item_pkey"),
        [look_frame(chest, look_result.AlreadyKnown)],
      ),
      #("an unlock refused by another constraint", unlock, refused, [
        look_frame(chest, look_result.UnknownFailure),
      ]),
      #("a forget not saved", forget, store.CostumeNotSaved, [
        look_frame(legs, look_result.ForgetItemFailed),
      ]),
      #("a forget refused", forget, refused, [
        look_frame(legs, look_result.ForgetItemFailed),
      ]),
      #("a save not saved", save_of_the_legs(), store.CostumeNotSaved, [
        save_unsaved,
      ]),
      #("a save refused", save_of_the_legs(), refused, [save_unsaved]),
      #("a wear not saved", wear, store.CostumeNotSaved, []),
      #("a wear refused", wear, refused, []),
    ],
    fn(row) {
      let #(name, asked, answer, frames) = row
      let #(before, rules) = holding_a_chest()
      let #(asking, _) =
        driver.steps(state: before, rules:, messages: [asks(asked)])
      let assert Some(character_ask.Costuming(..)) = asking.asking
        as { name <> ": the store is asked" }
      let #(after, outs) =
        driver.answered(
          state: asking,
          rules:,
          outcome: character_ask.Answered(answer: store.ForCostumes(answer:)),
        )
      assert driver.all_frames(outs:) == frames
        as { name <> ": the client's own failure, or nothing for a wear" }
      assert after.asking == None as { name <> ": the ask is over" }
      assert costume.Wardrobe(..after.wardrobe, changed_at_ms: None)
        == before.wardrobe
        as { name <> ": the looks, the costumes and the worn index stay" }
      assert after.items == before.items
        && after.currencies == before.currencies
        && after.gear == before.gear
        as { name <> ": nothing is bound, paid or drawn" }
      let assert [#(level, _)] = driver.logs(outs:)
        as { name <> ": one line is logged" }
      assert level
        == case answer {
          store.CostumeNotSaved -> LogWarning
          store.CostumeRefused(..) | store.CostumeSaved -> LogError
        }
        as { name <> ": a constraint is an error, a later login a warning" }
    },
  )
}

/// The answer that keeps the change `asked`, and what the character does with it.
fn stored(
  state state: State,
  rules rules: Rules,
  asked asked: CostumeAsked,
) -> #(State, List(Out)) {
  let #(asking, _) = driver.steps(state:, rules:, messages: [asks(asked)])
  let assert Some(character_ask.Costuming(..)) = asking.asking
    as "the store is asked"
  driver.answered(
    state: asking,
    rules:,
    outcome: character_ask.Answered(answer: store.ForCostumes(
      answer: store.CostumeSaved,
    )),
  )
}

fn displays(gear: Gear) -> List(Int) {
  list.map(gear.visuals, fn(visual) { visual.display_id })
}

pub fn the_worn_costume_is_redrawn_when_it_changes_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(entered, rules) = holding_a_chest()
  // The costume at index 1 is worn, and holds nothing: the worn items show.
  let bare =
    costume_support.chest_only(index: 1, shown_slots: 0x7F, item2_id: 0)
  let before =
    State(
      ..entered,
      wardrobe: costume.Wardrobe(
        ..entered.wardrobe,
        costumes: dict.from_list([#(1, bare)]),
        worn: Some(1),
      ),
    )
  assert !list.contains(displays(before.gear), legs_display)
    as "the legs' display is not drawn yet"
  // A save of the costume worn draws it at once: the answer goes before the unit's 0x933.
  let #(saved, outs) = stored(state: before, rules:, asked: save_of_the_legs())
  assert list.contains(displays(saved.gear), legs_display)
    as "a save of the worn costume draws its legs"
  let assert [#(copied, frames)] = gear_copies(outs:)
    as "the unit is given the gear once"
  assert copied == saved.gear as "and it is the gear the character holds"
  assert list.map(frames, fn(frame) { frame.message_id })
    == [costume_changed.message_id, costume_save_result.message_id]
    as "0xD8 and 0x257 go before the unit's own frames"
  assert driver.all_frames(outs:) == [] as "and are not written twice"
  // A rise in level keeps the costume on.
  let level = saved.loaded.level + 1
  let #(risen, outs) =
    driver.steps(state: saved, rules:, messages: [
      character_message.Credited(
        credited: Credited(
          progress: Progress(experience: 5000, level:, rest_experience: 0),
          effects: [
            GainSent(gain: 5, rest: 0, kind: 2, unit_id: 7),
            LevelRose(level:),
          ],
        ),
      ),
    ])
  assert list.contains(displays(risen.gear), legs_display)
    as "the character's gear at the new level is drawn under the costume"
  assert list.any(outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(change: copy.LevelChanged(gear:, ..), ..)) ->
        gear == risen.gear
      _ -> False
    }
  })
    as "and so is the unit's"
  // Index -1 takes it off: the worn items show again.
  let #(off, outs) =
    stored(
      state: saved,
      rules:,
      asked: costume_asked.CostumeWearRequest(CostumeWearRequest(
        index: 0xFFFFFFFF,
      )),
    )
  assert off.wardrobe.worn == None as "no costume is worn"
  assert off.gear == before.gear as "the gear is the worn items' again"
  let assert [#(copied, [])] = gear_copies(outs:)
    as "the unit is given it, with no frame of the character's"
  assert copied == before.gear
}

/// The gear each copy gives the unit, with the frames that go before it.
fn gear_copies(outs outs: List(Out)) -> List(#(Gear, List(Frame))) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(change: copy.GearChanged(gear:), before:, ..)) ->
        Ok(#(gear, before))
      _ -> Error(Nil)
    }
  })
}

/// The looks each items copy gives the unit, with the ids of the frames
/// that go before it.
fn looks_copied(outs outs: List(Out)) -> List(#(Set(Int), List(Int))) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(
        change: copy.ItemsChanged(looks:, ..),
        before:,
        ..,
      )) -> Ok(#(looks, list.map(before, fn(frame) { frame.message_id })))
      _ -> Error(Nil)
    }
  })
}

/// Type 275 reads the looks on the unit too, so the unit is given them, and the client's ask
/// settles once the unit holds them: its next message is judged on the new looks.
pub fn a_changed_look_reaches_the_unit_before_the_ask_settles_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(entered, rules) = holding_a_chest()
  // An item bound and past its refund already: the unlock changes no flag of it.
  let bound =
    State(
      ..entered,
      items: list.map(entered.items, fn(item) {
        let item_flags =
          int.bitwise_or(item_property.soulbound_bit, item_refund.no_refund_bit)
        store.HeldItem(
          ..item,
          words: store.ItemWords(..item.words, item_flags:),
        )
      }),
    )
  let unlock =
    costume_asked.CostumeLookUnlockRequest(
      CostumeLookUnlockRequest(place: ItemPlace(location: 1, bag_index: 0)),
    )
  let forget =
    costume_asked.CostumeLookForgetRequest(CostumeLookForgetRequest(
      item2_id: legs,
    ))
  let paid = currency.changed_frame(currency_type_id: 1, total: 850).message_id
  let told = costume_look_result.message_id
  list.each(
    [
      #("an unlock", entered, unlock, [legs, chest], [
        item_flags_changed.message_id,
        paid,
        told,
      ]),
      #("an unlock of a bound item", bound, unlock, [legs, chest], [paid, told]),
      #("a forget", entered, forget, [], [told]),
    ],
    fn(row) {
      let #(name, before, asked, looks, frames) = row
      let #(after, outs) = stored(state: before, rules:, asked:)
      assert looks_copied(outs:) == [#(set.from_list(looks), frames)]
        as { name <> ": one copy with the looks, after the client's frames" }
      assert settles(outs:) == 0 && driver.all_frames(outs:) == []
        as { name <> ": the ask waits for the unit, and no frame goes twice" }
      let #(_, then) = driver.applied_each(state: after, rules:, outs:)
      assert settles(outs: then) == 1
        as { name <> ": the ask settles once the unit applied the copy" }
    },
  )
}

fn settles(outs outs: List(Out)) -> Int {
  list.count(outs, fn(out) {
    case out {
      ToLink(link_message.Settled(..)) -> True
      _ -> False
    }
  })
}

/// GameFormula 1176: a dyed save costs 10 service tokens (account currency 9).
pub fn a_save_paid_in_tokens_lowers_the_tokens_the_character_holds_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(entered, rules) = holding_a_chest()
  let holding =
    State(
      ..entered,
      wardrobe: costume.Wardrobe(
        ..entered.wardrobe,
        looks: set.from_list([chest]),
      ),
      // GenericUnlockEntry 101 unlocks DyeColorRamp 2.
      generic_unlocks: set.from_list([101]),
      account_currencies: account_currency.from_held(held: [
        store.HeldAccountCurrency(account_currency_type_id: 9, amount: 12),
      ]),
    )
  let assert costume_asked.CostumeSaveRequest(message:) = save_of_the_legs()
  let #(after, outs) =
    stored(
      state: holding,
      rules:,
      asked: costume_asked.CostumeSaveRequest(
        CostumeSaveRequest(
          ..message,
          chest: CostumePiece(item2_id: chest, dye_1: 2, dye_2: 0, dye_3: 0),
          legs: message.head,
          service_token: 1,
        ),
      ),
    )
  assert path_window.tokens_held(account_currencies: after.account_currencies)
    == 2
    as "the character holds what the store holds"
  assert list.first(driver.all_frames(outs:))
    == Ok(account_currency.total_frame(account_currency_type_id: 9, total: 2))
    as "the client is told the total before the save's answer"
  assert after.currencies == holding.currencies as "no credits are taken"
}
