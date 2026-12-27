//// The start a join builds for its unit (part 10a; the Design's D1, S2): everything the
//// unit starts from beside the map's answer, built from the character's rows and the tables
//// alone, so the map can start the unit at its own `Join`. Layer: the pure world entry rule, no
//// process. Expected values come from the rows the store holds for the character (its items,
//// place, identity), the tables the gear reads (`gear.of_items`), the saved action slots (none:
//// no bars held), the quest rows (`quest_support.view_of`), and the join the character names
//// (a play's number, or what the earlier stay left: `Joining.previous`).

import character/ability/limited_action_set_support
import character/world_entry_support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/character
import genesis_prime/character/world_entry
import genesis_prime/data/table/loader/store as store_tables
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/item/gear
import genesis_prime/shared/player/character_address.{CharacterAddress}
import genesis_prime/shared/unit/copy
import genesis_prime/unit/start.{ArrivesFromPlay, ArrivesFromWorld, Identity}
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import support/character_tables
import support/place_support
import support/quest_support
import tools/owned_test

fn origin() -> world_entry.Origin {
  world_entry.Origin(
    play: 3,
    move_seq: 7,
    report_seq: 3,
    unrelayed_logged: set.from_list([4]),
    sprint_setting: 0,
    charges: ability_charges.new(),
    camping: True,
    seed: <<1, 2, 3>>,
    stay: 1,
    ordinal: 1,
    stamp: world_entry_support.now(),
  )
}

pub fn a_start_built_at_the_join_holds_each_field_the_rows_and_tables_give_test() -> Nil {
  use <- owned_test.run(20_000)
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 4, faction: 166, level: 1)
  let items = world_entry_support.novice_items(character:)
  let quests = [quest_support.accepted(quest_id: 1823, progress: [0])]
  // A play from character select.
  let #(_, loaded) =
    world_entry_support.loaded_holding(
      tables:,
      character:,
      items:,
      saved_experience: None,
      quests:,
    )
  let assert world_entry.Join(state: joining, ..) = loaded
    as "the store holds the character, its place and its level's row"
  let assert Ok(start) =
    world_entry.start_at_join(state: joining, tables:, origin: origin())
  assert start.character == CharacterAddress(play: 3)
    as "a play's character is named by the play the link numbered"
  assert start.identity
    == Identity(
      race_id: character.race_id,
      class_id: character.class_id,
      faction_id: character.faction_id,
      gender: character.gender,
    )
    as "the identity is the character row's"
  assert start.arrival == ArrivesFromPlay
    as "a play arrives from character select"
  assert Some(start.place) == character.place
    as "it enters at the place the row saved"
  assert start.saved_health == None as "the store holds no saved health"
  assert !start.moving as "a play is not moving"
  assert !start.camping
    as "a play starts with no camp, whatever the last play left"
  assert start.hidden == set.new() as "no visibility row hides the character"
  assert start.bars.held_tiers == [] && start.bars.held_amps == []
    as "no saved action slot holds a tier or an AMP"
  assert list.map(start.bars.bar, fn(slot) {
      option.map(slot, fn(base) { base.value }) |> option.unwrap(0)
    })
    == limited_action_set_support.own_bar(class_id: character.class_id.value)
    as "no saved action slot leaves the class's own bar in the active set"
  assert start.quests.view == quest_support.view_of(rows: quests)
    as "the quests as the store loaded them: the login's settle comes with Begin"
  assert start.quests.held_buttons == set.new()
    as "the client holds no button before the login tells it"
  assert start.items == items as "the items are the rows'"
  assert start.gear == gear.of_items(tables:, items:, level: character.level)
    as "the gear is what the worn items give"
  assert start.path == character.path as "the path is the character row's"
  assert start.revisions
    == copy.Revisions(
      bars: 0,
      level: 0,
      quests: 0,
      items: 0,
      gear: 0,
      path: 0,
      title: 0,
      guild: 0,
      tradeskills: 0,
      group: 0,
    )
    as "a play starts every revision at 0"
  assert #(
      start.move_seq,
      start.report_seq,
      start.unrelayed_logged,
      start.sprint_setting,
    )
    == #(7, 3, set.from_list([4]), 0)
    as "the counters of the connection's life and the move speed setting its client chose are the origin's"
  assert start.seed == <<1, 2, 3>>
    as "the base seed is the origin's, not derived here"
  // A join from inside the world (the Holocrypt, a departures landing, a `!go`): the character
  // keeps what the earlier stay left, the unit comes moving and at the saved health.
  let played = world_entry_support.a_character()
  let there =
    place_support.at(
      world_id: 426,
      world_zone_id: 648,
      x: 4098.0,
      y: -665.0,
      z: -5165.0,
    )
  let assert Ok(#(rejoining, _)) =
    world_entry.rejoining(
      character: played,
      moving: True,
      place: there,
      health: Some(40),
      told: Some("moved"),
      connection: ConnectionId(1),
      tables:,
      visibility: dict.new(),
      origin: origin(),
    )
    as "the character entered this world once, so the tables hold the rows its unit starts from"
  let assert Ok(start) =
    world_entry.start_at_join(state: rejoining, tables:, origin: origin())
  assert start.character == played.address
    as "a join from inside the world keeps the earlier stay's character address"
  assert start.arrival == ArrivesFromWorld
  assert start.place == there
  assert start.saved_health == Some(40)
  assert start.moving as "the client's moves had the player moving"
  assert start.camping as "a camp that ran on the last map runs on"
  assert start.revisions == played.barrier.sent
    as "the revisions the character last sent, so a copy sent to the earlier unit is stale"
  assert start.items == played.items
  assert start.identity.class_id == played.loaded.class_id
  Nil
}

