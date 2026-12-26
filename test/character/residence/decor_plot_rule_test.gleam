//// The rules of decor on the plot (genesis_prime/character/residence/decor): placing, moving,
//// linking, colouring, crating and destroying it, on the client's own HousingDecorInfo,
//// HousingDecorLimitCategory and GameFormula rows. Expected values come from these places.
//// - `opcode.0x4de.decor_entry`: decor types 4, 6 and 8 for hookTypeId 12, 22 and 54.
//// - `0x1404c63d0`: the place of an entry is measured from the plot and kept as sent.
//// - `0x1404c2a60`, GameFormula 976 (100.0) and 1099 (-60.0, -300.0): inside is below -60,
////   outside above it up to 100, and a decor stays on its side.
//// - `0x1404c19c0`, `0x1406a9e20`, `0x1406a9f10`: each side holds GameFormula 1178 or 1097's
////   500 and one more for each point of reward property 31.
//// - `0x1404c7dd0`, HousingDecorLimitCategory: 5 mannequins, 40 lights on a side, 50 people.
//// - `0x1404ca3f0`: a link names another decor and closes no ring; `0x1404b84d0`: only a decor
////   of hookTypeId 12 or 22 is linked to one.
//// - `opcode.0x50b.colour`, `0x1404b8680`: GameFormula 2369's 100,000 credits or 1 service token.
//// - `opcode.0x536`: the result codes; 20, 22 and 24 by case are bezgelor's, and so are the
////   scale 0 sent as 1.0, the rotation held at length 1 and the sideways bound of 1,024.
//// HousingDecorInfo 27 is free placed (hookTypeId 12, scale 0.2 to 8.0, 5,000 credits), 109 of
//// hookTypeId 22, 726 a mannequin, 685 warplot decor, 86 a light and 2290 one of the people
//// (scale 0.9 to 1.2).

import genesis_prime/character/account_currency
import genesis_prime/character/item/currency
import genesis_prime/character/residence/decor.{
  type At, type Change, type Judged, At, Change, Judged, PlacedLimits, Refusal,
}
import genesis_prime/data/message/decor_entry.{type DecorEntry, DecorEntry}
import genesis_prime/data/message/float32
import genesis_prime/data/message/housing_decor.{type HousingDecor}
import genesis_prime/data/table/id.{HousingDecorInfoId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type HeldDecor, type PlacedType, CurrencyChange, DecorPosition, DecorRotation,
  FreeDecor, HeldCurrency, HeldDecor, HeldResidence, LandscapeDecor,
  MannequinDecor, NewDecor, Placement,
}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import support/decor_entry_support
import support/decor_rule_support
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test

const credits = decor_rule_support.credits

const purse = decor_rule_support.purse

const realm = decor_rule_support.realm

const residence_id = decor_rule_support.residence_id

const service_token = decor_rule_support.service_token

const change = 1

const destroy = 2

const buy = 0

const off_the_plot = 14

const bad_place = 20

const cannot_afford = 21

const too_many = 22

const not_allowed = 24

const cannot_modify = 29

const another_residence = 38

const full = 45

const no_home = 5

const table = 27

const landscape = 109

const mannequin = 726

const warplot = 685

const light = 86

const person = 2290

const no_plot = 0x7fffffff

const nan = 0x7FC00000

const infinity = 0x7F800000

const negative_infinity = 0xFF800000

/// The decor id of the `number`th decor of a test.
fn id(number: Int) -> Int {
  1_099_511_627_776 + number
}

fn crated(number number: Int, info info: Int) -> HeldDecor {
  decor_rule_support.held(decor_id: id(number), info:)
}

fn placed(number number: Int, info info: Int, y y: Float) -> HeldDecor {
  HeldDecor(
    ..crated(number:, info:),
    placed: Some(decor_rule_support.placement(
      placed_type: type_of(info),
      x: 0.0,
      y:,
    )),
  )
}

fn type_of(info: Int) -> PlacedType {
  case info {
    info if info == landscape -> LandscapeDecor
    info if info == mannequin -> MannequinDecor
    _ -> FreeDecor
  }
}

fn linked(decor decor: HeldDecor, to parent: Option(Int)) -> HeldDecor {
  let assert Some(placement) = decor.placed as "a link is of a placed decor"
  HeldDecor(
    ..decor,
    placed: Some(Placement(..placement, parent_decor_id: parent)),
  )
}

/// The entry that names `held` as it stands.
fn entry_of(held held: HeldDecor) -> DecorEntry {
  decor_entry_support.held_entry(realm:, residence_id:, held:)
}

/// The entry that stands `held` at this height and x.
fn moved(held held: HeldDecor, x x: Float, y y: Float) -> DecorEntry {
  entry_of(
    HeldDecor(
      ..held,
      placed: Some(decor_rule_support.placement(
        placed_type: type_of(held.housing_decor_info_id.value),
        x:,
        y:,
      )),
    ),
  )
}

