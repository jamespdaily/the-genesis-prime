//// A creature's health, death, corpse and respawn (`genesis_prime/unit/creature/creature_life`),
//// run as the pure rule it is. Expected values come from these places.
//// - The Virtual Battle Beast: 52 health (Base Health 52.6205 truncated,
////   `Creature2.creature2ArcheTypeId`, `opcode.0x262.creature`), a deflect chance of
////   0.016 (`Creature2.73464.crit_deflect_glance`), no mitigation
////   (`Creature2.73464.mitigation`).
//// - The respawn time: the kind's 60 000 ms default (migration 0009, row 0).
//// - The rule's doc comment: health stays in [0, max]; the killed bit is set exactly
////   when a blow takes the health to 0; the overkill is the damage beyond the health
////   before the blow; a deflect changes no health and sends no news; a corpse refuses
////   every strike as dead; the news is Health after each landed hit and Died after the
////   one that kills (`opcode.0x937`, `opcode.0x88c`, `death.corpse`).
//// - A creature told to retire while dead stops at its respawn, and one that
////   stands stops at once; at its respawn a creature that was told to retire ends
////   and any other stands again at full health (`death.creature_respawn`).
//// - A creature's shield (`creature.shield_max`, `creature.shield_properties`): it starts at
////   its maximum, takes up to ShieldMitigationMax 0.5 of each blow's damage (the hit rule's
////   split, rounded half away from zero), is told by a 0x938 of stat 20 before the 0x937 of
////   the same blow (a server choice, the client redraws both bars each frame), refills 0.05
////   of its maximum each 500 ms from 10 000 ms after the last blow that lowered it or the
////   health (server guesses, `regen.client`), and is 0 when dead. The numbers are the client's
////   CreatureLevel row 101 (`creature.shield_properties`).
//// - A creature removed by a DespawnUnit effect is gone as a dead one is, with the kind's
////   respawn time for its corpse timer, and is shown no corpse: it refuses a strike as
////   `Despawned`, stops at its respawn when told to retire, and stands again at full health
////   at its respawn, as a corpse does (the effect's removal is the client's 0x355,
////   `opcode.0x355`; the respawn time is the kind's, `death.creature_respawn`).

import genesis_prime/data/table/id.{Creature2Id, Spell4EffectsId, Spell4Id}
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/step/step
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/hit.{Blow, Offence, Rolls, Worked}
import genesis_prime/shared/combat/shield
import genesis_prime/shared/combat/strike_tell.{
  Answered, Dead, Deflected, Despawned, Key, Landed, Refused, Strike,
}
import genesis_prime/shared/creature/creature_combat
import genesis_prime/unit/creature/creature_harvest
import genesis_prime/unit/creature/creature_life.{
  type Life, Body, CancelShieldTimer, Died, Health, Shield, StartShieldTimer,
  StopAtRespawn, StopNow,
}
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import shared/creature/spawn_support
import support/place_support
import support/strike_record_support
import tools/owned_test

fn beast() -> creature_life.Body {
  Body(
    max_health: 52,
    wounded_health: None,
    max_shield: 0,
    regeneration: shield.Regeneration(percent: 0.0, reboot_ms: 0, tick_ms: 0),
    combat: spawn_support.beast_combat(),
    respawn_ms: 60_000,
  )
}

