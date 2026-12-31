//// What the server does with each ChatChannel row: the flag bits as the client's code reads them,
//// the channels it joins at world entry and whom a line on each reaches. Expected values come from
//// the client (the facts `opcode.0x1bc`, `opcode.0x1c3`, `opcode.0x1da`, `ChatChannel.flags`, the
//// 39 rows of the table and the functions each test names) and, marked `[guess]`, from the
//// decisions of the step's issue: the client's code does not say whom a Trade, ZonePvP or Nexus line
//// reaches.

import genesis_prime/character/chat/chat
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_channel_joined
import genesis_prime/data/message/chat_channel_result.{
  DoesntExist, NoPermissions,
}
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/chat_result.{ChatResult}
import genesis_prime/data/message/chat_zone_named
import genesis_prime/data/message/friendship_presence
import genesis_prime/data/table/chat_channel as chat_channel_table
import genesis_prime/data/table/id.{ChatChannelId}
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step
import genesis_prime/shared/chat/chat_channel.{
  type ChannelType, type Outcome, Gap, Grouped, Guilded, Joined, Local,
  Membership, RealmScope, ServerOnly, Whispered, ZoneScope,
}
import genesis_prime/shared/chat/chat_tell.{Line, RealmLine, Speaker, ZoneLine}
import gleam/int
import gleam/list
import gleam/string
import simplifile
import support/chat_support as support
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test
import unitest

// ---- facts ----

/// The flags of the rows the bits are read from, with the six readings the client's code gives each:
/// may send (0x4, `0x140401cbb`), made by the client at start (0x8 with no 0x80,
/// `0x140404fb1`), joined and left only by the server (0x80, `0x1404039f0`, `0x140403c80`),
/// named after the zone (0x400, 0x1da), a bubble (0x10) and no ChatMessage or ChatResult (0x100).
const flag_table = [
  // #(row, name, flags, send, made, joined, named, bubble, silent)
  #(9, "Zone", 1676, True, False, True, True, False, False),
  #(33, "Nexus", 2220, True, False, True, False, False, False),
  #(19, "Support", 268, True, True, False, False, False, True),
  #(18, "Custom", 132, True, False, True, False, False, False),
  #(13, "Class", 64, False, False, False, False, False, False),
  #(3, "Debug", 57, False, True, False, False, True, False),
  #(34, "AccountWhisper", 44, True, True, False, False, False, False),
  #(4, "Say", 29, True, True, False, False, True, False),
]

pub fn chat_channel_flag_bits_are_read_from_the_client_test() -> Nil {
  use <- owned_test.run(60_000)
  let real = fixture_tables.shared()
  list.each(flag_table, fn(entry) {
    let #(row_id, name, flags, send, made, joined, named, bubble, silent) =
      entry
    let assert Ok(row) =
      chat_channel_table.get(tables: real, id: ChatChannelId(row_id))
      as "the row is in the client's table"
    assert #(row.enum_name, row.flags) == #(name, flags)
      as "ChatChannel: the row the bits are read from"
    assert chat_channel.may_send(flags) == send
      as { name <> ": 0x4 lets the client send (0x140401cbb)" }
    assert chat_channel.made_by_the_client(flags) == made
      as {
        name <> ": 0x8 with no 0x80 is made at start with id 0 (0x140404fb1)"
      }
    assert chat_channel.joined_by_the_server(flags) == joined
      as {
        name <> ": 0x80 is joined and left only by the server (0x1404039f0)"
      }
    assert chat_channel.named_after_the_zone(flags) == named
      as { name <> ": 0x400 is named after the zone (opcode.0x1da)" }
    assert chat_channel.shows_a_bubble(flags) == bubble
      as { name <> ": 0x10 shows a bubble" }
    assert chat_channel.raises_no_message(flags) == silent
      as { name <> ": 0x100 raises no ChatMessage or ChatResult" }
  })
  // The bits the client's code does not read change none of the six readings.
  let unread = [0x1, 0x2, 0x20, 0x40, 0x200, 0x800]
  list.each(flag_table, fn(entry) {
    let row_id = entry.0
    let flags = entry.2
    list.each(unread, fn(bit) {
      let toggled = int.bitwise_exclusive_or(flags, bit)
      assert chat_channel.may_send(toggled) == chat_channel.may_send(flags)
        && chat_channel.made_by_the_client(toggled)
        == chat_channel.made_by_the_client(flags)
        && chat_channel.joined_by_the_server(toggled)
        == chat_channel.joined_by_the_server(flags)
        && chat_channel.shows_a_bubble(toggled)
        == chat_channel.shows_a_bubble(flags)
        && chat_channel.raises_no_message(toggled)
        == chat_channel.raises_no_message(flags)
        as {
          "row "
          <> int.to_string(row_id)
          <> ": bit "
          <> int.to_string(bit)
          <> " is read by none of the client's code that decides these"
        }
    })
  })
}