fn crating(held held: HeldDecor) -> DecorEntry {
  entry_of(HeldDecor(..held, placed: None))
}

fn link_to(held held: HeldDecor, parent parent: Int) -> DecorEntry {
  DecorEntry(..entry_of(held), parent_decor_id: parent)
}

/// The character on its plot holding this decor.
fn holding(
  tables tables: table_store.Tables,
  decor decor: List(HeldDecor),
) -> At {
  At(..decor_rule_support.at(tables:), decor:)
}

/// Decor changed and nothing else.
fn changed(decor decor: List(HeldDecor)) -> Change {
  Change(
    added: [],
    changed: decor,
    removed: [],
    currencies: [],
    account_currencies: [],
  )
}

fn accepted(decor decor: List(HeldDecor)) -> Judged {
  Judged(change: Some(changed(decor:)), refusals: [])
}

/// The code the change of this one entry is refused with, 0 for none.
fn refusal_code(
  tables tables: table_store.Tables,
  at at: At,
  entry entry: DecorEntry,
) -> Int {
  let judged =
    decor_rule_support.judged(tables:, at:, operation: change, entries: [entry])
  case judged.refusals {
    [] -> 0
    [Refusal(code:, ..), ..] -> code
  }
}

/// What a change of these entries gives the character on its plot holding `decor`.
fn change_on(
  tables tables: table_store.Tables,
  decor decor: List(HeldDecor),
  entries entries: List(DecorEntry),
) -> Judged {
  decor_rule_support.judged(
    tables:,
    at: holding(tables:, decor:),
    operation: change,
    entries:,
  )
}

/// The decor the message changed, as it leaves each one.
fn changes(judged judged: Judged) -> List(HeldDecor) {
  case judged.change {
    Some(change) -> change.changed
    None -> []
  }
}

/// `count` placed decor of `info` at height `y`, numbered from `from`.
fn many(
  from from: Int,
  count count: Int,
  info info: Int,
  y y: Float,
) -> List(HeldDecor) {
  int.range(from:, to: from + count, with: [], run: fn(all, number) {
    [placed(number:, info:, y:), ..all]
  })
  |> list.reverse
}

pub fn a_crate_decor_is_placed_with_the_type_of_its_hook_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let held = [
    crated(number: 1, info: table),
    crated(number: 2, info: landscape),
    crated(number: 3, info: mannequin),
    crated(number: 4, info: warplot),
  ]
  let owner = holding(tables:, decor: held)
  list.each([#(1, table, 4), #(2, landscape, 6), #(3, mannequin, 8)], fn(row) {
    let #(number, info, decor_type) = row
    let decor = crated(number:, info:)
    let entry =
      decor_entry_support.placed(
        entry: entry_of(decor),
        decor_type:,
        x: 10.0,
        y: 5.0,
        z: -3.0,
      )
    let expected =
      HeldDecor(
        ..decor,
        placed: Some(
          Placement(
            ..decor_rule_support.placement(
              placed_type: type_of(info),
              x: 10.0,
              y: 5.0,
            ),
            position: DecorPosition(x: 10.0, y: 5.0, z: -3.0),
          ),
        ),
      )
    assert decor_rule_support.judged(
        tables:,
        at: owner,
        operation: change,
        entries: [entry],
      )
      == accepted([expected])
      as { "HousingDecorInfo " <> int.to_string(info) }
  })
  let place = fn(at: At, decor: HeldDecor, decor_type) {
    decor_rule_support.judged(tables:, at:, operation: change, entries: [
      decor_entry_support.placed(
        entry: entry_of(decor),
        decor_type:,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
    ])
  }
  let one = crated(number: 1, info: table)
  assert place(owner, one, 6)
    == decor_rule_support.refused(not_allowed, Some(one.decor_id))
    as "a type that is not the hook's"
  let war = crated(number: 4, info: warplot)
  assert place(owner, war, 7)
    == decor_rule_support.refused(cannot_modify, Some(war.decor_id))
    as "warplot decor stands on no plot of a house"
  // No decor of hookTypeId 2 is in the fixture's rows: row 27 is given the hook type.
  fixture_tables.changed(
    "HousingDecorInfo",
    table,
    [#("hookTypeId", Integer(2))],
    fn(tables) {
      assert decor_rule_support.judged(
          tables:,
          at: owner,
          operation: change,
          entries: [
            decor_entry_support.placed(
              entry: entry_of(one),
              decor_type: 2,
              x: 0.0,
              y: 0.0,
              z: 0.0,
            ),
          ],
        )
        == decor_rule_support.refused(cannot_modify, Some(one.decor_id))
        as "a decor on a hook"
    },
  )
  assert place(owner, crated(number: 9, info: table), 4)
    == decor_rule_support.refused(cannot_modify, None)
    as "a decor that is not held"
  assert decor_rule_support.judged(
      tables:,
      at: owner,
      operation: change,
      entries: [
        decor_entry_support.placed(
          entry: DecorEntry(..entry_of(one), housing_decor_info_id: landscape),
          decor_type: 4,
          x: 0.0,
          y: 0.0,
          z: 0.0,
        ),
      ],
    )
    == decor_rule_support.refused(cannot_modify, Some(one.decor_id))
    as "another info id"
}

pub fn a_move_turn_and_resize_keep_what_was_sent_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let decor = placed(number: 1, info: table, y: 0.0)
  let owner = holding(tables:, decor: [decor])
  // A turn of length 5 and scale 8.0, on plot 3, at x -0.0.
  let entry =
    DecorEntry(
      ..moved(decor, x: -0.0, y: 3.5),
      scale: float32.to_bits(8.0),
      plot_index: 3,
      mannequin_word: 0x00010002,
      rotation_x: float32.to_bits(3.0),
      rotation_y: float32.to_bits(0.0),
      rotation_z: float32.to_bits(4.0),
      rotation_w: float32.to_bits(0.0),
    )
  let expected =
    HeldDecor(
      ..decor,
      placed: Some(Placement(
        placed_type: FreeDecor,
        mannequin_word: 0x00010002,
        plot_index: 3,
        scale: 8.0,
        position: DecorPosition(x: -0.0, y: 3.5, z: 0.0),
        // 0.6 and 0.8 as 32-bit floats hold them.
        rotation: DecorRotation(
          x: 0.6000000238418579,
          y: 0.0,
          z: 0.800000011920929,
          w: 0.0,
        ),
        parent_decor_id: None,
      )),
    )
  assert decor_rule_support.judged(
      tables:,
      at: owner,
      operation: change,
      entries: [entry],
    )
    == accepted([expected])
}

