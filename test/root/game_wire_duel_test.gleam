//// A challenge to a duel on the real tree, over real sockets, between three bots in one
//// place: the cipher, the 0x038C wrapper, each connection and unit and the map between
//// them. Expected values come from these places.
//// - `opcode.0xec`, `opcode.0xe9`: the client's challenge and its no, both without a body;
////   the opponent is the target its last 0x185 named (`opcode.0x185`).
//// - `0x1403ddec0`: 0x896 asks the opponent, holds the challenger waiting, and any other
////   client prints a line with both names.
//// - `0x1403de240`: 0x894 ends it, 4 for declined, for the two.
//// - `opcode.0xf2`: the client's first terrain report, from which it has a unit of its own.
//// - `opcode.0xe8`, `opcode.0x893`, `opcode.0x895`, `opcode.0xea`: the yes, the countdown of
////   GameFormula 896's 5000 ms, the start and the give-up, which 0x894 answers with 2.
//// - `opcode.0x170`, `opcode.0xfe`: the wish to ignore duel requests, 1 bit, which the client
////   reads back from bit 3 of its flags word; `enum.DuelFailure`: 0xEB with 15 tells the asker
////   the target takes no requests.
//// - `opcode.0x114`: the warning of a player who left the circle, GameFormula 953's 10000 ms,
////   after which 0x894 ends the duel with 1.
//// - `opcode.0x8bd`, `0x1403b4560.in_duel`: each of the two is told value 1 for both before
////   0x895 and the true flags, 0 for a player who has not turned PvP on, after 0x894.
//// - Gamma Rays (Spell4 29874, the Medic's second level-1 ability, bag index 1): one damage in
////   an area of 25 m and 180 degrees ahead of the caster, two targets, nearest first.
//// - Spell4Base 19102 (Spell4 32893, an Esper's level-1 ability): one damage in an area of
////   30 m all round the caster, five targets, at no cost, so it can be pressed to the end.
//// - `opcode.0x7f4`, `0x1400946c0`: a damage description with its killed bit; `opcode.0x92f`,
////   `opcode.0x937`: a player's health to it and to who sees it. 0x894 ends a duel a blow
////   ended with reason 0.

import bots/bot_frames
import bots/game_client
import bots/sitting_bot
import genesis_prime/data/message/duel_challenged.{DuelChallenged}
import genesis_prime/data/message/duel_countdown.{DuelCountdown}
import genesis_prime/data/message/duel_end_reason
import genesis_prime/data/message/duel_ended.{DuelEnded}
import genesis_prime/data/message/duel_left_area.{DuelLeftArea}
import genesis_prime/data/message/duel_started.{DuelStarted}
import genesis_prime/data/message/spell_effect_result
import genesis_prime/data/message/spell_go
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import support/character_tables
import support/driven_time
import support/fixture_tables
import support/game_connection_support as connection_support
import support/game_wire_support.{
  type TwoEntered, TwoEntered, beast_place, new_player, plays, read_settled,
  two_players_enter, two_players_enter_saved_each, walk_to, world_with_beasts,
}
import support/login_support
import support/message_support
import support/planted_table
import tools/owned_test

/// The zone the tests' characters are saved in.
const saved_zone = 1100

// Whole server: the challenge crosses a connection, its unit, the map and two other units to three sockets, which holds the routing of 0xEC and 0xE9 and the frames together as no layer below does
pub fn a_player_asks_and_another_declines_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(
    started:,
    first:,
    second:,
    first_burst:,
    seen_second:,
    first_have:,
    second_have:,
    ..,
  ) = two_players_enter(login_support.start(time:), first_class: 4, level: 1)
  let #(third, third_id) =
    new_player(started:, number: 3, character_name: "Cy Lo")
  let third_have = plays(game: third, character_id: third_id)
  let one = game_client.unit_create_player_in(frames: first_burst).unit_id
  let two = game_client.unit_create_player_in(frames: [seen_second]).unit_id

  sitting_bot.report_terrain(game: second, world_zone_id: saved_zone)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  sitting_bot.report_terrain(game: third, world_zone_id: saved_zone)
  let #(_, third_have) = read_settled(time:, game: third, have: third_have)
  sitting_bot.report_terrain(game: first, world_zone_id: saved_zone)
  game_client.set_target(game: first, unit_id: two)
  game_client.send_world(game: first, message_id: 0x00EC, body: <<>>)

  let challenges = bot_frames.decoded(
    _,
    duel_challenged.message_id,
    duel_challenged.decode,
  )
  let line = [DuelChallenged(challenger_unit_id: one, opponent_unit_id: two)]
  let #(frames, first_have) = read_settled(time:, game: first, have: first_have)
  assert challenges(frames) == line as "the challenger waits"
  let #(frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert challenges(frames) == line as "the opponent is asked"
  let #(frames, third_have) = read_settled(time:, game: third, have: third_have)
  assert challenges(frames) == line as "a third player reads the line"

  game_client.send_world(game: second, message_id: 0x00E9, body: <<>>)
  let endings = bot_frames.decoded(_, duel_ended.message_id, duel_ended.decode)
  let declined = [
    DuelEnded(
      winner_unit_id: one,
      loser_unit_id: two,
      reason: duel_end_reason.Declined,
    ),
  ]
  let #(frames, _) = read_settled(time:, game: second, have: second_have)
  assert endings(frames) == declined
  let #(frames, _) = read_settled(time:, game: first, have: first_have)
  assert endings(frames) == declined
  let #(frames, _) = read_settled(time:, game: third, have: third_have)
  assert endings(frames) == [] as "the result is the two players' alone"

  game_client.close(game: third)
  game_client.close(game: second)
  game_client.close(game: first)
  login_support.stop(started)
}

