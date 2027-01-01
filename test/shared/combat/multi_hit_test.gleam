//// A strike's extra hit, the multi-hit (`genesis_prime/shared/combat/hit`), and who reads
//// it, as pure rules. Expected values come from these places.
//// - The extra hit is one entry of the description's `hits`: raw damage, amount, overheal,
////   absorption, shield, glance, overkill and a kind, 2 for a hit (`opcode.0x7f4.hit_entry`).
////   The main fields are the main hit's alone and the one killed bit serves both
////   (`multi_hit.main_fields`).
//// - The server's choices, none of them in the client: the extra hit is the size times the
////   main hit's damage before critical and glance, is never critical, never glances, is
////   mitigated and soaked as a hit is, and lands after the main hit of its blow. One roll
////   for a strike, a comparison as the critical roll's.
//// - A duel ends at 1 health, this server's marked guess.

import genesis_prime/data/message/spell_hit_entry.{
  type SpellHitEntry, SpellHitEntry,
}
import genesis_prime/data/table/id.{Spell4EffectsId}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/hit.{
  type Offence, Blow, Defence, Deflected, Landed, Offence, Rolls, Worked,
}
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/creature/creature_fight
import gleam/list
import shared/creature/spawn_support
import support/strike_record_support
import tools/owned_test

/// A target with `health` and `shield`, whose maxima are what it holds.
/// A Magic blow of `damage`.
fn blow(damage damage: hit.Amount) -> hit.Blow {
  Blow(
    spell4_effects_id: 62_159,
    damage_type: 3,
    damage:,
    delay_ms: 0,
    threat_multiplier: 2.0,
  )
}

/// A strike of Magic blows of these damages with a multi-hit chance of one half and this
/// size.
fn multiplying(damages damages: List(Int), size size: Float) -> Offence {
  Offence(
    ..strike_record_support.offence,
    blows: list.map(damages, fn(damage) { blow(damage: Worked(damage)) }),
    multi_chance: 0.5,
    multi_size: size,
  )
}

/// Rolls under which no deflect, critical or glance comes up, with the multi-hit roll
/// `multi`.
fn rolling(multi multi: Float) -> hit.Rolls {
  Rolls(..strike_record_support.every_roll(0.9), multi:)
}

/// A multi-hit roll below the chance of `multiplying`.
fn lucky() -> hit.Rolls {
  rolling(0.4999)
}

/// An entry that is a hit of `amount` of `raw`, with nothing else taken off it.
fn entry(raw raw: Int, amount amount: Int) -> SpellHitEntry {
  SpellHitEntry(
    raw_damage: raw,
    amount:,
    overheal: 0,
    absorption: 0,
    shield: 0,
    glance: 0,
    overkill: 0,
    kind: 2,
  )
}

/// The entries of each description, the health left and whether the target died, of a
/// strike on a unit of `health` with no shield and no protection.
fn taken(
  health health: Int,
  offence offence: Offence,
  rolls rolls: hit.Rolls,
  least_health least_health: Int,
) -> #(List(List(SpellHitEntry)), Int, Bool) {
  let assert Landed(descriptions:, health: left, killed:, ..) =
    hit.apply(
      target: strike_record_support.vitals(health:, shield: 0),
      absorbs: [],
      offence:,
      defence: hit.unprotected,
      rolls:,
      least_health:,
    )
  #(
    list.map(descriptions, fn(description) { description.damage.hits }),
    left,
    killed,
  )
}

pub fn a_multi_roll_below_the_chance_adds_one_extra_hit_test() -> Nil {
  use <- owned_test.run(5000)
  assert taken(
      health: 1000,
      offence: multiplying(damages: [100], size: 0.3),
      rolls: lucky(),
      least_health: 0,
    )
    == #([[entry(raw: 30, amount: 30)]], 870, False)
    as "30 percent of the 100 on top of it"
  // A critical main hit of 150 that glances for 75: the extra hit is 30 percent of the
  // 100 before either.
  let defence =
    Defence(..hit.unprotected, glance_chance: 1.0, glance_amount: 0.5)
  let assert Landed(descriptions: [description], health:, ..) =
    hit.apply(
      target: strike_record_support.vitals(health: 1000, shield: 0),
      absorbs: [],
      offence: Offence(
        ..multiplying(damages: [100], size: 0.3),
        crit_chance: 1.0,
      ),
      defence:,
      rolls: Rolls(..lucky(), crit: 0.0, glance: 0.0),
      least_health: 0,
    )
  assert description.damage.hits == [entry(raw: 30, amount: 30)]
    as "the extra hit is no critical and does not glance"
  assert #(
      description.damage.raw_damage,
      description.damage.glance,
      description.damage.health_damage_with_overkill,
    )
    == #(150, 75, 75)
    as "the main fields are the main hit's alone"
  assert health == 895
}