pub fn a_scale_outside_the_rows_range_is_refused_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let owner =
    holding(tables:, decor: [
      placed(number: 1, info: table, y: 0.0),
      placed(number: 2, info: person, y: 0.0),
      placed(number: 3, info: mannequin, y: 0.0),
    ])
  let resized = fn(number, info, scale) {
    let decor = placed(number:, info:, y: 0.0)
    let judged =
      decor_rule_support.judged(tables:, at: owner, operation: change, entries: [
        DecorEntry(
          ..moved(decor, x: 1.0, y: 0.0),
          scale: float32.to_bits(scale),
        ),
      ])
    case judged.refusals, changes(judged) {
      [], [HeldDecor(placed: Some(placement), ..)] -> Ok(placement.scale)
      [Refusal(code:, ..)], [] -> Error(code)
      _, _ -> Error(0)
    }
  }
  [
    #(1, table, 0.2, Ok(float32.rounded(0.2))),
    #(1, table, 8.0, Ok(8.0)),
    #(1, table, 0.19, Error(not_allowed)),
    #(1, table, 8.1, Error(not_allowed)),
    #(1, table, -1.0, Error(not_allowed)),
    #(2, person, 0.9, Ok(float32.rounded(0.9))),
    #(2, person, 1.2, Ok(float32.rounded(1.2))),
    #(2, person, 0.89, Error(not_allowed)),
    #(2, person, 1.21, Error(not_allowed)),
    #(1, table, 0.0, Ok(1.0)),
    #(3, mannequin, 3.0, Ok(1.0)),
    #(3, mannequin, 0.0, Ok(1.0)),
  ]
  |> list.each(fn(row) {
    let #(number, info, scale, expected) = row
    assert resized(number, info, scale) == expected
      as {
        "HousingDecorInfo "
        <> int.to_string(info)
        <> " at bits "
        <> int.to_string(float32.to_bits(scale))
      }
  })
}

