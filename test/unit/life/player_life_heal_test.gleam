//// A heal of a player's shield or health (`genesis_prime/unit/life/player_life` `healed`, `healed_by`
//// and `heals_taken`), as the pure rule it is. Expected values come from these places.
//// - `table_rows -- UnitProperty2 162 163`: "Healing Multiplier: Outgoing" and "Healing
////   Multiplier: Incoming". The client reads neither (`UnitProperty2.damage_heal_multipliers`:
////   where they enter a heal is the server's rule), so a heal another player tells is the
////   healer's 162 times the healed player's own 163.
//// - `Spell4Effects.effectType.10`: the client never changes the health on a heal
////   result either, so the server adds the amount to the health, capped at the most, and
////   sends it as 0x92f to the player and 0x937 to each viewer.
//// - `0x1405d8350` (the client's result of a heal): a heal whose target has property 111
////   (HealToShieldConversion) not 0 shows min(int(amount x property), max shield -
////   shield) as a HealShields event, and the heal's own amount lowered by it.
//// - `Spell4Effects.effectType.118`: the client never changes the shield on a heal
////   result, so the server adds the amount to the shield, capped at the most, and sends
////   the new shield as stat 20 of 0x938 (`opcode.0x938`): to the player's client and, as
////   the `Shield` news, to each viewer.
//// - The rule's "a change that moves nothing is not told": a heal on a full shield writes
////   nothing.
//// - A dead player takes no change but coming back (`player_life`'s dead state).
//// - Text 531855: the shield's reboot restarts only after a blow, so a heal leaves the
////   shield's clock as it was.
//// - A level-1 Warrior's defence (Armor 250: mitigation 0.75, the shield takes up to
////   0.625 of the mitigated blow, rounded half away from zero), as `player_life_test`
////   works it: a blow of 320 is mitigated to 80, of which the shield takes 50 and the
////   health 30, so 450 shield and 736 health leave 400 and 706. The shield's regeneration
////   is 0.25 of 450 each 500 ms after 2500 ms (`UnitProperty2.176`): a tick adds 112.

import genesis_prime/data/table/id.{Spell4EffectsId, UnitProperty2Id}
import genesis_prime/platform/step/step.{type TimerId}
import genesis_prime/shared/combat/heal_parts.{Split}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties.{type Properties}
import genesis_prime/unit/life/player_life.{
  type Effect, type Life, OwnHealth, OwnShield, ToClient, ToViewers,
}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import map/map_support
import qcheck
import shared/creature/spawn_support
import support/properties_support
import tools/owned_test
import unit/cast/cast_support
import unit/life/player_life_support
import unit/spell/strike_support

/// A level-1 player's properties at their defaults, in which both healing
/// multipliers are 1.0 (`UnitProperty2.damage_heal_multipliers`).
fn unmodified() -> Properties {
  properties_support.fresh(level: 1)
}

/// The properties with a modifier that makes `property` x into x * `factor`.
fn scaled(
  properties properties: Properties,
  property property: Int,
  factor factor: Float,
) -> Properties {
  properties_support.with_modifier(
    properties:,
    source: cast_support.source_of(cast_id: property, effect_id: 1900),
    modifier: unit_properties.Change(
      property: UnitProperty2Id(property),
      mode: 1,
      multiplier: factor,
      flat: 0.0,
      per_level: 0.0,
    ),
  )
}

fn struck(
  life life: Life,
  cast_id cast_id: Int,
  damage damage: Int,
) -> #(Life, List(Effect)) {
  player_life_support.struck(
    life:,
    defence: player_life_support.defence(),
    offence: spawn_support.dealing(
      offence: spawn_support.beast_attack().offence,
      damage:,
    ),
    cast_id:,
  )
}

/// A player of 736 health and 450 shield, fought by the Beast, struck by a blow of 320:
/// 706 health and 400 shield, with the shield's reboot running.
fn struck_to_400() -> Life {
  let #(life, _) =
    player_life.entering(
      saved: None,
      max_health: 736,
      shield: 450,
      regeneration: player_life_support.regeneration,
      place: player_life_support.place(),
    )
  let life =
    player_life.threatened(life:, unit_id: 7, creature_life: 3, gone: set.new()).0
  let #(life, _) = struck(life:, cast_id: 1, damage: 320)
  assert player_life.shield(life:) == 400
    as "the shield takes round(0.625 x 80) = 50 of the mitigated blow"
  life
}

