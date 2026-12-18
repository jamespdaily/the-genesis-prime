//// The cast rule's rapid transport cast (`genesis_prime/unit/cast/cast.rapid_transport`): the
//// client's 0x141 {TaxiNode id, cast id}, taken on the unit's verdict for the node, on the
//// client's own rows and a clock the test drives. Expected values come from these places.
//// - `opcode.0x141` (writer `0x14007ab80`): a 14-bit TaxiNode id and the client's own cast id,
////   which its counter never gives as 0 (`0x140c1e71c`); the client's lists show only nodes it
////   counts open (`CanRapidTransport`, `0x1404adfe0`), so a node its tables do not hold is bytes
////   the client never makes and the connection ends.
//// - GameFormula 1307: dataint0 Spell4 82922, the transport cast: castTime 5000, spellCoolDown
////   3600000, prerequisiteIdCasterCast 37806 (type 269, the Healthy Gaming state, refused only
////   while it is 2); dataint01 Spell4 82956, the token spell, whose effect the server does not
////   build, so its press is refused as not built (a marked guess: the client plays the token
////   spell while the transport is on cooldown).
//// - The result 330, `RapidTransport_Invalid` (`0x140520710`), is what the client's own text
////   names for a request the node's checks refuse; the verdict comes from `rapid_transport.decide`
////   (`rapid_transport_test`).
//// - A cast the caster ends before its go moves nobody: a cancel (0x801) or an interrupt the
////   rule knows (`cast.stopped_by_placement`, `cast.died`) cancels the go timer and clears the
////   cast, and a go that did not happen raises no `Completed`.
//// The character's reading of the go (the fare, the move) is in `rapid_transport_rule_test`, and
//// the whole path in `game_wire_rapid_transport_test`.

import genesis_prime/data/message/cast_result
import genesis_prime/data/message/rapid_transport_request.{RapidTransportRequest}
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/rapid_transport.{
  type Ride, InCombat, NotOpen, Ride, TooNear, UnknownNode,
}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Effect, type State} as cast_state
import gleam/list
import support/fixture_tables
import support/place_support
import tools/owned_test
import unit/cast/cast_support as support

/// A failure message: the case, then what was expected of it.
fn said(case_name: String, expected: String) -> String {
  case_name <> expected
}

/// The client's id of its first transport cast: its counter's next value, never 0.
const client_cast_id = 41

/// The time of the press, on the clock the test drives.
const pressed_at = 1000

/// Spell4 82922's castTime.
const cast_ms = 5000

/// The node of the ride: TaxiNode 195.
const node_id = 195

/// The result 330 of the client's table (`0x140520710`).
const rapid_transport_invalid = 330

fn activations() -> activate.Activations {
  activate.activations(tables: fixture_tables.shared())
}

/// The node's place: WorldLocation2 27040, in World 1061.
fn destination() -> Place {
  place_support.at(
    world_id: 1061,
    world_zone_id: 1843,
    x: 1650.125,
    y: -952.204345703125,
    z: 3746.7490234375,
  )
}

/// The ride the unit decided for the press.
fn ride() -> Ride {
  Ride(node_id:, place: destination(), fare: 38_170)
}

/// The client's 0x141, taken by the rule on the unit's verdict (or refused as a connection's end).
fn requested_by(
  state state: State,
  node_id node_id: Int,
  client_cast_id client_cast_id: Int,
  verdict verdict: Result(Ride, rapid_transport.Refusal),
  at ms: Int,
) -> Result(#(State, List(Effect)), cast_state.Refusal) {
  cast.rapid_transport(
    cast: state,
    press: RapidTransportRequest(taxi_node_id: node_id, client_cast_id:),
    verdict:,
    caster: support.caster(),
    activations: activations(),
    now: support.at(ms:),
  )
}

