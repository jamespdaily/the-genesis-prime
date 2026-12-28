//// Where the sitting bot (`bots/sitting_bot`) is seated in a database,
//// which is the play database: a character of another account is
//// refused and left as it is, seating twice makes no second account, and a
//// refusal adds nothing. Its whole path against a server is proven here too: it
//// and a player see each other appear, hear each other's say lines and leave, it
//// replays the moves of the player it follows, and a SIGTERM to the node ends it.
//// Every wait on the server is for bytes it writes, with a deadline a passing test
//// never reaches; the tree, the logins and the players come from
//// `game_wire_support`. Expected values come from these places.
//// - The tool's contract, its module doc: `--near` names the character.
//// - A character with no saved place is world 0 (tools/add_character).

import bots/game_client.{type Game}
import bots/login_client.{Ports}
import bots/sitting_bot
import bots/sitting_bot/ability
import bots/sitting_bot/cast_checks
import bots/sitting_bot/creature_book
import bots/sitting_bot/creature_watch
import bots/sitting_bot/effects
import bots/sitting_bot/equip_checks
import bots/sitting_bot/hunt
import bots/sitting_bot/loot
import bots/sitting_bot/seat_rule.{type Place, Place}
import bots/socket_read
import genesis_prime/character/chat/chat
import genesis_prime/character/chat/dev_command
import genesis_prime/character/experience
import genesis_prime/character/tradeskill/discovery
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/connection/state as connection_state
import genesis_prime/data/language_file
import genesis_prime/data/message/cast_ability
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_move
import genesis_prime/data/message/item_moved
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_visual.{ItemVisual}
import genesis_prime/data/message/loot_item.{type LootItem, LootItem}
import genesis_prime/data/message/loot_notify.{LootNotify}
import genesis_prime/data/message/loot_taken.{LootTaken}
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/movement_state_flags
import genesis_prime/data/message/movement_velocity
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/data/message/spell_started.{SpellStarted}
import genesis_prime/data/message/tradeskill_learn
import genesis_prime/data/message/unit_create_ghost
import genesis_prime/data/message/unit_create_player
import genesis_prime/data/message/unit_death_state.{UnitDeathState}
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/message/unit_movement
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/message/unit_property.{UnitProperty}
import genesis_prime/data/message/unit_tag.{UnitTag}
import genesis_prime/data/message/unit_target.{UnitTarget}
import genesis_prime/data/message/unit_threat.{UnitThreat}
import genesis_prime/data/world/spawn_id
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/runtime
import genesis_prime/platform/store/sql as store_sql
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/root/server
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/combat/hit
import genesis_prime/shared/creature/creature_drop
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/item/item_property
import genesis_prime/shared/spell/telegraph_entries
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/unit_frame
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/sight/frames
import gleam/dict
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/set
import gleam/string
import load/load_player
import pog
import shared/creature/spawn_support
import support/already_there
import support/character_support
import support/character_tables
import support/database_support
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{
  type Seat, Seat, beast_place, new_player, send_play, unit_of, wait_for_frame,
  world_with_spawns,
}
import support/language_file_support
import support/loadout_support
import support/login_support
import support/message_support
import support/place_support
import support/sitting_trainer_support
import support/sitting_walk_support
import support/tradeskill_learn_support
import support/trainer_support
import support/tutorial_bot_support
import support/unit_support
import tools/add_account
import tools/dev_database
import tools/open_wait
import tools/owned_test
import unit/cast/cast_support
import unitest

/// A pool on a migrated database of the test's own.
fn pool() -> pog.Connection {
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let name = process.new_name("pool")
  let assert Ok(_) =
    pog.start(database_support.config(
      for: shared.settings,
      database:,
      pool_name: name,
      pool_size: 2,
    ))
    as "the pool started"
  pog.named_connection(name)
}

/// A character of an account of its own at world 1387, zone 1100, x 1.5, y 2.5,
/// z 3.5 (`character_support.insert`).
fn insert_named(pool: pog.Connection, name: String) -> Nil {
  let #(_game_account_id, query) =
    add_account.new_account(login_name: "named", password: "named")
  let assert Ok(pog.Returned(rows: [account], ..)) = query(pool)
    as "the account was inserted"
  let _id =
    character_support.insert(
      pool:,
      account: AccountId(account.account_id),
      name:,
      class_id: 4,
      path: 2,
    )
  Nil
}

fn count(pool: pog.Connection, table: String) -> Int {
  let assert Ok(returned) =
    pog.query("select count(*)::int from " <> table)
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the count reads"
  let assert [rows] = returned.rows as "a count is one row"
  rows
}

fn bot_row(pool: pog.Connection) -> #(String, Int, Int, Float, Float, Float) {
  let assert Ok(returned) =
    pog.query(
      "select name, world_id, world_zone_id, position_x::float8, position_y::float8, position_z::float8 from character where name = 'Sitting Bot'",
    )
    |> pog.returning({
      use name <- decode.field(0, decode.string)
      use world <- decode.field(1, decode.int)
      use zone <- decode.field(2, decode.int)
      use x <- decode.field(3, decode.float)
      use y <- decode.field(4, decode.float)
      use z <- decode.field(5, decode.float)
      decode.success(#(name, world, zone, x, y, z))
    })
    |> pog.execute(pool)
    as "the row reads"
  let assert [row] = returned.rows as "one character is named Sitting Bot"
  row
}

pub fn the_bot_is_seated_at_the_named_characters_own_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let pool = pool()
  insert_named(pool, "Zed Qu")
  let assert Ok(seat) = sitting_bot.seat(pool:, near: "zed QU")
    as "the named character is found in any case, as names are unique in any case"
  assert seat.place
    == Place(world_id: 1387, world_zone_id: 1100, x: 1.5, y: 2.5, z: 3.5)
    as "the named character's world, zone and position, which the bot walks from"
  assert bot_row(pool) == #("Sitting Bot", 1387, 1100, 1.5, 2.5, 3.5)
    as "the bot character's row holds the place it was seated at"
}

/// What each of the bot's items holds: its Item2 id and the charges stored for it,
/// an error for none stored.
fn bot_items(pool: pog.Connection) -> List(#(Int, Result(Int, Nil))) {
  let assert Ok(returned) =
    pog.query(
      "select item2_id, charges from character_item join character using (character_id) where character.name = 'Sitting Bot' order by bag_index",
    )
    |> pog.returning({
      use item2_id <- decode.field(0, decode.int)
      use charges <- decode.field(1, decode.optional(decode.int))
      decode.success(#(item2_id, option.to_result(charges, Nil)))
    })
    |> pog.execute(pool)
    as "the items read"
  returned.rows
}

/// The Novice set's items are made with their rows' charges, as character creation makes
/// them (`opcode.0x111.charges`), so no row of the bot's holds a null charge count.
pub fn the_bots_novice_items_are_stored_with_their_rows_charges_test() -> Nil {
  use <- owned_test.run(60_000)
  let pool = pool()
  insert_named(pool, "Zed Qu")
  let assert Ok(_) = sitting_bot.seat(pool:, near: "Zed Qu")
  let tables = fixture_tables.shared()
  let items = bot_items(pool)
  assert list.map(items, fn(item) { item.0 })
    == [81_359, 81_344, 81_381, 81_345, 81_380, 8534, 81_346]
    as "the bot holds the Novice set's seven items"
  list.each(items, fn(item) {
    let assert Ok(charges) =
      item_property.max_charges(tables:, item2_id: item.0)
      as "the Novice set's items are rows of the Item2 table"
    assert item.1 == Ok(charges)
      as "the item is stored with its row's charges, never null"
  })
}

pub fn a_sitting_bot_character_of_another_account_is_refused_and_left_as_it_is_test() -> Nil {
  use <- owned_test.run(60_000)
  let pool = pool()
  insert_named(pool, "Zed Qu")
  // Another account owns the character named "Sitting Bot", in another case.
  let #(_game_account_id, query) =
    add_account.new_account(login_name: "other", password: "other")
  let assert Ok(pog.Returned(rows: [other], ..)) = query(pool)
    as "the other account was inserted"
  let owned =
    character_support.insert(
      pool:,
      account: AccountId(other.account_id),
      name: "sitting BOT",
      class_id: 4,
      path: 2,
    )
  let assert Error(sitting_bot.Database(failure: dev_database.Refused(_))) =
    sitting_bot.seat(pool:, near: "Zed Qu")
    as "the name is taken by a character of another account, so the bot's is not made"
  let place = character_support.place_row(pool:, character_id: owned)
  assert place.position == #(1.5, 2.5, 3.5) && place.world_id == 1387
    as "the other account's character was not moved"
  assert count(pool, "character") == 2 as "no character was made for the bot"
}

pub fn seating_the_bot_again_reuses_its_account_and_character_and_moves_it_to_the_new_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let pool = pool()
  insert_named(pool, "Zed Qu")
  let assert Ok(first) = sitting_bot.seat(pool:, near: "Zed Qu")
  let assert Ok(_) =
    pog.query("update character set position_x = 100.5 where name = 'Zed Qu'")
    |> pog.execute(pool)
  let assert Ok(second) = sitting_bot.seat(pool:, near: "Zed Qu")
  assert second.character_id == first.character_id
    as "the same character, not a second one"
  assert count(pool, "account") == 2
    as "the named character's account and the bot's one"
  assert count(pool, "character") == 2
  assert bot_row(pool).3 == 100.5
    as "the bot is moved to where the named character is now"
}

pub fn seating_the_bot_twice_at_once_leaves_one_account_and_one_character_for_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let pool = pool()
  insert_named(pool, "Zed Qu")
  let seated = process.new_subject()
  list.each([1, 2], fn(_) {
    process.spawn(fn() {
      process.send(seated, sitting_bot.seat(pool:, near: "Zed Qu"))
    })
  })
  let first = open_wait.received(from: seated, what: "the first seat's answer")
  let second =
    open_wait.received(from: seated, what: "the second seat's answer")
  let assert Ok(first) = first
    as "a seat that runs beside another still finds or makes the bot's character"
  let assert Ok(second) = second as "so does the other"
  assert first.character_id == second.character_id
    as "both seats are of the one character"
  assert count(pool, "account") == 2
    as "the named character's account and one account for the bot"
  assert count(pool, "character") == 2
    as "the named character and one character for the bot"
}

pub fn a_bot_account_with_no_character_gets_its_character_and_no_second_account_test() -> Nil {
  use <- owned_test.run(60_000)
  let pool = pool()
  insert_named(pool, "Zed Qu")
  let #(_game_account_id, query) =
    add_account.new_account(login_name: "sitting-bot", password: "sitting-bot")
  let assert Ok(_) = query(pool) as "the bot's account was inserted alone"
  let assert Ok(_) = sitting_bot.seat(pool:, near: "Zed Qu")
  assert count(pool, "account") == 2
    as "the bot's account was used, not made again"
  assert count(pool, "character") == 2 as "the bot's character was made for it"
  assert bot_row(pool).0 == "Sitting Bot"
}

pub fn a_named_character_that_does_not_exist_is_refused_and_nothing_is_added_test() -> Nil {
  use <- owned_test.run(60_000)
  let pool = pool()
  assert sitting_bot.seat(pool:, near: "No One")
    == Error(sitting_bot.NoSuchCharacter(name: "No One"))
  assert count(pool, "account") == 0 && count(pool, "character") == 0
    as "a refused seat leaves no bot account or character"
}

pub fn a_named_character_with_no_saved_place_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let pool = pool()
  insert_named(pool, "Zed Qu")
  let assert Ok(_) =
    pog.query(
      "update character set world_id = 0, world_zone_id = 0, position_x = 0, position_y = 0, position_z = 0 where name = 'Zed Qu'",
    )
    |> pog.execute(pool)
  assert sitting_bot.seat(pool:, near: "Zed Qu")
    == Error(sitting_bot.NoSavedPlace(name: "Zed Qu"))
    as "world 0 is no place, so there is no world to seat the bot in"
}

pub fn a_refused_place_writes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let pool = pool()
  insert_named(pool, "Zed Qu")
  let tables = fixture_tables.shared()
  let accounts = count(pool, "account")
  let characters = count(pool, "character")
  // World 99999 and zone 999999 are no rows of the tables, and the world is named
  // first when both are absent, as `!go` orders it.
  let rows = [
    #(
      Place(world_id: 99_999, world_zone_id: 1100, x: 1.5, y: 2.5, z: 3.5),
      seat_rule.NoSuchWorld(world_id: 99_999),
      "a world the tables do not hold",
    ),
    #(
      Place(world_id: 22, world_zone_id: 999_999, x: 1.5, y: 2.5, z: 3.5),
      seat_rule.NoSuchZone(world_zone_id: 999_999),
      "a zone the tables do not hold",
    ),
    #(
      Place(world_id: 22, world_zone_id: 1100, x: 32_768.5, y: 2.5, z: 3.5),
      seat_rule.OutsideTheBox(axis: dev_command.AxisX, coordinate: 32_768.5),
      "a position outside the box",
    ),
  ]
  list.each(rows, fn(row) {
    let #(place, refusal, reason) = row
    assert sitting_bot.seat_at(
        pool:,
        place:,
        tables:,
        character_name: "Sitting Bot",
      )
      == Error(sitting_bot.PlaceRefused(refusal:))
      as reason
    assert count(pool, "account") == accounts
      && count(pool, "character") == characters
      && bot_rows(pool) == []
      as { "nothing is written for " <> reason }
  })
}

