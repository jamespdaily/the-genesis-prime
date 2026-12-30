//// A guild on the real tree, over real sockets, between two bots in the world: the content
//// load's registrar, the database, each connection and character, the guilds service and the
//// routes between them. Expected values come from these places.
//// - `opcode.0x7ea`: kind 70 is the guild registrar, whose window the founding (0x481) needs.
//// - `opcode.0x4c9` with `GuildResult`: YouCreated, InviteSent, YouJoined, InviteAccepted,
////   KickedYou and KickedMember, the lines `UI/GuildAlerts/GuildAlerts.lua` shows.
//// - `opcode.0x497`: the guilds of the character at its entry.
//// - GameFormula 1044 and 764: the level and the cost of a founding.
//// - `opcode.0x4a3` and `0x140580d70`: the client takes its own rank from its member record.
//// - `opcode.0x4a5` and `opcode.0x4a0`: the new message of the day and the roster.
//// - `opcode.0x1c3`, `0x1c2` and `0x1c8`: a line, its answer and the line another player
////   reads; channel types 15 and 16 are ChatChannel Guild and GuildOfficer, and the channel's
////   id is the guild's (`0x14057b840`).
//// - `opcode.0x4b1` operation 25 buys a perk and `opcode.0x4b3` operation 22 names a tab;
////   `opcode.0x478`, `0x4bd` and `0x479` are the tab count, the perk and the ten names.
////   GuildPerk row 36 is the first bank tab, for 100,000 influence.
//// - The official 1.6.2 patch notes, 2016-11-08: a guild takes players of both factions.
//// - `chat.cross_faction`: the 0x1c8 of a speaker of the other faction carries bit 1.

import bots/bot_frames
import bots/game_client.{type Game}
import bots/guild_bot
import bots/item_bot
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/chat_line_accepted
import genesis_prime/data/message/float32
import genesis_prime/data/message/guild_bank_bag_move.{GuildBankBagMove}
import genesis_prime/data/message/guild_bank_item_added
import genesis_prime/data/message/guild_bank_item_count
import genesis_prime/data/message/guild_bank_item_removed
import genesis_prime/data/message/guild_bank_tab
import genesis_prime/data/message/guild_bank_tab_count
import genesis_prime/data/message/guild_bank_tab_names
import genesis_prime/data/message/guild_flags
import genesis_prime/data/message/guild_funds
import genesis_prime/data/message/guild_invite
import genesis_prime/data/message/guild_joined
import genesis_prime/data/message/guild_list
import genesis_prime/data/message/guild_log
import genesis_prime/data/message/guild_log_line
import genesis_prime/data/message/guild_member.{type GuildMember}
import genesis_prime/data/message/guild_member_change
import genesis_prime/data/message/guild_message_of_the_day
import genesis_prime/data/message/guild_nameplate_change
import genesis_prime/data/message/guild_operation.{type GuildOperation}
import genesis_prime/data/message/guild_own_bank_state
import genesis_prime/data/message/guild_perk_activated
import genesis_prime/data/message/guild_perk_unlocked
import genesis_prime/data/message/guild_ranks
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/guild_result_notice.{type GuildResultNotice}
import genesis_prime/data/message/guild_roster
import genesis_prime/data/message/guild_standard.{
  type GuildStandard, GuildStandard,
}
import genesis_prime/data/message/guild_standard_change.{GuildStandardChange}
import genesis_prime/data/message/guild_standard_changed
import genesis_prime/data/message/guild_standard_part.{GuildStandardPart}
import genesis_prime/data/message/guild_unit_name
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_removed
import genesis_prime/data/message/item_visual.{type ItemVisual}
import genesis_prime/data/message/unit_create_player
import genesis_prime/data/message/unit_item_visuals_changed
import genesis_prime/data/message/vendor_repair.{VendorRepair}
import genesis_prime/data/message/vendor_repair_done
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/service/service.{TellCall}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{AccountId, GuildId}
import genesis_prime/platform/store/worker
import genesis_prime/root/server
import gleam/dynamic/decode
import gleam/function
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import platform/store/account_store_support
import pog
import root/ask_support
import support/character_support
import support/character_tables
import support/database_support
import support/driven_time.{type Time}
import support/game_wire_support.{await_settled, new_player_at_level, send_play}
import support/login_support
import support/message_support
import support/path_unlock_support
import support/vendor_support
import tools/owned_test

/// The guild registrar, Creature2 31736 (`activationFlags` 0x100).
const registrar = 31_736

/// The Guild Banker, Creature2 52533 (`activationFlags` 0x8000).
const banker = 52_533

/// The world database's spawns 18891 of the registrar and 19611 of the banker
/// (`test/fixture/world_data_guild_bank`).
const folder = "test/fixture/world_data_guild_bank"

/// Between the two, 4.8 from each and so within the reach of both.
const beside = #(4197.42, -814.624, -2468.22)

/// Makes the character an Exile with the credits a guild costs: the registrar is of faction
/// 171, and the support's Dominion character is hostile to it.
fn exile(pool pool: pog.Connection, character character: Int) -> Nil {
  list.each(
    [
      "update character set faction_id = 167, race_id = 1 where character_id = $1",
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, 150000) on conflict (character_id, currency_type_id) do update set amount = excluded.amount",
    ],
    fn(statement) {
      let assert Ok(_) =
        pog.query(statement)
        |> pog.parameter(pog.int(character))
        |> pog.execute(pool)
        as "the character is an Exile who can pay"
    },
  )
}

/// The frames up to the first of the message `message_id` with the clock still, and the
/// bytes kept. After one player's request the test reads that player first: until its pong the
/// request may still be bytes on its way, which another player's settled read does not wait for
/// (`game_wire_support.read_settled`, its first limit).
fn until(
  time time: Time,
  game game: Game,
  have have: BitArray,
  message_id message_id: Int,
) -> #(List(Frame), BitArray) {
  await_settled(
    time:,
    game:,
    have:,
    what: "a message the guild writes",
    found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == message_id })
    },
  )
}

/// The result told the player among the frames that is `result`.
fn told(
  frames frames: List(Frame),
  result result: GuildResult,
) -> GuildResultNotice {
  let assert Ok(notice) = notice_of(frames:, result:) as "the result is told"
  notice
}

/// The first notice of `result` among the frames.
fn notice_of(
  frames frames: List(Frame),
  result result: GuildResult,
) -> Result(GuildResultNotice, Nil) {
  bot_frames.decoded(
    frames,
    guild_result_notice.message_id,
    guild_result_notice.decode,
  )
  |> list.find(fn(notice) { notice.result == result })
}

/// Enters the world, and the frames up to the list of guilds, which comes with the service's
/// first answer: its timer of 0 ms fires when the clock moves.
fn entered(
  time time: Time,
  game game: Game,
  character character: Int,
) -> #(List(Frame), BitArray) {
  send_play(game:, character_id: character)
  let #(entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  driven_time.advance(time, ms: 1)
  let #(listed, have) =
    until(time:, game:, have:, message_id: guild_list.message_id)
  #(list.append(entry, listed), have)
}