/// A strike of one blow of `damage`, which no roll turns into a critical hit or a
/// deflect unless the rolls say so.
fn strike_of(
  damage damage: Int,
  rolls rolls: hit.Rolls,
  cast_id cast_id: Int,
) -> strike_tell.Tell {
  Strike(
    key: Key(cast_id:, occasion: strike_tell.AtGo(phase: 0), unit_id: 20),
    from: step.Unit(map_support.address(number: 2)),
    offence: Offence(..strike_record_support.offence, blows: [
      Blow(
        spell4_effects_id: 1,
        damage_type: 3,
        damage: Worked(damage),
        delay_ms: 0,
        threat_multiplier: 1.0,
      ),
    ]),
    striker: strike_tell.PlayerStriker(
      unit_id: 1,
      group_id: 0,
      place: place_support.at(
        world_id: 3460,
        world_zone_id: 5967,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
      seq: 1,
      hit_radius: place_support.player_hit_radius,
      dead: False,
      rolls:,
    ),
    controls: [],
    gates: [],
    stack: None,
  )
}

const no_luck = strike_record_support.rolls

const ship = MapId(world_id: 3460, instance: 0)

pub fn a_hit_that_leaves_health_sends_the_new_health_and_no_death_test() -> Nil {
  use <- owned_test.run(5000)
  let life = creature_life.new(body: beast())
  let reaction =
    creature_life.struck(
      life:,
      body: beast(),
      strike: strike_of(damage: 18, rolls: no_luck, cast_id: 1),
    )
  assert creature_life.health(reaction.life) == 34
    as "52 - 18: Telekinetic Strike's 18 at level 1 (Spell4.32893)"
  assert reaction.news == [Health(health: 34, dead: False)]
  assert reaction.corpse_for_ms == None
  let assert Answered(
    key: Key(cast_id: 1, ..),
    outcome: Landed(
      descriptions: [description],
      controls: [],
      armor_removed: 0,
      gates_passed: [],
      stack: None,
    ),
  ) = reaction.answer
  assert description.damage.killed == 0
}

pub fn a_creatures_life_passes_no_absorb_test() -> Nil {
  use <- owned_test.run(5000)
  // A creature holds no pool (`Spell4Effects.effectType.29`'s gap: no rule gives one, and a
  // creature casts only its attack), so a blow of any damage type reaches its health whole:
  // the Beast has no mitigation (`Creature2.73464.mitigation`), so nothing is absorbed, the
  // health takes all 18 and no shield takes any.
  let taken = fn(damage_type) {
    let reaction =
      creature_life.struck(
        life: creature_life.new(body: beast()),
        body: beast(),
        strike: Strike(
          ..strike_of(damage: 18, rolls: no_luck, cast_id: 1),
          offence: Offence(..strike_record_support.offence, blows: [
            Blow(
              spell4_effects_id: 1,
              damage_type:,
              damage: Worked(18),
              delay_ms: 0,
              threat_multiplier: 1.0,
            ),
          ]),
        ),
      )
    let assert Answered(outcome: Landed(descriptions: [description], ..), ..) =
      reaction.answer
    #(
      creature_life.health(reaction.life),
      description.damage.absorbed,
      description.damage.shield_absorbed,
      description.damage.health_damage_with_overkill,
    )
  }
  assert list.map([1, 2, 3], taken)
    == [#(34, 0, 0, 18), #(34, 0, 0, 18), #(34, 0, 0, 18)]
    as "Physical, Tech and Magic: 52 less 18, nothing absorbed"
}

pub fn a_hit_that_kills_sends_health_with_the_dead_bit_then_the_death_and_starts_the_corpse_timer_test() -> Nil {
  use <- owned_test.run(5000)
  let reaction =
    creature_life.struck(
      life: creature_life.new(body: beast()),
      body: beast(),
      strike: strike_of(damage: 60, rolls: no_luck, cast_id: 1),
    )
  assert creature_life.is_dead(reaction.life)
    && creature_life.health(reaction.life) == 0
    as "health stays in [0, max]: 60 damage on 52 health leaves 0"
  assert reaction.news == [Health(health: 0, dead: True), Died]
    as "0x937 with the dead bit, then 0x88c (opcode.0x937, opcode.0x88c)"
  assert reaction.corpse_for_ms == Some(60_000)
    as "the corpse stays for the kind's respawn time"
  let assert Landed(
    descriptions: [description],
    controls: [],
    armor_removed: 0,
    gates_passed: [],
    stack: None,
  ) = reaction.answer.outcome
  assert description.damage.killed == 1 && description.damage.overkill == 8
    as "killed exactly at 0; the overkill is the damage beyond the health before: 60 - 52"
}

pub fn the_corpse_timer_is_armed_for_exactly_the_bodys_respawn_time_and_a_despawn_arms_it_the_same_test() -> Nil {
  use <- owned_test.run(5000)
  // `death.creature_respawn`: the corpse stays for the kind's respawn time, whatever it is
  // (the default row's 60000 and a row of 1000 ms), and the timer starts at the kill.
  list.each([1000, 60_000, 90_000], fn(respawn_ms) {
    let body = Body(..beast(), respawn_ms:)
    let reaction =
      creature_life.struck(
        life: creature_life.new(body:),
        body:,
        strike: strike_of(damage: 52, rolls: no_luck, cast_id: 1),
      )
    assert reaction.corpse_for_ms == Some(respawn_ms)
      as "a kill arms the corpse timer for the body's respawn time"
    assert creature_life.despawned(life: creature_life.new(body:), body:)
      |> option.map(fn(despawn) { despawn.1 })
      == Some(respawn_ms)
      as "a despawn arms it for the same time"
  })
}

pub fn two_strikes_that_cross_are_answered_in_turn_and_the_second_finds_a_corpse_test() -> Nil {
  use <- owned_test.run(5000)
  let first =
    creature_life.struck(
      life: creature_life.new(body: beast()),
      body: beast(),
      strike: strike_of(damage: 52, rolls: no_luck, cast_id: 1),
    )
  let second =
    creature_life.struck(
      life: first.life,
      body: beast(),
      strike: strike_of(damage: 52, rolls: no_luck, cast_id: 2),
    )
  assert second.answer
    == Answered(
      key: Key(cast_id: 2, occasion: strike_tell.AtGo(phase: 0), unit_id: 20),
      outcome: Refused(why: Dead),
    )
    as "Spell4ValidTargets.targetBitmask: a dead unit is never struck"
  assert second.news == []
    && second.corpse_for_ms == None
    && creature_life.is_dead(second.life)
    as "a refused strike changes nothing and sends no news"
}

pub fn two_casters_ticks_on_one_creature_are_their_own_test() -> Nil {
  use <- owned_test.run(5000)
  // Two casts tick the same row on one Beast in the same go and tick: each tell keeps
  // its own cast's key (`strike_tell.Key`), so each answer reaches its own round.
  let tick = fn(cast_id) {
    Strike(
      ..strike_of(damage: 18, rolls: no_luck, cast_id:),
      key: Key(
        cast_id:,
        occasion: strike_tell.AtTick(
          effect_id: Spell4EffectsId(96_125),
          go: 1,
          tick: 1,
        ),
        unit_id: 20,
      ),
    )
  }
  let first =
    creature_life.struck(
      life: creature_life.new(body: beast()),
      body: beast(),
      strike: tick(1),
    )
  let second =
    creature_life.struck(life: first.life, body: beast(), strike: tick(2))
  assert first.answer.key == tick(1).key && second.answer.key == tick(2).key
    as "each tick is answered with its own cast's key"
  assert #(first.news, second.news)
    == #([Health(health: 34, dead: False)], [Health(health: 16, dead: False)])
    as "each tick is applied: 52 - 18, then 34 - 18"
}

pub fn a_deflected_strike_changes_no_health_and_sends_no_news_test() -> Nil {
  use <- owned_test.run(5000)
  let reaction =
    creature_life.struck(
      life: creature_life.new(body: beast()),
      body: beast(),
      strike: strike_of(
        damage: 18,
        rolls: Rolls(..strike_record_support.rolls, deflect: 0.01),
        cast_id: 1,
      ),
    )
  assert reaction.answer.outcome == Deflected(gates_passed: [])
    as "a deflect roll of 0.01 is below the deflect chance 0.016"
  assert creature_life.health(reaction.life) == 52 && reaction.news == []
}

/// A strike of one blow of `factor` x the struck unit's maximum health (kind 7).
fn max_health_strike(
  factor factor: Float,
  rolls rolls: hit.Rolls,
) -> strike_tell.Tell {
  let tell = strike_of(damage: 0, rolls:, cast_id: 1)
  Strike(
    ..tell,
    offence: Offence(..tell.offence, blows: [
      Blow(
        spell4_effects_id: 1,
        damage_type: 3,
        damage: hit.ByTarget(
          damage.Partial(stat_part: 0, base: 0.0, multiplier: 1.0, terms: [
            damage.OfTarget(kind: 7, factor:),
          ]),
        ),
        delay_ms: 0,
        threat_multiplier: 1.0,
      ),
    ]),
  )
}

pub fn a_creature_struck_by_a_max_health_blow_loses_that_share_of_its_max_health_test() -> Nil {
  use <- owned_test.run(5000)
  // 0x140566ad0 case 7 reads the struck unit's maximum health: a quarter of 2000 is 500
  // (the Beast has no mitigation, `Creature2.73464.mitigation`).
  let body = Body(..beast(), max_health: 2000)
  let reaction =
    creature_life.struck(
      life: creature_life.new(body:),
      body:,
      strike: max_health_strike(factor: 0.25, rolls: no_luck),
    )
  assert creature_life.health(reaction.life) == 1500
  assert reaction.news == [Health(health: 1500, dead: False)]
    as "0x937 carries the health left"
}

pub fn a_creature_whose_max_health_was_raised_is_struck_for_the_new_maximum_test() -> Nil {
  use <- owned_test.run(5000)
  // The creature's Body is the one its owner holds when the blow lands, so a property
  // change that raised its maximum (creature `revalued`) is the maximum the blow reads:
  // 0.05 x 400 is 20, where the maximum of 52 it spawned with would give 3.
  let reaction =
    creature_life.struck(
      life: creature_life.new(body: beast()),
      body: Body(..beast(), max_health: 400),
      strike: max_health_strike(factor: 0.05, rolls: no_luck),
    )
  assert creature_life.health(reaction.life) == 32 as "52 health held, 20 taken"
}

pub fn a_dead_creature_refuses_a_blow_left_to_it_test() -> Nil {
  use <- owned_test.run(5000)
  let corpse =
    creature_life.struck(
      life: creature_life.new(body: beast()),
      body: beast(),
      strike: strike_of(damage: 52, rolls: no_luck, cast_id: 1),
    )
  let reaction =
    creature_life.struck(
      life: corpse.life,
      body: beast(),
      strike: max_health_strike(factor: 0.25, rolls: no_luck),
    )
  assert reaction.answer.outcome == Refused(why: Dead)
    as "a dead unit is never struck, whatever its blows hold"
  assert reaction.news == [] && creature_life.is_dead(reaction.life)
}

pub fn a_deflected_blow_left_to_the_creature_changes_no_health_test() -> Nil {
  use <- owned_test.run(5000)
  let reaction =
    creature_life.struck(
      life: creature_life.new(body: beast()),
      body: beast(),
      strike: max_health_strike(
        factor: 0.25,
        rolls: Rolls(..strike_record_support.rolls, deflect: 0.01),
      ),
    )
  assert reaction.answer.outcome == Deflected(gates_passed: [])
    as "a deflect roll of 0.01 is below the deflect chance 0.016"
  assert creature_life.health(reaction.life) == 52 && reaction.news == []
}

pub fn a_creature_that_stands_stops_at_once_when_told_to_retire_and_a_corpse_waits_for_its_respawn_test() -> Nil {
  use <- owned_test.run(5000)
  let alive = creature_life.new(body: beast())
  let dead =
    creature_life.struck(
      life: alive,
      body: beast(),
      strike: strike_of(damage: 52, rolls: no_luck, cast_id: 1),
    ).life
  assert creature_life.on_retire(life: alive) == StopNow
  assert creature_life.on_retire(life: dead) == StopAtRespawn
    as "the map keeps the spawn retiring until the creature ends, so a corpse is never shown to a later viewer"
  assert creature_life.on_retire(life: broken_node()) == StopAtRespawn
    as "a broken node waits for its timer, so retiring it does not bring it back early"
}

/// The life of a harvest node the Beast's body makes, broken by one blow.
fn broken_node() -> Life {
  creature_harvest.struck(
    life: creature_life.new(body: beast()),
    body: beast(),
    tell: strike_of(damage: 52, rolls: no_luck, cast_id: 1),
    gates_passed: [],
    creature_id: Creature2Id(18_563),
    level: 10,
  ).life
}

pub fn a_corpse_timer_expires_a_dead_or_despawned_creature_and_ends_one_told_to_retire_test() -> Nil {
  use <- owned_test.run(5000)
  // `death.creature_respawn`: the creature comes back full under its map's next life, so
  // the timer only ends this one; a creature told to retire while it lay there is not
  // replaced, its map keeps the spawn retiring (`on_retire`). No row holds a creature that
  // stands: its timer is armed only at a kill and a despawn, so the function panics there.
  let dead =
    creature_life.struck(
      life: creature_life.new(body: beast()),
      body: beast(),
      strike: strike_of(damage: 52, rolls: no_luck, cast_id: 1),
    ).life
  list.each(
    [
      #("a dead creature", dead, False, creature_life.Expires),
      #("a despawned creature", despawned_beast(), False, creature_life.Expires),
      #("a broken node", broken_node(), False, creature_life.Expires),
      #("a broken node told to retire", broken_node(), True, creature_life.Ends),
      #("a dead creature told to retire", dead, True, creature_life.Ends),
      #(
        "a despawned creature told to retire",
        despawned_beast(),
        True,
        creature_life.Ends,
      ),
    ],
    fn(row) {
      assert creature_life.corpse_timer_fired(life: row.1, retiring: row.2)
        == row.3
        as row.0
    },
  )
}

