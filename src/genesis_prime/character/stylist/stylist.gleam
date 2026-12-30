//// The rule of a look bought at a stylist (0x144, `opcode.0x144`).
////
//// ```
//// 0x144 ─▶ the window held, its unit still passing the click's check
////      ─▶ the character's own race and sex
////      ─▶ the labels of the client's index for them, in increasing order, one value each
////      ─▶ each value one the create screen could pick (`appearance.check_look`)
////      ─▶ the race and sex's bone values, each finite (`appearance.check_bones`)
////      ─▶ something differs from the look the window opened with (`appearance.opening_look`)
////      ─▶ the price is held ─▶ Change
//// ```
////
//// - **The price** (`0x1404fd530`) is the CharacterCustomizationSelection cost of each value
////   that differs from the opening look, nothing with no row. Bones add GameFormula 1175's
////   dataint0 once when one moved and no face label (1, 21 or 22, `0x1404ff150`) changed. Paid
////   in Service Tokens it is GameFormula 1176's dataint0, when the price in credits is not 0.
//// - **A bone moved** when its float lies more than 84 floats from the one the window opened
////   with (`appearance.opening_bones`). Only the bone each slider is read from is compared: the
////   window makes a slider's other bones from that one, by limits in the client's model files,
////   so they come back a little off with no slider moved (`stylist.unmoved_bones`). Bones that
////   did not move are not a change: the ones the window opened with stay.

import genesis_prime/character/account_currency
import genesis_prime/character/item/currency
import genesis_prime/character/payment
import genesis_prime/data/gap
import genesis_prime/data/message/new_look_request.{type NewLookRequest}
import genesis_prime/data/table/character_customization_selection
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{
  type Character, type LookEntry, type Payment,
}
import genesis_prime/shared/item/appearance
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None}
import gleam/result

/// The GameFormula row of the price of moved bones (dataint0).
const bones_formula = 1175

/// The GameFormula row of the service tokens a change costs (dataint0).
const tokens_formula = 1176

/// The labels of the face (`0x1404ff150`): a change of one takes the bones with it.
const face_labels = [1, 21, 22]

/// The most floats a bone may lie from the opening one and still count as where it was (`0x1404fd530`).
const unmoved_floats = 84

/// The new look the store is asked to keep: the other race or sex, if one is taken, the labels
/// and values, the bone values and what pays.
pub type Change {
  Change(
    new_body: Option(store.NewBody),
    look: List(LookEntry),
    bones: List(Int),
    paid: Option(Payment),
  )
}

/// Why a request changes nothing.
pub type Refusal {
  NoWindow
  AnotherRaceOrSex
  NotCreatable
  NewBodyNeedsTokens
  WrongLabels
  NotPickable(fault: appearance.LookFault)
  WrongBones(fault: appearance.BoneFault)
  NothingChanged
  Unpaid(short: payment.Short)
}