/// The names and member counts of the guilds the entry listed.
fn listed(frames frames: List(Frame)) -> List(#(String, Int)) {
  let assert [list] =
    bot_frames.decoded(frames, guild_list.message_id, guild_list.decode)
    as "one list of guilds"
  list.map(list.guilds, fn(guild) { #(guild.name, guild.member_count) })
}

/// Sends a line on a channel of the guild.
fn says(game: Game, channel_type: Int, channel_id: Int, text: String) -> Nil {
  game_client.send_line(
    game:,
    channel_type:,
    channel_id:,
    text:,
    chat_message_id: 1,
  )
}

/// The frames up to the first notice of `result`, and the bytes kept.
fn until_result(
  time time: Time,
  game game: Game,
  have have: BitArray,
  result result: GuildResult,
) -> #(List(Frame), BitArray) {
  await_settled(
    time:,
    game:,
    have:,
    what: "a result of the guild",
    found: fn(frames) { notice_of(frames:, result:) != Error(Nil) },
  )
}

/// The server with two bots in the world: "Ab Cd", the leader of the guild "Iron Oak" it
/// founded at the registrar, and "Zed Qu", the member it invited. "Ab Cd" is made an Exile and
/// "Zed Qu" stays a Dominion character. Each bot comes with the bytes kept of it.
type TwoInAGuild {
  TwoInAGuild(
    started: login_support.Started,
    ab: Game,
    ab_id: Int,
    ab_have: BitArray,
    zed: Game,
    zed_id: Int,
    zed_have: BitArray,
    /// The notice that told the founder of its guild.
    created: GuildResultNotice,
    /// The unit the Guild Banker is, as the founder sees it.
    banker_unit: Int,
    /// The frames of "Zed Qu"'s entry.
    zed_seen: List(Frame),
    /// An operation of the guild that "Ab Cd" asks, on the named character.
    operate: fn(GuildOperation, String) -> Nil,
  )
}

/// Founds the guild at the content load's registrar, and invites and accepts.
fn two_in_a_guild(time time: Time) -> TwoInAGuild {
  two_prepared(time:, prepare: fn(_, _, _) { Nil })
}

/// `two_in_a_guild`, with `prepare` run on the two characters' ids before either enters.
fn two_prepared(
  time time: Time,
  prepare prepare: fn(pog.Connection, Int, Int) -> Nil,
) -> TwoInAGuild {
  let started =
    game_wire_support.world_on(
      folder:,
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  two_on(started:, time:, prepare:)
}

/// `two_prepared` on a server already started.
fn two_on(
  started started: login_support.Started,
  time time: Time,
  prepare prepare: fn(pog.Connection, Int, Int) -> Nil,
) -> TwoInAGuild {
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(ab, ab_id) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Ab Cd",
      class_id: 4,
      level: 12,
    )
  let #(zed, zed_id) =
    new_player_at_level(
      started:,
      number: 2,
      character_name: "Zed Qu",
      class_id: 4,
      level: 12,
    )
  exile(pool:, character: ab_id)
  character_support.move_to(
    pool:,
    character_id: ab_id,
    world_id: 51,
    world_zone_id: 2546,
    position: beside,
  )
  prepare(pool, ab_id, zed_id)
  let #(seen, ab_have) = entered(time:, game: ab, character: ab_id)
  let assert Ok(unit) =
    list.find(game_client.creatures_created_in(frames: seen), fn(unit) {
      unit.creature_id == registrar
    })
    as "the registrar is in sight"
  let assert Ok(teller) =
    list.find(game_client.creatures_created_in(frames: seen), fn(unit) {
      unit.creature_id == banker
    })
    as "the banker is in sight"
  let #(zed_seen, zed_have) = entered(time:, game: zed, character: zed_id)

  game_client.click(game: ab, unit_id: unit.unit_id, kind: 70)
  guild_bot.found(game: ab, unit_id: unit.unit_id, name: "Iron Oak")
  let #(founded, ab_have) =
    until_result(
      time:,
      game: ab,
      have: ab_have,
      result: guild_result.YouCreated,
    )
  let created = told(frames: founded, result: guild_result.YouCreated)
  // The service settles the founder's standing.
  driven_time.advance(time, ms: 1)
  let operate = fn(operation, name) {
    guild_bot.operate(
      game: ab,
      realm_id: created.realm_id,
      guild_id: created.guild_id,
      operation:,
      name:,
    )
  }

  operate(guild_operation.Invite, "zed qu")
  let #(sent, ab_have) =
    until_result(
      time:,
      game: ab,
      have: ab_have,
      result: guild_result.InviteSent,
    )
  assert told(frames: sent, result: guild_result.InviteSent).name == "Zed Qu"
  let #(shown, zed_have) =
    until(time:, game: zed, have: zed_have, message_id: guild_invite.message_id)
  let assert [invite] =
    bot_frames.decoded(shown, guild_invite.message_id, guild_invite.decode)
  assert #(invite.guild_name, invite.inviter_name) == #("Iron Oak", "Ab Cd")

  guild_bot.accept(game: zed)
  let #(joined, zed_have) =
    until(time:, game: zed, have: zed_have, message_id: guild_joined.message_id)
  let _joined = told(frames: joined, result: guild_result.YouJoined)
  let #(news, ab_have) =
    until_result(
      time:,
      game: ab,
      have: ab_have,
      result: guild_result.InviteAccepted,
    )
  assert told(frames: news, result: guild_result.InviteAccepted).name
    == "Zed Qu"
  TwoInAGuild(
    started:,
    ab:,
    ab_id:,
    ab_have:,
    zed:,
    zed_id:,
    zed_have:,
    created:,
    banker_unit: teller.unit_id,
    zed_seen:,
    operate:,
  )
}

/// The frames up to the last part of the roster of each of the guilds `guild_ids`, and each
/// guild's members by name.
fn rosters_of(
  time time: Time,
  game game: Game,
  have have: BitArray,
  guild_ids guild_ids: List(Int),
) -> #(List(List(String)), BitArray) {
  let parts = fn(frames) {
    bot_frames.decoded(frames, guild_roster.message_id, guild_roster.decode)
  }
  let #(frames, have) =
    await_settled(time:, game:, have:, what: "each roster", found: fn(frames) {
      list.all(guild_ids, fn(id) {
        list.any(parts(frames), fn(part) {
          part.guild_id == id && part.done == 1
        })
      })
    })
  let names =
    list.map(guild_ids, fn(id) {
      parts(frames)
      |> list.filter(fn(part) { part.guild_id == id })
      |> list.flat_map(fn(part) { part.members })
      |> list.map(fn(member) { member.name })
      |> list.sort(string.compare)
    })
  #(names, have)
}