pub fn a_creature_that_lies_dead_is_created_dead_for_a_viewer_that_arrives_test() -> Nil {
  use <- owned_test.run(5000)
  let dead =
    creature_life.struck(
      life: creature_life.new(body: beast()),
      body: beast(),
      strike: strike_of(damage: 52, rolls: no_luck, cast_id: 1),
    ).life
  assert creature_life.health(dead) == 0
    as "opcode.0x262.creature: stat 0 of 0 makes the client create the creature dead"
}

/// The life of a standing Beast after a DespawnUnit effect removed it.
fn despawned_beast() -> Life {
  let assert Some(#(life, _)) =
    creature_life.despawned(
      life: creature_life.new(body: beast()),
      body: beast(),
    )
    as "a creature that stands is removed by the effect"
  life
}

pub fn a_creature_that_stands_is_despawned_with_the_kinds_respawn_time_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Some(#(life, corpse_for_ms)) =
    creature_life.despawned(
      life: creature_life.new(body: beast()),
      body: beast(),
    )
  assert corpse_for_ms == 60_000
    as "the kind's respawn time (migration 0009, row 0), the body's respawn_ms"
  assert creature_life.is_dead(life) && !creature_life.is_shown(life)
    as "gone as a corpse is, and shown no corpse"
  assert creature_life.health(life) == 0
}

pub fn a_creature_that_lies_dead_or_is_already_gone_is_not_despawned_test() -> Nil {
  use <- owned_test.run(5000)
  let dead =
    creature_life.struck(
      life: creature_life.new(body: beast()),
      body: beast(),
      strike: strike_of(damage: 52, rolls: no_luck, cast_id: 1),
    ).life
  assert creature_life.despawned(life: dead, body: beast()) == None
    as "a corpse is not removed by the effect"
  assert creature_life.despawned(life: despawned_beast(), body: beast()) == None
    as "a creature already gone is not removed again"
}

pub fn a_despawned_creature_refuses_a_strike_test() -> Nil {
  use <- owned_test.run(5000)
  let reaction =
    creature_life.struck(
      life: despawned_beast(),
      body: beast(),
      strike: strike_of(damage: 10, rolls: no_luck, cast_id: 1),
    )
  assert reaction.answer.outcome == Refused(why: Despawned)
    as "a creature that was not killed is not refused as dead"
  assert reaction.news == []
    && reaction.corpse_for_ms == None
    && creature_life.is_dead(reaction.life)
    && !creature_life.is_shown(reaction.life)
}

pub fn a_despawned_creature_told_to_retire_stops_at_its_respawn_test() -> Nil {
  use <- owned_test.run(5000)
  assert creature_life.on_retire(life: despawned_beast()) == StopAtRespawn
    as "the map keeps the spawn retiring until the creature ends, so the spawn does not come back early"
  assert creature_life.corpse_timer_fired(
      life: despawned_beast(),
      retiring: True,
    )
    == creature_life.Ends
}

// ---- the shield ----

/// The numbers of CreatureLevel row 101 for a creature's shield (`creature.shield_properties`).
const refill =
  shield.Regeneration(percent: 0.05, reboot_ms: 10_000, tick_ms: 500)

/// A creature of `health` health and a shield of `max_shield`, whose shield takes up to half
/// of each blow (ShieldMitigationMax 0.5) and refills by `refill`.
fn shielded(
  health health: Int,
  max_shield max_shield: Int,
) -> creature_life.Body {
  let body = beast()
  Body(
    ..body,
    max_health: health,
    max_shield:,
    regeneration: refill,
    combat: creature_combat.Combat(
      ..body.combat,
      defence: hit.Defence(..body.combat.defence, shield_mitigation_max: 0.5),
    ),
  )
}

/// The life after the blows, each of the damage given, in turn; and the last reaction.
fn after_blows(
  body body: creature_life.Body,
  damages damages: List(Int),
) -> #(Life, creature_life.Reaction) {
  let start =
    creature_life.struck(
      life: creature_life.new(body:),
      body:,
      strike: strike_of(damage: 0, rolls: no_luck, cast_id: 0),
    )
  list.index_fold(
    damages,
    #(creature_life.new(body:), start),
    fn(so_far, damage, at) {
      let reaction =
        creature_life.struck(
          life: so_far.0,
          body:,
          strike: strike_of(damage:, rolls: no_luck, cast_id: at + 1),
        )
      #(reaction.life, reaction)
    },
  )
}

