//// A patroller's notice of a player who stands still, as the creature process and its map run it. Expected values
//// come from these places.
//// - The route: a loop of 100 along x at 10 units a second (mode 2) whose clock starts with the map's, so the
////   creature is at x = 0.01 t. A player at x = 50.255 is within the aggro range 10 from x = 40.255, at 4,026 ms
////   (`creature_route_notice_test`: the 1 ms scan of `drawn_at`).
//// - The notice has no client rule: the range is the project's own choice (aggro 10, three dimensions, inclusive,
////   `creature_route_fight_test`).
//// - The map's starts (`genesis_prime/map/map`, `ring_of`): a start after a crash sends an empty ring and then an
////   `Approached` to each ready player in the gate; the start of a respawning spawn carries the players of its ring
////   (`RingAtStart`) and no `Approached` follows.
//// - The order of a notice is step 1b's: the 0x638 that stands the creature (the viewers' reset), the threat
////   (0x908) and the combat state (0x89a).
//// The clock is driven: a timer fires only when the test advances it, and every wait is for the clock's
//// participants to be quiet.

import genesis_prime/data/table/loader/store
import genesis_prime/map/message as map_message
import genesis_prime/platform/service/service
import genesis_prime/platform/step/step.{OwnEvent, Started}
import genesis_prime/shared/creature/creature_spawn.{type Spawn}
import genesis_prime/shared/unit/unit_news.{PeerNews}
import genesis_prime/unit/creature/creature
import genesis_prime/unit/exchange.{SentByPeer}
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/string
import map/map_support
import shared/creature/spawn_support
import support/connection_rule_support as support
import support/creature_news_support
import support/driven_time
import support/place_support
import support/route_walk_support as route_support
import support/world_support.{ForUnit}
import support/world_watch_support
import tools/owned_test

fn beast() -> Spawn {
  spawn_support.battle_beast(number: 1, x: 0.0)
}

fn loop() -> store.Key {
  route_support.installed([route_support.plain(spawn: 1, mode: 2, speed: 10.0)])
}

pub fn a_crash_start_and_a_respawn_start_both_arm_the_notice_test() -> Nil {
  use <- owned_test.run(60_000)
  let player = route_support.at(50.255)
  // A start after a crash: the creature starts with no ring and the map then tells it the ready player.
  let #(state, begun) =
    creature.step(
      route_support.creature_of(
        spawn: beast(),
        book: Some(loop()),
        unit_id: 7,
        origin_ms: 0,
        viewers: [1],
      ),
      support.input_at_ms(ms: 0, event: OwnEvent(Started)),
    )
  assert route_support.timer_lines(taken: begun) == []
    && creature.notice_armed(state:) == option.None
    as "a start with no ring holds no player and arms no notice"
  let #(state, approached) =
    route_support.tell(
      state:,
      at_ms: 100,
      message: route_support.approached(number: 1, place: player, seq: 1),
    )
  assert creature.notice_armed(state:) == Some(4026)
    && route_support.timer_lines(taken: approached) == ["start -1 after 3926"]
    as "a crash start: the Approached that follows arms the notice for the player's entry"
  // A respawn: the start carries the ring, and no Approached follows.
  let #(state, respawned) =
    creature.step(
      route_support.creature_ringed(
        spawn: beast(),
        book: Some(loop()),
        unit_id: 7,
        origin_ms: 0,
        viewers: [1],
        ring: [route_support.member(number: 1, place: player, seq: 1)],
      ),
      support.input_at_ms(ms: 0, event: OwnEvent(Started)),
    )
  assert creature.notice_armed(state:) == Some(4026)
    && route_support.timer_lines(taken: respawned) == ["start -1 after 4026"]
    as "a respawn start: the ring arms the notice at the start itself"
}

/// The names of the news the connection was sent, in order.
fn news_names(messages messages: List(world_support.Message)) -> List(String) {
  list.filter_map(messages, fn(message) {
    case message {
      ForUnit(sent: SentByPeer(PeerNews(news:, ..)), ..) ->
        Ok(creature_news_support.name_of(news))
      ForUnit(..) | world_support.Marker -> Error(Nil)
    }
  })
}

pub fn a_still_player_is_struck_at_the_entry_millisecond_without_a_message_from_the_player_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let world =
    world_support.start_routed(
      time:,
      spawns: [spawn_support.dagun(number: 1, x: 0.0)],
      book: route_support.book_of([
        route_support.plain(spawn: 1, mode: 2, speed: 10.0),
      ]),
      respawn_ms: 60_000,
      idle_stop_ms: 1_000_000,
      sweep_ms: 10_000,
    )
  let run = world_watch_support.started(world)
  // The route's clock is the map's, which started with the world: it reads 0 where the driven clock reads this.
  let map_start_ms = world_watch_support.clock_ms(time:)
  let received = world_support.connection(world:, id: 1)
  let _unit =
    world_watch_support.join_at(
      run:,
      connection: 1,
      character: map_support.character(number: 101),
      place: place_support.at(
        world_id: 3460,
        world_zone_id: spawn_support.warfare_woods,
        x: 50.255,
        y: 0.0,
        z: 0.0,
      ),
    )
  let beast =
    world_watch_support.next(
      received:,
      what: "the creature's 0x262",
      wanted: world_watch_support.appearance,
    )
  let _found =
    world_watch_support.creature_pid(
      time:,
      world:,
      run:,
      unit_id: beast.unit_id,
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
  // The player sends nothing from here on. One millisecond before the entry no one is struck.
  driven_time.advance(time:, ms: 4025)
  let before =
    news_names(messages: world_support.sent_before_the_marker(
      world:,
      id: 1,
      received:,
    ))
  assert world_watch_support.clock_ms(time:) - map_start_ms == 4025
    as "the map's clock stands at the entry minus 1 ms"
  assert !list.any(before, fn(name) { string.starts_with(name, "0x908") })
    as {
      "no threat at the entry minus 1 ms, heard: " <> string.join(before, ", ")
    }
  // At the entry millisecond the creature strikes at the player, in step 1b's order.
  driven_time.advance(time:, ms: 1)
  let at_entry =
    news_names(messages: world_support.sent_before_the_marker(
      world:,
      id: 1,
      received:,
    ))
  let notice =
    list.filter(at_entry, fn(name) {
      string.starts_with(name, "0x638")
      || string.starts_with(name, "0x908")
      || string.starts_with(name, "0x89a")
    })
  assert list.take(list.map(notice, fn(name) { string.slice(name, 0, 5) }), 3)
    == ["0x638", "0x908", "0x89a"]
    as {
      "at the entry the creature stands, targets and enters combat, heard: "
      <> string.join(at_entry, ", ")
      <> " after "
      <> int.to_string(list.length(before))
      <> " earlier"
    }
  world_support.stop(world:)
  Nil
}
