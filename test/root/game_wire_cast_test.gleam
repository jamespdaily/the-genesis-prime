//// Casts on the whole server: what the caster and a player in sight read of a press (0x07FD,
//// 0x07FE and the effects), the stalker, medic, engineer, warrior and spellslinger abilities
//// with their children, their states and their ends.
//// Every wait is for bytes the server writes, with a deadline a passing test never
//// reaches. The tree, the logins and the players come from `game_wire_support`.

import bots/game_client
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/table/loader/store as table_store
import gleam/list
import support/character_tables
import support/driven_time
import support/game_wire_support.{
  type TwoEntered, TwoEntered, read_settled, started_on, two_players_enter,
  two_players_enter_after, two_players_enter_one_map,
}
import support/login_support
import tools/owned_test
import unit/cast/cast_support

/// As `two_players_enter_one_map`, the first player being of the class given, the
/// server holding the fixture's rows (the starting abilities' own trees) and its game
/// connections and its World taking their time and their timers from `time`, which a
/// test whose casts run on timers moves by hand.
fn two_players_of_class_enter_one_map_with(
  first_class first_class: Int,
  time time: driven_time.Time,
) -> TwoEntered {
  two_players_enter_on(tables: character_tables.shared(), first_class:, time:)
}

/// As `two_players_of_class_enter_one_map_with`, on these tables.
fn two_players_enter_on(
  tables tables: table_store.Tables,
  first_class first_class: Int,
  time time: driven_time.Time,
) -> TwoEntered {
  two_players_enter(started: started_on(tables:, time:), first_class:, level: 9)
}

// Whole server: a player's press is answered with 0x7fd, go and finish while a second player in sight reads the same cast, over two connections, the unit and the map
pub fn a_players_press_is_answered_0x7fd_go_and_finish_and_a_player_in_sight_reads_the_same_cast_on_the_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(started:, first:, second:, first_have:, second_have:, ..) =
    two_players_enter_one_map(time:)
  game_client.press_ability(
    game: first,
    client_cast_id: 1,
    bag_index: 2,
    target: 0,
  )
  let #(own, _) = game_client.read_kept(game: first, have: first_have, count: 3)
  let #(seen, _) =
    game_client.read_kept(game: second, have: second_have, count: 3)
  let assert [
    game_client.CastConfirmed(client_cast_id: 1, server_cast_id: cast_id),
    game_client.CastWent(cast_id: went, phase: 0),
    game_client.CastFinished(cast_id: finished),
  ] = game_client.casts_in(frames: own)
    as "opcode.0x7fd, 0x7f4 and 0x7fe: the caster's client is answered, Paralytic Surge being instant (Spell4.42352: no cast time) and starting no child"
  assert went == cast_id && finished == cast_id
  let assert [
    game_client.CastStarted(
      cast_id: seen_id,
      root_spell4_id: root,
      parent_spell4_id: 0,
      caster_unit_id: 1,
      ..,
    ),
    game_client.CastWent(cast_id: seen_went, phase: 0),
    game_client.CastFinished(cast_id: seen_finished),
  ] = game_client.casts_in(frames: seen)
    as "opcode.0x7ff, 0x7f4 and 0x7fe: the watcher's client reads the same cast, started by unit 1 with no parent"
  assert seen_id == cast_id && seen_went == cast_id && seen_finished == cast_id
    as "one cast id, which no other unit's cast shares (0x140561c30)"
  assert root == 42_352
    as "the root is the pressed spell, Spell4 42352, Paralytic Surge, the Medic's third level-1 ability (SpellLevel 1089) at bag index 2 (opcode.0x7ff.root_parent)"
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
}