fn decoded_join(frame: Frame) -> chat_channel_joined.ChatChannelJoined {
  assert frame.message_id == chat_channel_joined.message_id
  let assert Ok(joined) = chat_channel_joined.decode(frame.body)
  joined
}

pub fn chat_channel_joined_message_vector_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(chat_channel.Zone, 9),
      #(chat_channel.ZonePvP, 10),
      #(chat_channel.Trade, 11),
      #(chat_channel.Nexus, 33),
    ],
    fn(channel) {
      let joined = decoded_join(chat.joined_frame(channel.0))
      assert joined
        == chat_channel_joined.ChatChannelJoined(
          channel_type: channel.1,
          channel_id: 1,
          name: "",
          unread_4: 0,
          flags: 0,
          command_number: 0,
        )
        as "opcode.0x1bc: the row's id as the type, id 1 (the server's choice, the client holds one channel for each row), an empty name (a row with no custom name) and the three values the client does not read set to 0"
    },
  )
}

/// The ids of the rows whose flags hold 0x80.
fn rows_joined_by_the_server() -> List(Int) {
  chat_channel_table.all(fixture_tables.shared())
  |> list.filter(fn(row) { chat_channel.joined_by_the_server(row.flags) })
  |> list.map(fn(row) { row.id })
}

pub fn chat_channel_rows_with_server_join_bit_test() -> Nil {
  use <- owned_test.run(60_000)
  assert rows_joined_by_the_server() == [9, 10, 11, 18, 33, 43, 44, 45, 46]
    as "ChatChannel.flags: the rows with 0x80, which the client joins only on the server's 0x1bc"
  assert list.map(chat_channel.joined(), chat_channel.id) == [9, 10, 11, 33]
    as "the rows the server joins, in row order: Zone, ZonePvP, Trade, Nexus"
  assert chat_channel.outcome(18) == Ok(Membership)
    as "Custom: the server joins it for a player who asks, not at world entry"
  list.each([43, 44, 45, 46], fn(row_id) {
    let assert Ok(Gap(reason:)) = chat_channel.outcome(row_id)
      as "a row with 0x80 the server does not join is a listed gap"
    assert reason != ""
  })
  list.each([9, 10, 11, 33], fn(row_id) {
    let assert Ok(Joined(..)) = chat_channel.outcome(row_id)
      as "a row the server joins has the outcome Joined"
  })
}

pub fn chat_channel_scope_of_each_joined_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  assert list.map([9, 10, 11, 33], chat_channel.outcome)
    == [
      Ok(Joined(ZoneScope)),
      Ok(Joined(ZoneScope)),
      Ok(Joined(ZoneScope)),
      Ok(Joined(RealmScope)),
    ]
    as "[guess] Zone, ZonePvP and Trade reach the top zone of the speaker's map run, Nexus the realm (the step's decisions; the client's code settles neither)"
  let real = fixture_tables.shared()
  list.each([9, 10, 11, 33], fn(row_id) {
    let assert Ok(row) =
      chat_channel_table.get(tables: real, id: ChatChannelId(row_id))
    let assert Ok(Joined(scope:)) = chat_channel.outcome(row_id)
    assert chat_channel.named_after_the_zone(row.flags)
      == { scope == ZoneScope }
      as "opcode.0x1da: the client names a channel with 0x400 after the top zone, so a zone-named row has a zone's scope and Nexus, which it does not name, has none"
  })
  list.each(["ZonePvP", "Trade", "Nexus"], fn(name) {
    let assert Ok(entry) =
      list.find(chat_channel.gaps(), fn(entry) {
        string.contains(entry.missing, name)
        && string.contains(entry.missing, "guess")
      })
      as { name <> ": the scope is a marked guess in the coverage text" }
    assert entry.area == "Chat channels"
  })
  let assert Ok(nexus) =
    list.find(chat_channel.gaps(), fn(entry) {
      string.contains(entry.missing, "Nexus")
    })
  assert string.contains(nexus.missing, "bezgelor")
    as "the realm-wide scope names its source"
}