pub fn a_creature_with_a_shield_stands_at_full_health_and_full_shield_test() -> Nil {
  use <- owned_test.run(5000)
  let body = shielded(health: 52, max_shield: 100)
  let life = creature_life.new(body:)
  assert creature_life.health(life) == 52 && creature_life.shield(life) == 100
    as "a creature stands at its full health and its full shield"
  assert creature_life.shield_stat(life:, body:) == Some(100)
    as "its 0x262 holds stat 20 at the maximum (`creature.shield_max`: the client's own start is 0)"
  assert creature_life.shield_stat(
      life: creature_life.new(body: beast()),
      body: beast(),
    )
    == None
    as "a creature with no shield adds no stat"
}

pub fn a_blow_takes_the_shield_its_share_of_the_rest_and_health_the_remainder_test() -> Nil {
  use <- owned_test.run(5000)
  // The Beast has no mitigation, so the blow reaches the shield whole; the shield takes
  // round(damage x 0.5) up to what it holds and the health the rest (the hit rule's split,
  // not tested again here). #(name, body, blows, health, shield, shield_absorbed of the last)
  list.each(
    [
      #(
        "the shield holds more than its share",
        shielded(health: 52, max_shield: 100),
        [18],
        43,
        91,
        9,
      ),
      #(
        "the shield holds less than its share",
        shielded(health: 52, max_shield: 5),
        [18],
        39,
        0,
        5,
      ),
      #(
        "the shield is 0 already",
        shielded(health: 52, max_shield: 5),
        [18, 10],
        29,
        0,
        0,
      ),
      #("a creature with no shield", beast(), [18], 34, 0, 0),
    ],
    fn(row) {
      let #(life, reaction) = after_blows(body: row.1, damages: row.2)
      let assert Answered(outcome: Landed(descriptions: [description], ..), ..) =
        reaction.answer
      assert #(
          creature_life.health(life),
          creature_life.shield(life),
          description.damage.shield_absorbed,
        )
        == #(row.3, row.4, row.5)
        as row.0
    },
  )
}