// Whole server: a viewer that enters beside a casting Medic is created the Medic's unit with the cast listed and is written the cast's go and end, through the map
/// `opcode.0x262.casts` and `cast.target_node_end`: a player that enters beside a Medic
/// holding the bar of Gamma Rays (Spell4 29874, castTime 1250 ms) is created the Medic's
/// unit with the cast listed, not yet gone, and named as its cast in progress; the
/// cast's go and its 0x7fe are then written to it, since the client ends a cast only by
/// the 0x7fe it is sent.
pub fn a_viewer_joining_beside_a_casting_player_shows_its_cast_bar_and_writes_its_end_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(
    started:,
    first:,
    second:,
    first_acted:,
    second_burst:,
    first_have:,
    second_have:,
    ..,
  ) =
    two_players_enter_after(
      started: started_on(tables: character_tables.shared(), time:),
      first_class: 4,
      level: 9,
      first_acts: fn(first, have) {
        // Gamma Rays is the Medic's second level-1 ability, so bag index 1.
        game_client.press_ability(
          game: first,
          client_cast_id: 1,
          bag_index: 1,
          target: 0,
        )
        read_settled(time:, game: first, have:)
      },
    )
  let assert [game_client.CastConfirmed(server_cast_id: cast_id, ..)] =
    game_client.casts_in(frames: first_acted)
    as "the press is accepted (opcode.0x7fd) and Gamma Rays' cast time holds its first go"
  let assert Ok(seen_first) = list.last(second_burst)
    as "the second player's entry ends with the 0x262 of the first"
  let created = game_client.unit_create_player_in(frames: [seen_first])
  assert created.unit_id == 1
  assert list.map(created.tail.casts, fn(entry) {
      #(entry.caster_unit_id, entry.cast_id, entry.spell4_id, entry.started)
    })
    == [
      #(1, cast_id - 3, 52_081, 0),
      #(1, cast_id - 2, 29_461, 0),
      #(1, cast_id - 1, 80_529, 0),
      #(1, cast_id, 29_874, 1),
    ]
    as "opcode.0x262.casts: the create lists the start passive the Medic started as it entered (Spell4 52081) with the shield spell it starts (29461), the sprint (80529, gone) and the cast the Medic holds the bar of, not yet gone (state 2, bit 1)"
  assert created.tail.cast_id == cast_id
    as "and names it as the cast in progress, which the client looks up in that list (SetUnitCast 0x1404697a0)"
  driven_time.advance(time:, ms: 1250)
  let #(_, _) = read_settled(time:, game: first, have: first_have)
  // The viewer is told through the map, a second hop that its own pong does not follow: its
  // connection is read until the cast's go and finish arrive.
  let #(later, _) =
    game_client.read_until(game: second, have: second_have, found: fn(frames) {
      list.count(game_client.casts_in(frames:), fn(event) {
        event == game_client.CastWent(cast_id:, phase: 0)
        || event == game_client.CastFinished(cast_id:)
      })
      == 2
    })
  let own_events = [
    game_client.CastWent(cast_id:, phase: 0),
    game_client.CastFinished(cast_id:),
  ]
  assert list.filter(game_client.casts_in(frames: later), list.contains(
      own_events,
      _,
    ))
    == own_events
    as "the viewer is written the cast's go and its end: the cast is one it was given"
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
}