pub fn chat_channel_sitting_missing_channels_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(text) =
    simplifile.read("test/fixture/recordings/chat_joins_2026-12-02.tsv")
  let rows =
    string.split(text, "\n")
    |> list.filter(fn(line) { line != "" && !string.starts_with(line, "#") })
    |> list.drop(1)
    |> list.map(fn(line) {
      let assert [connection, visit, _record, channel_type, channel_id, name] =
        string.split(line, "\t")
      let assert Ok(channel_type) = int.parse(channel_type)
      let assert Ok(channel_id) = int.parse(channel_id)
      #(connection, visit, channel_type, channel_id, name)
    })
  assert list.length(rows) == 14
    as "the sitting 2026-12-02-214834: 14 frames 0x1bc over the four connections' visits"
  let visits = list.unique(list.map(rows, fn(row) { #(row.0, row.1) }))
  list.each(visits, fn(visit) {
    assert list.count(rows, fn(row) { #(row.0, row.1) == visit }) == 2
      as "per connection and map visit: the entry's 0x1bc and the one the first 0xF2 of the stay brought"
  })
  assert list.all(rows, fn(row) { #(row.2, row.3, row.4) == #(9, 1, "") })
    as "every 0x1bc of the recording joined only (9, 1), the Zone channel"
  let sent_then = list.unique(list.map(rows, fn(row) { row.2 }))
  let served_now =
    list.filter_map([9, 10, 11, 18, 33], fn(row_id) {
      case chat_channel.outcome(row_id) {
        Ok(Joined(..)) -> Ok(row_id)
        _ -> Error(Nil)
      }
    })
  assert list.filter(served_now, fn(row_id) {
      !list.contains(sent_then, row_id)
    })
    == [10, 11, 33]
    as "the cause of the missing channels: the server wrote only the Zone join, and ZonePvP (10), Trade (11) and Nexus (33), which the client joins only on the server's 0x1bc, were never sent"
}

// ---- rows and the entry ----

fn type_of(outcome: Outcome) -> String {
  case outcome {
    Local -> "local"
    Whispered -> "whispered"
    Joined(..) -> "joined"
    Grouped -> "grouped"
    Guilded -> "guilded"
    Membership -> "membership"
    ServerOnly -> "server only"
    Gap(..) -> "gap"
  }
}

pub fn chat_channel_every_row_has_an_outcome_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let rows = chat_channel_table.all(fixture_tables.shared())
  assert list.length(rows) == 39
    as "the client's ChatChannel table holds 39 rows"
  let gap_texts = list.map(chat_channel.gaps(), fn(entry) { entry.missing })
  list.each(rows, fn(row) {
    let assert Ok(outcome) = chat_channel.outcome(row.id)
      as { "row " <> row.enum_name <> " has no outcome" }
    let stated = row.enum_name <> " (" <> type_of(outcome) <> ")"
    case outcome {
      Local -> {
        assert chat_channel.may_send(row.flags)
          && chat_channel.made_by_the_client(row.flags)
          as { stated <> ": the client makes it and may send on it" }
      }
      Whispered -> {
        assert chat_channel.may_send(row.flags)
          as { stated <> ": the client may send a whisper" }
      }
      Joined(..) -> {
        assert chat_channel.may_send(row.flags)
          && chat_channel.joined_by_the_server(row.flags)
          as { stated <> ": the server joins it and the client may send on it" }
      }
      Guilded -> {
        assert chat_channel.may_send(row.flags)
          && !chat_channel.made_by_the_client(row.flags)
          && !chat_channel.joined_by_the_server(row.flags)
          as {
            stated
            <> ": the client may send on it, and makes it only under a guild's id"
          }
      }
      Grouped -> {
        assert chat_channel.may_send(row.flags)
          && chat_channel.made_by_the_client(row.flags)
          as { stated <> ": the client makes it and may send on it" }
      }
      Membership -> {
        assert chat_channel.may_send(row.flags)
          && chat_channel.joined_by_the_server(row.flags)
          as { stated <> ": the server joins it and the client may send on it" }
      }
      ServerOnly -> {
        assert !chat_channel.may_send(row.flags)
          as { stated <> ": the client may not send on it" }
      }
      Gap(reason:) -> {
        assert reason != "" as { stated <> ": a gap names its reason" }
        assert list.any(gap_texts, string.contains(_, row.enum_name))
          as { stated <> ": the coverage text names the row" }
      }
    }
  })
  assert chat_channel.outcome(99) == Error(Nil)
    as "a row the table does not hold has no outcome"
}

fn entry_effects() -> List(chat.Effect) {
  support.entered(speaker: support.speaker(), world_zone_id: support.zone_6009).1
}

pub fn chat_channel_world_entry_joins_every_server_joined_channel_test() -> Nil {
  use <- owned_test.run(5000)
  let effects = entry_effects()
  assert support.joins_written(effects)
    == list.map(chat_channel.joined(), fn(channel) {
      #(chat_channel.id(channel), 1)
    })
    as "one 0x1bc for each channel the server joins, in row order, each with id 1"
  assert support.joins_written(effects)
    == [#(9, 1), #(10, 1), #(11, 1), #(33, 1)]
    as "Zone first, then ZonePvP, Trade and Nexus"
  let frames =
    list.map(support.frames_of(effects), fn(frame) { frame.message_id })
  assert frames == [0x01DA, 0x01BC, 0x01BC, 0x01BC, 0x01BC]
    as "0x1da, then the four joins after the zone join"
  assert support.joined_groups(effects)
    == [
      step.CharacterNamed("ab cd"),
      support.zone_channel(support.top_zone_of_6009),
      step.RealmChannel(33),
    ]
    as "the player joins its name, its top zone's group and the realm's Nexus group"
  let chat = support.in_zone()
  list.each([9, 10, 11, 33], fn(row_id) {
    assert support.accepted(
        support.send(
          chat:,
          type_id: row_id,
          channel_id: 1,
          text: "Hi",
          message_id: 3,
        ).1,
      ).chat_message_id
      == 3
      as "the chat state holds every joined channel: a line on it is taken"
  })
}

pub fn chat_channel_world_entry_zone_frames_are_unchanged_test() -> Nil {
  use <- owned_test.run(5000)
  let effects = entry_effects()
  let assert [
    chat.JoinGroup(step.CharacterNamed("ab cd")),
    chat.JoinGroup(zone),
    chat.JoinGroup(step.RealmChannel(33)),
    chat.Send(Frame(message_id: named_id, body: named_body)),
    chat.Send(zone_join),
    ..rest
  ] = effects
    as "the groups are joined first, then the Zone channel is named and given"
  assert named_id == chat_zone_named.message_id
  let assert Ok(named) = chat_zone_named.decode(named_body)
  assert named.world_zone_id == support.top_zone_of_6009
    as "opcode.0x1da: the channel named after the top zone"
  assert decoded_join(zone_join).channel_type == 9
  assert decoded_join(zone_join).channel_id == 1
  assert zone == support.zone_channel(support.top_zone_of_6009)
  assert list.length(rest) == 3
    && list.map(support.joins_written(rest), fn(join) { join.0 })
    == [10, 11, 33]
    as "the other channels' joins follow the Zone channel's and do not displace it"
}

// ---- lines ----

fn line_on(channel_type channel_type: Int) -> #(chat.Chat, List(chat.Effect)) {
  support.send(
    chat: support.in_zone(),
    type_id: channel_type,
    channel_id: 1,
    text: "Hello",
    message_id: 4,
  )
}

fn hello_line(channel_type: ChannelType) -> chat_tell.Line {
  Line(
    channel_type:,
    channel_id: 1,
    text: bit_stream.utf16_units("Hello"),
    formats: [],
  )
}

pub fn chat_channel_line_on_a_joined_channel_is_told_to_its_scope_test() -> Nil {
  use <- owned_test.run(5000)
  let zone_group = support.zone_channel(support.top_zone_of_6009)
  list.each([#(11, chat_channel.Trade), #(10, chat_channel.ZonePvP)], fn(row) {
    let effects = line_on(channel_type: row.0).1
    assert support.accepted(effects).chat_message_id == 4
    assert support.tells_of(effects)
      == [
        #(
          zone_group,
          ZoneLine(
            speaker: support.speaker(),
            top_zone_id: support.top_zone_of_6009,
            line: hello_line(row.1),
          ),
        ),
      ]
      as "[guess] one tell to the pg group of the speaker's run and top zone, not one to each player"
  })
  let effects = line_on(channel_type: 33).1
  assert support.accepted(effects).chat_message_id == 4
  assert support.tells_of(effects)
    == [
      #(
        step.RealmChannel(33),
        RealmLine(
          speaker: support.speaker(),
          line: hello_line(chat_channel.Nexus),
        ),
      ),
    ]
    as "[guess] one tell to the realm's Nexus group"
}

pub fn chat_channel_line_on_a_channel_not_held_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let refusal = fn(chat, type_id, channel_id) {
    support.refused(
      support.send(chat:, type_id:, channel_id:, text: "Hi", message_id: 6).1,
    )
  }
  let expected = fn(type_id, channel_id) {
    ChatResult(
      channel_type: type_id,
      channel_id:,
      result: DoesntExist,
      chat_message_id: 6,
    )
  }
  list.each([9, 10, 11, 33], fn(row_id) {
    assert refusal(support.a_chat(), row_id, 1) == expected(row_id, 1)
      as "0x140401cb0: the client holds the channel only after the server's 0x1bc, so before the join the line is refused DoesntExist"
    assert refusal(support.in_zone(), row_id, 0) == expected(row_id, 0)
      as "a channel id the join did not give is not held"
    assert refusal(support.in_zone(), row_id, 2) == expected(row_id, 2)
    assert support.accepted(
        support.send(
          chat: support.in_zone(),
          type_id: row_id,
          channel_id: 1,
          text: "Hi",
          message_id: 6,
        ).1,
      ).chat_message_id
      == 6
      as "the join makes it held: the same line after the entry is taken"
  })
  assert support.tells_of(
      support.send(
        chat: support.a_chat(),
        type_id: 11,
        channel_id: 1,
        text: "Hi",
        message_id: 6,
      ).1,
    )
    == []
}

pub fn chat_channel_line_without_the_send_flag_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each row, with 0x4 taken from its flags in the client's own table.
  list.each(
    [#(4, 29, 0), #(9, 1676, 1), #(10, 1676, 1), #(11, 1676, 1), #(33, 2220, 1)],
    fn(row) {
      let #(row_id, flags, channel_id) = row
      use tables <- fixture_tables.changes_deriving(
        edits: [
          #("ChatChannel", row_id, [
            #("flags", Integer(int.bitwise_and(flags, int.bitwise_not(4)))),
          ]),
        ],
        derivations: [],
      )
      let #(_, effects) =
        support.take_on(
          chat: support.in_zone(),
          body: support.body(
            type_id: row_id,
            channel_id:,
            text: "Hi",
            formats: [],
            message_id: 5,
          ),
          message_id: 0x01C3,
          tables:,
        )
      assert support.refused(effects)
        == ChatResult(
          channel_type: row_id,
          channel_id:,
          result: NoPermissions,
          chat_message_id: 5,
        )
        as "0x140401cbb: a row without 0x4 gives NoPermissions on a channel the player holds"
      assert support.tells_of(effects) == []
    },
  )
}

