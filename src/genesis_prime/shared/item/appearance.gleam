//// A character's body as the client builds it from its look, and the bone
//// values a race and sex carry. A look is the customisation labels with their
//// values that a create request sends (opcode.0x25b); the client turns them
//// into one item display for each body slot of its model, and the server sends
//// the same displays in the character list (0x0117's body visuals), so the
//// select screen shows the model the create screen showed.
////
//// - **The rows a look can use.** Of CharacterCustomization, a row is indexed
////   when its flags have bit 2 set and bit 1 clear (BuildCustomizationIndex
////   0x14001d450); a row whose flags also have bit 4 is a slider's and is not
////   filed. A row is filed under the faction of its first label that names one
////   (CharacterCustomizationLabel's faction2Id), else 0, and a character of
////   a faction has the rows of faction 0 and of its own, for its race and sex.
//// - **The look as the client holds it.** Every label the candidate rows use
////   starts at its lowest value, and each label of the character's look then
////   replaces that, when the label is faction 0's or the character's faction
////   and a candidate row holds the label at that value (ResetLook 0x140030e30,
////   SetLookLabel 0x1400310b0).
//// - **A slot's rows.** The rows a slot may show are its label-free rows, which
////   are the defaults, and the rows whose labels, each with a value other than
////   0, all have that value in the look, with at least one of the row's labels
////   one the look applies. Each slot shows the row with the most positions that
////   hold both a label and a value other than 0, and on a tie the earliest
////   record (PickCustomizationDisplays 0x140031c90, vector.0x140031c90). The
////   client's output has a display of 0 for a slot whose rows were all taken
////   out; a slot with no row at all is left out here.
//// - **Once for each load.** The tables' load builds the `Index` once
////   (`derivation`): the faction of each label and the indexed rows of each
////   race and sex, each with the faction it is filed under. Every character
////   list and every world entry takes the bodies from it with `index`.
//// - **The bones.** A create request carries one 32-bit float for each part
////   the race and sex's CustomizationParameterMap rows set in their
////   CustomizationParameter row (opcode.0x25b.counts).
//// - **The rows the load requires** (`requirements`): every
////   CustomizationParameterMap row's parameter, and the labels of every
////   CharacterCustomization row the index files, each have their row, so a
////   lookup of one never finds none.

import genesis_prime/data/message/float32
import genesis_prime/data/message/item_visual.{type ItemVisual, ItemVisual}
import genesis_prime/data/table/character_customization.{
  type CharacterCustomization,
}
import genesis_prime/data/table/character_customization_label.{
  type CharacterCustomizationLabel,
}
import genesis_prime/data/table/customization_parameter
import genesis_prime/data/table/customization_parameter_map
import genesis_prime/data/table/id.{
  type CharacterCustomizationLabelId, type Faction2Id, type ItemSlotId,
  type RaceId, CharacterCustomizationLabelId, Faction2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{
  type Character, type LookEntry, LookEntry,
}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set

/// What the body visuals read of the client's tables, read once for a list of
/// characters: the faction of each label, and the rows the client's index
/// holds for each race and sex, each with the faction it is filed under.
pub opaque type Index {
  Index(
    label_factions: Dict(CharacterCustomizationLabelId, Faction2Id),
    rows: Dict(#(RaceId, Int), List(Filed)),
  )
}

/// A row of CharacterCustomization with the faction it is filed under.
type Filed {
  Filed(faction: Faction2Id, row: CharacterCustomization)
}

/// The index of the client's tables, which their load built
/// (`derivation`). Stops the caller for tables loaded without it.
pub fn index(tables tables: table_store.Tables) -> Index {
  table_store.derived(tables:, key: index_key)
}

/// The key of the index in the tables' store.
const index_key: table_store.DerivedKey(Index) =
  table_store.DerivedKey("AppearanceIndex")

/// The index as a value the tables' load builds once, under the tables' key,
/// from the rows of CharacterCustomization and CharacterCustomizationLabel.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: index_key, build: fn(tables) {
    Ok(index_from_rows(
      rows: character_customization.all(tables),
      labels: character_customization_label.all(tables),
    ))
  })
}