/// The bot character's facing, yaw, pitch and roll.
fn bot_rotation(pool: pog.Connection) -> List(#(Float, Float, Float)) {
  saved_rows(
    pool:,
    query: "select rotation_yaw::float8, rotation_pitch::float8, rotation_roll::float8 from character where name = 'Sitting Bot'",
    row: {
      use yaw <- decode.field(0, decode.float)
      use pitch <- decode.field(1, decode.float)
      use roll <- decode.field(2, decode.float)
      decode.success(#(yaw, pitch, roll))
    },
  )
}

pub fn a_place_seat_puts_the_bot_at_the_place_and_seating_again_moves_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let pool = pool()
  let tables = fixture_tables.shared()
  // The positions are exact in 32 bits, as the character's columns are real.
  let first = Place(world_id: 1387, world_zone_id: 1100, x: 1.5, y: 2.5, z: 3.5)
  let second =
    Place(
      world_id: 870,
      world_zone_id: 1217,
      x: -7835.5,
      y: -947.75,
      z: -320.25,
    )
  let assert Ok(seated) =
    sitting_bot.seat_at(
      pool:,
      place: first,
      tables:,
      character_name: "Sitting Bot",
    )
    as "a place the tables hold is seated, with no character to name"
  assert seated.place == first
  assert bot_row(pool) == #("Sitting Bot", 1387, 1100, 1.5, 2.5, 3.5)
    as "the bot's row holds the place, the position as decimals"
  assert bot_rotation(pool) == [#(0.0, 0.0, 0.0)]
    as "the bot faces the way an unsaved character does"
  let assert Ok(_) =
    pog.query(
      "update character set rotation_yaw = 1.5, rotation_pitch = 0.5, rotation_roll = 0.25 where name = 'Sitting Bot'",
    )
    |> pog.execute(pool)
  let assert Ok(again) =
    sitting_bot.seat_at(
      pool:,
      place: second,
      tables:,
      character_name: "Sitting Bot",
    )
  assert again.character_id == seated.character_id
    as "the same character, not a second one"
  assert bot_row(pool) == #("Sitting Bot", 870, 1217, -7835.5, -947.75, -320.25)
    as "seating again moves the bot to the new place and leaves nothing of the old"
  assert bot_rotation(pool) == [#(0.0, 0.0, 0.0)]
    as "and faces it the same way again"
  assert count(pool, "account") == 1 && count(pool, "character") == 1
    as "one account and one character for the bot"
}

/// A language file holding these texts by id.
fn language_with(
  texts texts: List(#(Int, String)),
) -> language_file.LanguageFile {
  let assert Ok(file) =
    language_file.read(bytes: language_file_support.bytes(texts:))
    as "the bytes of a language file with these texts read as one"
  file
}

/// The fixture's tables and a language file with no entries: the bot's equip reads
/// only the tables, and `fixture_names` finds no spell's name.
fn fixture_known() -> ability.Known {
  ability.Known(
    tables: fixture_tables.shared(),
    language: language_with(texts: []),
  )
}

/// The names of the fixture's tables and of a language file holding `texts`.
fn names_from(texts texts: List(#(Int, String))) -> ability.SpellNames {
  ability.SpellNames(
    tables: fixture_tables.shared(),
    language: language_with(texts:),
  )
}

/// The names of the fixture's tables and of a language file with no entries.
fn fixture_names() -> ability.SpellNames {
  names_from(texts: [])
}

/// Routes that hold no spline: a sitting these serve builds no route.
fn no_routes() -> creature_watch.Routes {
  creature_watch.routes_from(splines: [], nodes: [], named: [])
}

/// What a query on the saved rows of the test's characters reads, each row by `row`.
fn saved_rows(
  pool pool: pog.Connection,
  query query: String,
  row row: decode.Decoder(row),
) -> List(row) {
  let assert Ok(returned) =
    pog.query(query)
    |> pog.returning(row)
    |> pog.execute(pool)
    as "the saved rows read"
  returned.rows
}

/// What the character holds of ability tiers: each row's set, Spell4Base and tier.
fn tier_rows(pool: pog.Connection) -> List(#(Int, Int, Int)) {
  saved_rows(
    pool:,
    query: "select action_set, spell4_base_id, tier from character_ability_tier order by action_set, spell4_base_id",
    row: {
      use set <- decode.field(0, decode.int)
      use base <- decode.field(1, decode.int)
      use tier <- decode.field(2, decode.int)
      decode.success(#(set, base, tier))
    },
  )
}

/// What the character holds of AMPs: each row's set and EldanAugmentation id.
fn amp_rows(pool: pog.Connection) -> List(#(Int, Int)) {
  saved_rows(
    pool:,
    query: "select action_set, eldan_augmentation_id from character_action_amp order by action_set, eldan_augmentation_id",
    row: {
      use set <- decode.field(0, decode.int)
      use id <- decode.field(1, decode.int)
      decode.success(#(set, id))
    },
  )
}

pub fn equipping_the_bot_deletes_the_tiers_it_had_saved_so_it_enters_with_no_points_spent_test() -> Nil {
  use <- owned_test.run(10_000)
  let pool = pool()
  insert_named(pool, "Zed Qu")
  let assert Ok(seat) = sitting_bot.seat(pool:, near: "Zed Qu")
  let assert Ok(_) =
    pog.query(
      "insert into character_ability_tier (character_id, action_set, spell4_base_id, tier) values ("
      <> int.to_string(seat.character_id)
      <> ", 0, 20684, 3), ("
      <> int.to_string(seat.character_id)
      <> ", 2, 20718, 2)",
    )
    |> pog.execute(pool)
    as "the bot's saved tiers were inserted"
  let assert Ok(_) =
    pog.query(
      "insert into character_action_amp (character_id, action_set, eldan_augmentation_id) values ("
      <> int.to_string(seat.character_id)
      <> ", 0, 220), ("
      <> int.to_string(seat.character_id)
      <> ", 2, 221)",
    )
    |> pog.execute(pool)
    as "the bot's saved AMPs were inserted"
  assert tier_rows(pool) == [#(0, 20_684, 3), #(2, 20_718, 2)]
  assert amp_rows(pool) == [#(0, 220), #(2, 221)]
  let choice =
    ability.Choice(
      class_id: 4,
      level: 20,
      spell4_base_id: 20_684,
      name: "Charged Shot",
    )
  let assert Ok(Nil) =
    ability.equip(
      pool:,
      known: fixture_known(),
      character_id: seat.character_id,
      login_name: seat.account.login_name,
      choice:,
      faction_id: 166,
    )
    as "the bot was equipped as the same class at a higher level"
  assert tier_rows(pool) == []
    as "a tier saved before the equip would count against the new level's points, so the equip takes it with the action bar"
  assert amp_rows(pool) == []
    as "an AMP saved before the equip may be of the old class, whose whole list the entry would drop, so the equip takes it too"
}

/// What the character holds on its action bars: each row's set, slot and Spell4Base id.
fn slot_rows(pool: pog.Connection) -> List(#(Int, Int, Int)) {
  saved_rows(
    pool:,
    query: "select action_set, slot, spell4_base_id from character_action_slot order by action_set, slot",
    row: {
      use set <- decode.field(0, decode.int)
      use slot <- decode.field(1, decode.int)
      use base <- decode.field(2, decode.int)
      decode.success(#(set, slot, base))
    },
  )
}

/// The bot's faction, level, saved experience and saved health, as stored.
fn bot_numbers(
  pool: pog.Connection,
) -> List(#(Int, Int, option.Option(Int), option.Option(Int))) {
  saved_rows(
    pool:,
    query: "select faction_id, level, experience, health from character where name = 'Sitting Bot'",
    row: {
      use faction <- decode.field(0, decode.int)
      use level <- decode.field(1, decode.int)
      use experience <- decode.field(2, decode.optional(decode.int))
      use health <- decode.field(3, decode.optional(decode.int))
      decode.success(#(faction, level, experience, health))
    },
  )
}

/// Puts the bot's four numbers where the test starts: faction 167, level 1, 500
/// experience and 77 health.
fn seed_bot_numbers(pool: pog.Connection, seat: sitting_bot.Seat) -> Nil {
  let assert Ok(_) =
    pog.query(
      "update character set faction_id = 167, level = 1, experience = 500, health = 77 where character_id = "
      <> int.to_string(seat.character_id),
    )
    |> pog.execute(pool)
    as "the bot's numbers were seeded"
  Nil
}

/// What the login makes of the bot's character: the faction, the level, the experience
/// and the health it enters with. The query is the login's own (`load_character.sql`)
/// and the experience is `experience.entering`'s, so a NULL experience enters at its
/// level's `minXpForLevel`. The query raises the character's session epoch, as a login
/// does.
fn login_reads(
  pool: pog.Connection,
  seat: sitting_bot.Seat,
) -> #(Int, Int, Int, option.Option(Int)) {
  let assert [account_id] =
    saved_rows(
      pool:,
      query: "select account_id from account where login_name = '"
        <> seat.account.login_name
        <> "'",
      row: decode.at([0], decode.int),
    )
    as "the bot's account is one row"
  let assert Ok(returned) =
    store_sql.load_character(pool, seat.character_id, account_id)
    as "the login's query read"
  let assert [loaded] = returned.rows as "the bot's character is one row"
  let assert Ok(entering) =
    experience.entering(
      tables: fixture_tables.shared(),
      level: loaded.level,
      saved: loaded.experience,
    )
    as "the level has an XpPerLevel row"
  #(loaded.faction_id, loaded.level, entering, loaded.health)
}

pub fn faction_and_level_are_written_alone_and_the_login_reads_them_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let pool = pool()
  insert_named(pool, "Zed Qu")
  let assert Ok(seat) = sitting_bot.seat(pool:, near: "Zed Qu")
  // The bot holds action sets of its own: tiers, AMPs and bar slots.
  let id = int.to_string(seat.character_id)
  let assert Ok(_) =
    pog.query(
      "insert into character_ability_tier (character_id, action_set, spell4_base_id, tier) values ("
      <> id
      <> ", 0, 20684, 3), ("
      <> id
      <> ", 2, 20718, 2)",
    )
    |> pog.execute(pool)
    as "the bot's tiers were inserted"
  let assert Ok(_) =
    pog.query(
      "insert into character_action_amp (character_id, action_set, eldan_augmentation_id) values ("
      <> id
      <> ", 0, 220), ("
      <> id
      <> ", 2, 221)",
    )
    |> pog.execute(pool)
    as "the bot's AMPs were inserted"
  let assert Ok(_) =
    pog.query(
      "insert into character_action_slot (character_id, action_set, slot, spell4_base_id) values ("
      <> id
      <> ", 0, 0, 20684), ("
      <> id
      <> ", 2, 3, 20718)",
    )
    |> pog.execute(pool)
    as "the bot's bar slots were inserted"
  let seeded = #(167, 1, option.Some(500), option.Some(77))
  seed_bot_numbers(pool, seat)
  let items = bot_items(pool)
  assert list.length(items) == 7
    as "the bot holds its seven Novice items before any change"
  // Each row starts from the seeded numbers. The numbers are read as stored first;
  // everything else of the bot must be as it was, which is shown by putting the four
  // numbers back and comparing every saved row of the bot. Then the same change is made
  // again and the login reads the bot, since a login raises the session epoch.
  // XpPerLevel row 10's minXpForLevel is 23860.
  let rows = [
    #(
      option.None,
      option.Some(10),
      #(167, 10, option.None, option.None),
      #(167, 10, 23_860, option.None),
      "--level alone: the faction stays, and the saved experience and health are cleared",
    ),
    #(
      option.Some(166),
      option.None,
      #(166, 1, option.Some(500), option.Some(77)),
      #(166, 1, 500, option.Some(77)),
      "--faction alone: the level, the experience and the health stay",
    ),
    #(
      option.Some(166),
      option.Some(10),
      #(166, 10, option.None, option.None),
      #(166, 10, 23_860, option.None),
      "both",
    ),
    #(
      option.None,
      option.None,
      seeded,
      #(167, 1, 500, option.Some(77)),
      "neither",
    ),
  ]
  list.each(rows, fn(row) {
    let #(faction_id, level, stored, entering, reason) = row
    seed_bot_numbers(pool, seat)
    // A login of an earlier row raised the session epoch, so each row takes its own.
    let before = bot_rows(pool)
    assert sitting_bot.change_faction_and_level(
        pool:,
        seat:,
        faction_id:,
        level:,
      )
      == Ok(Nil)
      as reason
    assert bot_numbers(pool) == [stored] as { "stored: " <> reason }
    assert bot_items(pool) == items as { "the items stay: " <> reason }
    assert tier_rows(pool) == [#(0, 20_684, 3), #(2, 20_718, 2)]
      as { "the ability tiers stay: " <> reason }
    assert amp_rows(pool) == [#(0, 220), #(2, 221)]
      as { "the AMPs stay: " <> reason }
    assert slot_rows(pool) == [#(0, 0, 20_684), #(2, 3, 20_718)]
      as { "the bar slots stay: " <> reason }
    seed_bot_numbers(pool, seat)
    assert bot_rows(pool) == before
      as {
        "no other column or row of the bot or its account changed: " <> reason
      }
    let assert Ok(Nil) =
      sitting_bot.change_faction_and_level(pool:, seat:, faction_id:, level:)
    assert login_reads(pool, seat) == entering
      as { "the login reads it back: " <> reason }
  })
  // Another login name finds no character of that account, so the first write finds no
  // row and nothing is written.
  seed_bot_numbers(pool, seat)
  let before = bot_rows(pool)
  let not_the_bots =
    sitting_bot.Seat(
      ..seat,
      account: load_player.Account(..seat.account, login_name: "another-login"),
    )
  assert sitting_bot.change_faction_and_level(
      pool:,
      seat: not_the_bots,
      faction_id: option.Some(166),
      level: option.Some(10),
    )
    == Error(dev_database.NotChanged("the bot's character has no row"))
    as "a character of another account is not changed"
  assert sitting_bot.change_faction_and_level(
      pool:,
      seat: not_the_bots,
      faction_id: option.None,
      level: option.Some(10),
    )
    == Error(dev_database.NotChanged("the bot's character has no row"))
    as "a level for a character of another account is not written"
  assert bot_rows(pool) == before as "nothing was written for another account"
  // A constraint that refuses level 10 makes the second write fail, so the first,
  // the faction, is undone with it.
  let assert Ok(_) =
    pog.query(
      "alter table character add constraint character_level_is_not_ten check (level <> 10)",
    )
    |> pog.execute(pool)
    as "the constraint was added"
  assert sitting_bot.change_faction_and_level(
      pool:,
      seat:,
      faction_id: option.Some(166),
      level: option.Some(10),
    )
    == Error(dev_database.Refused(constraint: "character_level_is_not_ten"))
    as "the database refuses the level"
  assert bot_numbers(pool) == [seeded]
    as "the faction written before the refused level is not kept"
  assert bot_rows(pool) == before
    as "no row of the bot or its account changed when the second write failed"
}

// ---- the sitting bot on the whole server ----

/// Every event the bot reports, in order, up to and including the first for
/// which `done` holds of what has been seen so far; the test fails when the bot
/// reports no more within the event deadline.
fn events_until(
  events events: process.Subject(sitting_bot.Event),
  seen seen: List(sitting_bot.Event),
  done done: fn(List(sitting_bot.Event)) -> Bool,
) -> List(sitting_bot.Event) {
  case done(seen) {
    True -> list.reverse(seen)
    False -> {
      let event =
        open_wait.received(
          from: events,
          what: "the bot's report of what the test waits for",
        )
      events_until(events:, seen: [event, ..seen], done:)
    }
  }
}

// Whole server: the bot, a player and the map run together under a listener: each sees the other appear, hear its say lines and see it leave, which no layer below holds
pub fn a_sitting_bot_and_a_player_see_each_other_appear_hear_each_others_say_lines_and_the_player_sees_the_bot_leave_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let #(zed, zed_character) =
    new_player(started:, number: 1, character_name: "Zed Qu")
  send_play(game: zed, character_id: zed_character)
  let #(_burst, zed_have) = game_client.read_entry_kept(game: zed, have: <<>>)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(seat) = sitting_bot.seat(pool:, near: "Zed Qu")
    as "the bot is seated near the player"
  let events = process.new_subject()
  let finished = process.new_subject()
  let bot =
    process.spawn_unlinked(fn() {
      process.send(
        finished,
        sitting_bot.sit(
          ports: login_support.ports(started),
          seat:,
          where: sitting_bot.Beside(name: "Zed Qu"),
          schedule: sitting_bot.Schedule(
            walk: sitting_bot.client_circle,
            chat_every_ms: 300,
            whisper: option.Some(sitting_bot.Whispering(
              to: "Zed Qu",
              every_ms: 600,
            )),
            press: option.None,
            checks: [],
          ),
          // Past the test's deadline: only the stop can end the bot inside it.
          names: fixture_names(),
          routes: no_routes(),
          for_ms: 300_000,
          report: fn(event) { process.send(events, event) },
        ),
      )
    })
  // The player sees the bot appear, then says a line the bot can hear.
  let zed_seat = Seat(game: zed, have: zed_have, zone_channel: 0)
  let #(appeared, zed_seat) = wait_for_frame(seat: zed_seat, message_id: 0x0262)
  let assert Ok(bot_unit) = unit_create_player.decode(appeared.body)
  assert bot_unit.name == "Sitting Bot"
    as "the player sees the bot's unit appear"
  game_client.say(game: zed, text: "hello bot", chat_message_id: 1)
  // The bot's own say reaches the player on Say, from the bot's name.
  let #(heard_by_player, have) =
    game_client.read_chat(game: zed, have: zed_seat.have)
  let zed_seat = Seat(..zed_seat, have:)
  assert heard_by_player
    == game_client.HeardLine(
      channel_type: 4,
      channel_id: 0,
      sender: "Sitting Bot",
      text: "bot say 1",
    )
    as "the sitting bot's first line is a say with the counter 1, and the player reads it"
  // The bot saw the player appear and heard the player's say.
  let heard_by_bot =
    sitting_bot.LineHeard(line: game_client.HeardLine(
      channel_type: 4,
      channel_id: 0,
      sender: "Zed Qu",
      text: "hello bot",
    ))
  let accepted_for_bot =
    sitting_bot.LineAccepted(chat_message_id: 1, name: "Sitting Bot")
  let seen_by_bot =
    events_until(events:, seen: [], done: fn(seen) {
      list.contains(seen, heard_by_bot) && list.contains(seen, accepted_for_bot)
    })
  assert list.contains(
    seen_by_bot,
    sitting_bot.UnitShown(unit_id: 1, name: "Zed Qu"),
  )
    as "the bot is shown the player's unit, the map's first, with its name"
  assert list.contains(seen_by_bot, heard_by_bot)
    as "the bot hears the player's say"
  assert list.contains(seen_by_bot, accepted_for_bot)
    as "the bot's first line, numbered 1 as the client numbers, is answered with its accept"
  // The bot stops and leaves: the player sees its unit go.
  sitting_bot.request_stop(bot)
  let tally =
    open_wait.received(
      from: finished,
      what: "the bot to end when asked to stop",
    )
  assert tally.lines_heard >= 1
    && tally.units_seen >= 1
    && tally.lines_sent >= 1
    as "the summary counts what the bot sent, was shown and heard"
  let #(gone, _zed_seat) = wait_for_frame(seat: zed_seat, message_id: 0x0355)
  let assert Ok(destroyed) = unit_destroyed.decode(gone.body)
  assert destroyed.unit_id == bot_unit.unit_id
    as "the bot's unit is removed for the player when the bot closes its connection"
  game_client.close(game: zed)
  login_support.stop(started)
}

// Whole server: the follower reads the named player's moves from the map's relay over a real socket, which no layer below holds
pub fn a_sitting_bot_that_follows_replays_the_named_players_moves_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let #(zed, zed_character) =
    new_player(started:, number: 1, character_name: "Zed Qu")
  send_play(game: zed, character_id: zed_character)
  let #(_burst, zed_have) = game_client.read_entry_kept(game: zed, have: <<>>)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(seat) = sitting_bot.seat(pool:, near: "Zed Qu")
  let finished = process.new_subject()
  let bot =
    process.spawn_unlinked(fn() {
      process.send(
        finished,
        sitting_bot.sit(
          ports: login_support.ports(started),
          seat:,
          where: sitting_bot.Beside(name: "Zed Qu"),
          schedule: sitting_bot.Schedule(
            walk: sitting_bot.Follow(delay_ms: 200),
            chat_every_ms: 600_000,
            whisper: option.Some(sitting_bot.Whispering(
              to: "Zed Qu",
              every_ms: 600_000,
            )),
            press: option.None,
            checks: [],
          ),
          names: fixture_names(),
          routes: no_routes(),
          for_ms: 60_000,
          report: fn(_event) { Nil },
        ),
      )
    })
  let zed_seat = Seat(game: zed, have: zed_have, zone_channel: 0)
  let #(appeared, zed_seat) = wait_for_frame(seat: zed_seat, message_id: 0x0262)
  let bot_unit = unit_of(appeared)
  // The player walks: a position, a velocity, a rotation and a state, as the
  // client's own batch holds them (opcode.0x637).
  let velocity =
    movement_velocity.MovementVelocity(
      x: 0x3C00,
      y: 0x0000,
      z: 0x4000,
      blends: 1,
    )
  let rotation = MovementRotation(yaw: 0x3F000000, pitch: 0, roll: 0, blends: 0)
  let flags = movement_state_flags.MovementStateFlags(flags: 0x1)
  game_client.send_world(
    game: zed,
    message_id: 0x0637,
    body: game_client.moves_body(client_clock: 0x1234, commands: [
      game_client.position_command(x: 100.5, y: 50.25, z: -200.75),
      movement_command.Velocity(velocity),
      movement_command.Rotation(rotation),
      movement_command.StateFlags(flags),
    ]),
  )
  // The bot's own 0x0637 follows after its delay: the player sees the bot's unit
  // move with the same commands, its position the player's own.
  let #(replayed, _zed_seat) =
    wait_for_move_of(seat: zed_seat, unit_id: bot_unit)
  assert replayed
    == [
      relayed_movement.Position(UnitPositionCommand(
        x: float32.to_bits(100.5),
        y: float32.to_bits(50.25),
        z: float32.to_bits(-200.75),
        blends: 0,
      )),
      relayed_movement.Velocity(velocity),
      relayed_movement.Rotation(rotation),
      relayed_movement.StateFlags(flags),
    ]
    as "the bot walks as the player did, every command as the client sent it"
  sitting_bot.request_stop(bot)
  let _tally =
    open_wait.received(
      from: finished,
      what: "the bot to end when asked to stop",
    )
  game_client.close(game: zed)
  login_support.stop(started)
}

/// Reads until a 0x638 of the unit and gives its commands.
fn wait_for_move_of(
  seat seat: Seat,
  unit_id unit_id: Int,
) -> #(List(relayed_movement.RelayedMovement), Seat) {
  let #(frame, seat) = wait_for_frame(seat:, message_id: 0x0638)
  let assert Ok(moved) = unit_movement.decode(frame.body) as "0x638 decodes"
  case moved.unit_id == unit_id {
    True -> #(moved.commands, seat)
    False -> wait_for_move_of(seat:, unit_id:)
  }
}

@external(erlang, "sitting_bot_signal_ffi", "send_sigterm")
fn send_sigterm() -> Nil

@external(erlang, "sitting_bot_signal_ffi", "restore_signal_handler")
fn restore_signal_handler() -> Nil

// Whole server: a SIGTERM reaches the node and ends the bot's real connection, which only a real node shows
pub fn a_sigterm_to_the_node_ends_the_sitting_bot_which_leaves_and_gives_its_tally_test() -> Nil {
  use <- owned_test.run(60_000)
  // The VM's signal handling is the node's: the bot's handler replaces OTP's
  // while it sits, so no other test may be running.
  use <- unitest.tag("serial")
  let time = driven_time.new()
  let started = login_support.start(time:)
  let #(zed, zed_character) =
    new_player(started:, number: 1, character_name: "Zed Qu")
  send_play(game: zed, character_id: zed_character)
  let #(_burst, zed_have) = game_client.read_entry_kept(game: zed, have: <<>>)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(seat) = sitting_bot.seat(pool:, near: "Zed Qu")
  let finished = process.new_subject()
  let _bot =
    process.spawn_unlinked(fn() {
      sitting_bot.stop_on_sigterm(process.self())
      process.send(
        finished,
        sitting_bot.sit(
          ports: login_support.ports(started),
          seat:,
          where: sitting_bot.Beside(name: "Zed Qu"),
          schedule: sitting_bot.client_schedule(
            walk: sitting_bot.client_circle,
            where: sitting_bot.Beside(name: "Zed Qu"),
          ),
          // Past the test's deadline: only the stop can end the bot inside it.
          names: fixture_names(),
          routes: no_routes(),
          for_ms: 300_000,
          report: fn(_event) { Nil },
        ),
      )
    })
  // The bot is in the map once the player is shown its unit; then the node
  // receives SIGTERM.
  let zed_seat = Seat(game: zed, have: zed_have, zone_channel: 0)
  let #(appeared, zed_seat) = wait_for_frame(seat: zed_seat, message_id: 0x0262)
  send_sigterm()
  let _tally =
    open_wait.received(
      from: finished,
      what: "the bot to end on SIGTERM and give its tally",
    )
  let #(gone, _zed_seat) = wait_for_frame(seat: zed_seat, message_id: 0x0355)
  let assert Ok(destroyed) = unit_destroyed.decode(gone.body)
  assert destroyed.unit_id == unit_of(appeared)
    as "the bot closed its connection, so the player sees its unit go"
  restore_signal_handler()
  game_client.close(game: zed)
  login_support.stop(started)
}

/// Starts a sitting bot beside the player Zed Qu that reports each event to `events` and
/// gives its tally to `finished` when it ends. With `on_sigterm` the bot ends on the
/// node's SIGTERM, as the tool's own run does.
fn sit_beside_zed(
  started started: login_support.Started,
  seat seat: sitting_bot.Seat,
  for_ms for_ms: Int,
  on_sigterm on_sigterm: Bool,
  events events: process.Subject(sitting_bot.Event),
  finished finished: process.Subject(sitting_bot.Tally),
) -> Nil {
  let _bot =
    process.spawn_unlinked(fn() {
      case on_sigterm {
        True -> sitting_bot.stop_on_sigterm(process.self())
        False -> Nil
      }
      process.send(
        finished,
        sitting_bot.sit(
          ports: login_support.ports(started),
          seat:,
          where: sitting_bot.Beside(name: "Zed Qu"),
          schedule: sitting_bot.client_schedule(
            walk: sitting_bot.client_circle,
            where: sitting_bot.Beside(name: "Zed Qu"),
          ),
          names: fixture_names(),
          routes: no_routes(),
          for_ms:,
          report: fn(event) { process.send(events, event) },
        ),
      )
    })
  Nil
}

/// The lines of the events that are a check's line, in the order they were reported, and
/// whether they are the last events reported.
fn check_lines_of(
  events events: List(sitting_bot.Event),
) -> #(List(String), Bool) {
  let lines =
    list.filter_map(events, fn(event) {
      case event {
        sitting_bot.Checked(line:) -> Ok(line)
        _ -> Error(Nil)
      }
    })
  let last_events =
    list.drop(events, list.length(events) - list.length(lines))
    |> list.all(fn(event) {
      case event {
        sitting_bot.Checked(..) -> True
        _ -> False
      }
    })
  #(lines, last_events)
}

/// What a sitting that ended must have reported of the twelve checks, though no creature was
/// near: the numbers are those of the sitting list's checks 1, 3, 4, 10, 12b, 7, 13, 14, 16, 17, 21 and 23.
fn assert_twelve_unjudged_lines(
  events events: List(sitting_bot.Event),
  ended ended: String,
) -> Nil {
  let #(lines, at_the_end) = check_lines_of(events:)
  assert list.map(lines, fn(line) {
      let assert Ok(#(check, _title)) = string.split_once(line, " (")
        as "a check's line names its number, then its title in brackets"
      check
    })
    == [
      "check 1",
      "check 3",
      "check 4",
      "check 10",
      "check 12b",
      "check 7",
      "check 13",
      "check 14",
      "check 16",
      "check 17",
      "check 21",
      "check 23",
    ]
    as {
      "a sitting that ended "
      <> ended
      <> " reports one line per check, in the list's order, each once"
    }
  assert at_the_end
    as {
      "a sitting that ended "
      <> ended
      <> " reports the twelve lines last, before it gives its tally for the summary"
    }
  assert list.all(lines, fn(line) { !string.contains(line, "PASS") })
    as {
      "a sitting that ended "
      <> ended
      <> " with no creature in sight says no PASS"
    }
  Nil
}

// Whole server: the bot's report of the four casts checks comes when its time is up, at SIGTERM and when the server ends its connection, each only over a real socket and the server's own close
pub fn a_sitting_that_ends_prints_one_line_per_check_before_its_summary_and_none_says_pass_when_nothing_was_in_sight_test() -> Nil {
  use <- owned_test.run(60_000)
  // The bot's SIGTERM handler replaces OTP's while it sits, so no other test may be
  // running.
  use <- unitest.tag("serial")
  let time = driven_time.new()
  let started = login_support.start(time:)
  let #(zed, zed_character) =
    new_player(started:, number: 1, character_name: "Zed Qu")
  send_play(game: zed, character_id: zed_character)
  let #(_burst, zed_have) = game_client.read_entry_kept(game: zed, have: <<>>)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(seat) = sitting_bot.seat(pool:, near: "Zed Qu")
    as "the bot is seated near the player"
  let zed_seat = Seat(game: zed, have: zed_have, zone_channel: 0)
  // Time is up.
  let events = process.new_subject()
  let finished = process.new_subject()
  sit_beside_zed(
    started:,
    seat:,
    for_ms: 400,
    on_sigterm: False,
    events:,
    finished:,
  )
  let _tally =
    open_wait.received(
      from: finished,
      what: "the bot to end when its time is up",
    )
  assert_twelve_unjudged_lines(
    events: already_there.drained(
      from: events,
      because: "the bot sent each event before it gave its tally, which the test took",
    ),
    ended: "when its time was up",
  )
  let #(_appeared, zed_seat) =
    wait_for_frame(seat: zed_seat, message_id: 0x0262)
  let #(_gone, zed_seat) = wait_for_frame(seat: zed_seat, message_id: 0x0355)
  // The node gets SIGTERM.
  sit_beside_zed(
    started:,
    seat:,
    for_ms: 300_000,
    on_sigterm: True,
    events:,
    finished:,
  )
  let #(_appeared, zed_seat) =
    wait_for_frame(seat: zed_seat, message_id: 0x0262)
  send_sigterm()
  let _tally =
    open_wait.received(from: finished, what: "the bot to end on SIGTERM")
  assert_twelve_unjudged_lines(
    events: already_there.drained(
      from: events,
      because: "the bot sent each event before it gave its tally, which the test took",
    ),
    ended: "on SIGTERM",
  )
  restore_signal_handler()
  let #(_gone, zed_seat) = wait_for_frame(seat: zed_seat, message_id: 0x0355)
  // The server ends the connection.
  sit_beside_zed(
    started:,
    seat:,
    for_ms: 300_000,
    on_sigterm: False,
    events:,
    finished:,
  )
  let #(_appeared, _zed_seat) =
    wait_for_frame(seat: zed_seat, message_id: 0x0262)
  // The server's end must find the bot sitting, past its entry: the bot hears the
  // player's say only once it reads the map's messages.
  game_client.say(game: zed, text: "hello bot", chat_message_id: 1)
  let heard_by_bot =
    sitting_bot.LineHeard(line: game_client.HeardLine(
      channel_type: 4,
      channel_id: 0,
      sender: "Zed Qu",
      text: "hello bot",
    ))
  let _before_the_end =
    events_until(events:, seen: [], done: list.contains(_, heard_by_bot))
  game_client.close(game: zed)
  login_support.stop(started)
  let _tally =
    open_wait.received(
      from: finished,
      what: "the bot to end when the server ends its connection",
    )
  assert_twelve_unjudged_lines(
    events: already_there.drained(
      from: events,
      because: "the bot sent each event before it gave its tally, which the test took",
    ),
    ended: "when the server ended its connection",
  )
}

// ---- a prepared bot ----

/// The equipment of a press of Charged Shot (Spell4Base 20684, class 4, level
/// 20) at faction 166, as the ability test above builds it.
fn charged_shot() -> sitting_bot.Equipment {
  sitting_bot.Equipment(
    known: fixture_known(),
    choice: ability.Choice(
      class_id: 4,
      level: 20,
      spell4_base_id: 20_684,
      name: "Charged Shot",
    ),
    faction_id: 166,
    options: sitting_bot.PressOptions(
      ability: "Charged Shot",
      at: "Zed Qu",
      every_s: 20,
    ),
  )
}

/// Every saved row of the bot's character and the account that holds it, as
/// text, so that any column or row changed shows.
fn bot_rows(pool: pog.Connection) -> List(String) {
  saved_rows(
    pool:,
    query: "select to_jsonb(c)::text from character c where name = 'Sitting Bot' union all select to_jsonb(i)::text from character_item i join character c using (character_id) where c.name = 'Sitting Bot' union all select to_jsonb(a)::text from account a where login_name = 'sitting-bot' order by 1",
    row: decode.at([0], decode.string),
  )
}

/// The class, faction and level of the bot's character.
fn bot_class(pool: pog.Connection) -> List(#(Int, Int, Int)) {
  saved_rows(
    pool:,
    query: "select class_id, faction_id, level from character where name = 'Sitting Bot'",
    row: {
      use class <- decode.field(0, decode.int)
      use faction <- decode.field(1, decode.int)
      use level <- decode.field(2, decode.int)
      decode.success(#(class, faction, level))
    },
  )
}

pub fn the_bots_prepare_run_creates_seats_and_equips_its_character_and_connects_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let pool = pool()
  insert_named(pool, "Zed Qu")
  assert bot_rows(pool) == [] as "no bot exists before the prepare run"
  // `prepare` is given no ports, so no connection can be made by it.
  let assert Ok(sitting_bot.Prepared(seat:, press:)) =
    sitting_bot.prepare(
      pool:,
      near: "Zed Qu",
      character_name: "Sitting Bot",
      equipment: charged_shot(),
    )
    as "the prepare run succeeds on a database with no bot"
  assert bot_row(pool) == #("Sitting Bot", 1387, 1100, 1.5, 2.5, 3.5)
    as "the bot's character is created and seated at the named character's place"
  assert seat.account.login_name == "sitting-bot"
    as "it is a character of the account sitting-bot"
  assert count(pool, "account where login_name = 'sitting-bot'") == 1
    as "the bot's account is made"
  assert bot_class(pool) == [#(4, 166, 20)]
    as "equipped: class 4, faction 166, the level that gives Charged Shot (the choice's)"
  assert press
    == option.Some(sitting_bot.Press(
      spell4_base_id: 20_684,
      at: "Zed Qu",
      every_ms: 20_000,
    ))
    as "the press the later run makes is given back"
}

pub fn a_bot_run_after_a_prepare_run_changes_no_row_of_the_prepared_character_before_login_test() -> Nil {
  use <- owned_test.run(10_000)
  let pool = pool()
  insert_named(pool, "Zed Qu")
  let assert Ok(sitting_bot.Prepared(seat: prepared, ..)) =
    sitting_bot.prepare(
      pool:,
      near: "Zed Qu",
      character_name: "Sitting Bot",
      equipment: charged_shot(),
    )
    as "the prepare run succeeds"
  let before = bot_rows(pool)
  assert before != [] as "the prepared bot has rows to compare"
  let assert Ok(_) =
    pog.query(
      "update character set world_zone_id = 1200, position_x = 90 where name = 'Zed Qu'",
    )
    |> pog.execute(pool)
    as "the target's saved place was changed between the two runs"
  let assert Ok(seat) =
    sitting_bot.prepared_seat(pool:, character_name: "Sitting Bot")
    as "the run after a prepare run finds the prepared bot"
  assert bot_rows(pool) == before
    as "no row of the bot's character, its items or its account changes before login"
  assert seat == prepared
    as "the bot logs in as the character the prepare run made, from the place it was prepared at, not the target's new place"
  assert sitting_bot.prepared_seat(pool:, character_name: "Nobody Here")
    == Error(sitting_bot.NoSuchCharacter(name: "Nobody Here"))
    as "a bot nothing prepared is refused, not made"
  assert count(pool, "character where name = 'Nobody Here'") == 0
    as "and nothing is made for it"
}

pub fn the_sitting_bots_ports_option_reads_three_ports_or_the_clients_own_test() -> Nil {
  use <- owned_test.run(10_000)
  let near = ["--near", "Jim"]
  // The expected ports are the client's own, which the server's listeners default to (STS
  // 6600, auth 23115, game 24000), or what the option says.
  let rows = [
    #(
      near,
      Ok(Ports(sts_port: 6600, auth_port: 23_115, game_port: 24_000)),
      "no option: the client's own ports",
    ),
    #(
      list.append(near, ["--ports", "16600,33115,34000"]),
      Ok(Ports(sts_port: 16_600, auth_port: 33_115, game_port: 34_000)),
      "three numbers, in the order STS, auth, game",
    ),
    #(
      list.append(["--ports", "1,65535,2"], near),
      Ok(Ports(sts_port: 1, auth_port: 65_535, game_port: 2)),
      "1 and 65535 are ports, whatever the order of the options",
    ),
    #(
      list.append(near, ["--ports", "16600,33115"]),
      Error(sitting_bot.NotPorts(text: "16600,33115")),
      "two numbers are not three ports",
    ),
    #(
      list.append(near, ["--ports", "16600,33115,34000,1"]),
      Error(sitting_bot.NotPorts(text: "16600,33115,34000,1")),
      "four numbers are not three ports",
    ),
    #(
      list.append(near, ["--ports", "a,b,c"]),
      Error(sitting_bot.NotPorts(text: "a,b,c")),
      "a word is not a port",
    ),
    #(
      list.append(near, ["--ports", "0,33115,34000"]),
      Error(sitting_bot.NotPorts(text: "0,33115,34000")),
      "port 0 is not a port the client connects to",
    ),
    #(
      list.append(near, ["--ports", "16600,33115,65536"]),
      Error(sitting_bot.NotPorts(text: "16600,33115,65536")),
      "65536 does not fit 16 bits",
    ),
    #(
      list.append(near, ["--ports", "1,2,3", "--ports", "4,5,6"]),
      Error(sitting_bot.PortsTwice),
      "two --ports options are refused, not the last taken",
    ),
    #(
      list.append(near, ["--ports"]),
      Error(sitting_bot.MissingValue(flag: "--ports")),
      "--ports with no value",
    ),
  ]
  list.each(rows, fn(row) {
    let #(arguments, expected, reason) = row
    assert result.map(sitting_bot.parse_arguments(arguments), fn(options) {
        options.ports
      })
      == expected
      as reason
  })
}