pub fn a_blow_that_moves_the_shield_tells_the_shield_then_the_health_and_one_that_does_not_tells_none_test() -> Nil {
  use <- owned_test.run(5000)
  let body = shielded(health: 52, max_shield: 100)
  assert after_blows(body:, damages: [18]).1.news
    == [Shield(shield: 91), Health(health: 43, dead: False)]
    as "a blow that took 9 from the shield tells it first (a server choice), then the health"
  assert after_blows(body: shielded(health: 52, max_shield: 5), damages: [
      18,
      10,
    ]).1.news
    == [Health(health: 29, dead: False)]
    as "a shield already at 0 moves no further: no 0x938"
  assert after_blows(body: beast(), damages: [18]).1.news
    == [Health(health: 34, dead: False)]
    as "a creature with no shield tells none"
  let deflect =
    creature_life.struck(
      life: creature_life.new(body:),
      body:,
      strike: strike_of(
        damage: 18,
        rolls: Rolls(..strike_record_support.rolls, deflect: 0.01),
        cast_id: 1,
      ),
    )
  assert deflect.news == [] && creature_life.shield(deflect.life) == 100
    as "a deflect moves neither"
}

pub fn a_blow_that_kills_leaves_the_creature_with_no_shield_test() -> Nil {
  use <- owned_test.run(5000)
  let body = shielded(health: 52, max_shield: 100)
  let #(life, reaction) = after_blows(body:, damages: [200])
  assert creature_life.is_dead(life) && creature_life.shield(life) == 0
    as "a dead creature's shield reads 0 (a server guess)"
  assert reaction.news
    == [Shield(shield: 0), Health(health: 0, dead: True), Died]
    as "the 0x938 of 0, once, with no value between, then the death"
  assert reaction.shield_timer == [CancelShieldTimer]
    as "the shield timer is cancelled"
  let #(_, bare) = after_blows(body: beast(), damages: [200])
  assert bare.news == [Health(health: 0, dead: True), Died]
    && bare.shield_timer == []
    as "a creature with no shield tells no shield and has no timer to cancel"
}

