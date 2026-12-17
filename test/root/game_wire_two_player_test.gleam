//// Two players on one map: the burst a player entering is written before the 0x0262 of a
//// player in sight, how each sees the other appear, move and leave, the worn visuals one
//// sees of the other, and the first's reads when the second plays again, whichever order the
//// second's sprint and the map's create of it reach the first in.
//// Every wait is for bytes the server writes, with a deadline a passing test never
//// reaches. The tree, the logins and the players come from `game_wire_support`.

import bots/game_client
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/message/unit_movement
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/dict
import gleam/list
import gleam/result
import support/character_tables
import support/driven_time
import support/game_connection_support
import support/game_wire_support.{
  type Around, Around, TwoEntered, no_around,
  read_the_sprint_property_unless_the_create_lists_it, send_play,
  started_with_late_maps, two_players_enter, two_players_enter_one_map, unit_of,
}
import support/late_sends_support
import support/login_support
import tools/owned_test

/// The position a 0x638 of the unit `unit_id` ends at, which is the position of
/// its last kind 2 command.
fn moved_to(frame: Frame, unit_id: Int) -> #(Float, Float, Float) {
  assert frame.message_id == 0x0638 as "the frame is a 0x638"
  let assert Ok(relayed) = unit_movement.decode(frame.body) as "0x638 decodes"
  assert relayed.unit_id == unit_id
    && relayed.reset_movement == 0
    && relayed.kept == 0
  game_client.observe(
    others: dict.from_list([#(unit_id, #(0.0, 0.0, 0.0))]),
    frame:,
  )
  |> dict.get(unit_id)
  |> result.unwrap(#(0.0, 0.0, 0.0))
}

// Every frame the first client reads about the second player's unit comes from
// the second player's own connection, one sender, so its order is the BEAM's
// promise; the second's connection sends a move only to a player it has been
// told sees it, which the first's 0x262 of it shows it has. The only frame
// from another sender is the map's `Gone` when the second's connection ends, and
// the first's connection writes a move that lands after it as nothing.
// Whole server: two players on one map see each other appear, move and leave through the map's relay, which needs the map and two connections under a listener
pub fn two_players_on_one_map_see_each_other_appear_move_and_leave_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let TwoEntered(
    started:,
    first:,
    second:,
    second_character:,
    seen_second:,
    first_have:,
    second_have:,
    ..,
  ) = two_players_enter_one_map(time:)
  assert unit_of(seen_second) == 2
    as "the second player's unit is created for the first, by the second's own connection"
  // The second player moves five times at once; only the first sees it, each
  // move as the second's own connection sent it, in the order sent.
  list.each([0.0, 1.0, 2.0, 3.0, 4.0], fn(step) {
    game_client.send_world(
      game: second,
      message_id: 0x0637,
      body: game_client.moves_body(client_clock: 0x1234, commands: [
        game_client.position_command(x: 100.5 +. step, y: 50.25, z: -200.75),
      ]),
    )
  })
  let #(moves, first_have) =
    game_client.read_kept(game: first, have: first_have, count: 5)
  assert list.map(moves, fn(frame) { moved_to(frame, 2) })
    == [
      #(100.5, 50.25, -200.75),
      #(101.5, 50.25, -200.75),
      #(102.5, 50.25, -200.75),
      #(103.5, 50.25, -200.75),
      #(104.5, 50.25, -200.75),
    ]
    as "opcode.0x638: each move is sent to the viewer, in the order sent"
  let #(back, first_have) =
    second_camps_out_and_rejoins(
      first:,
      second:,
      second_character:,
      first_have:,
      second_have:,
      around_rejoin: no_around,
    )
  assert unit_of(back) == 3 as "a new unit, never an id given before"
  let first_have =
    read_the_sprint_property_unless_the_create_lists_it(
      game: first,
      have: first_have,
      created: back,
    )
  the_rejoined_player_moves_and_drops(first:, second:, first_have:)
  game_client.close(game: first)
  login_support.stop(started)
}

/// When the map's notice that the first sees the rejoined unit goes out, against that unit's
/// `Begin`, which starts its sprint.
type Notice {
  /// The notice waits at a gate until the unit has taken its `Begin`: the sprint starts with no
  /// viewer to tell, so the create lists it and no start follows.
  HeldUntilTheUnitBegins
  /// The notice goes out at once, and the real timing leaves the order open: the create
  /// lists the sprint, or lacks it and the start follows.
  Unheld
}

// The rejoined unit's sprint reaches the first before the map's create of the unit or after it,
// and either is right (`player_streams_test`: the sprint of a player is held once or not at all in
// every legal order). After the create the first reads the 0x7ff, 0x7f4 and the 0x93a of property
// 100; before it, the create lists Spell4 80529 and nothing of the sprint follows. The first reads
// the 0x93a only when its create lacks the sprint, so it waits for no frame the server will not send.
// Whole server: the rejoin in both orders of the second's sprint needs the map, the second connection and the first connection under a listener, since the order is between those three
pub fn two_players_rejoin_reads_the_sprint_property_only_when_the_create_does_not_list_it_in_both_orders_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([HeldUntilTheUnitBegins, Unheld], the_second_rejoins_with)
}