/// The index of the given rows of CharacterCustomization, in record order,
/// and the given rows of CharacterCustomizationLabel.
pub fn index_from_rows(
  rows rows: List(CharacterCustomization),
  labels labels: List(CharacterCustomizationLabel),
) -> Index {
  let label_factions =
    list.map(labels, fn(label) {
      #(
        character_customization_label.id(label),
        character_customization_label.faction2_id(label),
      )
    })
    |> dict.from_list
  let filed =
    list.filter(rows, is_indexed)
    |> list.fold(dict.new(), fn(filed, row) {
      dict.upsert(
        filed,
        #(character_customization.race_id(row), row.gender),
        fn(found) {
          [
            Filed(faction: row_faction(row, label_factions), row:),
            ..option.unwrap(found, [])
          ]
        },
      )
    })
    |> dict.map_values(fn(_race_and_sex, rows) { list.reverse(rows) })
  Index(label_factions:, rows: filed)
}

/// Why a (label, value) of a look is no entry the client's create screen could
/// hold.
pub type LookFault {
  /// The label has no CharacterCustomizationLabel row of faction 0 or the
  /// look's faction.
  LabelNotAllowed(label: CharacterCustomizationLabelId)
  /// No row of the index holds the label at the value for the race, sex and
  /// faction.
  ValueNotHeld(label: CharacterCustomizationLabelId, value: Int)
}

/// The first fault in a look for the race, sex and faction, against the
/// index: a label with no row of CharacterCustomizationLabel for the faction
/// (SetLookLabel 0x1400310b0), or a value no row of the race, sex and faction
/// holds for the label (SetLookValue 0x14002ec40). The rows are those
/// `body_visuals` draws from, so the create check and the body the world
/// shows read the table once, one way.
pub fn check_look(
  index index: Index,
  race_id race_id: RaceId,
  sex sex: Int,
  faction_id faction_id: Int,
  look look: List(LookEntry),
) -> Result(Nil, LookFault) {
  let faction = Faction2Id(faction_id)
  let held = held_values(candidate_rows(index:, race_id:, sex:, faction:))
  list.try_each(look, fn(entry) {
    case
      label_allowed(
        label: entry.label,
        label_factions: index.label_factions,
        faction:,
      )
    {
      False -> Error(LabelNotAllowed(label: entry.label))
      True ->
        case list.contains(held_for(held, entry.label), entry.value) {
          True -> Ok(Nil)
          False -> Error(ValueNotHeld(label: entry.label, value: entry.value))
        }
    }
  })
}

