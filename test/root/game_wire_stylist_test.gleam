//// A player's new look over the real sockets: the click on a stylist, the buy, what the buyer
//// and a player beside them are sent, and the look after a map change and at character select.
//// Expected values come from these places.
//// - `Creature2.activationFlags.stylist`: the click on a stylist is kind 69, and the client
////   opens its own window.
//// - `opcode.0x144`: the client sends its race, sex, the whole look and its bones, and closes
////   the window.
//// - `opcode.0x919`, `opcode.0x933`, `opcode.0x931`: the new total of credits, the slots whose
////   display changed and the new bones.
//// - CharacterCustomizationSelection row 3: label 1 at 2 costs an Aurin man 250,000 credits,
////   and a changed face takes the bones with it.

import bots/bot_frames
import bots/game_client
import genesis_prime/character/item/currency
import genesis_prime/data/message/character_list
import genesis_prime/data/message/item_visual.{type ItemVisual}
import genesis_prime/data/message/new_look_request.{NewLookRequest}
import genesis_prime/data/message/recall_action.{RecallBind}
import genesis_prime/data/message/stuck_recall.{StuckRecall}
import genesis_prime/data/message/unit_bones_changed.{UnitBonesChanged}
import genesis_prime/data/message/unit_item_visuals_changed
import genesis_prime/data/table/id.{CharacterCustomizationLabelId, RaceId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId, LookEntry}
import genesis_prime/shared/item/appearance
import gleam/dynamic/decode
import gleam/list
import pog
import support/character_support
import support/character_tables
import support/connection_rule_support
import support/driven_time
import support/game_wire_support.{
  new_player_at_level, players_placed, read_settled, send_play,
}
import support/login_support
import support/mail_store_support
import support/market_support
import tools/owned_test

const stylist = 51_913

const labels = [1, 2, 3, 4, 7, 10, 25]

const new_values = [2, 1, 1, 1, 1, 1, 1]

/// Beside the stylist (spawn 19607, World 51, area 122).
const beside_the_stylist = #(3819.653, -842.8383, -1974.631)

fn new_bones() -> List(Int) {
  list.repeat(0x3F400000, 46)
}

/// The body an Aurin man with the new face draws.
fn new_body() -> List(ItemVisual) {
  appearance.body_visuals(
    index: appearance.index(character_tables.shared()),
    race_id: RaceId(4),
    sex: 0,
    faction_id: 167,
    look: list.map2(labels, new_values, fn(label, value) {
      LookEntry(label: CharacterCustomizationLabelId(label), value:)
    }),
  )
}

/// Moves the stored character beside the stylist, an Exile.
fn beside(pool pool: pog.Connection, character character: Int) -> Nil {
  character_support.exile_at(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 122,
    position: beside_the_stylist,
  )
}

/// Whether the frames redraw the unit's slots and give it the new bones.
fn renewed(frames: List(Frame), unit_id: Int) -> Bool {
  let redrawn =
    bot_frames.decoded(
      frames,
      unit_item_visuals_changed.message_id,
      unit_item_visuals_changed.decode,
    )
    |> list.filter(fn(changed) { changed.unit_id == unit_id })
  let boned =
    bot_frames.decoded(
      frames,
      unit_bones_changed.message_id,
      unit_bones_changed.decode,
    )
  case redrawn {
    [changed] ->
      changed.item_visuals != []
      && list.all(changed.item_visuals, list.contains(new_body(), _))
      && list.contains(
        boned,
        UnitBonesChanged(unit_id:, bone_values: new_bones()),
      )
    _ -> False
  }
}