/// "Ab Cd" founds the circle `name`, invites "Zed Qu" and is accepted: the circle's id and the
/// bytes kept of each.
fn share_a_circle(
  time time: Time,
  ab ab: Game,
  ab_have ab_have: BitArray,
  zed zed: Game,
  zed_have zed_have: BitArray,
  realm_id realm_id: Int,
  name name: String,
) -> #(Int, BitArray, BitArray) {
  guild_bot.found_circle(game: ab, name:)
  let #(founded, ab_have) =
    until_result(
      time:,
      game: ab,
      have: ab_have,
      result: guild_result.YouCreated,
    )
  let circle = told(frames: founded, result: guild_result.YouCreated).guild_id
  driven_time.advance(time, ms: 1)
  guild_bot.operate(
    game: ab,
    realm_id:,
    guild_id: circle,
    operation: guild_operation.Invite,
    name: "zed qu",
  )
  let #(_, ab_have) =
    until_result(
      time:,
      game: ab,
      have: ab_have,
      result: guild_result.InviteSent,
    )
  let #(shown, zed_have) =
    until(time:, game: zed, have: zed_have, message_id: guild_invite.message_id)
  let assert [invite] =
    bot_frames.decoded(shown, guild_invite.message_id, guild_invite.decode)
  assert #(invite.guild_name, invite.guild_type) == #(name, 2)
  guild_bot.accept(game: zed)
  let #(_, zed_have) =
    until_result(
      time:,
      game: zed,
      have: zed_have,
      result: guild_result.YouJoined,
    )
  let #(_, ab_have) =
    until_result(
      time:,
      game: ab,
      have: ab_have,
      result: guild_result.InviteAccepted,
    )
  #(circle, ab_have, zed_have)
}

// Whole server: two bots of different factions talk in two circles they share and one picks a circle for its nameplate over real sockets, which holds the circle's channel, the pick's save, the connections, the unit, the map and both clients together as no layer below does
pub fn two_factions_talk_in_two_circles_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoInAGuild(started:, ab:, ab_have:, zed:, zed_have:, created:, ..) =
    two_prepared(time:, prepare: fn(pool, _, zed_id) {
      character_support.move_to(
        pool:,
        character_id: zed_id,
        world_id: 51,
        world_zone_id: 2546,
        position: beside,
      )
    })
  let realm_id = created.realm_id
  let #(dawn, ab_have, zed_have) =
    share_a_circle(
      time:,
      ab:,
      ab_have:,
      zed:,
      zed_have:,
      realm_id:,
      name: "Dawn Ring",
    )
  let #(dusk, ab_have, zed_have) =
    share_a_circle(
      time:,
      ab:,
      ab_have:,
      zed:,
      zed_have:,
      realm_id:,
      name: "Dusk Ring",
    )

  let heard = fn(frames) {
    let line =
      only(frames:, message_id: chat_line.message_id, decode: chat_line.decode)
    #(line.channel_type, line.channel_id, line.sender_name, line.cross_faction)
  }
  says(ab, 17, dawn, "To the dawn")
  let #(_, ab_have) =
    until(
      time:,
      game: ab,
      have: ab_have,
      message_id: chat_line_accepted.message_id,
    )
  let #(news, zed_have) =
    until(time:, game: zed, have: zed_have, message_id: chat_line.message_id)
  assert heard(news) == #(17, dawn, "Ab Cd", 1)
  says(zed, 17, dusk, "To the dusk")
  let #(_, zed_have) =
    until(
      time:,
      game: zed,
      have: zed_have,
      message_id: chat_line_accepted.message_id,
    )
  let #(news, ab_have) =
    until(time:, game: ab, have: ab_have, message_id: chat_line.message_id)
  assert heard(news) == #(17, dusk, "Zed Qu", 1)

  // "Zed Qu" picks the second circle: each client reads its name over that unit.
  guild_bot.operate(
    game: zed,
    realm_id:,
    guild_id: dusk,
    operation: guild_operation.SetNameplate,
    name: "",
  )
  let dusks = fn(frames) {
    bot_frames.decoded(
      frames,
      guild_unit_name.message_id,
      guild_unit_name.decode,
    )
    |> list.filter(fn(named) { named.guild_name == "Dusk Ring" })
  }
  let named = fn(game, have) {
    await_settled(
      time:,
      game:,
      have:,
      what: "the unit's circle",
      found: fn(frames) { dusks(frames) != [] },
    )
  }
  let #(own, _) = named(zed, zed_have)
  assert only(
      frames: own,
      message_id: guild_nameplate_change.message_id,
      decode: guild_nameplate_change.decode,
    ).guild_id
    == dusk
  let #(seen, _) = named(ab, ab_have)
  let assert [mine, ..] = dusks(own)
  let assert [theirs, ..] = dusks(seen)
  assert #(theirs.unit_id, theirs.guild_type) == #(mine.unit_id, 2)
    as "the other client reads the picked name over the same unit"
  game_client.close(game: zed)
  game_client.close(game: ab)
  login_support.stop(started)
}