pub fn a_shield_heal_raises_the_shield_capped_at_its_maximum_and_tells_the_client_and_viewers_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(life, effects) =
    player_life.healed(
      vital: effect_kind.Shield,
      life: struck_to_400(),
      amount: 30,
      properties: unmodified(),
      extra: None,
    )
  assert player_life.shield(life:) == 430 as "400 and 30"
  assert effects
    == [
      ToClient(OwnShield(shield: 430)),
      ToViewers(unit_news.Shield(shield: 430)),
    ]
    as "0x938 stat 20 to the player and to each viewer"
  let #(life, effects) =
    player_life.healed(
      vital: effect_kind.Shield,
      life:,
      amount: 60,
      properties: unmodified(),
      extra: None,
    )
  assert player_life.shield(life:) == 450
    as "430 and 60 is 490: the maximum is 450"
  assert effects
    == [
      ToClient(OwnShield(shield: 450)),
      ToViewers(unit_news.Shield(shield: 450)),
    ]
    as "the new shield is the capped one"
  assert player_life.health(life:) == 706
    as "a shield heal never touches the health"
}

pub fn a_shield_heal_on_a_full_shield_writes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(life, _) =
    player_life.entering(
      saved: None,
      max_health: 736,
      shield: 450,
      regeneration: player_life_support.regeneration,
      place: player_life_support.place(),
    )
  let #(healed, effects) =
    player_life.healed(
      vital: effect_kind.Shield,
      life:,
      amount: 60,
      properties: unmodified(),
      extra: None,
    )
  assert healed == life && effects == []
    as "a change that moves nothing is not told"
  let #(healed, effects) =
    player_life.healed(
      vital: effect_kind.Shield,
      life: struck_to_400(),
      amount: 0,
      properties: unmodified(),
      extra: None,
    )
  assert player_life.shield(life: healed) == 400 && effects == []
    as "an amount of 0 moves nothing either"
}

pub fn a_shield_heal_on_a_dead_player_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(dead, _) = struck(life: struck_to_400(), cast_id: 2, damage: 100_000)
  assert player_life.state(life: dead) == player_life.Dead
  let #(healed, effects) =
    player_life.healed(
      vital: effect_kind.Shield,
      life: dead,
      amount: 60,
      properties: unmodified(),
      extra: None,
    )
  assert healed == dead && effects == []
    as "a dead player takes no change but coming back"
}

pub fn a_shield_heal_leaves_the_shield_clock_as_it_was_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(life, effects) =
    player_life.healed(
      vital: effect_kind.Shield,
      life: struck_to_400(),
      amount: 30,
      properties: unmodified(),
      extra: None,
    )
  assert player_life.shield(life:) == 430 as "400 and 30"
  assert player_life_support.timers(effects) == []
    as "the reboot running since the blow is neither cancelled nor restarted (text 531855)"
  let #(life, tick) =
    player_life.timer_fired(life:, timer: player_life_support.shield_timer)
  assert player_life.shield(life:) == 450
    as "the reboot's first tick adds floor(450 x 0.25) = 112 to 430 and stops at the maximum"
  assert tick
    == [
      ToClient(OwnShield(shield: 450)),
      ToViewers(unit_news.Shield(shield: 450)),
    ]
    as "and the shield is full, so no next tick"
}

/// The server's choice: a heal is its amount times the healer's
/// HealingMultiplierOutgoing (162) times the target's HealingMultiplierIncoming (163);
/// the client reads neither (`UnitProperty2.damage_heal_multipliers`). The player heals
/// only itself, so both are its own. 400 of 450 shield and a heal of 40: the two
/// multipliers 1.5 and 0.5 give 30, so 430; 162 alone would give 60 (450, capped) and
/// 163 alone 20 (420).
pub fn self_heal_uses_healing_multipliers_test() -> Nil {
  use <- owned_test.run(60_000)
  let both =
    unmodified()
    |> scaled(property: 162, factor: 1.5)
    |> scaled(property: 163, factor: 0.5)
  let #(life, effects) =
    player_life.healed(
      vital: effect_kind.Shield,
      life: struck_to_400(),
      amount: 40,
      properties: both,
      extra: None,
    )
  assert player_life.shield(life:) == 430 as "40 x 1.5 x 0.5 = 30 on 400"
  assert effects
    == [
      ToClient(OwnShield(shield: 430)),
      ToViewers(unit_news.Shield(shield: 430)),
    ]
    as "the shield told is the healed one"
  let #(life, _) =
    player_life.healed(
      vital: effect_kind.Shield,
      life: struck_to_400(),
      amount: 40,
      properties: scaled(properties: unmodified(), property: 163, factor: 0.5),
      extra: None,
    )
  assert player_life.shield(life:) == 420 as "incoming 0.5 alone: 20"
  let #(life, _) =
    player_life.healed(
      vital: effect_kind.Shield,
      life: struck_to_400(),
      amount: 40,
      properties: scaled(properties: unmodified(), property: 162, factor: 0.5),
      extra: None,
    )
  assert player_life.shield(life:) == 420 as "outgoing 0.5 alone: 20"
  let #(life, effects) =
    player_life.healed(
      vital: effect_kind.Shield,
      life: struck_to_400(),
      amount: 40,
      properties: scaled(properties: unmodified(), property: 163, factor: 0.0),
      extra: None,
    )
  assert player_life.shield(life:) == 400 && effects == []
    as "a multiplier of 0 heals nothing and tells nothing"
}

