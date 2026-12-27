//// The target flag of a creature a player's area struck (`opcode.0x7f4.target_flags`), from
//// the press to the go's 0x7f4 on the game connection: an Engineer's Pulse Blast at a Beast,
//// every strike answered as a guarded creature answers a stun its interrupt armor stopped,
//// with no damage and no state, so the go lists no effect on it and only the area's choice
//// marks it.

import genesis_prime/connection/connection as game_connection
import genesis_prime/platform/step/step.{type ConnectionStep}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/unit/exchange.{type Request}
import gleam/list
import gleam/option.{None}
import support/fixture_tables
import support/game_connection_support as connection_support
import support/spell_tables
import tools/owned_test

const pulse_blast_base = 26_468

/// The Beast 3 m ahead (`game_connection_support.beast_appears`).
const beast = 40

/// Every strike the step told is answered as the guarded Beast's.
fn guarded(
  world: Nil,
  state state: game_connection.State,
  ms ms: Int,
  taken taken: ConnectionStep(Request),
) -> #(Nil, game_connection.State, List(ConnectionStep(Request))) {
  let #(state, steps) =
    list.fold(
      connection_support.strikes_told(taken),
      #(state, [taken]),
      fn(so_far, told) {
        let #(state, steps) = so_far
        let #(state, answered) =
          connection_support.at(
            state:,
            ms:,
            event: connection_support.answered(
              key: told.1,
              outcome: strike_tell.Immune(
                controls: [],
                armor_removed: 1,
                gates_passed: [],
                stack: None,
              ),
            ),
          )
        #(state, list.append(steps, [answered]))
      },
    )
  #(world, state, steps)
}

pub fn a_beast_the_area_chose_that_the_go_lists_nothing_on_has_target_flag_4_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _, pulse_blast) =
    connection_support.entered_with_server_proxies(
      class_id: 2,
      ability: pulse_blast_base,
      proxies: spell_tables.server_proxies(),
      tables: fixture_tables.shared(),
    )
  let #(state, _) =
    connection_support.at(
      state:,
      ms: 900,
      event: connection_support.beast_appears(unit_id: beast),
    )
  let #(_, _, steps) =
    connection_support.pressed_until_answered(
      state:,
      world: Nil,
      bag_index: pulse_blast,
      client_cast_id: 1,
      ms: 1000,
      until_ms: 2300,
      answer: guarded,
    )
  let named =
    list.flat_map(steps, fn(taken) { connection_support.written(taken:) })
    |> connection_support.gos_in
    |> list.flat_map(fn(go) { go.targets })
    |> list.filter(fn(target) { target.unit_id == beast })
  assert named != [] as "the Pulse Blast's gos name the Beast"
  assert list.all(named, fn(target) {
    target.effects == [] && target.flags == 4
  })
    as "no effect is listed on it, and the area that chose it marks it"
}