/// A 0x141 that the rule must answer, not end the connection for.
fn pressed(
  state state: State,
  client_cast_id client_cast_id: Int,
  verdict verdict: Result(Ride, rapid_transport.Refusal),
  at ms: Int,
) -> #(State, List(Effect)) {
  let assert Ok(taken) =
    requested_by(state:, node_id:, client_cast_id:, verdict:, at: ms)
    as "a 0x141 of a node the client lists is answered"
  taken
}

/// The first press of the transport by the default player, on an open node.
fn first_press() -> #(State, List(Effect)) {
  pressed(
    state: cast_state.new(),
    client_cast_id:,
    verdict: Ok(ride()),
    at: pressed_at,
  )
}

/// The refusal's name, for a failure message.
fn named(refusal: rapid_transport.Refusal) -> String {
  case refusal {
    TooNear -> "a node nearer than 200.0 units"
    NotOpen -> "a node that is not open"
    InCombat -> "a press in combat"
    UnknownNode -> "an unknown node"
  }
}

/// The rides the effects raise as a transport's go, in order.
fn rides(effects effects: List(Effect)) -> List(Ride) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.Completed(from: cast_state.RapidTransport(ride:, ..)) ->
        Ok(ride)
      _ -> Error(Nil)
    }
  })
}

/// The cast each transport go raises with its ride: the client's cast id and the Spell4 id, which
/// the character refuses a last go it cannot pay by.
fn go_casts(effects effects: List(Effect)) -> List(#(Int, Int)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.Completed(from: cast_state.RapidTransport(
        client_cast_id:,
        spell4_id:,
        ..,
      )) -> Ok(#(client_cast_id, spell4_id))
      _ -> Error(Nil)
    }
  })
}