/// The place, the walk and the stage an argument list makes, for the rows that read
/// what a place run is.
fn run_of(
  arguments: List(String),
) -> Result(
  #(sitting_bot.Where, sitting_bot.Walk, sitting_bot.Stage),
  sitting_bot.Usage,
) {
  sitting_bot.parse_arguments(arguments)
  |> result.map(fn(options) { #(options.where, options.walk, options.stage) })
}

pub fn place_arguments_are_read_or_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // No client rule governs a tool's arguments: the text form, the default walk at a
  // place and the refusals with --prepare, --prepared and --press are this project's
  // own contract (marked guesses), which the module doc of the tool states.
  let place_text = "870,1217,-7835.5,-947.84,-320.55"
  let map_place =
    Place(
      world_id: 870,
      world_zone_id: 1217,
      x: -7835.5,
      y: -947.84,
      z: -320.55,
    )
  let at_the_map_place = sitting_bot.At(place: map_place)
  let long_whole = string.repeat("9", times: 400)
  let rows = [
    #(
      ["--place", place_text],
      Ok(#(at_the_map_place, sitting_bot.Stand, sitting_bot.PrepareAndSit)),
      "decimals are read as floats, and a place with no walk given stands",
    ),
    #(
      ["--place", "1387,1100,1,2,3"],
      Ok(#(
        sitting_bot.At(place: Place(
          world_id: 1387,
          world_zone_id: 1100,
          x: 1.0,
          y: 2.0,
          z: 3.0,
        )),
        sitting_bot.Stand,
        sitting_bot.PrepareAndSit,
      )),
      "whole numbers are read as floats: Erlang's float parse refuses \"5056\"",
    ),
    #(
      ["--place", "22,327,-5,-6,-7"],
      Ok(#(
        sitting_bot.At(place: Place(
          world_id: 22,
          world_zone_id: 327,
          x: -5.0,
          y: -6.0,
          z: -7.0,
        )),
        sitting_bot.Stand,
        sitting_bot.PrepareAndSit,
      )),
      "a minus sign on a whole number",
    ),
    #(
      ["--walk", "circle", "--place", place_text],
      Ok(#(
        at_the_map_place,
        sitting_bot.client_circle,
        sitting_bot.PrepareAndSit,
      )),
      "a place may circle, and the order of the options does not matter",
    ),
    #(
      ["--place", place_text, "--walk", "stand"],
      Ok(#(at_the_map_place, sitting_bot.Stand, sitting_bot.PrepareAndSit)),
      "stand is a walk that may be given",
    ),
    #(
      ["--place", place_text, "--walk", "follow"],
      Error(sitting_bot.FollowNeedsNear),
      "follow replays a named character, and a place names none",
    ),
    #(
      ["--place", "1,2,3,4"],
      Error(sitting_bot.NotAPlace(text: "1,2,3,4")),
      "four fields",
    ),
    #(
      ["--place", "1,2,3,4,5,6"],
      Error(sitting_bot.NotAPlace(text: "1,2,3,4,5,6")),
      "six fields",
    ),
    #(["--place", ""], Error(sitting_bot.NotAPlace(text: "")), "a blank"),
    #(
      ["--place", "1,2,,4,5"],
      Error(sitting_bot.NotAPlace(text: "1,2,,4,5")),
      "a blank field",
    ),
    #(
      ["--place", "a,2,3,4,5"],
      Error(sitting_bot.NotAPlace(text: "a,2,3,4,5")),
      "a letter in the world",
    ),
    #(
      ["--place", "1,2,3,4,x"],
      Error(sitting_bot.NotAPlace(text: "1,2,3,4,x")),
      "a letter in z",
    ),
    #(
      ["--place", "1, 2,3,4,5"],
      Error(sitting_bot.NotAPlace(text: "1, 2,3,4,5")),
      "a space",
    ),
    #(
      ["--place", "1,2,3,4,1e3"],
      Error(sitting_bot.NotAPlace(text: "1,2,3,4,1e3")),
      "an exponent is no form of the text",
    ),
    #(
      ["--place", "1,2,3.,4,5"],
      Error(sitting_bot.NotAPlace(text: "1,2,3.,4,5")),
      "a point with no digit after it",
    ),
    #(
      ["--place", "1.5,2,3,4,5"],
      Error(sitting_bot.NotAPlace(text: "1.5,2,3,4,5")),
      "a world is a whole number",
    ),
    #(
      ["--place", "1,2," <> long_whole <> ",4,5"],
      Error(sitting_bot.NotAPlace(text: "1,2," <> long_whole <> ",4,5")),
      "a whole number of 400 digits is more than any float holds: no place, not a crash",
    ),
    #(
      ["--place", place_text, "--place", place_text],
      Error(sitting_bot.PlaceTwice),
      "two --place options are refused, not the last taken",
    ),
    #(
      ["--place", place_text, "--near", "Zed Qu"],
      Error(sitting_bot.NearAndPlace),
      "both --near and --place, the place first",
    ),
    #(
      ["--near", "Zed Qu", "--place", place_text],
      Error(sitting_bot.NearAndPlace),
      "both --near and --place, the name first",
    ),
    #(["--place"], Error(sitting_bot.MissingValue(flag: "--place")), "no value"),
    #([], Error(sitting_bot.MissingNear), "neither --near nor --place"),
    #(
      ["--minutes", "5"],
      Error(sitting_bot.MissingNear),
      "other options and neither --near nor --place",
    ),
    #(
      ["--place", place_text, "--prepare"],
      Error(sitting_bot.PlaceIsForTheFullRun),
      "--prepare would seat nothing and --place is the seat",
    ),
    #(
      ["--place", place_text, "--prepared"],
      Error(sitting_bot.PlaceIsForTheFullRun),
      "--prepared would take the place from a seat already made, and ignore this one",
    ),
    #(
      ["--place", place_text, "--press", "Blast", "--at", "Zed Qu"],
      Error(sitting_bot.PlaceIsForTheFullRun),
      "--press is for a bot beside the player it presses at",
    ),
    #(
      ["--near", "Zed Qu", "--walk", "stand"],
      Ok(#(
        sitting_bot.Beside(name: "Zed Qu"),
        sitting_bot.Stand,
        sitting_bot.PrepareAndSit,
      )),
      "a bot beside a character may stand",
    ),
  ]
  list.each(rows, fn(row) {
    let #(arguments, expected, reason) = row
    assert run_of(arguments) == expected as reason
  })
  let assert Ok(options) =
    sitting_bot.parse_arguments([
      "--place",
      place_text,
      "--as",
      "Place Bot",
      "--minutes",
      "7",
      "--ports",
      "1,2,3",
    ])
  assert options.bot_name == "Place Bot"
    && options.minutes == 7
    && options.ports == Ports(sts_port: 1, auth_port: 2, game_port: 3)
    && options.press == option.None
    as "the other options read as they do beside a character"
}

pub fn the_near_arguments_the_soak_script_passes_parse_as_before_test() -> Nil {
  use <- owned_test.run(10_000)
  // The soak script (scripts/workflow/soak/run.sh) starts each bot with these: the
  // options are what the parse gave before --place, a bot beside the character that
  // follows, 2 s behind, when no walk is given.
  let soak_ports = Ports(sts_port: 16_600, auth_port: 33_115, game_port: 34_000)
  let near = sitting_bot.Beside(name: "Zed Qu")
  assert sitting_bot.parse_arguments([
      "--near", "Zed Qu", "--as", "Soak Bot 1", "--walk", "circle", "--minutes",
      "30", "--prepare", "--ports", "16600,33115,34000",
    ])
    == Ok(sitting_bot.Options(
      where: near,
      minutes: 30,
      walk: sitting_bot.client_circle,
      bot_name: "Soak Bot 1",
      press: option.None,
      stage: sitting_bot.PrepareOnly,
      faction: option.None,
      level: option.None,
      trainer: False,
      equip: False,
      drop: option.None,
      hunt: option.None,
      loot: False,
      weapons_of: option.None,
      equip_answers: option.None,
      ports: soak_ports,
    ))
    as "the soak's prepare run"
  assert sitting_bot.parse_arguments([
      "--near", "Zed Qu", "--as", "Soak Bot 1", "--walk", "circle", "--minutes",
      "30", "--prepared", "--ports", "16600,33115,34000",
    ])
    == Ok(sitting_bot.Options(
      where: near,
      minutes: 30,
      walk: sitting_bot.client_circle,
      bot_name: "Soak Bot 1",
      press: option.None,
      stage: sitting_bot.SitPrepared,
      faction: option.None,
      level: option.None,
      trainer: False,
      equip: False,
      drop: option.None,
      hunt: option.None,
      loot: False,
      weapons_of: option.None,
      equip_answers: option.None,
      ports: soak_ports,
    ))
    as "the soak's prepared run"
  assert sitting_bot.parse_arguments(["--near", "Zed Qu"])
    == Ok(sitting_bot.Options(
      where: near,
      minutes: 30,
      walk: sitting_bot.Follow(delay_ms: 2000),
      bot_name: "Sitting Bot",
      press: option.None,
      stage: sitting_bot.PrepareAndSit,
      faction: option.None,
      level: option.None,
      trainer: False,
      equip: False,
      drop: option.None,
      hunt: option.None,
      loot: False,
      weapons_of: option.None,
      equip_answers: option.None,
      ports: Ports(sts_port: 6600, auth_port: 23_115, game_port: 24_000),
    ))
    as "a bot beside a character follows 2 s behind when no walk is given"
}

/// The faction and the level an argument list asks for.
fn faction_and_level_of(
  arguments: List(String),
) -> Result(#(option.Option(Int), option.Option(Int)), sitting_bot.Usage) {
  sitting_bot.parse_arguments(arguments)
  |> result.map(fn(options) { #(options.faction, options.level) })
}

pub fn faction_and_level_arguments_are_read_or_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // No client rule governs a tool's arguments: that --faction takes the Faction2 id (166,
  // the Dominion, or 167, the Exiles), that --level takes a whole number, and the
  // refusals with --prepare, --prepared and --press are this project's own contract
  // (marked guesses), which the module doc of the tool states. The arguments read as
  // whole numbers here; which numbers the client's tables allow is the seat rule's
  // check (`seat_rule_test`).
  let near = ["--near", "Zed Qu"]
  let with = fn(more: List(String)) { list.append(near, more) }
  let rows = [
    #(
      with(["--faction", "166"]),
      Ok(#(option.Some(166), option.None)),
      "the Dominion's Faction2 id, with no level",
    ),
    #(
      with(["--faction", "167"]),
      Ok(#(option.Some(167), option.None)),
      "the Exiles' Faction2 id",
    ),
    #(
      with(["--level", "1"]),
      Ok(#(option.None, option.Some(1))),
      "the lowest level, with no faction",
    ),
    #(
      with(["--level", "50"]),
      Ok(#(option.None, option.Some(50))),
      "the highest level",
    ),
    #(
      with(["--level", "10", "--faction", "166"]),
      Ok(#(option.Some(166), option.Some(10))),
      "both, in either order",
    ),
    #(
      [
        "--place",
        "870,1217,-7835.5,-947.84,-320.55",
        "--faction",
        "167",
        "--level",
        "7",
      ],
      Ok(#(option.Some(167), option.Some(7))),
      "a place run is a full run, so it takes both",
    ),
    #(
      with([]),
      Ok(#(option.None, option.None)),
      "neither is given: the bot's faction and level stay as they are",
    ),
    #(
      with(["--faction", "165"]),
      Ok(#(option.Some(165), option.None)),
      "a whole number is read; the table check refuses 165, which no CharacterCreation row names",
    ),
    #(
      with(["--faction", "0"]),
      Ok(#(option.Some(0), option.None)),
      "a whole number is read; the table check refuses 0",
    ),
    #(
      with(["--faction", "-1"]),
      Ok(#(option.Some(-1), option.None)),
      "a minus sign is read; the table check refuses -1",
    ),
    #(
      with(["--faction", "168"]),
      Ok(#(option.Some(168), option.None)),
      "a whole number is read; the table check refuses 168",
    ),
    #(
      with(["--level", "0"]),
      Ok(#(option.None, option.Some(0))),
      "a whole number is read; the table check refuses 0",
    ),
    #(
      with(["--level", "51"]),
      Ok(#(option.None, option.Some(51))),
      "a whole number is read; the table check refuses 51, above the highest level",
    ),
    #(
      with(["--level", "-1"]),
      Ok(#(option.None, option.Some(-1))),
      "a minus sign is read; the table check refuses -1",
    ),
    #(
      with(["--faction", "Dominion"]),
      Error(sitting_bot.NotAFaction(text: "Dominion")),
      "a word is refused: the faction is the Faction2 id, not its name",
    ),
    #(
      with(["--faction", ""]),
      Error(sitting_bot.NotAFaction(text: "")),
      "a blank faction",
    ),
    #(
      with(["--faction", "166.5"]),
      Error(sitting_bot.NotAFaction(text: "166.5")),
      "a faction is a whole number",
    ),
    #(
      with(["--level", "ten"]),
      Error(sitting_bot.NotALevel(text: "ten")),
      "a word is no level",
    ),
    #(
      with(["--level", ""]),
      Error(sitting_bot.NotALevel(text: "")),
      "a blank level",
    ),
    #(
      with(["--level", "1.5"]),
      Error(sitting_bot.NotALevel(text: "1.5")),
      "a level is a whole number",
    ),
    #(
      with(["--faction"]),
      Error(sitting_bot.MissingValue(flag: "--faction")),
      "--faction with no value",
    ),
    #(
      with(["--level"]),
      Error(sitting_bot.MissingValue(flag: "--level")),
      "--level with no value",
    ),
    #(
      with(["--faction", "166", "--faction", "167"]),
      Error(sitting_bot.FactionTwice),
      "two --faction options are refused, not the last taken",
    ),
    #(
      with(["--faction", "166", "--faction", "166"]),
      Error(sitting_bot.FactionTwice),
      "two --faction options are refused whatever their values",
    ),
    #(
      with(["--level", "1", "--level", "2"]),
      Error(sitting_bot.LevelTwice),
      "two --level options are refused, not the last taken",
    ),
    #(
      with(["--faction", "166", "--prepare"]),
      Error(sitting_bot.FactionAndLevelAreForTheFullRun),
      "--prepare is the preparation, not the sitting, and --faction is for the full run",
    ),
    #(
      with(["--level", "10", "--prepare"]),
      Error(sitting_bot.FactionAndLevelAreForTheFullRun),
      "--level with --prepare",
    ),
    #(
      with(["--faction", "166", "--prepared"]),
      Error(sitting_bot.FactionAndLevelAreForTheFullRun),
      "--prepared sits a bot already prepared, and --faction would change it after its preparation",
    ),
    #(
      with(["--level", "10", "--prepared"]),
      Error(sitting_bot.FactionAndLevelAreForTheFullRun),
      "--level with --prepared",
    ),
    #(
      with(["--faction", "166", "--press", "Blast", "--at", "Zed Qu"]),
      Error(sitting_bot.FactionAndLevelAreForTheFullRun),
      "--press makes the bot a class, a level and a faction of its own",
    ),
    #(
      with(["--level", "10", "--press", "Blast", "--at", "Zed Qu"]),
      Error(sitting_bot.FactionAndLevelAreForTheFullRun),
      "--level with --press",
    ),
  ]
  list.each(rows, fn(row) {
    let #(arguments, expected, reason) = row
    assert faction_and_level_of(arguments) == expected as reason
  })
}

pub fn the_trainer_flag_is_for_the_full_run_and_nothing_else_test() -> Nil {
  use <- owned_test.run(5000)
  // The flag asks for the trainer check in a run that sits: it takes the walk, the faction and
  // the level, and the preparation, the prepared run and the press, which seat or equip the
  // bot by another way, are refused with it. The sentences and the combinations are this
  // tool's own choice.
  let trainer_of = fn(arguments) {
    sitting_bot.parse_arguments(arguments)
    |> result.map(fn(options) { options.trainer })
  }
  let place = "--place 1387,1100,1.5,2.5,3.5" |> string.split(" ")
  let near = ["--near", "Zed Qu"]
  assert trainer_of(
      list.append(place, ["--faction", "166", "--level", "10", "--trainer"]),
    )
    == Ok(True)
    as "a bot at a place takes the faction, the level and the flag"
  assert trainer_of(list.append(near, ["--trainer"])) == Ok(True)
    as "a bot beside a character takes the flag"
  assert trainer_of(near) == Ok(False) as "the flag is off unless given"
  list.each(
    [
      ["--prepare"],
      ["--prepared"],
      ["--press", "Blast", "--at", "Zed Qu"],
    ],
    fn(other) {
      assert trainer_of(list.flatten([near, ["--trainer"], other]))
        == Error(sitting_bot.TrainerIsForTheFullRun)
        as "the flag is refused with a run that is not the full one"
    },
  )
}

pub fn a_place_schedule_has_no_whisper_and_stand_has_no_move_test() -> Nil {
  use <- owned_test.run(10_000)
  // The whisper is to the character the bot sits beside; a place names none. The
  // client sends no movement for a standing player (opcode.0x637), so a standing
  // schedule is a walk with no move; the run itself is proven on a server in
  // a_standing_bot_sends_no_movement_and_a_circling_bot_does_the_same_run_test.
  let place =
    sitting_bot.At(place: Place(
      world_id: 870,
      world_zone_id: 1217,
      x: -7835.5,
      y: -947.84,
      z: -320.55,
    ))
  let beside = sitting_bot.Beside(name: "Zed Qu")
  let whisper =
    option.Some(sitting_bot.Whispering(to: "Zed Qu", every_ms: 30_000))
  let rows = [
    #(
      sitting_bot.client_schedule(
        walk: sitting_bot.Follow(delay_ms: 2000),
        where: beside,
      ),
      sitting_bot.Schedule(
        walk: sitting_bot.Follow(delay_ms: 2000),
        chat_every_ms: 10_000,
        whisper:,
        press: option.None,
        checks: [],
      ),
      "beside a character: the whisper goes to that character every 30 s",
    ),
    #(
      sitting_bot.client_schedule(
        walk: sitting_bot.client_circle,
        where: beside,
      ),
      sitting_bot.Schedule(
        walk: sitting_bot.client_circle,
        chat_every_ms: 10_000,
        whisper:,
        press: option.None,
        checks: [],
      ),
      "beside a character, circling: the same whisper",
    ),
    #(
      sitting_bot.client_schedule(walk: sitting_bot.Stand, where: place),
      sitting_bot.Schedule(
        walk: sitting_bot.Stand,
        chat_every_ms: 10_000,
        whisper: option.None,
        press: option.None,
        checks: [],
      ),
      "at a place, standing: chat lines and no whisper and no move",
    ),
    #(
      sitting_bot.client_schedule(walk: sitting_bot.client_circle, where: place),
      sitting_bot.Schedule(
        walk: sitting_bot.client_circle,
        chat_every_ms: 10_000,
        whisper: option.None,
        press: option.None,
        checks: [],
      ),
      "at a place, circling: a move every 125 ms and no whisper",
    ),
  ]
  list.each(rows, fn(row) {
    let #(schedule, expected, reason) = row
    assert schedule == expected as reason
  })
}

// ---- the creatures the sitting bot is shown ----

/// The place the creature frames stand at: the frames' own, which no test here reads.
fn frame_place() -> start_place.Place {
  place_support.at(world_id: 3460, world_zone_id: 6009, x: 1.0, y: 2.0, z: 3.0)
}

/// The 0x262 of the ghost `unit_id`: the type 23 vector `combat_message_vector_test`
/// pins to the codec, under another unit id.
fn ghost_created(unit_id unit_id: Int) -> Frame {
  let assert Ok(ghost) =
    unit_create_ghost.decode(message_support.hex(
      "02 10 00 00 17 c2 81 41 01 c1 80 40 40 26 a0 10 04 20 06 00 02 30 04 40 06 30 44 18 17 16 15 14 13 12 11 04 47 00 64 00 15 50 4e 4c 4a 48 46 44 42 02 9a 19 99 98 aa 00 00 00 00 00 00 08 01 00 38 30 0c 00 ad 45 0c 00 6c 3a c4 01 00 00 ff 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 38 05 4e 01 00 00 00 00 00 00 00 00 00 00 00 00 04 00 00 00 00 00 00 00 00 00 04 00 00 00 00 00 00 00 00 00 00 00 00",
    ))
    as "the vector is a ghost's creation"
  let assert Ok(body) =
    unit_create_ghost.encode(
      unit_create_ghost.UnitCreateGhost(..ghost, unit_id:),
    )
    as "the ghost's creation encodes"
  Frame(message_id: 0x0262, body:)
}

/// The 0x262 of a Holoring, a static object, as the unit `unit_id`.
fn object_created(unit_id unit_id: Int) -> Frame {
  frames.object_created_frame(unit: static_object.create(
    object: spawn_support.holoring(number: 1, place: frame_place()),
    unit_id:,
    stand: option.None,
    server_time_estimate_start: 0,
  ))
}

/// What the bot's read step makes of the frames in order: each event of a frame
/// goes through `sitting_bot.booked` at time 0, which gives the book and the event
/// the bot goes on with. No test that reads the frames this way asks for the time.
fn read_by_bot(
  frames frames: List(Frame),
) -> #(creature_book.Book, List(sitting_bot.Event)) {
  list.fold(frames, #(creature_book.new(), []), fn(state, frame) {
    list.fold(sitting_bot.events_of(frame), state, fn(state, event) {
      let #(book, events) = state
      let #(book, event) = sitting_bot.booked(creatures: book, event:, at_ms: 0)
      #(book, list.append(events, [event]))
    })
  })
}

