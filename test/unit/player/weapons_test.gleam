//// The weapons toggle on the unit (`genesis_prime/unit/take`, the intent `ToggledWeapons`), taken
//// as the unit's rule takes it. Expected values come from these places.
//// - `opcode.0x177`: the body is one bit, 1 to sheathe and 0 to draw, which the client has already
////   applied to its own unit, so the sender is told nothing.
//// - `unit.weapon_sheathed` (`0x140470650`) and `ApplyUnitStat` (`0x1403d9a60`) case 15: the
////   sheathed state is the unit's stat 15, which a 0x938 sets on a viewer's unit and a 0x262 carries
////   to a viewer created later.
//// - The decisions of the issue (2026-12-11): the server stores the bit as the unit's stat 15,
////   tells each viewer, never resets it itself, and a ghost's toggle changes nothing and tells nobody.

import genesis_prime/data/message/toggle_weapons.{ToggleWeapons}
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/exchange
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import gleam/list
import root/unit_take_support
import tools/owned_test
import unit/life/player_life_support

fn toggled(
  state state: unit_state.State,
  sheathe sheathe: Int,
) -> #(unit_state.State, List(Out)) {
  unit_take_support.take(
    state:,
    input: unit_input.Intended(
      intent: intent_unit.ToggledWeapons(toggle: ToggleWeapons(sheathe:)),
    ),
  )
}

fn stored(state state: unit_state.State) -> Result(Int, Nil) {
  unit_fields.stat(tail: state.unit.tail, stat_id: unit_fields.sheathed_stat)
}

/// The news the outs tell the map about the player's unit, in order.
fn told(outs outs: List(Out)) -> List(unit_news.News) {
  list.filter_map(outs, fn(out) {
    case out {
      out.TellMap(request: connection_exchange.AskGame(exchange.TellMap(told: map_message.PlayerBroadcast(
        news:,
        ..,
      )))) -> Ok(news.news)
      _ -> Error(Nil)
    }
  })
}

pub fn the_sheathe_bit_sets_stat_15_on_the_unit_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(drawn, _) = toggled(state: unit_take_support.entered(), sheathe: 0)
  assert stored(state: drawn) == Ok(0)
    as "opcode.0x177: bit 0 draws, so stat 15 is 0"
  let #(sheathed, outs) = toggled(state: drawn, sheathe: 1)
  assert stored(state: sheathed) == Ok(1)
    as "opcode.0x177: bit 1 sheathes, so stat 15 is 1"
  assert told(outs:) == [unit_news.Sheathed(sheathed: True)]
    as "each viewer is told the new state"
  assert out.frames(outs:) == []
    as "the client applied it at once (0x1404da9d0), so the sender is told nothing"
  let #(again, outs) = toggled(state: sheathed, sheathe: 1)
  assert stored(state: again) == Ok(1)
  assert told(outs:) == [unit_news.Sheathed(sheathed: True)]
    as "a repeated bit still tells the viewers: the server does not compare"
  let #(drawn_again, outs) = toggled(state: again, sheathe: 0)
  assert stored(state: drawn_again) == Ok(0)
  assert told(outs:) == [unit_news.Sheathed(sheathed: False)]
    as "a draw tells the viewers a 0"
  assert out.frames(outs:) == []
  Nil
}

pub fn a_combat_end_does_not_reset_a_drawn_weapon_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(drawn, _) = toggled(state: unit_take_support.entered(), sheathe: 0)
  let sent = fn(unit: unit_state.State, fight) {
    unit_take_support.take(
      state: unit,
      input: unit_input.Sent(
        address: unit.address,
        sent: exchange.SentByFoe(fight:),
      ),
    ).0
  }
  let fighting = sent(drawn, strike_tell.Threatened(unit_id: 9, life: 3))
  assert stored(state: fighting) == Ok(0)
    as "a fight does not touch the stat: the client's own sheathe is the client's"
  let over = sent(fighting, strike_tell.Released(unit_id: 9))
  assert stored(state: over) == Ok(0)
    as "the end of the combat leaves the drawn weapon drawn: the server's own 0x89a never resets the stored bit"
  Nil
}

pub fn a_ghost_toggle_changes_nothing_and_tells_nobody_test() -> Nil {
  use <- owned_test.run(10_000)
  let entered = unit_take_support.entered()
  let #(_, alive_outs) = toggled(state: entered, sheathe: 0)
  assert told(outs: alive_outs) == [unit_news.Sheathed(sheathed: False)]
    as "the same toggle of a living player is told, so the silence below is the ghost's"
  let ghost = unit_state.State(..entered, life: player_life_support.dead())
  let #(after, outs) = toggled(state: ghost, sheathe: 0)
  assert stored(state: after) == stored(state: ghost)
    as "a dead player's toggle changes nothing: the stat stays as it was"
  assert outs == [] as "and it tells nobody"
  let #(after, outs) = toggled(state: ghost, sheathe: 1)
  assert stored(state: after) == stored(state: ghost)
  assert outs == []
  Nil
}
