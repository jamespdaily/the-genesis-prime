//// Guild and officer chat at the character's rule: what a line (0x1c3, types 15 and 16) is
//// answered with and told to the guild's channel, and what a line told there writes. Expected
//// values come from these places.
//// - `opcode.0x1c3` and `0x14057b840`: the client makes its Guild (15) and GuildOfficer (16)
////   channels itself, under the guild's id.
//// - `opcode.0x1c8`: the line another player reads; the speaker's own is shown by 0x1c2.
//// - `permission.bits` rows 11 and 12: bMemberChat and bCouncilChat.
//// - `lua.ChatSystemLib.ChatChannelResult`: 1 DoesntExist, 3 NoPermissions,
////   11 NotGuildOfficer.
//// - `chat.society_channel`: a circle's chat is channel 17 (Society) under the circle's id.
//// - `GuildPermission.circle`: a circle's ranks have member chat (bit 11) and no officer chat.

import bots/bot_frames
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/guild/guild
import genesis_prime/character/message as character_message
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_channel_result.{
  type ChatChannelResult, DoesntExist, NoPermissions, NotGuildOfficer,
}
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/chat_line_accepted
import genesis_prime/data/message/chat_result
import genesis_prime/link/message as link_message
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_channel.{type ChannelType}
import genesis_prime/shared/chat/chat_tell.{Line}
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/chat_support
import support/guilds_rule_support as guilds
import tools/owned_test

/// The guild of the tests' chatter (character 42).
const the_guild = 7

/// A character in the world, in the guild 7 at a rank of the permission word `permissions`.
fn a_member(permissions permissions: Int) -> #(State, Rules) {
  let #(state, rules, _) = driver.a_chatter()
  let standing =
    store.GuildStanding(
      ..guilds.standing(42, guild: the_guild, rank: 5, members: 2),
      ranks: [
        store.GuildRank(
          rank_index: 5,
          name: "Rank",
          permissions:,
          bank: guild_change.no_bank,
        ),
      ],
    )
  let view = guild.State(..guilds.view(standing:), listed: True)
  #(State(..state, guild: view), rules)
}

/// What the character does with a line of `text` on the channel of this type and id.
fn says(
  member: #(State, Rules),
  channel_type: ChannelType,
  channel_id: Int,
) -> List(Out) {
  driver.steps(state: member.0, rules: member.1, messages: [
    driver.said_by_the_player(channel_type, channel_id, "Hi"),
  ]).1
}

/// The line `channel_type` of the guild `channel_id` as another player's connection tells it.
fn hears(
  member: #(State, Rules),
  channel_type: ChannelType,
  channel_id: Int,
) -> List(Out) {
  hears_from(member, chat_support.other_player(), channel_type, channel_id)
}

/// The line `speaker`'s connection tells to the guild's channel.
fn hears_from(
  member: #(State, Rules),
  speaker: chat_tell.Speaker,
  channel_type: ChannelType,
  channel_id: Int,
) -> List(Out) {
  driver.steps(state: member.0, rules: member.1, messages: [
    character_message.Told(tell: chat_tell.GuildLine(
      speaker:,
      line: Line(
        channel_type:,
        channel_id:,
        text: bit_stream.utf16_units("Yo"),
        formats: [],
      ),
    )),
  ]).1
}

/// The channel and the sender of each line the outs show (0x1c8).
fn shown(outs: List(Out)) -> List(#(Int, Int, String)) {
  bot_frames.decoded(
    driver.link_frames(outs:),
    chat_line.message_id,
    chat_line.decode,
  )
  |> list.map(fn(line) {
    #(line.channel_type, line.channel_id, line.sender_name)
  })
}

/// What the outs tell of lines, and to whom.
fn told(outs: List(Out)) -> List(#(step.Address, ChannelType, Int)) {
  chat_support.tells_of(driver.seen(outs).chatted)
  |> list.filter_map(fn(told) {
    case told {
      #(to, chat_tell.GuildLine(line:, speaker:)) -> {
        assert speaker.character_id == 42 as "the line names its speaker"
        Ok(#(to, line.channel_type, line.channel_id))
      }
      _ -> Error(Nil)
    }
  })
}

/// The result of each refused line (0x1d3).
fn refusals(outs: List(Out)) -> List(#(Int, Int, ChatChannelResult)) {
  bot_frames.decoded(
    driver.link_frames(outs:),
    chat_result.message_id,
    chat_result.decode,
  )
  |> list.map(fn(result) {
    #(result.channel_type, result.channel_id, result.result)
  })
}

/// Whether the outs tell the speaker its line was taken (0x1c2).
fn accepted(outs: List(Out)) -> Bool {
  list.contains(driver.seen(outs).frames, chat_line_accepted.message_id)
}