pub fn a_place_the_plot_does_not_hold_is_refused_with_20_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let one = crated(number: 1, info: table)
  let from_crate =
    decor_entry_support.placed(
      entry: entry_of(one),
      decor_type: 4,
      x: 0.0,
      y: 0.0,
      z: 0.0,
    )
  let at_height = fn(y) {
    DecorEntry(..from_crate, position_y: float32.to_bits(y))
  }
  let owner = holding(tables:, decor: [one])
  let code = fn(at, entry) { refusal_code(tables:, at:, entry:) }
  [
    #(at_height(100.0), 0, "the highest"),
    #(at_height(100.1), bad_place, "above it"),
    #(at_height(-300.0), 0, "the lowest"),
    #(at_height(-300.1), bad_place, "below it"),
    #(at_height(-61.0), 0, "inside"),
    #(at_height(-60.0), bad_place, "on the line between the sides"),
    #(
      DecorEntry(..from_crate, position_x: float32.to_bits(1024.0)),
      0,
      "sideways 1,024",
    ),
    #(
      DecorEntry(..from_crate, position_x: float32.to_bits(1025.0)),
      bad_place,
      "sideways 1,025",
    ),
    #(
      DecorEntry(..from_crate, position_z: float32.to_bits(-1024.0)),
      0,
      "z -1,024",
    ),
    #(
      DecorEntry(..from_crate, position_z: float32.to_bits(-1025.0)),
      bad_place,
      "z -1,025",
    ),
    // The next 32-bit float above 1,024.
    #(
      DecorEntry(..from_crate, position_x: 0x44800001),
      bad_place,
      "just above 1,024",
    ),
    #(DecorEntry(..from_crate, rotation_w: 0), bad_place, "a zero rotation"),
    #(DecorEntry(..from_crate, plot_index: 6), 0, "the seventh plot"),
    #(DecorEntry(..from_crate, plot_index: 7), bad_place, "no eighth plot"),
    #(DecorEntry(..from_crate, plot_index: no_plot), 0, "on no plot"),
  ]
  |> list.each(fn(row) {
    let #(entry, expected, reason) = row
    assert code(owner, entry) == expected as reason
  })
  [nan, infinity, negative_infinity]
  |> list.each(fn(bits) {
    [
      DecorEntry(..from_crate, scale: bits),
      DecorEntry(..from_crate, position_x: bits),
      DecorEntry(..from_crate, position_y: bits),
      DecorEntry(..from_crate, position_z: bits),
      DecorEntry(..from_crate, rotation_x: bits),
      DecorEntry(..from_crate, rotation_y: bits),
      DecorEntry(..from_crate, rotation_z: bits),
      DecorEntry(..from_crate, rotation_w: bits),
    ]
    |> list.index_map(fn(entry, field) {
      assert decor_rule_support.judged(
          tables:,
          at: owner,
          operation: change,
          entries: [entry],
        )
        == decor_rule_support.refused(bad_place, Some(one.decor_id))
        as { "float " <> int.to_string(field) <> " as " <> int.to_string(bits) }
    })
  })
  [
    #(0.0, -61.0, bad_place, "a placed decor moved inside"),
    #(-61.0, 0.0, bad_place, "a placed decor moved outside"),
    #(0.0, -60.0, bad_place, "an outside decor moved to -60"),
    #(-60.0, -60.0, 0, "an unchanged height"),
    #(0.0, 50.0, 0, "a move on its side"),
  ]
  |> list.each(fn(row) {
    let #(from, to, expected, reason) = row
    let decor = placed(number: 1, info: table, y: from)
    assert code(holding(tables:, decor: [decor]), moved(decor, x: 2.0, y: to))
      == expected
      as reason
  })
}

pub fn inside_and_outside_have_a_placed_limit_each_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  assert decor.placed_limits(tables:, reward_decor: 0)
    == PlacedLimits(inside: 500, outside: 500)
  assert decor.placed_limits(tables:, reward_decor: 5)
    == PlacedLimits(inside: 505, outside: 505)
  let new = crated(number: 0, info: table)
  let code = fn(held: List(HeldDecor), limits, y) {
    let at = At(..holding(tables:, decor: [new, ..held]), placed_limits: limits)
    refusal_code(tables:, at:, entry: moved(new, x: 0.0, y:))
  }
  let limits = PlacedLimits(inside: 500, outside: 500)
  // 499 above the ground and one at -60, which is outside.
  let outside = [
    placed(number: 500, info: table, y: -60.0),
    ..many(from: 1, count: 499, info: table, y: 0.0)
  ]
  assert code(outside, limits, 0.0) == too_many as "one more outside"
  assert code(outside, limits, -61.0) == 0 as "none inside yet"
  // At -60.1 a decor is inside.
  let inside = many(from: 1, count: 500, info: table, y: -60.1)
  assert code(inside, limits, -61.0) == too_many as "one more inside"
  assert code(inside, limits, 0.0) == 0 as "none outside yet"
  let rewarded = PlacedLimits(inside: 505, outside: 505)
  let outside = many(from: 1, count: 504, info: table, y: 0.0)
  assert code(outside, rewarded, 0.0) == 0 as "the 505th"
  let outside = many(from: 1, count: 505, info: table, y: 0.0)
  assert code(outside, rewarded, 0.0) == too_many as "the 506th"
}

