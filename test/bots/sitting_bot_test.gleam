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

import bots/game_client
import bots/login_client.{Ports}
import bots/sitting_bot.{Place}
import bots/sitting_bot/ability
import bots/sitting_bot/creature_book
import genesis_prime/data/language_file
import genesis_prime/data/message/float32
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/movement_state_flags
import genesis_prime/data/message/movement_velocity
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/unit_create_creature
import genesis_prime/data/message/unit_create_ghost
import genesis_prime/data/message/unit_create_player
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/message/unit_movement
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/creature_unit
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/item/item_property
import genesis_prime/shared/unit/player_unit
import genesis_prime/unit/sight/frames
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import pog
import shared/creature/spawn_support
import support/character_support
import support/database_support
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{
  type Seat, Seat, beast_place, new_player, send_play, unit_of, wait_for_frame,
  world_with_spawns,
}
import support/login_support
import support/message_support
import support/place_support
import support/unit_support
import tools/add_account
import tools/dev_database
import tools/open_wait
import tools/owned_test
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

/// A language file with no entries: the bot's equip reads only the tables.
fn empty_language() -> language_file.LanguageFile {
  let assert Ok(file) =
    language_file.read(bytes: <<
      "XETL":utf8,
      0:size(480),
      0:32,
      0:32,
      0:64,
      0:64,
      0:64,
    >>)
    as "a header with no entries and no text is a language file"
  file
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
      known: ability.Known(
        tables: fixture_tables.shared(),
        language: empty_language(),
      ),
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

pub fn a_sitting_bot_and_a_player_see_each_other_appear_hear_each_others_say_lines_and_the_player_sees_the_bot_leave_test() -> Nil {
  use <- owned_test.run(120_000)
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
          near: "Zed Qu",
          schedule: sitting_bot.Schedule(
            walk: sitting_bot.client_circle,
            chat_every_ms: 300,
            whisper_every_ms: 600,
            press: option.None,
          ),
          // Past the test's deadline: only the stop can end the bot inside it.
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

pub fn a_sitting_bot_that_follows_replays_the_named_players_moves_test() -> Nil {
  use <- owned_test.run(120_000)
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
          near: "Zed Qu",
          schedule: sitting_bot.Schedule(
            walk: sitting_bot.Follow(delay_ms: 200),
            chat_every_ms: 600_000,
            whisper_every_ms: 600_000,
            press: option.None,
          ),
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

pub fn a_sigterm_to_the_node_ends_the_sitting_bot_which_leaves_and_gives_its_tally_test() -> Nil {
  use <- owned_test.run(120_000)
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
          near: "Zed Qu",
          schedule: sitting_bot.client_schedule(walk: sitting_bot.client_circle),
          // Past the test's deadline: only the stop can end the bot inside it.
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

// ---- a prepared bot ----

/// The equipment of a press of Charged Shot (Spell4Base 20684, class 4, level
/// 20) at faction 166, as the ability test above builds it.
fn charged_shot() -> sitting_bot.Equipment {
  sitting_bot.Equipment(
    known: ability.Known(
      tables: fixture_tables.shared(),
      language: empty_language(),
    ),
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

// ---- the creatures the sitting bot is shown ----

/// The 0x262 of the creature `creature_id` as the unit `unit_id`: a Creature2 id with a row
/// in the client's committed rows (24099, the Megatech Battlebot, or 26326, the Skeledroid
/// Scrapper), as `spawn_support.loaded` refuses any other.
fn creature_created(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
) -> Frame {
  let assert Ok(body) =
    unit_create_creature.encode(creature_unit.create(
      spawn: spawn_support.loaded(creature_id:, level: 3),
      unit_id:,
      health: 357,
      shield: option.None,
      interrupt_armor: option.None,
      server_time_estimate_start: 0,
    ))
    as "a creature's 0x262 encodes"
  Frame(message_id: 0x0262, body:)
}

/// The place the creature frames stand at: the frames' own, which no test here reads.
fn frame_place() -> start_place.Place {
  place_support.at(world_id: 3460, world_zone_id: 6009, x: 1.0, y: 2.0, z: 3.0)
}

/// The 0x262 of the player `unit_id`, named as `character_support.character` names it.
fn player_created(unit_id unit_id: Int) -> Frame {
  let record =
    player_unit.create(
      unit: unit_support.bare_unit(
        character: character_support.character(number: unit_id),
        place: frame_place(),
        unit_id:,
        body: [],
      ),
      realm_id: 1,
    )
  let assert Ok(body) = unit_create_player.encode(record) as "0x262 encodes"
  Frame(message_id: 0x0262, body:)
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
    server_time_estimate_start: 0,
  ))
}

/// The 0x355 of `unit_id`.
fn removed(unit_id unit_id: Int) -> Frame {
  let assert Ok(body) =
    unit_destroyed.encode(unit_destroyed.UnitDestroyed(
      unit_id:,
      chest_world_object_delay: 0,
    ))
    as "a 0x355 encodes"
  Frame(message_id: 0x0355, body:)
}

/// The book after the frames, taking each creature event and each removal the bot
/// reads from them as the bot's read step does.
fn booked_by(frames frames: List(Frame)) -> creature_book.Book {
  list.fold(frames, creature_book.new(), fn(book, frame) {
    list.fold(sitting_bot.events_of(frame), book, fn(book, event) {
      case event {
        sitting_bot.CreatureShown(unit_id:, creature_id:) ->
          creature_book.shown(book:, unit_id:, creature_id:).0
        sitting_bot.UnitRemoved(unit_id:) -> creature_book.gone(book:, unit_id:)
        _ -> book
      }
    })
  })
}

pub fn a_creature_0x0262_frame_gives_a_creature_event_and_other_units_give_none_test() -> Nil {
  use <- owned_test.run(5000)
  assert sitting_bot.events_of(creature_created(
      unit_id: 449,
      creature_id: 24_099,
    ))
    == [sitting_bot.CreatureShown(unit_id: 449, creature_id: 24_099)]
    as "a creature's 0x262 gives one creature event with its unit and its Creature2 id"
  assert sitting_bot.events_of(player_created(unit_id: 449))
    == [sitting_bot.UnitShown(unit_id: 449, name: "Roxo Stompstone")]
    as "a player's 0x262 gives its unit event and no creature event"
  assert sitting_bot.events_of(ghost_created(unit_id: 449)) == []
    as "a ghost's 0x262 gives no creature event"
  assert sitting_bot.events_of(object_created(unit_id: 449)) == []
    as "a static object's 0x262 gives no creature event"
  assert sitting_bot.events_of(removed(unit_id: 449))
    == [sitting_bot.UnitRemoved(unit_id: 449)]
    as "a 0x355 gives the unit's removal"
  assert creature_book.creature_of(
      book: booked_by(frames: [
        creature_created(unit_id: 449, creature_id: 24_099),
      ]),
      unit_id: 449,
    )
    == Ok(24_099)
    as "a creature frame, folded through the book, books the creature under its unit"
  assert creature_book.creature_of(
      book: booked_by(frames: [
        creature_created(unit_id: 449, creature_id: 24_099),
        player_created(unit_id: 450),
        removed(unit_id: 449),
      ]),
      unit_id: 449,
    )
    == Error(Nil)
    as "the unit's 0x355 drops it from the book"
  assert creature_book.creature_of(
      book: booked_by(frames: [
        creature_created(unit_id: 449, creature_id: 24_099),
        removed(unit_id: 449),
        creature_created(unit_id: 449, creature_id: 26_326),
      ]),
      unit_id: 449,
    )
    == Ok(26_326)
    as "a unit id shown again after its 0x355 books the new creature"
}

pub fn a_creature_the_server_shows_the_bot_reaches_the_book_and_the_log_test() -> Nil {
  use <- owned_test.run(120_000)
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
          near: "Zed Qu",
          schedule: sitting_bot.Schedule(
            walk: sitting_bot.client_circle,
            chat_every_ms: 300,
            whisper_every_ms: 600,
            press: option.None,
          ),
          // Past the test's deadline: only the stop can end the bot inside it.
          for_ms: 300_000,
          report: fn(event) { process.send(events, event) },
        ),
      )
    })
  // The bot is in the map once the server answers its first line. The server then
  // settles on the driven clock, so what it tells the bot of the creature is
  // written before the answer to the bot's second line, which closes the wait: the
  // verdict is read from what the bot reported by then.
  let is_accept = fn(event) {
    case event {
      sitting_bot.LineAccepted(..) -> True
      _ -> False
    }
  }
  let first =
    events_until(events:, seen: [], done: fn(seen) { list.any(seen, is_accept) })
  driven_time.wait_until_quiet(time)
  let seen =
    events_until(events:, seen: list.reverse(first), done: fn(seen) {
      list.count(seen, is_accept) >= 2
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
