//// A boss's ground field on a whole server with two players. Ondu (Creature2 28721) casts
//// Plague Splatter (Spell4 43316: castTime 1500, a pulse each 500 ms from 500, 10000 ms in
//// all) at the first attack tick, 1500 ms into his fight. His cast is on a unit at the spot,
//// of Creature2 43233 (`Spell4Base.creature2IdPositionalAoe`), type 10 (`opcode.0x262.simple`),
//// with which the field's circles of 5 m stand on the ground (TelegraphDamage 3658 to 3662).

import bots/game_client
import bots/sitting_bot
import genesis_prime/data/message/static_unit_type
import genesis_prime/data/message/unit_create_creature
import genesis_prime/data/message/unit_create_static
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/creature/boss_ability.{Row, Special}
import gleam/list
import pog
import shared/creature/spawn_support
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support
import support/login_support
import tools/owned_test

const ondu = 28_721

const splatter = 43_316

/// The units of this creature the frames create, each as its unit id and type number.
fn static_units_of(frames: List(Frame), creature_id: Int) -> List(#(Int, Int)) {
  list.filter_map(game_wire_support.of_id(frames:, id: 0x0262), fn(frame) {
    case unit_create_static.decode(frame.body) {
      Ok(made) if made.creature_id == creature_id ->
        Ok(#(made.unit_id, static_unit_type.to_value(made.unit_type)))
      _ -> Error(Nil)
    }
  })
}

/// What the frames say of the boss, his field's unit and its cast, in order.
type Said {
  BossMade
  FieldMade
  FieldStarted(on: Int)
  FieldFinished
  FieldGone
  BossGone
}

fn said(
  frames: List(Frame),
  boss boss: Int,
  field field: Int,
  cast cast: Int,
) -> List(Said) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id {
      0x0262 ->
        case game_client.created_unit(body: frame.body) {
          Ok(game_client.CreatureCreated(unit:)) if unit.unit_id == boss ->
            Ok(BossMade)
          Ok(game_client.ObjectCreated(unit_id:, ..)) if unit_id == field ->
            Ok(FieldMade)
          _ -> Error(Nil)
        }
      0x0355 ->
        case game_wire_support.destroyed_units(frames: [frame]) {
          [unit_id] if unit_id == boss -> Ok(BossGone)
          [unit_id] if unit_id == field -> Ok(FieldGone)
          _ -> Error(Nil)
        }
      _ ->
        case game_client.casts_in(frames: [frame]) {
          [game_client.CastStarted(cast_id:, primary_target_unit_id:, ..)]
            if cast_id == cast
          -> Ok(FieldStarted(on: primary_target_unit_id))
          [game_client.CastFinished(cast_id:)] if cast_id == cast ->
            Ok(FieldFinished)
          _ -> Error(Nil)
        }
    }
  })
}

/// Stands the player's unit at `z` metres along the boss's line.
fn walk(game: game_client.Game, z z: Float, clock clock: Int) -> Nil {
  game_client.send_world(
    game:,
    message_id: 0x0637,
    body: game_client.moves_body(client_clock: clock, commands: [
      game_client.position_command(x: 0.0, y: 0.0, z:),
    ]),
  )
}

