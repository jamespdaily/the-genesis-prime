//// A boss's kit as the creature process and its map run it. Expected values come from these
//// places.
//// - Grond the Corpsemaker (Creature2 32534) casts Buck (Spell4 40118, its telegraph
////   TelegraphDamage 2455) first 9000 ms into a fight, migration 0115's guess, on the first
////   attack tick from then; the ticks are every 1500 ms (migration 0010, the default kind),
////   so the sixth tick, at 9000 ms, casts it.
//// - His Thrash (Spell4 37315) casts its spin (40109) as a cast of its own at its go 1, 2000 ms
////   into it, for 5500 ms, and turns him from there (Spell4Effects 88831 and 88833).
//// The clock is driven: a timer fires only when the test advances it, and every wait is for
//// the clock's participants to be quiet.

import genesis_prime/map/message as map_message
import genesis_prime/platform/service/service
import genesis_prime/shared/creature/boss_ability.{Auto, Row, Special}
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/creature_turn
import genesis_prime/shared/unit/unit_news.{CastStarted, PeerNews}
import genesis_prime/unit/exchange.{SentByPeer}
import gleam/erlang/process.{type Subject}
import gleam/int
import gleam/list
import map/map_support
import shared/creature/spawn_support
import support/character_tables
import support/content_support
import support/database_support
import support/driven_time
import support/place_support
import support/world_support.{ForUnit}
import support/world_watch_support
import tools/owned_test

/// Grond as the load starts him with his kit, standing at the origin of World 3460.
fn grond() -> creature_spawn.Spawn {
  grond_with(special: Row(32_534, 40_118, Special(9000, 22_000, 0, 100), 0))
}

/// Grond with his autos and this special.
fn grond_with(special special: boss_ability.Row) -> creature_spawn.Spawn {
  spawn_support.boss_started(tables: character_tables.content_tables(), rows: [
    Row(32_534, 37_281, Auto, 0),
    Row(32_534, 37_282, Auto, 1),
    special,
  ])
}