pub fn chat_channel_server_to_client_only_rows_refuse_sends_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    #(1, "Command"),
    #(2, "System"),
    #(3, "Debug"),
    #(20, "NPCSay"),
    #(21, "NPCYell"),
    #(22, "NPCWhisper"),
    #(23, "Datachron"),
    #(24, "Combat"),
    #(25, "Realm"),
    #(26, "Loot"),
    #(31, "PlayerPath"),
  ]
  list.each(rows, fn(row) {
    let #(row_id, name) = row
    let assert Ok(table_row) =
      chat_channel_table.get(
        tables: fixture_tables.shared(),
        id: ChatChannelId(row_id),
      )
    assert table_row.enum_name == name
    assert !chat_channel.may_send(table_row.flags)
      as {
        name <> ": flags " <> int.to_string(table_row.flags) <> " hold no 0x4"
      }
    assert chat_channel.outcome(row_id) == Ok(ServerOnly)
      as { name <> ": the client's channel the server writes and never takes" }
    let #(_, effects) =
      support.send(
        chat: support.in_zone(),
        type_id: row_id,
        channel_id: 0,
        text: "Hi",
        message_id: 7,
      )
    assert support.refused(effects)
      == ChatResult(
        channel_type: row_id,
        channel_id: 0,
        result: NoPermissions,
        chat_message_id: 7,
      )
      as { name <> ": a client send gives NoPermissions" }
    assert support.tells_of(effects) == []
    assert list.any(effects, fn(effect) {
        case effect {
          chat.Unhandled(..) -> True
          _ -> False
        }
      })
      == False
      as "a refused row is not an unhandled channel"
  })
}