// Whole server: two bots found a guild at the content load's registrar, invite, accept, kick and relog over real sockets, and share a circle beside it, which holds the client's frames, the routing, the connections, the guilds service and the store together as no layer below does
pub fn whole_server_guild_bots_create_invite_kick_and_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoInAGuild(
    started:,
    ab:,
    ab_id:,
    ab_have:,
    zed:,
    zed_id:,
    zed_have:,
    created:,
    operate:,
    ..,
  ) = two_in_a_guild(time:)

  // The Exile founder and the Dominion member share a circle too.
  let #(circle, ab_have, zed_have) =
    share_a_circle(
      time:,
      ab:,
      ab_have:,
      zed:,
      zed_have:,
      realm_id: created.realm_id,
      name: "Dawn Ring",
    )
  let in_circle = fn(operation, name) {
    guild_bot.operate(
      game: ab,
      realm_id: created.realm_id,
      guild_id: circle,
      operation:,
      name:,
    )
  }
  operate(guild_operation.RequestRoster, "")
  in_circle(guild_operation.RequestRoster, "")
  let #(rosters, ab_have) =
    rosters_of(time:, game: ab, have: ab_have, guild_ids: [
      created.guild_id,
      circle,
    ])
  assert rosters == [["Ab Cd", "Zed Qu"], ["Ab Cd", "Zed Qu"]]

  operate(guild_operation.Kick, "zed qu")
  let #(news, ab_have) =
    until(
      time:,
      game: ab,
      have: ab_have,
      message_id: guild_result_notice.message_id,
    )
  assert told(frames: news, result: guild_result.KickedMember).name == "Zed Qu"
  let #(kicked, zed_have) =
    until(
      time:,
      game: zed,
      have: zed_have,
      message_id: guild_result_notice.message_id,
    )
  let _kicked = told(frames: kicked, result: guild_result.KickedYou)

  let #(_, zed_have) =
    game_client.camp_and_play(game: zed, have: zed_have, character_id: zed_id)
  driven_time.advance(time, ms: 1)
  let #(again, zed_have) =
    until(time:, game: zed, have: zed_have, message_id: guild_list.message_id)
  assert listed(frames: again) == [#("Dawn Ring", 2)]
    as "the kicked member relogs in its circle alone"
  let #(_, ab_have) =
    game_client.camp_and_play(game: ab, have: ab_have, character_id: ab_id)
  driven_time.advance(time, ms: 1)
  let #(again, _) =
    until(time:, game: ab, have: ab_have, message_id: guild_list.message_id)
  assert listed(frames: again) == [#("Iron Oak", 1), #("Dawn Ring", 2)]

  guild_bot.operate(
    game: zed,
    realm_id: created.realm_id,
    guild_id: circle,
    operation: guild_operation.Leave,
    name: "",
  )
  let #(_, _) =
    until_result(time:, game: zed, have: zed_have, result: guild_result.YouQuit)
  game_client.close(game: zed)
  game_client.close(game: ab)
  login_support.stop(started)
}

/// Each member's name and rank, by name.
fn list_ranks(members: List(GuildMember)) -> List(#(String, Int)) {
  list.map(members, fn(member) { #(member.name, member.rank_index) })
  |> list.sort(fn(one, other) { string.compare(one.0, other.0) })
}

/// The one message of `message_id` among the frames, read with the client's layout.
fn only(
  frames frames: List(Frame),
  message_id message_id: Int,
  decode decode: fn(BitArray) -> Result(a, b),
) -> a {
  let assert [message] = bot_frames.decoded(frames, message_id, decode)
    as "one message"
  message
}

// Whole server: two guild members are promoted, set the message of the day, talk in guild and officer chat and add a rank with its rights over real sockets, then the server restarts and the leader reads the guild and its roster again, which holds the new frames' routing, the guild's chat group, the connections, the service and the store together as no layer below does
pub fn whole_server_guild_bots_rank_chat_and_restart_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoInAGuild(
    started:,
    ab:,
    ab_id:,
    ab_have:,
    zed:,
    zed_have:,
    created:,
    operate:,
    ..,
  ) = two_in_a_guild(time:)

  operate(guild_operation.Promote, "zed qu")
  let promoted = fn(frames) {
    let change =
      only(
        frames:,
        message_id: guild_member_change.message_id,
        decode: guild_member_change.decode,
      )
    assert #(change.member.name, change.member.rank_index) == #("Zed Qu", 1)
  }
  // The sender's connection is read first: its settled read shows that the server has taken
  // what the test sent (`game_wire_support.read_settled`, its first limit).
  let #(news, ab_have) =
    until_result(
      time:,
      game: ab,
      have: ab_have,
      result: guild_result.PromotedMember,
    )
  promoted(news)
  let #(news, zed_have) =
    until_result(
      time:,
      game: zed,
      have: zed_have,
      result: guild_result.PromotedMember,
    )
  promoted(news)

  operate(guild_operation.SetMessageOfTheDay, "Raid at 8")
  let #(_, ab_have) =
    until(
      time:,
      game: ab,
      have: ab_have,
      message_id: guild_message_of_the_day.message_id,
    )
  let #(news, zed_have) =
    until(
      time:,
      game: zed,
      have: zed_have,
      message_id: guild_message_of_the_day.message_id,
    )
  assert only(
      frames: news,
      message_id: guild_message_of_the_day.message_id,
      decode: guild_message_of_the_day.decode,
    ).text
    == "Raid at 8"

  // Guild chat from the new member, officer chat from the leader.
  let heard = fn(frames) {
    let line =
      only(frames:, message_id: chat_line.message_id, decode: chat_line.decode)
    #(line.channel_type, line.channel_id, line.sender_name, line.cross_faction)
  }
  says(zed, 15, created.guild_id, "Hi all")
  let #(_, zed_have) =
    until(
      time:,
      game: zed,
      have: zed_have,
      message_id: chat_line_accepted.message_id,
    )
  let #(news, ab_have) =
    until(time:, game: ab, have: ab_have, message_id: chat_line.message_id)
  assert heard(news) == #(15, created.guild_id, "Zed Qu", 1)
  says(ab, 16, created.guild_id, "Officers only")
  let #(_, ab_have) =
    until(
      time:,
      game: ab,
      have: ab_have,
      message_id: chat_line_accepted.message_id,
    )
  let #(news, _zed_have) =
    until(time:, game: zed, have: zed_have, message_id: chat_line.message_id)
  assert heard(news) == #(16, created.guild_id, "Ab Cd", 1)

  // The client's Save of a new rank sends its name and then its rights, with no answer
  // waited for. The rights' word has bit 0 clear, since the window builds it from the empty
  // slot's table (`GuildRoster.lua` `OnRankSettingsSaveBtn`, `0x140696f30`).
  let of_rank_2 = fn(operation, data, name) {
    guild_bot.operate_rank(
      game: ab,
      realm_id: created.realm_id,
      guild_id: created.guild_id,
      operation:,
      rank: 2,
      data:,
      name:,
    )
  }
  of_rank_2(guild_operation.AddRank, 0, "Scout")
  of_rank_2(guild_operation.ModifyRank, 0x900, "")
  let #(news, _ab_have) =
    until_result(
      time:,
      game: ab,
      have: ab_have,
      result: guild_result.RankModified,
    )
  let _created = told(frames: news, result: guild_result.RankCreated)

  game_client.close(game: zed)
  game_client.close(game: ab)
  let database = started.settings.pool.database
  login_support.stop(started)

  // The server again, on the same database.
  let time = driven_time.new()
  let started =
    login_support.start_on(
      time:,
      shared: database_support.shared(),
      database:,
      change: game_wire_support.game_adjusted(
        tables: character_tables.shared(),
        tutorial: False,
        numbers: function.identity,
        game: function.identity,
      ),
    )
  let port = login_support.ports(started).game_port
  let again =
    game_wire_support.in_select(
      started:,
      port:,
      account: AccountId(path_unlock_support.account_of(
        pool: pog.named_connection(started.settings.pool.pool_name),
        character: ab_id,
      )),
    )
  let #(frames, have) = entered(time:, game: again, character: ab_id)
  let assert [list] =
    bot_frames.decoded(frames, guild_list.message_id, guild_list.decode)
    as "one list of guilds"
  let assert [guild] = list.guilds as "the guild is there"
  assert #(guild.name, guild.member_count, guild.message_of_the_day)
    == #("Iron Oak", 2, "Raid at 8")
  assert #(guild.rank_3.name, guild.rank_3.permissions) == #("Scout", 0x900)
  guild_bot.operate(
    game: again,
    realm_id: created.realm_id,
    guild_id: created.guild_id,
    operation: guild_operation.RequestRoster,
    name: "",
  )
  let #(roster, _) =
    until(time:, game: again, have:, message_id: guild_roster.message_id)
  assert only(
      frames: roster,
      message_id: guild_roster.message_id,
      decode: guild_roster.decode,
    ).members
    |> list_ranks
    == [#("Ab Cd", 0), #("Zed Qu", 1)]
  game_client.close(game: again)
  login_support.stop(started)
}

// Whole server: a guild's leader opens the bank at the content load's Guild Banker, puts money in while the second member is in the world, and reads the money log over real sockets, which holds the bank's routing, the connections, the guilds service, the store and the client's layout of the log together as no layer below does
pub fn guild_bank_two_members_see_each_others_deposit_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoInAGuild(
    started:,
    ab:,
    ab_id:,
    ab_have:,
    zed:,
    zed_have:,
    created:,
    banker_unit:,
    ..,
  ) = two_in_a_guild(time:)

  game_client.click(game: ab, unit_id: banker_unit, kind: 72)
  guild_bot.bank(
    game: ab,
    realm_id: created.realm_id,
    guild_id: created.guild_id,
    amount: -1000,
  )
  // The sender's connection is read first (`game_wire_support.read_settled`, its first limit).
  let #(own, ab_have) =
    until(time:, game: ab, have: ab_have, message_id: guild_funds.message_id)
  let used =
    only(
      frames: own,
      message_id: guild_own_bank_state.message_id,
      decode: guild_own_bank_state.decode,
    )
  assert used.bank_state.money_withdrawn_today == 0
  let #(news, _zed_have) =
    until(time:, game: zed, have: zed_have, message_id: guild_funds.message_id)
  let funds =
    only(
      frames: news,
      message_id: guild_funds.message_id,
      decode: guild_funds.decode,
    )
  assert #(funds.guild_id, funds.money, funds.influence, funds.war_coins)
    == #(created.guild_id, 1000, 0, 0)

  // The line is made a day old on the server's clock.
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let entry_id = day_old_line(time:, pool:)
  guild_bot.operate_rank(
    game: ab,
    realm_id: created.realm_id,
    guild_id: created.guild_id,
    operation: guild_operation.RequestBankLog,
    rank: 0,
    data: 1000,
    name: "",
  )
  let #(read, _ab_have) =
    until(time:, game: ab, have: ab_have, message_id: guild_log.message_id)
  let assert [log] =
    list.filter(read, fn(frame) { frame.message_id == guild_log.message_id })
    as "one log"
  // The client's reader of 0x489 (`0x140091140`): the realm, the guild, one bit for a bank's
  // log, the count, then each line: its id, its type in 17 bits (1000, money put in), 32 bytes
  // (the character, 8 unused, the amount) and its age in days.
  assert log.body
    == message_support.packed([
      #(14, created.realm_id),
      #(64, created.guild_id),
      #(1, 1),
      #(32, 1),
      #(64, entry_id),
      #(17, 1000),
      #(64, ab_id),
      #(64, 0),
      #(64, 1000),
      #(64, 0),
      // -1.0 as a 32-bit float.
      #(32, 0xbf800000),
    ])
  game_client.close(game: zed)
  game_client.close(game: ab)
  login_support.stop(started)
}

// Whole server: a purchase and a tab's name cross two real connections, the routes of 0x4B1 and 0x4B3, the guilds service and the store, which no layer below holds together
pub fn guild_bank_tab_bought_by_one_member_shows_for_the_other_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoInAGuild(started:, ab:, ab_have:, zed:, zed_have:, created:, ..) =
    two_in_a_guild(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(_) =
    pog.query("update \"character\".guild set influence = 200000")
    |> pog.execute(pool)
    as "the guild is given the influence a tab costs and more"

  guild_bot.operate_rank(
    game: ab,
    realm_id: created.realm_id,
    guild_id: created.guild_id,
    operation: guild_operation.UnlockPerk,
    rank: 0,
    data: 36,
    name: "",
  )
  // The sender's connection is read first (`game_wire_support.read_settled`, its first limit).
  let #(_, ab_have) =
    game_wire_support.read_settled(time:, game: ab, have: ab_have)
  let #(bought, zed_have) =
    until_result(
      time:,
      game: zed,
      have: zed_have,
      result: guild_result.BankTabBought,
    )
  let shown = [
    guild_funds.message_id,
    guild_bank_tab_count.message_id,
    guild_perk_unlocked.message_id,
    guild_result_notice.message_id,
  ]
  assert list.map(bought, fn(frame) { frame.message_id })
    |> list.filter(list.contains(shown, _))
    == shown
  let funds =
    only(
      frames: bought,
      message_id: guild_funds.message_id,
      decode: guild_funds.decode,
    )
  assert funds.influence == 100_000
  assert told(frames: bought, result: guild_result.BankTabBought).name
    == "Ab Cd"

  guild_bot.rename_tab(
    game: ab,
    realm_id: created.realm_id,
    guild_id: created.guild_id,
    tab: 0,
    name: "Herbs",
  )
  let #(_, _ab_have) =
    game_wire_support.read_settled(time:, game: ab, have: ab_have)
  let #(named, _zed_have) =
    until(
      time:,
      game: zed,
      have: zed_have,
      message_id: guild_bank_tab_names.message_id,
    )
  let names =
    only(
      frames: named,
      message_id: guild_bank_tab_names.message_id,
      decode: guild_bank_tab_names.decode,
    )
  assert #(names.name_1, names.name_2) == #("Herbs", "")
  game_client.close(game: zed)
  game_client.close(game: ab)
  login_support.stop(started)
}

// Whole server: a perk's activation crosses two real connections, the route of 0x4B2, the guilds service and the store, which no layer below holds together
pub fn guild_perk_activated_by_one_member_shows_for_the_other_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoInAGuild(started:, ab:, ab_have:, zed:, zed_have:, created:, ..) =
    two_in_a_guild(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(_) =
    pog.query("update \"character\".guild set influence = 500000")
    |> pog.execute(pool)
    as "the guild is given the influence a perk and its activation cost"
  let operate = fn(game, operation, data) {
    guild_bot.operate_rank(
      game:,
      realm_id: created.realm_id,
      guild_id: created.guild_id,
      operation:,
      rank: 0,
      data:,
      name: "",
    )
  }

  // GuildPerk row 10, the influence bonus, is bought.
  operate(ab, guild_operation.UnlockPerk, 10)
  // The sender's connection is read first (`game_wire_support.read_settled`, its first limit).
  let #(_, ab_have) =
    game_wire_support.read_settled(time:, game: ab, have: ab_have)
  let #(_, zed_have) =
    until(
      time:,
      game: zed,
      have: zed_have,
      message_id: guild_perk_unlocked.message_id,
    )
  // The member asks for the news list, which holds what happened so far.
  operate(zed, guild_operation.RequestEventLog, 0)
  let #(asked, zed_have) =
    until(time:, game: zed, have: zed_have, message_id: guild_log.message_id)
  let news =
    only(
      frames: asked,
      message_id: guild_log.message_id,
      decode: guild_log.decode,
    )
  assert news.bank_log == 0
  // The invite's join and the purchase, the newest first.
  assert list.map(news.entries, fn(entry) { entry.entry_type }) == [1, 3]

  guild_bot.activate_perk(
    game: ab,
    realm_id: created.realm_id,
    guild_id: created.guild_id,
    perk: 10,
  )
  let #(_, _ab_have) =
    game_wire_support.read_settled(time:, game: ab, have: ab_have)
  let #(activated, _zed_have) =
    until(
      time:,
      game: zed,
      have: zed_have,
      message_id: guild_log_line.message_id,
    )
  let perk =
    only(
      frames: activated,
      message_id: guild_perk_activated.message_id,
      decode: guild_perk_activated.decode,
    )
  // Seven days as the database's clock stamped the end, counted by the connection's clock,
  // which the driven time holds an hour ahead.
  assert perk.perk_id == 10
  let assert Ok(days) =
    float32.bits(number: perk.days_left) |> result.try(float32.value)
  assert days >. 6.9 && days <=. 7.0
  let line =
    only(
      frames: activated,
      message_id: guild_log_line.message_id,
      decode: guild_log_line.decode,
    )
  // Type 2, a perk activated, whose first 32 bits are the perk.
  assert line.entry.entry_type == 2
  let assert <<10:32-little, _:bits>> = line.entry.data
  game_client.close(game: zed)
  game_client.close(game: ab)
  login_support.stop(started)
}

/// Item2 1139, which may be traded.
const tradable = 1139

/// Every right and no limit on each tab (`0x140699e60`).
const all_tabs = 0x1F7DF7DF

// Whole server: one member puts an item into a bank tab and another takes it out over two real connections, with the tab's content, the item's news and the tab's log, which holds the four new messages' routing, both connections, the guilds service, the store and the client's layouts together as no layer below does
pub fn guild_bank_item_goes_from_one_player_to_the_other_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let item = 900_001
  let pile = 900_002
  let TwoInAGuild(
    started:,
    ab:,
    ab_id:,
    ab_have:,
    zed:,
    zed_id:,
    zed_have:,
    created:,
    banker_unit:,
    zed_seen:,
    ..,
  ) =
    two_prepared(time:, prepare: fn(pool, ab_id, zed_id) {
      exile(pool:, character: zed_id)
      character_support.move_to(
        pool:,
        character_id: zed_id,
        world_id: 51,
        world_zone_id: 2546,
        position: beside,
      )
      let assert Ok(_) =
        pog.query(
          "insert into character_item (item_guid, character_id, item2_id, location, bag_index, stack_count, charges) overriding system value values ($1, $2, $3, 1, 15, 1, 0)",
        )
        |> pog.parameter(pog.int(item))
        |> pog.parameter(pog.int(ab_id))
        |> pog.parameter(pog.int(tradable))
        |> pog.execute(pool)
        as "the founder carries an item"
      let assert Ok(_) =
        pog.query(
          "insert into character_item (item_guid, character_id, item2_id, location, bag_index, stack_count, charges) overriding system value values ($1, $2, 20791, 1, 14, 5, 0)",
        )
        |> pog.parameter(pog.int(pile))
        |> pog.parameter(pog.int(ab_id))
        |> pog.execute(pool)
        as "and a stack"
      Nil
    })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(_) =
    pog.query("update \"character\".guild set influence = 200000")
    |> pog.execute(pool)
    as "the guild is given the influence a tab costs and more"
  let asks = fn(game, operation, rank, data) {
    guild_bot.operate_rank(
      game:,
      realm_id: created.realm_id,
      guild_id: created.guild_id,
      operation:,
      rank:,
      data:,
      name: "",
    )
  }
  asks(ab, guild_operation.SetBankTabRights, 9, all_tabs)
  let #(_, ab_have) =
    game_wire_support.read_settled(time:, game: ab, have: ab_have)
  let #(_, zed_have) =
    until(time:, game: zed, have: zed_have, message_id: guild_ranks.message_id)
  asks(ab, guild_operation.UnlockPerk, 0, 36)
  let bought = fn(game, have) {
    until_result(time:, game:, have:, result: guild_result.BankTabBought)
  }
  let #(_, ab_have) = bought(ab, ab_have)
  let #(_, zed_have) = bought(zed, zed_have)

  let assert Ok(zeds_banker) =
    list.find(game_client.creatures_created_in(frames: zed_seen), fn(unit) {
      unit.creature_id == banker
    })
    as "the second member sees the banker"
  game_client.click(game: ab, unit_id: banker_unit, kind: 72)
  game_client.click(game: zed, unit_id: zeds_banker.unit_id, kind: 72)
  let opened = fn(game, have) {
    guild_bot.open_tab(
      game:,
      realm_id: created.realm_id,
      guild_id: created.guild_id,
      location: 100,
    )
    let #(frames, have) =
      until(time:, game:, have:, message_id: guild_bank_tab.message_id)
    let assert [tab] = game_client.bank_tabs_in(frames:) as "one tab"
    assert #(tab.location, tab.items) == #(100, [])
    have
  }
  let ab_have = opened(ab, ab_have)
  let zed_have = opened(zed, zed_have)

  let move = fn(game, move) { guild_bot.move_bag_item(game:, move:) }
  let carried = ItemPlace(location: 1, bag_index: 15)
  let banked = ItemPlace(location: 100, bag_index: 0)
  let message =
    GuildBankBagMove(
      realm_id: created.realm_id,
      guild_id: created.guild_id,
      bank_item_guid: 0,
      bag_item_guid: item,
      item_id: 0,
      destination: banked,
      source: carried,
      any_free_slot: 0,
      count: 1,
    )
  move(ab, message)
  let added = fn(game, have) {
    let #(frames, have) =
      until(time:, game:, have:, message_id: guild_bank_item_added.message_id)
    let assert [added] = game_client.bank_items_added_in(frames:) as "one item"
    assert #(
        added.item.item_guid,
        added.item.item_id,
        added.item.location,
        added.item.bag_index,
      )
      == #(item, tradable, 100, 0)
    #(frames, have)
  }
  let #(own, ab_have) = added(ab, ab_have)
  assert list.any(own, fn(frame) { frame.message_id == item_removed.message_id })
    as "the founder's bag loses the item"
  let #(_, zed_have) = added(zed, zed_have)

  move(
    zed,
    GuildBankBagMove(
      ..message,
      bank_item_guid: item,
      bag_item_guid: 0,
      item_id: tradable,
      destination: ItemPlace(location: 1, bag_index: 0),
      source: banked,
      any_free_slot: 1,
    ),
  )
  let removed = fn(game, have) {
    let #(frames, have) =
      until(time:, game:, have:, message_id: guild_bank_item_removed.message_id)
    let assert [removed] = game_client.bank_items_removed_in(frames:)
      as "one item"
    assert removed.item_guid == item
    #(frames, have)
  }
  let #(_, zed_have) = removed(zed, zed_have)
  let #(_, ab_have) = removed(ab, ab_have)
  assert counted_rows(
      pool,
      "select count(*)::bigint from character_item where item_guid = 900001 and character_id = "
        <> int.to_string(zed_id),
    )
    == 1

  asks(ab, guild_operation.RequestBankLog, 0, 100_000)
  let #(read, ab_have) =
    until(time:, game: ab, have: ab_have, message_id: guild_log.message_id)
  let log =
    only(
      frames: read,
      message_id: guild_log.message_id,
      decode: guild_log.decode,
    )
  assert list.map(log.entries, fn(entry) {
      let assert <<
        character:little-size(64),
        item2:little-size(64),
        count:little-size(32),
        _:bits,
      >> = entry.data
        as "the entry's 32 bytes"
      #(entry.entry_type, character, item2, count)
    })
    == [#(100_001, zed_id, tradable, 1), #(100_000, ab_id, tradable, 1)]

  // A part of a stack taken lowers the count both clients show.
  move(
    ab,
    GuildBankBagMove(
      ..message,
      bag_item_guid: pile,
      source: ItemPlace(location: 1, bag_index: 14),
      destination: ItemPlace(location: 100, bag_index: 1),
      count: 0,
    ),
  )
  let banked_pile = fn(game, have) {
    until(time:, game:, have:, message_id: guild_bank_item_added.message_id).1
  }
  let ab_have = banked_pile(ab, ab_have)
  let zed_have = banked_pile(zed, zed_have)
  move(
    zed,
    GuildBankBagMove(
      ..message,
      bank_item_guid: pile,
      bag_item_guid: 0,
      destination: ItemPlace(location: 1, bag_index: 0),
      source: ItemPlace(location: 100, bag_index: 1),
      any_free_slot: 1,
      count: 2,
    ),
  )
  list.each([#(zed, zed_have), #(ab, ab_have)], fn(player) {
    let #(frames, _) =
      until(
        time:,
        game: player.0,
        have: player.1,
        message_id: guild_bank_item_count.message_id,
      )
    let assert [counted] = game_client.bank_item_counts_in(frames:)
      as "one count"
    assert #(counted.item_guid, counted.count) == #(pile, 3)
  })
  game_client.close(game: zed)
  game_client.close(game: ab)
  login_support.stop(started)
}

fn counted_rows(pool: pog.Connection, query: String) -> Int {
  let assert Ok(pog.Returned(rows: [number], ..)) =
    pog.query(query)
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as { "one number is read by " <> query }
  number
}

/// Makes the one line of a bank log a day old on the server's clock, and gives its id.
fn day_old_line(time time: Time, pool pool: pog.Connection) -> Int {
  let now_unix_ms = step.unix_milliseconds(driven_time.now(time:))
  let assert Ok(pog.Returned(rows: [entry_id], ..)) =
    pog.query(
      "update guild_bank_log set at = to_timestamp($1::bigint / 1000.0) - interval '1 day' returning entry_id",
    )
    |> pog.parameter(pog.int(now_unix_ms))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the one line of the log"
  entry_id
}

/// A weapon of Item2 13176 the founder carries, broken, so that a repair of all has a cost.
const worn_weapon = 900_010

// Whole server: a guild's repair and its tax cross a real connection, the route of 0x14C, the guilds service and the store, and reach the client as the bank's new sum and the repair log. No kill drops money yet, so the take of the looted money is asked of the running store and told to the running service, which is what the character's rule does (`guild_tax_rule_test`)
pub fn guild_repair_and_tax_reach_the_bank_and_its_log_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  // The banker sells too, so that it repairs: every vendor unit does (`0x14050ce90`).
  let started =
    game_wire_support.start_with_world_data_over(
      folder:,
      content: character_tables.content_tables(),
      time:,
      adjusted: fn(settings) {
        let adjusted =
          game_wire_support.game_adjusted(
            tables: character_tables.shared(),
            tutorial: False,
            numbers: function.identity,
            game: function.identity,
          )(settings)
        server.Settings(
          ..adjusted,
          game: server.Served(..adjusted.game, settings: fn() {
            connection_state.Settings(
              ..adjusted.game.settings(),
              vendors: vendor_support.stocking(creature_ids: [banker]),
            )
          }),
        )
      },
    )
  let TwoInAGuild(
    started:,
    ab:,
    ab_id:,
    ab_have:,
    zed:,
    created:,
    banker_unit:,
    ..,
  ) =
    two_on(started:, time:, prepare: fn(pool, ab_id, _) {
      let assert Ok(_) =
        pog.query(
          "insert into character_item (item_guid, character_id, item2_id, location, bag_index,
           stack_count, random_stats, charges, item_flags, durability_lost)
           overriding system value values ($1, $2, 13176, 1, 0, 1, 0, 0, 0, 25)",
        )
        |> pog.parameter(pog.int(worn_weapon))
        |> pog.parameter(pog.int(ab_id))
        |> pog.execute(pool)
        as "the founder carries a broken weapon"
      Nil
    })
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(_) =
    pog.query("update \"character\".guild set bank_money = 5000")
    |> pog.execute(pool)
    as "the bank holds money"

  let #(_window, ab_have) =
    item_bot.open_vendor(game: ab, have: ab_have, unit_id: banker_unit)
  game_client.send_encoded(
    game: ab,
    message_id: vendor_repair.message_id,
    encoded: vendor_repair.encode(VendorRepair(
      item_guid: 0,
      guild_id: created.guild_id,
      limit: 1_000_000,
    )),
  )
  let #(paid, ab_have) =
    until(
      time:,
      game: ab,
      have: ab_have,
      message_id: vendor_repair_done.message_id,
    )
  let money = counted_rows(pool, "select bank_money from \"character\".guild")
  let cost = 5000 - money
  assert cost > 0 as "the bank paid"
  let funds =
    only(
      frames: paid,
      message_id: guild_funds.message_id,
      decode: guild_funds.decode,
    )
  assert funds.money == money
  assert counted_rows(
      pool,
      "select durability_lost::bigint from character_item where item_guid = "
        <> int.to_string(worn_weapon),
    )
    == 0

  // The repair log: asked and written under type 2000, with the member and the amount
  // (`0x14057f020`, `0x14057acf0`), in the layout of the money's lines (`0x140091140`).
  let entry_id = day_old_line(time:, pool:)
  guild_bot.operate_rank(
    game: ab,
    realm_id: created.realm_id,
    guild_id: created.guild_id,
    operation: guild_operation.RequestBankLog,
    rank: 0,
    data: 2000,
    name: "",
  )
  let #(read, ab_have) =
    until(time:, game: ab, have: ab_have, message_id: guild_log.message_id)
  let assert [log] =
    list.filter(read, fn(frame) { frame.message_id == guild_log.message_id })
    as "one log"
  assert log.body
    == message_support.packed([
      #(14, created.realm_id),
      #(64, created.guild_id),
      #(1, 1),
      #(32, 1),
      #(64, entry_id),
      #(17, 2000),
      #(64, ab_id),
      #(64, 0),
      #(64, cost),
      #(64, 0),
      // -1.0 as a 32-bit float.
      #(32, 0xbf800000),
    ])

  // The tax is turned on, and 1,000 credits are looted.
  guild_bot.operate_rank(
    game: ab,
    realm_id: created.realm_id,
    guild_id: created.guild_id,
    operation: guild_operation.SetFlags,
    rank: 0,
    data: 1,
    name: "",
  )
  let #(flagged, ab_have) =
    until(time:, game: ab, have: ab_have, message_id: guild_flags.message_id)
  let flags =
    only(
      frames: flagged,
      message_id: guild_flags.message_id,
      decode: guild_flags.decode,
    )
  assert #(flags.guild_id, flags.flags) == #(created.guild_id, 1)
  looted(started:, pool:, character: ab_id, guild: created.guild_id, sum: 1000)
  driven_time.advance(time, ms: 10_000)
  let #(taxed, _ab_have) =
    until(time:, game: ab, have: ab_have, message_id: guild_funds.message_id)
  let funds =
    only(
      frames: taxed,
      message_id: guild_funds.message_id,
      decode: guild_funds.decode,
    )
  assert funds.money == money + 50
  game_client.close(game: zed)
  game_client.close(game: ab)
  login_support.stop(started)
}

