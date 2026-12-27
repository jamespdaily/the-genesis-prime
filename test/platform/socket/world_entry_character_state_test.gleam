//// What world entry sends in 0x025E, the player character's own state
//// (`genesis_prime/character/world_entry`, `genesis_prime/character/character_state`).
//// Expected values come from these places.
//// - `opcode.0x25e.entry_order`: 0x25E goes once, right after 0x19B (before it
////   the client's handler fails, "no player") and before the loadout, 0x6BC,
////   0x636, 0xF1 and 0x61.
//// - `opcode.0x25e.safe_body`: the experience is the least experience of the
////   character's level, the XpPerLevel row with the level's ID (`table_rows --
////   XpPerLevel 1 3`: levels 1 and 3 are 0 and 1710); the item proficiencies are
////   the class's `Class.startingItemProficiencies` (`table_rows -- Class 1 2 3
////   4 5 7`: Warrior 18, Engineer 66, Esper 262152, Medic 260, Stalker 1048580,
////   Spellslinger 4104); the costume index is -1, the input key set 3, the active
////   action set 0, and every other value is 0 or empty.
//// The tests of the real rows are skipped where the client's tables are not on
//// the machine; the others run on the planted rows, which hold the same values
//// (`character_tables_test`).

import character/world_entry_support
import genesis_prime/data/message/player_character_state.{
  type PlayerCharacterState,
}
import genesis_prime/data/message/reputation.{Reputation}
import genesis_prime/data/message/reputation_list.{ReputationList}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type Character, HeldCurrency, HeldMaterial, HeldReputation,
}
import gleam/bit_array
import gleam/int
import gleam/list
import support/character_tables
import support/client_tables
import tools/owned_test
import unit/cast/cast_support
import unitest

fn frames(
  tables tables: table_store.Tables,
  character character: Character,
) -> List(Frame) {
  let #(effects, _) = world_entry_support.entry(tables:, character:)
  world_entry_support.frames_of(effects:)
}

/// The one 0x25E among the frames, decoded.
fn state_of(frames frames: List(Frame)) -> PlayerCharacterState {
  let assert [frame] =
    list.filter(frames, fn(frame) {
      frame.message_id == player_character_state.message_id
    })
    as "opcode.0x25e.entry_order: the entry sends 0x25E once"
  let assert Ok(state) = player_character_state.decode(frame.body)
    as "0x25E decodes"
  state
}

const classes = [1, 2, 3, 4, 5, 7]

pub fn the_entry_writes_0x25e_once_right_after_0x19b_before_the_loadout_for_every_class_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(classes, fn(class) {
    let sent =
      cast_support.ids(frames: frames(
        tables: character_tables.shared(),
        character: world_entry_support.character(class:, faction: 166, level: 1),
      ))
    assert sent
      == [
        0x00AD,
        0x0262,
        0x019B,
        0x092C,
        0x0169,
        0x0188,
        0x025E,
        0x00AE,
        0x03BE,
        0x03A6,
        0x0507,
        0x035F,
        0x07D3,
        0x0252,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x0111,
        0x01A0,
        0x019D,
        0x019F,
        0x06BC,
        0x06B4,
        0x0636,
        0x00F1,
        0x0061,
      ]
      as {
        "opcode.0x25e.entry_order: class "
        <> int.to_string(class)
        <> " gets one 0x25E straight after 0x19B, which sets the player its handler needs, and before 0x6BC, 0x636, 0xF1 and 0x61"
      }
  })
}

pub fn the_experience_is_the_least_experience_of_the_saved_level_on_the_real_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  list.each([#(1, 0), #(3, 1710)], fn(level_and_experience) {
    let #(level, minimum) = level_and_experience
    let state =
      state_of(frames: frames(
        tables: client_tables.shared(),
        character: world_entry_support.character(class: 2, faction: 166, level:),
      ))
    assert state.experience == minimum
      as {
        "opcode.0x25e.safe_body, XpPerLevel row "
        <> int.to_string(level)
        <> ": minXpForLevel "
        <> int.to_string(minimum)
      }
  })
}

