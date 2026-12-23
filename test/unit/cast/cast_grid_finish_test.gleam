//// The cast rule's finish of a grid craft (`genesis_prime/unit/cast/cast.grid_finish`): the
//// client's 0x850, on the client's own rows, on a clock the test drives. Expected values come from
//// these places.
//// - `opcode.0x850` and `0x140399780`: the client casts the craft spell (Spell4 70386, GameFormula
////   417's dataint0, castTime 2500) and sends its cast id, the station and the recipe.
//// - `opcode.0x853` and `0x1405e6690`: a 0x853 clears the client's current craft, so a finish
////   cast that breaks or is refused tells none: the craft stays, unlike a plain craft's.
//// What the finish makes is the character's (`character_grid_craft_rule_test`), which hears the
//// cast's begin, its break and its last go.

import genesis_prime/data/message/cast_result
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/tradeskill_craft.{TradeskillCraft}
import genesis_prime/data/message/tradeskill_craft_result
import genesis_prime/data/message/tradeskill_grid_finish.{TradeskillGridFinish}
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/craft_spell
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type Effect, type State} as cast_state
import gleam/list
import support/fixture_tables
import tools/owned_test
import unit/cast/cast_support as support

const client_cast_id = 41

const pressed_at = 1000

/// Spell4 70386's castTime.
const cast_ms = 2500

const station = 5000

/// TradeskillSchematic2 272: a grid recipe of tradeskill 16.
const grid = 272

/// TradeskillSchematic2 1243: a plain recipe.
const plain = 1243

fn activations() -> activate.Activations {
  activate.activations(tables: fixture_tables.shared())
}

fn pressed(
  state state: State,
  client_cast_id client_cast_id: Int,
  verdict verdict: craft_spell.Verdict,
  at ms: Int,
) -> #(State, List(Effect)) {
  let assert Ok(taken) =
    cast.grid_finish(
      cast: state,
      press: TradeskillGridFinish(
        client_cast_id:,
        station_unit_id: station,
        schematic_id: grid,
      ),
      caster: support.caster(),
      activations: activations(),
      verdict:,
      now: support.at(ms:),
    )
    as "a 0x850 that fits the message is answered"
  taken
}

/// What the effects tell the character of the finish cast.
fn told(effects effects: List(Effect)) -> List(craft_spell.FinishCast) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.FinishTold(cast:) -> Ok(cast)
      _ -> Error(Nil)
    }
  })
}

/// The cast ids and stations of the last goes the effects raise.
fn landings(effects effects: List(Effect)) -> List(#(Int, Int)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      cast_state.Completed(from: cast_state.GridFinish(
        client_cast_id:,
        station_unit_id:,
      )) -> Ok(#(client_cast_id, station_unit_id))
      _ -> Error(Nil)
    }
  })
}

fn results(effects effects: List(Effect)) -> Int {
  list.length(support.decoded_in(
    effects:,
    message_id: tradeskill_craft_result.message_id,
    decode: tradeskill_craft_result.decode,
  ))
}

fn confirms(effects effects: List(Effect), id id: Int) -> Bool {
  list.map(
    support.decoded_in(
      effects:,
      message_id: spell_cast_confirmed.message_id,
      decode: spell_cast_confirmed.decode,
    ),
    fn(confirmed) { confirmed.client_cast_id },
  )
  == [id]
}

const broke = craft_spell.FinishCast(client_cast_id:, event: craft_spell.Broke)

pub fn a_finish_cast_that_breaks_or_is_refused_tells_no_0x853_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, started) =
    pressed(
      state: cast_state.new(),
      client_cast_id:,
      verdict: craft_spell.Buildable,
      at: pressed_at,
    )
  assert confirms(effects: started, id: client_cast_id)
    as "the press is accepted under the client's cast id"
  assert told(effects: started)
    == [
      craft_spell.FinishCast(
        client_cast_id:,
        event: craft_spell.Began(
          tradeskill_schematic2_id: grid,
          station_unit_id: station,
        ),
      ),
    ]
    as "the character is told the cast began on the recipe"
  let #(_, whole) =
    support.run_timers_until(
      state:,
      effects: started,
      from_ms: pressed_at,
      until_ms: pressed_at + cast_ms,
    )
  assert list.flat_map(whole, fn(step) { landings(effects: step.1) })
    == [#(client_cast_id, station)]
    as "the last go raises one landing"
  assert list.flat_map(whole, fn(step) { told(effects: step.1) }) == []
    && list.fold(whole, 0, fn(count, step) { count + results(effects: step.1) })
    == 0
    as "a cast that lands breaks nothing and tells no result of its own"
  let server_cast_id = support.pressed_id(effects: started)
  let ended = fn(why: String, ending: List(Effect)) {
    assert told(effects: ending) == [broke]
      as { why <> ": the character is told the cast broke" }
    assert results(effects: ending) == 0 as { why <> ": no 0x853" }
    assert landings(effects: ending) == [] as { why <> ": nothing lands" }
  }
  let assert Ok(#(_, cancelled)) =
    support.cancelled(
      state:,
      cast_id: server_cast_id,
      reason: cast_result.SpellCancelled,
      bit: 1,
      at: 1500,
    )
    as "the client's cancel of the waiting cast is taken"
  ended("a cancel", cancelled)
  ended(
    "a placement",
    cast.stopped_by_placement(
      cast: state,
      caster: support.caster(),
      now: support.at(ms: 1500),
    ).1,
  )
  ended(
    "a death",
    cast.died(
      cast: state,
      caster: support.dead_caster(),
      now: support.at(ms: 1500),
    ).1,
  )
  // A press the server does not build is refused with no 0x853 and no pin.
  let #(_, refused) =
    pressed(
      state: cast_state.new(),
      client_cast_id:,
      verdict: craft_spell.NotBuilt(why: "the recipe is no grid recipe"),
      at: pressed_at,
    )
  assert support.refusal_results(effects: refused)
    == [cast_result.to_value(cast_result.IllegalSpellCast)]
    as "a finish of a recipe the server does not build is refused"
  assert results(effects: refused) == 0 && told(effects: refused) == []
    as "with no 0x853, and no cast to tell of"
  // A second press while the first runs is refused by the live cast, again with no 0x853.
  let #(_, second) =
    pressed(
      state:,
      client_cast_id: client_cast_id + 1,
      verdict: craft_spell.Buildable,
      at: pressed_at + 100,
    )
  assert support.refusal_results(effects: second)
    == [cast_result.to_value(cast_result.SpellAlreadyCasting)]
  assert results(effects: second) == 0 && told(effects: second) == []
    as "with no 0x853 and no second pin"
  // The plain craft's cancel still tells 0x853, on the same spell.
  let assert Ok(#(plain_state, plain_started)) =
    cast.craft(
      cast: cast_state.new(),
      press: TradeskillCraft(
        client_cast_id:,
        station_unit_id: station,
        schematic_id: plain,
        count: 1,
      ),
      caster: support.caster(),
      activations: activations(),
      verdict: craft_spell.Buildable,
      now: support.at(ms: pressed_at),
    )
    as "a plain craft is answered"
  let assert Ok(#(_, plain_cancelled)) =
    support.cancelled(
      state: plain_state,
      cast_id: support.pressed_id(effects: plain_started),
      reason: cast_result.SpellCancelled,
      bit: 1,
      at: 1500,
    )
    as "the cancel is taken"
  assert results(effects: plain_cancelled) == 1
    && told(effects: plain_cancelled) == []
    as "a plain craft that ends without its go tells 0x853"
}