/// The rows a character of the race, sex and faction may use: the index's rows
/// for the race and sex that are filed under faction 0 or the faction.
fn candidate_rows(
  index index: Index,
  race_id race_id: RaceId,
  sex sex: Int,
  faction faction: Faction2Id,
) -> List(CharacterCustomization) {
  dict.get(index.rows, #(race_id, sex))
  |> result.unwrap([])
  |> list.filter(fn(filed) {
    faction_allows(faction:, row_faction: filed.faction)
  })
  |> list.map(fn(filed) { filed.row })
}

/// The values the candidate rows hold for a label, none when no row uses it.
fn held_for(
  held: Dict(CharacterCustomizationLabelId, List(Int)),
  label: CharacterCustomizationLabelId,
) -> List(Int) {
  dict.get(held, label) |> result.unwrap([])
}

/// The body visuals of a character's look, one for each slot a row shows, in
/// slot order, for the race and sex and faction.
pub fn body_visuals(
  index index: Index,
  race_id race_id: RaceId,
  sex sex: Int,
  faction_id faction_id: Int,
  look look: List(LookEntry),
) -> List(ItemVisual) {
  let faction = Faction2Id(faction_id)
  let label_factions = index.label_factions
  let candidates = candidate_rows(index:, race_id:, sex:, faction:)
  let held = held_values(candidates)
  let current =
    list.fold(look, lowest_values(held), fn(current, entry) {
      case
        label_allowed(label: entry.label, label_factions:, faction:)
        && list.contains(held_for(held, entry.label), entry.value)
      {
        True -> dict.insert(current, entry.label, entry.value)
        False -> current
      }
    })
  list.fold(candidates, dict.new(), fn(winners, row) {
    case shows(row:, current:, label_factions:, faction:) {
      False -> winners
      True ->
        dict.upsert(winners, character_customization.item_slot_id(row), winner(
          _,
          row,
        ))
    }
  })
  |> dict.to_list
  |> list.sort(fn(first, second) { slot_order(first.0, second.0) })
  |> list.map(fn(slot_and_row) {
    let #(slot, row) = slot_and_row
    ItemVisual(
      slot: slot.value,
      display_id: row.item_display_id,
      item_color_set_id: 0,
      dye: 0,
    )
  })
}

/// The look the client's stylist window opens with for a character of this stored look: every
/// label of the race, sex and faction's index in increasing order, with its value. The client
/// keeps no look, so it rebuilds one from the displays on the model (InitActorCustomization
/// 0x14002e510, RebuildLookFromDisplays 0x1400314d0): the display of each slot of the index's
/// rows, 0 for none, gives a vote to each label value of every indexed row of the race and sex
/// that shows that display and whose labels are all the index's. The most votes wins and the
/// lowest value wins a tie; a label with no vote, or whose winner the faction cannot set, stays
/// at its lowest value.
pub fn opening_look(
  index index: Index,
  race_id race_id: RaceId,
  sex sex: Int,
  faction_id faction_id: Int,
  look look: List(LookEntry),
) -> List(LookEntry) {
  let faction = Faction2Id(faction_id)
  let candidates = candidate_rows(index:, race_id:, sex:, faction:)
  let held = held_values(candidates)
  let drawn =
    body_visuals(index:, race_id:, sex:, faction_id:, look:)
    |> list.map(fn(visual) { #(visual.slot, visual.display_id) })
    |> dict.from_list
  let displays =
    list.map(candidates, fn(row) { character_customization.item_slot_id(row) })
    |> list.unique
    |> list.map(fn(slot) { dict.get(drawn, slot.value) |> result.unwrap(0) })
  let voting =
    dict.get(index.rows, #(race_id, sex))
    |> result.unwrap([])
    |> list.filter(fn(filed) {
      list.all(labelled(filed.row), fn(pair) { dict.has_key(held, pair.0) })
    })
    |> list.group(fn(filed) { filed.row.item_display_id })
  let votes =
    list.flat_map(displays, fn(display) {
      dict.get(voting, display) |> result.unwrap([])
    })
    |> list.flat_map(fn(filed) { labelled(filed.row) })
    |> list.fold(dict.new(), fn(votes, pair) {
      dict.upsert(votes, pair, fn(count) { option.unwrap(count, 0) + 1 })
    })
  let count = fn(label, value) {
    dict.get(votes, #(label, value)) |> result.unwrap(0)
  }
  dict.to_list(lowest_values(held))
  |> list.sort(fn(first, second) {
    int.compare({ first.0 }.value, { second.0 }.value)
  })
  |> list.map(fn(entry) {
    let #(label, lowest) = entry
    let values = held_for(held, label)
    let winner =
      list.sort(values, int.compare)
      |> list.fold(lowest, fn(winner, value) {
        case count(label, value) > count(label, winner) {
          True -> value
          False -> winner
        }
      })
    case label_allowed(label:, label_factions: index.label_factions, faction:) {
      True -> LookEntry(label:, value: winner)
      False -> LookEntry(label:, value: lowest)
    }
  })
}

/// Why bone values are not the race and sex's.
pub type BoneFault {
  WrongBoneCount(expected: Int, got: Int)
  /// A NaN or an infinity, which the real client's bone export never writes.
  BoneNotFinite
}

/// Checks that bone values, each a float's 32 bits, are as many as the race and sex has
/// (`bone_count`) and each a finite float.
pub fn check_bones(
  tables tables: table_store.Tables,
  race_id race_id: RaceId,
  sex sex: Int,
  bones bones: List(Int),
) -> Result(Nil, BoneFault) {
  let expected = bone_count(tables:, race_id:, sex:)
  let got = list.length(bones)
  use <- bool.guard(got != expected, Error(WrongBoneCount(expected:, got:)))
  use <- bool.guard(list.any(bones, is_not_finite), Error(BoneNotFinite))
  Ok(Nil)
}

/// Whether a 32-bit float's bits are a NaN or an infinity.
fn is_not_finite(bits: Int) -> Bool {
  float32.bits(number: bits) |> result.try(float32.value) |> result.is_error
}

/// The body visuals of a stored character's look: `body_visuals` for its race,
/// sex, faction and look.
pub fn character_body_visuals(
  index index: Index,
  character character: Character,
) -> List(ItemVisual) {
  body_visuals(
    index:,
    race_id: character.race_id,
    sex: character.gender,
    faction_id: character.faction_id,
    look: character.look,
  )
}

/// The row a slot shows once `row` is considered: the row already found,
/// unless `row` has strictly more pairs, so the earliest row wins a tie.
fn winner(
  found: Option(CharacterCustomization),
  row: CharacterCustomization,
) -> CharacterCustomization {
  case found {
    None -> row
    Some(held) ->
      case score(row) > score(held) {
        True -> row
        False -> held
      }
  }
}

fn slot_order(first: ItemSlotId, second: ItemSlotId) -> order.Order {
  int.compare(first.value, second.value)
}

/// One bone value of the list a race and sex has: the slider (CustomizationParameter id) that
/// sets it, and whether it is the one of the slider's values the client reads the slider back
/// from.
pub type Bone {
  Bone(slider: Int, read: Bool)
}

/// The bone values a create request and a new look carry for the race and sex, in order
/// (`opcode.0x25b.counts`): for each CustomizationParameterMap row of them, the parts its
/// CustomizationParameter row sets (scale, rotation and position on each of three axes, each 0
/// or 1 in the table), by dataOrder and then as the table lists them. The first of a slider's
/// in the table's own order is the one read back (ReadBoneSliders 0x1401e3710). The load
/// requires each of those rows (`requirements`).
pub fn bone_list(
  tables tables: table_store.Tables,
  race_id race_id: RaceId,
  sex sex: Int,
) -> List(Bone) {
  let #(_, bones) =
    customization_parameter_map.all(tables)
    |> list.filter(fn(map) {
      customization_parameter_map.race_id(map) == race_id
      && map.gender_enum == sex
    })
    |> list.flat_map(fn(map) {
      let assert Ok(parameter) =
        customization_parameter.get(
          tables:,
          id: customization_parameter_map.customization_parameter_id(map),
        )
        as "the load requires the CustomizationParameter row of every CustomizationParameterMap row"
      list.repeat(map, parts_set(parameter))
    })
    |> list.map_fold(set.new(), fn(sliders, map) {
      let slider = map.customization_parameter_id
      #(
        set.insert(sliders, slider),
        #(map.data_order, Bone(slider:, read: !set.contains(sliders, slider))),
      )
    })
  list.sort(bones, fn(first, second) { int.compare(first.0, second.0) })
  |> list.map(fn(bone) { bone.1 })
}

/// The number of bone values of the race and sex.
pub fn bone_count(
  tables tables: table_store.Tables,
  race_id race_id: RaceId,
  sex sex: Int,
) -> Int {
  list.length(bone_list(tables:, race_id:, sex:))
}

/// The race, the sex, the face (label 1's value) and the slider whose lower limit on that face's
/// model is no change at all (`model.m3.bone_limits`), so the client reads each value above 0
/// back as 0. The limits are in the client's model files, which the server does not load; of its
/// 121 head models these two have such a slider.
const sliders_read_as_none = [#(4, 1, 3, 1), #(12, 0, 9, 6)]

/// The face's label for every body but a human's.
const face_label = 1

/// The bone values the client's stylist window opens with for a character of these saved values,
/// whose window opens with the look `opening` (`opening_look`). The window makes them from the
/// sliders it reads off the model (0x1404f69b0), so they are the saved ones but for a slider the
/// face loses (`sliders_read_as_none`), and all 0 when as many are not saved as the body has
/// (ImportBoneValues 0x1401e2b30). A value that is not the one its slider is read from may
/// differ from the client's by the rounding of the model's limits.
pub fn opening_bones(
  list bone_list: List(Bone),
  race_id race_id: RaceId,
  sex sex: Int,
  opening opening: List(LookEntry),
  saved saved: List(Int),
) -> List(Int) {
  use <- bool.lazy_guard(list.length(saved) != list.length(bone_list), fn() {
    list.map(bone_list, fn(_) { 0 })
  })
  let bones = list.zip(bone_list, saved)
  let lost =
    list.filter_map(bones, fn(bone) {
      let #(Bone(slider:, read:), bits) = bone
      let on_this_face =
        list.any(sliders_read_as_none, fn(row) {
          row.0 == race_id.value
          && row.1 == sex
          && row.3 == slider
          && list.contains(
            opening,
            LookEntry(
              label: CharacterCustomizationLabelId(face_label),
              value: row.2,
            ),
          )
        })
      // The top bit of a float is set below 0.
      case read && on_this_face && bits < 0x80000000 {
        True -> Ok(slider)
        False -> Error(Nil)
      }
    })
  list.map(bones, fn(bone) {
    case list.contains(lost, { bone.0 }.slider) {
      True -> 0
      False -> bone.1
    }
  })
}

/// The load's checks that the rows the appearance follows exist, so a client
/// without them fails the server's start: the CustomizationParameter row of
/// every CustomizationParameterMap row, and the CharacterCustomizationLabel
/// row of each label (first and second) of every CharacterCustomization row
/// the index files, where a label of 0 is none.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "CustomizationParameterMap",
      column: "customizationParameterId",
      to_table: "CustomizationParameter",
      missing: fn(tables) {
        customization_parameter_map.all(tables)
        |> list.map(customization_parameter_map.customization_parameter_id)
        |> list.filter(fn(parameter_id) {
          result.is_error(customization_parameter.get(tables:, id: parameter_id))
        })
        |> list.map(fn(parameter_id) { parameter_id.value })
      },
    ),
    label_requirement(
      column: "characterCustomizationLabelId00",
      label_of: character_customization.character_customization_label_id00,
    ),
    label_requirement(
      column: "characterCustomizationLabelId01",
      label_of: character_customization.character_customization_label_id01,
    ),
  ]
}

fn label_requirement(
  column column: String,
  label_of label_of: fn(CharacterCustomization) -> CharacterCustomizationLabelId,
) -> table_store.Requirement {
  table_store.Requirement(
    from_table: "CharacterCustomization",
    column:,
    to_table: "CharacterCustomizationLabel",
    missing: fn(tables) {
      character_customization.all(tables)
      |> list.filter(is_indexed)
      |> list.map(label_of)
      |> list.filter(fn(label) { label != CharacterCustomizationLabelId(0) })
      |> list.filter(fn(label) {
        result.is_error(character_customization_label.get(tables:, id: label))
      })
      |> list.map(fn(label) { label.value })
    },
  )
}

fn parts_set(parameter: customization_parameter.CustomizationParameter) -> Int {
  [
    parameter.scl_x,
    parameter.scl_y,
    parameter.scl_z,
    parameter.rot_x,
    parameter.rot_y,
    parameter.rot_z,
    parameter.pos_x,
    parameter.pos_y,
    parameter.pos_z,
  ]
  |> list.count(fn(part) { part != 0 })
}

/// Whether the index holds the row: flags bit 2 set, bit 1 clear, and bit 4
/// clear, which marks a slider's row (BuildCustomizationIndex 0x14001d450).
fn is_indexed(row: CharacterCustomization) -> Bool {
  int.bitwise_and(row.flags, 2) != 0
  && int.bitwise_and(row.flags, 1) == 0
  && int.bitwise_and(row.flags, 4) == 0
}

/// The faction a row is filed under: the faction of its first label that names
/// one, else 0.
fn row_faction(
  row: CharacterCustomization,
  label_factions: Dict(CharacterCustomizationLabelId, Faction2Id),
) -> Faction2Id {
  labelled(row)
  |> list.filter_map(fn(pair) {
    case dict.get(label_factions, pair.0) {
      Ok(faction) if faction != Faction2Id(0) -> Ok(faction)
      Ok(_) | Error(Nil) -> Error(Nil)
    }
  })
  |> list.first
  |> result.unwrap(Faction2Id(0))
}

fn faction_allows(
  faction faction: Faction2Id,
  row_faction row_faction: Faction2Id,
) -> Bool {
  row_faction == Faction2Id(0) || row_faction == faction
}

/// Whether the label may be set for the faction: the label has a row of
/// CharacterCustomizationLabel with faction 0 or the faction (SetLookLabel
/// 0x1400310b0).
fn label_allowed(
  label label: CharacterCustomizationLabelId,
  label_factions label_factions: Dict(CharacterCustomizationLabelId, Faction2Id),
  faction faction: Faction2Id,
) -> Bool {
  case dict.get(label_factions, label) {
    Ok(label_faction) -> faction_allows(faction:, row_faction: label_faction)
    Error(Nil) -> False
  }
}

/// The (label, value) pairs of a row that have a label; the table's label 0
/// is none.
fn labelled(
  row: CharacterCustomization,
) -> List(#(CharacterCustomizationLabelId, Int)) {
  [
    #(
      character_customization.character_customization_label_id00(row),
      row.value00,
    ),
    #(
      character_customization.character_customization_label_id01(row),
      row.value01,
    ),
  ]
  |> list.filter(fn(pair) { pair.0 != CharacterCustomizationLabelId(0) })
}

