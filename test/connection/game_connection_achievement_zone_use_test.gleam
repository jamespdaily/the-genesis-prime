//// The end of an input that saves the achievement a reported zone (type 8) or a use of a creature
//// (type 16) ticked, on the game connection and then over the real store. Expected values come
//// from these places.
//// - `opcode.0xaf`, reader `0x14008c590`: the 0xAF carries the entries whose words changed, each
////   with its whole new words, and the client's list holds only what a 0xAE or a 0xAF told it
////   (`opcode.0xae`, reader `0x14008c4d0`), so the next play's 0xAE is what a relog shows.
//// - `0x14048c100` names a type 8 slot through a WorldZone row and a type 16 slot through a
////   Creature2 row. That entering the zone and using the creature are what tick them is the
////   server's marked guess. The slot's bit is its place in the list, so the one slot of each
////   achievement here is bit 0 and the entry is complete.
//// - The client's 0x63a and 0xf2 reach the character as the player's unit's events, and a unit's
////   event may not ask (`connection/character.written`), so the batch is asked at the end of the
////   input (`connection/character.completing`), as a kill's is (`game_connection_achievement_kill_test`).
//// - The use is the unit's `Counted(Used)` to the character, which reaches the connection as the
////   unit's send to it (`SentToCharacter`): no client message and no unit-side kind of its own
////   carries it in these tests.
//// - The time on a completed change is the FILETIME of the input that drains the owed subjects
////   (`game_connection_support.filetime`, the tests' clock), a marked choice of the server.
//// - The connection's own character is not the stored character, so the ask is made the stored
////   character's own (`through_the_store`).
//// - Achievement 1386 is the fixture's own row: a hidden Dominion row of one slot, zone 1321. The
////   tests' Dominion character is `world_character` and the Exile one differs in its faction.

import character/world_entry_support
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/character/message as character_message
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/achievement_entry.{
  type AchievementEntry, AchievementEntry,
}
import genesis_prime/data/message/achievement_update.{AchievementUpdate}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/step/step.{OwnEvent, Woken}
import genesis_prime/platform/store/store.{type HeldAchievement}
import genesis_prime/shared/unit/faction_level
import genesis_prime/unit/exchange as unit_exchange
import gleam/list
import gleam/option.{None}
import platform/store/account_store_support.{type Stored}
import support/achievement_support.{AddedCreature, Listed}
import support/character_rule_driver_support as driver
import support/connection_rule_support as support
import support/facts_support
import support/fixture_tables
import support/game_connection_support as connection_support
import tools/owned_test

/// The creature of Achievement 2441, which a use ticks for an Exile.
const used_creature = 35_455

/// The Dominion's achievement of the zone the fixture holds.
const zone_achievement = 1386

/// The zone of Achievement 1386, a child of 1215 and then 483 in the fixture.
const achievement_zone = 1321

/// A zone no type 8 slot names, which the fixture holds.
const plain_zone = 1348

/// The zone of the tests' place, which the player is leaving.
const place_zone = 6009

/// A connection in the world on these tables, a character of this faction.
fn in_the_world(
  tables tables: table_store.Tables,
  faction_id faction_id: Int,
) -> game_connection.State {
  connection_support.entered_as_with_quests_on(
    tables:,
    character: store.Character(
      ..connection_support.world_character(),
      faction_id:,
    ),
    quests: [],
  ).0
}

/// A Dominion character in the world on the fixture's tables.
fn a_dominion_in_the_world() -> game_connection.State {
  in_the_world(
    tables: fixture_tables.shared(),
    faction_id: faction_level.dominion_faction,
  )
}

/// The entry one hit of a one-slot achievement leaves, at the tests' clock.
fn the_entry(id id: Int) -> HeldAchievement {
  achievement_support.held(
    id:,
    word_a: 1,
    completed: connection_support.filetime,
  )
}

/// The entry of the achievement as the client's 0xAE and 0xAF carry it.
fn the_client_entry(id id: Int) -> AchievementEntry {
  AchievementEntry(
    achievement_id: id,
    word_a: 1,
    word_b: 0,
    completed_filetime: connection_support.filetime,
  )
}

/// The 0x63a of the player's walk from its place into this zone, and the 0xf2 of its terrain.
fn reports(world_zone_id world_zone_id: Int) -> List(#(String, BitArray)) {
  [
    #(
      "0x63a",
      connection_support.zone_changed_message(
        old: place_zone,
        new: world_zone_id,
      ),
    ),
    #("0xf2", connection_support.terrain_loaded_message(world_zone_id)),
  ]
}

/// The unit's count of the player's use of the creature, as the connection takes it from its own
/// unit (`genesis_prime/unit/mail` `ToCharacter`).
fn the_use(
  creature creature: Int,
) -> step.Event(
  step.ConnectionEvent(unit_exchange.Message, unit_exchange.Answer),
) {
  OwnEvent(
    Woken(message: unit_exchange.SentToCharacter(
      stamp: world_entry_support.now(),
      from: connection_support.own_address(),
      message: character_message.Event(
        from: connection_support.own_address(),
        facts: facts_support.none(),
        event: character_message.Counted(event: driver.a_use_event(
          creature:,
          spawn: 11,
          by_item: False,
        )),
      ),
    )),
  )
}

