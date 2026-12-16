//// The game connection's rule (`genesis_prime/connection/connection`), run as the pure
//// function it is: inputs in, new state and effects out. These tests cover the channels the
//// server joins the player to at a world entry (`chat_channel.joined`), a Trade line reaching
//// the players of its scope, and the bytes of a chat line the client's reader would refuse.
////
//// The channel rows come from the client's ChatChannel table (the fixture
//// `test/fixture/client_tables/ChatChannel.tsv`, equal to the real table's flags); the ids
//// each 0x1bc carries are the server's choice, 1 for each row.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_format
import genesis_prime/data/message/chat_format_item_guid.{ChatFormatItemGuid}
import genesis_prime/data/message/chat_format_item_record.{ChatFormatItemRecord}
import genesis_prime/data/message/chat_item_record.{ChatItemRecord}
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/chat_line_accepted
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/step/step.{
  type ConnectionEvent, type Event, OwnEffect, OwnEvent, Woken,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_tell
import genesis_prime/unit/exchange.{type Answer, type Message}
import gleam/list
import gleam/option.{None, Some}
import support/chat_support
import support/connection_rule_support as support
import support/game_connection_support
import tools/owned_test

/// Another player of the tests' map run, under the top zone 4961.
fn another_speaker() -> chat_tell.Speaker {
  chat_tell.Speaker(
    realm_id: 1,
    character_id: 7,
    name: "Zed Other",
    faction_id: 167,
    unit_id: 9,
    map: game_connection_support.camp_map(),
    incarnation: game_connection_support.incarnation,
  )
}

/// A Trade line of that other player to the top zone `top_zone_id`.
fn a_trade_line(top_zone_id: Int) -> Event(ConnectionEvent(Message, Answer)) {
  OwnEvent(
    Woken(
      exchange.SentByChat(chat_tell.ZoneLine(
        speaker: another_speaker(),
        top_zone_id:,
        line: chat_tell.Line(
          channel_type: chat_channel.Trade,
          channel_id: 1,
          text: [0x57, 0x54, 0x53],
          formats: [],
        ),
      )),
    ),
  )
}

pub fn game_connection_chat_world_entry_channels_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, entry) = game_connection_support.entered()
  assert game_connection_support.written_ids(entry)
    |> list.drop_while(fn(id) { id != 0x01DA })
    |> list.take(5)
    == [0x01DA, 0x01BC, 0x01BC, 0x01BC, 0x01BC]
    as "0x140404fb1: the zone's name (0x1da) and the Zone join stay as they were, and the other three server-joined rows follow, one 0x1bc for each"
  assert chat_support.joins_in(game_connection_support.written(taken: entry))
    == [#(9, 1), #(10, 1), #(11, 1), #(33, 1)]
    as "one 0x1bc for each row of chat_channel.joined, in row order, each with id 1 (the server's choice)"
  assert list.map(chat_channel.joined(), chat_channel.id) == [9, 10, 11, 33]
    as "the rows the server joins are the ChatChannel rows with 0x80 the server serves"
  // The first 0xF2 of the stay writes the joins again; the second writes none.
  let #(state, first) =
    game_connection_support.read(
      state,
      game_connection_support.terrain_loaded_message(6009),
    )
  assert chat_support.joins_in(game_connection_support.written(taken: first))
    == [#(9, 1), #(10, 1), #(11, 1), #(33, 1)]
    as "the client forgets its channels when the world loads, so the first 0xF2 of a stay joins them again"
  let #(_, second) =
    game_connection_support.read(
      state,
      game_connection_support.terrain_loaded_message(6009),
    )
  assert chat_support.joins_in(game_connection_support.written(taken: second))
    == []
    as "a later 0xF2 of the same stay writes no join"
  // A second map visit of the same connection counts again from the entry.
  let #(again, entry_again) =
    game_connection_support.entered_again_from(
      in_character_select: game_connection_support.in_select(),
      character: game_connection_support.world_character(),
    )
  assert chat_support.joins_in(game_connection_support.written(
      taken: entry_again,
    ))
    == [#(9, 1), #(10, 1), #(11, 1), #(33, 1)]
    as "each map visit of a connection is its own entry: four 0x1bc again"
  let #(_, first_again) =
    game_connection_support.read(
      again,
      game_connection_support.terrain_loaded_message(6009),
    )
  assert list.length(
      chat_support.joins_in(game_connection_support.written(taken: first_again)),
    )
    == 4
    as "and the first 0xF2 of the visit joins them again"
}

pub fn game_connection_chat_trade_line_reaches_a_second_player_test() -> Nil {
  use <- owned_test.run(10_000)
  // The speaker's connection: the Trade line is accepted and told to its top zone's group.
  let #(_, said) =
    game_connection_support.read(
      game_connection_support.in_world(),
      game_connection_support.chat_line_on(
        type_id: 11,
        channel_id: 1,
        text: "WTS",
        message_id: 3,
      ),
    )
  assert game_connection_support.written_ids(said) == [0x01C2]
    as "opcode.0x1c2: the speaker's own line is shown by the accept alone"
  let assert [#(to, chat_tell.ZoneLine(speaker:, top_zone_id:, line:))] =
    game_connection_support.chat_tells(said)
    as "one tell to the group of the speaker's top zone"
  assert to == game_connection_support.zone_group(4961)
    && top_zone_id == 4961
    && speaker.character_id == 42
    as "the group is the speaker's top zone in its map run"
  assert line.channel_type == chat_channel.Trade && line.channel_id == 1
    as "the tell names the channel: the one group serves Zone, ZonePvP and Trade by it"
  // A second player of the same top zone writes the line to its client.
  let #(_, heard) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      a_trade_line(4961),
    )
  assert game_connection_support.written_ids(heard) == [0x01C8]
    as "the reader of the same top zone, who holds the Trade channel, is written the line"
  let assert [frame] = game_connection_support.written(taken: heard)
  let assert Ok(chat_line.ChatLine(channel_type:, channel_id:, ..)) =
    chat_line.decode(frame.body)
  assert channel_type == 11 && channel_id == 1
    as "the line arrives on Trade, the channel the speaker sent it on"
  // A third player, who has walked to another top zone, is written nothing.
  let #(outside, moved) =
    game_connection_support.read(
      game_connection_support.in_world(),
      game_connection_support.terrain_loaded_message(648),
    )
  assert list.contains(
      support.effects_of(moved),
      OwnEffect(step.LeaveGroup(game_connection_support.zone_group(4961))),
    )
    && list.contains(
      support.effects_of(moved),
      OwnEffect(step.JoinGroup(game_connection_support.zone_group(35))),
    )
    as "a report of zone 648 moves the player's zone group from top zone 4961 to 35"
  let #(_, nothing) = game_connection_support.feed(outside, a_trade_line(4961))
  assert game_connection_support.written_ids(nothing) == []
    && support.logs(nothing) == []
    as "a player of another top zone gets nothing of a line told to 4961"
}

pub fn game_connection_chat_item_link_reaches_a_second_player_test() -> Nil {
  use <- owned_test.run(10_000)
  let sword =
    store.HeldItem(
      item_guid: 77,
      item2_id: Item2Id(1234),
      location: 1,
      bag_index: 0,
      stack_count: 1,
      words: store.ItemWords(
        random_stats: 0x0123456789ABCD,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
      ),
    )
  let record =
    ChatItemRecord(
      item_guid: 77,
      item_id: 1234,
      character_id: 0,
      field_4: 0x0123456789ABCD,
      field_5: 0,
      field_6: 0,
      field_7: 0,
      field_8: 0,
      field_9: 0,
      field_10: 0,
      list_a: [],
      list_b: [],
    )
  // The speaker's connection holds the sword and links it by its guid.
  let #(_, said) =
    game_connection_support.read(
      game_connection_support.in_world_holding(items: [sword]),
      game_connection_support.chat_line_formatted(
        type_id: 11,
        channel_id: 1,
        text: "see [Sword]",
        formats: [
          chat_format.ItemGuid(ChatFormatItemGuid(
            start: 4,
            end: 11,
            item_guid: 77,
          )),
        ],
        message_id: 3,
      ),
    )
  let assert [accept] = game_connection_support.written(taken: said)
    as "opcode.0x1c2: the speaker's own line is shown by the accept alone"
  let assert Ok(accepted) = chat_line_accepted.decode(accept.body)
  assert accepted.items == [record]
    as "0x140403400: the accept carries the item record, so the speaker's own client shows the link as the type 8 it rewrites it to"
  let assert [#(_, chat_tell.ZoneLine(top_zone_id:, line:, ..))] =
    game_connection_support.chat_tells(said)
    as "one tell to the group of the speaker's top zone"
  // A second player of the same top zone is written the line as the first told it.
  let #(_, heard) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      OwnEvent(
        Woken(
          exchange.SentByChat(chat_tell.ZoneLine(
            speaker: another_speaker(),
            top_zone_id:,
            line:,
          )),
        ),
      ),
    )
  let assert [frame] = game_connection_support.written(taken: heard)
  let assert Ok(chat_line.ChatLine(formats:, text:, ..)) =
    chat_line.decode(frame.body)
  assert formats
    == [
      chat_format.ItemRecord(ChatFormatItemRecord(
        start: 4,
        end: 11,
        item: record,
      )),
    ]
    as "0x140409330: the reader holds no item of guid 77, so a type 9 link would show as plain text; the type 8 link carries the item's data, and the reader's client builds the link from it (0x1404112e0)"
  assert text == bit_stream.utf16_units("see [Sword]")
    as "the text is as the speaker sent it"
}

pub fn game_connection_chat_bad_bytes_test() -> Nil {
  use <- owned_test.run(10_000)
  // A Trade line first, so the connection holds the channels the test speaks on.
  let #(state, accepted) =
    game_connection_support.read(
      game_connection_support.in_world(),
      game_connection_support.chat_line_on(
        type_id: 11,
        channel_id: 1,
        text: "WTS",
        message_id: 1,
      ),
    )
  assert game_connection_support.written_ids(accepted) == [0x01C2]
    && !support.stops(accepted)
    as "a Trade line of the channel the player holds is accepted"
  // A 0x1c3 body that ends inside its fields is bytes the client's own writer never makes.
  let #(refusing, taken) =
    game_connection_support.read(
      state,
      game_connection_support.world_message(0x01C3, <<0x0B, 0x00>>),
    )
  assert list.any(support.logs(taken), fn(line) { line.level == step.LogError })
    as "CLAUDE.md, Every change: bytes the client's own reader would refuse are logged as an error"
  assert support.writes(taken) == [] as "nothing is written to such a client"
  let #(_, taken) =
    game_connection_support.answer(
      state: refusing,
      taken:,
      outcome: game_connection_support.place_saved(),
    )
  assert support.stops(taken)
    as "the last good place is saved and the connection ends"
  // A chat frame the server does not know yet (a custom channel's create, 0x1ba) is logged
  // as unhandled and the connection goes on.
  let #(_, unknown) =
    game_connection_support.read(
      game_connection_support.in_world(),
      game_connection_support.world_message(0x01BA, <<0x00>>),
    )
  assert support.unhandled_ids(unknown) == [Some(#("unhandled", 0x01BA))]
    as "a whole frame the server does not know is logged as unhandled"
  assert !support.stops(unknown) && support.writes(unknown) == []
    as "and the connection goes on"
}