/// The values the candidate rows hold for each label they use.
fn held_values(
  candidates: List(CharacterCustomization),
) -> Dict(CharacterCustomizationLabelId, List(Int)) {
  list.flat_map(candidates, labelled)
  |> list.fold(dict.new(), fn(held, pair) {
    dict.upsert(held, pair.0, fn(values) {
      [pair.1, ..option.unwrap(values, [])]
    })
  })
}

/// Each label at the lowest value a candidate row holds for it
/// (ResetLook 0x140030e30).
fn lowest_values(
  held: Dict(CharacterCustomizationLabelId, List(Int)),
) -> Dict(CharacterCustomizationLabelId, Int) {
  dict.to_list(held)
  |> list.filter_map(fn(entry) {
    list.reduce(entry.1, int.min)
    |> result.map(fn(lowest) { #(entry.0, lowest) })
  })
  |> dict.from_list
}

/// Whether the row is among a slot's rows for the look: a row with no label
/// always is; any other is when each of its labels at a value other than 0 has
/// that value in the look, and one of its labels is one the look applies.
fn shows(
  row row: CharacterCustomization,
  current current: Dict(CharacterCustomizationLabelId, Int),
  label_factions label_factions: Dict(CharacterCustomizationLabelId, Faction2Id),
  faction faction: Faction2Id,
) -> Bool {
  case labelled(row) {
    [] -> True
    pairs ->
      list.all(pairs, fn(pair) {
        pair.1 == 0 || dict.get(current, pair.0) == Ok(pair.1)
      })
      && list.any(pairs, fn(pair) {
        label_allowed(label: pair.0, label_factions:, faction:)
        && dict.get(current, pair.0) == Ok(pair.1)
      })
  }
}

/// How many positions of the row hold both a label and a value other than 0;
/// the row with the most wins its slot.
fn score(row: CharacterCustomization) -> Int {
  list.count(labelled(row), fn(pair) { pair.1 != 0 })
}