// Whole server: the yes and the give-up cross their routes, the map's countdown runs on the server's clock and the start and the result reach both sockets
pub fn two_players_agree_to_a_duel_and_one_gives_up_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(
    started:,
    first:,
    second:,
    first_burst:,
    seen_second:,
    first_have:,
    second_have:,
    ..,
  ) = two_players_enter(login_support.start(time:), first_class: 4, level: 1)
  let one = game_client.unit_create_player_in(frames: first_burst).unit_id
  let two = game_client.unit_create_player_in(frames: [seen_second]).unit_id

  sitting_bot.report_terrain(game: second, world_zone_id: saved_zone)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  sitting_bot.report_terrain(game: first, world_zone_id: saved_zone)
  game_client.set_target(game: first, unit_id: two)
  game_client.send_world(game: first, message_id: 0x00EC, body: <<>>)
  let #(_, first_have) = read_settled(time:, game: first, have: first_have)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)

  game_client.send_world(game: second, message_id: 0x00E8, body: <<>>)
  let countdowns = bot_frames.decoded(
    _,
    duel_countdown.message_id,
    duel_countdown.decode,
  )
  let counting = [DuelCountdown(challenger_unit_id: one, opponent_unit_id: two)]
  let #(frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert countdowns(frames) == counting
  let #(frames, first_have) = read_settled(time:, game: first, have: first_have)
  assert countdowns(frames) == counting

  driven_time.advance(time:, ms: 5000)
  let starts = bot_frames.decoded(
    _,
    duel_started.message_id,
    duel_started.decode,
  )
  let running = [DuelStarted(challenger_unit_id: one, opponent_unit_id: two)]
  let #(frames, first_have) = read_settled(time:, game: first, have: first_have)
  assert starts(frames) == running
  let #(frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert starts(frames) == running

  game_client.send_world(game: first, message_id: 0x00EA, body: <<>>)
  let endings = bot_frames.decoded(_, duel_ended.message_id, duel_ended.decode)
  let gave_up = [
    DuelEnded(
      winner_unit_id: two,
      loser_unit_id: one,
      reason: duel_end_reason.Forfeit,
    ),
  ]
  let #(frames, _) = read_settled(time:, game: first, have: first_have)
  assert endings(frames) == gave_up
  let #(frames, _) = read_settled(time:, game: second, have: second_have)
  assert endings(frames) == gave_up

  game_client.close(game: second)
  game_client.close(game: first)
  login_support.stop(started)
}

