//// The multi-hit roll of a player's strikes (`genesis_prime/unit/spell/strike`), run as
//// the pure rule it is. Expected values come from these places.
//// - The seed, a server choice: 12 bytes for each rolled unit (the critical hit, deflect
////   and glance rolls), the bytes of the other rolls, then one 4-byte word for each rolled
////   unit, its multi-hit roll, so that no older draw of a recorded seed moves. A tick and a
////   bot's blow roll one unit: 16 bytes, the multi-hit word last.
//// - A tick may carry an extra hit: the character sheet says a multi-hit is on "each
////   application of damage or healing" (LocalizedText 711608).
//// - The chance is GameFormula 1240 on property 154, the size GameFormula 1270 on property
////   112 (`0x140460670`, `0x140460a30`).

import genesis_prime/data/table/id.{Spell4EffectsId, Spell4Id}
import genesis_prime/platform/step/step.{Now}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/hit.{Rolls}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/spell_area.{DamageEffect}
import genesis_prime/unit/cast/state.{GoAsked} as cast_state
import genesis_prime/unit/sight/player_address
import genesis_prime/unit/spell/strike.{type Attacker, Attacker}
import gleam/float
import gleam/int
import gleam/list
import gleam/option
import gleam/set
import map/map_support
import shared/combat/rating_support
import support/place_support
import support/properties_support
import tools/owned_test
import unit/spell/strike_support

/// The seed of `count` words, the nth of which is the fraction n / 256.
fn words(count count: Int) -> BitArray {
  int.range(from: 1, to: count + 1, with: <<>>, run: fn(seed, n) {
    <<seed:bits, { n * 0x01000000 }:size(32)>>
  })
}

/// The rolls whose words are the nth of `words` for each n given.
fn rolls(
  crit crit: Int,
  deflect deflect: Int,
  glance glance: Int,
  multi multi: Int,
) -> hit.Rolls {
  let fraction = fn(n) { int.to_float(n) /. 256.0 }
  Rolls(
    crit: fraction(crit),
    deflect: fraction(deflect),
    glance: fraction(glance),
    multi: fraction(multi),
  )
}

/// The rolls and the offence of each creature strike told.
fn told(
  effects effects: List(strike.Effect),
) -> List(#(hit.Rolls, hit.Offence)) {
  list.map(strike_support.creatures_told(effects:), fn(told) {
    let #(_, _, strike_tell.Strike(striker:, offence:, ..)) = told
    let assert strike_tell.PlayerStriker(rolls:, ..) = striker
      as "a player's strike carries a player striker"
    #(rolls, offence)
  })
}

/// A blow of 100 with no stat term.
fn blow() -> spell_area.DamageEffect {
  DamageEffect(
    ..strike_support.damage_effect(),
    formula: damage.Formula(multiplier: 1.0, base: 100.0, parameters: []),
  )
}

fn tick() -> cast_state.TickAsked {
  cast_state.TickAsked(
    cast_id: 5,
    spell4_id: Spell4Id(58_591),
    effect_id: Spell4EffectsId(96_125),
    unit_id: 10,
    life: 3,
    go: 1,
    tick: 1,
    what: cast_state.StrikeWithBlow(blow: blow()),
  )
}

fn ticked(
  attacker attacker: Attacker,
  entropy entropy: BitArray,
) -> List(strike.Effect) {
  strike.begin_tick(
    strike: strike.new(),
    asked: tick(),
    attacker:,
    formulas: rating_support.formulas(),
    entropy:,
    now: Now(monotonic_ms: 1000, filetime: 0),
  ).1
}

fn bot_struck(entropy entropy: BitArray) -> List(strike.Effect) {
  strike.begin_bot(
    strike: strike.new(),
    asked: strike.BotAsked(
      cast_id: 5,
      bot_unit_id: 8,
      place: place_support.live_character_place(),
      unit_id: 10,
      life: 3,
    ),
    blow: blow(),
    area_effects: set.new(),
    attacker: strike_support.attacker(),
    formulas: rating_support.formulas(),
    entropy:,
    now: Now(monotonic_ms: 1000, filetime: 0),
  ).1
}