const everything = 0x1800

pub fn guild_chat_line_reaches_the_guild_channel_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [#(chat_channel.Guild, 15), #(chat_channel.GuildOfficer, 16)],
    fn(row) {
      let #(channel_type, id) = row
      let member = a_member(permissions: everything)
      let outs = says(member, channel_type, the_guild)
      assert accepted(outs) && refusals(outs) == []
      assert told(outs)
        == [#(step.GuildChannel(the_guild), channel_type, the_guild)]
      assert shown(hears(member, channel_type, the_guild))
        == [#(id, the_guild, "Zed Other")]
    },
  )
}

/// `chat.cross_faction`: the client draws the name in red when the bit is set, which is the
/// speaker's faction differing from the reader's.
pub fn a_guild_line_of_the_other_faction_is_marked_test() -> Nil {
  use <- owned_test.run(5000)
  let exile = 167
  let rows = [#(driver.player_faction, 0), #(exile, 1)]
  list.each([chat_channel.Guild, chat_channel.GuildOfficer], fn(channel_type) {
    list.each(rows, fn(row) {
      let #(faction_id, mark) = row
      let speaker =
        chat_tell.Speaker(..chat_support.other_player(), faction_id:)
      let outs =
        hears_from(
          a_member(permissions: everything),
          speaker,
          channel_type,
          the_guild,
        )
      assert bot_frames.decoded(
          driver.link_frames(outs:),
          chat_line.message_id,
          chat_line.decode,
        )
        |> list.map(fn(line) { line.cross_faction })
        == [mark]
    })
  })
}

pub fn guild_chat_refuses_a_rank_without_the_chat_right_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #(0, chat_channel.Guild, 15, Some(NoPermissions)),
    #(0x1000, chat_channel.Guild, 15, Some(NoPermissions)),
    #(0x800, chat_channel.Guild, 15, None),
    #(0, chat_channel.GuildOfficer, 16, Some(NotGuildOfficer)),
    #(0x800, chat_channel.GuildOfficer, 16, Some(NotGuildOfficer)),
    #(0x1000, chat_channel.GuildOfficer, 16, None),
  ]
  list.each(rows, fn(row) {
    let #(permissions, channel_type, id, refusal) = row
    let outs = says(a_member(permissions:), channel_type, the_guild)
    case refusal {
      None -> {
        assert accepted(outs) && list.length(told(outs)) == 1
      }
      Some(result) -> {
        assert refusals(outs) == [#(id, the_guild, result)]
        assert told(outs) == [] && !accepted(outs)
      }
    }
  })
}

pub fn guild_chat_officer_line_shows_only_to_officers_test() -> Nil {
  use <- owned_test.run(5000)
  let member = a_member(permissions: 0x800)
  assert shown(hears(member, chat_channel.GuildOfficer, the_guild)) == []
  assert shown(hears(member, chat_channel.Guild, the_guild))
    == [#(15, the_guild, "Zed Other")]
  let officer = a_member(permissions: 0x1000)
  assert shown(hears(officer, chat_channel.GuildOfficer, the_guild))
    == [#(16, the_guild, "Zed Other")]
}

pub fn guild_chat_line_is_dropped_when_not_held_or_unsettled_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, rules) = a_member(permissions: everything)
  let view = fn(change: fn(guild.State) -> guild.State) {
    #(State(..state, guild: change(state.guild)), rules)
  }
  let held = #(state, rules)
  let rows = [
    #("no guild", view(fn(view) { guild.State(..view, guilds: []) }), 7),
    #("another guild's channel", held, 8),
    #("the channel id of no guild", held, 0),
    #("unsettled", view(fn(view) { guild.State(..view, settled: False) }), 7),
    #(
      "the service lost",
      view(fn(view) { guild.State(..view, service: guild.Down) }),
      7,
    ),
  ]
  // The same lines pass while the guild is held and settled.
  assert accepted(says(held, chat_channel.Guild, the_guild))
  assert shown(hears(held, chat_channel.Guild, the_guild)) != []
  list.each(rows, fn(row) {
    let #(name, member, channel_id) = row
    // Sent.
    let outs = says(member, chat_channel.Guild, channel_id)
    assert refusals(outs) == [#(15, channel_id, DoesntExist)] as name
    assert told(outs) == [] && !accepted(outs) as name
    // Received. A line for a held guild still shows while only the service is lost, since the
    // view holds until the watch's end unsettles it.
    case name {
      "the service lost" -> Nil
      _ -> {
        assert shown(hears(member, chat_channel.Guild, channel_id)) == []
          as name
      }
    }
  })
}

/// The character given its standing by the guilds service: in `guild`, or in none.
fn given(
  member: #(State, Rules),
  guild: option.Option(store.GuildStanding),
) -> #(State, List(Out)) {
  driver.steps(state: member.0, rules: member.1, messages: [
    character_message.GuildDelivered(addressed: guilds_rule.Addressed(
      to: { member.0 }.character_id,
      delivery: guilds_rule.Standing(
        guilds: list.map(option.values([guild]), guilds_rule.Counted(
          guild: _,
          online_count: 1,
        )),
        enter_number: { member.0 }.guild.enter_number,
      ),
    )),
  ])
}

