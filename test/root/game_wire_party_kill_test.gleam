//// A party's kill on the whole server: two players in a group, one kills a creature with one
//// strike, and both clients are told the tag with their group, their experience and their
//// quest count. Expected values come from these places.
//// - `opcode.0x93e`: the tagger's unit and group id; a tag that names the player's group counts
////   as the player's own (`0x140661360`).
//// - `opcode.0x1ac`: the source kind 2 is a creature's kill (`CombatFloater.CodeEnumExpReason`).
//// - The test plants objective 9658 of quest 6296 as five kills of Creature2 73464, the
////   Virtual Battle Beast.
//// - The strike is as in `game_wire_tag_test`: the striker has not told the map its terrain is
////   loaded, so the creature notices nobody before the strike.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/fight_bot
import bots/game_client
import bots/group_bot
import genesis_prime/data/message/experience_gained
import genesis_prime/data/message/group_invited
import genesis_prime/data/message/group_join
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/creature/creature_spawn
import gleam/list
import pog
import shared/creature/spawn_support
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{
  TwoEntered, beast_place, press_and_fire, read_settled,
  two_players_enter_seeded, without_paralytic_surges_recharge, world_with_spawns,
}
import support/login_support
import support/planted_table
import tools/owned_test

/// Gives the character quest 6296 with its first objective at 0.
fn holding_the_quest(
  started started: login_support.Started,
  character_id character_id: Int,
) -> Nil {
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(_) =
    pog.query(
      "insert into character_quest (character_id, quest_id, state, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, 6296, 1, 0, true, 2, '{0,4,0}', 0, '{0,0,0}', '{0,0,0,0,0,0}', '{}', '{}')",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.execute(pool)
    as "the character holds quest 6296"
  Nil
}

/// The source kinds of the 0x1ac frames, in order.
fn gain_kinds(frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(
    frames,
    experience_gained.message_id,
    experience_gained.decode,
  )
  |> list.map(fn(gain) { gain.source_kind })
}

/// How many 0x361 quest progress frames are among `frames`.
fn quest_counts(frames: List(Frame)) -> Int {
  list.count(frames, fn(frame) { frame.message_id == 0x0361 })
}

// Whole server: a party shares a kill, a new order across the creature, the map and two connections that no layer below holds together
pub fn a_party_shares_a_kill_on_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changes(edits: [
    without_paralytic_surges_recharge,
    #("QuestObjective", 9658, [
      #("type", planted_table.Integer(2)),
      #("data", planted_table.Integer(73_464)),
      #("count", planted_table.Integer(5)),
    ]),
  ])
  let place = beast_place(x: 1.5, z: 0.5)
  let beast =
    creature_spawn.Spawn(
      ..spawn_support.beast_without_deflect_at(number: 1, place:),
      health: 1,
    )
  let time = driven_time.new()
  let world = world_with_spawns(spawns: [beast], tables:, time:)
  let TwoEntered(
    started:,
    first:,
    second:,
    first_burst:,
    first_have:,
    second_have:,
    ..,
  ) =
    two_players_enter_seeded(started: world, seed: fn(a, b) {
      holding_the_quest(started: world, character_id: a)
      holding_the_quest(started: world, character_id: b)
    })
  let first_unit =
    game_client.unit_create_player_in(frames: first_burst).unit_id
  group_bot.invite(game: first, name: "ann qu", realm_name: "")
  let #(invite, second_have) =
    group_bot.await(
      game: second,
      have: second_have,
      message_id: group_invited.message_id,
      decode: group_invited.decode,
    )
  group_bot.accept(game: second, invite_id: invite.invite_id)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  let #(grouping, first_have) =
    read_settled(time:, game: first, have: first_have)
  let assert [joined] =
    bot_frames.decoded(grouping, group_join.message_id, group_join.decode)
    as "the first player is told it is in a group"
  let group_id = joined.group.group_id

  game_client.face(
    game: first,
    yaw: game_client.yaw_toward(from: #(1.5, 3.5), target: #(1.5, 0.5)),
    clock: 100,
  )
  let #(struck, first_have) =
    press_and_fire(
      time:,
      game: first,
      have: first_have,
      bag_index: 2,
      cast_ms: fight_bot.paralytic_surge_cast_ms,
      cast_id: 1,
    )
  let #(after, _) = read_settled(time:, game: first, have: first_have)
  let #(theirs, _) = read_settled(time:, game: second, have: second_have)
  let mine = list.append(struck, after)
  list.each([#(mine, "the striker"), #(theirs, "the member")], fn(one) {
    let #(frames, who) = one
    let assert [#(_, tagger, tagged_group)] = game_client.tags_in(frames:)
      as { who <> " is told one tag" }
    assert #(tagger, tagged_group) == #(first_unit, group_id)
      as { who <> " is told the striker tagged it for their group" }
    assert gain_kinds(frames) == [2] as { who <> " is paid the kill once" }
    assert quest_counts(frames) == 1 as { who <> " counts the kill once" }
  })
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
}