/// The properties with HealToShieldConversion (111) set to `share`: the client reads it
/// as the share of a heal that goes to the shield (`0x1405d8350`, unit+0x93c); its default
/// is 0.
fn converting(share share: Float) -> Properties {
  properties_support.with_modifier(
    properties: unmodified(),
    source: cast_support.source_of(cast_id: 111, effect_id: 1900),
    modifier: unit_properties.Change(
      property: UnitProperty2Id(111),
      mode: 1,
      multiplier: 1.0,
      flat: share,
      per_level: 0.0,
    ),
  )
}

/// A player saved at `health` of 736, struck by a blow of 320 as `struck_to_400` is: the
/// blow takes 30 of the health and 50 of the shield, leaving 400 of 450 shield.
fn struck_from(health health: Int) -> Life {
  let #(life, _) =
    player_life.entering(
      saved: Some(health),
      max_health: 736,
      shield: 450,
      regeneration: player_life_support.regeneration,
      place: player_life_support.place(),
    )
  let life =
    player_life.threatened(life:, unit_id: 7, creature_life: 3, gone: set.new()).0
  let #(life, _) = struck(life:, cast_id: 1, damage: 320)
  assert player_life.shield(life:) == 400
    as "the shield takes round(0.625 x 80) = 50 of the mitigated blow"
  life
}

fn health_told(health health: Int) -> List(Effect) {
  [
    ToClient(OwnHealth(health:)),
    ToViewers(unit_news.Health(health:, dead: False)),
  ]
}

pub fn a_health_heal_raises_health_capped_and_tells_the_client_test() -> Nil {
  use <- owned_test.run(60_000)
  let life = struck_from(health: 600)
  assert player_life.health(life:) == 570 as "600 less the blow's 30"
  let #(life, effects) =
    player_life.healed(
      life:,
      vital: effect_kind.Health,
      amount: 100,
      properties: unmodified(),
      extra: None,
    )
  assert player_life.health(life:) == 670 as "570 and 100"
  assert effects == health_told(health: 670)
    as "0x92f to the player and 0x937 to each viewer"
  assert player_life.shield(life:) == 400
    as "a health heal never touches the shield"
  assert player_life_support.timers(effects) == [] as "and starts no timer"
  let #(life, effects) =
    player_life.healed(
      life:,
      vital: effect_kind.Health,
      amount: 500,
      properties: unmodified(),
      extra: None,
    )
  assert player_life.health(life:) == 736
    as "670 and 500 is 1170: the maximum is 736"
  assert effects == health_told(health: 736)
    as "the told health is the capped one"
  // 5 x 1.5 x 1.0 = 7.5, which rounds half away from zero to 8
  // (`UnitProperty2.damage_heal_multipliers`).
  let #(life, _) =
    player_life.healed(
      life: struck_from(health: 600),
      vital: effect_kind.Health,
      amount: 5,
      properties: scaled(properties: unmodified(), property: 162, factor: 1.5),
      extra: None,
    )
  assert player_life.health(life:) == 578
    as "570 and round(7.5) = 8: the healing multipliers apply to a health heal as to a shield one"
}

pub fn a_health_heal_at_full_health_or_dead_writes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(full, _) =
    player_life.entering(
      saved: None,
      max_health: 736,
      shield: 450,
      regeneration: player_life_support.regeneration,
      place: player_life_support.place(),
    )
  let #(healed, effects) =
    player_life.healed(
      life: full,
      vital: effect_kind.Health,
      amount: 60,
      properties: unmodified(),
      extra: None,
    )
  assert healed == full && effects == []
    as "a change that moves nothing is not told"
  let #(healed, effects) =
    player_life.healed(
      life: struck_from(health: 600),
      vital: effect_kind.Health,
      amount: 0,
      properties: unmodified(),
      extra: None,
    )
  assert player_life.health(life: healed) == 570 && effects == []
    as "an amount of 0 moves nothing either"
  let #(dead, _) = struck(life: struck_to_400(), cast_id: 2, damage: 100_000)
  assert player_life.state(life: dead) == player_life.Dead
  let #(healed, effects) =
    player_life.healed(
      life: dead,
      vital: effect_kind.Health,
      amount: 60,
      properties: unmodified(),
      extra: None,
    )
  assert healed == dead && effects == []
    as "a dead player takes no change but coming back"
}