/// A world of two players, the second camps out and plays again, with the notice of sight of the
/// rejoined unit `notice` says; the first reads the create, the sprint if the create lacks it, then
/// the unit's move and its removal.
fn the_second_rejoins_with(notice: Notice) -> Nil {
  let time = driven_time.new()
  let gate = late_sends_support.new_gate()
  let started =
    started_with_late_maps(
      tables: character_tables.shared(),
      time:,
      maps_reach: late_sends_support.slowing_sight(hold: fn() {
        late_sends_support.wait_at(gate:)
      }),
    )
  let TwoEntered(
    first:,
    second:,
    second_character:,
    first_have:,
    second_have:,
    ..,
  ) = two_players_enter(started:, first_class: 4, level: 1)
  let around_rejoin = case notice {
    HeldUntilTheUnitBegins ->
      Around(
        before_second: fn() { late_sends_support.shut(gate:) },
        after_second_entry: fn() { late_sends_support.open(gate:) },
      )
    Unheld -> no_around
  }
  let #(back, first_have) =
    second_camps_out_and_rejoins(
      first:,
      second:,
      second_character:,
      first_have:,
      second_have:,
      around_rejoin:,
    )
  assert unit_of(back) == 3 as "a new unit, never an id given before"
  case notice {
    HeldUntilTheUnitBegins -> {
      let assert Ok(created) = game_client.player_created_in(frames: [back])
        as "the first frame after the rejoin is a player's create"
      assert list.any(created.tail.casts, fn(cast) {
        cast.spell4_id == game_connection_support.sprint_spell
      })
        as "the rejoined unit sprinted at its Begin before the map's notice reached it, so its create lists the sprint"
      assert list.any(created.tail.properties, fn(property) {
        property.property_id == 100
      })
        as "the create carries property 100, the move speed multiplier the sprint raises"
    }
    Unheld -> Nil
  }
  let first_have =
    read_the_sprint_property_unless_the_create_lists_it(
      game: first,
      have: first_have,
      created: back,
    )
  // The next frame is the move's 0x638, so no 0x93a, 0x7ff or 0x7f4 of the sprint follows the create.
  the_rejoined_player_moves_and_drops(first:, second:, first_have:)
  game_client.close(game: first)
  login_support.stop(started)
}

/// The second player camps out and plays again as a new unit, the first reading its unit go and
/// then the create of the new unit: gives that create and the bytes the first holds after it.
/// `around_rejoin` acts before the second's play is sent and once the second has read its entry
/// burst, as `Around` says for an entry.
fn second_camps_out_and_rejoins(
  first first: game_client.Game,
  second second: game_client.Game,
  second_character second_character: Int,
  first_have first_have: BitArray,
  second_have second_have: BitArray,
  around_rejoin around_rejoin: Around,
) -> #(Frame, BitArray) {
  // The second player camps out: the first sees its unit go, after its moves.
  game_client.send_world(game: second, message_id: 0x00BF, body: <<1>>)
  let #(_countdown, second_have) =
    game_client.read_message(
      game: second,
      have: second_have,
      message_id: 0x0092,
    )
  game_client.send_world(game: second, message_id: 0x00C0, body: <<>>)
  let #(left, second_have) = game_client.next(game: second, have: second_have)
  assert left.message_id == 0x0594
    as "the camp returns the client to character select"
  // The camp ends the second's sprint cast, which the first reads (0x7fe) before the unit goes.
  let #(gone, first_have) =
    game_client.read_message(game: first, have: first_have, message_id: 0x0355)
  assert gone.message_id == 0x0355 as "opcode.0x355: the unit is removed"
  let assert Ok(destroyed) = unit_destroyed.decode(gone.body)
  assert destroyed.unit_id == 2
  // It plays again as a new unit, which the first sees appear.
  game_client.send(game: second, message_id: 0x07E0, body: <<>>)
  let #(_list, second_have) =
    game_client.read_message(
      game: second,
      have: second_have,
      message_id: 0x0117,
    )
  around_rejoin.before_second()
  send_play(game: second, character_id: second_character)
  let #(_again, _second_have) =
    game_client.read_entry_kept(game: second, have: second_have)
  around_rejoin.after_second_entry()
  game_client.next(game: first, have: first_have)
}

/// The rejoined unit (3) moves and then its connection ends, which the first reads: the move as the
/// unit's connection sent it, then the unit's removal by the map's `Gone`.
fn the_rejoined_player_moves_and_drops(
  first first: game_client.Game,
  second second: game_client.Game,
  first_have first_have: BitArray,
) -> Nil {
  // The first's 0x262 of it shows the second's connection knows the first sees
  // it, so this move is sent to the first.
  game_client.send_world(
    game: second,
    message_id: 0x0637,
    body: game_client.moves_body(client_clock: 0x1235, commands: [
      game_client.position_command(x: 7.5, y: 8.5, z: 9.5),
    ]),
  )
  let #(moved_again, first_have) =
    game_client.next(game: first, have: first_have)
  assert moved_to(moved_again, 3) == #(7.5, 8.5, 9.5)
    as "the rejoined player's moves are sent to the run it joined"
  // The second player's client drops: its connection ends, sends nothing, and
  // the map tells the first's connection the unit is gone.
  game_client.close(game: second)
  let #(dropped, _first_have) =
    game_client.read_message(game: first, have: first_have, message_id: 0x0355)
  assert dropped.message_id == 0x0355
  let assert Ok(destroyed) = unit_destroyed.decode(dropped.body)
  assert destroyed.unit_id == 3
    as "the connection that drops is removed for the first player by the map's Gone"
}
