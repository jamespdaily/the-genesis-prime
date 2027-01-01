//// The messages of a Soldier holdout, as the unit writes them for the map's news. Expected
//// values come from these places.
//// - `opcode.0x67b.fields` (reader `0x14007a0a0`): the event in 14 bits, a list of units with
////   a count of 32 bits, the event's unit id in 32, the boss mark in 1, the mode, the time in
////   the stage and the wave index in 32 each, two floats and the time since the start in 32.
////   A holdout lists no unit and both floats are 0.
//// - `opcode.0x679` (reader `0x14007a330`): the event, the wave index in 32 and the boss mark.
//// - `opcode.0x67f` (reader `0x14007a220`): the event.
//// - `opcode.0x67c` (reader `0x14007a530`): the event and the result in 32 bits, 6 for a
////   death and 9 for a win.
//// - The modes are 2 for the first delay and 3 for a running wave.

import character/world_entry_support
import genesis_prime/data/message/soldier_event_mode.{Active, InitialDelay}
import genesis_prime/data/message/soldier_event_result.{FailDeath, Success}
import genesis_prime/data/table/id.{PathSoldierEventId}
import genesis_prime/map/message.{
  type SoldierNews, SoldierDeath, SoldierEnded, SoldierNextWave, SoldierStatus,
} as map_message
import genesis_prime/map/soldier_event as rule
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/unit/out
import genesis_prime/unit/sight/viewers
import gleam/list
import map/map_support
import support/fixture_tables
import support/message_support
import support/place_support
import support/soldier_event_support as support
import tools/owned_test

/// The frames the unit writes for the news.
fn written(news: SoldierNews) -> List(Frame) {
  let #(_, outs) =
    viewers.map_sent(
      entered: world_entry_support.entered_after(clock_origin_ms: 600),
      unit_settings: world_entry_support.unit_settings(),
      now: world_entry_support.now(),
      notice: map_message.SoldierEvent(news:),
    )
  out.frames(outs:)
}

/// A 0x67b of no unit and no float.
fn status_frame(
  event event: Int,
  unit unit: Int,
  mode mode: Int,
  stage_ms stage_ms: Int,
  wave wave: Int,
  since since: Int,
) -> Frame {
  Frame(
    message_id: 0x067B,
    body: message_support.packed([
      #(14, event),
      #(32, 0),
      #(32, unit),
      #(1, 0),
      #(32, mode),
      #(32, stage_ms),
      #(32, wave),
      #(32, 0),
      #(32, 0),
      #(32, since),
    ]),
  )
}

pub fn each_soldier_event_message_has_the_clients_layout_test() -> Nil {
  use <- owned_test.run(5000)
  let event_id = PathSoldierEventId(99)
  assert written(
      SoldierStatus(
        event_id:,
        event_unit_id: 900,
        mode: InitialDelay,
        wave_index: 0,
        boss: False,
        stage_ms: 1000,
        since_start_ms: 2000,
        units: [],
      ),
    )
    == [
      status_frame(
        event: 99,
        unit: 900,
        mode: 2,
        stage_ms: 1000,
        wave: 0,
        since: 2000,
      ),
    ]
  assert written(SoldierNextWave(event_id:, wave_index: 2, boss: True))
    == [
      Frame(
        message_id: 0x0679,
        body: message_support.packed([#(14, 99), #(32, 2), #(1, 1)]),
      ),
    ]
  assert written(SoldierDeath(event_id:))
    == [Frame(message_id: 0x067F, body: message_support.packed([#(14, 99)]))]
  let end = fn(result) {
    Frame(
      message_id: 0x067C,
      body: message_support.packed([#(14, 99), #(32, result)]),
    )
  }
  assert written(SoldierEnded(event_id:, result: FailDeath)) == [end(6)]
  assert written(SoldierEnded(event_id:, result: Success)) == [end(9)]
}

pub fn the_first_wave_sends_the_active_status_test() -> Nil {
  use <- owned_test.run(10_000)
  let event =
    support.event(
      tables: fixture_tables.shared(),
      id: 92,
      starter: 17_748,
      waves: [
        support.wave(1, [support.attacker(creature_id: 17_974, x: 5.0)]),
        support.wave(2, [support.attacker(creature_id: 17_977, x: 5.0)]),
      ],
    )
  let player = map_support.address(number: 1)
  let centre =
    place_support.at(
      world_id: 3460,
      world_zone_id: 5967,
      x: 0.0,
      y: 0.0,
      z: 0.0,
    )
  let #(runs, _) =
    rule.step(
      runs: rule.new(),
      input: rule.Pressed(player:, event:, starter_unit_id: 900, centre:),
      now_ms: 1000,
    )
  let #(_, effects) = rule.step(runs:, input: rule.Due, now_ms: 4000)
  let statuses =
    list.filter_map(effects, fn(effect) {
      case effect {
        rule.Tell(news: SoldierStatus(mode: Active, ..) as news, ..) -> Ok(news)
        _ -> Error(Nil)
      }
    })
  assert list.flat_map(statuses, written)
    == [
      status_frame(
        event: 92,
        unit: 900,
        mode: 3,
        stage_ms: 0,
        wave: 1,
        since: 3000,
      ),
    ]
}