/// What a take of `sum` looted credits of the character asks of the store, and then tells the
/// guilds service of the tax it paid.
fn looted(
  started started: login_support.Started,
  pool pool: pog.Connection,
  character character: Int,
  guild guild: Int,
  sum sum: Int,
) -> Nil {
  let held =
    counted_rows(
      pool,
      "select amount from character_currency where currency_type_id = 1 and character_id = "
        <> int.to_string(character),
    )
  let assert Ok(epoch) =
    store.session_epoch(counted_rows(
      pool,
      "select session_epoch::bigint from character where character_id = "
        <> int.to_string(character),
    ))
    as "the character is logged in"
  let account =
    AccountId(counted_rows(
      pool,
      "select account_id::bigint from character where character_id = "
        <> int.to_string(character),
    ))
  let take =
    store.Items(store.TakeTaxedCredits(
      account_id: account,
      character_id: store.character_id(character),
      session_epoch: epoch,
      held:,
      after: held + sum,
      guild: GuildId(guild),
    ))
  let #(_, answer) =
    ask_support.ask_and_wait(send: fn(reply) {
      worker.ask(
        started.settings.store,
        take,
        account_store_support.ask_deadline(),
        reply,
      )
    })
  assert answer
    == store.ForItems(store.CurrencySet(amount: held + sum - sum / 20))
  let assert Ok(_) =
    service.send_by_name(
      name: started.settings.guilds,
      message: TellCall(message: guilds_rule.FromCharacter(
        connection: ConnectionId(1),
        character: store.character_id(character),
        command: guilds_rule.TaxPaid(GuildId(guild)),
      )),
    )
    as "the guilds service is running"
  Nil
}