pub fn each_limit_category_is_counted_as_the_client_counts_it_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let stood = fn(held: List(HeldDecor), info, y) {
    let new = crated(number: 0, info:)
    let at = holding(tables:, decor: [new, ..held])
    refusal_code(tables:, at:, entry: moved(new, x: 0.0, y:))
  }
  let lights = many(from: 1, count: 40, info: light, y: 0.0)
  assert stood(list.take(lights, 39), light, 0.0) == 0 as "the 40th light"
  assert stood(lights, light, 0.0) == too_many as "the 41st light outside"
  assert stood(lights, light, -61.0) == 0 as "lights are counted on each side"
  let mannequins = many(from: 1, count: 5, info: mannequin, y: 0.0)
  assert stood(mannequins, mannequin, -61.0) == too_many
    as "mannequins are counted over the whole plot"
  let people =
    list.append(
      many(from: 1, count: 25, info: person, y: 0.0),
      many(from: 26, count: 25, info: person, y: -61.0),
    )
  assert stood(people, person, 0.0) == too_many as "the 51st person"
  assert stood(many(from: 1, count: 41, info: table, y: 0.0), table, 0.0) == 0
    as "category 0 has no limit of its own"

  // Two of one message against one free place.
  let first = crated(number: 901, info: light)
  let second = crated(number: 902, info: light)
  let message = fn(held, entries) { change_on(tables:, decor: held, entries:) }
  let two =
    message([first, second, ..list.take(lights, 39)], [
      moved(first, x: 0.0, y: 0.0),
      moved(second, x: 0.0, y: 0.0),
    ])
  assert two.refusals == [Refusal(too_many, Some(second.decor_id))]
    as "the first light takes the last place"
  let first = crated(number: 901, info: table)
  let second = crated(number: 902, info: table)
  let nearly_full = many(from: 1, count: 499, info: table, y: 0.0)
  let two =
    message([first, second, ..nearly_full], [
      moved(first, x: 0.0, y: 0.0),
      moved(second, x: 0.0, y: 0.0),
    ])
  assert two.refusals == [Refusal(too_many, Some(second.decor_id))]
    as "the first decor is the 500th"
  let assert [taken, ..] = nearly_full as "a decor to take off"
  let at_the_limit = [first, ..many(from: 1, count: 500, info: table, y: 0.0)]
  let swapped =
    message(at_the_limit, [crating(taken), moved(first, x: 0.0, y: 0.0)])
  assert swapped.refusals == []
    as "crating one frees its place for the next entry"
  let freed_nothing =
    message(at_the_limit, [
      DecorEntry(..crating(taken), housing_decor_info_id: light),
      moved(first, x: 0.0, y: 0.0),
    ])
  assert freed_nothing.refusals
    == [
      Refusal(cannot_modify, Some(taken.decor_id)),
      Refusal(too_many, Some(first.decor_id)),
    ]
    as "a refused entry frees nothing"
}

pub fn a_decor_at_a_full_limit_still_moves_and_crates_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let outside = many(from: 1, count: 500, info: table, y: 0.0)
  let inside = many(from: 501, count: 500, info: table, y: -61.0)
  let assert [decor, ..] = outside as "a decor to move"
  let message = fn(held, entry) {
    decor_rule_support.judged(
      tables:,
      at: At(..holding(tables:, decor: held), owned_limit: 2000),
      operation: change,
      entries: [entry],
    )
  }
  assert message(outside, moved(decor, x: 7.0, y: 1.0))
    == accepted([
      HeldDecor(
        ..decor,
        placed: Some(decor_rule_support.placement(
          placed_type: FreeDecor,
          x: 7.0,
          y: 1.0,
        )),
      ),
    ])
    as "a move on its side"
  assert message(outside, crating(decor))
    == accepted([HeldDecor(..decor, placed: None)])
    as "into the crate"
  assert message(list.append(outside, inside), moved(decor, x: 0.0, y: -61.0))
    == decor_rule_support.refused(too_many, Some(decor.decor_id))
    as "a move across to a full side"
  let over = [placed(number: 2000, info: table, y: 0.0), ..outside]
  assert message(over, moved(decor, x: 7.0, y: 1.0)).refusals == []
    as "a decor over the limit moves on its side"
  assert message(over, crating(decor)).refusals == []
}

pub fn a_link_needs_another_decor_of_the_plot_and_closes_no_ring_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let a = placed(number: 1, info: table, y: 0.0)
  let b = placed(number: 2, info: table, y: 0.0)
  let c = placed(number: 3, info: landscape, y: 0.0)
  let m = placed(number: 4, info: mannequin, y: 0.0)
  let k = crated(number: 5, info: table)
  let message = fn(held, entries) { change_on(tables:, decor: held, entries:) }
  let all = [a, b, c, m, k]
  assert message(all, [link_to(b, a.decor_id)])
    == accepted([linked(b, to: Some(a.decor_id))])
    as "linked"
  assert message(all, [link_to(c, m.decor_id)])
    == accepted([linked(c, to: Some(m.decor_id))])
    as "a mannequin may be a parent"
  let b_on_a = linked(b, to: Some(a.decor_id))
  assert message([a, b_on_a], [link_to(b, 0)]) == accepted([b]) as "unlinked"
  let c_on_b = linked(c, to: Some(b.decor_id))
  [
    #(all, b, b.decor_id, "itself"),
    #([a, b_on_a], a, b.decor_id, "a ring of two"),
    #([a, b_on_a, c_on_b], a, c.decor_id, "a ring of three"),
    #(all, b, k.decor_id, "a decor in the crate"),
    #(all, b, id(99), "a decor that is not held"),
    #(all, m, a.decor_id, "a mannequin as the child"),
  ]
  |> list.each(fn(row) {
    let #(held, child, parent, reason) = row
    assert message(held, [link_to(child, parent)])
      == decor_rule_support.refused(not_allowed, Some(child.decor_id))
      as reason
  })

  let two = message([a, b], [link_to(a, b.decor_id), link_to(b, a.decor_id)])
  assert two.refusals == [Refusal(not_allowed, Some(b.decor_id))]
  assert changes(two) == [linked(a, to: Some(b.decor_id))]
    as "the first link stands, the second would close the ring"
  let turned_round =
    message([linked(a, to: Some(b.decor_id)), b], [
      link_to(a, 0),
      link_to(b, a.decor_id),
    ])
  assert turned_round.refusals == []
  assert changes(turned_round) == [a, linked(b, to: Some(a.decor_id))]
    as "once A is unlinked, B links to it"
  let crated_parent = message([a, b], [crating(b), link_to(a, b.decor_id)])
  assert crated_parent.refusals == [Refusal(not_allowed, Some(a.decor_id))]
    as "the parent went into the crate first"
  let three =
    message([a, b, c], [
      link_to(a, b.decor_id),
      link_to(b, c.decor_id),
      link_to(c, a.decor_id),
    ])
  assert three.refusals == [Refusal(not_allowed, Some(c.decor_id))]
}