pub fn a_creature_that_lies_dead_is_created_with_no_shield_for_a_viewer_that_arrives_test() -> Nil {
  use <- owned_test.run(5000)
  let body = shielded(health: 52, max_shield: 100)
  let #(dead, _) = after_blows(body:, damages: [200])
  assert creature_life.health(dead) == 0
    && creature_life.shield_stat(life: dead, body:) == Some(0)
    as "opcode.0x262.creature: the corpse's stat 0 is 0 and its stat 20 is 0"
}

pub fn a_creature_stood_again_after_its_corpse_is_full_in_health_and_shield_test() -> Nil {
  use <- owned_test.run(5000)
  let body = shielded(health: 52, max_shield: 100)
  let #(dead, _) = after_blows(body:, damages: [200])
  assert creature_life.corpse_timer_fired(life: dead, retiring: False)
    == creature_life.Expires
  let again = creature_life.new(body:)
  assert creature_life.health(again) == 52 && creature_life.shield(again) == 100
    as "the next life of the spawn stands at full health and full shield (`death.creature_respawn`)"
}

pub fn a_lowered_maximum_shield_cuts_the_shield_and_a_raised_one_adds_none_test() -> Nil {
  use <- owned_test.run(5000)
  let body = shielded(health: 52, max_shield: 100)
  let life = creature_life.new(body:)
  let lowered =
    creature_life.clamped(
      life:,
      body: Body(..body, max_shield: 60, max_health: 30),
    )
  assert creature_life.shield(lowered.life) == 60
    && creature_life.health(lowered.life) == 30
    as "a creature above a lowered maximum falls to it"
  assert lowered.news == [Shield(shield: 60)] && lowered.shield_timer == []
    as "the cut shield is told; the health's news is the creature's"
  let raised =
    creature_life.clamped(
      life:,
      body: Body(..body, max_shield: 150, max_health: 80),
    )
  assert creature_life.shield(raised.life) == 100
    && creature_life.health(raised.life) == 52
    as "a raised maximum adds none"
  assert raised.news == [] && raised.shield_timer == []
    as "nothing is told, and no reboot starts (as the player's `properties_changed`)"
}