// ---- who hears a joined channel ----

fn heard_line(effects: List(chat.Effect)) -> chat_line.ChatLine {
  let assert Ok(line) = chat_line.decode(support.only_frame(effects).body)
  line
}

/// A zone-scoped channel's line, from the speaker's chat to the readers: the tell the speaker's
/// line becomes, handed to a reader that has entered the world as `reader` in zone
/// `world_zone_id`.
fn heard_by(
  reader reader: chat_tell.Speaker,
  world_zone_id world_zone_id: Int,
  channel_type channel_type: ChannelType,
) -> List(chat.Effect) {
  let #(_, sent) =
    support.send(
      chat: support.in_zone(),
      type_id: chat_channel.id(channel_type),
      channel_id: 1,
      text: "Hello",
      message_id: 12,
    )
  let assert [#(group, tell)] = support.tells_of(sent)
    as "the speaker's line is one tell to the channel's group"
  assert group == support.zone_channel(support.top_zone_of_6009)
  chat.told(support.entered(speaker: reader, world_zone_id:).0, tell).1
}

/// A zone-scoped channel reaches the readers of the speaker's top zone and run, on its own row
/// and id 1, and no one else.
fn zone_channel_is_heard_within_the_top_zone(
  channel_type channel_type: ChannelType,
) -> Nil {
  let heard =
    heard_by(
      reader: support.other_player(),
      world_zone_id: support.zone_6009,
      channel_type:,
    )
  assert heard_line(heard).channel_type == chat_channel.id(channel_type)
    && heard_line(heard).channel_id == 1
    && heard_line(heard).sender_name == "Ab Cd"
    as "opcode.0x1c8: one 0x1c8 on the channel's row and id 1"
  assert heard_by(
      reader: support.other_player(),
      world_zone_id: 648,
      channel_type:,
    )
    == []
    as "a reader in another top zone drops it"
  assert heard_by(
      reader: support.other_player(),
      world_zone_id: 0,
      channel_type:,
    )
    == []
    as "a reader in no zone drops it"
  assert heard_by(
      reader: Speaker(..support.other_player(), incarnation: support.run + 1),
      world_zone_id: support.zone_6009,
      channel_type:,
    )
    == []
    as "a reader of another run of the map drops it"
  assert heard_by(
      reader: support.speaker(),
      world_zone_id: support.zone_6009,
      channel_type:,
    )
    == []
    as "the speaker's own connection drops it: the accept shows it"
  let unentered =
    chat.told(
      support.a_chat(),
      ZoneLine(
        speaker: Speaker(..support.speaker(), character_id: 77),
        top_zone_id: support.top_zone_of_6009,
        line: hello_line(channel_type),
      ),
    )
  assert unentered.1 == [] as "a reader that holds no such channel drops it"
}

pub fn chat_channel_pvp_scope_follows_the_zone_pvp_state_test() -> Nil {
  use <- owned_test.run(5000)
  // [guess] the chat holds no PvP state and the client's code names none for the channel, so a
  // ZonePvP line reaches the whole top zone, as Zone does.
  zone_channel_is_heard_within_the_top_zone(chat_channel.ZonePvP)
}

pub fn chat_channel_trade_scope_test() -> Nil {
  use <- owned_test.run(5000)
  // [guess] a Trade line reaches the whole top zone of the speaker's run.
  zone_channel_is_heard_within_the_top_zone(chat_channel.Trade)
}

pub fn chat_channel_nexus_scope_test() -> Nil {
  use <- owned_test.run(5000)
  let told = fn(reader: chat_tell.Speaker, world_zone_id) {
    chat.told(
      support.entered(speaker: reader, world_zone_id:).0,
      RealmLine(
        speaker: support.speaker(),
        line: hello_line(chat_channel.Nexus),
      ),
    ).1
  }
  let far_reader =
    Speaker(
      ..support.other_player(),
      map: MapId(world_id: 1387, instance: 0),
      incarnation: 9,
      presence: friendship_presence.Available,
    )
  let in_the_same_zone = heard_line(told(support.other_player(), 1305))
  assert in_the_same_zone.channel_type == 33
    && in_the_same_zone.channel_id == 1
    && in_the_same_zone.sender_name == "Ab Cd"
    && in_the_same_zone.unit_id == support.speaker().unit_id
    as "[guess] Nexus reaches a reader of the speaker's run on (33, 1), with the speaker's unit id"
  let in_another_top_zone = heard_line(told(support.other_player(), 648))
  assert in_another_top_zone.channel_type == 33
    as "[guess] the realm is the scope: another top zone hears it"
  let far = heard_line(told(far_reader, 1305))
  assert far.channel_type == 33 && far.channel_id == 1
    as "[guess] a reader of another map and run hears it"
  assert far.unit_id == 0
    as "the speaker's unit id names a unit of another run for that reader, so it is 0 (the server's choice)"
  let in_no_zone = heard_line(told(support.other_player(), 0))
  assert in_no_zone.channel_type == 33
    as "[guess] a reader in no zone hears it: the channel is not named after a zone"
  assert told(support.speaker(), 1411) == []
    as "the speaker's own connection drops it"
  assert chat.told(
      support.a_chat(),
      RealmLine(
        speaker: Speaker(..support.speaker(), character_id: 77),
        line: hello_line(chat_channel.Nexus),
      ),
    ).1
    == []
    as "a reader that has not joined the channel drops it"
}

// ---- gaps ----

fn gap_text_naming(name: String) -> String {
  let assert Ok(entry) =
    list.find(chat_channel.gaps(), fn(entry) {
      string.contains(entry.missing, name)
    })
    as { name <> " is named in the coverage text" }
  assert entry.area == "Chat channels"
  entry.missing
}

fn assert_gap_row(row_id row_id: Int, name name: String) -> Nil {
  let assert Ok(row) =
    chat_channel_table.get(
      tables: fixture_tables.shared(),
      id: ChatChannelId(row_id),
    )
  assert row.enum_name == name
  let assert Ok(Gap(reason:)) = chat_channel.outcome(row_id)
    as { name <> " is a listed gap" }
  assert reason != "" as { name <> " states its reason" }
  assert gap_text_naming(name) != ""
}

pub fn chat_channel_class_lfg_recruit_rows_are_gaps_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  list.each([#(12, "LFG"), #(13, "Class"), #(14, "GuildRecruit")], fn(row) {
    assert_gap_row(row_id: row.0, name: row.1)
    let assert Ok(row_in_table) =
      chat_channel_table.get(
        tables: fixture_tables.shared(),
        id: ChatChannelId(row.0),
      )
    assert row_in_table.flags == 64
      as "flags 64: no 0x4, 0x8 or 0x80, so the client neither makes nor holds the channel"
    assert string.contains(gap_text_naming(row.1), "flag 0x80 is unset")
      as "the reason: the client cannot send on it and the server's join does not make it"
    let #(_, effects) =
      support.send(
        chat: support.in_zone(),
        type_id: row.0,
        channel_id: 0,
        text: "Hi",
        message_id: 8,
      )
    assert support.refused(effects).result == DoesntExist
      as "a line on a channel the player does not hold is refused"
  })
}

