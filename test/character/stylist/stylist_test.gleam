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
//// - The bones the window opens with (0x1404f69b0, 0x1401e3710): it reads each slider from one
////   bone alone, the first of CustomizationParameterMap's rows for it, and makes the others from
////   it. The saved and the sent bits are the client's own functions run on its head models
////   (stylist.unmoved_bones).
//// - The prices of the rows: label 1 is 250,000, label 7 100,000, label 14 150,000, labels 21
////   and 22 250,000.
//// - Another race or sex (0x1404fd530): no credit price, and in tokens the
////   CharacterCustomizationSelection cost of the race label at the new race, 300 (label 27,
////   the Exiles', lists races 1, 3, 4 and 16; label 26, the Dominion's, 1, 5, 12 and 13).
//// - The pairs creation offers (CharacterCreation, faction 167): an Aurin takes classes 3, 5
////   and 7, and class 2 with entitlement 62; a Mordesh classes 1, 2, 4, 5 and 7; Draken (race 5)
////   is the Dominion's.

import genesis_prime/character/account_currency
import genesis_prime/character/item/currency
import genesis_prime/character/path_window
import genesis_prime/character/payment
import genesis_prime/character/stylist/stylist
import genesis_prime/data/message/new_look_request.{
  type NewLookRequest, NewLookRequest,
}
import genesis_prime/data/table/character_creation
import genesis_prime/data/table/character_customization_label
import genesis_prime/data/table/character_customization_selection
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{
  CharacterCustomizationLabelId, ClassId, RaceId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{
  type Character, Character, CurrencyChange, HeldAccountCurrency, HeldCurrency,
  PaidInCredits, PaidInTokens,
}
import genesis_prime/shared/item/appearance
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import support/character_tables
import support/fixture_tables
import support/planted_table.{Integer}
import support/stylist_support
import tools/owned_test

/// The bone values with the first replaced.
fn first_bone(bones: List(Int), bits: Int) -> List(Int) {
  [bits, ..list.drop(bones, 1)]
}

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
  judged_over(
    character_tables.shared(),
    character,
    request,
    held: window_held,
    credits:,
    tokens:,
  )
}