/// A banner: background 4, foreground 5 and scan lines 6 (GuildStandardPart types 3, 4 and 5),
/// with the colour 2 (DyeColorRamp).
fn a_banner() -> GuildStandard {
  let part = fn(part_id) {
    GuildStandardPart(part_id:, color_1: 2, color_2: 2, color_3: 2)
  }
  GuildStandard(
    background_icon: part(4),
    foreground_icon: part(5),
    scan_lines: part(6),
  )
}

/// Whether some 0x933 among the frames draws the holomark on the unit: the model that holds the
/// marks (ItemDisplay 5411 in slot 56) and background part 4's display 2634 in slot 54.
fn wears_the_banner(frames: List(Frame), unit_id: Int) -> Bool {
  bot_frames.decoded(
    frames,
    unit_item_visuals_changed.message_id,
    unit_item_visuals_changed.decode,
  )
  |> list.any(fn(changed) {
    changed.unit_id == unit_id && holds_the_banner(changed.item_visuals)
  })
}

fn holds_the_banner(visuals: List(ItemVisual)) -> Bool {
  let shows = fn(slot, display_id) {
    list.any(visuals, fn(visual) {
      visual.slot == slot && visual.display_id == display_id
    })
  }
  shows(56, 5411) && shows(54, 2634)
}