pub fn a_blow_that_lowers_the_shield_or_the_health_starts_the_reboot_and_the_next_blow_restarts_it_test() -> Nil {
  use <- owned_test.run(5000)
  let restart = [CancelShieldTimer, StartShieldTimer(after_ms: 10_000)]
  let timers = fn(body, damages) { after_blows(body:, damages:).1.shield_timer }
  assert timers(shielded(health: 52, max_shield: 100), [18]) == restart
    as "the shield fell: ShieldRebootTime 10000 from the blow"
  assert timers(shielded(health: 52, max_shield: 100), [18, 18]) == restart
    as "the next blow cancels the wait and starts it again: one timer runs"
  assert timers(shielded(health: 52, max_shield: 5), [18, 10]) == restart
    as "only the health fell (the shield was 0 already): the reboot restarts"
  assert timers(shielded(health: 52, max_shield: 100), [0]) == []
    as "a landed blow that took nothing leaves the timer as it was"
  assert timers(beast(), [18]) == [] as "a creature with no shield has no timer"
  let deflect =
    creature_life.struck(
      life: creature_life.new(body: shielded(health: 52, max_shield: 100)),
      body: shielded(health: 52, max_shield: 100),
      strike: strike_of(
        damage: 18,
        rolls: Rolls(..strike_record_support.rolls, deflect: 0.01),
        cast_id: 1,
      ),
    )
  assert deflect.shield_timer == [] as "a deflect leaves the timer as it was"
}

pub fn after_the_reboot_each_tick_adds_5_percent_of_the_maximum_until_full_and_then_stops_test() -> Nil {
  use <- owned_test.run(5000)
  let body = shielded(health: 1000, max_shield: 100)
  let #(life, _) = after_blows(body:, damages: [100])
  assert creature_life.shield(life) == 50 as "the blow of 100 took half of it"
  let ticked =
    list.fold([55, 60, 65, 70, 75, 80, 85, 90, 95], life, fn(life, expected) {
      let moved = creature_life.shield_ticked(life:, body:)
      assert moved.news == [Shield(shield: expected)]
        as "each tick adds 5 percent of 100 and tells it"
      assert moved.shield_timer == [StartShieldTimer(after_ms: 500)]
        as "ShieldTickTime 500 to the next tick while below the maximum"
      moved.life
    })
  let last = creature_life.shield_ticked(life: ticked, body:)
  assert last.news == [Shield(shield: 100)] && last.shield_timer == []
    as "the last tick reaches the maximum and asks for no more"
  let after = creature_life.shield_ticked(life: last.life, body:)
  assert after.news == []
    && after.shield_timer == []
    && creature_life.shield(after.life) == 100
    as "a tick on a full shield changes nothing"
}

