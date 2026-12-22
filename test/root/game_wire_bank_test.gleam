//// The character bank and the realm bank on the whole server: a real connection, listener,
//// database and content load's spawns play a character who clicks a banker (Creature2 18838)
//// and deposits one stack with 0x00B6, clicks the Account Depositron (Creature2 75889) and
//// drags another stack into the realm bank with 0x0182, and finds both after a relog.
//// Expected values come from these places.
//// - `opcode.0x7ea`: kind 66 is a banker and kind 67 a realm banker; the client opens the
////   window itself, so the server writes nothing for the click. The sitting 2026-12-02-214834
////   holds four of kind 66 and two of kind 67.
//// - `opcode.0xb6`: an item's guid and one bit, 1 from the bags into the open bank.
//// - `opcode.0x182`, `opcode.0x569`: a move's two places, and the item's guid with its new
////   place (`location * 256 + bag index`). Location 2 is the bank and 10 the realm bank
////   (`CodeEnumInventoryLocation`).
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import bots/item_bot
import genesis_prime/data/message/bag_item_to_bank.{BagItemToBank}
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/item_move
import genesis_prime/data/message/item_moved
import genesis_prime/data/message/item_place.{type ItemPlace, ItemPlace}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{
  new_player_at_level, only_object_unit, read_settled, send_play,
}
import support/login_support
import tools/owned_test

/// A banker (`Creature2.activationFlags` bank). The other spawn is the realm banker, 75889.
const banker = 18_838

/// The world database's spawn 4201 of the banker (World 51, area 303) and the Depositron's
/// spawn 10319 moved 4 units from it (`test/fixture/world_data_bank`).
const folder = "test/fixture/world_data_bank"

/// Between the two, in reach of both.
const between = #(2163.894, -883.5919, -1927.328)

/// The stacks the character holds in its bags: Item2 14781 (Omni-Plasm) and 14838 (Basic
/// Medishot).
const omni_plasm = 14_781

const medishot = 14_838

fn click(
  game game: game_client.Game,
  unit_id unit_id: Int,
  kind kind: Int,
) -> Nil {
  let assert Ok(body) =
    interaction_request.encode(InteractionRequest(unit_id:, kind:))
    as "the 0x07EA encodes"
  game_client.send_world(
    game:,
    message_id: interaction_request.message_id,
    body:,
  )
}

/// Each 0x0569 among the frames: the item's guid and its new place.
fn moves(frames frames: List(Frame)) -> List(#(Int, ItemPlace)) {
  bot_frames.decoded(frames, item_moved.message_id, item_moved.decode)
  |> list.map(fn(moved) { #(moved.item_guid, item_bot.place_of(moved.place)) })
}

/// The place and the guid of each stack of the two items the frames add.
fn stacks(frames frames: List(Frame)) -> List(#(Int, Int, ItemPlace)) {
  item_bot.answer_in(frames:).added
  |> list.filter_map(fn(added) {
    let item = added.item
    case item.item_id == omni_plasm || item.item_id == medishot {
      True ->
        Ok(#(
          item.item_id,
          item.item_guid,
          ItemPlace(location: item.location, bag_index: item.bag_index),
        ))
      False -> Error(Nil)
    }
  })
}

// Whole server: the bank and the realm bank from the client's click to the next login: no layer below holds the socket, the window the content load's banker opens, the store and the relog together
pub fn bank_and_realm_bank_open_on_the_real_client_test() -> Nil {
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
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  // The banker's spawn is of faction 171, an Exile one: the support's Dominion character is
  // hostile to it, and the client sends no click on a hostile unit.
  let assert Ok(_) =
    pog.query(
      "update character set faction_id = 167, race_id = 1 where character_id = $1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character is an Exile"
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 303,
    position: between,
  )
  let assert Ok(_) =
    pog.query(
      "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, 0, 100, 0), ($1, $3, 1, 1, 3, 1)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(omni_plasm))
    |> pog.parameter(pog.int(medishot))
    |> pog.execute(pool)
    as "the stacks were stored"
  send_play(game:, character_id: character)
  let #(entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  let #(settled, have) = read_settled(time:, game:, have:)
  let seen = list.append(entry, settled)
  let assert Ok(at_bank) =
    list.find(game_client.creatures_created_in(frames: seen), fn(unit) {
      unit.creature_id == banker
    })
    as "the banker is in sight"
  let at_depositron = only_object_unit(frames: seen)
  let assert [#(_, plasm, _), #(_, shot, _)] = stacks(frames: entry)
    as "the entry shows the two stacks, in the order of their slots"
  // The banker, then 0x00B6 into the bank.
  click(game:, unit_id: at_bank.unit_id, kind: 66)
  let assert Ok(body) =
    bag_item_to_bank.encode(BagItemToBank(item_guid: plasm, into_bank: 1))
    as "the 0x00B6 encodes"
  game_client.send_world(game:, message_id: bag_item_to_bank.message_id, body:)
  let #(banked, have) = read_settled(time:, game:, have:)
  assert moves(frames: banked)
    == [#(plasm, ItemPlace(location: 2, bag_index: 0))]
    as "opcode.0x569: the stack is in the bank's first slot"
  // The Depositron, then a drag into the realm bank.
  click(game:, unit_id: at_depositron, kind: 67)
  game_client.send_world(
    game:,
    message_id: item_move.message_id,
    body: item_bot.move_body(
      from: ItemPlace(location: 1, bag_index: 1),
      to: ItemPlace(location: 10, bag_index: 0),
    ),
  )
  let #(shared, have) = read_settled(time:, game:, have:)
  assert moves(frames: shared)
    == [#(shot, ItemPlace(location: 10, bag_index: 0))]
    as "opcode.0x569: the stack is in the realm bank's first slot"
  // The next login finds both where they were put.
  let #(second_entry, _) =
    game_client.camp_and_play(game:, have:, character_id: character)
  assert stacks(frames: second_entry)
    == [
      #(omni_plasm, plasm, ItemPlace(location: 2, bag_index: 0)),
      #(medishot, shot, ItemPlace(location: 10, bag_index: 0)),
    ]
    as "opcode.0x111: the entry adds each stack at its bank slot"
  game_client.close(game:)
  login_support.stop(started)
}
