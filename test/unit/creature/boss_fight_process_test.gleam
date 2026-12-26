//// A boss's kit as the creature process and its map run it. Expected values come from these
//// places.
//// - Grond the Corpsemaker (Creature2 32534) casts Buck (Spell4 40118, its telegraph
////   TelegraphDamage 2455) first 9000 ms into a fight, migration 0115's guess, on the first
////   attack tick from then; the ticks are every 1500 ms (migration 0010, the default kind),
////   so the sixth tick, at 9000 ms, casts it.
//// The clock is driven: a timer fires only when the test advances it, and every wait is for
//// the clock's participants to be quiet.

import genesis_prime/map/message as map_message
import genesis_prime/platform/service/service
import genesis_prime/shared/creature/boss_ability.{Auto, Row, Special}
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/unit/unit_news.{CastStarted, PeerNews}
import genesis_prime/unit/exchange.{SentByPeer}
import gleam/list
import gleam/option
import gleam/set
import map/map_support
import shared/creature/spawn_support
import support/character_tables
import support/driven_time
import support/place_support
import support/world_support.{ForUnit}
import support/world_watch_support
import tools/owned_test

/// Grond as the load starts him with his kit, standing at the origin of World 3460.
fn grond() -> creature_spawn.Spawn {
  let tables = character_tables.content_tables()
  let row = fn(spell4_id, slot, order_index, first_ms, every_ms) {
    Row(
      creature_id: 32_534,
      spell4_id:,
      slot:,
      order_index:,
      first_ms:,
      every_ms:,
      health_above: 0,
      health_at_most: 100,
    )
  }
  let assert Ok(kinds) =
    creature_kind.select(
      rows: [
        creature_kind.Row(
          creature_id: 0,
          respawn_ms: 60_000,
          attack_spell4_id: 5649,
          attack_interval_ms: 1500,
          guard: option.None,
        ),
      ],
      special_rows: [],
      auto_attack_rows: [],
      boss_rows: [
        row(37_281, Auto, 0, 0, 0),
        row(37_282, Auto, 1, 0, 0),
        row(40_118, Special, 0, 9000, 22_000),
      ],
      no_strike: set.new(),
      tables:,
    )
    as "Grond's kit is taken"
  let assert [spawn] =
    spawn_support.started_over_kinds(
      tables:,
      rows: [
        spawn_support.creature_row_of(tables:, number: 1, creature_id: 32_534),
      ],
      kinds:,
    )
    as "Grond starts"
  spawn
}

/// The Spell4s of the casts the connection was sent since the last reading.
fn casts(messages messages: List(world_support.Message)) -> List(Int) {
  list.filter_map(messages, fn(message) {
    case message {
      ForUnit(sent: SentByPeer(PeerNews(news: CastStarted(start:), ..)), ..) ->
        Ok(start.spell4_id)
      ForUnit(..) | world_support.Marker -> Error(Nil)
    }
  })
}

pub fn grond_in_his_fight_opens_no_buck_before_nine_seconds_and_one_at_the_first_tick_after_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let world =
    world_support.start(
      time:,
      spawns: [grond()],
      respawn_ms: 60_000,
      idle_stop_ms: 1_000_000,
      sweep_ms: 10_000,
    )
  let run = world_watch_support.started(world)
  let received = world_support.connection(world:, id: 1)
  let _unit =
    world_watch_support.join_at(
      run:,
      connection: 1,
      character: map_support.character(number: 101),
      place: place_support.at(
        world_id: 3460,
        world_zone_id: spawn_support.warfare_woods,
        x: 4.0,
        y: 0.0,
        z: 0.0,
      ),
    )
  let appeared =
    world_watch_support.next(
      received:,
      what: "Grond's 0x262",
      wanted: world_watch_support.appearance,
    )
  let _found =
    world_watch_support.creature_pid(
      time:,
      world:,
      run:,
      unit_id: appeared.unit_id,
      life: 2,
    )
  // The player is ready, so Grond's fight starts now.
  let _ready =
    service.tell_subject(
      run.subject,
      map_message.Tells(map_message.Ready(
        unit: world_watch_support.address_of(run:, connection: 1),
        seq: 0,
      )),
    )
  driven_time.wait_until_quiet(time)
  let heard = fn() {
    casts(messages: world_support.sent_before_the_marker(
      world:,
      id: 1,
      received:,
    ))
  }
  driven_time.advance(time:, ms: 8999)
  let before = heard()
  assert list.contains(before, 37_281) as "Grond is fighting"
  assert !list.contains(before, 40_118) as "no Buck before 9000 ms"
  driven_time.advance(time:, ms: 1)
  assert heard() == [40_118] as "one Buck at the first tick from 9000 ms"
  world_support.stop(world:)
  Nil
}