pub fn chat_channel_german_and_french_rows_are_gaps_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  list.each(
    [
      #(43, "ZoneGerman"),
      #(44, "ZoneFrench"),
      #(45, "NexusGerman"),
      #(46, "NexusFrench"),
    ],
    fn(row) {
      assert_gap_row(row_id: row.0, name: row.1)
      assert string.contains(gap_text_naming(row.1), "language")
        as "the reason: the client's code names no rule that picks a player's language rows"
      let #(_, effects) =
        support.send(
          chat: support.in_zone(),
          type_id: row.0,
          channel_id: 1,
          text: "Hi",
          message_id: 8,
        )
      assert support.refused(effects).result == DoesntExist
        as "the server joins no such row, so a line on it is refused"
    },
  )
}

pub fn chat_channel_guild_and_officer_lines_wait_for_the_guild_feature_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  // The guild's rows are served, so no gap holds them, and the chat rule tells nobody of a
  // line: the guild feature does.
  list.each([#(15, "Guild"), #(16, "GuildOfficer")], fn(row) {
    let #(row_id, name) = row
    assert case chat_channel.outcome(row_id) {
      Ok(chat_channel.Gap(..)) -> False
      _ -> True
    }
      as { name <> ": the row is no gap" }
    let #(_, effects) =
      support.send(
        chat: support.in_zone(),
        type_id: row_id,
        channel_id: 0,
        text: "Hi",
        message_id: 9,
      )
    assert support.tells_of(effects) == []
  })
}