pub fn a_multi_roll_at_the_chance_adds_none_test() -> Nil {
  use <- owned_test.run(5000)
  let by = fn(multi) {
    taken(
      health: 1000,
      offence: multiplying(damages: [100], size: 0.3),
      rolls: rolling(multi),
      least_health: 0,
    )
  }
  assert by(0.5) == #([[]], 900, False) as "a roll at the chance adds none"
  assert by(0.4999) == #([[entry(raw: 30, amount: 30)]], 870, False)
    as "and one below it adds one"
}

pub fn the_extra_hit_lands_on_the_absorb_shield_and_health_the_main_hit_left_test() -> Nil {
  use <- owned_test.run(5000)
  let defence = Defence(..hit.unprotected, shield_mitigation_max: 0.625)
  let struck = fn(defence) {
    let assert Landed(
      descriptions: [description],
      health:,
      shield:,
      absorbs:,
      ..,
    ) =
      hit.apply(
        target: strike_record_support.vitals(health: 1000, shield: 10),
        absorbs: [
          hit.Absorb(
            source: unit_properties.Source(
              cast_id: 2,
              effect_id: Spell4EffectsId(178_144),
            ),
            left: 120,
            mask: 7,
            began_with: 120,
          ),
        ],
        offence: multiplying(damages: [200], size: 0.5),
        defence:,
        rolls: lucky(),
        least_health: 0,
      )
    #(description.damage, health, shield, absorbs)
  }
  // Half of 200 is mitigated and 100 soaked by the pool, so the main hit takes no health.
  // The extra hit is half of the 200: 50 mitigated, then the 20 the pool has left, 10 by
  // the shield (the 30 left times 0.625, limited by the 10 it holds) and 20 by the health.
  let #(main, health, shield, absorbs) =
    struck(Defence(..defence, magic_mitigation: 0.5))
  assert main.hits
    == [
      SpellHitEntry(..entry(raw: 100, amount: 20), absorption: 70, shield: 10),
    ]
  assert #(
      main.absorbed,
      main.shield_absorbed,
      main.health_damage_with_overkill,
    )
    == #(200, 0, 0)
    as "the main fields hold the main hit alone"
  assert #(health, shield, absorbs) == #(980, 0, [])
    as "the extra hit took from what the main hit left"
  // A damage-taken offset of +10 is added to each hit: the main hit is 110, which the
  // pool soaks and keeps 10; the extra hit is 60, of which those 10, the shield's 10 and
  // 40 of the health.
  let #(main, health, _, _) =
    struck(
      Defence(
        ..defence,
        magic_mitigation: 0.5,
        magic_taken: hit.DamageTaken(multiplier: 1.0, offset: 10.0),
      ),
    )
  assert main.health_damage_with_overkill == 0
  assert main.hits
    == [
      SpellHitEntry(..entry(raw: 100, amount: 40), absorption: 50, shield: 10),
    ]
  assert health == 960
}

pub fn an_extra_hit_that_kills_carries_the_overkill_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Landed(descriptions: [description], health:, killed:, ..) =
    hit.apply(
      target: strike_record_support.vitals(health: 110, shield: 0),
      absorbs: [],
      offence: multiplying(damages: [100], size: 0.3),
      defence: hit.unprotected,
      rolls: lucky(),
      least_health: 0,
    )
  assert description.damage.hits
    == [SpellHitEntry(..entry(raw: 30, amount: 10), overkill: 20)]
    as "the amount is what the health took, the overkill the rest"
  assert #(description.damage.killed, description.damage.overkill) == #(1, 0)
    as "the one killed bit is set, and the main hit has no overkill"
  assert #(health, killed) == #(0, True)
}

pub fn a_target_the_main_hit_left_at_its_least_health_takes_no_extra_hit_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(100, 100, 0, [[]], "a target the main hit killed"),
      #(
        101,
        100,
        0,
        [[SpellHitEntry(..entry(30, 1), overkill: 29)]],
        "alive at 1",
      ),
      #(50, 80, 1, [[]], "a duel opponent the main hit brought to 1"),
      #(1, 80, 1, [[]], "a duel opponent already at 1"),
      #(82, 80, 1, [[entry(24, 24)]], "a duel opponent left at 2"),
    ],
    fn(row) {
      let #(health, damage, least_health, entries, why) = row
      let #(hits, _, _) =
        taken(
          health:,
          offence: multiplying(damages: [damage], size: 0.3),
          rolls: lucky(),
          least_health:,
        )
      assert hits == entries as why
    },
  )
}