/// The client's split (`0x1405d8350`): for a heal of type 10 on a unit whose property 111
/// is not 0, converted = min(int(amount x p), max shield - shield) is shown as a
/// HealShields event and the heal's own amount is lowered by it. The server makes the
/// shield rise by `converted` and the health by the rest.
pub fn a_heal_with_shield_conversion_splits_between_shield_and_health_test() -> Nil {
  use <- owned_test.run(60_000)
  // Shield 430 of 450 (20 below), health 570 of 736: 0.5 of 100 is 50, of which the
  // shield has room for 20, and the other 80 go to the health.
  let #(life, _) =
    player_life.healed(
      life: struck_from(health: 600),
      vital: effect_kind.Shield,
      amount: 30,
      properties: unmodified(),
      extra: None,
    )
  assert player_life.shield(life:) == 430
  let #(life, effects) =
    player_life.healed(
      life:,
      vital: effect_kind.Health,
      amount: 100,
      properties: converting(share: 0.5),
      extra: None,
    )
  assert player_life.shield(life:) == 450
    as "20 to the shield, up to its maximum"
  assert player_life.health(life:) == 650 as "570 and the other 80"
  assert effects
    == [
      ToClient(OwnShield(shield: 450)),
      ToViewers(unit_news.Shield(shield: 450)),
      ToClient(OwnHealth(health: 650)),
      ToViewers(unit_news.Health(health: 650, dead: False)),
    ]
    as "stat 20 of 0x938 and the Shield news for the shield, then the health"
  // The client works the share with int(), which drops the fraction: 0.5 of 5 is 2.
  let #(life, _) =
    player_life.healed(
      life: struck_from(health: 600),
      vital: effect_kind.Health,
      amount: 5,
      properties: converting(share: 0.5),
      extra: None,
    )
  assert player_life.shield(life:) == 402
    as "int(5 x 0.5) = 2 to the shield (rounding would give 3)"
  assert player_life.health(life:) == 573 as "570 and the other 3"
  // A share above 1 (Great Aegis adds 1.0 to Reserve Power's 0.2): int(100 x 1.2) = 120
  // fits the shield's room of 206, but the heal has only 100.
  let #(life, _) =
    struck(life: struck_from(health: 736), cast_id: 3, damage: 1000)
  assert player_life.shield(life:) == 244 && player_life.health(life:) == 612
    as "a second blow of 1000 is mitigated to 250: 156 of it to the shield, 94 to the health"
  let #(life, effects) =
    player_life.healed(
      life:,
      vital: effect_kind.Health,
      amount: 100,
      properties: converting(share: 1.2),
      extra: None,
    )
  assert player_life.shield(life:) == 344
    as "the shield rises by the heal's 100 at most, not by int(100 x 1.2) = 120"
  assert player_life.health(life:) == 612 as "and the health does not move"
  assert effects
    == [
      ToClient(OwnShield(shield: 344)),
      ToViewers(unit_news.Shield(shield: 344)),
    ]
    as "only the shield moved"
}

pub fn a_heal_with_shield_conversion_at_full_shield_all_goes_to_health_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(life, _) =
    player_life.entering(
      saved: Some(500),
      max_health: 736,
      shield: 450,
      regeneration: player_life_support.regeneration,
      place: player_life_support.place(),
    )
  let #(life, effects) =
    player_life.healed(
      life:,
      vital: effect_kind.Health,
      amount: 100,
      properties: converting(share: 0.5),
      extra: None,
    )
  assert player_life.shield(life:) == 450
    as "max shield - shield is 0, so converted is 0"
  assert player_life.health(life:) == 600 as "and the whole 100 is health"
  assert effects == health_told(health: 600)
    as "no stat 20: the shield did not move"
}

/// A player at 586 of 736 health (150 below) with a full shield of 450.
fn missing_150() -> Life {
  let #(life, _) =
    player_life.entering(
      saved: Some(586),
      max_health: 736,
      shield: 450,
      regeneration: player_life_support.regeneration,
      place: player_life_support.place(),
    )
  life
}

/// A player at 735 of 736 health and 448 of 450 shield: one health and two shield short.
fn nearly_full() -> Life {
  let #(life, _) =
    player_life.healed(
      life: struck_from(health: 600),
      vital: effect_kind.Health,
      amount: 165,
      properties: unmodified(),
      extra: None,
    )
  let #(life, _) =
    player_life.healed(
      life:,
      vital: effect_kind.Shield,
      amount: 48,
      properties: unmodified(),
      extra: None,
    )
  assert player_life.health(life:) == 735 && player_life.shield(life:) == 448
  life
}

fn shield_told(shield shield: Int) -> List(Effect) {
  [
    ToClient(OwnShield(shield:)),
    ToViewers(unit_news.Shield(shield:)),
  ]
}