pub fn crating_clears_the_place_and_the_links_and_keeps_the_colour_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let a = HeldDecor(..placed(number: 1, info: table, y: 0.0), color_shift_id: 2)
  let b = linked(placed(number: 2, info: table, y: 1.0), to: Some(a.decor_id))
  let owner = holding(tables:, decor: [a, b])
  let message = fn(entries) {
    decor_rule_support.judged(tables:, at: owner, operation: change, entries:)
  }
  let in_crate = HeldDecor(..a, placed: None)
  let unlinked = linked(b, to: None)
  let crated_a = message([crating(a)])
  assert crated_a == accepted([in_crate, unlinked])
    as "the child's cleared link is a changed row, and the colour stays"
  let assert Some(saved) = crated_a.change as "a change to save"
  let held = decor.applied(held: owner.decor, change: saved, added: [])
  assert held == [in_crate, unlinked] as "as the character holds it after"
  assert told_entries(
      decor.changed_frames(
        realm_id: realm,
        residence: HeldResidence(residence_id:, housing_property_info_id: 35),
        held: saved.changed,
        removed: [],
      ),
    )
    == [entry_of(in_crate), entry_of(unlinked)]
    as "both entries are sent"

  let again = message([crating(a), moved(a, x: 4.0, y: 0.0)])
  assert again
    == accepted([
      HeldDecor(
        ..a,
        placed: Some(decor_rule_support.placement(
          placed_type: FreeDecor,
          x: 4.0,
          y: 0.0,
        )),
      ),
      unlinked,
    ])
    as "crated then placed in one message: the child's link stays cleared"
}

/// The entries of the 0x04DE frames.
fn told_entries(frames: List(Frame)) -> List(DecorEntry) {
  list.flat_map(frames, fn(frame) {
    let assert Ok(message) = housing_decor.decode(frame.body) as "a 0x04DE"
    let message: HousingDecor = message
    message.decor
  })
}

fn coloured(decor decor: HeldDecor, colour colour: Int) -> HeldDecor {
  HeldDecor(..decor, color_shift_id: colour)
}

