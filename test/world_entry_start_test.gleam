//// The start a join builds for its unit (part 10a of #1483; the Design's D1, S2): everything the
//// unit starts from beside the map's answer, built from the character's rows and the tables
//// alone, so the map can start the unit at its own `Join`. Layer: the pure world entry rule, no
//// process. Expected values come from the rows the store holds for the character (its items,
//// place, identity), the tables the gear reads (`gear.of_items`), the saved action slots (none:
//// no bars held), the quest rows (`quest_support.view_of`), and the join the character names
//// (a play's number, or what the earlier stay left: `Joining.previous`).

import character_tables
import genesis_prime/game/world_entry
import genesis_prime/shared/character_address.{CharacterAddress}
import genesis_prime/shared/copy
import genesis_prime/shared/gear
import genesis_prime/step.{ConnectionId}
import genesis_prime/unit/start.{ArrivesFromPlay, ArrivesFromWorld, Identity}
import gleam/dict
import gleam/option.{None, Some}
import gleam/set
import owned_test
import place_support
import quest_support
import world_entry_support

fn origin() -> world_entry.Origin {
  world_entry.Origin(
    play: 3,
    move_seq: 7,
    report_seq: 3,
    unrelayed_logged: set.from_list([4]),
    seed: <<1, 2, 3>>,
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
      path: character.path,
    )
    as "the identity is the character row's"
  assert start.arrival == ArrivesFromPlay
    as "a play arrives from character select"
  assert Some(start.place) == character.place
    as "it enters at the place the row saved"
  assert start.saved_health == None as "the store holds no saved health"
  assert !start.moving as "a play is not moving"
  assert start.hidden == set.new() as "no visibility row hides the character"
  assert start.bars == copy.Bars(held_tiers: [], held_amps: [])
    as "no saved action slot holds a bar"
  assert start.quests.view == quest_support.view_of(rows: quests)
    as "the quests as the store loaded them: the login's settle comes with Begin"
  assert start.quests.held_buttons == set.new()
    as "the client holds no button before the login tells it"
  assert start.items == items as "the items are the rows'"
  assert start.gear == gear.of_items(tables:, items:, level: character.level)
    as "the gear is what the worn items give"
  assert start.revisions
    == copy.Revisions(bars: 0, level: 0, quests: 0, items: 0, gear: 0)
    as "a play starts every revision at 0"
  assert #(start.move_seq, start.report_seq, start.unrelayed_logged)
    == #(7, 3, set.from_list([4]))
    as "the counters of the connection's life are the origin's"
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
  assert start.revisions == played.barrier.sent
    as "the revisions the character last sent, so a copy sent to the earlier unit is stale"
  assert start.items == played.items
  assert start.identity.class_id == played.loaded.class_id
  Nil
}