pub fn a_creature_0x0262_frame_gives_a_creature_event_and_other_units_give_none_test() -> Nil {
  use <- owned_test.run(5000)
  let battlebot =
    tutorial_bot_support.created_creature(unit_id: 449, creature_id: 24_099)
  assert sitting_bot.events_of(battlebot)
    == [sitting_bot.CreatureShown(unit_id: 449, creature_id: 24_099)]
    as "a creature's 0x262 gives one creature event with its unit and its Creature2 id"
  assert sitting_bot.events_of(unit_support.player_created_frame(
      unit_id: 449,
      place: frame_place(),
    ))
    == [sitting_bot.UnitShown(unit_id: 449, name: "Roxo Stompstone")]
    as "a player's 0x262 gives its unit event and no creature event"
  assert sitting_bot.events_of(ghost_created(unit_id: 449)) == []
    as "a ghost's 0x262 gives no creature event"
  assert sitting_bot.events_of(object_created(unit_id: 449)) == []
    as "a static object's 0x262 gives no creature event"
  assert sitting_bot.events_of(unit_frame.unit_removed_frame(unit_id: 449))
    == [sitting_bot.UnitRemoved(unit_id: 449)]
    as "a 0x355 gives the unit's removal"
  let #(book, events) = read_by_bot(frames: [battlebot])
  assert creature_book.creature_of(book:, unit_id: 449) == Ok(24_099)
    as "a creature frame, read as the bot reads it, books the creature under its unit"
  assert events
    == [sitting_bot.CreatureShown(unit_id: 449, creature_id: 24_099)]
    as "a creature the book does not hold goes on as shown"
  let #(book, events) =
    read_by_bot(frames: [
      battlebot,
      tutorial_bot_support.created_creature(unit_id: 449, creature_id: 25_676),
    ])
  assert events
    == [
      sitting_bot.CreatureShown(unit_id: 449, creature_id: 24_099),
      sitting_bot.CreatureRepeated(
        unit_id: 449,
        creature_id: 25_676,
        kept: 24_099,
      ),
    ]
    as "a unit shown again while the book holds it goes on as a repeat that names the creature kept"
  assert creature_book.creature_of(book:, unit_id: 449) == Ok(24_099)
    as "the first creature stays in the book"
  let #(book, _events) =
    read_by_bot(frames: [
      battlebot,
      unit_support.player_created_frame(unit_id: 450, place: frame_place()),
      unit_frame.unit_removed_frame(unit_id: 449),
    ])
  assert creature_book.creature_of(book:, unit_id: 449) == Error(Nil)
    as "the unit's 0x355 drops it from the book"
  let #(book, events) =
    read_by_bot(frames: [
      battlebot,
      unit_frame.unit_removed_frame(unit_id: 449),
      tutorial_bot_support.created_creature(unit_id: 449, creature_id: 25_676),
    ])
  assert creature_book.creature_of(book:, unit_id: 449) == Ok(25_676)
    as "a unit id shown again after its 0x355 books the new creature"
  assert list.last(events)
    == Ok(sitting_bot.CreatureShown(unit_id: 449, creature_id: 25_676))
    as "a unit id shown again after its 0x355 is not a repeat"
}

// Whole server: the server's own 0x0262 of a creature reaches the bot's log through its read loop; no layer below holds the server's picture, the socket and the read loop together
pub fn a_creature_the_server_shows_the_bot_reaches_the_book_and_the_log_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  // A Megatech Battlebot (Creature2 24099) 3 from the place the bot is seated at.
  let battlebot =
    creature_spawn.Spawn(
      ..spawn_support.megatech_battlebot(),
      place: beast_place(x: 1.5, z: 0.5),
    )
  let started =
    world_with_spawns(
      spawns: [battlebot],
      tables: fixture_tables.shared(),
      time:,
    )
  let #(zed, zed_character) =
    new_player(started:, number: 1, character_name: "Zed Qu")
  send_play(game: zed, character_id: zed_character)
  let #(_burst, _zed_have) = game_client.read_entry_kept(game: zed, have: <<>>)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(seat) = sitting_bot.seat(pool:, near: "Zed Qu")
    as "the bot is seated near the player"
  let events = process.new_subject()
  let finished = process.new_subject()
  let bot =
    process.spawn_unlinked(fn() {
      process.send(
        finished,
        sitting_bot.sit(
          ports: login_support.ports(started),
          seat:,
          where: sitting_bot.Beside(name: "Zed Qu"),
          schedule: sitting_bot.Schedule(
            walk: sitting_bot.client_circle,
            chat_every_ms: 300,
            whisper: option.Some(sitting_bot.Whispering(
              to: "Zed Qu",
              every_ms: 600,
            )),
            press: option.None,
            checks: [],
          ),
          // Past the test's deadline: only the stop can end the bot inside it.
          names: fixture_names(),
          routes: no_routes(),
          for_ms: 300_000,
          report: fn(event) { process.send(events, event) },
        ),
      )
    })
  // The bot is in the map once the server answers its first line. The server then
  // settles on the driven clock, so what it tells the bot of the creature is
  // written by the time the player says a line: the bot hears that line after it,
  // and the verdict is read from what the bot reported up to that line.
  let first =
    events_until(events:, seen: [], done: fn(seen) {
      list.any(seen, fn(event) {
        case event {
          sitting_bot.LineAccepted(..) -> True
          _ -> False
        }
      })
    })
  driven_time.wait_until_quiet(time)
  game_client.say(game: zed, text: "hello bot", chat_message_id: 1)
  let heard_by_bot =
    sitting_bot.LineHeard(line: game_client.HeardLine(
      channel_type: 4,
      channel_id: 0,
      sender: "Zed Qu",
      text: "hello bot",
    ))
  let seen =
    events_until(events:, seen: list.reverse(first), done: fn(seen) {
      list.contains(seen, heard_by_bot)
    })
  let creatures =
    list.filter_map(seen, fn(event) {
      case event {
        sitting_bot.CreatureShown(creature_id:, ..) -> Ok(creature_id)
        _ -> Error(Nil)
      }
    })
  assert creatures == [24_099]
    as "the bot reports one creature, the Megatech Battlebot's Creature2 id"
  sitting_bot.request_stop(bot)
  let _tally =
    open_wait.received(
      from: finished,
      what: "the bot to end when asked to stop",
    )
  game_client.close(game: zed)
  login_support.stop(started)
}

/// The hunt events among the bot's events, in the order the bot reported them.
fn hunt_sends_of(events events: List(sitting_bot.Event)) -> List(hunt.Send) {
  list.filter_map(events, fn(event) {
    case event {
      sitting_bot.HuntSent(send:) -> Ok(send)
      _ -> Error(Nil)
    }
  })
}

/// What the test waits for while the bot hunts: an event it reports, or the end of its sitting.
type HuntWait {
  Reported(sitting_bot.Event)
  SittingEnded
}

/// Runs the server's clock a second and reads what the bot reported while it ran, again for
/// as long as it reported something and `done` does not hold: a bot waits for the clock after
/// it reports, so a test that reads an event without running the clock for it waits for a
/// bot that waits for the clock. Gives `seen` with what was read, the newest first.
fn clock_run_until_quiet(
  events events: process.Subject(sitting_bot.Event),
  time time: driven_time.Time,
  seen seen: List(sitting_bot.Event),
  done done: fn(List(sitting_bot.Event)) -> Bool,
) -> List(sitting_bot.Event) {
  driven_time.advance(time:, ms: 1000)
  let later =
    already_there.drained(
      from: events,
      because: "the test reads what the bot reported while the server's clock ran",
    )
  let seen = list.append(list.reverse(later), seen)
  case later, done(seen) {
    [], _ | _, True -> seen
    _, False -> clock_run_until_quiet(events:, time:, seen:, done:)
  }
}

/// Every event the bot reports, in order, up to the first for which `done` holds of what has
/// been seen so far. The server's clock runs a second after each event the bot reports, so
/// the server answers what the bot has sent; the bot's own events pace the test. The test
/// fails when the bot's sitting ends first or `rounds` events pass.
fn events_while_time_runs(
  events events: process.Subject(sitting_bot.Event),
  finished finished: process.Subject(sitting_bot.Tally),
  time time: driven_time.Time,
  seen seen: List(sitting_bot.Event),
  rounds rounds: Int,
  done done: fn(List(sitting_bot.Event)) -> Bool,
) -> List(sitting_bot.Event) {
  case done(seen), rounds {
    True, _ -> list.reverse(seen)
    False, 0 ->
      panic as "the bot's hunt did not end within the events the test allows"
    False, _ ->
      case
        open_wait.selected(
          selector: process.new_selector()
            |> process.select_map(events, Reported)
            |> process.select_map(finished, fn(_tally) { SittingEnded }),
          what: "the bot's report of what the test waits for, or the end of its sitting",
        )
      {
        SittingEnded -> panic as "the bot's sitting ended before its hunt did"
        Reported(event) ->
          events_while_time_runs(
            events:,
            finished:,
            time:,
            seen: clock_run_until_quiet(
              events:,
              time:,
              seen: [event, ..seen],
              done:,
            ),
            rounds: rounds - 1,
            done:,
          )
      }
  }
}