pub fn a_deflected_strike_has_no_extra_hit_test() -> Nil {
  use <- owned_test.run(5000)
  let defence = Defence(..hit.unprotected, deflect_chance: 0.5)
  let struck = fn(deflect) {
    hit.apply(
      target: strike_record_support.vitals(health: 1000, shield: 0),
      absorbs: [],
      offence: multiplying(damages: [100], size: 0.3),
      defence:,
      rolls: Rolls(..lucky(), deflect:),
      least_health: 0,
    )
  }
  assert struck(0.0) == Deflected
  let assert Landed(descriptions: [description], ..) = struck(0.9)
  assert description.damage.hits == [entry(raw: 30, amount: 30)]
    as "the same strike not deflected has its extra hit"
}

pub fn a_duel_opponent_is_left_at_one_health_by_an_extra_hit_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Landed(descriptions: [description], health:, killed:, ..) =
    hit.apply(
      target: strike_record_support.vitals(health: 120, shield: 0),
      absorbs: [],
      offence: multiplying(damages: [100], size: 0.3),
      defence: hit.unprotected,
      rolls: lucky(),
      least_health: 1,
    )
  assert description.damage.hits == [entry(raw: 30, amount: 30)]
    as "a hit stopped at the floor is told whole, with no overkill"
  assert #(health, killed, description.damage.killed) == #(1, False, 0)
}

pub fn a_creatures_strike_never_multi_hits_test() -> Nil {
  use <- owned_test.run(60_000)
  // CreatureLevel row 101, unitPropertyValue54 (property 154), is 0 and the server gives a
  // creature no rating: `spawn.offence_of`, which makes this Virtual Battle Beast's
  // attack, gives it no chance.
  let offence = spawn_support.loaded(creature_id: 73_464, level: 1)
  let offence = offence.combat.attack.offence
  let entries = fn(offence) {
    taken(
      health: 1000,
      offence: Offence(..offence, blows: [blow(damage: Worked(100))]),
      rolls: rolling(0.0),
      least_health: 0,
    ).0
  }
  assert entries(offence) == [[]] as "even the lowest roll adds none"
  assert entries(Offence(..offence, multi_chance: 0.5, multi_size: 0.3))
    == [[entry(raw: 30, amount: 30)]]
    as "the same strike with a player's chance adds one"
}

pub fn each_blow_of_a_strike_carries_its_own_extra_hit_test() -> Nil {
  use <- owned_test.run(5000)
  // The blow that waits for its target reads the health after the first blow and its extra
  // hit (3000 - 1000 - 100 = 1900), so it is 950; its extra hit is a tenth of that 950,
  // not worked out again on the 950 left.
  let half_of_health_left =
    hit.ByTarget(
      damage.Partial(stat_part: 0, base: 0.0, multiplier: 1.0, terms: [
        damage.OfTarget(kind: 19, factor: 0.5),
      ]),
    )
  list.each(
    [
      #(
        [blow(damage: Worked(100)), blow(damage: Worked(50))],
        0.3,
        [[entry(30, 30)], [entry(15, 15)]],
        2805,
        "each blow its own extra hit",
      ),
      #(
        [blow(damage: Worked(1000)), blow(damage: half_of_health_left)],
        0.1,
        [[entry(100, 100)], [entry(95, 95)]],
        855,
        "a blow that waits for its target",
      ),
    ],
    fn(row) {
      let #(blows, size, entries, left, why) = row
      assert taken(
          health: 3000,
          offence: Offence(..multiplying(damages: [], size:), blows:),
          rolls: lucky(),
          least_health: 0,
        )
        == #(entries, left, False)
        as why
    },
  )
}

pub fn an_extra_hit_that_rounds_to_nothing_is_none_test() -> Nil {
  use <- owned_test.run(5000)
  let by = fn(damage) {
    taken(
      health: 100,
      offence: multiplying(damages: [damage], size: 0.3),
      rolls: lucky(),
      least_health: 0,
    ).0
  }
  assert by(1) == [[]] as "0.3 rounds to 0: no entry"
  assert by(2) == [[entry(raw: 1, amount: 1)]] as "0.6 rounds to 1"
}

pub fn threat_counts_both_hits_test() -> Nil {
  use <- owned_test.run(5000)
  // The blow's threatMultiplier is 2.0, on the 100 of the main hit and the 30 of the extra
  // one (`Spell4Effects.threatMultiplier`).
  let offence = multiplying(damages: [100], size: 0.3)
  let assert Landed(descriptions:, ..) =
    hit.apply(
      target: strike_record_support.vitals(health: 1000, shield: 0),
      absorbs: [],
      offence:,
      defence: hit.unprotected,
      rolls: lucky(),
      least_health: 0,
    )
  assert creature_fight.threat_of(offence:, descriptions:) == 260.0
}