// Whole server: a Stalker's held Shred taps its stages again in the order of the driven clock's global cooldown while a player in sight reads the same casts, over two connections, the unit and the map
pub fn a_stalkers_held_shred_taps_its_stages_again_and_a_player_in_sight_reads_the_same_casts_on_the_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(started:, first:, second:, first_have:, second_have:, ..) =
    two_players_of_class_enter_one_map_with(first_class: 5, time:)
  game_client.hold_ability(game: first, bag_index: 0, target: 0, held: 1)
  let #(pressed, first_have) =
    read_settled(time:, game: first, have: first_have)
  // The global cooldown of the first cast is 1000 ms (Spell4.38765: SpellCoolDown
  // 115); the clock moves that far, so the Proxy's phases and the repeat fire in the
  // order of their times.
  driven_time.advance(time:, ms: 1000)
  let #(later, first_have) = read_settled(time:, game: first, have: first_have)
  let own = cast_support.cast_lines(frames: list.append(pressed, later))
  assert list.take(own, 12)
    == [
      "started k1 38765 root 38765 parent 0",
      "opened 38765 k1",
      "went k1 p0",
      "started k2 38767 root 38765 parent 38765",
      "finished k1",
      "started k3 60724 root 45057 parent 45057",
      "went k3 p0",
      "finished k3",
      "went k2 p0",
      "went k2 p1",
      "went k2 p2",
      "finished k2",
    ]
    as "opcode.0x4db and cast.hold_answer: held 1 starts Shred with a cast id of the server's, no 0x7fd, and opens the threshold (opcode.0x816); Spell4.38765 thresholdTime 4000, its Proxy 38767 goes in three phases (SpellPhase 3712 to 3714) and the Stalker's passive 45057 starts 60724 beside it"
  assert list.drop(own, 12)
    == [
      "started k4 38766 root 38765 parent 38765",
      "went k4 p0",
      "started k5 39467 root 38765 parent 38766",
      "finished k4",
      "closed 38765 1",
    ]
    as "cast.hold_repeat: with the key still down, one global cooldown later (Spell4.38765: SpellCoolDown 115, 1000 ms) the next tap casts the stage 38766 (Spell4Thresholds 238), the last, and 0x814 closes the threshold (opcode.0x814)"
  // The server has taken the release before the clock moves on, and the clock moves
  // 1500 ms, past the next global cooldown (1000 ms) by half of it, so a repeat the
  // release failed to stop would fire inside it.
  game_client.hold_ability(game: first, bag_index: 0, target: 0, held: 0)
  let #(_, first_have) = read_settled(time:, game: first, have: first_have)
  driven_time.advance(time:, ms: 1500)
  let #(after_release, _) = read_settled(time:, game: first, have: first_have)
  assert cast_support.cast_lines(frames: after_release)
    == ["went k1 p0", "went k1 p1", "went k1 p2", "finished k1"]
    as "cast.hold_stop: held 0 cuts no cast short, so the stage's Proxy 39467 goes in its three phases (SpellPhase 4032 to 4034), and it ends the repeats, so no cast starts one global cooldown later"
  // The second player is written frames that are no cast's too, its guild list among them, so
  // the read ends at the last cast line and not at a count of frames.
  let #(seen, _) =
    game_client.read_until(game: second, have: second_have, found: fn(frames) {
      list.contains(cast_support.cast_lines(frames:), "finished k5")
    })
  assert cast_support.cast_lines(frames: seen)
    == [
      "started k1 38765 root 38765 parent 0",
      "went k1 p0",
      "started k2 38767 root 38765 parent 38765",
      "finished k1",
      "started k3 60724 root 45057 parent 45057",
      "went k3 p0",
      "finished k3",
      "went k2 p0",
      "went k2 p1",
      "went k2 p2",
      "finished k2",
      "started k4 38766 root 38765 parent 38765",
      "went k4 p0",
      "started k5 39467 root 38765 parent 38766",
      "finished k4",
      "went k5 p0",
      "went k5 p1",
      "went k5 p2",
      "finished k5",
    ]
    as "opcode.0x7ff.root_parent: a player in sight reads the same casts, the base cast with parent 0 and the repeat's stage with root and parent 38765"
  game_client.close(game: first)
  game_client.close(game: second)
  login_support.stop(started)
}

// Whole server: a Stalker's connection that ends mid-hold is removed by the map for a player in sight while the server goes on
pub fn a_stalkers_connection_ending_mid_hold_removes_it_for_a_player_in_sight_and_the_server_goes_on_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(started:, first:, second:, first_have:, second_have:, ..) =
    two_players_of_class_enter_one_map_with(first_class: 5, time:)
  game_client.hold_ability(game: first, bag_index: 0, target: 0, held: 1)
  // The hold is under way with the Proxy's phases and the repeat still to fire: the
  // clock does not move, so the connection ends in the middle of it.
  let #(_, _) = read_settled(time:, game: first, have: first_have)
  game_client.close(game: first)
  let #(seen, second_have) =
    game_client.read_until(game: second, have: second_have, found: fn(frames) {
      list.any(frames, fn(frame) { frame.message_id == 0x0355 })
    })
  assert list.any(seen, fn(frame) {
    frame.message_id == 0x0355
    && unit_destroyed.decode(frame.body)
    == Ok(unit_destroyed.UnitDestroyed(unit_id: 1, chest_world_object_delay: 0))
  })
    as "opcode.0x355: the map removes the unit that held a key when its connection ended"
  game_client.hold_ability(game: second, bag_index: 0, target: 0, held: 1)
  let #(own, _) = read_settled(time:, game: second, have: second_have)
  let assert [
    game_client.CastStarted(
      spell4_id: 58_832,
      root_spell4_id: 58_832,
      parent_spell4_id: 0,
      caster_unit_id: 2,
      ..,
    ),
    ..
  ] = game_client.casts_in(frames: own)
    as "the server goes on: the second player's own hold of Spell4.58832, Discharge, the Medic's first level-1 ability (SpellLevel 631), is answered with its own 0x7ff, unit 2 casting"
  game_client.close(game: second)
  login_support.stop(started)
}