pub fn the_item_proficiencies_are_the_classs_starting_item_proficiencies_on_the_real_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  list.each(
    [
      #(1, 18),
      #(2, 66),
      #(3, 262_152),
      #(4, 260),
      #(5, 1_048_580),
      #(7, 4104),
    ],
    fn(class_and_mask) {
      let #(class, mask) = class_and_mask
      let state =
        state_of(frames: frames(
          tables: client_tables.shared(),
          character: world_entry_support.character(
            class:,
            faction: 166,
            level: 1,
          ),
        ))
      assert state.item_proficiencies == mask
        as {
          "opcode.0x25e.safe_body, Class row "
          <> int.to_string(class)
          <> ": startingItemProficiencies "
          <> int.to_string(mask)
        }
    },
  )
}

pub fn the_costume_key_set_and_action_set_are_the_clients_start_values_and_every_list_is_empty_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(classes, fn(class) {
    let state =
      state_of(frames: frames(
        tables: character_tables.shared(),
        character: world_entry_support.character(class:, faction: 166, level: 1),
      ))
    assert state.costume_index == 0xFFFFFFFF
      as "opcode.0x25e.safe_body: -1, the value the client starts with"
    assert state.input_key_set == 3
      as "opcode.0x25e.safe_body: 3, the client's start value"
    assert state.active_action_set == 0
      as "opcode.0x25e.safe_body: below 4; the entry's bar is set 0"
    assert state.held_items == []
      as "opcode.0x25e.safe_body: no items, the server sends them by 0x111"
    assert state.reputations == ReputationList(unread_1: 0, reputations: [])
      as "opcode.0x25e.safe_body: no reputations"
    assert state.pets == [] as "opcode.0x25e.safe_body: no pets"
    assert state.unlocked_amps == []
      as "opcode.0x25e.safe_body: no AMPs, and the client's list holds at most 54"
    assert state.character_entitlements == []
      as "opcode.0x25e.safe_body: no entitlements"
    assert state.currencies == <<0:size(960)>>
      as "opcode.0x25e: 15 amounts of 64 bits, all 0"
    assert state.supply_satchel_counts == <<0:size(8192)>>
      as "opcode.0x25e.safe_body: a 0 count is not copied"
    assert bit_array.byte_size(state.currencies) == 120
    assert state.money_trade_limit == 0
    assert state.rest_experience == 0
    assert state.elder_points == 0
    assert state.periodic_elder_points == 0
    assert state.bonus_amp_power == 0
    assert state.bonus_ability_tier_points == 0
    assert state.bind_point == 0
      as "opcode.0x25e: a character that never bound has no bind point"
    assert state.attribute_points == 0
    assert state.pvp_flag_time_left_ms == 0
    assert state.gear_score == 0
    assert state.is_pvp_server == 0
    assert state.matching_map_mask == 0
      as "opcode.0x25e.safe_body: every other value is 0"
  })
}

pub fn the_entry_sends_the_saved_bind_point_in_0x25e_test() -> Nil {
  use <- owned_test.run(60_000)
  let character =
    world_entry_support.character(class: 1, faction: 166, level: 1)
  list.each([#(0, 0), #(6, 6), #(25, 25), #(1000, 0)], fn(saved_and_sent) {
    let #(saved, sent) = saved_and_sent
    let #(effects, _) =
      world_entry_support.entry_with_bind_point(
        tables: character_tables.shared(),
        character:,
        bind_point_id: saved,
      )
    assert state_of(frames: world_entry_support.frames_of(effects:)).bind_point
      == sent
      as {
        "opcode.0x25e: a saved bind point "
        <> int.to_string(saved)
        <> " is sent as "
        <> int.to_string(sent)
        <> " (the BindPoint table has rows 6 and 25 and none for 1000)"
      }
  })
}