/// What the answer of the store to an ask saves does and what the next play holds: the one 0xAF
/// the answer writes, the row the store saved and the 0xAE of the next play.
fn assert_saved_and_listed(
  state state: game_connection.State,
  taken taken: step.ConnectionStep(unit_exchange.Request),
  tables tables: table_store.Tables,
  stored stored: Stored,
  id id: Int,
) -> Nil {
  assert world_entry_support.achievement_updates(
      frames: connection_support.written(taken),
    )
    == []
    as "nothing is written before the store has answered"
  let #(_, answered) =
    connection_support.answer(
      state:,
      taken:,
      outcome: store_support.stored_answer(stored:, taken:),
    )
  assert world_entry_support.achievement_updates(
      frames: connection_support.written(answered),
    )
    == [AchievementUpdate(remove: 0, entries: [the_client_entry(id:)])]
    as "the answer writes one 0xAF with the entry as saved"
  assert store_support.achievements_found(stored:) == [the_entry(id:)]
    as "the next login's load holds the row the store saved"
  assert store_support.next_plays_achievement_entries(tables:, stored:)
    == [the_client_entry(id:)]
    as "the next play's 0xAE lists the same entry"
  account_store_support.stop(stored.store)
}

/// A report whose zone a slot names ends its input in the ask of the batch, and one whose zone no
/// slot names ends it asking nothing: the end-of-input completion fires only for a character that
/// owes.
pub fn a_zone_report_fires_the_drain_only_when_it_owes_test() -> Nil {
  use <- owned_test.run(120_000)
  let state = a_dominion_in_the_world()
  list.each(
    list.zip(
      reports(world_zone_id: achievement_zone),
      reports(world_zone_id: plain_zone),
    ),
    fn(pair) {
      let #(#(name, owing), #(_, owing_nothing)) = pair
      let #(_, owes) = connection_support.read(state:, bytes: owing)
      assert store_support.saved_achievements(taken: owes)
        == [the_entry(id: zone_achievement)]
        as {
          name
          <> ": a report of the zone a slot names ends in the one ask of the batch"
        }
      let #(_, owes_nothing) =
        connection_support.read(state:, bytes: owing_nothing)
      assert support.asked(owes_nothing) == None
        as { name <> ": a report of a zone no slot names asks nothing" }
      assert world_entry_support.achievement_updates(
          frames: connection_support.written(owes_nothing),
        )
        == []
        as { name <> ": and writes no 0xAF" }
      assert support.logs(owes_nothing) == [] && !support.stops(owes_nothing)
        as { name <> ": and logs and ends nothing" }
    },
  )
}

/// A Dominion character that reports zone 1321 is saved Achievement 1386, the client is written one
/// 0xAF after the answer, and the next play's 0xAE lists the saved entry.
pub fn a_zone_entry_sends_one_0xaf_and_the_saved_row_is_in_the_next_plays_0xae_test() -> Nil {
  use <- owned_test.run(120_000)
  let tables = fixture_tables.shared()
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let state = a_dominion_in_the_world()
  let #(state, taken) =
    connection_support.read(
      state:,
      bytes: connection_support.zone_changed_message(
        old: place_zone,
        new: achievement_zone,
      ),
    )
  assert store_support.saved_achievements(taken:)
    == [the_entry(id: zone_achievement)]
    as "the end of the report's input asks the store once, with the one change"
  assert_saved_and_listed(
    state:,
    taken:,
    tables:,
    stored:,
    id: zone_achievement,
  )
}

/// An Exile whose unit counts a use of creature 35455 is saved Achievement 2441, the client is
/// written one 0xAF after the answer, and the next play's 0xAE lists the saved entry.
pub fn a_use_sends_one_0xaf_and_the_saved_row_is_in_the_next_plays_0xae_test() -> Nil {
  use <- owned_test.run(120_000)
  // The achievement is added as the client's: one slot, creature 35455 (a Creature2 row the
  // fixture lacks, so added), an Exile row.
  use tables <- achievement_support.with_listed_and_added(
    added: [AddedCreature(creature_id: used_creature)],
    listed: [
      Listed(
        ..achievement_support.use_listing(id: 2441, creatures: [used_creature]),
        prerequisite_id: achievement_support.exile_only,
        prerequisite_id_server: achievement_support.exile_only,
      ),
    ],
  )
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let state = in_the_world(tables:, faction_id: faction_level.exile_faction)
  let #(state, taken) =
    connection_support.feed(state:, event: the_use(creature: used_creature))
  assert store_support.saved_achievements(taken:) == [the_entry(id: 2441)]
    as "the end of the use's input asks the store once, with the one change"
  assert_saved_and_listed(state:, taken:, tables:, stored:, id: 2441)
}