pub fn chat_channel_guild_community_warparty_rows_are_gaps_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  // Row 17, Society, is a circle's chat (`chat.society_channel`): a line on it under a
  // circle's id is one for the circle's members, which the guild feature judges.
  let assert Ok(society) =
    chat_channel_table.get(
      tables: fixture_tables.shared(),
      id: ChatChannelId(17),
    )
  assert society.enum_name == "Society"
  assert chat_channel.outcome(17) == Ok(Guilded)
  let #(_, effects) =
    support.send(
      chat: support.in_zone(),
      type_id: 17,
      channel_id: 100,
      text: "Hi",
      message_id: 9,
    )
  let assert [chat.SaysToGuild(line:)] = effects
    as "the line goes to the guild feature"
  assert #(line.line.channel_type, line.line.channel_id)
    == #(chat_channel.Society, 100)

  let owned = [
    #(47, "Community", "guild step"),
    #(29, "WarParty", "war party step"),
    #(30, "WarPartyOfficer", "war party step"),
  ]
  list.each(owned, fn(row) {
    let #(row_id, name, step_name) = row
    assert_gap_row(row_id:, name:)
    assert string.contains(gap_text_naming(name), step_name)
      as { name <> ": the coverage text names the step that owns it" }
    let #(_, effects) =
      support.send(
        chat: support.in_zone(),
        type_id: row_id,
        channel_id: 0,
        text: "Hi",
        message_id: 9,
      )
    assert support.tells_of(effects) == []
    assert support.refused(effects).result == DoesntExist
      as "the existing refusals stay: channels the player does not hold"
  })
}