/// The rides the timers' steps raise, with the time of each step.
fn rides_of(steps steps: List(#(Int, List(Effect)))) -> List(#(Int, Ride)) {
  list.flat_map(steps, fn(step) {
    list.map(rides(effects: step.1), fn(ride) { #(step.0, ride) })
  })
}

/// Whether the effects confirm a cast under the client's cast id.
fn confirms(
  effects effects: List(Effect),
  client_cast_id client_cast_id: Int,
) -> Bool {
  list.map(
    support.decoded_in(
      effects:,
      message_id: spell_cast_confirmed.message_id,
      decode: spell_cast_confirmed.decode,
    ),
    fn(confirmed) { confirmed.client_cast_id },
  )
  == [client_cast_id]
}

pub fn rapid_transport_unknown_node_ends_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  // A node the tables do not hold (the unit's verdict is `UnknownNode`) is bytes the client
  // never makes: the rule refuses it as the connection's end, naming the node.
  assert requested_by(
      state: cast_state.new(),
      node_id: 99_999,
      client_cast_id:,
      verdict: Error(UnknownNode),
      at: pressed_at,
    )
    == Error(cast_state.UnknownTransportNode(node_id: 99_999))
    as "a node the client's tables do not hold ends the connection"
  // The client's counter never gives 0 (`0x140c1e71c`), as for any cast it sends.
  assert requested_by(
      state: cast_state.new(),
      node_id:,
      client_cast_id: 0,
      verdict: Ok(ride()),
      at: pressed_at,
    )
    == Error(cast_state.NoClientCastId)
    as "a cast id of 0 is refused as no client cast id"
  // A node the checks refuse is answered, never the connection's end.
  list.each([TooNear, NotOpen, InCombat], fn(refusal) {
    let assert Ok(_) =
      requested_by(
        state: cast_state.new(),
        node_id:,
        client_cast_id:,
        verdict: Error(refusal),
        at: pressed_at,
      )
      as "a node the checks refuse is answered with a frame"
  })
}

pub fn rapid_transport_casts_spell_of_game_formula_1307_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, started) = first_press()
  assert confirms(effects: started, client_cast_id:)
    as "the press is accepted with one 0x7fd under the client's own cast id"
  assert support.pressed_id(effects: started) > 0
    as "and the unit mints the server's cast id"
  assert list.map(support.started_told(effects: started), fn(start) { start.0 })
    == [82_922]
    as "the cast is of Spell4 82922, GameFormula 1307's dataint0, told to the map"
  assert rides(effects: started) == []
    as "the press moves nobody: the ride is the cast's last go"
  // One millisecond short of the cast's 5000 ms nothing has gone.
  let #(_, early) =
    support.run_timers_until(
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: pressed_at + cast_ms - 1,
    )
  assert rides_of(steps: early) == []
    as "Spell4 82922's castTime is 5000: nothing goes before it has run"
  // At its end the cast's go raises the ride, once.
  let #(_, all) =
    support.run_timers_until(
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: pressed_at + cast_ms,
    )
  assert rides_of(steps: all) == [#(pressed_at + cast_ms, ride())]
    as "the last go, at the end of the 5000 ms, raises one ride"
  assert list.flat_map(all, fn(step) { go_casts(effects: step.1) })
    == [#(client_cast_id, 82_922)]
    as "the go carries the client's cast id and the Spell4 id of the cast, for a refusal of the fare"
}

pub fn rapid_transport_token_spell_is_refused_as_unbuilt_test() -> Nil {
  use <- owned_test.run(60_000)
  // The transport spell (82922) carries a cooldown of 3600000 ms from its go. While it runs, the
  // client plays the token spell, GameFormula 1307's dataint01 (82956), whose fare is not built:
  // the press is refused as not built with IllegalSpellCast, starts no timer and confirms no
  // cast.
  let #(state, started) = first_press()
  let go_ms = pressed_at + cast_ms
  let #(went, steps) =
    support.run_timers_until(
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: go_ms,
    )
  assert rides_of(steps:) == [#(go_ms, ride())]
    as "the first press goes at the end of its cast"
  let #(_, token) =
    pressed(
      state: went,
      client_cast_id: client_cast_id + 1,
      verdict: Ok(ride()),
      at: go_ms + 1000,
    )
  assert support.refusal_results(effects: token)
    == [cast_result.to_value(cast_result.IllegalSpellCast)]
    as "a press while the transport's cooldown runs is refused with IllegalSpellCast"
  assert support.started_timers(effects: token) == []
    && !confirms(effects: token, client_cast_id: client_cast_id + 1)
    as "and starts no cast"
  // When the 3,600,000 ms have run the transport is ready again.
  let #(_, ready) =
    pressed(
      state: went,
      client_cast_id: client_cast_id + 1,
      verdict: Ok(ride()),
      at: go_ms + 3_600_000,
    )
  assert confirms(effects: ready, client_cast_id: client_cast_id + 1)
    && support.refusal_results(effects: ready) == []
    as "3,600,000 ms after the go the transport starts again"
}

pub fn rapid_transport_node_refusal_answers_0x7fc_with_330_test() -> Nil {
  use <- owned_test.run(10_000)
  // Each refusal of the node's checks is answered with a 0x7fc of the client's 330,
  // RapidTransport_Invalid, and starts nothing.
  list.each([TooNear, NotOpen, InCombat], fn(refusal) {
    let #(after, effects) =
      pressed(
        state: cast_state.new(),
        client_cast_id:,
        verdict: Error(refusal),
        at: pressed_at,
      )
    assert support.refusal_results(effects:) == [rapid_transport_invalid]
      as said(named(refusal), ": answered with 330")
    assert support.started_timers(effects:) == []
      && !confirms(effects:, client_cast_id:)
      as "and starts no cast"
    // Nothing is held: the next press, on an open node, starts.
    let #(_, next) =
      pressed(
        state: after,
        client_cast_id: client_cast_id + 1,
        verdict: Ok(ride()),
        at: pressed_at + 1,
      )
    assert confirms(effects: next, client_cast_id: client_cast_id + 1)
      as "a refused press holds no cast and no cooldown"
  })
}

pub fn rapid_transport_repeated_cast_id_is_dropped_and_second_press_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(running, _) = first_press()
  // The same press twice (the same cast id) is dropped as a repeat: nothing starts, nothing is
  // refused to the client.
  let #(_, repeated) =
    pressed(
      state: running,
      client_cast_id:,
      verdict: Ok(ride()),
      at: pressed_at + 100,
    )
  assert support.started_timers(effects: repeated) == []
    && support.refusal_results(effects: repeated) == []
    && !confirms(effects: repeated, client_cast_id:)
    as "a repeat of the same cast id starts nothing and tells the client nothing"
  // A second press under a new cast id while the first cast runs is refused, as any second
  // press of the caster's is.
  let #(_, second) =
    pressed(
      state: running,
      client_cast_id: client_cast_id + 1,
      verdict: Ok(ride()),
      at: pressed_at + 100,
    )
  assert support.refusal_results(effects: second)
    == [cast_result.to_value(cast_result.SpellAlreadyCasting)]
    as "a second press during the cast is refused with SpellAlreadyCasting"
  assert support.started_timers(effects: second) == []
    && !confirms(effects: second, client_cast_id: client_cast_id + 1)
    as "and starts no second cast"
}

/// A cast ended before its go moves nobody and tells the character nothing, however it is ended:
/// the go timer is cancelled and the cast is gone, so a timer that still fires finds no cast to
/// raise the ride.
pub fn rapid_transport_interrupted_cast_tells_character_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, started) = first_press()
  let server_cast_id = support.pressed_id(effects: started)
  let assert Ok(#(cancelled_state, cancelled)) =
    support.cancelled(
      state:,
      cast_id: server_cast_id,
      reason: cast_result.SpellCancelled,
      bit: 1,
      at: 3000,
    )
    as "the client's cancel of the waiting cast is taken"
  assert rides(effects: cancelled) == [] as "a cancel raises no ride"
  assert support.cancelled_timers(effects: cancelled) != []
    as "and cancels the cast's go timer"
  let #(_, after_cancel) =
    support.run_timers_until(
      state: cancelled_state,
      effects: started,
      from_ms: pressed_at,
      until_ms: pressed_at + cast_ms + 10_000,
    )
  assert rides_of(steps: after_cancel) == []
    as "a go timer that still fires after the cancel finds no cast: no ride"
  // The interrupts the rule knows end the cast the same way.
  let ended = fn(why: String, end: fn(State) -> #(State, List(Effect))) {
    let #(ended_state, ending) = end(state)
    assert rides(effects: ending) == [] as said(why, ": the end raises no ride")
    assert support.cancelled_timers(effects: ending) != []
      as said(why, ": the go timer is cancelled")
    let #(_, late) =
      support.run_timers_until(
        state: ended_state,
        effects: started,
        from_ms: pressed_at,
        until_ms: pressed_at + cast_ms + 10_000,
      )
    assert rides_of(steps: late) == []
      as said(why, ": a go timer that still fires finds no cast")
  }
  ended("stopped by a placement (the player moved)", fn(state) {
    cast.stopped_by_placement(
      cast: state,
      caster: support.caster(),
      now: support.at(ms: 3000),
    )
  })
  ended("the player died", fn(state) {
    cast.died(
      cast: state,
      caster: support.dead_caster(),
      now: support.at(ms: 3000),
    )
  })
}

pub fn rapid_transport_last_go_tells_character_fare_and_place_test() -> Nil {
  use <- owned_test.run(60_000)
  // The last go raises one `Completed` that holds the ride the unit decided at the press: the
  // node, the fare and the node's place, which the character charges and moves to.
  let #(state, started) = first_press()
  let #(_, steps) =
    support.run_timers_until(
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: pressed_at + cast_ms + 10_000,
    )
  let assert [#(_, raised)] = rides_of(steps:)
    as "the go raises one ride, and no later step raises another"
  assert raised.node_id == node_id as "the ride names TaxiNode 195"
  assert raised.fare == 38_170 as "the ride holds the fare of the press"
  place_support.assert_place(
    place: raised.place,
    world: 1061,
    zone: 1843,
    x: 1650.125,
    y: -952.204345703125,
    z: 3746.7490234375,
    reason: "the ride holds the node's place",
  )
}