/// The Spell4s of the casts among this news.
fn casts(news news: List(unit_news.News)) -> List(Int) {
  list.filter_map(news, fn(news) {
    case news {
      CastStarted(start:) -> Ok(start.spell4_id)
      _ -> Error(Nil)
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
  let heard = fn() { casts(news: heard_by(world:, received:)) }
  driven_time.advance(time:, ms: 8999)
  let before = heard()
  assert list.contains(before, 37_281) as "Grond is fighting"
  assert !list.contains(before, 40_118) as "no Buck before 9000 ms"
  driven_time.advance(time:, ms: 1)
  assert heard() == [40_118] as "one Buck at the first tick from 9000 ms"
  world_support.stop(world:)
  Nil
}

/// What the connection was sent since the last reading.
fn heard_by(
  world world: world_support.World,
  received received: Subject(world_support.Message),
) -> List(unit_news.News) {
  list.filter_map(
    world_support.sent_before_the_marker(world:, id: 1, received:),
    fn(message) {
      case message {
        ForUnit(sent: SentByPeer(PeerNews(news:, ..)), ..) -> Ok(news)
        ForUnit(..) | world_support.Marker -> Error(Nil)
      }
    },
  )
}

pub fn a_boss_childs_cast_reaches_the_player_as_its_own_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let world =
    world_support.start(
      time:,
      spawns: [
        grond_with(special: Row(32_534, 37_315, Special(0, 600_000, 0, 100), 0)),
      ],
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
  let _ready =
    service.tell_subject(
      run.subject,
      map_message.Tells(map_message.Ready(
        unit: world_watch_support.address_of(run:, connection: 1),
        seq: 0,
      )),
    )
  driven_time.wait_until_quiet(time)
  // Thrash opens at the first tick, 1500 ms, its spin at 3500 ms, which ends at 9000 ms.
  driven_time.advance(time:, ms: 12_000)
  let heard = heard_by(world:, received:)
  let assert [spin] =
    list.filter_map(heard, fn(news) {
      case news {
        CastStarted(start:) if start.spell4_id == 40_109 -> Ok(start)
        _ -> Error(Nil)
      }
    })
    as "the spin's own 0x7ff"
  assert #(spin.root_spell4_id, spin.parent_spell4_id) == #(37_315, 37_315)
  assert list.count(heard, fn(news) {
      case news {
        unit_news.CastWent(go:) -> go.cast_id == spin.cast_id
        _ -> False
      }
    })
    == 12
    as "its twelve gos, each a 0x7f4"
  assert list.contains(heard, unit_news.CastFinished(cast_id: spin.cast_id))
    as "its 0x7fe"
  assert list.any(heard, fn(news) {
    case news {
      unit_news.CreatureFaces(face: creature_turn.Spinning(..), ..) -> True
      _ -> False
    }
  })
    as "and the turn"
  world_support.stop(world:)
  Nil
}

pub fn stormtalon_and_ondu_cast_their_fields_from_the_kits_test() -> Nil {
  use <- owned_test.run(60_000)
  // The kits as the committed boss_ability rows hold them (migration 0128).
  let kits =
    content_support.boss_ability_rows(
      database: database_support.new_database(on: database_support.shared()),
    )
  // The boss, its field, how many of it one cast of the kit's starter lays, the field's go
  // count (`0x14053d1f0`) and how long the fight is run: past the kit's first time of the
  // starter (58,000 and 15,000 ms), the casts that hold its attack tick up, its 10 s and the
  // strikes, and short of its second time. Stormtalon's 39825 has nine gos, each with a field
  // on whom it strikes, of one player here; Ondu's 42424 starts one.
  list.each(
    [#(17_163, 39_826, 9, 9, 90_000), #(28_721, 43_316, 1, 20, 40_000)],
    fn(case_) {
      let #(creature_id, spell4_id, fields, count, run_ms) = case_
      let time = driven_time.new()
      let world =
        world_support.start(
          time:,
          spawns: [
            spawn_support.boss_started(
              tables: character_tables.content_tables(),
              rows: list.filter(kits, fn(row) { row.creature_id == creature_id }),
            ),
          ],
          respawn_ms: 600_000,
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
          what: "the boss's 0x262",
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
      let _ready =
        service.tell_subject(
          run.subject,
          map_message.Tells(map_message.Ready(
            unit: world_watch_support.address_of(run:, connection: 1),
            seq: 0,
          )),
        )
      driven_time.wait_until_quiet(time)
      driven_time.advance(time:, ms: run_ms)
      let heard = heard_by(world:, received:)
      let laid =
        list.filter_map(heard, fn(news) {
          case news {
            CastStarted(start:) if start.spell4_id == spell4_id -> Ok(start)
            _ -> Error(Nil)
          }
        })
      assert list.length(laid) == fields as "a 0x7ff for each field"
      list.each(laid, fn(field) {
        assert list.count(heard, fn(news) {
            case news {
              unit_news.CastWent(go:) -> go.cast_id == field.cast_id
              _ -> False
            }
          })
          == count
          as "a 0x7f4 for each pulse"
        assert list.count(heard, fn(news) {
            news == unit_news.CastFinished(cast_id: field.cast_id)
          })
          == 1
          as "one 0x7fe"
      })
      world_support.stop(world:)
    },
  )
}

pub fn octogs_ink_reaches_a_player_test() -> Nil {
  use <- owned_test.run(60_000)
  // The committed row of the ink (migration 0171), with a cooldown past the run so that one
  // bomb is thrown: it lies first at 14,000 ms, and its twenty pools are gone 20,000 ms
  // after it.
  let rows =
    content_support.boss_ability_rows(
      database: database_support.new_database(on: database_support.shared()),
    )
  let assert Ok(
    Row(slot: Special(first_ms:, health_above:, health_at_most:, ..), ..) as ink,
  ) =
    list.find(rows, fn(row) {
      row.creature_id == 24_486 && row.spell4_id == 36_613
    })
    as "Octog's ink is in his kit"
  let ink =
    Row(
      ..ink,
      slot: Special(
        first_ms:,
        every_ms: 600_000,
        health_above:,
        health_at_most:,
      ),
    )
  let time = driven_time.new()
  let world =
    world_support.start(
      time:,
      spawns: [
        spawn_support.boss_started(
          tables: character_tables.content_tables(),
          rows: [ink],
        ),
      ],
      respawn_ms: 600_000,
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
      what: "Octog's 0x262",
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
  let _ready =
    service.tell_subject(
      run.subject,
      map_message.Tells(map_message.Ready(
        unit: world_watch_support.address_of(run:, connection: 1),
        seq: 0,
      )),
    )
  driven_time.wait_until_quiet(time)
  driven_time.advance(time:, ms: 45_000)
  let heard = heard_by(world:, received:)
  let made =
    list.filter_map(heard, fn(news) {
      case news {
        unit_news.FieldStood(unit_id:, ..) -> Ok(unit_id)
        _ -> Error(Nil)
      }
    })
  let removed =
    list.filter_map(heard, fn(news) {
      case news {
        unit_news.FieldGone(unit_id:) -> Ok(unit_id)
        _ -> Error(Nil)
      }
    })
  assert list.length(made) == 20 && list.unique(made) == made
    as "twenty field units made"
  assert list.sort(removed, int.compare) == list.sort(made, int.compare)
    as "and each removed"
  assert list.length(
      list.filter(casts(news: heard), fn(spell4_id) { spell4_id == 36_614 }),
    )
    == 20
    as "a pool cast on each"
  world_support.stop(world:)
  Nil
}
