//// The rule of a look bought at a stylist (`stylist.judged`). Expected values come from these
//// places.
//// - The price (0x1404fd530): each new choice that differs from the opening look costs its
////   CharacterCustomizationSelection row, nothing with no row. Bones add GameFormula 1175's
////   150,000 once when one moved more than 84 steps of its float and none of labels 1, 21 and 22
////   (0x1404ff150) changed; where the signs differ the new value is counted from 0x80000000.
////   Paid in tokens it is GameFormula 1176's 10, when the price in credits is not 0.
//// - What the window can send (0x14008b9d0, opcode.0x144): the player's race and sex, every
////   label of the client's index in increasing order with one value each, and the bone count of
////   the race and sex.
//// - The prices of the rows: label 1 is 250,000, label 7 100,000, labels 21 and 22 250,000.

import character/world_entry_support
import genesis_prime/character/account_currency
import genesis_prime/character/item/currency
import genesis_prime/character/path_window
import genesis_prime/character/stylist/stylist
import genesis_prime/data/message/new_look_request.{
  type NewLookRequest, NewLookRequest,
}
import genesis_prime/data/table/id.{CharacterCustomizationLabelId, RaceId}
import genesis_prime/platform/store/store.{
  type Character, Character, CurrencyChange, HeldAccountCurrency, HeldCurrency,
  LookEntry, PaidInCredits, PaidInTokens,
}
import genesis_prime/shared/item/appearance
import gleam/list
import gleam/option.{type Option, None, Some}
import support/character_tables
import tools/owned_test

/// The bone values the character is saved with: 46 of them, each 0.5.
fn saved_bones() -> List(Int) {
  list.repeat(0x3F000000, 46)
}

/// The bone values with the first replaced.
fn first_bone(bones: List(Int), bits: Int) -> List(Int) {
  [bits, ..list.drop(bones, 1)]
}

/// The lowest value of every label of an Aurin man (race 4, sex 0, Exile).
const aurin = [
  #(1, 1),
  #(2, 1),
  #(3, 1),
  #(4, 1),
  #(7, 1),
  #(10, 1),
  #(25, 1),
]

/// The lowest value of every label of a Chua (race 13, sex 0, Dominion).
const chua = [
  #(1, 1),
  #(3, 1),
  #(5, 1),
  #(7, 1),
  #(10, 1),
  #(18, 1),
  #(25, 1),
]

