//// What the chat rule's tests share: a speaker, a chat that has entered the world, a line as the
//// client sends it (0x1c3) and the readers of the effects the rule gives.

import genesis_prime/character/chat/chat.{type Chat}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_channel_joined
import genesis_prime/data/message/chat_format.{type ChatFormat}
import genesis_prime/data/message/chat_item_record.{
  type ChatItemRecord, ChatItemRecord,
}
import genesis_prime/data/message/chat_line_accepted
import genesis_prime/data/message/chat_result
import genesis_prime/data/message/friendship_presence
import genesis_prime/data/message/send_chat_line.{SendChatLine}
import genesis_prime/data/table/loader/store
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store as store_data
import genesis_prime/shared/chat/chat_tell.{type Speaker, Speaker}
import genesis_prime/shared/player/top_zone
import gleam/list
import support/character_intent_support
import support/character_tables
import support/vendor_support

pub const world_id = 3460

pub const run = 77

/// The world zone 6009, whose top zone is 4961.
pub const zone_6009 = 6009

pub const top_zone_of_6009 = 4961

pub fn speaker() -> Speaker {
  Speaker(
    realm_id: 1,
    character_id: 42,
    name: "Ab Cd",
    faction_id: 166,
    unit_id: 5,
    map: MapId(world_id:, instance: 0),
    incarnation: run,
    presence: friendship_presence.Available,
  )
}

/// A second player of the same map run.
pub fn other_player() -> Speaker {
  Speaker(..speaker(), character_id: 9, name: "Zed Other", unit_id: 6)
}

pub fn top_zones() -> top_zone.TopZones {
  top_zone.top_zones(character_tables.shared())
}

/// A chat that has not entered the world.
pub fn a_chat() -> Chat {
  chat.new(speaker: speaker(), next_whisper: 1)
}

/// A chat that has entered the world with its place in `world_zone_id`, and the effects of
/// the entry.
pub fn entered(
  speaker speaker: Speaker,
  world_zone_id world_zone_id: Int,
) -> #(Chat, List(chat.Effect)) {
  chat.entered_world(
    chat: chat.new(speaker:, next_whisper: 1),
    world_zone_id:,
    top_zones: top_zones(),
  )
}

/// The speaker's chat in zone 6009.
pub fn in_zone() -> Chat {
  entered(speaker: speaker(), world_zone_id: zone_6009).0
}

pub fn zone_channel(top_zone_id: Int) -> step.Address {
  step.ZoneChannel(
    map: MapId(world_id:, instance: 0),
    incarnation: run,
    top_zone_id:,
  )
}

/// The 0x1c3 a client sends for a line of `text` on (`type_id`, `channel_id`).
pub fn body(
  type_id type_id: Int,
  channel_id channel_id: Int,
  text text: String,
  formats formats: List(ChatFormat),
  message_id message_id: Int,
) -> BitArray {
  let assert Ok(body) =
    send_chat_line.encode(SendChatLine(
      channel_type: type_id,
      channel_id:,
      text: bit_stream.utf16_units(text),
      formats:,
      chat_message_id: message_id,
    ))
    as "the line fits its fields"
  body
}

/// What the chat does with a line of `text` on (`type_id`, `channel_id`), slot `message_id`.
pub fn send(
  chat chat: Chat,
  type_id type_id: Int,
  channel_id channel_id: Int,
  text text: String,
  message_id message_id: Int,
) -> #(Chat, List(chat.Effect)) {
  take(
    chat:,
    body: body(type_id:, channel_id:, text:, formats: [], message_id:),
    message_id: send_chat_line.message_id,
  )
}

pub fn take(
  chat chat: Chat,
  body body: BitArray,
  message_id message_id: Int,
) -> #(Chat, List(chat.Effect)) {
  take_on(chat:, body:, message_id:, tables: character_tables.shared())
}

/// `take` over these tables.
pub fn take_on(
  chat chat: Chat,
  body body: BitArray,
  message_id message_id: Int,
  tables tables: store.Tables,
) -> #(Chat, List(chat.Effect)) {
  chat.take(
    chat:,
    asked: character_intent_support.chat(message_id:, body:),
    realm_name: "Test Realm",
    connection: ConnectionId(1),
    tables:,
    dev_commands: False,
    items: [],
  )
}

pub fn frames_of(effects: List(chat.Effect)) -> List(Frame) {
  list.filter_map(effects, fn(effect) {
    case effect {
      chat.Send(frame:) -> Ok(frame)
      chat.Tell(..)
      | chat.TellSay(..)
      | chat.TellWatched(..)
      | chat.UnknownZone(..)
      | chat.Watch(..)
      | chat.Unwatch(..)
      | chat.JoinGroup(..)
      | chat.LeaveGroup(..)
      | chat.Unhandled(..)
      | chat.SaysToParty(..)
      | chat.SaysToGuild(..)
      | chat.SaysToCustom(..)
      | chat.RunCommand(..) -> Error(Nil)
    }
  })
}