fn judged_over(
  tables: table_store.Tables,
  character: Character,
  request: NewLookRequest,
  held window_held: Bool,
  credits credits: Int,
  tokens tokens: Int,
) -> Result(stylist.Change, stylist.Refusal) {
  stylist.judged(
    tables:,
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
  Ok(stylist.Change(
    new_body: None,
    look: character_tables.look(pairs),
    bones:,
    paid: credits_paid(price),
  ))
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
  let man = stylist_support.aurin_man(stylist_support.aurin)
  let bones = stylist_support.saved_bones()

  let one = with(stylist_support.aurin, 1, 2)
  assert bought(man, one, bones, token: 0) == costing(250_000, one, bones)
  let two = with(one, 7, 2)
  assert bought(man, two, bones, token: 0) == costing(350_000, two, bones)

  // Chua label 25 value 100 has no price row.
  let chua_player =
    stylist_support.player(race: 13, sex: 0, faction: 166, pairs: chua, bones:)
  let free = with(chua, 25, 100)
  assert bought(chua_player, free, bones, token: 0) == costing(0, free, bones)

  // Face 9 draws no eye colour, so the window opens at eye colour 1 and the saved 5 is paid for.
  let face_nine = stylist_support.aurin |> with(1, 9) |> with(7, 5)
  assert bought(
      stylist_support.aurin_man(face_nine),
      face_nine,
      bones,
      token: 0,
    )
    == costing(100_000, face_nine, bones)

  let moved = first_bone(bones, 0x3F400000)
  assert bought(man, stylist_support.aurin, moved, token: 0)
    == costing(150_000, stylist_support.aurin, moved)

  // A changed face (labels 1, 21 and 22) takes the bones with it.
  assert bought(man, one, moved, token: 0) == costing(250_000, one, moved)
  list.each([#(167, 22), #(166, 21)], fn(face) {
    let #(faction, label) = face
    let saved = [#(2, 1), #(label, 1)]
    let woman =
      stylist_support.player(race: 1, sex: 1, faction:, pairs: saved, bones:)
    let changed = with(saved, label, 2)
    assert bought(woman, changed, moved, token: 0)
      == costing(250_000, changed, moved)
  })

  let eyes = with(stylist_support.aurin, 7, 2)
  assert bought(man, eyes, first_bone(bones, 0x3F000000 + 84), token: 0)
    == costing(100_000, eyes, bones)
    as "84 steps is not a move: the saved bones stay"
  let by_85 = first_bone(bones, 0x3F000000 + 85)
  assert bought(man, eyes, by_85, token: 0) == costing(250_000, eyes, by_85)

  // Across zero: 0x2A to -0x2A is 84 steps, 0x30 to -0x30 is 96.
  let near = first_bone(bones, 0x2A)
  let near_man =
    stylist_support.player(
      race: 4,
      sex: 0,
      faction: 167,
      pairs: stylist_support.aurin,
      bones: near,
    )
  assert bought(near_man, eyes, first_bone(bones, 0x8000002A), token: 0)
    == costing(100_000, eyes, near)
  let far = first_bone(bones, 0x30)
  let far_man =
    stylist_support.player(
      race: 4,
      sex: 0,
      faction: 167,
      pairs: stylist_support.aurin,
      bones: far,
    )
  let over = first_bone(bones, 0x80000030)
  assert bought(far_man, eyes, over, token: 0) == costing(250_000, eyes, over)

  assert bought(man, one, bones, token: 1)
    == Ok(stylist.Change(
      new_body: None,
      look: character_tables.look(one),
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

/// A value with two price rows costs what the later one says, as the client's search finds
/// (0x140500700): label 23 at 2 has row 1 (1,000) and row 195 (250,000). Row 1 here is moved to a
/// label of the fixture's Dominion woman, whose own row says 250,000.
pub fn the_later_of_two_price_rows_is_the_price_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changed(
    table: "CharacterCustomizationSelection",
    id: 1,
    with: [
      #("characterCustomizationLabelId", Integer(21)),
      #("value", Integer(2)),
    ],
  )
  let bones = stylist_support.saved_bones()
  let woman =
    stylist_support.player(
      race: 1,
      sex: 1,
      faction: 166,
      pairs: [#(2, 1), #(21, 1)],
      bones:,
    )
  let changed = [#(2, 1), #(21, 2)]
  assert judged_over(
      tables,
      woman,
      request(woman, changed, bones, token: 0),
      held: True,
      credits: 1_000_000,
      tokens: 100,
    )
    == costing(250_000, changed, bones)
}

/// `count` bone values, 0.0 but for the bits at these places.
fn bones_with(count: Int, bits: List(#(Int, Int))) -> List(Int) {
  list.repeat(0, count)
  |> list.index_map(fn(zero, place) {
    list.key_find(bits, place) |> result.unwrap(zero)
  })
}

pub fn an_unmoved_slider_costs_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // Slider 15 (Eyebrow Thickness) of an Aurin man sets bones 20, 21, 31 and 32 of the list, and
  // the window reads bone 31. Face 3 at slider value 0.01: bones 21 and 32 come back 1,024 floats
  // off.
  let saved_eyebrow = [
    #(20, 0x3B031200),
    #(21, 0x3A831400),
    #(31, 0x3B031200),
    #(32, 0x3A831400),
  ]
  let sent_eyebrow =
    saved_eyebrow
    |> list.key_set(21, 0x3A831000)
    |> list.key_set(32, 0x3A831000)
  let aurin_face = with(stylist_support.aurin, 1, 3)
  let man = fn(bones) {
    stylist_support.player(
      race: 4,
      sex: 0,
      faction: 167,
      pairs: aurin_face,
      bones:,
    )
  }
  let eyes = with(aurin_face, 7, 2)
  let saved = bones_with(46, saved_eyebrow)
  assert bought(man(saved), eyes, bones_with(46, sent_eyebrow), token: 0)
    == costing(100_000, eyes, saved)
    as "the window shows the price of the eyes alone, and the saved bones stay"
  let moved = bones_with(46, list.key_set(saved_eyebrow, 31, 0x3B031200 + 85))
  assert bought(man(saved), eyes, moved, token: 0)
    == costing(250_000, eyes, moved)
    as "the bone the window reads moved"

  // Two faces read one slider back as 0 whenever it is above 0, and the client sends -0.0.
  let woman_face = [#(1, 3), #(2, 1), #(7, 1)]
  let woman = fn(bones) {
    stylist_support.player(
      race: 4,
      sex: 1,
      faction: 167,
      pairs: woman_face,
      bones:,
    )
  }
  let woman_eyes = with(woman_face, 7, 2)
  let none = bones_with(46, [])
  assert bought(
      woman(bones_with(46, [#(0, 0x3E060A93)])),
      woman_eyes,
      bones_with(46, [#(0, 0x80000000)]),
      token: 0,
    )
    == costing(100_000, woman_eyes, none)
    as "face 3's chin angle opens at 0 for nothing, as the window's model shows it"
  let below = bones_with(46, [#(0, 0xBE060A93)])
  assert bought(woman(below), woman_eyes, below, token: 0)
    == costing(100_000, woman_eyes, below)
    as "a chin angle below 0 is read back"

  let mechari_face = [#(1, 9), #(2, 1), #(14, 1)]
  let mechari =
    stylist_support.player(
      race: 12,
      sex: 0,
      faction: 166,
      pairs: mechari_face,
      bones: bones_with(48, [#(12, 0x3AF5C290), #(13, 0x3AF5C290)]),
    )
  let mechari_new = with(mechari_face, 14, 2)
  assert bought(
      mechari,
      mechari_new,
      bones_with(48, [#(12, 0x80000000), #(13, 0x80000000)]),
      token: 0,
    )
    == costing(150_000, mechari_new, bones_with(48, []))
    as "face 9's eye height opens at 0, both eyes"
}

pub fn a_look_is_refused_unless_the_window_could_send_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let man = stylist_support.aurin_man(stylist_support.aurin)
  let bones = stylist_support.saved_bones()
  let new = with(stylist_support.aurin, 1, 2)
  let good = request(man, new, bones, token: 0)
  let answer = fn(sent) {
    judged(man, sent, held: True, credits: 1_000_000, tokens: 100)
  }
  let pairs = fn(sent) { answer(request(man, sent, bones, token: 0)) }

  assert judged(man, good, held: False, credits: 1_000_000, tokens: 100)
    == Error(stylist.NoWindow)
  // Race 13 is the Dominion's.
  assert answer(NewLookRequest(..good, race_id: 13))
    == Error(stylist.NotCreatable)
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
  assert pairs([first, first, second, ..rest]) == Error(stylist.WrongLabels)
  // Label 21 is the Dominion's own, label 22 the Exiles' (CharacterCustomizationLabel).
  let exile =
    stylist_support.player(
      race: 1,
      sex: 1,
      faction: 167,
      pairs: [#(2, 1), #(22, 1)],
      bones:,
    )
  assert judged(
      exile,
      request(exile, [#(2, 1), #(21, 2)], bones, token: 0),
      held: True,
      credits: 1_000_000,
      tokens: 100,
    )
    == Error(stylist.WrongLabels)
  assert answer(request(man, new, list.drop(bones, 1), token: 0))
    == Error(stylist.WrongBones(appearance.WrongBoneCount(46, 45)))
  assert answer(request(man, new, [0, ..bones], token: 0))
    == Error(stylist.WrongBones(appearance.WrongBoneCount(46, 47)))
  assert answer(request(man, new, first_bone(bones, 0x7FC00000), token: 0))
    == Error(stylist.WrongBones(appearance.BoneNotFinite))
  assert pairs(stylist_support.aurin) == Error(stylist.NothingChanged)
  assert judged(man, good, held: True, credits: 249_999, tokens: 100)
    == Error(stylist.Unpaid(payment.ShortOfCredits))
  assert judged(
      man,
      NewLookRequest(..good, service_token: 1),
      held: True,
      credits: 1_000_000,
      tokens: 9,
    )
    == Error(stylist.Unpaid(payment.ShortOfTokens))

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

/// A player of `race` and `sex` of class `class_id`, an Exile, who wears `pairs`.
fn exile(
  race: Int,
  sex: Int,
  class_id: Int,
  pairs: List(#(Int, Int)),
) -> Character {
  Character(
    ..stylist_support.player(
      race:,
      sex:,
      faction: 167,
      pairs:,
      bones: stylist_support.saved_bones(),
    ),
    class_id: ClassId(class_id),
  )
}

/// The window's request for a body of `race` and `sex`, paid in tokens.
fn new_body_request(
  player: Character,
  race: Int,
  sex: Int,
  pairs: List(#(Int, Int)),
  bones: List(Int),
) -> NewLookRequest {
  NewLookRequest(..request(player, pairs, bones, token: 1), race_id: race, sex:)
}

pub fn a_new_body_costs_300_tokens_and_no_credits_test() -> Nil {
  use <- owned_test.run(60_000)
  let bones = stylist_support.new_bones()
  let aurin = exile(4, 0, 5, stylist_support.aurin)
  let mordesh = exile(16, 0, 5, stylist_support.mordesh)
  list.each(
    [
      #("another race", aurin, 16, 0),
      #("the other sex", mordesh, 16, 1),
      #("both", aurin, 16, 1),
    ],
    fn(row) {
      let #(name, player, race, sex) = row
      let sent =
        new_body_request(player, race, sex, stylist_support.mordesh, bones)
      let answer = fn(sent, tokens) {
        judged(player, sent, held: True, credits: 1_000_000, tokens:)
      }
      assert answer(sent, 400)
        == Ok(stylist.Change(
          new_body: Some(store.NewBody(race_id: RaceId(race), sex:)),
          look: character_tables.look(stylist_support.mordesh),
          bones:,
          paid: Some(
            PaidInTokens(CurrencyChange(
              currency_type_id: path_window.service_token_type,
              held: 400,
              after: 100,
            )),
          ),
        ))
        as name
      assert answer(NewLookRequest(..sent, service_token: 0), 400)
        == Error(stylist.NewBodyNeedsTokens)
        as { name <> ", asked in credits" }
      assert answer(sent, 299) == Error(stylist.Unpaid(payment.ShortOfTokens))
        as { name <> ", a token short" }
    },
  )
}

pub fn a_new_body_must_be_one_creation_offers_test() -> Nil {
  use <- owned_test.run(60_000)
  let bones = stylist_support.new_bones()
  let aurin = fn(class_id) { exile(4, 0, class_id, stylist_support.aurin) }
  let mordesh = stylist_support.mordesh
  let answer = fn(player, sent) {
    judged(player, sent, held: True, credits: 1_000_000, tokens: 300)
  }
  list.each(
    [
      #("a class the race does not take", aurin(3), 16, 0),
      #("a race of the other faction", aurin(5), 5, 0),
      #(
        "a pair that needs an entitlement",
        exile(16, 0, 2, stylist_support.mordesh),
        4,
        0,
      ),
      #("a sex the race does not have", aurin(5), 16, 2),
    ],
    fn(row) {
      let #(name, player, race, sex) = row
      assert answer(player, new_body_request(player, race, sex, mordesh, bones))
        == Error(stylist.NotCreatable)
        as name
    },
  )
  // Every choice is checked for the new body, changed from the old or not.
  let to_mordesh = fn(pairs, bones) {
    answer(aurin(5), new_body_request(aurin(5), 16, 0, pairs, bones))
  }
  assert to_mordesh(stylist_support.aurin, bones) == Error(stylist.WrongLabels)
    as "the old race's labels"
  assert to_mordesh(with(mordesh, 17, 30), bones)
    == Error(
      stylist.NotPickable(appearance.ValueNotHeld(
        label: CharacterCustomizationLabelId(17),
        value: 30,
      )),
    )
  assert to_mordesh(mordesh, list.drop(bones, 1))
    == Error(stylist.WrongBones(appearance.WrongBoneCount(46, 45)))
  assert to_mordesh(mordesh, first_bone(bones, 0x7FC00000))
    == Error(stylist.WrongBones(appearance.BoneNotFinite))
}

/// Row 242 is race 4's price under label 27, the Exiles'.
pub fn a_load_without_a_races_price_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "CharacterCustomizationSelection",
      id: 242,
    )
    as "the client's table holds the row"
  assert fixture_tables.edited(
      rows:,
      entries: [
        character_creation.entry(),
        character_customization_label.entry(),
        character_customization_selection.entry(),
        game_formula.entry(),
      ],
      requirements: stylist.requirements(),
      derivations: [],
    )
    == Error(table_store.RowMissing(
      from_table: "CharacterCreation",
      column: "raceId",
      to_table: "CharacterCustomizationSelection",
      id: 4,
    ))
}