type Told {
  Told(
    reason: String,
    healer_outgoing: Float,
    target: Properties,
    life: Life,
    vital: effect_kind.Vital,
    amount: Int,
    split: heal_parts.Split,
  )
}

/// A heal a healer told, as the player it heals works it out: the healer's 162 comes with
/// the tell, and the player's own 163 and 111 apply (the rows' names; where they enter a
/// heal is the server's rule). The splits are worked by hand from `Split`'s definition:
/// the amount is the formula's times 162 times 163, the shield takes int(amount x 111) up
/// to its room, the health the rest up to its room, and the overheal what neither took.
pub fn a_heal_told_by_another_player_reads_the_healers_outgoing_and_the_targets_own_incoming_and_conversion_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      Told(
        "the healer's 162 of 1.5 comes from the tell and the target's own 163 of 0.5 applies: 40 x 1.5 x 0.5 is 30 of the 50 the shield has room for",
        1.5,
        scaled(properties: unmodified(), property: 163, factor: 0.5),
        struck_to_400(),
        effect_kind.Shield,
        40,
        Split(amount: 30, shield: 30, health: 0, overheal: 0),
      ),
      Told(
        "the target's own 162 of 0 is not read: the heal is the 40 the healer's 1.0 gives, not 0",
        1.0,
        scaled(properties: unmodified(), property: 162, factor: 0.0),
        struck_to_400(),
        effect_kind.Shield,
        40,
        Split(amount: 40, shield: 40, health: 0, overheal: 0),
      ),
      Told(
        "the target's own 111 of 0.5 applies to a told health heal: 50 of the 100 to the shield (room 50) and the other 50 to the health",
        1.0,
        converting(share: 0.5),
        struck_from(health: 600),
        effect_kind.Health,
        100,
        Split(amount: 100, shield: 50, health: 50, overheal: 0),
      ),
    ],
    fn(case_) {
      let #(healed, split, _) =
        player_life.healed_by(
          life: case_.life,
          vital: case_.vital,
          amount: case_.amount,
          extra: None,
          outgoing: case_.healer_outgoing,
          properties: case_.target,
        )
      assert split == case_.split as case_.reason
      assert player_life.shield(life: healed)
        - player_life.shield(life: case_.life)
        == split.shield
        as { case_.reason <> ": the shield rises by the split's part" }
      assert player_life.health(life: healed)
        - player_life.health(life: case_.life)
        == split.health
        as { case_.reason <> ": the health rises by the split's part" }
    },
  )
}