pub fn a_new_colour_on_an_owned_decor_is_charged_once_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let plain = placed(number: 1, info: table, y: 0.0)
  let red = coloured(plain, 2)
  let other = placed(number: 2, info: table, y: 0.0)
  let message = fn(at: At, entries, tokens) {
    decor.judge(
      tables:,
      at:,
      operation: change,
      entries:,
      pay_with_tokens: tokens,
    )
  }
  let paid = fn(decor, credits_after, tokens_after) {
    let currencies = case credits_after {
      Some(after) -> [
        CurrencyChange(currency_type_id: credits, held: purse, after:),
      ]
      None -> []
    }
    let account_currencies = case tokens_after {
      Some(after) -> [
        CurrencyChange(currency_type_id: service_token, held: 5, after:),
      ]
      None -> []
    }
    Judged(
      change: Some(Change(..changed(decor:), currencies:, account_currencies:)),
      refusals: [],
    )
  }
  let owner = holding(tables:, decor: [plain, other])
  assert message(owner, [entry_of(red)], [0])
    == paid([red], Some(purse - 100_000), None)
    as "100,000 credits"
  assert message(owner, [entry_of(red)], [1]) == paid([red], None, Some(4))
    as "or one service token"
  let has_red = holding(tables:, decor: [red])
  let moved_red = DecorEntry(..moved(red, x: 3.0, y: 0.0), color_shift_id: 2)
  let stands =
    HeldDecor(
      ..red,
      placed: Some(decor_rule_support.placement(
        placed_type: FreeDecor,
        x: 3.0,
        y: 0.0,
      )),
    )
  assert message(has_red, [moved_red], [0]) == paid([stands], None, None)
    as "the stored colour again is free"
  assert message(has_red, [entry_of(plain)], [0]) == paid([plain], None, None)
    as "taking the colour off is free"
  assert message(
      owner,
      [DecorEntry(..moved(plain, x: 3.0, y: 0.0), color_shift_id: 2)],
      [0],
    )
    == paid([stands], Some(purse - 100_000), None)
    as "a colour and a move in one entry"
  let poor = fn(amount) {
    At(
      ..owner,
      currencies: currency.from_held(held: [
        HeldCurrency(currency_type_id: credits, amount:),
      ]),
      account_currencies: account_currency.from_held(held: []),
    )
  }
  assert message(
      poor(99_999),
      [DecorEntry(..moved(plain, x: 3.0, y: 0.0), color_shift_id: 2)],
      [0],
    )
    == decor_rule_support.refused(cannot_afford, Some(plain.decor_id))
    as "one credit short: the decor does not move"
  let once = message(poor(100_000), [entry_of(red), entry_of(red)], [0, 0])
  assert once.refusals == [] as "the second finds the colour stored"
  assert changes(once) == [red]
  let two =
    message(poor(100_000), [entry_of(red), entry_of(coloured(other, 2))], [0, 0])
  assert two.refusals == [Refusal(cannot_afford, Some(other.decor_id))]
  assert changes(two) == [red]
  // A link entry and a colour entry of one decor in one message, in each order: the link entry
  // carries the colour the player is looking at and states none, so one colour is paid once.
  let to_other = link_to(red, other.decor_id)
  [[to_other, entry_of(red)], [entry_of(red), to_other]]
  |> list.each(fn(entries) {
    let judged = message(owner, entries, [0, 0])
    assert judged.refusals == []
    let assert Some(change) = judged.change as "a change to save"
    assert change.currencies
      == [
        CurrencyChange(
          currency_type_id: credits,
          held: purse,
          after: purse - 100_000,
        ),
      ]
      as "charged once"
    let assert [held] = change.changed as "one decor"
    assert held.color_shift_id == 2
  })
}

/// The client writes the colour the player is only looking at into every entry, and only
/// Decor:Place refuses to send it: Crate, Link, Unlink and SetMannequinPose send it unpaid.
pub fn a_colour_only_previewed_is_neither_paid_nor_stored_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let parent = placed(number: 1, info: table, y: 0.0)
  let child =
    linked(placed(number: 2, info: table, y: 1.0), to: Some(parent.decor_id))
  let alone = placed(number: 3, info: table, y: 0.0)
  let red = coloured(placed(number: 4, info: table, y: 0.0), 2)
  let dressed = placed(number: 5, info: mannequin, y: 0.0)
  let owner = holding(tables:, decor: [parent, child, alone, red, dressed])
  let previewed = fn(entry, colour) {
    DecorEntry(..entry, color_shift_id: colour)
  }
  let message = fn(entries) {
    decor_rule_support.judged(tables:, at: owner, operation: change, entries:)
  }
  assert message([previewed(crating(alone), 2)])
    == accepted([HeldDecor(..alone, placed: None)])
    as "crated"
  assert message([previewed(crating(red), 0)])
    == accepted([HeldDecor(..red, placed: None)])
    as "a paid colour is not lost by crating"
  assert message([previewed(link_to(alone, parent.decor_id), 2)])
    == accepted([linked(alone, to: Some(parent.decor_id))])
    as "linked"
  assert message([previewed(link_to(child, 0), 2)])
    == accepted([linked(child, to: None)])
    as "unlinked"
  // Crating a parent previews its colour on the children too, and sends the unlink of each.
  assert message([
      previewed(crating(parent), 2),
      previewed(link_to(child, 0), 2),
    ])
    == accepted([HeldDecor(..parent, placed: None), linked(child, to: None)])
    as "a parent crated with its child's unlink"
  let assert Some(standing) = dressed.placed as "a mannequin on the plot"
  let posed =
    HeldDecor(
      ..dressed,
      placed: Some(Placement(..standing, mannequin_word: 0x3_0000)),
    )
  assert message([previewed(entry_of(posed), 2)]) == accepted([posed])
    as "a mannequin's new pose"
  let penniless =
    At(
      ..owner,
      currencies: currency.from_held(held: []),
      account_currencies: account_currency.from_held(held: []),
    )
  assert refusal_code(
      tables:,
      at: penniless,
      entry: previewed(crating(alone), 2),
    )
    == 0
    as "crated with no money"
}