pub fn an_entry_writes_each_held_currency_in_its_types_slot_of_0x25e_test() -> Nil {
  use <- owned_test.run(60_000)
  let character =
    world_entry_support.character(class: 1, faction: 166, level: 1)
  let #(effects, _) =
    world_entry_support.entry_at(
      tables: character_tables.shared(),
      character:,
      items: world_entry_support.novice_items(character:),
      quests: [],
      currencies: [HeldCurrency(1, 933), HeldCurrency(3, 7)],
      reputations: [],
      now: world_entry_support.now(),
    )
  assert state_of(frames: world_entry_support.frames_of(effects:)).currencies
    == <<933:little-size(64), 0:size(64), 7:little-size(64), 0:size(768)>>
    as "opcode.0x25e: 15 amounts of 64 bits, little-endian, currency types 1 to 15 in order, credits (type 1) first"
}

pub fn world_entry_lists_each_saved_standing_test() -> Nil {
  use <- owned_test.run(60_000)
  let character =
    world_entry_support.character(class: 1, faction: 166, level: 1)
  let #(effects, _) =
    world_entry_support.entry_at(
      tables: character_tables.shared(),
      character:,
      items: world_entry_support.novice_items(character:),
      quests: [],
      currencies: [],
      reputations: [
        HeldReputation(faction2_id: 260, value: 200.5),
        HeldReputation(faction2_id: 609, value: -3.25),
      ],
      now: world_entry_support.now(),
    )
  // IEEE 754 single precision: 200.0 is 0x43480000 and 200.5 adds 0x8000 to it; -3.25 is
  // 0xC0500000.
  assert state_of(frames: world_entry_support.frames_of(effects:)).reputations
    == ReputationList(unread_1: 0, reputations: [
      Reputation(faction_id: 260, value: 0x43488000),
      Reputation(faction_id: 609, value: 0xC0500000),
    ])
    as "0x14008cee0 and 0x1403cab70: each saved standing is a Faction2 id of 14 bits and a float; a faction with no saved row is not listed"
}

/// The 16-bit little-endian count the 0x25E counts hold at the material's index
/// (`opcode.0x25e`: 512 values at game+0x148, read by 0x14008cee0, one per
/// TradeskillMaterial id).
fn count_at(counts counts: BitArray, material_id material_id: Int) -> Int {
  let assert Ok(<<count:size(16)-little>>) =
    bit_array.slice(counts, material_id * 2, 2)
    as "the counts hold 512 values of two bytes"
  count
}

pub fn world_entry_sends_each_saved_count_at_its_materials_index_test() -> Nil {
  use <- owned_test.run(60_000)
  let held = [
    HeldMaterial(material_id: 1, count: 7),
    HeldMaterial(material_id: 11, count: 250),
    HeldMaterial(material_id: 300, count: 65_535),
  ]
  let #(effects, _, _) =
    world_entry_support.entry_with_materials(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 1, faction: 166, level: 1),
      materials: held,
    )
  let state = state_of(frames: world_entry_support.frames_of(effects:))
  assert bit_array.byte_size(state.supply_satchel_counts) == 1024
    as "opcode.0x25e: 512 values of 16 bits"
  list.each(held, fn(material) {
    assert count_at(
        counts: state.supply_satchel_counts,
        material_id: material.material_id,
      )
      == material.count
      as "opcode.0x25e: the count of material N is value N, little-endian"
  })
  assert count_at(counts: state.supply_satchel_counts, material_id: 2) == 0
    as "opcode.0x25e: a material with no saved count sends 0"
  assert count_at(counts: state.supply_satchel_counts, material_id: 0) == 0
    as "opcode.0x25e: index 0 has no material row and sends 0"
}

pub fn a_character_with_no_saved_counts_sends_only_zeros_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(effects, _, _) =
    world_entry_support.entry_with_materials(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 1, faction: 166, level: 1),
      materials: [],
    )
  let state = state_of(frames: world_entry_support.frames_of(effects:))
  assert state.supply_satchel_counts == <<0:size(8192)>>
    as "opcode.0x25e.safe_body: no saved count sends all zeros"
  let #(effects, _, _) =
    world_entry_support.entry_with_materials(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 1, faction: 166, level: 1),
      materials: [HeldMaterial(material_id: 11, count: 1)],
    )
  let state = state_of(frames: world_entry_support.frames_of(effects:))
  assert state.supply_satchel_counts
    == <<0:size(176), 1:size(16)-little, 0:size(8000)>>
    as "opcode.0x25e: one saved count changes only its own two bytes, at byte 22"
}