pub fn a_tick_may_carry_an_extra_hit_test() -> Nil {
  use <- owned_test.run(5000)
  assert strike.tick_entropy_needed(asked: tick()) == 16
  let attacker =
    Attacker(
      ..strike_support.attacker(),
      properties: properties_support.listing(level: 1, listed: [
        #(112, 0.3),
        #(154, 0.5),
      ]),
    )
  let assert [#(rolls, offence)] =
    told(effects: ticked(attacker:, entropy: words(count: 4)))
  assert float.loosely_equals(
    offence.multi_chance,
    with: 0.5,
    tolerating: 0.000001,
  )
  assert float.loosely_equals(
    offence.multi_size,
    with: 0.3,
    tolerating: 0.000001,
  )
  let assert hit.Landed(descriptions: [description], health:, ..) =
    hit.apply(
      target: damage.Vitals(
        health: 1000,
        max_health: 1000,
        shield: 0,
        max_shield: 0,
      ),
      absorbs: [],
      offence:,
      defence: hit.unprotected,
      rolls:,
      least_health: 0,
    )
  assert list.map(description.damage.hits, fn(entry) {
      #(entry.raw_damage, entry.amount)
    })
    == [#(30, 30)]
    as "the tick's 100 and its extra hit of 30"
  assert health == 870
}

pub fn the_multi_hit_word_moves_no_older_roll_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([1, 2, 3, 4], fn(count) {
    let units = list.take([10, 11, 12, 13], count)
    let selection =
      strike_support.selection(
        asked: GoAsked(
          cast_id: 5,
          phase: 0,
          spell4_id: Spell4Id(58_591),
          primary_target: 7,
          spent: option.None,
          started_at: strike_support.start_pose(),
          fired: False,
        ),
        units:,
        damaging: True,
      )
    assert strike.entropy_needed(
        selection:,
        caster: strike_support.caster_unit_id,
      )
      == count * 16
      as "12 bytes of rolls and one 4-byte word for each unit"
    let #(_, effects) =
      strike.begin(
        strike: strike.new(),
        selection:,
        attacker: strike_support.attacker(),
        formulas: rating_support.formulas(),
        entropy: words(count: count * 4),
        gate: strike_support.passes_all(),
        now: Now(monotonic_ms: 1000, filetime: 0),
      )
    assert list.map(told(effects:), fn(told) { told.0 })
      == list.index_map(units, fn(_, index) {
        rolls(
          crit: 3 * index + 1,
          deflect: 3 * index + 2,
          glance: 3 * index + 3,
          multi: 3 * count + index + 1,
        )
      })
      as "each unit's three older rolls where they were, its multi-hit word after all of them"
  })
  // Two creatures and a duel opponent, who is rolled after them.
  let selection =
    strike.Selection(
      ..strike_support.selection(
        asked: GoAsked(
          cast_id: 5,
          phase: 0,
          spell4_id: Spell4Id(58_591),
          primary_target: 7,
          spent: option.None,
          started_at: strike_support.start_pose(),
          fired: False,
        ),
        units: [10, 11],
        damaging: True,
      ),
      foe: option.Some(player_address.PlayerAddress(
        address: map_support.address(number: 40),
        unit_id: 40,
      )),
    )
  let #(_, effects) =
    strike.begin(
      strike: strike.new(),
      selection:,
      attacker: strike_support.attacker(),
      formulas: rating_support.formulas(),
      entropy: words(count: 12),
      gate: strike_support.passes_all(),
      now: Now(monotonic_ms: 1000, filetime: 0),
    )
  assert list.filter_map(effects, fn(effect) {
      case effect {
        strike.TellFoeStrike(
          tell: strike_tell.Strike(
            striker: strike_tell.PlayerStriker(rolls:, ..),
            ..,
          ),
          ..,
        ) -> Ok(rolls)
        _ -> Error(Nil)
      }
    })
    == [rolls(crit: 7, deflect: 8, glance: 9, multi: 12)]
    as "the opponent's three rolls and its word come after the creatures'"
  let one = rolls(crit: 1, deflect: 2, glance: 3, multi: 4)
  assert strike.tick_entropy_needed(asked: tick()) == 16
  assert list.map(
      told(effects: ticked(
        attacker: strike_support.attacker(),
        entropy: words(count: 4),
      )),
      fn(told) { told.0 },
    )
    == [one]
    as "a tick's word is the last of its 16 bytes"
  assert strike.bot_entropy_needed == 16
  assert list.map(told(effects: bot_struck(entropy: words(count: 4))), fn(told) {
      told.0
    })
    == [one]
    as "a bot's blow draws as a tick does"
}