type Taken {
  Taken(
    reason: String,
    life: Life,
    rows: List(#(effect_kind.Vital, Int)),
    splits: List(heal_parts.Split),
    health: Int,
    shield: Int,
    news: List(Effect),
  )
}

/// Each row of a strike another player tells is applied in the order told, on the life the
/// one before left; the answer lists the splits in that order and the news is each row's
/// (`Split`'s definition gives the splits, worked by hand). A dead player takes none
/// (`Spell4ValidTargets.targetBitmask`: no strike reaches a dead unit).
pub fn heal_rows_told_by_another_player_are_applied_in_order_each_on_the_life_the_one_before_left_test() -> Nil {
  use <- owned_test.run(60_000)
  let landed = fn(life, rows) {
    player_life.heals_taken(
      life:,
      properties: unmodified(),
      strike: strike_support.heal_strike(
        from: map_support.address(number: 3),
        cast_id: 32_820,
        unit_id: 9,
        outgoing: 1.0,
        heals: rows,
      ),
    )
  }
  list.each(
    [
      Taken(
        "two health rows of 100 on 150 of room: the second finds 50 of room",
        missing_150(),
        [#(effect_kind.Health, 100), #(effect_kind.Health, 100)],
        [
          Split(amount: 100, shield: 0, health: 100, overheal: 0),
          Split(amount: 100, shield: 0, health: 50, overheal: 50),
        ],
        736,
        450,
        list.append(health_told(health: 686), health_told(health: 736)),
      ),
      Taken(
        "rows of 200 then 100 on 150 of room: the first takes the room",
        missing_150(),
        [#(effect_kind.Health, 200), #(effect_kind.Health, 100)],
        [
          Split(amount: 200, shield: 0, health: 150, overheal: 50),
          Split(amount: 100, shield: 0, health: 0, overheal: 100),
        ],
        736,
        450,
        health_told(health: 736),
      ),
      Taken(
        "rows of 100 then 200 on 150 of room: the order told is the order applied",
        missing_150(),
        [#(effect_kind.Health, 100), #(effect_kind.Health, 200)],
        [
          Split(amount: 100, shield: 0, health: 100, overheal: 0),
          Split(amount: 200, shield: 0, health: 50, overheal: 150),
        ],
        736,
        450,
        list.append(health_told(health: 686), health_told(health: 736)),
      ),
      Taken(
        "a shield row then a health row on a life 2 shield and 1 health short: the shield's news first",
        nearly_full(),
        [#(effect_kind.Shield, 10), #(effect_kind.Health, 40)],
        [
          Split(amount: 10, shield: 2, health: 0, overheal: 8),
          Split(amount: 40, shield: 0, health: 1, overheal: 39),
        ],
        736,
        450,
        list.append(shield_told(shield: 450), health_told(health: 736)),
      ),
      Taken(
        "no rows: an empty answer, the life unchanged and no news",
        missing_150(),
        [],
        [],
        586,
        450,
        [],
      ),
    ],
    fn(case_) {
      let #(life, outcome, news) = landed(case_.life, case_.rows)
      let heals =
        list.index_map(list.zip(case_.rows, case_.splits), fn(pair, index) {
          let #(row, split) = pair
          strike_tell.HealLanded(
            effect_id: Spell4EffectsId(62_019 + index),
            vital: row.0,
            split:,
            critical: False,
            extra: None,
          )
        })
      assert outcome == strike_tell.HealsLanded(heals:) as case_.reason
      assert player_life.health(life:) == case_.health as case_.reason
      assert player_life.shield(life:) == case_.shield as case_.reason
      assert news == case_.news as case_.reason
    },
  )
  let dead = player_life_support.dead()
  let #(life, outcome, news) =
    landed(dead, [#(effect_kind.Health, 100), #(effect_kind.Shield, 50)])
  assert outcome == strike_tell.PlayerDead
    as "a dead player answers PlayerDead for rows that would apply"
  assert life == dead && news == []
    as "no row is applied to a dead player, so no partial heal and no news"
}

/// The strike of the cast 32820 that another player's connection told the player 9, with
/// these rows as told (the amount of a critical row is already the severity's times as much).
fn told_rows(
  rows rows: List(strike_tell.HealTell),
  outgoing outgoing: Float,
) -> strike_tell.PlayerStrike {
  strike_support.heal_strike_of_rows(
    from: map_support.address(number: 3),
    cast_id: 32_820,
    unit_id: 9,
    outgoing:,
    heals: rows,
  )
}

fn told_row(
  index index: Int,
  vital vital: effect_kind.Vital,
  amount amount: Int,
  critical critical: Bool,
) -> strike_tell.HealTell {
  strike_tell.HealTell(
    effect_id: Spell4EffectsId(62_019 + index),
    vital:,
    amount:,
    critical:,
    delay_ms: 0,
    extra: None,
  )
}

/// The answer to a told row is critical exactly when the row was told critical: the player
/// copies what the healer rolled, and nothing of its own changes it (no deflect of the
/// healed player lowers a heal's chance, text 449462), whatever its own multipliers do to
/// the amount.
pub fn a_critical_heal_a_player_applies_answers_as_critical_test() -> Nil {
  use <- owned_test.run(60_000)
  let landed = fn(properties, rows) {
    let #(_, outcome, _) =
      player_life.heals_taken(
        life: missing_150(),
        properties:,
        strike: told_rows(rows:, outgoing: 1.0),
      )
    let assert strike_tell.HealsLanded(heals:) = outcome
      as "a living player answers the rows it applied"
    list.map(heals, fn(heal) { #(heal.effect_id.value, heal.critical) })
  }
  assert landed(unmodified(), [
      told_row(index: 0, vital: effect_kind.Health, amount: 182, critical: True),
      told_row(index: 1, vital: effect_kind.Shield, amount: 75, critical: False),
      told_row(index: 2, vital: effect_kind.Shield, amount: 75, critical: True),
    ])
    == [#(62_019, True), #(62_020, False), #(62_021, True)]
    as "each answered row carries the critical of its own tell, in the order told"
  assert landed(scaled(properties: unmodified(), property: 163, factor: 0.0), [
      told_row(index: 0, vital: effect_kind.Health, amount: 182, critical: True),
    ])
    == [#(62_019, True)]
    as "a player whose incoming multiplier takes the whole amount still answers a critical"
}

/// A critical row's amount is told already made the severity times as much, so the healer's
/// outgoing multiplier, the player's own incoming one and the shield conversion come after
/// it: 120 x 1.5 = 180 told, x 1.5 outgoing = 270, x 0.5 incoming = 135, of which
/// int(135 x 0.5) = 67 is for the shield, which has room for 50, and the other 85 go to the
/// health (570 of 736, room 166), so none is overheal.
pub fn a_critical_heal_told_by_another_player_is_scaled_by_outgoing_then_incoming_then_split_test() -> Nil {
  use <- owned_test.run(60_000)
  let properties =
    scaled(properties: converting(share: 0.5), property: 163, factor: 0.5)
  let #(life, outcome, _) =
    player_life.heals_taken(
      life: struck_from(health: 600),
      properties:,
      strike: told_rows(
        rows: [
          told_row(
            index: 0,
            vital: effect_kind.Health,
            amount: 180,
            critical: True,
          ),
        ],
        outgoing: 1.5,
      ),
    )
  assert outcome
    == strike_tell.HealsLanded(heals: [
      strike_tell.HealLanded(
        effect_id: Spell4EffectsId(62_019),
        vital: effect_kind.Health,
        split: Split(amount: 135, shield: 50, health: 85, overheal: 0),
        critical: True,
        extra: None,
      ),
    ])
    as "the amount the player applies is the told one x outgoing x incoming, split by its conversion"
  assert player_life.shield(life:) == 450 && player_life.health(life:) == 655
    as "the shield rose by its room of 50 and the health by 85"
}

/// A heal never raises a vital past its maximum, and each split accounts for its whole
/// amount: `Split`'s definition (shield + health + overheal is the amount; a shield row
/// raises only the shield), so the life's rise is the splits' parts summed.
pub fn a_heal_row_list_never_raises_a_vital_past_its_maximum_and_each_split_accounts_for_its_whole_amount_test() -> Nil {
  use <- owned_test.run(60_000)
  let row =
    qcheck.tuple2(
      qcheck.map(qcheck.bool(), fn(health) {
        case health {
          True -> effect_kind.Health
          False -> effect_kind.Shield
        }
      }),
      qcheck.bounded_int(from: 0, to: 2000),
    )
  qcheck.given(
    qcheck.tuple5(
      qcheck.list_from(row),
      qcheck.bounded_float(from: 0.0, to: 2.0),
      qcheck.bounded_float(from: 0.0, to: 2.0),
      qcheck.bounded_float(from: 0.0, to: 2.0),
      qcheck.bounded_int(from: 100, to: 800),
    ),
    fn(drawn) {
      let #(rows, outgoing, incoming, share, saved) = drawn
      let properties =
        scaled(properties: converting(share:), property: 163, factor: incoming)
      let before = struck_from(health: saved)
      let #(after, outcome, _) =
        player_life.heals_taken(
          life: before,
          properties:,
          strike: strike_support.heal_strike(
            from: map_support.address(number: 3),
            cast_id: 32_820,
            unit_id: 9,
            outgoing:,
            heals: rows,
          ),
        )
      assert player_life.health(life: after)
        <= player_life.max_health(life: after)
        as "the health stays at or under its maximum"
      assert player_life.shield(life: after)
        <= player_life.max_shield(life: after)
        as "the shield stays at or under its maximum"
      let assert strike_tell.HealsLanded(heals:) = outcome
      assert list.length(heals) == list.length(rows)
        as "one landed split for each row told"
      list.each(heals, fn(heal) {
        let split = heal.split
        assert split.shield + split.health + split.overheal == split.amount
          as "shield + health + overheal is the whole amount"
        assert heal.vital != effect_kind.Shield || split.health == 0
          as "a shield row raises only the shield"
      })
      assert player_life.shield(life: after) - player_life.shield(life: before)
        == list.fold(heals, 0, fn(sum, heal) { sum + heal.split.shield })
        as "the shield's rise is the splits' shield parts"
      assert player_life.health(life: after) - player_life.health(life: before)
        == list.fold(heals, 0, fn(sum, heal) { sum + heal.split.health })
        as "the health's rise is the splits' health parts"
    },
  )
}

/// The timers the effects start, with their delays.
fn waits(effects effects: List(Effect)) -> List(#(TimerId, Int)) {
  list.filter_map(effects, fn(effect) {
    case effect {
      player_life.StartTimer(timer:, after_ms:) -> Ok(#(timer, after_ms))
      _ -> Error(Nil)
    }
  })
}

fn delayed_row(
  index index: Int,
  vital vital: effect_kind.Vital,
  amount amount: Int,
  delay_ms delay_ms: Int,
) -> strike_tell.HealTell {
  strike_tell.HealTell(
    ..told_row(index:, vital:, amount:, critical: False),
    delay_ms:,
  )
}

fn told_of(
  life life: Life,
  rows rows: List(strike_tell.HealTell),
) -> #(Life, List(Int), List(Effect)) {
  let #(life, outcome, effects) =
    player_life.heals_taken(
      life:,
      properties: unmodified(),
      strike: told_rows(rows:, outgoing: 1.0),
    )
  let assert strike_tell.HealsLanded(heals:) = outcome
    as "a living player answers at once"
  #(life, list.map(heals, fn(heal) { heal.split.amount }), effects)
}

/// A heal another player told with a delay is answered at once, its split measured then (a
/// guess), and raises the vital only after the delay (`opcode.0x7f4.effect_delay`: the
/// client shows it then).
pub fn a_told_heal_with_a_delay_is_answered_now_and_raises_health_after_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let health_of_100 = [delayed_row(0, effect_kind.Health, 100, 10)]
  // Alive.
  let #(life, amounts, effects) = told_of(missing_150(), health_of_100)
  assert amounts == [100] as "answered now with the split of its amount"
  assert player_life.health(life:) == 586 as "and nothing is raised yet"
  let assert [#(timer, 10)] = waits(effects:) as "a timer of the row's delay"
  assert player_life.owns(timer:)
  let #(after, news) = player_life.timer_fired(life:, timer:)
  assert player_life.health(life: after) == 686 as "raised after the delay"
  assert news != [] as "and told"
  // The ally leaves the map before the delay.
  assert list.contains(player_life.left(life:), timer)
    as "the leave cancels the waiting heal"
  // Dead before the delay.
  let #(dead, _) = struck(life:, cast_id: 1, damage: 100_000)
  assert player_life.health(life: dead) == 0
  assert !list.contains(player_life.left(life: dead), timer)
    as "death drops the waiting heal"
  let #(still, news) = player_life.timer_fired(life: dead, timer:)
  assert still == dead && news == [] as "and its timer raises nothing"
  // Two heals waiting at once.
  let #(life, amounts, effects) =
    told_of(missing_150(), [
      delayed_row(0, effect_kind.Health, 100, 10),
      delayed_row(1, effect_kind.Health, 30, 500),
    ])
  assert amounts == [100, 30]
  let assert [#(first, 10), #(second, 500)] = waits(effects:)
    as "each waits on its own"
  assert first != second
  let #(life, _) = player_life.timer_fired(life:, timer: first)
  assert player_life.health(life:) == 686
  let #(life, _) = player_life.timer_fired(life:, timer: second)
  assert player_life.health(life:) == 716
  // A full vital.
  let #(life, _, effects) =
    told_of(missing_150(), [delayed_row(0, effect_kind.Shield, 50, 10)])
  let #(after, news) =
    list.fold(waits(effects:), #(life, []), fn(so_far, wait) {
      player_life.timer_fired(life: so_far.0, timer: wait.0)
    })
  assert player_life.shield(life: after) == 450 && news == []
    as "a heal of a full vital moves nothing"
}

/// A multi-heal's two heals are one rise of the health (character sheet, LocalizedText
/// 711608: the heal is "applied an additional time"), the second in the room the first
/// left: `missing_150` takes 121 whole and 29 of the extra 36, so 7 is overheal.
pub fn a_multi_heal_raises_the_health_by_both_heals_and_tells_it_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let told =
    strike_tell.HealTell(
      ..told_row(
        index: 0,
        vital: effect_kind.Health,
        amount: 121,
        critical: False,
      ),
      extra: Some(36),
    )
  let #(life, outcome, effects) =
    player_life.heals_taken(
      life: missing_150(),
      properties: unmodified(),
      strike: told_rows(rows: [told], outgoing: 1.0),
    )
  assert outcome
    == strike_tell.HealsLanded(heals: [
      strike_tell.HealLanded(
        effect_id: Spell4EffectsId(62_019),
        vital: effect_kind.Health,
        split: Split(amount: 121, shield: 0, health: 121, overheal: 0),
        critical: False,
        extra: Some(Split(amount: 36, shield: 0, health: 29, overheal: 7)),
      ),
    ])
    as "the extra heal is split from the room the main heal left"
  let full = player_life.max_health(life: missing_150())
  assert player_life.health(life:) == full as "never over the full health"
  let raised_once = [
    ToClient(OwnHealth(health: full)),
    ToViewers(unit_news.Health(health: full, dead: False)),
  ]
  assert effects == raised_once as "the health is told once, with both heals"
  let #(life, own) =
    player_life.healed(
      life: missing_150(),
      vital: effect_kind.Health,
      amount: 121,
      extra: Some(36),
      properties: unmodified(),
    )
  assert #(player_life.health(life:), own) == #(full, raised_once)
    as "the player's own multi-heal rises the same way"
  let #(_, outcome, _) =
    player_life.heals_taken(
      life: missing_150(),
      properties: scaled(properties: unmodified(), property: 163, factor: 0.0),
      strike: told_rows(rows: [told], outgoing: 1.0),
    )
  let assert strike_tell.HealsLanded(heals: [landed]) = outcome
    as "a living player answers the row it applied"
  assert landed.extra == None
    as "an extra heal the incoming multiplier takes whole is none"
}