/// The tells between characters of the effects, in order.
pub fn tells_of(
  effects: List(chat.Effect),
) -> List(#(step.Address, chat_tell.Tell)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      chat.Tell(to:, tell:) -> Ok(#(to, tell))
      chat.Send(..)
      | chat.TellSay(..)
      | chat.TellWatched(..)
      | chat.UnknownZone(..)
      | chat.Watch(..)
      | chat.Unwatch(..)
      | chat.JoinGroup(..)
      | chat.LeaveGroup(..)
      | chat.Unhandled(..)
      | chat.SaysToParty(..)
      | chat.SaysToGuild(..)
      | chat.SaysToCustom(..)
      | chat.RunCommand(..) -> Error(Nil)
    }
  })
}

/// The groups the effects join, in order.
pub fn joined_groups(effects: List(chat.Effect)) -> List(step.Address) {
  list.filter_map(effects, fn(effect) {
    case effect {
      chat.JoinGroup(address) -> Ok(address)
      _ -> Error(Nil)
    }
  })
}

/// The groups the effects leave, in order.
pub fn left_groups(effects: List(chat.Effect)) -> List(step.Address) {
  list.filter_map(effects, fn(effect) {
    case effect {
      chat.LeaveGroup(address) -> Ok(address)
      _ -> Error(Nil)
    }
  })
}

/// The one message to the client the effects hold.
pub fn only_frame(effects: List(chat.Effect)) -> Frame {
  let assert [frame] = frames_of(effects) as "exactly one message to the client"
  frame
}

pub fn accepted(
  effects: List(chat.Effect),
) -> chat_line_accepted.ChatLineAccepted {
  let frame = only_frame(effects)
  assert frame.message_id == chat_line_accepted.message_id
    as "opcode.0x1c2: the answer to an accepted line"
  let assert Ok(accept) = chat_line_accepted.decode(frame.body)
  accept
}

pub fn refused(effects: List(chat.Effect)) -> chat_result.ChatResult {
  let frame = only_frame(effects)
  assert frame.message_id == chat_result.message_id
    as "opcode.0x1d3: the answer to a refused line"
  let assert Ok(result) = chat_result.decode(frame.body)
  result
}

/// The (channel type, channel id) of each 0x1bc among the effects.
pub fn joins_written(effects: List(chat.Effect)) -> List(#(Int, Int)) {
  joins_in(frames_of(effects))
}

/// The (channel type, channel id) of each 0x1bc among the frames, in order.
pub fn joins_in(frames: List(Frame)) -> List(#(Int, Int)) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == chat_channel_joined.message_id {
      True -> {
        let assert Ok(joined) = chat_channel_joined.decode(frame.body)
        Ok(#(joined.channel_type, joined.channel_id))
      }
      False -> Error(Nil)
    }
  })
}

/// An item of the speaker's bag, a stack of one: guid `guid`, Item2 `item2_id` and the
/// random-stat word `random_stats`.
pub fn held(
  guid guid: Int,
  item2_id item2_id: Int,
  random_stats random_stats: Int,
) -> store_data.HeldItem {
  let item = vendor_support.in_bag(guid:, item2_id:, index: 0, count: 1)
  store_data.HeldItem(
    ..item,
    words: store_data.ItemWords(..item.words, random_stats:),
  )
}

/// The record a link to the held item `item` carries, stated here from the client's reader and
/// not taken from the server's code: the guid and the Item2 id, the random-stat word as message
/// 0x111 carries it (`opcode.0x111.shared_item_random_stats`), and 0 or empty in every field the
/// server has no value for. It holds for an item that is neither armor nor a weapon; those two
/// are sent with other words (`genesis_prime/shared/item/sent_words`).
pub fn item_record(item: store_data.HeldItem) -> ChatItemRecord {
  ChatItemRecord(
    item_guid: item.item_guid,
    item_id: item.item2_id.value,
    crafter_character_id: 0,
    random_stats: item.words.random_stats,
    rune_slots: 0,
    field_6: 0,
    field_7: 0,
    field_8: 0,
    field_9: 0,
    budget_item_id: 0,
    stat_multipliers: [],
    socketed_rune_item_ids: [],
  )
}

/// The lines of local chat the effects tell the speaker's map, in order.
pub fn said_to_the_map(effects: List(chat.Effect)) -> List(chat_tell.Said) {
  list.filter_map(effects, fn(effect) {
    case effect {
      chat.TellSay(said:) -> Ok(said)
      chat.Send(..)
      | chat.Tell(..)
      | chat.TellWatched(..)
      | chat.UnknownZone(..)
      | chat.Watch(..)
      | chat.Unwatch(..)
      | chat.JoinGroup(..)
      | chat.LeaveGroup(..)
      | chat.Unhandled(..)
      | chat.SaysToParty(..)
      | chat.SaysToGuild(..)
      | chat.SaysToCustom(..)
      | chat.RunCommand(..) -> Error(Nil)
    }
  })
}