/// A Spellslinger of level 15 (6 ability points) that saved Quick Draw at tier 2 in set 0
/// (the tiers `world_entry_loadout_test` holds valid for that level).
fn saved_bars() -> world_entry.Loaded {
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 7, faction: 166, level: 15)
  world_entry_support.loaded_with_action_sets(
    tables:,
    character:,
    action_sets: limited_action_set_support.with_rows(
      slots: [],
      tiers: [#(0, 27_638, 2)],
      amps: [],
    ),
    unset: [],
  ).1
}

pub fn the_entry_builds_the_start_at_the_join_for_a_character_with_saved_bars_as_the_character_side_judges_them_test() -> Nil {
  use <- owned_test.run(20_000)
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 7, faction: 166, level: 15)
  let assert world_entry.Join(state: joining, ..) = saved_bars()
    as "the store's rows for the character pass the table's checks"
  let assert Ok(start) =
    world_entry.start_at_join(state: joining, tables:, origin: origin())
  let assert world_entry.InTheWorld(character: held, start: joined_start, ..) =
    world_entry_support.joined_state(
      state: joining,
      tables:,
      character:,
      place: world_entry_support.join_place(),
      now: world_entry_support.now(),
    )
    as "the map's answer puts the character in the world"
  assert start.bars.held_tiers != []
    as "the saved tier above 1 is a bar the unit starts with"
  assert start.bars
    == limited_action_set.held_bars(
      saved: held.action_sets,
      class_bar: limited_action_set_support.class_abilities_of(
        tables:,
        class_id: character.class_id.value,
      ),
    )
    as "the start at the join holds the bars the character side judged and kept at the answer"
  assert start.bars == joined_start.bars
    as "the start the answer carries is the start at the join"
  // A saved row outside the table's checks (set 4) is judged by the same function before the
  // join is asked, so no start of it is built: the load's fault names the row.
  let assert world_entry.Fault(text:) =
    world_entry_support.loaded_with_action_sets(
      tables:,
      character:,
      action_sets: limited_action_set_support.with_rows(
        slots: [
          store.ActionSlotRow(
            action_set: 4,
            slot: 0,
            spell4_base_id: Some(27_638),
          ),
        ],
        tiers: [],
        amps: [],
      ),
      unset: [],
    ).1
    as "a saved row outside the table's checks ends the entry at the load"
  assert string.contains(text, "set 4") && string.contains(text, "slot 0")
    as "the fault names the row"
}

pub fn the_entry_builds_the_start_at_the_join_and_the_block_at_the_answer_test() -> Nil {
  use <- owned_test.run(20_000)
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 4, faction: 166, level: 1)
  let items = world_entry_support.novice_items(character:)
  let #(_, loaded) =
    world_entry_support.loaded_holding(
      tables:,
      character:,
      items:,
      saved_experience: None,
      quests: [quest_support.accepted(quest_id: 1823, progress: [0])],
    )
  let assert world_entry.Join(state: joining, ..) = loaded
    as "the store holds the character, its place and its level's row"
  let assert Ok(start) =
    world_entry.start_at_join(
      state: joining,
      tables:,
      origin: world_entry_support.origin(),
    )
  // Two answers of the map, a later time and another address each: the start is the one built
  // at the join, with no field of it taken from the answer or the time of the answer, and
  // the block is the answer's, written for the unit the map gave.
  let answered = fn(address, filetime_after) {
    let now = world_entry_support.now()
    let assert world_entry.InTheWorld(start: carried, block:, ..) =
      world_entry_support.joined_state_at(
        state: joining,
        tables:,
        character:,
        place: world_entry_support.join_place(),
        now: step.Now(..now, filetime: now.filetime + filetime_after),
        address:,
      )
      as "the map's answer puts the character in the world"
    #(carried, block)
  }
  let #(first_start, first_block) = answered(1, 0)
  let #(second_start, second_block) = answered(2, 600_000_000_000)
  assert first_start == start && second_start == start
    as "the start the answer carries is the start at the join, whatever the answer's address and time"
  assert first_block != [] && second_block != []
    as "the character's block is built at the answer, whose frames the unit writes between its 0x19B and its 0x636"
  Nil
}