// Whole server: the bot's sends and the server's cast and death frames are judged together on the bot's socket, which no layer below holds
pub fn a_hunting_bot_draws_targets_auto_attacks_and_kills_a_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  // A Megatech Battlebot (Creature2 24099) with 1 health, 3 from the place the bot is
  // seated at, that does not respawn inside the test: one press of the bot's armed attack
  // kills it.
  let battlebot =
    creature_spawn.Spawn(
      ..spawn_support.megatech_battlebot(),
      health: 1,
      place: beast_place(x: 1.5, z: 0.5),
    )
  let started =
    game_wire_support.world_with_spawns_respawning(
      spawns: [battlebot],
      respawn_ms: 3_600_000,
      tables: fixture_tables.shared(),
      time:,
    )
  let #(zed, zed_character) =
    new_player(started:, number: 1, character_name: "Zed Qu")
  send_play(game: zed, character_id: zed_character)
  let #(_burst, _zed_have) = game_client.read_entry_kept(game: zed, have: <<>>)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(seat) = sitting_bot.seat(pool:, near: "Zed Qu")
    as "the bot is seated near the player"
  // The bot is a Medic (class 4), whose armed attack 55533 the server plans; the bot's
  // own options give no class.
  let assert Ok(_) =
    pog.query("update character set class_id = 4 where name = 'Sitting Bot'")
    |> pog.execute(pool)
    as "the bot's character is made a Medic"
  let events = process.new_subject()
  let finished = process.new_subject()
  // The hunt is timed by the driven clock the server runs on, as the test moves it: the stop
  // check judges that no press follows the last one for 3 s of that clock, which the test moves
  // on after the sheathe, and then asks the bot to stop.
  let bot =
    process.spawn_unlinked(fn() {
      process.send(
        finished,
        sitting_bot.sit(
          ports: login_support.ports(started),
          seat:,
          where: sitting_bot.Beside(name: "Zed Qu"),
          schedule: sitting_bot.Schedule(
            walk: sitting_bot.Stand,
            chat_every_ms: 300_000,
            whisper: option.None,
            press: option.None,
            checks: [
              sitting_bot.HuntCheck(
                sitting_bot.HuntDuty(
                  creature_id: option.Some(24_099),
                  weapons_of: option.None,
                  loot: False,
                  every_ms: 250,
                  clock: fn() { driven_time.now(time:).monotonic_ms },
                ),
              ),
            ],
          ),
          names: fixture_names(),
          routes: no_routes(),
          for_ms: 600_000,
          report: fn(event) { process.send(events, event) },
        ),
      )
    })
  let seen =
    events_while_time_runs(
      events:,
      finished:,
      time:,
      seen: [],
      rounds: 200,
      done: fn(seen) {
        list.contains(hunt_sends_of(list.reverse(seen)), hunt.SheatheWeapons)
      },
    )
  driven_time.advance(time:, ms: 3500)
  sitting_bot.request_stop(bot)
  let sends = hunt_sends_of(seen)
  let assert [hunt.DrawWeapons, hunt.SetTarget(unit_id: target), ..after] =
    sends
    as "the bot draws its weapons, then targets the creature it was shown"
  assert list.contains(
    seen,
    sitting_bot.CreatureShown(unit_id: target, creature_id: 24_099),
  )
    as "the unit the bot targets is the Battlebot the server showed it"
  let assert [hunt.Attack, ..after_the_first_attack] = after
    as "the first auto-attack follows the target"
  assert list.all(after_the_first_attack, fn(send) {
    send == hunt.Attack
    || send == hunt.ClearTarget
    || send == hunt.SheatheWeapons
  })
    as "after the first press the bot sends presses, then its clear and its sheathe"
  assert list.drop(sends, list.length(sends) - 2)
    == [hunt.ClearTarget, hunt.SheatheWeapons]
    as "the bot clears its target and sheathes after the death, and sends nothing after"
  let casts =
    list.filter_map(seen, fn(event) {
      case event {
        sitting_bot.EffectReceived(effects.CastStarted(
          spell4_id:,
          caster_unit_id:,
          ..,
        )) -> Ok(#(spell4_id, caster_unit_id))
        _ -> Error(Nil)
      }
    })
  assert list.any(casts, fn(cast) { cast.0 == 55_533 && cast.1 != target })
    as "the server starts the Medic's armed attack 55533 with the bot's unit as its caster"
  assert list.any(seen, fn(event) {
    case event {
      sitting_bot.EffectReceived(effects.CastWent(rows:, ..)) ->
        list.any(rows, fn(row) { row.0 == target })
      _ -> False
    }
  })
    as "the server's cast goes off at the creature's unit"
  let _tally =
    open_wait.received(
      from: finished,
      what: "the bot to end when its time is up",
    )
  let drained =
    already_there.drained(
      from: events,
      because: "the bot sent each event before it gave its tally, which the test took",
    )
  assert hunt_sends_of(drained) == []
    as "no press, clear or sheathe goes after the sheathe"
  let lines =
    list.filter_map(drained, fn(event) {
      case event {
        sitting_bot.Checked(line:) ->
          case string.starts_with(line, "hunt ") {
            True -> Ok(line)
            False -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    })
  assert list.filter(drained, fn(event) {
      case event {
        sitting_bot.Checked(line:) -> string.starts_with(line, "loot ")
        sitting_bot.LootSent(..) -> True
        _ -> False
      }
    })
    == []
    as "a hunt without the loot flag prints no loot line and sends no take or vacuum"
  assert list.all(seen, fn(event) {
    case event {
      sitting_bot.LootSent(..) -> False
      _ -> True
    }
  })
    as "none of its events is a loot send"
  assert list.map(lines, fn(line) {
      let assert Ok(#(verdict, _reason)) = string.split_once(line, ". ")
        as "a check's line is its name and verdict, then its reason"
      verdict
    })
    == [
      "hunt target: PASS",
      "hunt weapons: NOT SEEN",
      "hunt auto-attack: PASS",
      "hunt stop: PASS",
      "hunt kill: PASS",
    ]
    as "the target, auto-attack, stop and kill lines say PASS, in order, and the weapons line says NOT SEEN, since no second bot watched it"
  game_client.close(game: zed)
  login_support.stop(started)
}

/// What the loot sent, in order, from the events the bot reported.
fn loot_sends_of(events events: List(sitting_bot.Event)) -> List(loot.Send) {
  list.filter_map(events, fn(event) {
    case event {
      sitting_bot.LootSent(send:) -> Ok(send)
      _ -> Error(Nil)
    }
  })
}

// Whole server: the bot's walk and sends, the server's holder and its 0x0111 and 0x08A5 frames are judged together on the bot's socket, which no layer below holds
pub fn a_looting_bot_takes_one_drop_then_vacuums_the_rest_through_the_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  // Two Megatech Battlebots (Creature2 24099) near the place the bot is seated at, that do not
  // respawn inside the test. The hunt holds the lowest unit id it has been shown when it
  // looks, so which of the two it holds first is the order the server shows them in, which
  // the test does not set. The armed attack strikes every creature in its reach, whichever
  // the bot holds, and the hunt counts the death of any Battlebot after its first press. The
  // near one has 1 health: it dies of the first press, whether it is the one held or not. The
  // far one has more health, so it dies of the presses that follow. Either order of showing
  // gives two kills, so the test asserts what holds in both: one take, then one vacuum.
  // The creature's drop list holds one item, stimpack 14838, whichever the connection's seed
  // is, as in `game_wire_loot_test`: each kill the bot makes puts that item at its corpse, and
  // then its money. The take names the first kill's item, its lowest loot id. The vacuum takes
  // the rest: the first kill's money and the second kill's item, and the second kill's money
  // too when the bot has read its notice by the step that vacuums, which the test does not set.
  let battlebot = fn(number, z, health) {
    creature_spawn.Spawn(
      ..spawn_support.megatech_battlebot(),
      id: spawn_id.SpawnId(number),
      health:,
      place: beast_place(x: 1.5, z:),
    )
  }
  let assert Ok(lists) =
    creature_drop.select(
      rows: [
        creature_drop.Row(
          creature_id: 24_099,
          list_id: 1,
          kills: 20,
          rank_guess: False,
          item2_id: option.Some(14_838),
          drops: option.Some(3),
        ),
      ],
      tables: character_tables.shared(),
    )
    as "the planted list is of rows the tables hold"
  let started =
    login_support.start_with(time:, change: fn(settings) {
      let made =
        connection_state.Settings(
          ..settings.game.settings(),
          tables: fixture_tables.shared(),
          drops: lists,
        )
      server.Settings(
        ..settings,
        game: server.Served(..settings.game, settings: fn() { made }),
        world: server.World(
          ..settings.world,
          spawns: spawn_support.key_in(
            world_id: 1387,
            spawns: [battlebot(1, 1.5, 1), battlebot(2, -10.5, 20)],
            respawn_ms: 3_600_000,
          ),
        ),
      )
    })
  let #(zed, zed_character) =
    new_player(started:, number: 1, character_name: "Zed Qu")
  send_play(game: zed, character_id: zed_character)
  let #(_burst, _zed_have) = game_client.read_entry_kept(game: zed, have: <<>>)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(seat) = sitting_bot.seat(pool:, near: "Zed Qu")
    as "the bot is seated near the player"
  let assert Ok(_) =
    pog.query("update character set class_id = 4 where name = 'Sitting Bot'")
    |> pog.execute(pool)
    as "the bot's character is made a Medic"
  let events = process.new_subject()
  let finished = process.new_subject()
  let bot =
    process.spawn_unlinked(fn() {
      process.send(
        finished,
        sitting_bot.sit(
          ports: login_support.ports(started),
          seat:,
          where: sitting_bot.Beside(name: "Zed Qu"),
          schedule: sitting_bot.Schedule(
            walk: sitting_bot.Stand,
            chat_every_ms: 300_000,
            whisper: option.None,
            press: option.None,
            checks: [
              sitting_bot.HuntCheck(
                sitting_bot.HuntDuty(
                  creature_id: option.Some(24_099),
                  weapons_of: option.None,
                  loot: True,
                  every_ms: 250,
                  clock: fn() { driven_time.now(time:).monotonic_ms },
                ),
              ),
            ],
          ),
          names: fixture_names(),
          routes: no_routes(),
          for_ms: 600_000,
          report: fn(event) { process.send(events, event) },
        ),
      )
    })
  let seen =
    events_while_time_runs(
      events:,
      finished:,
      time:,
      seen: [],
      rounds: 400,
      done: fn(seen) {
        let ordered = list.reverse(seen)
        let vacuumed =
          list.flat_map(loot_sends_of(ordered), fn(send) {
            case send {
              loot.Vacuum(loot_ids:) -> loot_ids
              _ -> []
            }
          })
        // The server answers a vacuum with a 0x8a5 for each drop it grants, after the store
        // saved it; the bot is stopped only when each vacuumed drop's answer reached it.
        list.contains(hunt_sends_of(ordered), hunt.SheatheWeapons)
        && vacuumed != []
        && list.all(vacuumed, fn(loot_id) {
          list.any(ordered, fn(event) {
            case event {
              sitting_bot.LootTaken(loot_id: heard, ..) -> heard == loot_id
              _ -> False
            }
          })
        })
      },
    )
  driven_time.advance(time:, ms: 3500)
  sitting_bot.request_stop(bot)
  let sends =
    list.filter(loot_sends_of(seen), fn(send) {
      case send {
        loot.WalkTo(..) -> False
        _ -> True
      }
    })
  let assert [
    loot.Take(owner_unit_id: taken_owner, loot_id: taken_loot),
    loot.Vacuum(loot_ids: vacuumed_loot),
  ] = sends
    as "one take of the first kill's item, then one vacuum of the drops left"
  assert list.length(vacuumed_loot) >= 2
    && !list.contains(vacuumed_loot, taken_loot)
    && vacuumed_loot == list.unique(vacuumed_loot)
    as "the first kill's money and the second kill's item at least, each its own pickup unit"
  assert list.contains(
    seen,
    sitting_bot.CreatureShown(unit_id: taken_owner, creature_id: 24_099),
  )
    as "the take names the corpse of a Battlebot the server showed the bot"
  // The hunt ends with its two kills: it clears the target after each kill it held, which is
  // one or two clears by the order, and it sheathes once.
  assert list.count(hunt_sends_of(seen), fn(send) {
      send == hunt.SheatheWeapons
    })
    == 1
    as "the hunt sheathed its weapons once"
  assert list.any(hunt_sends_of(seen), fn(send) { send == hunt.ClearTarget })
    as "and cleared its target"
  let _tally =
    open_wait.received(
      from: finished,
      what: "the bot to end when its time is up",
    )
  let drained =
    already_there.drained(
      from: events,
      because: "the bot sent each event before it gave its tally, which the test took",
    )
  let lines =
    list.filter_map(drained, fn(event) {
      case event {
        sitting_bot.Checked(line:) ->
          case string.starts_with(line, "loot ") {
            True -> Ok(line)
            False -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    })
  assert list.map(lines, fn(line) {
      let assert Ok(#(verdict, _reason)) = string.split_once(line, ". ")
        as "a check's line is its name and verdict, then its reason"
      verdict
    })
    == [
      "loot notify: PASS",
      "loot pickup units: PASS",
      "loot take: PASS",
      "loot vacuum: PASS",
      "loot bag message: PASS",
    ]
    as "the five loot lines say PASS, in order"
  game_client.close(game: zed)
  login_support.stop(started)
}

// ---- what the bot's cast step makes of the casts a creature sends ----

/// The unit id the bot's own unit has in the frames below.
const checked_bot_unit_id = 0x3001

const checked_guard_unit_id = 0x2001

const checked_other_unit_id = 0x4001

/// An Ellevar Guard (Creature2 30280), the creature of check 17 in the sitting list.
const ellevar_guard = 30_280

/// Spell4 2764, "Plasma Shot": the rifle auto-attack of the guards of checks 17, 21 and 23.
const plasma_shot_spell4 = 2764

/// The text id of Spell4 2764's name: Spell4Base 2764's localizedTextIdName
/// (test/fixture/client_tables/Spell4.tsv and Spell4Base.tsv).
const plasma_shot_text_id = 42_079

/// The one Tech hit of `amount` that lands on the player `unit_id`, as the rule's strike
/// reports it.
fn tech_hit_on(
  unit_id unit_id: Int,
  amount amount: Int,
) -> List(cast_state.Struck) {
  [
    cast_support.hit_with(
      unit_id:,
      unit: cast_state.HitPlayer,
      descriptions: [
        hit.Description(
          spell4_effects_id: 1,
          delay_ms: 0,
          damage: cast_support.landed_damage(
            amount:,
            killed: 0,
            combat_result: combat_result.Hit,
            damage_type: damage_type.Tech,
          ),
        ),
      ],
      controls: [],
      ticking: [],
    ),
  ]
}

/// The bot seated in a world whose entry shows it as the unit `checked_bot_unit_id`,
/// that has read nothing since: a connection to a peer that writes nothing, a standing
/// bot, and the language file naming Spell4 2764 "Plasma Shot" and no other spell.
fn seated_for_the_checks() -> sitting_bot.Sitting {
  seated_walking(walk: sitting_bot.Stand)
}

/// The bot as `seated_for_the_checks` gives it, walking by `walk`.
fn seated_walking(walk walk: sitting_bot.Walk) -> sitting_bot.Sitting {
  seated_of_faction(walk:, faction_id: faction_level.dominion_faction)
}

/// The bot as `seated_for_the_checks` gives it, walking by `walk`, whose entry shows a
/// player of this faction.
fn seated_of_faction(
  walk walk: sitting_bot.Walk,
  faction_id faction_id: Int,
) -> sitting_bot.Sitting {
  seated_at(walk:, faction_id:, started_ms: 0, routes: no_routes())
}

/// The bot as `seated_of_faction` gives it, seated at `started_ms` on the real clock the
/// bot reads (`runtime.now().monotonic_ms`, which is negative on this machine): a bot
/// seated at 0 reads each frame at a time far before 0.
fn seated_at(
  walk walk: sitting_bot.Walk,
  faction_id faction_id: Int,
  started_ms started_ms: Int,
  routes routes: creature_watch.Routes,
) -> sitting_bot.Sitting {
  seated_on(
    game: tutorial_bot_support.peer_game(limit: socket_read.Open),
    walk:,
    faction_id:,
    started_ms:,
    routes:,
    level: 1,
    checks: [],
    items: [],
    report: fn(_event) { Nil },
  )
}

/// The bot as `seated_at` gives it, on this connection, with this trainer duty, telling
/// each event it reports to `report`.
fn seated_on(
  game game: Game,
  walk walk: sitting_bot.Walk,
  faction_id faction_id: Int,
  started_ms started_ms: Int,
  routes routes: creature_watch.Routes,
  level level: Int,
  checks checks: List(sitting_bot.CheckDuty),
  items items: List(SharedItem),
  report report: fn(sitting_bot.Event) -> Nil,
) -> sitting_bot.Sitting {
  let place = Place(world_id: 3460, world_zone_id: 6009, x: 1.0, y: 2.0, z: 3.0)
  let burst = [
    unit_support.character_created_frame(
      character: store.Character(
        ..character_support.character(number: checked_bot_unit_id),
        faction_id:,
        level:,
      ),
      unit_id: checked_bot_unit_id,
      place: frame_place(),
    ),
    ..list.append(
      list.map(chat_channel.joined(), chat.joined_frame),
      list.map(items, fn(item) { loadout_support.added(item:) }),
    )
  ]
  sitting_bot.sitting_in(
    game:,
    have: <<>>,
    burst:,
    seat: sitting_bot.Seat(
      character_id: 1,
      account: load_player.Account(
        login_name: "checker",
        password: "unused",
        seed: 1,
        character_name: "Checker",
      ),
      place:,
    ),
    where: sitting_bot.At(place:),
    schedule: sitting_bot.Schedule(
      ..sitting_bot.client_schedule(walk:, where: sitting_bot.At(place:)),
      checks:,
    ),
    names: names_from(texts: [#(plasma_shot_text_id, "Plasma Shot")]),
    routes:,
    started_ms:,
    for_ms: 60_000,
    report:,
  )
}

/// The cases the checks judged from these frames, read as the bot reads them: each
/// frame in order through `sitting_bot.read` on a seated bot, which books the creatures
/// the frame shows before it takes the casts it tells.
fn judged_from(
  frames frames: List(Frame),
) -> List(#(cast_checks.Check, cast_checks.Verdict, Int, option.Option(Int))) {
  let sitting = list.fold(frames, seated_for_the_checks(), sitting_bot.read)
  list.map(
    cast_checks.findings(state: sitting_bot.checks_of(sitting:)),
    fn(finding) {
      #(
        finding.check,
        finding.verdict,
        finding.caster_unit_id,
        finding.target_unit_id,
      )
    },
  )
}

pub fn a_cast_the_bot_reads_reaches_the_rule_with_its_caster_and_the_bots_unit_id_test() -> Nil {
  use <- owned_test.run(5000)
  let guard_shown =
    tutorial_bot_support.created_creature(
      unit_id: checked_guard_unit_id,
      creature_id: ellevar_guard,
    )
  let started =
    cast_support.creature_cast_started(
      cast_id: 1,
      caster: checked_guard_unit_id,
      spell4_id: plasma_shot_spell4,
      target_unit_id: checked_bot_unit_id,
      place: frame_place(),
    )
  assert judged_from(frames: [
      guard_shown,
      started,
      cast_support.creature_cast_went(
        cast_id: 1,
        place: frame_place(),
        struck: tech_hit_on(unit_id: checked_bot_unit_id, amount: 30),
      ),
    ])
    == [
      #(
        cast_checks.GuardDamage,
        cast_checks.Pass,
        checked_guard_unit_id,
        option.Some(checked_bot_unit_id),
      ),
    ]
    as "a booked guard's Plasma Shot that hit the bot for 30 is one verdict, with the guard's unit as caster and the bot's as target (CastStarted holds caster_unit_id, CastWent holds none)"
  assert judged_from(frames: [
      guard_shown,
      started,
      cast_support.creature_cast_went(
        cast_id: 1,
        place: frame_place(),
        struck: tech_hit_on(unit_id: checked_other_unit_id, amount: 30),
      ),
    ])
    == []
    as "a strike on another unit than the bot decides nothing"
  assert judged_from(frames: [
      guard_shown,
      started,
      cast_support.creature_cast_went(
        cast_id: 9,
        place: frame_place(),
        struck: tech_hit_on(unit_id: checked_bot_unit_id, amount: 30),
      ),
    ])
    == []
    as "a 0x07F4 whose cast id was never started reads as spell 0 and decides nothing"
  assert judged_from(frames: [
      started,
      cast_support.creature_cast_went(
        cast_id: 1,
        place: frame_place(),
        struck: tech_hit_on(unit_id: checked_bot_unit_id, amount: 30),
      ),
    ])
    == []
    as "a strike by a unit the creature book does not hold decides nothing"
}

pub fn a_creature_shown_in_a_frame_the_bot_reads_is_in_sight_in_its_check_line_test() -> Nil {
  use <- owned_test.run(5000)
  // A characterization: the line of check 17 names the Ellevar Guard as in sight once a
  // 0x0262 showed it to the bot, and as not in sight when no frame did. The sentences
  // are this tooling's own text, and no client fact.
  let guard_shown =
    tutorial_bot_support.created_creature(
      unit_id: checked_guard_unit_id,
      creature_id: ellevar_guard,
    )
  let check_17_after = fn(frames) {
    let sitting = list.fold(frames, seated_for_the_checks(), sitting_bot.read)
    let assert [_, _, _, _, _, _, _, _, _, line, _, _] =
      sitting_bot.checks_report(sitting:, now_ms: long_after_ms)
      as "the report has a line for each of the twelve checks"
    line
  }
  assert check_17_after([guard_shown])
    == "check 17 (real damage from a guard): NOT SEEN. Ellevar Guard (Creature2 30280) was in sight and judged nothing."
    as "a guard the bot was shown is in sight"
  assert check_17_after([])
    == "check 17 (real damage from a guard): NOT SEEN. Ellevar Guard (Creature2 30280) was not in sight."
    as "with no frame the guard is not in sight"
}

// ---- what the bot's fight step makes of the strikes and signs a creature gives ----

/// A Megatech Battlebot, the creature of check 7 in the sitting list (Creature2 24099).
const megatech_battlebot = 24_099

/// Commander Durek, the creature of check 13 in the sitting list (Creature2 11066).
const commander_durek = 11_066

/// A time on the bot's clock later than any window of the checks, by a wide margin: a
/// seated bot books creatures at the real clock, so the report is read from far after
/// them.
const long_after_ms = 1_000_000_000_000_000

/// The 0x0908 by which the unit targets another with this threat, as the server builds it
/// (`viewers.gleam`).
fn targeted_frame(
  unit_id unit_id: Int,
  target_unit_id target_unit_id: Int,
  threat threat: Int,
) -> Frame {
  message_support.encoded_frame(
    unit_target.message_id,
    unit_target.encode(UnitTarget(unit_id:, target_unit_id:, threat:)),
  )
}

/// The 0x090A by which the unit holds this threat toward another, as the server builds it
/// (`viewers.gleam`).
fn threat_frame(
  unit_id unit_id: Int,
  other_unit_id other_unit_id: Int,
  threat threat: Int,
) -> Frame {
  message_support.encoded_frame(
    unit_threat.message_id,
    unit_threat.encode(UnitThreat(unit_id:, other_unit_id:, threat:)),
  )
}

/// The lines of checks 7 and 13 that the bot reports after reading these frames in order,
/// from a time after every window.
fn fight_lines_after(
  sitting sitting: sitting_bot.Sitting,
  frames frames: List(Frame),
) -> #(String, String) {
  let sitting = list.fold(frames, sitting, sitting_bot.read)
  let assert [_, _, _, _, _, check_7, check_13, ..] =
    sitting_bot.checks_report(sitting:, now_ms: long_after_ms)
    as "the report has the lines of checks 7 and 13 after those of checks 1, 3, 4, 10 and 12b"
  #(check_7, check_13)
}

pub fn a_dominion_bots_entry_and_the_frames_it_reads_reach_checks_7_and_13_through_its_faction_and_the_booked_creatures_test() -> Nil {
  use <- owned_test.run(5000)
  // The seated bot's entry shows a Dominion player (character_support.character, faction
  // 166). A check 7 PASS and a check 13 FAIL here mean the entry's unit id reached the
  // rule (a strike or a target names that unit) and the creatures of the later 0x0262
  // frames reached the book it judges by. The rows with a faction hold that the entry's
  // faction reached the rule (an Exile bot says NOT SEEN, naming 167, where a Dominion
  // bot is judged) and that a creature's own 0x0262 faction reached it (a FAIL names
  // the faction 234 of the Battlebot's tail).
  let battlebot_shown =
    tutorial_bot_support.created_creature(
      unit_id: checked_guard_unit_id,
      creature_id: megatech_battlebot,
    )
  let durek_shown =
    tutorial_bot_support.created_creature(
      unit_id: checked_guard_unit_id,
      creature_id: commander_durek,
    )
  let battlebot_strikes = [
    battlebot_shown,
    cast_support.creature_cast_started(
      cast_id: 1,
      caster: checked_guard_unit_id,
      spell4_id: plasma_shot_spell4,
      target_unit_id: checked_bot_unit_id,
      place: frame_place(),
    ),
    cast_support.creature_cast_went(
      cast_id: 1,
      place: frame_place(),
      struck: tech_hit_on(unit_id: checked_bot_unit_id, amount: 30),
    ),
  ]
  // Sitting list, check 7: "Pass: it walks into range and strikes you."
  let #(check_7, check_13) =
    fight_lines_after(
      sitting: seated_for_the_checks(),
      frames: battlebot_strikes,
    )
  assert string.starts_with(check_7, "check 7 ")
    && string.contains(check_7, ": PASS. ")
    as {
      "a Battlebot's strike on the Dominion bot passes check 7: " <> check_7
    }
  assert string.starts_with(check_13, "check 13 ")
    && string.contains(check_13, ": NOT SEEN. ")
    as { "no Durek in sight leaves check 13 unseen: " <> check_13 }
  // Check 13: "Pass: he stands and does not attack you." "Fail: he attacks."
  let #(check_7, check_13) =
    fight_lines_after(sitting: seated_for_the_checks(), frames: [
      durek_shown,
      targeted_frame(
        unit_id: checked_guard_unit_id,
        target_unit_id: checked_bot_unit_id,
        threat: 5,
      ),
    ])
  assert string.contains(check_13, ": FAIL. ")
    as { "a 0x0908 from Durek naming the bot fails check 13: " <> check_13 }
  assert string.contains(check_7, ": NOT SEEN. ")
    as { "no Battlebot in sight leaves check 7 unseen: " <> check_7 }
  let #(_check_7, check_13) =
    fight_lines_after(sitting: seated_for_the_checks(), frames: [
      durek_shown,
      threat_frame(
        unit_id: checked_guard_unit_id,
        other_unit_id: checked_bot_unit_id,
        threat: 5,
      ),
    ])
  assert string.contains(check_13, ": FAIL. ")
    as { "a 0x090A from Durek naming the bot fails check 13: " <> check_13 }
  // A 0x089A names no target, so it is no sign.
  let #(_check_7, check_13) =
    fight_lines_after(sitting: seated_for_the_checks(), frames: [
      durek_shown,
      frames.combat_state_frame(unit_id: checked_guard_unit_id, in_combat: True),
    ])
  assert !string.contains(check_13, "FAIL") && string.contains(check_13, "PASS")
    as {
      "a 0x089A alone is no sign, so Durek in sight long enough passes: "
      <> check_13
    }
  // Check 7's FAIL names the faction of the Battlebot's own 0x0262: Creature2 24099's
  // factionId is 234.
  let battlebot_of_234 =
    tutorial_bot_support.created_creature_of_faction(
      unit_id: checked_guard_unit_id,
      creature_id: megatech_battlebot,
      faction_id: 234,
    )
  let #(check_7, _check_13) =
    fight_lines_after(sitting: seated_for_the_checks(), frames: [
      battlebot_of_234,
    ])
  assert string.contains(check_7, ": FAIL. ")
    && string.contains(check_7, "faction 234")
    as {
      "a Battlebot that struck no one in the wait fails check 7 and names the faction of its 0x0262: "
      <> check_7
    }
  // A bot whose entry shows an Exile (faction 167) stands, and both checks say so with
  // the faction, though a Battlebot and Durek are shown and no strike or sign came.
  let #(check_7, check_13) =
    fight_lines_after(
      sitting: seated_of_faction(
        walk: sitting_bot.Stand,
        faction_id: faction_level.exile_faction,
      ),
      frames: [
        battlebot_of_234,
        tutorial_bot_support.created_creature_of_faction(
          unit_id: checked_other_unit_id,
          creature_id: commander_durek,
          faction_id: 171,
        ),
      ],
    )
  assert string.contains(check_7, ": NOT SEEN. ")
    && string.contains(check_7, "faction 167")
    as { "an Exile bot is not judged by check 7: " <> check_7 }
  assert string.contains(check_13, ": NOT SEEN. ")
    && string.contains(check_13, "faction 167")
    as { "an Exile bot is not judged by check 13: " <> check_13 }
  // A 0x0937 is a frame the fight rule does not read, so one whose body does not decode
  // changes no line (`game_client.fight_in` asserts that a 0x0937 decodes).
  let #(check_7, check_13) =
    fight_lines_after(sitting: seated_for_the_checks(), frames: [
      battlebot_of_234,
      Frame(message_id: 0x0937, body: <<>>),
    ])
  assert string.contains(check_7, ": FAIL. ")
    as { "a 0x0937 that does not decode leaves check 7 as it was: " <> check_7 }
  assert string.contains(check_13, ": NOT SEEN. ")
    as {
      "a 0x0937 that does not decode leaves check 13 as it was: " <> check_13
    }
  // A bot that follows walks, and neither check judges a bot that walks.
  let #(check_7, check_13) =
    fight_lines_after(
      sitting: seated_walking(walk: sitting_bot.Follow(delay_ms: 2000)),
      frames: list.append(battlebot_strikes, [
        durek_shown,
        targeted_frame(
          unit_id: checked_guard_unit_id,
          target_unit_id: checked_bot_unit_id,
          threat: 5,
        ),
      ]),
    )
  assert string.contains(check_7, ": NOT SEEN. ")
    as { "a walking bot is not judged by check 7: " <> check_7 }
  assert string.contains(check_13, ": NOT SEEN. ")
    as { "a walking bot is not judged by check 13: " <> check_13 }
}

/// Grim, the creature of check 14 in the sitting list (Creature2 36754).
const grim = 36_754

/// The 0x093E by which the unit `tagger_unit_id` tags the unit, as `viewers.gleam` builds
/// it (a group id of 0).
fn tag_frame(
  unit_id unit_id: Int,
  tagger_unit_id tagger_unit_id: Int,
) -> Frame {
  message_support.encoded_frame(
    unit_tag.message_id,
    unit_tag.encode(UnitTag(unit_id:, tagger_unit_id:, group_id: 0)),
  )
}

/// The line of check 14 that the bot reports at `now_ms` on its clock after reading these
/// frames in order.
fn check_14_after(
  sitting sitting: sitting_bot.Sitting,
  frames frames: List(Frame),
  now_ms now_ms: Int,
) -> String {
  check_14_line(sitting: list.fold(frames, sitting, sitting_bot.read), now_ms:)
}

fn check_14_line(
  sitting sitting: sitting_bot.Sitting,
  now_ms now_ms: Int,
) -> String {
  let assert [_, _, _, _, _, _, _, line, ..] =
    sitting_bot.checks_report(sitting:, now_ms:)
    as "the report has the line of check 14 after those of checks 1, 3, 4, 10, 12b, 7 and 13"
  line
}

pub fn a_tag_frame_a_tagged_grim_0x262_and_a_strike_the_bot_reads_decide_check_14_test() -> Nil {
  use <- owned_test.run(5000)
  // The bot's clock is the real one, so the bot is seated at its reading and a strike's
  // time on that clock is 0 ms or a few ms later: a report at 0 ms finds the 5 s wait open,
  // and `long_after_ms` is far past it. A frame the server's own senders build: the 0x093E from
  // the generated encoder as `viewers.gleam` builds it, the 0x0262 tail from
  // `creature_unit.with_tagger` and the cast frames of a person's strike.
  let seated = fn() {
    seated_at(
      walk: sitting_bot.Stand,
      faction_id: faction_level.dominion_faction,
      started_ms: runtime.now().monotonic_ms,
      routes: no_routes(),
    )
  }
  let grim_shown =
    tutorial_bot_support.created_creature(
      unit_id: checked_guard_unit_id,
      creature_id: grim,
    )
  let grim_shown_tagged =
    tutorial_bot_support.created_creature_tagged(
      unit_id: checked_guard_unit_id,
      creature_id: grim,
      tagger_unit_id: checked_other_unit_id,
    )
  let says = fn(line, verdict, words) {
    string.starts_with(line, "check 14 ")
    && string.contains(line, ": " <> verdict <> ". ")
    && string.contains(line, words)
  }
  // Check 14: "a creature a player struck first is tagged for other players."
  let line =
    check_14_after(sitting: seated(), frames: [grim_shown_tagged], now_ms: 0)
  assert says(line, "PASS", "the server sent the tag on arrival")
    as { "a Grim whose 0x0262 names a tagger passes check 14: " <> line }
  let line = check_14_after(sitting: seated(), frames: [grim_shown], now_ms: 0)
  assert says(line, "NOT SEEN", "Grim (Creature2 36754) was first shown")
    as { "a Grim whose 0x0262 names no tagger is not seen tagged: " <> line }
  let tag =
    tag_frame(
      unit_id: checked_guard_unit_id,
      tagger_unit_id: checked_other_unit_id,
    )
  let line =
    check_14_after(sitting: seated(), frames: [grim_shown, tag], now_ms: 0)
  assert says(line, "PASS", "the server sent the tag live")
    as { "a 0x093E after Grim's 0x0262 passes check 14: " <> line }
  let line =
    check_14_after(sitting: seated(), frames: [tag, grim_shown], now_ms: 0)
  assert says(line, "NOT SEEN", "was first shown")
    as {
      "a 0x093E before Grim's 0x0262 is for a unit the bot does not know, as the client ignores it: "
      <> line
    }
  // A person's strike on Grim: a 0x07FF and a 0x07F4 of a unit the book does not hold.
  let strike = [
    cast_support.creature_cast_started(
      cast_id: 1,
      caster: checked_other_unit_id,
      spell4_id: plasma_shot_spell4,
      target_unit_id: checked_guard_unit_id,
      place: frame_place(),
    ),
    cast_support.creature_cast_went(
      cast_id: 1,
      place: frame_place(),
      struck: tech_hit_on(unit_id: checked_guard_unit_id, amount: 30),
    ),
  ]
  let struck = list.fold([grim_shown, ..strike], seated(), sitting_bot.read)
  let line = check_14_line(sitting: struck, now_ms: 0)
  assert says(line, "NOT SEEN", "of the 5 s the check waits for a tag")
    as { "a strike the bot has just read leaves the wait open: " <> line }
  let line = check_14_line(sitting: struck, now_ms: long_after_ms)
  assert says(line, "FAIL", "no tag arrived")
    as { "a strike with no tag long after it fails check 14: " <> line }
  // The creature of another Creature2 id under Grim's unit id is a repeat the book keeps
  // as Grim, so its tail's tagger is not a tag of Grim.
  let line =
    check_14_after(
      sitting: seated(),
      frames: [
        grim_shown,
        tutorial_bot_support.created_creature_tagged(
          unit_id: checked_guard_unit_id,
          creature_id: ellevar_guard,
          tagger_unit_id: checked_other_unit_id,
        ),
      ],
      now_ms: long_after_ms,
    )
  assert says(line, "NOT SEEN", "was first shown")
    as { "a repeat of Grim's unit for another creature tags nothing: " <> line }
  // The entry's burst books no creature (the limit checks 7 and 13 have), so a Grim tagged
  // in it is not seen tagged, where the same frame read after the entry passes.
  let line =
    check_14_line(
      sitting: sitting_bot.read_burst(seated(), [grim_shown_tagged]),
      now_ms: long_after_ms,
    )
  assert says(line, "NOT SEEN", "Grim (Creature2 36754) was not in sight.")
    as { "a Grim tagged in the entry's burst is not seen: " <> line }
}

// ---- what the bot makes of the walks a creature is sent ----

/// The unit id of the Explosives Expert in the frames below.
const walking_unit_id = 0x5001

/// The report after the bot, seated with the routes of the fixture's splines, reads these frames in order.
fn walk_report_after(frames frames: List(Frame)) -> List(String) {
  let sitting =
    list.fold(
      frames,
      seated_at(
        walk: sitting_bot.Stand,
        faction_id: faction_level.dominion_faction,
        started_ms: 0,
        routes: sitting_walk_support.fixture_routes(),
      ),
      sitting_bot.read,
    )
  sitting_bot.checks_report(sitting:, now_ms: long_after_ms)
}

/// Check 1's line after the bot reads these frames in order: the first line of the report.
fn check_1_line_after(frames frames: List(Frame)) -> String {
  let assert [line, ..] = walk_report_after(frames:)
    as "the report has check 1's line first"
  line
}

pub fn a_creature_walk_reaches_check_1_through_the_frames_the_bot_reads_after_the_burst_and_a_removed_unit_starts_anew_test() -> Nil {
  use <- owned_test.run(5000)
  // The Explosives Expert (Creature2 25828) is the creature check 1 judges. Its 0x0638 frames
  // are built by the generated encoder as `frames.gleam` writes them, and the routes are the
  // fixture rows of spline 7149, so a PASS or a FAIL here means the frames reached the rule
  // with the unit and its Time, and the booked creature reached it by its 0x0262.
  let shown =
    tutorial_bot_support.created_creature(
      unit_id: walking_unit_id,
      creature_id: creature_watch.explosives_expert,
    )
  let removed = unit_frame.unit_removed_frame(unit_id: walking_unit_id)
  let walk = fn(time, offset) {
    sitting_walk_support.walk_frame(
      unit_id: walking_unit_id,
      commands: sitting_walk_support.walk(
        time:,
        kind_5: sitting_walk_support.kind_5(
          spline_id: sitting_walk_support.spline,
          mode: 1,
          time_offset: offset,
        ),
      ),
    )
  }
  let says = fn(line, verdict, words) {
    string.starts_with(line, "check 1 (")
    && string.contains(line, ": " <> verdict <> ". ")
    && string.contains(line, words)
  }
  let line =
    check_1_line_after(frames: [shown, walk(1000, 0), walk(6000, 5000)])
  assert says(line, "PASS", "entry pairs 1")
    as {
      "a Creature2 25828 shown and two walks that agree pass check 1: " <> line
    }
  let line =
    check_1_line_after(frames: [walk(1000, 0), walk(6000, 5000), shown])
  assert says(line, "NOT SEEN", "")
    as { "walks read before the 0x0262 are not the creature's: " <> line }
  let line = check_1_line_after(frames: [shown, walk(1000, 0), walk(6000, 0)])
  assert says(line, "FAIL", "entry pairs 1")
    as { "a second walk that restarts fails check 1: " <> line }
  let line = check_1_line_after(frames: [shown])
  assert says(line, "NOT SEEN", "")
    as { "a creature shown that no walk was read of is not seen: " <> line }
  let line = check_1_line_after(frames: [])
  assert says(line, "NOT SEEN", "") as { "no frame is not seen: " <> line }
  // A 0x0355 drops the unit's walk: the next kind 5 starts anew and makes no pair, so a walk
  // that would restart the old one is not judged, and the pair counted before stays.
  let line =
    check_1_line_after(frames: [
      shown,
      walk(1000, 0),
      walk(6000, 5000),
      removed,
      walk(11_000, 0),
    ])
  assert says(line, "PASS", "entry pairs 1")
    as {
      "a removed unit's next walk makes no pair, and the pair before it stays: "
      <> line
    }
  // A creature shown under the same unit id after the removal is a new unit: it starts anew too.
  let line =
    check_1_line_after(frames: [
      shown,
      walk(1000, 0),
      walk(6000, 5000),
      removed,
      shown,
      walk(11_000, 0),
    ])
  assert says(line, "PASS", "entry pairs 1")
    as { "a reused unit id starts anew: " <> line }
  let line =
    check_1_line_after(frames: [
      shown,
      walk(1000, 0),
      walk(6000, 5000),
      removed,
      shown,
      walk(11_000, 0),
      walk(16_000, 5000),
    ])
  assert says(line, "PASS", "entry pairs 2")
    as { "the new unit's own pairs are judged: " <> line }
  // Without the removal the same restart is a pair, and fails.
  let line =
    check_1_line_after(frames: [
      shown,
      walk(1000, 0),
      walk(6000, 5000),
      walk(11_000, 0),
    ])
  assert says(line, "FAIL", "entry pairs 2")
    as {
      "the contrast: a third walk that restarts the old one fails: " <> line
    }
  // Check 1 is the first of the twelve lines, checks 3 and 4 follow it, then checks 10 and 12b, and the other checks
  // come after them.
  let report =
    walk_report_after(frames: [shown, walk(1000, 0), walk(6000, 5000)])
  assert list.length(report) == 12
    as "the report has one line for each of twelve checks"
  assert list.map(list.take(report, 6), fn(line) {
      string.split(line, " (") |> list.first |> result.unwrap("")
    })
    == ["check 1", "check 3", "check 4", "check 10", "check 12b", "check 7"]
    as "check 1's line comes first, the lines of checks 3 and 4 after it, those of checks 10 and 12b after them, and check 7's next"
}

/// The unit ids of the two Scrab Strikers in the frames below.
const loop_unit_id = 0x5101

const trip_unit_id = 0x5102

/// Whether a report line is the line of `check` (such as "check 3"), says `verdict` (such as "PASS") and holds `words`.
fn says(
  line line: String,
  check check: String,
  verdict verdict: String,
  words words: String,
) -> Bool {
  string.starts_with(line, check <> " (")
  && string.contains(line, ": " <> verdict <> ". ")
  && string.contains(line, words)
}

/// The lines of checks 1, 3, 4, 10 and 12b, which the bot's report holds first, in that order.
type WalkLines {
  WalkLines(
    check_1: String,
    check_3: String,
    check_4: String,
    check_10: String,
    check_12b: String,
  )
}

/// The lines of checks 1, 3, 4, 10 and 12b the bot reports after reading these frames in order.
fn walk_lines_after(frames frames: List(Frame)) -> WalkLines {
  let assert [check_1, check_3, check_4, check_10, check_12b, ..] =
    walk_report_after(frames:)
    as "the report has the lines of checks 1, 3, 4, 10 and 12b first, in that order"
  WalkLines(check_1:, check_3:, check_4:, check_10:, check_12b:)
}

pub fn the_bot_judges_lap_and_trip_from_the_kind_5s_of_two_walkers_of_creature_24054_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 24054 (the Scrab Striker) is the creature checks 3 and 4 judge. One unit of it
  // walks spline 6705 in mode 2 (a loop of the fixture rows) and another walks spline 6708 in
  // mode 1 (a back and forth one), both at the 2.5 units a second its spawns use. The 0x0638
  // frames are built by the generated encoder and the creature is booked by its 0x0262, so a
  // PASS here means the frames reached the rules with the unit and the booked creature.
  let shown = fn(unit_id) {
    tutorial_bot_support.created_creature(
      unit_id:,
      creature_id: creature_watch.scrab_striker,
    )
  }
  let walk = fn(unit_id, spline_id, mode) {
    sitting_walk_support.walk_frame(
      unit_id:,
      commands: sitting_walk_support.walk(
        time: 1000,
        kind_5: sitting_walk_support.kind_5_at(
          spline_id:,
          mode:,
          time_offset: 0,
          speed: sitting_walk_support.striker_speed,
        ),
      ),
    )
  }
  let loop_shown = shown(loop_unit_id)
  let trip_shown = shown(trip_unit_id)
  let loop_walk = walk(loop_unit_id, 6705, 2)
  let trip_walk = walk(trip_unit_id, 6708, 1)
  let WalkLines(check_1:, check_3:, check_4:, ..) =
    walk_lines_after(frames: [
      loop_shown,
      trip_shown,
      loop_walk,
      trip_walk,
    ])
  assert string.starts_with(check_1, "check 1 (")
    as { "check 1's line comes first: " <> check_1 }
  assert says(check_3, "check 3", "PASS", "spline 6705 at speed 2.5")
    as { "a loop walked by a booked Scrab Striker passes check 3: " <> check_3 }
  assert says(check_3, "check 3", "PASS", "Routes scanned: 1, from 1 kind 5s.")
    as { "the loop is the one route check 3 scanned: " <> check_3 }
  assert says(check_4, "check 4", "PASS", "spline 6708 at speed 2.5")
    as {
      "a back and forth walk by a booked Scrab Striker passes check 4: "
      <> check_4
    }
  assert says(check_4, "check 4", "PASS", "Routes scanned: 1, from 1 kind 5s.")
    as { "the trip is the one route check 4 scanned: " <> check_4 }
  // Each check reads its own mode: with only the trip's walk, check 3 saw nothing.
  let WalkLines(check_3:, check_4:, ..) =
    walk_lines_after(frames: [trip_shown, trip_walk])
  assert says(check_3, "check 3", "NOT SEEN", "kind 5s read: 1.")
    as { "a trip's kind 5 is not a lap: " <> check_3 }
  assert says(check_4, "check 4", "PASS", "spline 6708")
    as { "the trip alone passes check 4: " <> check_4 }
  let WalkLines(check_3:, check_4:, ..) =
    walk_lines_after(frames: [loop_shown, loop_walk])
  assert says(check_3, "check 3", "PASS", "spline 6705")
    as { "the loop alone passes check 3: " <> check_3 }
  assert says(check_4, "check 4", "NOT SEEN", "kind 5s read: 1.")
    as { "a loop's kind 5 is not a trip: " <> check_4 }
  // Walks read before the 0x0262, a creature shown that walked no route, and no frame judge nothing.
  let not_seen = fn(frames, why) {
    let WalkLines(check_3:, check_4:, ..) = walk_lines_after(frames:)
    assert says(check_3, "check 3", "NOT SEEN", "")
      as { why <> ": check 3 says NOT SEEN: " <> check_3 }
    assert says(check_4, "check 4", "NOT SEEN", "")
      as { why <> ": check 4 says NOT SEEN: " <> check_4 }
  }
  not_seen(
    [loop_walk, trip_walk, loop_shown, trip_shown],
    "walks read before the 0x0262 are not the creature's",
  )
  not_seen([loop_shown, trip_shown], "creatures shown that walked no route")
  not_seen([], "no frame")
}

/// The unit ids of the hound, its houndmaster, the Bruiser and the crash survivor in the frames below.
const hound_unit_id = 0x5201

const master_unit_id = 0x5202

const bruiser_unit_id = 0x5203

const survivor_unit_id = 0x5204

pub fn the_bot_judges_a_pair_from_the_kind_5s_it_is_sent_test() -> Nil {
  use <- owned_test.run(60_000)
  // A hound (Creature2 25676) and its houndmaster (25677) walk spline 6885 in mode 1 at 3.0 units a second, the
  // hound drawn beside the route by the offset (2, 0, 4); the Bruiser (11945) and the crash survivor (51912) walk
  // spline 2810 in mode 2 at 10.0, both with no offset. The frames are built by the generated encoder and each
  // creature is booked by its 0x0262, so a PASS here means the frames reached the rules with the units, their
  // booked creatures and the kind 5s' offsets.
  let shown = fn(unit_id, creature_id) {
    tutorial_bot_support.created_creature(unit_id:, creature_id:)
  }
  let walk = fn(unit_id, spline_id, mode, speed, offset) {
    sitting_walk_support.walk_frame(
      unit_id:,
      commands: sitting_walk_support.walk(
        time: 1000,
        kind_5: sitting_walk_support.kind_5_beside(
          spline_id:,
          mode:,
          time_offset: 0,
          speed:,
          offset:,
        ),
      ),
    )
  }
  let hound_shown = shown(hound_unit_id, creature_watch.hound)
  let master_shown = shown(master_unit_id, creature_watch.houndmaster)
  let bruiser_shown = shown(bruiser_unit_id, creature_watch.bruiser)
  let survivor_shown = shown(survivor_unit_id, creature_watch.crash_survivor)
  let hound_walk = fn(offset) {
    walk(hound_unit_id, 6885, 1, sitting_walk_support.pair_speed, offset)
  }
  let master_walk =
    walk(
      master_unit_id,
      6885,
      1,
      sitting_walk_support.pair_speed,
      sitting_walk_support.no_offset,
    )
  let bruiser_walk =
    walk(
      bruiser_unit_id,
      2810,
      2,
      sitting_walk_support.loop_speed,
      sitting_walk_support.no_offset,
    )
  let survivor_walk =
    walk(
      survivor_unit_id,
      2810,
      2,
      sitting_walk_support.loop_speed,
      sitting_walk_support.no_offset,
    )
  let WalkLines(check_4:, check_10:, check_12b:, ..) =
    walk_lines_after(frames: [
      hound_shown,
      master_shown,
      bruiser_shown,
      survivor_shown,
      hound_walk(sitting_walk_support.hound_offset),
      master_walk,
      bruiser_walk,
      survivor_walk,
    ])
  assert string.starts_with(check_4, "check 4 (")
    as {
      "check 4's line comes before the lines of checks 10 and 12b: " <> check_4
    }
  assert says(check_10, "check 10", "PASS", "spline 6885 (mode 1)")
    as { "a hound and its master the bot saw pass check 10: " <> check_10 }
  assert says(check_10, "check 10", "PASS", "Pairs judged: 1, from 2 walks.")
    as { "the pair is the one pair check 10 judged: " <> check_10 }
  assert says(check_12b, "check 12b", "PASS", "spline 2810 (mode 2)")
    as {
      "a Bruiser and a crash survivor the bot saw pass check 12b: " <> check_12b
    }
  assert says(check_12b, "check 12b", "PASS", "Pairs judged: 1, from 2 walks.")
    as { "the pair is the one pair check 12b judged: " <> check_12b }
  // A hound sent the offset 0 stands on its master, which the real offset does not.
  let WalkLines(check_10:, ..) =
    walk_lines_after(frames: [
      hound_shown,
      master_shown,
      hound_walk(sitting_walk_support.no_offset),
      master_walk,
    ])
  assert says(check_10, "check 10", "FAIL", "spline 6885 (mode 1)")
    as { "a hound drawn with offset 0 fails check 10: " <> check_10 }
  // A walker alone is no pair, and each check reads its own creatures.
  let WalkLines(check_10:, check_12b:, ..) =
    walk_lines_after(frames: [
      hound_shown,
      hound_walk(sitting_walk_support.hound_offset),
    ])
  assert says(
    check_10,
    "check 10",
    "NOT SEEN",
    "The bot was never shown Creature2 25677 (the houndmaster).",
  )
    as { "a hound alone is not seen: " <> check_10 }
  assert says(check_12b, "check 12b", "NOT SEEN", "The bot was never shown")
    as { "no Bruiser and no survivor is not seen: " <> check_12b }
  // Walks read before the 0x0262, creatures shown that walked no route, and no frame judge nothing.
  let not_seen = fn(frames, why) {
    let WalkLines(check_10:, check_12b:, ..) = walk_lines_after(frames:)
    assert says(check_10, "check 10", "NOT SEEN", "")
      as { why <> ": check 10 says NOT SEEN: " <> check_10 }
    assert says(check_12b, "check 12b", "NOT SEEN", "")
      as { why <> ": check 12b says NOT SEEN: " <> check_12b }
  }
  not_seen(
    [
      hound_walk(sitting_walk_support.hound_offset),
      master_walk,
      bruiser_walk,
      survivor_walk,
      hound_shown,
      master_shown,
      bruiser_shown,
      survivor_shown,
    ],
    "walks read before the 0x0262 are not the creatures'",
  )
  not_seen(
    [hound_shown, master_shown, bruiser_shown, survivor_shown],
    "creatures shown that walked no route",
  )
  not_seen([], "no frame")
}

pub fn a_spells_name_comes_from_the_clients_tables_and_text_and_a_blank_or_missing_one_is_found_test() -> Nil {
  use <- owned_test.run(5000)
  assert ability.spell_name(
      names: names_from(texts: [#(plasma_shot_text_id, "Plasma Shot")]),
      spell4_id: plasma_shot_spell4,
    )
    == ability.Named("Plasma Shot")
    as "Spell4 2764's name is the text of its Spell4Base's name text id"
  assert ability.spell_name(
      names: names_from(texts: [#(plasma_shot_text_id, "")]),
      spell4_id: plasma_shot_spell4,
    )
    == ability.Blank
    as "a spell whose text is empty is found blank"
  assert ability.spell_name(
      names: names_from(texts: [#(plasma_shot_text_id, "  ")]),
      spell4_id: plasma_shot_spell4,
    )
    == ability.Blank
    as "a spell whose text is only spaces is found blank"
  assert ability.spell_name(
      names: names_from(texts: []),
      spell4_id: plasma_shot_spell4,
    )
    == ability.Missing
    as "a spell whose text the language file lacks is found missing, never its id as text"
  assert ability.spell_name(
      names: names_from(texts: [#(plasma_shot_text_id, "Plasma Shot")]),
      spell4_id: 999_999_999,
    )
    == ability.Missing
    as "an id with no Spell4 row is found missing, never its id as text"
}

// ---- a sitting bot at a place ----

/// What the player saw of a bot at a place, over one run: how many 0x0638 of the bot's
/// unit and how many chat lines from its name.
type Seen {
  Seen(moves: Int, lines: Int)
}

/// Seats a bot of this name at the place, sits it with `walk` and a chat line every
/// 100 ms, and reads on the player's connection until the bot's fifth line; a walk
/// that moves is read on until its first move too. Then stops the bot, waits until
/// the player sees its unit go, and gives what the player saw up to the fifth line
/// and the connection's bytes.
fn a_place_run(
  started started: login_support.Started,
  place place: Place,
  character_name character_name: String,
  walk walk: sitting_bot.Walk,
  player player: game_client.Game,
  have have: BitArray,
) -> #(Seen, BitArray) {
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(seat) =
    sitting_bot.seat_at(
      pool:,
      place:,
      tables: fixture_tables.shared(),
      character_name:,
    )
    as "the place is one the fixture tables hold"
  let finished = process.new_subject()
  let bot =
    process.spawn_unlinked(fn() {
      process.send(
        finished,
        sitting_bot.sit(
          ports: login_support.ports(started),
          seat:,
          where: sitting_bot.At(place:),
          schedule: sitting_bot.Schedule(
            walk:,
            chat_every_ms: 100,
            whisper: option.None,
            press: option.None,
            checks: [],
          ),
          // Past the test's deadline: only the stop can end the bot inside it.
          names: fixture_names(),
          routes: no_routes(),
          for_ms: 300_000,
          report: fn(_event) { Nil },
        ),
      )
    })
  let moves_of = fn(frames: List(Frame), unit_id: Int) {
    list.count(frames, fn(frame) {
      case frame.message_id == 0x0638 {
        True -> {
          let assert Ok(moved) = unit_movement.decode(frame.body)
            as "0x638 decodes"
          moved.unit_id == unit_id
        }
        False -> False
      }
    })
  }
  let unit_of_bot = fn(frames: List(Frame)) {
    list.find_map(frames, fn(frame) {
      case frame.message_id == 0x0262 {
        True ->
          case unit_create_player.decode(frame.body) {
            Ok(unit) if unit.name == character_name -> Ok(unit.unit_id)
            Ok(_) | Error(_) -> Error(Nil)
          }
        False -> Error(Nil)
      }
    })
  }
  let lines_of = fn(frames: List(Frame)) {
    list.count(frames, fn(frame) {
      case game_client.heard_line(frame:) {
        Ok(line) -> line.sender == character_name
        Error(Nil) -> False
      }
    })
  }
  let wants_a_move = walk != sitting_bot.Stand
  let #(frames, have) =
    game_client.read_until(game: player, have:, found: fn(frames) {
      lines_of(frames) >= 5
      && case unit_of_bot(frames), wants_a_move {
        Ok(_), False -> True
        Ok(unit_id), True -> moves_of(frames, unit_id) >= 1
        Error(Nil), _ -> False
      }
    })
  let assert Ok(bot_unit) = unit_of_bot(frames)
    as "the player is shown the bot's unit before its fifth line"
  let seen = Seen(moves: moves_of(frames, bot_unit), lines: lines_of(frames))
  sitting_bot.request_stop(bot)
  let _tally =
    open_wait.received(
      from: finished,
      what: "the bot to end when asked to stop",
    )
  let #(_frames, have) =
    game_client.read_until(game: player, have:, found: fn(frames) {
      list.contains(game_wire_support.destroyed_units(frames:), bot_unit)
    })
  #(seen, have)
}

// Whole server: a standing bot's connection sends no 0x0637 while a circling one sends one every 125 ms, so the server's relay shows the difference only over a real socket
pub fn a_standing_bot_sends_no_movement_and_a_circling_bot_does_the_same_run_test() -> Nil {
  use <- owned_test.run(60_000)
  // A client sends no movement while its player stands (opcode.0x637), and sends one
  // every 125 ms while it moves (opcode.0xf1); the circle is the second and stand the
  // first. The place is the player's own, so the bot's lines reach the player.
  let time = driven_time.new()
  let started = login_support.start(time:)
  let #(zed, zed_character) =
    new_player(started:, number: 1, character_name: "Zed Qu")
  send_play(game: zed, character_id: zed_character)
  let #(_burst, zed_have) = game_client.read_entry_kept(game: zed, have: <<>>)
  let place = Place(world_id: 1387, world_zone_id: 1100, x: 1.5, y: 2.5, z: 3.5)
  let #(standing, have) =
    a_place_run(
      started:,
      place:,
      character_name: "Standing Bot",
      walk: sitting_bot.Stand,
      player: zed,
      have: zed_have,
    )
  let #(circling, _have) =
    a_place_run(
      started:,
      place:,
      character_name: "Circling Bot",
      walk: sitting_bot.client_circle,
      player: zed,
      have:,
    )
  assert circling.lines >= 5 && circling.moves >= 1
    as "the control: the same run with the circle walk, the player reads five lines and sees the bot's unit move"
  assert standing.lines >= 5
    as "the verdict is read at the bot's fifth line, which the player did read"
  assert standing.moves == 0
    as "a standing bot sends no movement, so the player sees none of its unit"
  game_client.close(game: zed)
  login_support.stop(started)
}

// ---- what the bot's trainer duty sends and records ----

/// The creature unit the trainer is in the frames below: Adjutant Trixion, Creature2 36167
/// (faction 170, trainer column -1 in the fixture), whom a Dominion player may click.
const trainer_unit_id = 0x2002

/// The bot seated as a Dominion player of this level on a scripted peer, with the trainer duty
/// over the fixture's rows, telling each event to `events`. The level is the one in the bot's own
/// 0x0262 of the entry, where the server tells it (0x0938 comes only on a rise).
fn seated_to_train(
  peer peer: tutorial_bot_support.Peer,
  level level: Int,
  events events: process.Subject(sitting_bot.Event),
) -> sitting_bot.Sitting {
  seated_on(
    game: peer.game,
    walk: sitting_bot.Stand,
    faction_id: faction_level.dominion_faction,
    started_ms: 0,
    routes: no_routes(),
    level:,
    checks: [
      sitting_bot.TrainerCheck(sitting_bot.TrainerDuty(
        rows: sitting_trainer_support.rows(),
        every_ms: 1000,
      )),
    ],
    items: [],
    report: process.send(events, _),
  )
}

/// The line of the trainer check in the sitting's report.
fn trainer_line(sitting sitting: sitting_bot.Sitting) -> String {
  let assert Ok(line) =
    sitting_bot.checks_report(sitting:, now_ms: long_after_ms)
    |> list.find(string.starts_with(_, "trainer click:"))
    as "the report has the trainer check's line"
  line
}

pub fn a_bot_below_level_10_sends_no_click_and_says_not_seen_test() -> Nil {
  use <- owned_test.run(5000)
  // The server refuses a trainer window below level 10 (`interaction`'s level gate), and tells
  // a bot its level at entry in its own 0x0262, with no 0x0938 (that comes on a rise): a bot
  // seated at level 9 sends nothing and the check says so; one seated at level 10 clicks.
  let trixion_shown = [
    tutorial_bot_support.created_creature(
      unit_id: trainer_unit_id,
      creature_id: trainer_support.trixion,
    ),
  ]
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let events = process.new_subject()
  let sitting =
    list.fold(
      trixion_shown,
      seated_to_train(peer:, events:, level: 9),
      sitting_bot.read,
    )
  let sitting = sitting_bot.check_step(sitting:, index: 0)
  assert tutorial_bot_support.take_sent(peer:) == []
    as "a bot of level 9 sends no click"
  let line = trainer_line(sitting:)
  assert string.starts_with(line, "trainer click: NOT SEEN.")
    as "no click is not a pass"
  assert string.contains(line, "level 9")
    as "the line says the level that held the click back"
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let sitting =
    list.fold(
      trixion_shown,
      seated_to_train(peer:, events:, level: 10),
      sitting_bot.read,
    )
  let _sitting = sitting_bot.check_step(sitting:, index: 0)
  let assert [Frame(message_id: 0x07EA, ..)] =
    tutorial_bot_support.take_sent(peer:)
    as "a bot seated at level 10 sends the click on the trainer, told its level by no 0x0938"
  Nil
}

pub fn a_bot_told_it_holds_a_hobby_and_one_trade_still_learns_a_second_test() -> Nil {
  use <- owned_test.run(5000)
  // The server counts only the tradeskills a trainer teaches (`tradeskill_book.learn`), so a
  // bot told (0x0856) it holds Cooking (a hobby, Tradeskill 2) and one trade is still taught a
  // second: it clicks, then learns the first the trainer lists that it lacks.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let events = process.new_subject()
  let sitting = seated_to_train(peer:, events:, level: 10)
  let assert [held, second, ..] =
    sitting_trainer_support.listed_by_every_trainer()
    as "the fixture's trainer lists at least two tradeskills"
  let book = [
    store.HeldTradeskill(tradeskill_id: 2, experience: 0, active: True),
    store.HeldTradeskill(tradeskill_id: held, experience: 0, active: True),
  ]
  let sitting =
    list.fold(
      list.flatten([
        [
          tutorial_bot_support.created_creature(
            unit_id: trainer_unit_id,
            creature_id: trainer_support.trixion,
          ),
        ],
        tradeskill_book.login_list(
          book:,
          learned: set.new(),
          tables: fixture_tables.shared(),
          places: discovery.Places(character_id: 1, stored: dict.new()),
          talents: tradeskill_learn_support.no_talents(),
        ),
      ]),
      sitting,
      sitting_bot.read,
    )
  let sitting = sitting_bot.check_step(sitting:, index: 0)
  let sitting = sitting_bot.check_step(sitting:, index: 0)
  let assert [Frame(message_id: 0x07EA, ..), Frame(message_id: 0x0857, body:)] =
    tutorial_bot_support.take_sent(peer:)
    as "a bot holding a hobby and one trade sends the click, then the learn"
  let assert Ok(learn) = tradeskill_learn.decode(body)
    as "the bot's learn is one the client's reader reads"
  assert learn.learn_id == second
    as "it learns the first listed tradeskill it lacks"
  assert !string.contains(trainer_line(sitting:), "NOT SEEN")
    as "the check judges a case"
}

pub fn a_bot_told_it_holds_two_trades_learns_by_a_swap_test() -> Nil {
  use <- owned_test.run(5000)
  // At the most the server takes a learn only with a trade to drop
  // (`tradeskill_book.learn`, `replaced_id` an active taught entry), as the trainer window
  // sends it: a bot told (0x0856) it holds two trades learns a third and names one it holds.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let events = process.new_subject()
  let sitting = seated_to_train(peer:, events:, level: 10)
  let assert [first, second, third, ..] =
    sitting_trainer_support.listed_by_every_trainer()
    as "the fixture's trainer lists at least three tradeskills"
  let book = [
    store.HeldTradeskill(tradeskill_id: first, experience: 0, active: True),
    store.HeldTradeskill(tradeskill_id: second, experience: 0, active: True),
  ]
  let sitting =
    list.fold(
      [
        tutorial_bot_support.created_creature(
          unit_id: trainer_unit_id,
          creature_id: trainer_support.trixion,
        ),
        ..tradeskill_book.login_list(
          book:,
          learned: set.new(),
          tables: fixture_tables.shared(),
          places: discovery.Places(character_id: 1, stored: dict.new()),
          talents: tradeskill_learn_support.no_talents(),
        )
      ],
      sitting,
      sitting_bot.read,
    )
  let sitting = sitting_bot.check_step(sitting:, index: 0)
  let sitting = sitting_bot.check_step(sitting:, index: 0)
  let assert [Frame(message_id: 0x07EA, ..), Frame(message_id: 0x0857, body:)] =
    tutorial_bot_support.take_sent(peer:)
    as "a bot at the most sends the click, then the learn"
  let assert Ok(learn) = tradeskill_learn.decode(body)
  assert learn.learn_id == third
    as "it learns the first listed tradeskill it lacks"
  assert learn.replaced_id == first
    as "and names a trade it holds, which the server takes at the most"
  assert !string.contains(trainer_line(sitting:), "NOT SEEN")
    as "the check judges a case"
  Nil
}

pub fn the_sitting_bot_records_a_learn_reply_once_not_per_frame_test() -> Nil {
  use <- owned_test.run(5000)
  // The reply to a learn is one 0x0860 for the tradeskill the bot asked for. The server
  // may send more 0x0860 (the same entry again, another tradeskill's): the bot books one
  // answer, and none for a tradeskill it did not ask for.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let events = process.new_subject()
  let sitting = seated_to_train(peer:, events:, level: 10)
  let sitting =
    list.fold(
      [
        tutorial_bot_support.created_creature(
          unit_id: trainer_unit_id,
          creature_id: trainer_support.trixion,
        ),
      ],
      sitting,
      sitting_bot.read,
    )
  let sitting = sitting_bot.check_step(sitting:, index: 0)
  let sitting = sitting_bot.check_step(sitting:, index: 0)
  let assert [Frame(message_id: 0x07EA, ..), Frame(message_id: 0x0857, ..)] =
    tutorial_bot_support.take_sent(peer:)
    as "the bot sent the click, then the learn"
  let assert [asked, other, ..] =
    sitting_trainer_support.listed_by_every_trainer()
    as "the fixture's trainer lists at least two tradeskills"
  let answer = fn(tradeskill_id: Int) {
    tradeskill_book.frame(
      entry: store.HeldTradeskill(tradeskill_id:, experience: 0, active: True),
      talents: tradeskill_learn_support.no_talents(),
    )
  }
  let sitting =
    list.fold(
      [answer(asked), answer(asked), answer(other)],
      sitting,
      sitting_bot.read,
    )
  let answered =
    already_there.drained(
      from: events,
      because: "the bot reported each event while it read the frames, in this process",
    )
    |> list.filter(fn(event) {
      case event {
        sitting_bot.LearnAnswered(..) -> True
        _ -> False
      }
    })
  assert answered == [sitting_bot.LearnAnswered(tradeskill_id: asked)]
    as "three 0x0860 are one answer, for the tradeskill the bot asked for"
  assert string.starts_with(trainer_line(sitting:), "trainer click: PASS.")
    as "the answer to the learn passes the check"
}

// ---- what the bot's equip duty sends and records ----

/// The piece of a Novice set the check moves with this name; the item worn at each bag index
/// has the guid 500 plus the index.
fn worn_piece(name: String) -> equip_checks.Piece {
  let assert Ok(piece) =
    list.find(equip_checks.pieces, fn(piece) { piece.name == name })
    as "the check moves a piece of this name"
  piece
}

/// The items worn as the seven pieces, at location 0.
fn worn_novice() -> List(SharedItem) {
  list.map(equip_checks.pieces, fn(piece) {
    loadout_support.item(
      location: 0,
      index: piece.bag_index,
      id: 500 + piece.bag_index,
    )
  })
}

/// The bot seated as a player with these items, with the equip duty, telling each event to
/// `events`.
fn seated_to_equip(
  peer peer: tutorial_bot_support.Peer,
  items items: List(SharedItem),
  events events: process.Subject(sitting_bot.Event),
) -> sitting_bot.Sitting {
  seated_on(
    game: peer.game,
    walk: sitting_bot.Stand,
    faction_id: faction_level.dominion_faction,
    started_ms: 0,
    routes: no_routes(),
    level: 1,
    checks: [sitting_bot.EquipCheck(every_ms: 1000)],
    items:,
    report: process.send(events, _),
  )
}

/// The 0x0569 for the item, placed at the location and index.
fn moved_frame(
  item_guid item_guid: Int,
  location location: Int,
  index index: Int,
) -> Frame {
  message_support.encoded_frame(
    item_moved.message_id,
    item_moved.encode(item_moved.ItemMoved(
      item_guid:,
      place: location * 256 + index,
    )),
  )
}

/// The display a worn Novice piece shows: any one that is not 0.
const worn_display = 4321

/// The 0x0933 that shows the bot's own unit with this slot at this display (0 empties it).
fn look_frame(slot slot: Int, display display: Int) -> Frame {
  frames.item_visuals_frame(unit_id: checked_bot_unit_id, item_visuals: [
    ItemVisual(slot:, display_id: display, item_color_set_id: 0, dye: 0),
  ])
}

/// The 0x093A for the bot's own unit that names this property.
fn stats_frame(property_id property_id: Int) -> Frame {
  frames.properties_changed_frame(unit_id: checked_bot_unit_id, properties: [
    UnitProperty(property_id:, base: 0, value: 0),
  ])
}

/// The frames the server sends for a move of the piece: 0x0569, then the look and the stats,
/// or the stats and then the look when `look_first` is false.
fn answers_to_a_move(
  piece piece: equip_checks.Piece,
  location location: Int,
  index index: Int,
  look_first look_first: Bool,
) -> List(Frame) {
  let assert [property_id, ..] = piece.property_ids
  let moved = moved_frame(item_guid: 500 + piece.bag_index, location:, index:)
  let display = case location == equip_checks.bag_location {
    True -> 0
    False -> worn_display
  }
  let look = look_frame(slot: piece.item_slot_id, display:)
  let stats = stats_frame(property_id:)
  case look_first {
    True -> [moved, look, stats]
    False -> [moved, stats, look]
  }
}

/// The lines of the report that are of the equip check.
fn equip_lines(sitting sitting: sitting_bot.Sitting) -> List(String) {
  report_lines(sitting:, starting: "equip ")
}

/// The lines of the report that start with the text.
fn report_lines(
  sitting sitting: sitting_bot.Sitting,
  starting starting: String,
) -> List(String) {
  sitting_bot.checks_report(sitting:, now_ms: long_after_ms)
  |> list.filter(string.starts_with(_, starting))
}

/// The move a frame the bot sent is.
fn move_of(frame frame: Frame) -> item_move.ItemMove {
  let assert Frame(message_id: 0x0182, body:) = frame as "the bot sent a 0x0182"
  let assert Ok(move) = item_move.decode(body)
    as "the bot's move is one the client's reader reads"
  move
}

pub fn the_bot_sends_each_move_then_reads_its_answer_before_the_next_test() -> Nil {
  use <- owned_test.run(5000)
  // The client sends one move at a time and refuses another for 10 s, so the bot sends the
  // move off, waits for its answer, and only then sends the move back.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let events = process.new_subject()
  let sitting = seated_to_equip(peer:, items: worn_novice(), events:)
  let sitting = sitting_bot.check_step(sitting:, index: 0)
  let assert [off] = tutorial_bot_support.take_sent(peer:)
    as "the first step sends one move"
  assert move_of(off)
    == item_move.ItemMove(
      from: ItemPlace(location: 0, bag_index: 0),
      to: ItemPlace(location: 1, bag_index: 0),
    )
    as "the chest goes to the first empty bag slot"
  let sitting = sitting_bot.check_step(sitting:, index: 0)
  assert tutorial_bot_support.take_sent(peer:) == []
    as "nothing goes while the move waits for its answer"
  let chest = worn_piece("chest")
  let sitting =
    list.fold(
      answers_to_a_move(piece: chest, location: 1, index: 0, look_first: True),
      sitting,
      sitting_bot.read,
    )
  let assert [back] = tutorial_bot_support.take_sent(peer:)
    as "the last reply lets the move back go at once, not at the next tick"
  let _sitting = sitting_bot.check_step(sitting:, index: 0)
  assert tutorial_bot_support.take_sent(peer:) == []
    as "the tick sends nothing more while the move back waits"
  assert move_of(back)
    == item_move.ItemMove(
      from: ItemPlace(location: 1, bag_index: 0),
      to: ItemPlace(location: 0, bag_index: 0),
    )
    as "the chest goes back to its own slot"
}

pub fn the_bot_judges_stats_and_visuals_in_either_order_test() -> Nil {
  use <- owned_test.run(5000)
  // The server sends the look and the stats together and the client does not rely on their
  // order, so a bot that reads either first passes the same.
  list.each([True, False], fn(look_first) {
    let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
    let events = process.new_subject()
    let chest = worn_piece("chest")
    let items = [loadout_support.item(location: 0, index: 0, id: 500)]
    let sitting = seated_to_equip(peer:, items:, events:)
    let step = fn(sitting, location, index) {
      let sitting = sitting_bot.check_step(sitting:, index: 0)
      let assert [_move] = tutorial_bot_support.take_sent(peer:)
        as "the bot sends one move"
      list.fold(
        answers_to_a_move(piece: chest, location:, index:, look_first:),
        sitting,
        sitting_bot.read,
      )
    }
    let sitting = step(sitting, 1, 0)
    let sitting = step(sitting, 0, 0)
    let assert [line, ..] = equip_lines(sitting:)
    assert string.starts_with(line, "equip chest: PASS.")
      as {
        "the chest passes when look comes first: " <> string.inspect(look_first)
      }
  })
}

pub fn the_bot_reports_one_line_per_piece_test() -> Nil {
  use <- owned_test.run(5000)
  // The report has one line for each of the seven pieces and none for another item the bot
  // holds, whether worn or in the bag.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let events = process.new_subject()
  let others = [
    loadout_support.item(location: 0, index: 7, id: 900),
    loadout_support.item(location: 1, index: 0, id: 901),
  ]
  let sitting =
    seated_to_equip(peer:, items: list.append(worn_novice(), others), events:)
  let lines = equip_lines(sitting:)
  assert list.map(lines, fn(line) {
      let assert Ok(name) = string.split(line, ":") |> list.first
      name
    })
    == list.map(equip_checks.pieces, fn(piece) { "equip " <> piece.name })
    as "one line for each piece of the table, in its order, and none for another item"
  assert list.all(lines, string.contains(_, "NOT SEEN. no move was sent"))
    as "a bot that moved nothing says so for each"
}

pub fn a_look_with_the_wrong_display_for_the_direction_fails_test() -> Nil {
  use <- owned_test.run(5000)
  // A 0x0933 must empty the slot on the move off and show a display on the move back, so a
  // server that sends the slot with the wrong display fails the chest in either direction.
  // A move off with the wrong display is not settled, so no move back goes: the line is read
  // long after the window.
  let chest = worn_piece("chest")
  let items = [loadout_support.item(location: 0, index: 0, id: 500)]
  let line_after = fn(off_display: Int, back_display: option.Option(Int)) {
    let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
    let events = process.new_subject()
    let sitting = seated_to_equip(peer:, items:, events:)
    let step = fn(sitting, location, display) {
      let sitting = sitting_bot.check_step(sitting:, index: 0)
      let assert [_move] = tutorial_bot_support.take_sent(peer:)
        as "the bot sends one move"
      let assert [property_id, ..] = chest.property_ids
      list.fold(
        [
          moved_frame(item_guid: 500, location:, index: 0),
          look_frame(slot: chest.item_slot_id, display:),
          stats_frame(property_id:),
        ],
        sitting,
        sitting_bot.read,
      )
    }
    let sitting = step(sitting, 1, off_display)
    let sitting = case back_display {
      option.Some(display) -> step(sitting, 0, display)
      option.None -> sitting
    }
    let assert [line, ..] = equip_lines(sitting:)
    line
  }
  assert string.starts_with(
    line_after(0, option.Some(worn_display)),
    "equip chest: PASS.",
  )
    as "the slot emptied on the move off and shown on the move back passes"
  assert string.starts_with(
    line_after(worn_display, option.None),
    "equip chest: FAIL.",
  )
    as "a slot still showing its display after the move off fails"
  assert string.starts_with(line_after(0, option.Some(0)), "equip chest: FAIL.")
    as "a slot still empty after the move back fails"
}

pub fn equip_is_refused_with_press_at_prepare_and_trainer_test() -> Nil {
  use <- owned_test.run(5000)
  // The flag asks for the equip check in a run that sits. The run it cannot share is refused:
  // the preparation, the press and its target, and the trainer check, which also moves the
  // bot's tradeskills. The combinations and sentences are this tool's own choice.
  let equip_of = fn(arguments) {
    sitting_bot.parse_arguments(arguments)
    |> result.map(fn(options) { options.equip })
  }
  let near = ["--near", "Zed Qu"]
  assert equip_of(list.append(near, ["--equip"])) == Ok(True)
    as "a bot beside a character takes the flag"
  assert equip_of(near) == Ok(False) as "the flag is off unless given"
  assert equip_of(
      list.append(["--place", "1387,1100,1.5,2.5,3.5"], ["--equip"]),
    )
    == Ok(True)
    as "a bot at a place takes the flag"
  list.each(
    [
      ["--prepare"],
      ["--press", "Blast", "--at", "Zed Qu"],
      ["--trainer"],
    ],
    fn(other) {
      assert equip_of(list.flatten([near, ["--equip"], other]))
        == Error(sitting_bot.EquipTakesNoPrepareOrPressOrTrainer)
        as "the flag is refused with a run that is not the full one"
    },
  )
}

pub fn an_unrelated_items_move_in_the_window_does_not_count_test() -> Nil {
  use <- owned_test.run(5000)
  // A 0x0569 for an item the bot did not move, however it comes with the stats and look of
  // the chest, is not the answer: the check keeps waiting and does not pass.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let events = process.new_subject()
  let items = [loadout_support.item(location: 0, index: 0, id: 500)]
  let sitting = seated_to_equip(peer:, items:, events:)
  let sitting = sitting_bot.check_step(sitting:, index: 0)
  let assert [_off] = tutorial_bot_support.take_sent(peer:)
    as "the bot sends the move off"
  let sitting =
    list.fold(
      [
        moved_frame(item_guid: 999, location: 1, index: 0),
        look_frame(slot: 1, display: 0),
        stats_frame(property_id: 7),
      ],
      sitting,
      sitting_bot.read,
    )
  let sitting = sitting_bot.check_step(sitting:, index: 0)
  assert tutorial_bot_support.take_sent(peer:) == []
    as "the move of another item is not the answer, so the move back waits"
  let assert [line, ..] = equip_lines(sitting:)
  assert string.starts_with(line, "equip chest: NOT SEEN.")
    as "a move nothing answered is not a pass"
}

// ---- what the bot reads of a creature's drop ----

/// The Item2 ids of a Dominion-only and an Exile-only quest item, and the creature the bot
/// kills for them.
const dominion_quest_item = 6955

const exile_quest_item = 6954

const dropping_creature = 36_884

/// The bot, a Dominion player, seated to kill the creature for quest items that its quest's
/// `questPlayerFactionEnum` gives (1 Dominion only, 0 Exile only).
fn seated_to_drop(
  peer peer: tutorial_bot_support.Peer,
  events events: process.Subject(sitting_bot.Event),
) -> sitting_bot.Sitting {
  seated_on(
    game: peer.game,
    walk: sitting_bot.Stand,
    faction_id: faction_level.dominion_faction,
    started_ms: runtime.now().monotonic_ms,
    routes: no_routes(),
    level: 1,
    checks: [
      sitting_bot.DropCheck(sitting_bot.DropDuty(
        creature_id: dropping_creature,
        quest_items: dict.from_list([
          #(dominion_quest_item, 1),
          #(exile_quest_item, 0),
        ]),
        rows: tutorial_bot_support.fight_rows(),
        every_ms: 1000,
      )),
    ],
    items: warrior_bag(),
    report: process.send(events, _),
  )
}

/// The Warrior's level-1 abilities at bag index 0 to 2 (location 4), whose first, Relentless
/// Strikes, strikes at no cost and no recharge (`fight_plan_test`).
fn warrior_bag() -> List(SharedItem) {
  [
    loadout_support.item(location: 4, index: 0, id: 18_309),
    loadout_support.item(location: 4, index: 1, id: 37_968),
    loadout_support.item(location: 4, index: 2, id: 38_017),
  ]
}

/// The 0x088C that marks the unit dead.
fn dead_frame(unit_id unit_id: Int) -> Frame {
  let assert Ok(body) =
    unit_death_state.encode(UnitDeathState(
      unit_id:,
      dead: 1,
      unread_3: 0,
      health: 0,
    ))
    as "0x88c encodes"
  Frame(message_id: 0x088C, body:)
}

/// The units the bot's presses among these frames name, in order.
fn pressed_at(frames frames: List(Frame)) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id {
      0x009A ->
        cast_ability.decode(frame.body)
        |> result.map(fn(press) { press.target_unit_id })
        |> result.replace_error(Nil)
      _ -> Error(Nil)
    }
  })
}

/// The lines of the report that are of the drop check.
fn drop_lines(sitting sitting: sitting_bot.Sitting) -> List(String) {
  report_lines(sitting:, starting: "quest item drop")
}

/// The 0x0111 that adds the item for this reason.
fn granted_frame(item2_id item2_id: Int, reason reason: Int) -> Frame {
  loadout_support.added_for(
    item: loadout_support.item(location: 1, index: 3, id: item2_id),
    reason:,
  )
}

pub fn the_sitting_bot_reads_a_reason_15_grant_as_a_quest_item_grant_test() -> Nil {
  use <- owned_test.run(5000)
  // A creature's drop is a 0x0111 of the reason 15 (Loot); the same item added at entry or by
  // a purchase has another reason and is no drop.
  let events = process.new_subject()
  let silent =
    seated_to_drop(
      peer: tutorial_bot_support.scripted_peer(limit: socket_read.Open),
      events:,
    )
  assert drop_lines(silent)
    |> list.map(string.slice(_, 0, 26))
    == ["quest item drop: NOT SEEN."]
    as "no grant read is not seen"
  let entry =
    sitting_bot.read(silent, granted_frame(dominion_quest_item, reason: 49))
  assert list.map(drop_lines(entry), string.slice(_, 0, 26))
    == ["quest item drop: NOT SEEN."]
    as "an item added for the entry is no drop"
  let own =
    sitting_bot.read(silent, granted_frame(dominion_quest_item, reason: 15))
  assert list.map(drop_lines(own), string.slice(_, 0, 22))
    == ["quest item drop: PASS."]
    as "a Dominion-only item dropped to a Dominion bot passes"
  let other =
    sitting_bot.read(silent, granted_frame(exile_quest_item, reason: 15))
  assert list.map(drop_lines(other), string.slice(_, 0, 22))
    == ["quest item drop: FAIL."]
    as "an Exile-only item dropped to a Dominion bot fails"
  let off =
    seated_on(
      game: tutorial_bot_support.scripted_peer(limit: socket_read.Open).game,
      walk: sitting_bot.Stand,
      faction_id: faction_level.dominion_faction,
      started_ms: 0,
      routes: no_routes(),
      level: 1,
      checks: [],
      items: [],
      report: fn(_event) { Nil },
    )
  assert drop_lines(sitting_bot.read(
      off,
      granted_frame(dominion_quest_item, reason: 15),
    ))
    == []
    as "a run with no --drop says nothing of drops"
}

pub fn drop_takes_a_creature_and_is_refused_with_press_prepare_and_equip_test() -> Nil {
  use <- owned_test.run(5000)
  // The flag asks for the drop check in a run that sits. The run it cannot share is refused:
  // the preparation, the press and its target, and the equip check, which moves items into the
  // bag the loot arrives in. The combinations and sentences are this tool's own choice.
  let drop_of = fn(arguments) {
    sitting_bot.parse_arguments(arguments)
    |> result.map(fn(options) { options.drop })
  }
  let near = ["--near", "Zed Qu"]
  assert drop_of(list.append(near, ["--drop", "36884"]))
    == Ok(option.Some(36_884))
    as "a bot beside a character takes the creature"
  assert drop_of(near) == Ok(option.None) as "the flag is off unless given"
  assert drop_of(
      list.append(["--place", "1387,1100,1.5,2.5,3.5"], ["--drop", "7"]),
    )
    == Ok(option.Some(7))
    as "a bot at a place takes the flag"
  assert drop_of(list.append(near, ["--drop", "Xeno"]))
    == Error(sitting_bot.NotACreature(text: "Xeno"))
    as "a name is no Creature2 id"
  assert drop_of(list.append(near, ["--drop"]))
    == Error(sitting_bot.MissingValue(flag: "--drop"))
    as "the flag takes a value"
  assert drop_of(list.append(near, ["--drop", "1", "--drop", "2"]))
    == Error(sitting_bot.DropTwice)
    as "the flag is given once"
  list.each(
    [
      ["--prepare"],
      ["--prepared"],
      ["--press", "Blast", "--at", "Zed Qu"],
    ],
    fn(other) {
      assert drop_of(list.flatten([near, ["--drop", "7"], other]))
        == Error(sitting_bot.DropIsForTheFullRun)
        as "the flag is refused with a run that is not the full one"
    },
  )
  assert drop_of(list.flatten([near, ["--drop", "7", "--equip"]]))
    == Error(sitting_bot.FlagsExclude(first: "--drop", second: "--equip"))
    as "the drop and the equip check are two runs"
  assert drop_of(list.flatten([near, ["--drop", "7", "--trainer"]]))
    == Ok(option.Some(7))
    as "the trainer check and the drop check share a run"
}

pub fn the_drop_press_goes_to_a_unit_not_told_dead_and_not_to_a_corpse_test() -> Nil {
  use <- owned_test.run(5000)
  // Two units of the creature are shown, the lower dead: the bot presses at the other, not at the
  // corpse that would block every living unit of the creature, and presses at none when both are
  // dead.
  let creature_units = [
    tutorial_bot_support.created_creature(
      unit_id: 4,
      creature_id: dropping_creature,
    ),
    tutorial_bot_support.created_creature(
      unit_id: 9,
      creature_id: dropping_creature,
    ),
  ]
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let events = process.new_subject()
  let shown =
    list.fold(creature_units, seated_to_drop(peer:, events:), sitting_bot.read)
  let one_dead = sitting_bot.read(shown, dead_frame(unit_id: 4))
  let _sitting = sitting_bot.check_step(sitting: one_dead, index: 0)
  assert pressed_at(frames: tutorial_bot_support.take_sent(peer:)) == [9]
    as "the living unit is pressed at, though a lower unit id is dead"
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let both_dead =
    list.fold(creature_units, seated_to_drop(peer:, events:), sitting_bot.read)
    |> sitting_bot.read(dead_frame(unit_id: 4))
    |> sitting_bot.read(dead_frame(unit_id: 9))
  let _sitting = sitting_bot.check_step(sitting: both_dead, index: 0)
  assert pressed_at(frames: tutorial_bot_support.take_sent(peer:)) == []
    as "no press goes to a corpse"
}

pub fn equip_answers_options_test() -> Nil {
  use <- owned_test.run(5000)
  // The flag names the saved sweep the equip probes are read from, in a run that sits and moves
  // items in its bag: the run it cannot share is refused, as `--drop` is, each with a variant of
  // its own. The combinations and sentences are this tool's own choice.
  let answers_of = fn(arguments) {
    sitting_bot.parse_arguments(arguments)
    |> result.map(fn(options) { options.equip_answers })
  }
  let near = ["--near", "Zed Qu"]
  assert answers_of(list.append(near, ["--equip-answers", "sweep/report.json"]))
    == Ok(option.Some("sweep/report.json"))
    as "a bot beside a character takes the file"
  assert answers_of(near) == Ok(option.None) as "the flag is off unless given"
  assert answers_of(
      list.append(["--place", "1387,1100,1.5,2.5,3.5"], [
        "--equip-answers",
        "report.json",
      ]),
    )
    == Ok(option.Some("report.json"))
    as "a bot at a place takes the flag"
  assert answers_of(list.append(near, ["--equip-answers"]))
    == Error(sitting_bot.MissingValue(flag: "--equip-answers"))
    as "the flag takes a value"
  assert answers_of(list.append(near, ["--equip-answers", ""]))
    == Error(sitting_bot.MissingValue(flag: "--equip-answers"))
    as "an empty value is no file"
  assert answers_of(
      list.append(near, [
        "--equip-answers",
        "a.json",
        "--equip-answers",
        "b.json",
      ]),
    )
    == Error(sitting_bot.EquipAnswersTwice)
    as "the flag is given once"
  list.each(
    [
      ["--prepare"],
      ["--prepared"],
      ["--press", "Blast", "--at", "Zed Qu"],
      ["--at", "Zed Qu"],
    ],
    fn(other) {
      assert answers_of(
          list.flatten([near, ["--equip-answers", "a.json"], other]),
        )
        == Error(sitting_bot.EquipAnswersIsForTheFullRun)
        as "the flag is refused with a run that is not the full one"
    },
  )
  assert answers_of(
      list.flatten([near, ["--equip-answers", "a.json", "--equip"]]),
    )
    == Error(sitting_bot.FlagsExclude(
      first: "--equip-answers",
      second: "--equip",
    ))
    as "the probes and the move of the worn pieces are two checks of one bag"
  assert answers_of(
      list.flatten([near, ["--equip-answers", "a.json", "--drop", "7"]]),
    )
    == Error(sitting_bot.FlagsExclude(
      first: "--equip-answers",
      second: "--drop",
    ))
    as "the probes and the drop check are two checks of one bag"
  assert answers_of(
      list.flatten([near, ["--equip-answers", "a.json", "--trainer"]]),
    )
    == Error(sitting_bot.FlagsExclude(
      first: "--equip-answers",
      second: "--trainer",
    ))
    as "the probes and the trainer check are two runs"
}

pub fn the_equip_gap_entry_names_the_probe_gaps_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let equip_entries =
    sitting_bot.gaps()
    |> list.filter(fn(entry) { entry.area == "Sitting bot equip" })
    |> list.map(fn(entry) { entry.missing })
  let text = string.join(equip_entries, "\n")
  assert equip_entries != [] as "the equip check states its gaps"
  assert !string.contains(text, "from the bag")
    as "an equip from the bag is judged by the probes, so no entry says it is not"
  // Each gap of the probes, one word or phrase of each.
  let stated = [
    #("exact", "the code of a requirement refusal"),
    #("0x0933", "the look of an equipped probe"),
    #("0x093A", "its stats"),
    #("prerequisite", "an item with a prerequisite"),
    #("bind-on-equip", "an item that binds"),
    #("unique-equipped", "an item of which one may be worn"),
    #("bags", "a bag"),
  ]
  list.each(stated, fn(row) {
    let #(word, what) = row
    assert string.contains(text, word) as { "the entry names " <> what }
  })
}

/// What the bot's bag and worn items hold, as Item2 id, location and bag index.
fn bot_places(pool: pog.Connection) -> List(#(Int, Int, Int)) {
  let assert Ok(returned) =
    pog.query(
      "select item2_id, location::int, bag_index from character_item join character using (character_id) where character.name = 'Sitting Bot' order by location, bag_index",
    )
    |> pog.returning({
      use item2_id <- decode.field(0, decode.int)
      use location <- decode.field(1, decode.int)
      use bag_index <- decode.field(2, decode.int)
      decode.success(#(item2_id, location, bag_index))
    })
    |> pog.execute(pool)
    as "the places read"
  returned.rows
}

pub fn the_seat_holds_the_probes_test() -> Nil {
  use <- owned_test.run(60_000)
  let pool = pool()
  insert_named(pool, "Zed Qu")
  let tables = fixture_tables.shared()
  let probes = [8534, 81_359, 81_344]
  let novice = [
    #(81_359, 0, 0),
    #(81_344, 0, 1),
    #(81_381, 0, 3),
    #(81_345, 0, 4),
    #(81_380, 0, 5),
    #(8534, 0, 15),
    #(81_346, 0, 16),
  ]
  let expected =
    list.append(novice, [#(8534, 1, 0), #(81_359, 1, 1), #(81_344, 1, 2)])
  let assert Ok(seat) = sitting_bot.seat(pool:, near: "Zed Qu")
    as "the bot is seated"
  let assert Ok(profile) = sitting_bot.bot_profile(pool:, seat:)
    as "the bot's profile is read"
  assert sitting_bot.seat_probes(
      pool:,
      seat:,
      tables:,
      profile:,
      item2_ids: probes,
    )
    == Ok(Nil)
    as "the probes are seated"
  assert bot_places(pool) == expected
    as "the bot holds its Novice set worn and the three probes in bag slots 0 to 2"
  let assert Ok(seat) = sitting_bot.seat(pool:, near: "Zed Qu")
    as "the bot is seated again"
  assert sitting_bot.seat_probes(
      pool:,
      seat:,
      tables:,
      profile:,
      item2_ids: probes,
    )
    == Ok(Nil)
    as "the probes are seated again"
  assert bot_places(pool) == expected
    as "a second seat gives the same rows, and no probe twice"
}

// ---- the hunt: a bot that targets, draws its weapons, auto-attacks and kills ----

const hunted_creature = 24_099

/// The bot as the hunt of the Battlebot seats it, timed by the driven `time`, with the Warrior's bag.
fn seated_to_hunt(
  peer peer: tutorial_bot_support.Peer,
  time time: driven_time.Time,
  events events: process.Subject(sitting_bot.Event),
) -> sitting_bot.Sitting {
  seated_to_hunt_looting(peer:, time:, events:, loot: False)
}

/// The same bot, with the loot flag of the hunt as `loot` says.
fn seated_to_hunt_looting(
  peer peer: tutorial_bot_support.Peer,
  time time: driven_time.Time,
  events events: process.Subject(sitting_bot.Event),
  loot loot: Bool,
) -> sitting_bot.Sitting {
  seated_on(
    game: peer.game,
    walk: sitting_bot.Stand,
    faction_id: faction_level.dominion_faction,
    started_ms: runtime.now().monotonic_ms,
    routes: no_routes(),
    level: 1,
    checks: [
      sitting_bot.HuntCheck(
        sitting_bot.HuntDuty(
          creature_id: option.Some(hunted_creature),
          weapons_of: option.None,
          loot:,
          every_ms: 250,
          clock: fn() { driven_time.now(time:).monotonic_ms },
        ),
      ),
    ],
    items: warrior_bag(),
    report: process.send(events, _),
  )
}

/// The lines of the report that are of the hunt.
fn hunt_lines(sitting sitting: sitting_bot.Sitting) -> List(String) {
  report_lines(sitting:, starting: "hunt ")
}

pub fn a_pickup_unit_0x262_is_read_and_does_not_crash_the_bot_test() -> Nil {
  use <- owned_test.run(5000)
  // A pickup unit (type 18) is a loot pinata: the bot reads its 0x262 as no creature and no
  // player, and says nothing of it as a creature.
  let pickup = tutorial_bot_support.created_pickup(unit_id: 0x2002)
  assert sitting_bot.events_of(pickup) == []
    as "a pickup's 0x262 gives no creature and no player event"
  let #(book, events) = read_by_bot(frames: [pickup])
  assert events == [] as "the bot books it as no event"
  assert creature_book.creature_of(book:, unit_id: 0x2002) == Error(Nil)
    as "and holds no creature for its unit"
  assert game_client.observe(others: dict.new(), frame: pickup)
    |> dict.keys
    == [0x2002]
    as "the observer holds it at its place"
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let sitting =
    sitting_bot.read(
      seated_to_hunt(
        peer:,
        time: driven_time.new(),
        events: process.new_subject(),
      ),
      pickup,
    )
  assert hunt_lines(sitting:) != []
    as "a sitting that read it goes on and reports its hunt"
  assert tutorial_bot_support.take_sent(peer:) == []
    as "and it sent nothing for the pickup"
}

pub fn hunt_arguments_are_read_or_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // The flags are this tool's own contract: --hunt takes a Creature2 id, once, in a full run
  // that is not the equip, drop or trainer run; --weapons-of takes the name of the player whose
  // weapons the bot watches, once, in a full run. The sentences are the tool's own choice.
  let hunt_of = fn(arguments) {
    sitting_bot.parse_arguments(arguments)
    |> result.map(fn(options) { #(options.hunt, options.weapons_of) })
  }
  let near = ["--near", "Zed Qu"]
  let with = fn(more: List(String)) { list.append(near, more) }
  assert hunt_of(with(["--hunt", "24099"]))
    == Ok(#(option.Some(24_099), option.None))
    as "a bot beside a character takes the creature"
  assert hunt_of(["--place", "1387,1100,1.5,2.5,3.5", "--hunt", "24099"])
    == Ok(#(option.Some(24_099), option.None))
    as "a bot at a place takes it"
  assert hunt_of(near) == Ok(#(option.None, option.None))
    as "both are off unless given"
  assert hunt_of(with(["--hunt", "Battlebot"]))
    == Error(sitting_bot.NotAHunt(text: "Battlebot"))
    as "a name is no Creature2 id"
  assert hunt_of(with(["--hunt", "1", "--hunt", "2"]))
    == Error(sitting_bot.HuntTwice)
    as "the flag is given once"
  assert hunt_of(with(["--hunt"]))
    == Error(sitting_bot.MissingValue(flag: "--hunt"))
    as "the flag takes a value"
  list.each(
    [["--prepare"], ["--prepared"], ["--press", "Blast", "--at", "Zed Qu"]],
    fn(other) {
      assert hunt_of(list.flatten([near, ["--hunt", "24099"], other]))
        == Error(sitting_bot.HuntIsForTheFullRun(flag: "--hunt"))
        as "the flag is refused with a run that is not the full one"
    },
  )
  list.each(
    [
      #("--drop", ["--drop", "7"]),
      #("--trainer", ["--trainer"]),
      #("--equip", ["--equip"]),
      #("--equip-answers", ["--equip-answers", "a.json"]),
    ],
    fn(row) {
      let #(flag, other) = row
      assert hunt_of(list.flatten([near, ["--hunt", "24099"], other]))
        == Error(sitting_bot.FlagsExclude(first: "--hunt", second: flag))
        as { "the hunt and " <> flag <> " are two runs" }
    },
  )
  assert hunt_of(with(["--weapons-of", "Hunter"]))
    == Ok(#(option.None, option.Some("Hunter")))
    as "a bot beside a character watches the player named"
  assert hunt_of(with(["--weapons-of"]))
    == Error(sitting_bot.MissingValue(flag: "--weapons-of"))
    as "the flag takes a name"
  assert hunt_of(with(["--weapons-of", ""]))
    == Error(sitting_bot.MissingValue(flag: "--weapons-of"))
    as "an empty name is no name"
  assert hunt_of(with(["--weapons-of", "A", "--weapons-of", "B"]))
    == Error(sitting_bot.WeaponsOfTwice)
    as "the flag is given once"
  assert hunt_of(with(["--weapons-of", "Hunter", "--prepare"]))
    == Error(sitting_bot.HuntIsForTheFullRun(flag: "--weapons-of"))
    as "it is refused with a run that is not the full one"
  // --loot takes the drops of what --hunt kills, so it is given with --hunt; the sentences are
  // the tool's own choice.
  let loot_of = fn(arguments) {
    sitting_bot.parse_arguments(arguments)
    |> result.map(fn(options) { options.loot })
  }
  assert loot_of(with(["--hunt", "24099", "--loot", "--walk", "stand"]))
    == Ok(True)
    as "the flag with a hunt and a bot that stands turns the loot on"
  assert loot_of(with(["--loot", "--walk", "stand", "--hunt", "24099"]))
    == Ok(True)
    as "in either order"
  assert loot_of(with(["--hunt", "24099", "--loot"]))
    == Error(sitting_bot.LootNeedsStand)
    as "a bot beside a character follows it unless told to stand, and loot judges range from one place"
  assert loot_of(with(["--hunt", "24099", "--loot", "--walk", "follow"]))
    == Error(sitting_bot.LootNeedsStand)
    as "a following bot leaves the place its drops are judged from"
  assert loot_of(with(["--hunt", "24099", "--loot", "--walk", "circle"]))
    == Error(sitting_bot.LootNeedsStand)
    as "so does a circling one"
  assert loot_of(with(["--hunt", "24099"])) == Ok(False)
    as "the loot is off unless given"
  assert loot_of(with(["--loot"])) == Error(sitting_bot.LootNeedsHunt)
    as "the flag without --hunt is refused"
  assert loot_of(with(["--weapons-of", "Hunter", "--loot"]))
    == Error(sitting_bot.LootNeedsHunt)
    as "a witness hunts nothing, so it takes no loot"
  assert loot_of(with(["--hunt", "24099", "--loot", "--prepare"]))
    == Error(sitting_bot.HuntIsForTheFullRun(flag: "--hunt"))
    as "the flag follows the hunt's refusals: the full run only"
  assert loot_of(with(["--hunt", "24099", "--loot", "--drop", "7"]))
    == Error(sitting_bot.FlagsExclude(first: "--hunt", second: "--drop"))
    as "and so does the hunt's exclusion of the drop run"
  assert string.contains(
    sitting_bot.describe_usage(sitting_bot.UnknownArgument(text: "--nope")),
    "[--loot]",
  )
    as "the usage text names the flag"
  assert string.contains(
    sitting_bot.describe_usage(sitting_bot.LootNeedsHunt),
    "--hunt",
  )
    as "the refusal says the hunt is what is missing"
  assert string.contains(
    sitting_bot.describe_usage(sitting_bot.LootNeedsStand),
    "--walk stand",
  )
    as "the refusal says the walk that is needed"
}

/// The messages the bot sent as (message id, body) pairs.
fn sent_bodies(peer peer: tutorial_bot_support.Peer) -> List(#(Int, BitArray)) {
  list.map(tutorial_bot_support.take_sent(peer:), fn(frame) {
    #(frame.message_id, frame.body)
  })
}

pub fn the_frames_the_bot_reads_reach_the_hunt_and_its_sends_follow_test() -> Nil {
  use <- owned_test.run(5000)
  // The creature's 0x262 lets the hunt draw the weapons and target the unit; the next tick presses
  // the default attack; the bot's own cast start at the unit and the creature's 0x88C reach the
  // hunt, which then clears the target and sheathes the weapons. 0x185 holds the unit id (0x2001)
  // in 32 bits, 0xE3 the button bit, 0x177 the sheathe bit.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let creature_unit = 0x2001
  let time = driven_time.new()
  let sitting = seated_to_hunt(peer:, time:, events: process.new_subject())
  assert sent_bodies(peer:) == []
    as "a bot that has seen no creature sends nothing"
  let sitting =
    sitting_bot.read(
      sitting,
      tutorial_bot_support.created_creature(
        unit_id: creature_unit,
        creature_id: hunted_creature,
      ),
    )
  assert sent_bodies(peer:)
    == [#(0x0177, <<0>>), #(0x0185, <<0x01, 0x20, 0x00, 0x00>>)]
    as "the creature's 0x262: the weapons drawn, then the unit targeted"
  let sitting = sitting_bot.check_step(sitting:, index: 0)
  assert sent_bodies(peer:) == [#(0x00E3, <<1>>)]
    as "the next tick: the default attack"
  let sitting =
    sitting_bot.read(
      sitting,
      cast_support.creature_cast_started(
        cast_id: 1,
        caster: checked_bot_unit_id,
        spell4_id: 55_533,
        target_unit_id: creature_unit,
        place: frame_place(),
      ),
    )
  assert sent_bodies(peer:) == [] as "the cast start sends nothing"
  // The press's spell triggers a spell: its start names the press's spell as its parent, and is
  // not a second press the server made.
  let triggered =
    cast_frame.started_frame(
      start: SpellStarted(
        ..cast_frame.creature_started(
          cast_id: 2,
          spell4_id: 58_832,
          caster_unit_id: checked_bot_unit_id,
          target_unit_id: creature_unit,
          place: frame_place(),
          opening: telegraph_entries.none,
          parent: option.None,
        ),
        root_spell4_id: 55_533,
        parent_spell4_id: 55_533,
      ),
    )
  let sitting = sitting_bot.read(sitting, triggered)
  assert sent_bodies(peer:) == [] as "the triggered spell's start sends nothing"
  let sitting = sitting_bot.read(sitting, dead_frame(unit_id: creature_unit))
  assert sent_bodies(peer:) == [#(0x0185, <<0, 0, 0, 0>>), #(0x0177, <<1>>)]
    as "the creature's 0x88C: the target cleared, the weapons sheathed"
  driven_time.advance(time:, ms: 10_000)
  assert hunt_lines(sitting:)
    |> list.map(string.split(_, ". "))
    |> list.map(list.first)
    == [
      Ok("hunt target: PASS"),
      Ok("hunt weapons: NOT SEEN"),
      Ok("hunt auto-attack: PASS"),
      Ok("hunt stop: PASS"),
      Ok("hunt kill: PASS"),
    ]
    as "the lines say what the bot read, 10 s after the press on the hunt's clock: the target and the press answered by the cast, no cast after it, the kill read"
}

/// The notice of the loot of corpse `owner` that holds one stimpack drop with this loot id.
fn loot_notice_frame(owner owner: Int, loot_id loot_id: Int) -> Frame {
  let assert Ok(body) =
    loot_notify.encode(
      LootNotify(owner_unit_id: owner, parent_unit_id: 0, explosion: 0, items: [
        stimpack_drop(loot_id:),
      ]),
    )
    as "0x7f2 encodes"
  Frame(message_id: 0x07F2, body:)
}

fn stimpack_drop(loot_id loot_id: Int) -> LootItem {
  LootItem(
    loot_id:,
    loot_type: 1,
    item_id: 14_838,
    amount: 1,
    can_loot: 1,
    requires_roll: 0,
    master_only: 0,
    explosion: 0,
    roll_time_ms: 0,
    circuit_random: 0,
    glyph_random: 0,
    item_quality_id: 0,
    master_list: [],
  )
}

pub fn the_death_of_a_hunted_creature_the_press_struck_is_a_kill_the_loot_takes_from_test() -> Nil {
  use <- owned_test.run(5000)
  // The default attack strikes every creature in reach, so the second Battlebot can die while
  // the hunt holds the first. Its 0x88C is a kill of the hunt's, and the loot takes the drop
  // of the notice that names its corpse.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let held_unit = 0x2001
  let struck_unit = 0x2002
  let pickup_unit = 0x2003
  let events = process.new_subject()
  let sitting =
    seated_to_hunt_looting(peer:, time: driven_time.new(), events:, loot: True)
  let read = fn(sitting, frame) { sitting_bot.read(sitting, frame) }
  let sitting =
    read(
      sitting,
      tutorial_bot_support.created_creature(
        unit_id: held_unit,
        creature_id: hunted_creature,
      ),
    )
  let sitting =
    read(
      sitting,
      tutorial_bot_support.created_creature(
        unit_id: struck_unit,
        creature_id: hunted_creature,
      ),
    )
  let sitting = sitting_bot.check_step(sitting:, index: 0)
  assert list.contains(sent_bodies(peer:), #(0x00E3, <<1>>))
    as "the hunt holds the first unit and has pressed"
  let sitting = read(sitting, dead_frame(unit_id: struck_unit))
  let sitting =
    read(sitting, loot_notice_frame(owner: struck_unit, loot_id: pickup_unit))
  let sitting =
    read(sitting, tutorial_bot_support.created_pickup(unit_id: pickup_unit))
  // The pickup is far from the bot: the loot walks onto it, and takes on the tick after.
  let _sitting = sitting_bot.check_step(sitting:, index: 0)
  let sends =
    loot_sends_of(already_there.drained(
      from: events,
      because: "the bot reports each event as it reads the frame",
    ))
  assert list.contains(
    sends,
    loot.Take(owner_unit_id: struck_unit, loot_id: pickup_unit),
  )
    as "the drop of the struck creature, which is not the held target, is taken"
}

pub fn the_vacuums_answer_is_reported_when_the_bot_reads_it_test() -> Nil {
  use <- owned_test.run(5000)
  // The server answers each drop it grants with a 0x8a5. The bot reports it, so a run can wait
  // for the answer before it stops the bot.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let events = process.new_subject()
  let sitting =
    seated_to_hunt_looting(peer:, time: driven_time.new(), events:, loot: True)
  let assert Ok(body) =
    loot_taken.encode(LootTaken(
      owner_unit_id: 0x2002,
      looter_unit_id: checked_bot_unit_id,
      item: stimpack_drop(loot_id: 0x2003),
    ))
    as "0x8a5 encodes"
  let _sitting = sitting_bot.read(sitting, Frame(message_id: 0x08A5, body:))
  assert already_there.drained(
      from: events,
      because: "the bot reports each event as it reads the frame",
    )
    == [
      sitting_bot.LootTaken(
        owner_unit_id: 0x2002,
        looter_unit_id: checked_bot_unit_id,
        loot_id: 0x2003,
        item_id: 14_838,
      ),
    ]
    as "the answer is reported with the corpse, the looter and the drop"
}

pub fn the_hunts_checks_read_the_clock_the_duty_gives_not_the_wall_clock_test() -> Nil {
  use <- owned_test.run(5000)
  // The checks' 2 s answer limit and 3 s stop limit are milliseconds of the hunt's clock. The
  // test moves a driven clock past both while no wall time passes, and asks for the lines with
  // the sitting's own `now_ms` at the 0 a run that has just begun reads; a check that read the
  // wall clock would say it is waiting.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let time = driven_time.new()
  let creature_unit = 0x2001
  let sitting = seated_to_hunt(peer:, time:, events: process.new_subject())
  let sitting =
    sitting_bot.read(
      sitting,
      tutorial_bot_support.created_creature(
        unit_id: creature_unit,
        creature_id: hunted_creature,
      ),
    )
  let sitting = sitting_bot.check_step(sitting:, index: 0)
  assert sent_bodies(peer:)
    == [
      #(0x0177, <<0>>),
      #(0x0185, <<0x01, 0x20, 0x00, 0x00>>),
      #(0x00E3, <<1>>),
    ]
    as "the weapons drawn, the unit targeted, the first press"
  let verdicts = fn(sitting) {
    sitting_bot.checks_report(sitting:, now_ms: 0)
    |> list.filter(string.starts_with(_, "hunt "))
    |> list.map(fn(line) {
      let assert Ok(#(verdict, _reason)) = string.split_once(line, ". ")
        as "a check's line is its name and verdict, then its reason"
      verdict
    })
  }
  driven_time.advance(time:, ms: 1900)
  assert list.contains(verdicts(sitting), "hunt auto-attack: NOT SEEN")
    as "1.9 s after the press, with no answer, it still waits"
  driven_time.advance(time:, ms: 600)
  assert list.contains(verdicts(sitting), "hunt auto-attack: FAIL")
    as "2.5 s after the press with no cast start and no refusal, the auto-attack check fails"
  let sitting =
    sitting_bot.read(
      sitting,
      cast_support.creature_cast_started(
        cast_id: 1,
        caster: checked_bot_unit_id,
        spell4_id: 55_533,
        target_unit_id: creature_unit,
        place: frame_place(),
      ),
    )
  assert list.contains(verdicts(sitting), "hunt auto-attack: PASS")
    as "the cast start answers the press"
  assert list.contains(verdicts(sitting), "hunt stop: NOT SEEN")
    as "2.5 s after the press, the 3 s of its stop have not passed"
  driven_time.advance(time:, ms: 3000)
  assert list.contains(verdicts(sitting), "hunt stop: PASS")
    as "3 s on the hunt's clock after the last press, with no second start, the stop check passes"
}

pub fn a_run_without_hunt_still_prints_the_twelve_lines_and_no_hunt_line_test() -> Nil {
  use <- owned_test.run(5000)
  let plain = seated_for_the_checks()
  let report = sitting_bot.checks_report(sitting: plain, now_ms: long_after_ms)
  assert list.length(report) == 12
    as "a run with no --hunt prints the twelve lines"
  assert hunt_lines(sitting: plain) == [] as "and no hunt line"
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let hunting =
    seated_to_hunt(
      peer:,
      time: driven_time.new(),
      events: process.new_subject(),
    )
  assert list.length(sitting_bot.checks_report(
      sitting: hunting,
      now_ms: long_after_ms,
    ))
    == 17
    as "a run with --hunt prints the twelve and the five hunt lines after them"
  assert list.length(hunt_lines(sitting: hunting)) == 5
    as "five lines are of the hunt"
}

pub fn the_hunt_gaps_are_listed_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let hunt_entries =
    sitting_bot.gaps()
    |> list.filter(fn(entry) { entry.area == "Sitting bot hunt" })
    |> list.map(fn(entry) { entry.missing })
  let text = string.join(hunt_entries, "\n")
  assert hunt_entries != [] as "the hunt states its gaps"
  let stated = [
    #("approach", "the bot's walk to the creature"),
    #(
      "sends nothing out of range",
      "that the client sends nothing out of range",
    ),
    #("cadence", "the one-second press, a guess"),
    #("120 s", "the deadline, a guess"),
    #("Creature2 id", "a creature named by its Creature2 id only"),
    #("cast it brings", "the target judged only by the cast it brings"),
    #("combat log", "the combat log option the bot does not send"),
  ]
  list.each(stated, fn(row) {
    let #(word, what) = row
    assert string.contains(text, word) as { "the entry names " <> what }
  })
}

pub fn the_loot_gaps_are_listed_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let loot_entries =
    sitting_bot.gaps()
    |> list.filter(fn(entry) { entry.area == "Sitting bot loot" })
    |> list.map(fn(entry) { entry.missing })
  let text = string.join(loot_entries, "\n")
  assert loot_entries != [] as "the loot states its gaps"
  let stated = [
    #(
      "drawn",
      "the pickup's drawn spot, which differs from the server's position",
    ),
    #("one-item", "the one-item bit of the take, which the bot never sets"),
    #("cash", "the cash drop, which the bot does not take"),
    #("loot spells", "the spells that loot, which the bot does not cast"),
    #("60 s", "the drop's expiry, which the bot does not wait out"),
  ]
  list.each(stated, fn(row) {
    let #(word, what) = row
    assert string.contains(text, word) as { "the entry names " <> what }
  })
}
