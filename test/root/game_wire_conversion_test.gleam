//// A conversion on the whole server: a level 10 player clicks a converting creature (0x07EA of
//// kind 41), turns two Protostar Promissory Notes into reputation (0x00D7) and is told the new
//// total and the reputation, over real sockets, a real database and the content load's spawn. The
//// creature is Creature2 70419, the world database's spawn 32196 in World 1061, area 4306
//// (`test/fixture/world_data_convert`). Expected values come from these places.
//// - ResourceConversionGroup 30, ResourceConversion 46: 1 of account currency 14 (the Protostar
////   Promissory Note) for 50 reputation with faction 1323.
//// - Faction2Relationship 2679: faction 1323 starts at level 5 for an Exile, a standing of 0.
//// - `opcode.0x967` and `opcode.0x1a5`: the account currency's new total and the faction's
////   change.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/account_currency_set
import genesis_prime/data/message/float32
import genesis_prime/data/message/reputation_changed
import genesis_prime/data/message/resource_convert.{ResourceConvert}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import platform/store/craft_store_support
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{await_settled, read_settled, send_play}
import support/login_support
import support/path_unlock_support
import tools/owned_test
import unit/cast/cast_support

const folder = "test/fixture/world_data_convert"

/// The creature's place, the world database's spawn 32196.
const converter_place = #(2804.715, -972.5922, -6088.295)

const converter = 70_419

/// The kind of the click on a creature that converts into reputation.
const convert_rep_kind = 41

const note = 14

const faction = 1323

fn ids(frames frames: List(Frame)) -> List(Int) {
  cast_support.ids(frames:)
}

// Whole server: a new message
pub fn a_player_turns_a_note_into_reputation_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder:,
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 1061,
    world_zone_id: 4306,
    position: #(converter_place.0 +. 3.0, converter_place.1, converter_place.2),
  )
  craft_store_support.seed(
    pool:,
    sql: "insert into account_currency (account_id, account_currency_type_id, amount) values ($1, $2, 3)",
    params: [path_unlock_support.account_of(pool:, character:), note],
  )
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  let assert [unit_id] =
    game_client.creatures_created_in(frames: list.append(entry, settled))
    |> list.filter(fn(unit) { unit.creature_id == converter })
    |> list.map(fn(unit) { unit.unit_id })
    |> list.unique
    as "the player is shown the converting creature"
  // The click opens the client's own window: the server writes nothing.
  game_client.click(game:, unit_id:, kind: convert_rep_kind)
  let #(opened, have) = read_settled(time:, game:, have:)
  assert opened == [] as "nothing answers the click"
  let assert Ok(body) =
    resource_convert.encode(ResourceConvert(
      conversion_id: 46,
      amount: 2,
      item_guid: 0,
    ))
    as "the 0x00D7 encodes"
  game_client.send_world(game:, message_id: resource_convert.message_id, body:)
  let #(converted, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the conversion's 0x01A5",
      found: fn(frames) {
        list.contains(ids(frames:), reputation_changed.message_id)
      },
    )
  let assert [total] =
    bot_frames.decoded(
      converted,
      account_currency_set.message_id,
      account_currency_set.decode,
    )
    as "one account currency total"
  let assert [change] =
    bot_frames.decoded(
      converted,
      reputation_changed.message_id,
      reputation_changed.decode,
    )
    as "one reputation change"
  assert #(change.faction_id, change.delta)
    == #(faction, float32.to_bits(value: 100.0))
  assert #(total.account_currency_type_id, total.total) == #(note, 1)
  assert craft_store_support.pairs(
      pool:,
      character:,
      sql: "select faction2_id::int, value::int from character_reputation where character_id = $1 and faction2_id = 1323",
    )
    == [#(faction, 100)]
  game_client.close(game:)
  login_support.stop(started)
}