// Whole server: the click, the buy and the recall pass the sockets, the connection, the character, the store, the unit and the map to two clients and the character list, which no layer below holds together
pub fn a_player_buys_a_new_look_another_player_sees_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: "test/fixture/world_data_stylist",
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(buyer, buyer_id) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Ab Cd",
      class_id: 4,
      level: 10,
    )
  let #(watcher, watcher_id) =
    new_player_at_level(
      started:,
      number: 2,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  beside(pool:, character: buyer_id)
  beside(pool:, character: watcher_id)
  // The buyer is an Aurin man with the lowest look, bound at the terminal.
  let assert Ok(pog.Returned(rows: [account], ..)) =
    pog.query(
      "update character set race_id = 4, gender = 0, look_labels = '{1,2,3,4,7,10,25}', look_values = '{1,1,1,1,1,1,1}', bones = array_fill(1056964608::bigint, array[46]), bind_point_id = 32 where character_id = $1 returning account_id",
    )
    |> pog.parameter(pog.int(buyer_id))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the buyer is saved"
  mail_store_support.set_credits_in(
    pool:,
    character_id: buyer_id,
    amount: 1_000_000,
  )

  send_play(game: buyer, character_id: buyer_id)
  let #(entry, have) = game_client.read_entry_kept(game: buyer, have: <<>>)
  let #(settled, have) = read_settled(time:, game: buyer, have:)
  let unit_id = game_client.unit_create_player_in(frames: entry).unit_id
  send_play(game: watcher, character_id: watcher_id)
  let #(_, watcher_have) =
    game_client.read_entry_kept(game: watcher, have: <<>>)
  let #(_, watcher_have) =
    read_settled(time:, game: watcher, have: watcher_have)
  let #(_, have) = read_settled(time:, game: buyer, have:)

  game_client.click(
    game: buyer,
    unit_id: market_support.creature_unit(
      frames: list.append(entry, settled),
      creature_id: stylist,
    ),
    kind: 69,
  )
  game_client.send_encoded(
    game: buyer,
    message_id: new_look_request.message_id,
    encoded: new_look_request.encode(NewLookRequest(
      race_id: 4,
      sex: 0,
      customisation_labels: labels,
      customisation_values: new_values,
      bone_values: new_bones(),
      service_token: 0,
    )),
  )
  let #(bought, have) =
    game_wire_support.await_settled(
      time:,
      game: buyer,
      have:,
      what: "the buyer's new look",
      found: renewed(_, unit_id),
    )
  assert list.contains(
    bought,
    currency.changed_frame(currency_type_id: 1, total: 750_000),
  )
    as "the credits fall by the price"
  let #(_, _) =
    game_wire_support.await_settled(
      time:,
      game: watcher,
      have: watcher_have,
      what: "the watcher's new look of the buyer",
      found: renewed(_, unit_id),
    )

  // A map change: the bind recall's cast runs 10 s and the player enters anew.
  game_client.send_world(
    game: buyer,
    message_id: stuck_recall.message_id,
    body: {
      let assert Ok(body) =
        stuck_recall.encode(StuckRecall(action: RecallBind, client_cast_id: 2))
        as "the 0x0831 encodes"
      body
    },
  )
  let #(_, have) =
    game_wire_support.await_settled(
      time:,
      game: buyer,
      have:,
      what: "the recall cast's 0x07FD",
      found: fn(frames) {
        list.any(frames, fn(frame) { frame.message_id == 0x07FD })
      },
    )
  driven_time.advance(time:, ms: 10_000)
  let #(moved, _) =
    game_wire_support.await_settled(
      time:,
      game: buyer,
      have:,
      what: "the entry at the bind place",
      found: fn(frames) { players_placed(frames:) != [] },
    )
  let created = game_client.unit_create_player_in(frames: moved)
  assert created.bone_values == new_bones()
  assert list.all(new_body(), list.contains(created.tail.item_visuals, _))
  game_client.close(game: buyer)

  // Character select, over a new connection.
  let again =
    game_wire_support.connected_as(
      started:,
      port: login_support.ports(started).game_port,
      account: AccountId(account),
      login_name: "jim",
      game_account_id: connection_rule_support.jim().game_account_id,
      key: connection_rule_support.guid_of(9),
    )
  game_client.send(game: again, message_id: 0x07E0, body: <<>>)
  let assert [listed] =
    bot_frames.decoded(
      game_client.read(game: again, count: 5),
      character_list.message_id,
      character_list.decode,
    )
    as "the list is sent"
  let assert [character] = listed.characters as "the account has one character"
  assert character.bone_values == new_bones()
  assert character.body_visuals == new_body()

  game_client.close(game: again)
  game_client.close(game: watcher)
  login_support.stop(started)
}