pub fn a_map_rejoin_keeps_the_saved_title_test() -> Nil {
  use <- owned_test.run(20_000)
  let tables = character_tables.shared()
  // The character saved title 6 in its earlier stay (`loaded.shown_title_id` holds it once the
  // store answered), and a move to another map asks the new map to join the same character.
  let played = world_entry_support.a_character()
  let titled =
    character.State(
      ..played,
      loaded: store.Character(..played.loaded, shown_title_id: 6),
    )
  let there =
    place_support.at(
      world_id: 426,
      world_zone_id: 648,
      x: 4098.0,
      y: -665.0,
      z: -5165.0,
    )
  let assert Ok(#(_, effects)) =
    world_entry.rejoining(
      character: titled,
      moving: False,
      place: there,
      health: None,
      told: None,
      connection: ConnectionId(1),
      tables:,
      visibility: dict.new(),
      origin: origin(),
    )
    as "the character entered this world once, so the tables hold the rows its unit starts from"
  let joins =
    list.filter_map(effects, fn(effect) {
      case effect {
        world_entry.AskMap(message: map_message.Join(character:, ..), ..) ->
          Ok(character.shown_title_id)
        _ -> Error(Nil)
      }
    })
  assert joins == [6]
    as "the map is asked to create the unit of the character with its saved title, so the new map's 0x262 carries it"
  let assert Ok(#(_, effects)) =
    world_entry.rejoining(
      character: played,
      moving: False,
      place: there,
      health: None,
      told: None,
      connection: ConnectionId(1),
      tables:,
      visibility: dict.new(),
      origin: origin(),
    )
  assert list.any(effects, fn(effect) {
    case effect {
      world_entry.AskMap(message: map_message.Join(character:, ..), ..) ->
        character.shown_title_id == 0
      _ -> False
    }
  })
    as "a character that saved no title joins with none"
}

/// The play of a Spellslinger whose account holds the entries 101 and 7, at its join.
fn joining_with_entries() -> #(
  world_entry.State,
  store.Character,
  store_tables.Tables,
) {
  let tables = character_tables.shared()
  let saved = world_entry_support.character(class: 4, faction: 166, level: 1)
  let #(_, loaded) =
    world_entry_support.loaded_unlocking(
      tables:,
      character: saved,
      items: world_entry_support.novice_items(character: saved),
      generic_unlocks: [101, 7],
    )
  let assert world_entry.Join(state: holding, ..) = loaded
    as "the store holds the character, its place and its level's row"
  #(holding, saved, tables)
}

// The unit decides a dye-gated spell by the entries its start holds, so each start of a unit
// carries the account's GenericUnlockEntry ids the character holds.
pub fn a_plays_start_carries_the_accounts_generic_unlocks_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(holding, _, tables) = joining_with_entries()
  let assert Ok(start) =
    world_entry.start_at_join(state: holding, tables:, origin: origin())
  assert start.generic_unlocks == set.from_list([7, 101])
    as "a play's start carries the entries the store held"
}

pub fn the_maps_answer_carries_the_accounts_generic_unlocks_in_its_start_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(holding, saved, tables) = joining_with_entries()
  let assert world_entry.InTheWorld(start: carried, ..) =
    world_entry_support.joined_state_at(
      state: holding,
      tables:,
      character: saved,
      place: world_entry_support.join_place(),
      now: world_entry_support.now(),
      address: 1,
    )
    as "the map's answer puts the character in the world"
  assert carried.generic_unlocks == set.from_list([7, 101])
    as "the start the answer carries holds the entries the store held"
}

pub fn a_rejoin_starts_the_unit_with_the_entries_the_character_holds_test() -> Nil {
  use <- owned_test.run(20_000)
  let tables = character_tables.shared()
  let played =
    character.State(..world_entry_support.a_character(), generic_unlocks: [101])
  let assert Ok(#(rejoining, _)) =
    world_entry.rejoining(
      character: played,
      moving: True,
      place: place_support.at(
        world_id: 426,
        world_zone_id: 648,
        x: 4098.0,
        y: -665.0,
        z: -5165.0,
      ),
      health: None,
      told: None,
      connection: ConnectionId(1),
      tables:,
      visibility: dict.new(),
      origin: origin(),
    )
    as "the character entered this world once"
  let assert Ok(rejoined) =
    world_entry.start_at_join(state: rejoining, tables:, origin: origin())
  assert rejoined.generic_unlocks == set.from_list([101])
    as "a join from inside the world starts the unit with the entries the character holds"
}