pub fn a_decor_is_bought_straight_onto_the_plot_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let new =
    decor_entry_support.placed(
      entry: decor_rule_support.entry(info: table, colour: 0),
      decor_type: 4,
      x: 10.0,
      y: 5.0,
      z: -3.0,
    )
  let stands =
    Placement(
      ..decor_rule_support.placement(placed_type: FreeDecor, x: 10.0, y: 5.0),
      position: DecorPosition(x: 10.0, y: 5.0, z: -3.0),
    )
  let bought =
    NewDecor(
      housing_decor_info_id: HousingDecorInfoId(table),
      color_shift_id: 0,
      placed: Some(stands),
    )
  let sold =
    Change(
      added: [bought],
      changed: [],
      removed: [],
      currencies: [
        CurrencyChange(
          currency_type_id: credits,
          held: purse,
          after: purse - 5000,
        ),
      ],
      account_currencies: [],
    )
  let message = fn(held, entries) {
    decor_rule_support.judged(
      tables:,
      at: holding(tables:, decor: held),
      operation: buy,
      entries:,
    )
  }
  assert message([], [new]) == Judged(change: Some(sold), refusals: [])
  let outside = many(from: 1, count: 500, info: table, y: 0.0)
  assert message(outside, [new]) == decor_rule_support.refused(too_many, None)
    as "the outside is full, and nothing is paid"
  assert message([], [DecorEntry(..new, position_y: float32.to_bits(101.0))])
    == decor_rule_support.refused(bad_place, None)
  let owned = list.repeat(crated(number: 1, info: table), 1000)
  assert message(owned, [new]) == decor_rule_support.refused(full, None)
  let two = message(list.drop(owned, 1), [new, new])
  assert two == Judged(change: Some(sold), refusals: [Refusal(full, None)])
    as "the first of the two is the thousandth"
}

pub fn a_placed_decor_is_destroyed_and_its_children_stay_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let a = placed(number: 1, info: table, y: 0.0)
  let b = linked(placed(number: 2, info: table, y: 1.0), to: Some(a.decor_id))
  let c = linked(placed(number: 3, info: table, y: 2.0), to: Some(a.decor_id))
  let owner = holding(tables:, decor: [a, b, c])
  let message = fn(at, operation, entries) {
    decor_rule_support.judged(tables:, at:, operation:, entries:)
  }
  let gone = message(owner, destroy, [entry_of(a)])
  let free_b = linked(b, to: None)
  let free_c = linked(c, to: None)
  assert gone
    == Judged(
      change: Some(Change(..changed([free_b, free_c]), removed: [a])),
      refusals: [],
    )
  let assert Some(saved) = gone.change as "a change to save"
  let held = decor.applied(held: owner.decor, change: saved, added: [])
  assert held == [free_b, free_c] as "as the character holds it after"
  let residence = HeldResidence(residence_id:, housing_property_info_id: 35)
  assert told_entries(decor.changed_frames(
      realm_id: realm,
      residence:,
      held: saved.changed,
      removed: saved.removed,
    ))
    == [
      entry_of(free_b),
      entry_of(free_c),
      DecorEntry(..entry_of(a), housing_decor_info_id: 0),
    ]
    as "the children are sent without their link"

  let both = message(owner, destroy, [entry_of(a), entry_of(b)])
  assert both
    == Judged(
      change: Some(Change(..changed([free_c]), removed: [a, b])),
      refusals: [],
    )
    as "a child destroyed with its parent is no changed row"

  let later = At(..owner, decor: held)
  assert message(later, change, [link_to(free_b, a.decor_id)])
    == decor_rule_support.refused(not_allowed, Some(b.decor_id))
    as "a link to a decor the message before destroyed"
}

pub fn crate_all_crates_every_placed_decor_test() {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let a = placed(number: 1, info: table, y: 0.0)
  let nowhere =
    HeldDecor(
      ..a,
      decor_id: id(2),
      placed: Some(
        Placement(
          ..decor_rule_support.placement(
            placed_type: FreeDecor,
            x: 0.0,
            y: -61.0,
          ),
          plot_index: no_plot,
          parent_decor_id: Some(a.decor_id),
        ),
      ),
    )
  let stored = crated(number: 3, info: table)
  let owner = holding(tables:, decor: [a, nowhere, stored])
  let all = fn(at, realm_id, residence) {
    decor.crate_all(at:, residence_realm: realm_id, residence_id: residence)
  }
  assert all(owner, realm, residence_id)
    == Ok(
      Some(
        changed([
          HeldDecor(..a, placed: None),
          HeldDecor(..nowhere, placed: None),
        ]),
      ),
    )
    as "decor on no plot too"
  assert all(holding(tables:, decor: [stored]), realm, residence_id) == Ok(None)
    as "nothing placed tells nothing"
  assert all(owner, realm, 8) == Error(another_residence)
  assert all(owner, realm + 1, residence_id) == Error(another_residence)
  assert all(At(..owner, on_plot: False), realm, residence_id)
    == Error(off_the_plot)
  assert all(At(..owner, residence: None), realm, residence_id)
    == Error(no_home)
}
