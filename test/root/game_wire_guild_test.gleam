//// A guild on the real tree, over real sockets, between two bots in the world: the content
//// load's registrar, the database, each connection and character, the guilds service and the
//// routes between them. Expected values come from these places.
//// - `opcode.0x7ea`: kind 70 is the guild registrar, whose window the founding (0x481) needs.
//// - `opcode.0x4c9` with `GuildResult`: YouCreated, InviteSent, YouJoined, InviteAccepted,
////   KickedYou and KickedMember, the lines `UI/GuildAlerts/GuildAlerts.lua` shows.
//// - `opcode.0x497`: the guilds of the character at its entry.
//// - GameFormula 1044 and 764: the level and the cost of a founding.

import bots/bot_frames
import bots/game_client.{type Game}
import bots/guild_bot
import genesis_prime/data/message/guild_invite
import genesis_prime/data/message/guild_joined
import genesis_prime/data/message/guild_list
import genesis_prime/data/message/guild_operation
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/guild_result_notice.{type GuildResultNotice}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import pog
import support/character_support
import support/character_tables
import support/driven_time.{type Time}
import support/game_wire_support.{await_settled, new_player_at_level, send_play}
import support/login_support
import tools/owned_test

/// The guild registrar, Creature2 31736 (`activationFlags` 0x100).
const registrar = 31_736

/// The world database's spawn 18891 of the registrar (`test/fixture/world_data_registrar`).
const folder = "test/fixture/world_data_registrar"

/// Within the registrar's reach of it.
const beside = #(4203.257, -814.6255, -2465.274)

/// Makes the character an Exile with the credits a guild costs: the registrar is of faction
/// 171, and the support's Dominion character is hostile to it.
fn exile(pool pool: pog.Connection, character character: Int) -> Nil {
  list.each(
    [
      "update character set faction_id = 167, race_id = 1 where character_id = $1",
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, 100000) on conflict (character_id, currency_type_id) do update set amount = excluded.amount",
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
  let assert Ok(notice) =
    bot_frames.decoded(
      frames,
      guild_result_notice.message_id,
      guild_result_notice.decode,
    )
    |> list.find(fn(notice) { notice.result == result })
    as "the result is told"
  notice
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

// Whole server: two bots found a guild at the content load's registrar, invite, accept, kick and relog over real sockets, which holds the client's frames, the routing, the connections, the guilds service and the store together as no layer below does
pub fn whole_server_guild_bots_create_invite_kick_and_relog_test() -> Nil {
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
  exile(pool:, character: zed_id)
  character_support.move_to(
    pool:,
    character_id: ab_id,
    world_id: 51,
    world_zone_id: 2546,
    position: beside,
  )
  let #(seen, ab_have) = entered(time:, game: ab, character: ab_id)
  let assert Ok(unit) =
    list.find(game_client.creatures_created_in(frames: seen), fn(unit) {
      unit.creature_id == registrar
    })
    as "the registrar is in sight"
  let #(_, zed_have) = entered(time:, game: zed, character: zed_id)

  game_client.click(game: ab, unit_id: unit.unit_id, kind: 70)
  guild_bot.found(game: ab, unit_id: unit.unit_id, name: "Iron Oak")
  let #(founded, ab_have) =
    until(
      time:,
      game: ab,
      have: ab_have,
      message_id: guild_result_notice.message_id,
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
    until(
      time:,
      game: ab,
      have: ab_have,
      message_id: guild_result_notice.message_id,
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
    until(
      time:,
      game: ab,
      have: ab_have,
      message_id: guild_result_notice.message_id,
    )
  assert told(frames: news, result: guild_result.InviteAccepted).name
    == "Zed Qu"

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
  let #(again, _) =
    until(time:, game: zed, have: zed_have, message_id: guild_list.message_id)
  assert listed(frames: again) == [] as "the kicked member relogs in no guild"
  let #(_, ab_have) =
    game_client.camp_and_play(game: ab, have: ab_have, character_id: ab_id)
  driven_time.advance(time, ms: 1)
  let #(again, _) =
    until(time:, game: ab, have: ab_have, message_id: guild_list.message_id)
  assert listed(frames: again) == [#("Iron Oak", 1)]
  game_client.close(game: zed)
  game_client.close(game: ab)
  login_support.stop(started)
}
