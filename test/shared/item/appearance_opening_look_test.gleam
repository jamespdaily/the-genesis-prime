//// The look the client's stylist window opens with (`appearance.opening_look`). The client keeps
//// no saved look: it rebuilds one from the displays on the player's model
//// (InitActorCustomization 0x14002e510, RebuildLookFromDisplays 0x1400314d0). Each label starts
//// at its lowest value; every row of a slot's display votes for its labels' values; the most
//// votes wins and the lowest value wins a tie.

import genesis_prime/data/table/character_customization.{
  type CharacterCustomization, CharacterCustomization,
}
import genesis_prime/data/table/character_customization_label.{
  CharacterCustomizationLabel,
}
import genesis_prime/data/table/id.{CharacterCustomizationLabelId, RaceId}
import genesis_prime/platform/store/store.{type LookEntry, LookEntry}
import genesis_prime/shared/item/appearance
import gleam/dict
import gleam/list
import gleam/option
import gleam/result
import support/character_tables
import tools/owned_test

/// An Aurin man (race 4, sex 0, Exile) and a Chua (race 13, sex 0, Dominion).
const bodies = [#(4, 0, 167), #(13, 0, 166)]

fn look(pairs: List(#(Int, Int))) -> List(LookEntry) {
  list.map(pairs, fn(pair) {
    LookEntry(label: CharacterCustomizationLabelId(pair.0), value: pair.1)
  })
}

fn value_of(look: List(LookEntry), label: Int) -> Result(Int, Nil) {
  list.find(look, fn(entry) {
    entry.label == CharacterCustomizationLabelId(label)
  })
  |> result.map(fn(entry) { entry.value })
}

/// The labels of a body with the values its rows hold, from the fixture's rows of the client's
/// CharacterCustomization (the whole of these two bodies).
fn choices(race: Int, sex: Int) -> List(#(Int, List(Int))) {
  character_customization.all(character_tables.shared())
  |> list.filter(fn(row) {
    row.race_id == race && row.gender == sex && row.flags == 2
  })
  |> list.flat_map(fn(row) {
    [
      #(row.character_customization_label_id00, row.value00),
      #(row.character_customization_label_id01, row.value01),
    ]
  })
  |> list.filter(fn(pair) { pair.0 != 0 })
  |> list.fold(dict.new(), fn(held, pair) {
    dict.upsert(held, pair.0, fn(values) {
      [pair.1, ..option.unwrap(values, [])]
    })
  })
  |> dict.to_list
}

/// A face (slot 25) or a second slot's row of race 1, sex 0 with one label.
fn row(
  id id: Int,
  slot slot: Int,
  display display: Int,
  value value: Int,
) -> CharacterCustomization {
  CharacterCustomization(
    id:,
    race_id: 1,
    gender: 0,
    item_slot_id: slot,
    item_display_id: display,
    flags: 2,
    character_customization_label_id00: 5,
    character_customization_label_id01: 0,
    value00: value,
    value01: 0,
  )
}

fn opening_of(
  rows: List(CharacterCustomization),
  saved: Int,
) -> List(LookEntry) {
  appearance.opening_look(
    index: appearance.index_from_rows(rows:, labels: [
      CharacterCustomizationLabel(
        id: 5,
        localized_text_id: 0,
        faction2_id: 0,
        display_index: 0,
      ),
    ]),
    race_id: RaceId(1),
    sex: 0,
    faction_id: 167,
    look: look([#(5, saved)]),
  )
}

pub fn the_opening_look_is_the_one_the_client_rebuilds_test() -> Nil {
  use <- owned_test.run(60_000)
  let index = appearance.index(character_tables.shared())
  let aurin_opens = fn(saved) {
    appearance.opening_look(
      index:,
      race_id: RaceId(4),
      sex: 0,
      faction_id: 167,
      look: look(saved),
    )
  }

  // Face 9 has no eye row, so no display votes for an eye colour (label 7).
  let faceless_eyes = aurin_opens([#(1, 9), #(7, 5)])
  assert value_of(faceless_eyes, 1) == Ok(9)
  assert value_of(faceless_eyes, 7) == Ok(1)
    as "the eye colour opens at its lowest value"
  assert value_of(aurin_opens([#(1, 2), #(7, 5)]), 7) == Ok(5)
    as "face 2 draws the eye colour"

  // Two values drawn by one display: the lowest wins; a second slot breaks the tie.
  let shared_display = [
    row(id: 1, slot: 25, display: 40, value: 1),
    row(id: 2, slot: 25, display: 50, value: 2),
    row(id: 3, slot: 25, display: 50, value: 3),
  ]
  assert opening_of(shared_display, 3) == look([#(5, 2)])
    as "one vote each: the lowest value"
  let second_slot =
    list.append(shared_display, [
      row(id: 4, slot: 26, display: 60, value: 3),
      row(id: 5, slot: 26, display: 61, value: 2),
      row(id: 6, slot: 26, display: 62, value: 1),
    ])
  assert opening_of(second_slot, 3) == look([#(5, 3)]) as "two votes beat one"

  // Whatever one choice the saved look holds, the opening look draws the same body.
  list.each(bodies, fn(body) {
    let #(race, sex, faction_id) = body
    let drawn = fn(pairs) {
      appearance.body_visuals(
        index:,
        race_id: RaceId(race),
        sex:,
        faction_id:,
        look: pairs,
      )
    }
    let held = choices(race, sex)
    assert list.length(held) == 7 as "both bodies have seven labels"
    list.each(held, fn(choice) {
      let #(label, values) = choice
      list.each(values, fn(value) {
        let saved = look([#(label, value)])
        let opening =
          appearance.opening_look(
            index:,
            race_id: RaceId(race),
            sex:,
            faction_id:,
            look: saved,
          )
        assert list.length(opening) == 7 as "one value for every label"
        assert drawn(opening) == drawn(saved)
      })
    })
  })
}