/// Each player named `name` the frames create.
fn created_as(
  frames: List(Frame),
  name: String,
) -> List(unit_create_player.UnitCreatePlayer) {
  list.filter_map(frames, fn(frame) {
    case
      frame.message_id == unit_create_player.message_id,
      unit_create_player.decode(frame.body)
    {
      True, Ok(created) if created.name == name -> Ok(created)
      _, _ -> Error(Nil)
    }
  })
}

/// Whether the frames show the player named `name` with the holomark's model and background, in
/// its 0x262 or in a 0x933.
fn still_marked(frames: List(Frame), name: String) -> Bool {
  list.any(created_as(frames, name), fn(created) {
    holds_the_banner(created.tail.item_visuals)
    || wears_the_banner(frames, created.unit_id)
  })
}

/// The unit of the player named `name` that the frames create.
fn unit_named(frames: List(Frame), name: String) -> Int {
  let assert [created, ..] = created_as(frames, name)
    as "the player is in sight"
  created.unit_id
}

// Whole server: the change passes the socket, the connection, the character, the guilds service, the store, then each member's character, unit and map to both clients, which no layer below holds together
pub fn guild_banner_changed_by_one_member_shows_for_the_other_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoInAGuild(
    started:,
    ab:,
    ab_have:,
    zed:,
    zed_id:,
    zed_have:,
    created:,
    zed_seen:,
    ..,
  ) =
    two_prepared(time:, prepare: fn(pool, _, zed_id) {
      character_support.move_to(
        pool:,
        character_id: zed_id,
        world_id: 51,
        world_zone_id: 2546,
        position: beside,
      )
    })
  let ab_unit = unit_named(zed_seen, "Ab Cd")
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(_) =
    pog.query("update \"character\".guild set influence = 100")
    |> pog.execute(pool)
    as "the guild holds the 100 a change costs (GameFormula 945)"

  game_client.send_encoded(
    game: ab,
    message_id: guild_standard_change.message_id,
    encoded: guild_standard_change.encode(GuildStandardChange(
      realm_id: created.realm_id,
      guild_id: created.guild_id,
      standard: a_banner(),
    )),
  )
  let told = fn(frames) {
    bot_frames.decoded(
      frames,
      guild_standard_changed.message_id,
      guild_standard_changed.decode,
    )
    |> list.map(fn(changed) { #(changed.guild_id, changed.standard) })
  }
  // The sender first.
  let #(mine, _) =
    until(
      time:,
      game: ab,
      have: ab_have,
      message_id: guild_standard_changed.message_id,
    )
  assert told(mine) == [#(created.guild_id, a_banner())]
  let #(theirs, zed_have) =
    await_settled(
      time:,
      game: zed,
      have: zed_have,
      what: "the other member's 0x4d0 and the changer's holomark",
      found: fn(frames) {
        told(frames) != [] && wears_the_banner(frames, ab_unit)
      },
    )
  assert told(theirs) == [#(created.guild_id, a_banner())]
  assert counted_rows(pool, "select influence::bigint from \"character\".guild")
    == 0
    as "the change cost 100"

  // A relog: the standing carries the banner, and the changer's unit wears it.
  let #(again, zed_have) =
    game_client.camp_and_play(game: zed, have: zed_have, character_id: zed_id)
  driven_time.advance(time, ms: 1)
  let #(listed, _) =
    await_settled(
      time:,
      game: zed,
      have: zed_have,
      what: "the guild list and the holomarks after a relog",
      found: fn(frames) {
        let frames = list.append(again, frames)
        list.any(frames, fn(frame) { frame.message_id == guild_list.message_id })
        && still_marked(frames, "Ab Cd")
      },
    )
  let assert [listing] =
    bot_frames.decoded(
      list.append(again, listed),
      guild_list.message_id,
      guild_list.decode,
    )
    as "one list of guilds"
  assert list.map(listing.guilds, fn(guild) { guild.standard }) == [a_banner()]
}