// Whole server: a client's move crosses its connection and unit to the map, whose timer runs on the server's clock, and the warning, the result and the flag's 0x262 reach the sockets
pub fn a_duellist_walks_out_of_the_circle_and_loses_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(
    started:,
    first:,
    second:,
    first_burst:,
    seen_second:,
    first_have:,
    second_have:,
    ..,
  ) = two_players_enter(login_support.start(time:), first_class: 4, level: 1)
  let one = game_client.unit_create_player_in(frames: first_burst).unit_id
  let two = game_client.unit_create_player_in(frames: [seen_second]).unit_id

  sitting_bot.report_terrain(game: second, world_zone_id: saved_zone)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  sitting_bot.report_terrain(game: first, world_zone_id: saved_zone)
  walk_to(game: first, z: 0.0, clock: 1000)
  walk_to(game: second, z: 0.0, clock: 1000)
  let #(_, first_have) = read_settled(time:, game: first, have: first_have)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  game_client.set_target(game: first, unit_id: two)
  game_client.send_world(game: first, message_id: 0x00EC, body: <<>>)
  let #(_, first_have) = read_settled(time:, game: first, have: first_have)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)

  let flags = list.filter(_, fn(frame: Frame) { frame.message_id == 0x0262 })
  game_client.send_world(game: second, message_id: 0x00E8, body: <<>>)
  let #(frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert list.length(flags(frames)) == 1 as "the flag stands"
  let #(frames, first_have) = read_settled(time:, game: first, have: first_have)
  assert list.length(flags(frames)) == 1
  driven_time.advance(time:, ms: 5000)
  let #(_, first_have) = read_settled(time:, game: first, have: first_have)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)

  walk_to(game: second, z: 60.0, clock: 7000)
  let warnings = bot_frames.decoded(
    _,
    duel_left_area.message_id,
    duel_left_area.decode,
  )
  let #(frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert warnings(frames) == [DuelLeftArea] as "60 m from the flag"
  let #(frames, first_have) = read_settled(time:, game: first, have: first_have)
  assert warnings(frames) == [] as "the other hears nothing"

  driven_time.advance(time:, ms: 10_000)
  let endings = bot_frames.decoded(_, duel_ended.message_id, duel_ended.decode)
  let outside = [
    DuelEnded(
      winner_unit_id: one,
      loser_unit_id: two,
      reason: duel_end_reason.LeftArea,
    ),
  ]
  let #(frames, _) = read_settled(time:, game: first, have: first_have)
  assert endings(frames) == outside
  let #(frames, _) = read_settled(time:, game: second, have: second_have)
  assert endings(frames) == outside

  game_client.close(game: second)
  game_client.close(game: first)
  login_support.stop(started)
}

/// Two level-1 players, the first of the given class challenging the second, who accepts,
/// read to the start of the duel: the two entries, each player's unit id and the frames each read from the yes on.
type Duelling {
  Duelling(
    entered: TwoEntered,
    one: Int,
    two: Int,
    first: List(Frame),
    second: List(Frame),
    first_have: BitArray,
    second_have: BitArray,
  )
}

fn duelling(
  started started: login_support.Started,
  time time: driven_time.Time,
  first_class first_class: Int,
  second_health second_health: option.Option(Int),
) -> Duelling {
  let entered =
    two_players_enter_saved_each(
      started:,
      first_class:,
      level: 1,
      first_health: None,
      second_health:,
      first_acts: fn(game, have) { read_settled(time:, game:, have:) },
    )
  let TwoEntered(
    first:,
    second:,
    first_burst:,
    seen_second:,
    first_have:,
    second_have:,
    ..,
  ) = entered
  let one = game_client.unit_create_player_in(frames: first_burst).unit_id
  let two = game_client.unit_create_player_in(frames: [seen_second]).unit_id

  sitting_bot.report_terrain(game: second, world_zone_id: saved_zone)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  sitting_bot.report_terrain(game: first, world_zone_id: saved_zone)
  game_client.set_target(game: first, unit_id: two)
  game_client.send_world(game: first, message_id: 0x00EC, body: <<>>)
  let #(_, first_have) = read_settled(time:, game: first, have: first_have)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  game_client.send_world(game: second, message_id: 0x00E8, body: <<>>)
  let #(yes_second, second_have) =
    read_settled(time:, game: second, have: second_have)
  let #(yes_first, first_have) =
    read_settled(time:, game: first, have: first_have)
  driven_time.advance(time:, ms: 5000)
  let #(start_first, first_have) =
    read_settled(time:, game: first, have: first_have)
  let #(start_second, second_have) =
    read_settled(time:, game: second, have: second_have)
  Duelling(
    entered:,
    one:,
    two:,
    first: list.append(yes_first, start_first),
    second: list.append(yes_second, start_second),
    first_have:,
    second_have:,
  )
}