// ---- leaving ----

pub fn chat_channel_leaving_the_zone_leaves_its_groups_test() -> Nil {
  use <- owned_test.run(5000)
  let #(moved, effects) =
    chat.world_zone_reported(
      chat: support.in_zone(),
      world_zone_id: 648,
      top_zones: support.top_zones(),
    )
  assert support.left_groups(effects)
    == [support.zone_channel(support.top_zone_of_6009)]
    && support.joined_groups(effects) == [support.zone_channel(35)]
    as "a zone change leaves the old top zone's group and joins the new one's, once for the three zone-scoped channels, which share it"
  assert list.any(effects, fn(effect) {
      case effect {
        chat.JoinGroup(step.RealmChannel(..))
        | chat.LeaveGroup(step.RealmChannel(..)) -> True
        _ -> False
      }
    })
    == False
    as "the realm group is kept across a zone change"
  list.each([#(10, chat_channel.ZonePvP), #(11, chat_channel.Trade)], fn(row) {
    let #(_, line) =
      support.send(
        chat: moved,
        type_id: row.0,
        channel_id: 1,
        text: "Hi",
        message_id: 10,
      )
    assert list.map(support.tells_of(line), fn(told) { told.0 })
      == [support.zone_channel(35)]
      as "after the change a line on the channel goes to the new group"
  })
  let #(_, nexus) =
    support.send(
      chat: moved,
      type_id: 33,
      channel_id: 1,
      text: "Hi",
      message_id: 11,
    )
  assert list.map(support.tells_of(nexus), fn(told) { told.0 })
    == [step.RealmChannel(33)]
}

pub fn chat_channel_logout_leaves_every_group_test() -> Nil {
  use <- owned_test.run(5000)
  let #(chat, entry) =
    support.entered(
      speaker: support.speaker(),
      world_zone_id: support.zone_6009,
    )
  let left = support.left_groups(chat.left(chat))
  let joined = support.joined_groups(entry)
  assert list.length(left) == list.length(joined)
    && list.all(joined, list.contains(left, _))
    as "the camp leaves every group the entry joined"
  assert list.contains(left, step.RealmChannel(33))
  let #(no_zone, no_zone_entry) =
    support.entered(speaker: support.speaker(), world_zone_id: 0)
  let left = support.left_groups(chat.left(no_zone))
  assert list.length(left) == list.length(support.joined_groups(no_zone_entry))
    && list.all(support.joined_groups(no_zone_entry), list.contains(left, _))
    as "a player in no zone leaves its name and the realm group, and no zone group"
}
