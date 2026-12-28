//// A boss's field unit at a viewer of the boss (genesis_prime/unit/sight/viewers): its 0x262
//// (`opcode.0x262.simple`), its 0x355 (`opcode.0x355`) and the order it goes with its boss,
//// which is the server's choice. Unit 40 is the boss, and the cast is his field's.

import bots/game_client
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/spell_finished
import genesis_prime/data/message/spell_started
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/generation

import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/shared/creature/field_unit.{FieldUnit}
import genesis_prime/shared/unit/unit_news.{type News}
import genesis_prime/unit/exchange.{type Request}
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import support/game_connection_support
import support/place_support
import support/unit_driver
import tools/owned_test

const boss = 40

const field = 536_891_393

const field_cast = 2_147_524_609

fn stood(unit_id: Int) -> News {
  unit_news.FieldStood(
    unit: FieldUnit(
      creature_id: Creature2Id(37_388),
      display_info_id: 23_539,
      faction_id: 682,
    ),
    unit_id:,
    place: place_support.at(
      world_id: 3460,
      world_zone_id: 5967,
      x: 4.0,
      y: 0.0,
      z: 0.0,
    ),
  )
}

/// One step of the viewer on news of the boss: the connection, and the frames it wrote.
fn told(
  state: game_connection.State,
  news: News,
) -> #(game_connection.State, List(Frame)) {
  let #(state, taken) =
    game_connection_support.feed(
      state,
      game_connection_support.news_sent_by_a_peer(unit_id: boss, news:),
    )
  #(state, heard(taken))
}

fn heard(taken: ConnectionStep(Request)) -> List(Frame) {
  game_connection_support.heard(taken, game_connection_support.keyed())
}

/// The connection in the world, its client showing the boss.
fn seeing_the_boss() -> game_connection.State {
  let #(state, _) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      game_connection_support.sent_by_a_peer(
        game_connection_support.beast_news(
          unit_id: boss,
          yaw: 0.0,
          casts: [],
          as_spawn: fn(beast) { beast },
        ),
      ),
    )
  state
}

/// The connection that was told of the field and then of its cast, and the frames of both.
fn seeing_the_field() -> #(game_connection.State, List(Frame)) {
  let #(state, first) = told(seeing_the_boss(), stood(field))
  let #(state, second) =
    told(
      state,
      unit_news.CastStarted(start: game_connection_support.spell_started_of(
        cast_id: field_cast,
        caster: boss,
      )),
    )
  #(state, list.append(first, second))
}

/// What a frame says of the field, the boss and his cast.
type Said {
  Made(unit_id: Int)
  Gone(unit_id: Int)
  Started(cast_id: Int)
  Finished(cast_id: Int)
  Another(message_id: Int)
}

fn said(frames: List(Frame)) -> List(Said) {
  list.map(frames, fn(frame) {
    case frame.message_id {
      0x0262 -> {
        let assert Ok(game_client.ObjectCreated(unit_id:, ..)) =
          game_client.created_unit(body: frame.body)
          as "a static unit's 0x262"
        Made(unit_id:)
      }
      0x0355 -> {
        let assert Ok(destroyed) = unit_destroyed.decode(frame.body)
          as "0x355 decodes"
        Gone(unit_id: destroyed.unit_id)
      }
      0x07FF -> {
        let assert Ok(start) = spell_started.decode(frame.body)
          as "0x7ff decodes"
        Started(cast_id: start.cast_id)
      }
      0x07FE -> {
        let assert Ok(finished) = spell_finished.decode(frame.body)
          as "0x7fe decodes"
        Finished(cast_id: finished.cast_id)
      }
      message_id -> Another(message_id:)
    }
  })
}

pub fn a_viewer_who_loses_the_boss_loses_his_field_units_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(_, frames) = seeing_the_field()
  assert said(frames) == [Made(field), Started(field_cast)]
  // A second field of the same boss: both go with him.
  let second_field = field + 1
  // What tells the viewer the boss is gone.
  list.each(
    [
      #(
        "the boss leaves its sight, or his corpse goes",
        game_connection_support.news_sent_by_a_peer(
          unit_id: boss,
          news: unit_news.Removed,
        ),
      ),
      #(
        "the boss's process crashes",
        game_connection_support.sent_by_the_map(map_message.Gone(unit_id: boss)),
      ),
      #(
        "the map hides him",
        game_connection_support.sent_by_the_map(map_message.UnitUnseen(
          unit_id: boss,
          generation: generation.first(),
        )),
      ),
    ],
    fn(case_) {
      let #(reason, event) = case_
      let #(state, _) = seeing_the_field()
      let #(state, _) = told(state, stood(second_field))
      let #(state, taken) = game_connection_support.feed(state, event)
      assert said(heard(taken))
        == [
          Finished(field_cast),
          Gone(field),
          Gone(second_field),
          Gone(boss),
        ]
        as reason
      let #(_, later) = told(state, unit_news.FieldGone(unit_id: field))
      assert later == [] as "and the field is held no more"
    },
  )
}

pub fn a_field_unit_told_gone_twice_writes_one_removal_test() -> Nil {
  use <- owned_test.run(20_000)
  // Asked first: each connection made here takes the place of the one before.
  let #(_, unseen) = told(game_connection_support.in_world(), stood(field))
  assert unseen == [] as "no field of a boss the client does not show"
  let #(state, _) = seeing_the_field()
  let #(state, first) = told(state, unit_news.FieldGone(unit_id: field))
  assert said(first) == [Gone(field)]
  let #(state, again) = told(state, unit_news.FieldGone(unit_id: field))
  assert again == []
  let #(state, never) = told(state, unit_news.FieldGone(unit_id: field + 9))
  assert never == [] as "a unit this viewer was never told of"
  let #(state, held_twice) = told(state, stood(field + 1))
  assert said(held_twice) == [Made(field + 1)]
  let #(state, repeated) = told(state, stood(field + 1))
  assert repeated == [] as "a unit is made once"
  let #(state, _) = told(state, unit_news.FieldGone(unit_id: field + 1))
  let #(_, removed) = told(state, unit_news.Removed)
  assert said(removed) == [Finished(field_cast), Gone(boss)]
    as "a field that went does not go again with its boss"
}

/// The target the unit holds after the client's 0x0185 for `unit_id`.
fn targeted(state: game_connection.State, unit_id: Int) -> option.Option(Int) {
  let #(state, _) =
    game_connection_support.read(
      state:,
      bytes: game_connection_support.keyed_world_message(
        message_id: 0x0185,
        body: <<unit_id:32-little>>,
      ),
    )
  let assert Some(unit) = unit_driver.unit_of(state)
    as "the player is still in the world"
  unit.held_target
}

pub fn a_field_unit_is_never_struck_or_targeted_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(state, frames) = seeing_the_field()
  assert list.contains(said(frames), Made(field)) as "the client has the unit"
  let assert Some(unit) = unit_driver.unit_of(state) as "in the world"
  assert dict.has_key(unit.shown, boss) && !dict.has_key(unit.shown, field)
    as "it is no unit of the picture, which every area and request reads"
  assert targeted(state, boss) == Some(boss)
  assert targeted(state, field) == None
    as "a request that names it is one for an unknown unit"
  Nil
}
