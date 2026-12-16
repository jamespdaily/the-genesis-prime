//// An item link in a chat line: what the server keeps, relays and shows a reader. Expected values
//// come from the client's code: `ParseChatText` (`0x140402720`) makes `<i N>` a format of type 4
//// (an item id) and `<I N>` one of type 9 (an item guid), `AddChatLinkToSegment` (`0x140409330`)
//// looks an id up in the client's own Item2 table and a guid among the items the reader holds
//// (`FindHeldItemByGuid`, `0x1403acbb0`), and the line frame `opcode.0x1c8` carries the formats as
//// sent. The item link a client builds is of these two types; the test list's "type 1" is a
//// format of another kind.

import genesis_prime/character/chat/chat
import genesis_prime/data/message/chat_format.{type ChatFormat}
import genesis_prime/data/message/chat_format_item_guid.{ChatFormatItemGuid}
import genesis_prime/data/message/chat_format_item_id.{ChatFormatItemId}
import genesis_prime/data/message/chat_line
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_tell.{type Line, Said}
import gleam/list
import support/chat_support as support
import support/fixture_tables
import tools/owned_test

/// An item the client's Item2 table holds.
const item_in_the_table = 175

/// An item id of the 18 bits a link holds that the table has no row for.
const item_not_in_the_table = 262_143

fn id_link(item_id: Int) -> ChatFormat {
  chat_format.ItemId(ChatFormatItemId(start: 0, end: 2, item_id:))
}

fn guid_link(item_guid: Int) -> ChatFormat {
  chat_format.ItemGuid(ChatFormatItemGuid(start: 0, end: 2, item_guid:))
}

/// The speaker's line "Hi" with `format` over it, on (`type_id`, `channel_id`).
fn with_link(
  format format: ChatFormat,
  type_id type_id: Int,
  channel_id channel_id: Int,
) -> #(chat.Chat, List(chat.Effect)) {
  support.take(
    chat: support.in_zone(),
    body: support.body(
      type_id:,
      channel_id:,
      text: "Hi",
      formats: [format],
      message_id: 3,
    ),
    message_id: 0x01C3,
  )
}

/// The line a link on Say or on Trade is relayed as: Say goes to the map, Trade to the group.
fn relayed_line(effects: List(chat.Effect)) -> List(Line) {
  list.append(
    list.filter_map(effects, fn(effect) {
      case effect {
        chat.TellSay(said: Said(line:, ..)) -> Ok(line)
        _ -> Error(Nil)
      }
    }),
    list.filter_map(support.tells_of(effects), fn(told) {
      case told.1 {
        chat_tell.ZoneLine(line:, ..) -> Ok(line)
        _ -> Error(Nil)
      }
    }),
  )
}

fn is_kept_on_say_and_trade(format: ChatFormat) -> Nil {
  list.each([#(4, 0, chat_channel.Say), #(11, 1, chat_channel.Trade)], fn(row) {
    let #(_, effects) = with_link(format:, type_id: row.0, channel_id: row.1)
    assert support.accepted(effects).chat_message_id == 3
      as "a line with the link is accepted"
    let assert [line] = relayed_line(effects)
      as "and told once, to the map for Say and to the group for Trade"
    assert line.formats == [format] as "the link goes on as sent, unchanged"
    assert line.channel_type == row.2
  })
}

pub fn chat_link_to_an_item_in_the_table_is_kept_test() -> Nil {
  use <- owned_test.run(60_000)
  assert item2.get(
      tables: fixture_tables.shared(),
      id: Item2Id(item_in_the_table),
    )
    != Error(Nil)
    as "the item is in the client's Item2 table"
  is_kept_on_say_and_trade(id_link(item_in_the_table))
}

pub fn chat_link_to_an_item_not_in_the_table_test() -> Nil {
  use <- owned_test.run(60_000)
  assert item2.get(
      tables: fixture_tables.shared(),
      id: Item2Id(item_not_in_the_table),
    )
    == Error(Nil)
    as "the id has no row in the client's Item2 table"
  // 0x140409330 case 4 looks the id up in the client's table and an id with no row gives the
  // segment no item, which the reader shows as plain text; the client does not fail, so the
  // server keeps the link as sent and refuses nothing the client's reader accepts.
  is_kept_on_say_and_trade(id_link(item_not_in_the_table))
}

pub fn chat_link_to_an_item_the_sender_does_not_hold_is_kept_test() -> Nil {
  use <- owned_test.run(5000)
  // The chat holds no items at all, so any guid names an item the sender does not hold; the
  // link carries the guid and the reader's own client looks it up among the items it holds
  // (0x1403acbb0), so the server checks nothing of the sender's items.
  is_kept_on_say_and_trade(guid_link(0x0123_4567_89AB_CDEF))
}

pub fn chat_link_frame_reaches_the_reader_with_the_formats_intact_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [id_link(item_in_the_table), guid_link(0x0123_4567_89AB_CDEF)],
    fn(format) {
      let #(_, sent) = with_link(format:, type_id: 11, channel_id: 1)
      let assert [#(_, tell)] = support.tells_of(sent)
        as "a Trade line with the link is told to the group"
      let reader =
        support.entered(
          speaker: support.other_player(),
          world_zone_id: support.zone_6009,
        ).0
      let heard = chat.told(reader, tell).1
      let assert Ok(line) = chat_line.decode(support.only_frame(heard).body)
      assert line.formats == [format]
        as "opcode.0x1c8: the reader's frame carries the formats array as the sender sent it, so the client builds the link"
      assert line.text == [72, 105] as "the text is as sent"
      assert line.channel_type == 11 && line.channel_id == 1
    },
  )
}