// Whole server: the boss's process, the map's sight of him and two players' connections and clients must agree on a unit no process runs
pub fn ondus_plague_lies_on_the_ground_for_two_players_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let tables = character_tables.content_tables()
  let boss =
    spawn_support.boss_started(tables:, rows: [
      Row(ondu, splatter, Special(0, 600_000, 0, 100), 0),
    ])
  let started =
    game_wire_support.world_with_spawns_in(
      world_id: 3460,
      spawns: [boss],
      respawn_ms: 600_000,
      tables:,
      time:,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let player = fn(number, character_name, z) {
    let #(game, character) =
      game_wire_support.new_player_at_level(
        started:,
        number:,
        character_name:,
        class_id: 4,
        level: 50,
      )
    character_support.move_to(
      pool:,
      character_id: character,
      world_id: 3460,
      world_zone_id: spawn_support.warfare_woods,
      position: #(0.0, 0.0, z),
    )
    game_wire_support.send_play(game:, character_id: character)
    let #(entry, have) =
      game_client.read_until(game:, have: <<>>, found: game_client.entry_ended)
    let #(more, have) = game_wire_support.read_settled(time:, game:, have:)
    // The client's terrain is loaded (0x00F2): from then creatures see the player.
    sitting_bot.report_terrain(
      game:,
      world_zone_id: spawn_support.warfare_woods,
    )
    let #(seen, have) = game_wire_support.read_settled(time:, game:, have:)
    #(game, list.flatten([entry, more, seen]), have)
  }
  // Ondu fights the first; the second stands 3 m behind, inside the circle at the first's spot.
  let #(first, first_entry, first_have) = player(1, "Mia Tallis", -4.0)
  let #(second, _, second_have) = player(2, "Orin Vey", -7.0)
  let #(_, first_have) =
    game_wire_support.read_settled(time:, game: first, have: first_have)
  let assert [ondu_unit] =
    list.filter_map(
      game_wire_support.of_id(frames: first_entry, id: 0x0262),
      fn(frame) {
        case unit_create_creature.decode(frame.body) {
          Ok(made) if made.creature_id == ondu -> Ok(made.unit_id)
          _ -> Error(Nil)
        }
      },
    )
    as "Ondu is in sight"
  let first_unit =
    game_client.unit_create_player_in(frames: first_entry).unit_id

  driven_time.advance(time:, ms: 1500)
  let #(first_cast, first_have) =
    game_wire_support.read_settled(time:, game: first, have: first_have)
  let #(second_cast, second_have) =
    game_wire_support.read_settled(time:, game: second, have: second_have)
  let assert [#(field, 10)] = static_units_of(first_cast, 43_233)
    as "one type 10 unit of Creature2 43233"
  assert static_units_of(second_cast, 43_233) == [#(field, 10)]
  let assert [#(cast, _)] =
    game_client.starts_of(
      events: game_client.casts_in(frames: first_cast),
      spell4_id: splatter,
    )
    as "one Plague Splatter"
  let heard = fn(frames) { said(frames, boss: ondu_unit, field:, cast:) }
  list.each([first_cast, second_cast], fn(frames) {
    assert heard(frames) == [FieldMade, FieldStarted(on: field)]
      as "the unit, then the cast on it"
  })

  // The player he does not fight walks out of sight: one who walked and was alone on his
  // threat list would end his fight, and the field with it.
  walk(second, z: -2000.0, clock: 100)
  let #(leaving, second_have) =
    game_wire_support.read_settled(time:, game: second, have: second_have)
  assert heard(leaving) == [FieldFinished, FieldGone, BossGone]
    as "the cast, then the field's unit, then Ondu"

  driven_time.advance(time:, ms: 500)
  let #(pulse, first_have) =
    game_wire_support.read_settled(time:, game: first, have: first_have)
  let assert Ok(struck) =
    list.key_find(game_client.go_targets_in(frames: pulse), cast)
    as "the field pulses"
  assert struck == [first_unit] as "on who stands in it"
  assert heard(pulse) == [] as "and its unit stays"

  walk(second, z: -7.0, clock: 200)
  let #(back, second_have) =
    game_wire_support.read_settled(time:, game: second, have: second_have)
  assert heard(back) == [BossMade, FieldMade, FieldStarted(on: field)]
    as "back in sight: Ondu, the same unit, then the cast on it"

  // The field's channel ends 10000 ms after its start.
  list.repeat(Nil, 19)
  |> list.each(fn(_) { driven_time.advance(time:, ms: 500) })
  let #(first_end, _) =
    game_wire_support.read_settled(time:, game: first, have: first_have)
  let #(second_end, _) =
    game_wire_support.read_settled(time:, game: second, have: second_have)
  list.each([first_end, second_end], fn(frames) {
    assert heard(frames) == [FieldFinished, FieldGone]
      as "the cast's end, then the unit's"
  })

  game_client.close(game: second)
  game_client.close(game: first)
  login_support.stop(started)
}
