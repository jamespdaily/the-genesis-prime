//// The cast rule's craft cast (`genesis_prime/unit/cast/cast.craft`): a press of Craft at a
//// station, the client's 0x852, on the client's own rows, on a clock the test drives. Expected
//// values come from these places.
//// - `opcode.0x852`, writer 0x1405a1970 (CraftItem): the client casts Spell4 70386 on its own
////   (GameFormula 417's dataint0; castTime 2500, one effect, Spell4Effects 178474 of type 49) and
////   sends its cast id, the station's unit id, the schematic and the count. It waits for the
////   server's start of the cast (0x7FD), and for the 0x853 that clears the craft it keeps
////   pending (`opcode.0x853`); only that message clears it.
//// - `opcode.0x852` lines on the client's own senders: a cast id of 0 is the start of a craft
////   that carries no cast, a circuit craft's (TradeskillSchematic2 5617), which the cast rule
////   raises for the character at once; a plain recipe has none and is logged. A schematic with
////   no TradeskillSchematic2 row, a count of 0, a count above 10 (GameFormula 1091's, the most
////   the client asks for, `0x1405e47c0`; the character holds the recipe's own limit) and a
////   schematic that is not plain (flags bit 8 clear, or tradeskill 22) are bytes the client's
////   own craft button does not make for a plain recipe, so the press is refused with
////   IllegalSpellCast (285).
//// - Every craft that ends without its last go (a refused press, a cancel 0x801, an interrupt,
////   the caster's death) tells the client 0x853 with pass 0, item 0, experience 0 and count 0:
////   a marked guess from the client's Lua (`TradeskillSchematics.lua:577-580`,
////   `CraftingResume.lua:58-70`, `CraftingSummaryScreen.lua:138`), since the pending craft would
////   otherwise stay held.
//// - A cast the caster ends before its last go raises no `Completed`: a cancel or an interrupt the
////   rule knows (`cast.stopped_by_placement`, `cast.died`) cancels the go timer and clears the
////   cast.
//// The materials, the output and the saved result are the character's (`character_craft_rule_test`).

import genesis_prime/data/message/cast_result
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/tradeskill_craft.{TradeskillCraft}
import genesis_prime/data/message/tradeskill_craft_result.{
  type TradeskillCraftResult,
}
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/craft_spell
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Effect, type State} as cast_state
import gleam/list
import support/fixture_tables
import tools/owned_test
import unit/cast/cast_support as support

/// The client's id of its first craft cast: its counter's next value, never 0 for a cast.
const client_cast_id = 41

/// The time of the press, on the clock the test drives.
const pressed_at = 1000

/// Spell4 70386's castTime.
const cast_ms = 2500

/// The station's unit id the client sends.
const station = 5000

/// TradeskillSchematic2 1243: a plain tradeskill 16 recipe of tier 1 (flags 8).
const plain = 1243

fn activations() -> activate.Activations {
  activate.activations(tables: fixture_tables.shared())
}

fn press_of(
  client_cast_id client_cast_id: Int,
  schematic schematic: Int,
  count count: Int,
) -> tradeskill_craft.TradeskillCraft {
  TradeskillCraft(
    client_cast_id:,
    station_unit_id: station,
    schematic_id: schematic,
    count:,
  )
}

/// The client's 0x852, taken by the rule (or refused as a connection's end).
fn crafted_by(
  state state: State,
  caster caster: cast_state.Caster,
  press press: tradeskill_craft.TradeskillCraft,
  at ms: Int,
) -> Result(#(State, List(Effect)), cast_state.Refusal) {
  cast.craft(
    cast: state,
    press:,
    caster:,
    activations: activations(),
    verdict: craft_spell.verdict(
      tables: fixture_tables.shared(),
      schematic_id: press.schematic_id,
      count: press.count,
    ),
    now: support.at(ms:),
  )
}

/// A 0x852 that the rule must answer, not end the connection for.
fn pressed(
  state state: State,
  press press: tradeskill_craft.TradeskillCraft,
  at ms: Int,
) -> #(State, List(Effect)) {
  let assert Ok(taken) =
    crafted_by(state:, caster: support.caster(), press:, at: ms)
    as "a 0x852 that fits the message is answered"
  taken
}

fn first_press() -> #(State, List(Effect)) {
  pressed(
    state: cast_state.new(),
    press: press_of(client_cast_id:, schematic: plain, count: 1),
    at: pressed_at,
  )
}

/// The crafts the effects raise as a cast's last go: the station, the recipe and the count.
fn crafts(effects effects: List(Effect)) -> List(#(Int, Int, Int)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.Completed(from: cast_state.Craft(
        station_unit_id:,
        schematic_id:,
        count:,
      )) -> Ok(#(station_unit_id, schematic_id, count))
      _ -> Error(Nil)
    }
  })
}