/// The pairs with the label at another value.
fn with(pairs: List(#(Int, Int)), label: Int, value: Int) -> List(#(Int, Int)) {
  list.key_set(pairs, label, value)
}

/// A character of a race, sex and faction who wears these pairs and bones.
fn player(
  race race: Int,
  sex sex: Int,
  faction faction: Int,
  pairs pairs: List(#(Int, Int)),
  bones bones: List(Int),
) -> Character {
  Character(
    ..world_entry_support.character(class: 1, faction:, level: 10),
    race_id: RaceId(race),
    gender: sex,
    look: look(pairs),
    bones:,
  )
}

fn aurin_man(pairs: List(#(Int, Int))) -> Character {
  player(race: 4, sex: 0, faction: 167, pairs:, bones: saved_bones())
}

fn look(pairs: List(#(Int, Int))) -> List(store.LookEntry) {
  list.map(pairs, fn(pair) {
    LookEntry(label: CharacterCustomizationLabelId(pair.0), value: pair.1)
  })
}

/// The request the window sends for the character's race and sex.
fn request(
  character: Character,
  pairs: List(#(Int, Int)),
  bones: List(Int),
  token token: Int,
) -> NewLookRequest {
  NewLookRequest(
    race_id: character.race_id.value,
    sex: character.gender,
    customisation_labels: list.map(pairs, fn(pair) { pair.0 }),
    customisation_values: list.map(pairs, fn(pair) { pair.1 }),
    bone_values: bones,
    service_token: token,
  )
}

/// What the rule says with `credits` credits and `tokens` service tokens held.
fn judged(
  character: Character,
  request: NewLookRequest,
  held window_held: Bool,
  credits credits: Int,
  tokens tokens: Int,
) -> Result(stylist.Change, stylist.Refusal) {
  stylist.judged(
    tables: character_tables.shared(),
    window_held:,
    character:,
    currencies: currency.from_held(held: [
      HeldCurrency(currency_type_id: currency.credits_type, amount: credits),
    ]),
    account_currencies: account_currency.from_held(held: [
      HeldAccountCurrency(
        account_currency_type_id: path_window.service_token_type,
        amount: tokens,
      ),
    ]),
    request:,
  )
}

/// What the rule says at an open window with 1,000,000 credits and 100 tokens.
fn bought(
  character: Character,
  pairs: List(#(Int, Int)),
  bones: List(Int),
  token token: Int,
) -> Result(stylist.Change, stylist.Refusal) {
  judged(
    character,
    request(character, pairs, bones, token:),
    held: True,
    credits: 1_000_000,
    tokens: 100,
  )
}

/// The change that stores these pairs and bones and takes `price` credits, 0 for none.
fn costing(
  price: Int,
  pairs: List(#(Int, Int)),
  bones: List(Int),
) -> Result(stylist.Change, stylist.Refusal) {
  Ok(stylist.Change(look: look(pairs), bones:, paid: credits_paid(price)))
}

fn credits_paid(price: Int) -> Option(store.Payment) {
  case price {
    0 -> None
    _ ->
      Some(
        PaidInCredits(CurrencyChange(
          currency_type_id: currency.credits_type,
          held: 1_000_000,
          after: 1_000_000 - price,
        )),
      )
  }
}

pub fn a_new_look_has_the_clients_price_test() -> Nil {
  use <- owned_test.run(60_000)
  let man = aurin_man(aurin)
  let bones = saved_bones()

  let one = with(aurin, 1, 2)
  assert bought(man, one, bones, token: 0) == costing(250_000, one, bones)
  let two = with(one, 7, 2)
  assert bought(man, two, bones, token: 0) == costing(350_000, two, bones)

  // Chua label 25 value 100 has no price row.
  let chua_player = player(race: 13, sex: 0, faction: 166, pairs: chua, bones:)
  let free = with(chua, 25, 100)
  assert bought(chua_player, free, bones, token: 0) == costing(0, free, bones)

  // Face 9 draws no eye colour, so the window opens at eye colour 1 and the saved 5 is paid for.
  let face_nine = aurin |> with(1, 9) |> with(7, 5)
  assert bought(aurin_man(face_nine), face_nine, bones, token: 0)
    == costing(100_000, face_nine, bones)

  let moved = first_bone(bones, 0x3F400000)
  assert bought(man, aurin, moved, token: 0) == costing(150_000, aurin, moved)

  // A changed face (labels 1, 21 and 22) takes the bones with it.
  assert bought(man, one, moved, token: 0) == costing(250_000, one, moved)
  list.each([#(167, 22), #(166, 21)], fn(face) {
    let #(faction, label) = face
    let saved = [#(2, 1), #(label, 1)]
    let woman = player(race: 1, sex: 1, faction:, pairs: saved, bones:)
    let changed = with(saved, label, 2)
    assert bought(woman, changed, moved, token: 0)
      == costing(250_000, changed, moved)
  })

  let eyes = with(aurin, 7, 2)
  assert bought(man, eyes, first_bone(bones, 0x3F000000 + 84), token: 0)
    == costing(100_000, eyes, bones)
    as "84 steps is not a move: the saved bones stay"
  let by_85 = first_bone(bones, 0x3F000000 + 85)
  assert bought(man, eyes, by_85, token: 0) == costing(250_000, eyes, by_85)

  // Across zero: 0x2A to -0x2A is 84 steps, 0x30 to -0x30 is 96.
  let near = first_bone(bones, 0x2A)
  let near_man =
    player(race: 4, sex: 0, faction: 167, pairs: aurin, bones: near)
  assert bought(near_man, eyes, first_bone(bones, 0x8000002A), token: 0)
    == costing(100_000, eyes, near)
  let far = first_bone(bones, 0x30)
  let far_man = player(race: 4, sex: 0, faction: 167, pairs: aurin, bones: far)
  let over = first_bone(bones, 0x80000030)
  assert bought(far_man, eyes, over, token: 0) == costing(250_000, eyes, over)

  assert bought(man, one, bones, token: 1)
    == Ok(stylist.Change(
      look: look(one),
      bones:,
      paid: Some(
        PaidInTokens(CurrencyChange(
          currency_type_id: path_window.service_token_type,
          held: 100,
          after: 90,
        )),
      ),
    ))
  assert bought(chua_player, free, bones, token: 1) == costing(0, free, bones)
    as "a free choice costs no token"
}

pub fn a_look_is_refused_unless_the_window_could_send_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let man = aurin_man(aurin)
  let bones = saved_bones()
  let new = with(aurin, 1, 2)
  let good = request(man, new, bones, token: 0)
  let answer = fn(sent) {
    judged(man, sent, held: True, credits: 1_000_000, tokens: 100)
  }
  let pairs = fn(sent) { answer(request(man, sent, bones, token: 0)) }

  assert judged(man, good, held: False, credits: 1_000_000, tokens: 100)
    == Error(stylist.NoWindow)
  assert answer(NewLookRequest(..good, race_id: 13))
    == Error(stylist.AnotherRaceOrSex)
  assert answer(NewLookRequest(..good, sex: 1))
    == Error(stylist.AnotherRaceOrSex)
  assert pairs(with(new, 7, 13))
    == Error(
      stylist.NotPickable(appearance.ValueNotHeld(
        label: CharacterCustomizationLabelId(7),
        value: 13,
      )),
    )
  assert pairs(list.drop(new, 1)) == Error(stylist.WrongLabels)
  assert pairs(list.append(new, [#(30, 1)])) == Error(stylist.WrongLabels)
  let assert [first, second, ..rest] = new
  assert pairs([second, first, ..rest]) == Error(stylist.WrongLabels)
  assert answer(request(man, new, list.drop(bones, 1), token: 0))
    == Error(stylist.WrongBones(appearance.WrongBoneCount(46, 45)))
  assert answer(request(man, new, [0, ..bones], token: 0))
    == Error(stylist.WrongBones(appearance.WrongBoneCount(46, 47)))
  assert answer(request(man, new, first_bone(bones, 0x7FC00000), token: 0))
    == Error(stylist.WrongBones(appearance.BoneNotFinite))
  assert pairs(aurin) == Error(stylist.NothingChanged)
  assert judged(man, good, held: True, credits: 249_999, tokens: 100)
    == Error(stylist.ShortOfCredits)
  assert judged(
      man,
      NewLookRequest(..good, service_token: 1),
      held: True,
      credits: 1_000_000,
      tokens: 9,
    )
    == Error(stylist.ShortOfTokens)

  // Two faults: the earlier check answers.
  assert answer(request(man, list.drop(new, 1), [], token: 0))
    == Error(stylist.WrongLabels)
  assert judged(
      man,
      NewLookRequest(..good, race_id: 13),
      held: False,
      credits: 0,
      tokens: 0,
    )
    == Error(stylist.NoWindow)
}