pub fn a_creature_whose_shield_never_refills_starts_no_shield_clock_test() -> Nil {
  use <- owned_test.run(5000)
  // Five shielded Creature2 rows set ShieldRegenPct to 0 (Esper Alderblade, 22288, among
  // them): their shield does not refill, so a blow starts no reboot and no tick follows.
  let body =
    Body(
      ..shielded(health: 52, max_shield: 100),
      regeneration: shield.Regeneration(
        percent: 0.0,
        reboot_ms: 10_000,
        tick_ms: 500,
      ),
    )
  assert after_blows(body:, damages: [18]).1.shield_timer == []
    as "ShieldRegenPct 0: the blow lowered the shield but starts no reboot"
  let lowered = after_blows(body:, damages: [18]).0
  assert creature_life.shield_ticked(life: lowered, body:).shield_timer == []
    as "and a stray tick starts no next one"
}

pub fn a_dead_creature_has_no_shield_clock_test() -> Nil {
  use <- owned_test.run(5000)
  let body = shielded(health: 52, max_shield: 100)
  let #(dead, _) = after_blows(body:, damages: [200])
  let moved = creature_life.shield_ticked(life: dead, body:)
  assert moved.news == []
    && moved.shield_timer == []
    && creature_life.is_dead(moved.life)
    as "a tick that fires after the kill finds a corpse and does nothing"
  let assert Some(#(gone, _)) =
    creature_life.despawned(life: creature_life.new(body:), body:)
  let moved = creature_life.shield_ticked(life: gone, body:)
  assert moved.news == [] && moved.shield_timer == []
    as "nor does a tick on a despawned creature, which the corpse timer then ends"
}

pub fn a_leash_restores_the_shield_with_the_health_and_cancels_the_clock_test() -> Nil {
  use <- owned_test.run(5000)
  // A server guess, as the leash restores the health: the shield is refilled with it.
  let body = shielded(health: 52, max_shield: 100)
  let #(hurt, _) = after_blows(body:, damages: [40])
  let moved = creature_life.restored(life: hurt, body:)
  assert creature_life.health(moved.life) == 52
    && creature_life.shield(moved.life) == 100
    as "full health and full shield"
  assert moved.news == [Shield(shield: 100)]
    && moved.shield_timer == [CancelShieldTimer]
    as "the shield told once, and the timer cancelled"
  let full = creature_life.restored(life: creature_life.new(body:), body:)
  assert full.news == [] as "a shield that did not move is not told"
  let bare = creature_life.restored(life: hurt_beast(), body: beast())
  assert bare.news == [] && bare.shield_timer == []
    as "a creature with no shield has none to tell or cancel"
}

pub fn a_wounded_creature_stands_and_leashes_back_to_its_wounded_health_test() -> Nil {
  use <- owned_test.run(5000)
  // The marked guess of genesis_prime/shared/creature/spawn: a creature captured wounded
  // stands below its maximum in every life.
  let body = Body(..beast(), wounded_health: Some(20))
  let first = creature_life.new(body:)
  assert creature_life.health(first) == 20
    as "a life starts at the wounded health"
  let #(hurt, _) = after_blows(body:, damages: [15])
  assert creature_life.health(hurt) == 5 as "a blow counts from it"
  assert creature_life.health(creature_life.restored(life: hurt, body:).life)
    == 20
    as "a leash restores it, not the maximum"
  let lowered = Body(..body, max_health: 10)
  assert creature_life.health(creature_life.new(body: lowered)) == 10
    as "and never above a lowered maximum"
}

fn hurt_beast() -> Life {
  after_blows(body: beast(), damages: [18]).0
}

pub fn the_same_blow_rolls_the_same_test() -> Nil {
  use <- owned_test.run(5000)
  // A creature keeps no random state: the rolls of a creature's blow on it come from the
  // blow's own key, so the same blow is answered the same.
  let body = beast()
  let outcome = fn(cast_id) {
    let strike =
      Strike(
        ..strike_of(damage: 18, rolls: no_luck, cast_id:),
        from: step.Creature(map: ship, incarnation: 1, unit_id: 30, life: 1),
        striker: strike_tell.CreatureStriker(
          unit_id: 30,
          spell4_id: Spell4Id(5649),
        ),
        offence: Offence(
          ..strike_record_support.offence,
          crit_chance: 0.5,
          blows: [
            Blow(
              spell4_effects_id: 1,
              damage_type: 3,
              damage: Worked(18),
              delay_ms: 0,
              threat_multiplier: 1.0,
            ),
          ],
        ),
      )
    creature_life.struck(life: creature_life.new(body:), body:, strike:).answer.outcome
  }
  let casts = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
  let first = list.map(casts, outcome)
  assert list.map(casts, outcome) == first
  assert list.length(list.unique(first)) > 1
    as "the key drives the rolls: at a crit chance of a half, twelve blows are not all alike"
}