/// The crafts the timers' steps raise, with the time of each step.
fn crafts_of(
  steps steps: List(#(Int, List(Effect))),
) -> List(#(Int, #(Int, Int, Int))) {
  list.flat_map(steps, fn(step) {
    list.map(crafts(effects: step.1), fn(raised) { #(step.0, raised) })
  })
}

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

/// The 0x853 the effects write.
fn results(effects effects: List(Effect)) -> List(TradeskillCraftResult) {
  support.decoded_in(
    effects:,
    message_id: tradeskill_craft_result.message_id,
    decode: tradeskill_craft_result.decode,
  )
}

/// The 0x853 of a craft that ended without its go: pass 0, no item, no experience, no returned
/// material, for the schematic the press asked for.
fn without_a_go(schematic schematic: Int) -> TradeskillCraftResult {
  tradeskill_craft_result.TradeskillCraftResult(
    pass: 0,
    schematic_id: schematic,
    item2_id: 0,
    field_4: 0,
    hot_or_cold: 3,
    direction: 0,
    experience: 0,
    returned_materials: [],
  )
}

pub fn a_craft_press_runs_the_70386_cast_and_raises_crafted_at_the_last_go_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, started) = first_press()
  assert confirms(effects: started, client_cast_id:)
    as "the press is accepted with one 0x7fd under the client's own cast id"
  assert list.map(support.started_told(effects: started), fn(start) { start.0 })
    == [70_386]
    as "the cast is of Spell4 70386, GameFormula 417's dataint0, told to the map"
  assert crafts(effects: started) == []
    as "the press makes nothing: the craft is the cast's last go"
  assert results(effects: started) == []
    as "and tells no result: the 0x853 follows the character's judgement of the go"
  let #(_, early) =
    support.run_timers_until(
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: pressed_at + cast_ms - 1,
    )
  assert crafts_of(steps: early) == []
    as "Spell4 70386's castTime is 2500: nothing is raised before it has run"
  let #(_, all) =
    support.run_timers_until(
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: pressed_at + cast_ms,
    )
  assert crafts_of(steps: all)
    == [#(pressed_at + cast_ms, #(station, plain, 1))]
    as "the last go, at the end of the 2500 ms, raises one craft of the station's recipe"
  assert list.flat_map(all, fn(step) { results(effects: step.1) }) == []
    as "a craft that reached its go tells no pass-0 result from the cast: the character tells the result"
}

pub fn a_craft_that_ends_without_its_go_takes_nothing_and_tells_0x853_pass_0_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, started) = first_press()
  let server_cast_id = support.pressed_id(effects: started)
  // The client's cancel 0x801 of the waiting cast.
  let assert Ok(#(cancelled_state, cancelled)) =
    support.cancelled(
      state:,
      cast_id: server_cast_id,
      reason: cast_result.SpellCancelled,
      bit: 1,
      at: 1500,
    )
    as "the client's cancel of the waiting cast is taken"
  assert crafts(effects: cancelled) == [] as "a cancel raises no craft"
  assert results(effects: cancelled) == [without_a_go(schematic: plain)]
    as "a cancel tells 0x853 with pass 0, so the client's pending craft clears"
  assert support.cancelled_timers(effects: cancelled) != []
    as "and cancels the cast's go timer"
  let #(_, after_cancel) =
    support.run_timers_until(
      state: cancelled_state,
      effects: started,
      from_ms: pressed_at,
      until_ms: pressed_at + cast_ms + 10_000,
    )
  assert crafts_of(steps: after_cancel) == []
    && list.flat_map(after_cancel, fn(step) { results(effects: step.1) }) == []
    as "a go timer that still fires after the cancel finds no cast: nothing is raised or told twice"
  // The interrupts the rule knows end the cast the same way.
  let ended = fn(why: String, end: fn(State) -> #(State, List(Effect))) {
    let #(ended_state, ending) = end(state)
    assert crafts(effects: ending) == []
      as { why <> ": the end raises no craft" }
    assert results(effects: ending) == [without_a_go(schematic: plain)]
      as { why <> ": the end tells 0x853 with pass 0" }
    assert support.cancelled_timers(effects: ending) != []
      as { why <> ": the go timer is cancelled" }
    ended_state
  }
  ended("stopped by a placement (the player moved)", fn(state) {
    cast.stopped_by_placement(
      cast: state,
      caster: support.caster(),
      now: support.at(ms: 1500),
    )
  })
  ended("the player died", fn(state) {
    cast.died(
      cast: state,
      caster: support.dead_caster(),
      now: support.at(ms: 1500),
    )
  })
  // A craft after a cancel is accepted and runs to its go: nothing was held back.
  let #(again, again_started) =
    pressed(
      state: cancelled_state,
      press: press_of(
        client_cast_id: client_cast_id + 1,
        schematic: plain,
        count: 1,
      ),
      at: 2000,
    )
  assert confirms(effects: again_started, client_cast_id: client_cast_id + 1)
    as "a second craft press after a cancel is accepted"
  let #(_, finished) =
    support.run_timers_until(
      state: again,
      effects: again_started,
      from_ms: 2000,
      until_ms: 2000 + cast_ms,
    )
  assert crafts_of(steps: finished) == [#(2000 + cast_ms, #(station, plain, 1))]
    as "and raises its craft at its own go"
  // A press the rule refuses (a recipe it does not build) tells 0x853 with pass 0 at the press.
  let #(_, refused) =
    pressed(
      state:,
      press: press_of(
        client_cast_id: client_cast_id + 1,
        schematic: 32_000,
        count: 1,
      ),
      at: 1200,
    )
  assert results(effects: refused) == [without_a_go(schematic: 32_000)]
    as "a refused press tells 0x853 with pass 0 too"
}

pub fn a_craft_press_the_client_would_not_send_is_refused_with_0x7fc_285_and_cast_id_0_starts_a_circuit_test() -> Nil {
  use <- owned_test.run(60_000)
  let illegal = [cast_result.to_value(cast_result.IllegalSpellCast)]
  let refused = fn(name: String, press: tradeskill_craft.TradeskillCraft) {
    let #(_, effects) = pressed(state: cast_state.new(), press:, at: pressed_at)
    assert support.refusal_results(effects:) == illegal
      as { name <> ": the press is refused with 0x7fc 285, IllegalSpellCast" }
    assert results(effects:) == [without_a_go(schematic: press.schematic_id)]
      as {
        name <> ": and 0x853 with pass 0 tells the client the craft is over"
      }
    assert support.started_timers(effects:) == []
      && !confirms(effects:, client_cast_id: press.client_cast_id)
      as { name <> ": no cast starts" }
  }
  refused(
    "a schematic with no row",
    press_of(client_cast_id:, schematic: 32_000, count: 1),
  )
  // A schematic id of more than 15 bits has no 0x853 either: the result's field cannot hold it.
  let #(_, oversized) =
    pressed(
      state: cast_state.new(),
      press: press_of(client_cast_id:, schematic: 999_999_999, count: 1),
      at: pressed_at,
    )
  assert support.refusal_results(effects: oversized) == illegal
    && results(effects: oversized) == []
    as "a schematic id beyond 15 bits is refused with 0x7fc 285 and no 0x853"
  refused("a count of 0", press_of(client_cast_id:, schematic: plain, count: 0))
  refused(
    "a count of 11",
    press_of(client_cast_id:, schematic: plain, count: 11),
  )
  // TradeskillSchematic2 277 is of flags 0: not plain.
  refused(
    "a recipe of flags 0",
    press_of(client_cast_id:, schematic: 277, count: 1),
  )
  // A cast id of 0 starts a circuit craft: the character is told at once, with no cast.
  let #(after, effects) =
    pressed(
      state: cast_state.new(),
      press: press_of(client_cast_id: 0, schematic: 5617, count: 1),
      at: pressed_at,
    )
  assert after == cast_state.new() as "a cast id of 0 changes no state"
  assert crafts(effects:) == [#(station, 5617, 1)]
    as "the circuit craft's start reaches the character"
  assert support.refusal_results(effects:) == []
    && results(effects:) == []
    && support.started_timers(effects:) == []
    as "a cast id of 0 gets no 0x7fc, no 0x853 and no cast"
  // A plain recipe is never crafted without its cast.
  let #(after, effects) =
    pressed(
      state: cast_state.new(),
      press: press_of(client_cast_id: 0, schematic: plain, count: 1),
      at: pressed_at,
    )
  assert after == cast_state.new() && crafts(effects:) == []
  assert support.refusal_results(effects:) == []
    && results(effects:) == []
    && support.started_timers(effects:) == []
  assert list.any(effects, fn(effect) {
    case effect {
      cast_state.Log(..) -> True
      _ -> False
    }
  })
    as "a plain recipe's cast id of 0 is logged"
  // A second 0x852 under a new cast id while the first cast runs is refused by the live cast, as
  // any second press of the caster's is.
  let #(running, _) = first_press()
  let #(_, second) =
    pressed(
      state: running,
      press: press_of(
        client_cast_id: client_cast_id + 1,
        schematic: plain,
        count: 1,
      ),
      at: pressed_at + 100,
    )
  assert support.refusal_results(effects: second)
    == [cast_result.to_value(cast_result.SpellAlreadyCasting)]
    as "a second craft press during the cast is refused with SpellAlreadyCasting"
  assert support.started_timers(effects: second) == []
    && !confirms(effects: second, client_cast_id: client_cast_id + 1)
    as "and starts no second cast"
  // A guess: the client keeps the one pending craft its press set, and only a 0x853 clears it.
  assert results(effects: second) == [without_a_go(schematic: plain)]
    as "and 0x853 with pass 0 tells the client that press is over"
  // The same press twice (the same cast id) is dropped as a repeat, which starts nothing.
  let #(state, _) = first_press()
  let #(_, repeated) =
    pressed(
      state:,
      press: press_of(client_cast_id:, schematic: plain, count: 1),
      at: pressed_at + 100,
    )
  assert support.started_timers(effects: repeated) == []
    && results(effects: repeated) == []
    as "a repeat of the same cast id starts nothing and tells nothing"
}