/// What the outs do to the guild's channel group, write to the client and copy to the unit, in
/// order.
fn order_of(outs: List(Out)) -> List(String) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.Guilded(effect: guild.JoinChannel(..)) ->
        Ok("joins the group")
      character_out.Guilded(effect: guild.LeaveChannel(..)) ->
        Ok("leaves the group")
      character_out.ToLink(message: link_message.Frames(..)) -> Ok("writes")
      character_out.ToUnit(..) -> Ok("copies the nameplate")
      _ -> Error(Nil)
    }
  })
}

pub fn a_character_is_in_its_guilds_group_before_its_client_reads_of_the_guild_test() -> Nil {
  use <- owned_test.run(10_000)
  // A line goes to the connections in the group at that moment: a client that reads of its guild
  // while its connection is not in the group misses a line said then, for good.
  let #(member, rules) = a_member(permissions: everything)
  let standing = guild.the_guild(member.guild)
  let in_none = State(..member, guild: guild.State(..member.guild, guilds: []))
  let #(joined, outs) = given(#(in_none, rules), standing)
  assert order_of(outs) == ["joins the group", "writes", "copies the nameplate"]
  assert list.length(
      shown(hears(#(joined, rules), chat_channel.Guild, the_guild)),
    )
    == 1
    as "the control: a line is written while the guild is held"

  // A leave: a line told before the group was left may still be in the mailbox behind it.
  let #(left, outs) = given(#(joined, rules), None)
  assert order_of(outs)
    == ["leaves the group", "writes", "copies the nameplate"]
  assert hears(#(left, rules), chat_channel.Guild, the_guild) == []
    as "no line follows the removed message"
}

/// The guild 7 and the circles `circles` of the tests' chatter, whose circle ranks have the
/// permission word `permissions`.
fn in_circles(
  circles: List(Int),
  permissions permissions: Int,
) -> #(State, Rules) {
  let #(member, rules) = a_member(permissions: everything)
  let ring = fn(id) {
    store.GuildStanding(
      ..guilds.circle(42, guild: id, rank: 5, members: 2),
      ranks: [
        store.GuildRank(
          rank_index: 5,
          name: "Rank",
          permissions:,
          bank: guild_change.no_bank,
        ),
      ],
    )
  }
  let view =
    guild.State(
      ..member.guild,
      guilds: list.append(member.guild.guilds, list.map(circles, ring)),
    )
  #(State(..member, guild: view), rules)
}

pub fn circle_chat_reaches_only_its_members_test() -> Nil {
  use <- owned_test.run(10_000)
  let member = in_circles([100, 101], permissions: 0x800)
  list.each([100, 101], fn(circle) {
    let outs = says(member, chat_channel.Society, circle)
    assert accepted(outs) && refusals(outs) == []
    assert told(outs)
      == [#(step.GuildChannel(circle), chat_channel.Society, circle)]
    assert shown(hears(member, chat_channel.Society, circle))
      == [#(17, circle, "Zed Other")]
  })

  let mute = in_circles([100, 101], permissions: 0)
  let outs = says(mute, chat_channel.Society, 100)
  assert refusals(outs) == [#(17, 100, NoPermissions)] as "no right to talk"
  assert told(outs) == [] && !accepted(outs)

  let left = in_circles([100], permissions: 0x800)
  list.each(
    [
      #("a circle's id on the guild channel", member, chat_channel.Guild, 100),
      #("a circle's id on officer chat", member, chat_channel.GuildOfficer, 100),
      #("a guild's id on the circle channel", member, chat_channel.Society, 7),
      #("a circle left", left, chat_channel.Society, 101),
    ],
    fn(row) {
      let #(name, member, channel_type, id) = row
      let outs = says(member, channel_type, id)
      assert refusals(outs)
        == [#(chat_channel.id(channel_type), id, DoesntExist)]
        as name
      assert told(outs) == [] && !accepted(outs) as name
      assert shown(hears(member, channel_type, id)) == [] as name
    },
  )
}