/// Presses the ability at the bag index once and lets its cast time and the global cooldown pass, adding what
/// each player reads.
fn pressed(
  duel duel: Duelling,
  time time: driven_time.Time,
  client_cast_id client_cast_id: Int,
  bag_index bag_index: Int,
) -> Duelling {
  game_client.press_ability(
    game: duel.entered.first,
    client_cast_id:,
    bag_index:,
    target: 0,
  )
  let #(pressed_first, first_have) =
    read_settled(time:, game: duel.entered.first, have: duel.first_have)
  driven_time.advance(time:, ms: 1250)
  let #(went_first, first_have) =
    read_settled(time:, game: duel.entered.first, have: first_have)
  let #(went_second, second_have) =
    read_settled(time:, game: duel.entered.second, have: duel.second_have)
  driven_time.advance(time:, ms: 1000)
  let #(after_first, first_have) =
    read_settled(time:, game: duel.entered.first, have: first_have)
  let #(after_second, second_have) =
    read_settled(time:, game: duel.entered.second, have: second_have)
  Duelling(
    ..duel,
    first: list.flatten([duel.first, pressed_first, went_first, after_first]),
    second: list.flatten([duel.second, went_second, after_second]),
    first_have:,
    second_have:,
  )
}

fn endings(frames: List(Frame)) -> List(duel_ended.DuelEnded) {
  bot_frames.decoded(frames, duel_ended.message_id, duel_ended.decode)
}

/// Presses until the duel ends, at most `left` times.
fn attacked_until_the_end(
  duel duel: Duelling,
  time time: driven_time.Time,
  left left: Int,
) -> Duelling {
  case endings(duel.first), left {
    [], left if left > 0 ->
      attacked_until_the_end(
        duel: pressed(
          duel:,
          time:,
          client_cast_id: left,
          bag_index: connection_support.bag_index_of(
            tables: character_tables.shared(),
            class_id: 3,
            level: 1,
            ability: 19_102,
          ),
        ),
        time:,
        left: left - 1,
      )
    _, _ -> duel
  }
}

/// The killed bit of each damage the goes among the frames list for the unit.
fn blows_on(frames frames: List(Frame), unit_id unit_id: Int) -> List(Int) {
  bot_frames.decoded(frames, spell_go.message_id, spell_go.decode)
  |> list.flat_map(fn(go) { go.targets })
  |> list.filter(fn(target) { target.unit_id == unit_id })
  |> list.flat_map(fn(target) { target.effects })
  |> list.filter_map(fn(effect) {
    case effect.result {
      spell_effect_result.Damage(shown) -> Ok(shown.description.killed)
      spell_effect_result.Bit(_) -> Error(Nil)
    }
  })
}