/// The cost of each label's value that has a price row.
type Prices =
  Dict(#(Int, Int), Int)

/// What the server does not do that the client does, or does not show.
pub fn gaps() -> List(gap.Entry) {
  list.map(
    [
      "0x145, the answer to a new look, is never sent: the client names its results, their numbers were not read and no stock window shows one",
      "with a disguise over a body slot the client's stylist window opens from the disguise's display; the server prices against the player's own body",
      "whether the player's own portrait takes a new face before the next entry was not read",
      "a slider moved and put back on its saved value may cost the bones' price in the client's window, when the slider's bones have different limits in the model; the server takes no price for it",
      "a bone value beyond what a slider can give is taken, at a stylist and at creation: the limits are in the client's model files, which the server does not load",
      "a bone the client always sends as 0 (CustomizationParameterMap flags 1) is taken at any value, at a stylist and at creation",
    ],
    fn(missing) { gap.Entry(area: "Stylist", missing:) },
  )
}

/// The key of the prices in the tables' store.
const prices_key: table_store.DerivedKey(Prices) =
  table_store.DerivedKey("StylistPrices")

/// The prices of CharacterCustomizationSelection, built once when the tables load. A label's
/// value with two rows costs what the later one says, which the client's search finds
/// (`0x140500700`).
pub fn price_derivation() -> table_store.Derivation {
  table_store.derivation(key: prices_key, build: fn(tables) {
    character_customization_selection.all(tables)
    |> list.map(fn(row) {
      #(#(row.character_customization_label_id, row.value), row.cost)
    })
    |> dict.from_list
    |> Ok
  })
}

/// The load's requirement of the GameFormula rows the rule reads.
pub fn requirements() -> List(table_store.Requirement) {
  list.map([bones_formula, tokens_formula], fn(id) {
    formula_requirement.row_present(from_table: "the stylist", id:)
  })
}

/// What the request changes for the character, or why nothing.
pub fn judged(
  tables tables: table_store.Tables,
  window_held window_held: Bool,
  character character: Character,
  currencies currencies: currency.Currencies,
  account_currencies account_currencies: account_currency.AccountCurrencies,
  request request: NewLookRequest,
) -> Result(Change, Refusal) {
  use <- bool.guard(!window_held, Error(NoWindow))
  use <- bool.guard(
    request.race_id != character.race_id.value
      || request.sex != character.gender,
    Error(AnotherRaceOrSex),
  )
  let index = appearance.index(tables:)
  let opening =
    appearance.opening_look(
      index:,
      race_id: character.race_id,
      sex: character.gender,
      faction_id: character.faction_id,
      look: character.look,
    )
  use <- bool.guard(
    request.customisation_labels
      != list.map(opening, fn(entry) { entry.label.value }),
    Error(WrongLabels),
  )
  let look =
    store.look(
      labels: request.customisation_labels,
      values: request.customisation_values,
    )
  use Nil <- result.try(
    appearance.check_look(
      index:,
      race_id: character.race_id,
      sex: character.gender,
      faction_id: character.faction_id,
      look:,
    )
    |> result.map_error(NotPickable),
  )
  use Nil <- result.try(
    appearance.check_bones(
      tables:,
      race_id: character.race_id,
      sex: character.gender,
      bones: request.bone_values,
    )
    |> result.map_error(WrongBones),
  )
  let bought = list.filter(look, fn(entry) { !list.contains(opening, entry) })
  let bone_list =
    appearance.bone_list(
      tables:,
      race_id: character.race_id,
      sex: character.gender,
    )
  let opening_bones =
    appearance.opening_bones(
      list: bone_list,
      race_id: character.race_id,
      sex: character.gender,
      opening:,
      saved: character.bones,
    )
  let bones_moved =
    moved(list: bone_list, opening: opening_bones, sent: request.bone_values)
  use <- bool.guard(
    list.is_empty(bought) && !bones_moved,
    Error(NothingChanged),
  )
  let price =
    price(tables:, bought:, bones_moved:, in_tokens: request.service_token != 0)
  use paid <- result.map(
    payment.payment(price:, currencies:, account_currencies:)
    |> result.map_error(Unpaid),
  )
  let bones = case bones_moved {
    True -> request.bone_values
    False -> opening_bones
  }
  Change(new_body: None, look:, bones:, paid:)
}

/// The price of the values bought and of moved bones.
fn price(
  tables tables: table_store.Tables,
  bought bought: List(LookEntry),
  bones_moved bones_moved: Bool,
  in_tokens in_tokens: Bool,
) -> payment.Price {
  let prices = table_store.derived(tables:, key: prices_key)
  let values =
    list.map(bought, fn(entry) {
      dict.get(prices, #(entry.label.value, entry.value)) |> result.unwrap(0)
    })
    |> int.sum
  let new_face =
    list.any(bought, fn(entry) { list.contains(face_labels, entry.label.value) })
  let bones = case bones_moved && !new_face {
    True ->
      formula_requirement.required_row(tables:, id: bones_formula).dataint0
    False -> 0
  }
  payment.price(credits: values + bones, in_tokens:, tokens: fn() {
    formula_requirement.required_row(tables:, id: tokens_formula).dataint0
  })
}

/// Whether a bone a slider is read from was sent more than `unmoved_floats` from where the
/// window opened.
fn moved(
  list bone_list: List(appearance.Bone),
  opening opening: List(Int),
  sent sent: List(Int),
) -> Bool {
  list.zip(bone_list, list.zip(opening, sent))
  |> list.any(fn(bone) {
    let #(bone, #(old, new)) = bone
    bone.read
    && int.absolute_value(float_place(new) - float_place(old)) > unmoved_floats
  })
}

/// Where a float's 32 bits stand among the floats in order: the bits of a positive one, and
/// the same count below 0 for a negative one.
fn float_place(bits: Int) -> Int {
  use <- bool.guard(bits < 0x80000000, bits)
  0x80000000 - bits
}