// Whole server: a blow crosses the striker's unit, the map's check, the struck unit and back, and the yield the map again; only the real tree holds that route and the order of the frames on two sockets
pub fn a_player_wins_a_duel_by_attacks_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let duel =
    duelling(
      started: login_support.start(time:),
      time:,
      first_class: 3,
      second_health: Some(1),
    )
  let Duelling(entered:, one:, two:, ..) = duel
  let flagged = [#(one, 1), #(two, 1)]
  assert list.sort(game_client.pvp_flags_in(duel.first), by_unit) == flagged
  assert list.sort(game_client.pvp_flags_in(duel.second), by_unit) == flagged
  walk_to(game: entered.second, z: -1.0, clock: 7000)
  let #(_, second_have) =
    read_settled(time:, game: entered.second, have: duel.second_have)
  let #(moved, first_have) =
    read_settled(time:, game: entered.first, have: duel.first_have)
  let duel =
    Duelling(
      ..duel,
      first: list.append(duel.first, moved),
      first_have:,
      second_have:,
    )

  let done = attacked_until_the_end(duel:, time:, left: 90)

  let won = [
    duel_ended.DuelEnded(
      winner_unit_id: one,
      loser_unit_id: two,
      reason: duel_end_reason.Defeated,
    ),
  ]
  assert endings(done.first) == won
  assert endings(done.second) == won
  let blows = blows_on(frames: done.second, unit_id: two)
  assert blows != [] && list.all(blows, fn(killed) { killed == 0 })
    as "the loser's go lists its damage, and none of it kills"
  let own =
    game_client.own_health_of(
      events: game_client.fight_in(frames: done.second),
      unit: two,
    )
  assert list.contains(own, 1) && list.all(own, fn(health) { health >= 1 })
    as "0x92f: the loser is left 1 health, and never less"
  let seen =
    list.filter(game_client.health_in(done.first), fn(health) {
      health.0 == two
    })
  // Health comes back once the duel is over, so the last news is above 1.
  assert list.contains(seen, #(two, 1, False))
    && list.all(seen, fn(health) { health.1 >= 1 && !health.2 })
    as "0x937: the winner sees 1, and never dead"
  let flags = game_client.pvp_flags_in(done.second)
  assert list.sort(list.drop(flags, 2), by_unit) == [#(one, 0), #(two, 0)]
    as "after the end each is told the true flags"

  game_client.close(game: entered.second)
  game_client.close(game: entered.first)
  login_support.stop(entered.started)
}

fn by_unit(a: #(Int, Int), b: #(Int, Int)) -> order.Order {
  int.compare(a.0, b.0)
}

// Whole server: the creature's and the opponent's answers come back over different routes to one cast, which only the real tree holds to one go
pub fn an_area_spell_hits_a_creature_and_the_opponent_in_one_go_test() -> Nil {
  use <- owned_test.run(60_000)
  // The opponent's base deflect chance is CreatureLevel row 101's 0.05 (BaseAvoidChance,
  // column unitPropertyValue01), taken to 0.0: a deflected unit is left out of the go, and
  // the one press here would then list the creature alone.
  use tables <- fixture_tables.changed(table: "CreatureLevel", id: 101, with: [
    #("unitPropertyValue01", planted_table.Float(0.0)),
  ])
  let time = driven_time.new()
  let duel =
    duelling(
      started: world_with_beasts(
        places: [beast_place(x: 4.5, z: -24.0)],
        tables:,
        time:,
      ),
      time:,
      first_class: 4,
      second_health: None,
    )
  let Duelling(entered:, two:, ..) = duel
  let assert [beast] =
    game_client.creatures_created_in(frames: list.append(
      entered.first_burst,
      entered.first_acted,
    ))
  walk_to(game: entered.first, z: -20.0, clock: 7000)
  walk_to(game: entered.second, z: -24.0, clock: 7000)
  let #(_, first_have) =
    read_settled(time:, game: entered.first, have: duel.first_have)
  let #(_, second_have) =
    read_settled(time:, game: entered.second, have: duel.second_have)
  let duel = Duelling(..duel, first: [], second: [], first_have:, second_have:)

  let done = pressed(duel:, time:, client_cast_id: 1, bag_index: 1)

  let targets =
    list.map(game_client.go_targets_in(frames: done.first), fn(go) {
      list.sort(go.1, int.compare)
    })
  assert list.contains(targets, list.sort([beast.unit_id, two], int.compare))
    as "one 0x7f4 lists the creature and the opponent"

  game_client.close(game: entered.second)
  game_client.close(game: entered.first)
  login_support.stop(entered.started)
}

// Whole server: the switch crosses the connection, the character, its unit and the map, which then refuses the other player's challenge
pub fn a_player_sets_ignore_and_is_not_asked_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(
    started:,
    first:,
    second:,
    seen_second:,
    first_have:,
    second_have:,
    ..,
  ) = two_players_enter(login_support.start(time:), first_class: 4, level: 1)
  let two = game_client.unit_create_player_in(frames: [seen_second]).unit_id
  sitting_bot.report_terrain(game: second, world_zone_id: saved_zone)
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  sitting_bot.report_terrain(game: first, world_zone_id: saved_zone)
  game_client.set_target(game: first, unit_id: two)
  let of = fn(frames: List(Frame), message_id) {
    list.filter(frames, fn(frame) { frame.message_id == message_id })
  }

  game_client.send_world(
    game: second,
    message_id: 0x0170,
    body: message_support.packed([#(1, 1)]),
  )
  let #(frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert of(frames, 0x00FE)
    == [Frame(message_id: 0x00FE, body: message_support.packed([#(32, 8)]))]
    as "the client reads its wish back"

  game_client.send_world(game: first, message_id: 0x00EC, body: <<>>)
  let #(frames, first_have) = read_settled(time:, game: first, have: first_have)
  assert of(frames, 0x00EB)
    == [Frame(message_id: 0x00EB, body: message_support.packed([#(5, 15)]))]
    as "the asker reads that the target takes no requests"
  let #(frames, second_have) =
    read_settled(time:, game: second, have: second_have)
  assert of(frames, duel_challenged.message_id) == [] as "and it is not asked"

  game_client.send_world(
    game: second,
    message_id: 0x0170,
    body: message_support.packed([#(1, 0)]),
  )
  let #(_, second_have) = read_settled(time:, game: second, have: second_have)
  game_client.send_world(game: first, message_id: 0x00EC, body: <<>>)
  let #(_, _) = read_settled(time:, game: first, have: first_have)
  let #(frames, _) = read_settled(time:, game: second, have: second_have)
  assert list.length(of(frames, duel_challenged.message_id)) == 1
    as "with the switch off the question is shown"

  game_client.close(game: second)
  game_client.close(game: first)
  login_support.stop(started)
}
