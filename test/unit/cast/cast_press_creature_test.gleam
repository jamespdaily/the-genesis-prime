//// A Targeted press at a creature in the caster's sight names the creature as the primary
//// target of the cast (`genesis_prime/unit/cast/press` `at_a_unit`, `cast.press_resolved`,
//// a Proxy aimed at the primary target). Expected values come from these places.
//// - The client's cast creation: `StartLocalCast 0x1403988d0` stores the target it picked
////   (`PickCastTarget 0x14055bdc0`: the caster's target for the Spell4TargetMechanics kinds
////   1, 3, 5 and 8) in the cast record's slot 9, `CreateCast 0x140561780` hands that record to
////   `InitCast 0x14053d1f0`, which stores its slot at +0x24 at the cast's offset 0x158; the
////   server's 0x7ff (`HandleSpellStart`) fills the same slot from its primary target. So the
////   client's own cast of a Targeted spell at a creature has the creature as primary target.
//// - `opcode.0x9d.target_checks`: a Targeted press with no unit or an unseen unit is refused
////   91, and one at the caster itself 32 unless the mechanics flags hold the value 2.
//// - Spell4 26434 ("Unarmed Auto Attack - Punch", Spell4Base 12928): Spell4TargetMechanics 3
////   (targetType 1, flags 16), no area row and no telegraph row, and one effect, 43221, a
////   Damage (type 8) aimed at the primary target (targetFlags 2).
//// - The shape counted over the client's tables: Spell4 rows with no Spell4AoeTargetConstraints
////   row and no Spell4Telegraph row, of a Targeted Spell4Base (kinds 1, 3, 5, 8), with an
////   effect aimed at the primary target alone (targetFlags 2 without 4).

import connection/intent_support
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/client_default_attack.{ClientDefaultAttack}
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Spell4BaseId, Spell4EffectsId}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/table/spell4_telegraph
import genesis_prime/data/world/start_place
import genesis_prime/shared/creature/creature_combat.{Attackable}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/spell_area.{Once}
import genesis_prime/shared/spell/spell_plan.{type Plans, type Spell, Spell}
import genesis_prime/shared/spell/spend
import genesis_prime/shared/spell/target_mechanic.{Targeted, Targeting}
import genesis_prime/shared/unit/unit_news.{CastStarted}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/press
import genesis_prime/unit/cast/state.{
  type Caster, type Effect, type GoAsked, type State, CreatureSeen, OnCaster,
  OnNamedCreature, OnPlayer, PressRefused,
} as cast_state
import genesis_prime/unit/cast/tool_press
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/spell/strike
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import support/fixture_tables
import support/spell_tables
import support/whole_data
import tools/owned_test
import unit/cast/cast_support as support
import unit/spell/strike_support
import unitest

/// The unit the other player is, whom a press at another player names.
const another_player = 9

/// The unit nobody shows.
const stranger = 555

/// What each unit is to the caster: the creature a creature, the other player a player, any
/// other unit unseen.
fn picture(unit_id: Int) -> activate.Target {
  case unit_id == another_player {
    True -> activate.AnotherPlayer
    False -> support.creature_in_sight(unit_id)
  }
}

/// The unarmed punch (Spell4 26434): a Targeted spell of the hostile mechanics row.
fn punch() -> Spell {
  spell_tables.client_spell(spell4_id: 26_434)
}

/// The punch given other mechanics flags, so that a press at the caster itself is allowed
/// (the value 2) or refused.
fn punch_with(flags flags: Int) -> Spell {
  Spell(
    ..punch(),
    targeting: Targeting(
      kind: Targeted,
      mechanics_flags: flags,
      valid_targets: 0,
    ),
  )
}

/// The punch of a kind other than Targeted.
fn punch_of(kind kind: target_mechanic.Kind) -> Spell {
  Spell(
    ..punch(),
    targeting: Targeting(kind:, mechanics_flags: 16, valid_targets: 0),
  )
}

/// The press of `spell` at the unit named, judged by `press.at_a_unit` as the caster 7 sees
/// the picture.
fn judged(
  spell spell: Spell,
  named named: Int,
) -> Result(cast_state.PressTarget, cast_state.PressRefusal) {
  press.at_a_unit(
    spell:,
    named:,
    caster_unit_id: support.caster().unit_id,
    target_of: picture,
  )
}

/// The primary target a press at the creature in sight names: the creature, as its picture
/// shows it (alive, holding no state, at the caster's place).
fn the_creature_named() -> cast_state.PressTarget {
  OnNamedCreature(
    unit_id: support.creature_in_sight_unit_id,
    seen: CreatureSeen(
      alive: True,
      held: [],
      body: support.creature_body(),
      barred: False,
    ),
  )
}

// ---- the press's rule ----

pub fn a_targeted_press_at_a_creature_names_the_creature_test() -> Nil {
  use <- owned_test.run(5000)
  assert judged(spell: punch(), named: support.creature_in_sight_unit_id)
    == Ok(the_creature_named())
    as "StartLocalCast stores the picked target in the cast, which InitCast puts at 0x158: a Targeted press at a creature in sight has the creature as primary target"
}

pub fn a_press_at_oneself_still_names_the_caster_test() -> Nil {
  use <- owned_test.run(5000)
  let caster = support.caster().unit_id
  assert judged(spell: punch_with(flags: 11), named: caster) == Ok(OnCaster)
    as "Spell4TargetMechanics flags 11 hold the value 2: the caster may be its own target, and the cast is on the caster"
}

pub fn a_press_at_another_player_still_names_the_player_test() -> Nil {
  use <- owned_test.run(5000)
  assert judged(spell: punch(), named: another_player)
    == Ok(OnPlayer(unit_id: another_player))
    as "a Targeted press at another player is cast on that player"
}

pub fn a_press_at_an_unseen_unit_is_refused_no_target_test() -> Nil {
  use <- owned_test.run(5000)
  let caster = support.caster().unit_id
  list.each(
    [
      #("a unit the picture does not show", stranger, 16, cast_result.NoTarget),
      #("no unit named", 0, 16, cast_result.NoTarget),
      #(
        "the caster itself, when the flags lack the value 2",
        caster,
        9,
        cast_result.CasterCannotBePrimaryTarget,
      ),
    ],
    fn(row) {
      let #(why, named, flags, result) = row
      assert judged(spell: punch_with(flags:), named:)
        == Error(PressRefused(result:))
        as why
    },
  )
}

/// A spell of the Caster kind is on the caster whatever unit the message names. A spell placed
/// on the ground is pressed with 0x9b, which names no unit, so a message that names a unit
/// for it is refused unknown.
pub fn a_caster_kind_keeps_the_caster_and_a_ground_kind_names_no_unit_test() -> Nil {
  use <- owned_test.run(5000)
  let named = fn(kind) {
    judged(spell: punch_of(kind:), named: support.creature_in_sight_unit_id)
  }
  assert named(target_mechanic.Caster) == Ok(OnCaster)
  assert named(target_mechanic.Ground)
    == Error(PressRefused(result: cast_result.SpellUnknown))
}

// ---- the cast the press starts ----

/// The Medic with no item in slot 16, holding the creature: the punch is its default attack.
fn punching() -> Caster {
  let scene = support.caster()
  cast_state.Caster(
    ..scene,
    weapon: None,
    attack: Some(support.attack_of(class_id: 4, weapon: None)),
    player: prerequisite.Player(..scene.player, class_id: 4),
    held_target: Some(support.creature_in_sight_unit_id),
  )
}

/// The 0xE3 of the held creature, taken by the rule at 1000 ms.
fn default_attack() -> #(State, List(Effect)) {
  let assert Ok(taken) =
    cast.take(
      target_of: picture,
      cast: cast_state.new(),
      asked: intent_unit.DefaultAttack(attack: ClientDefaultAttack(
        button_pressed: 1,
      )),
      caster: punching(),
      plans: support.plans(),
      now: support.at(ms: 1000),
    )
    as "a 0xE3 is taken whatever it comes to"
  taken
}

/// The goes the press asks for, which must be one.
fn the_go(effects effects: List(Effect)) -> GoAsked {
  let assert [asked] = support.goes_asked(effects:)
    as "the punch has no cast time, so its press asks for its one go"
  asked
}

/// The area of the punch as the area load builds it for a spell with no area row: no row, the
/// hit centred on the primary target, and its one Damage row, Spell4Effects 43221.
fn the_punch_area() -> spell_area.SpellArea {
  let tables = fixture_tables.shared()
  let assert Ok(Once(effect:)) =
    spell_area.damage_row_of(
      tables:,
      spell4_id: 26_434,
      effect: spell_tables.effect_row_in(tables:, id: 43_221),
    )
    as "the area reads the punch's damage row 43221"
  spell_area.SpellArea(..spell_tables.area_alone(26_434), damage: [effect])
}

/// The units the go selects, in a picture of the creature 1000 five metres ahead of the
/// attacker.
fn struck_by(asked asked: GoAsked) -> List(Int) {
  let picture =
    dict.from_list([
      #(
        support.creature_in_sight_unit_id,
        strike_support.creature_at(
          x: 0.0,
          z: -5.0,
          alive: True,
          attackable: Attackable(exile: True, dominion: True),
        ),
      ),
    ])
  let chosen =
    strike.select(
      asked:,
      attacker: strike_support.attacker(),
      picture:,
      areas: dict.from_list([#(asked.spell4_id.value, the_punch_area())]),
      now_ms: 1000,
    )
  list.map(chosen.units, fn(aimed) { aimed.unit_id })
}

pub fn the_go_of_a_press_at_a_creature_asks_with_the_creature_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, effects) = default_attack()
  let asked = the_go(effects:)
  assert asked.spell4_id.value == 26_434
    as "the unarmed Medic's press casts the punch"
  assert asked.primary_target == support.creature_in_sight_unit_id
    as "the go names the creature the press named, not the caster (unit 7)"
}

pub fn a_damage_spell_with_no_area_row_hits_the_primary_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, effects) = default_attack()
  assert struck_by(asked: the_go(effects:))
    == [support.creature_in_sight_unit_id]
    as "Spell4Effects 43221 is a Damage aimed at the primary target (targetFlags 2) and Spell4 26434 has no area row, so the creature the go names is the one it strikes"
}

// ---- a bag press of a planted parent ----

/// The base of the planted parent in the caster's bag.
const parent_base = 3

/// The caster with the planted parent in the bag at index 0.
fn holding_the_parent() -> Caster {
  cast_state.Caster(
    ..support.caster(),
    abilities: [Spell4BaseId(parent_base)],
    book: [Spell4BaseId(parent_base)],
  )
}

/// A Targeted parent of the hostile row (the punch's mechanics) that starts the punch through
/// a Proxy aimed at the primary target the moment it goes.
fn parent_of_the_punch() -> Spell {
  spell_plan.with_proxies(
    spell: Spell(
      ..support.child(spell4_id: support.parent_spell4_id, base: parent_base),
      targeting: punch().targeting,
    ),
    proxies: [
      spell_plan.Proxy(
        period: None,
        effect_id: Spell4EffectsId(90_002),
        delay_ms: 0,
        phase_flags: -1,
        condition: spell_plan.Always,
        tag: spend.always,
        target: spell_plan.OnPrimaryTarget,
        spell: punch(),
        ability: None,
        gains: [],
      ),
    ],
  )
}

/// A 0x9a of the parent at the creature with the client's cast id 9, taken by the rule.
fn parent_pressed(plans plans: Plans) -> #(State, List(Effect)) {
  let assert Ok(taken) =
    cast.take(
      target_of: picture,
      cast: cast_state.new(),
      asked: intent_support.pressed(body: support.press_body(
        client_cast_id: 9,
        bag_index: 0,
        target: support.creature_in_sight_unit_id,
        press: 1,
      )),
      caster: holding_the_parent(),
      plans:,
      now: support.at(ms: 1000),
    )
    as "the press is taken"
  taken
}

pub fn a_proxy_on_the_primary_target_starts_its_child_on_the_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, pressed) =
    parent_pressed(plans: support.plans_with(spell: parent_of_the_punch()))
  assert support.refusal_results(effects: pressed) == []
    as "the press of the parent at the creature is taken"
  // The parent's go has no one to strike; the Proxy fires when the go is answered, and the
  // child asks for its own go.
  let assert [parent_go] = support.goes_asked(effects: pressed)
    as "the parent has no cast time, so its press asks for its one go"
  let #(_, went) =
    support.went(
      cast: state,
      caster: support.caster(),
      now: support.at(ms: 1000),
      cast_id: parent_go.cast_id,
      phase: parent_go.phase,
      struck: [],
    )
  assert support.started_spell4_ids(effects: went) == [26_434]
    as "the parent's Proxy starts the punch at the go"
  assert list.map(support.started_in(effects: went), fn(start) {
      start.primary_target_unit_id
    })
    == [support.creature_in_sight_unit_id]
    as "the Proxy aims at the primary target, so the child's 0x7ff names the creature the parent named, not the caster"
  let assert [child_go] = support.goes_asked(effects: went)
    as "the child has no cast time, so it asks for its one go"
  assert child_go.primary_target == support.creature_in_sight_unit_id
    as "the child's go names the creature"
  assert struck_by(asked: child_go) == [support.creature_in_sight_unit_id]
    as "the child's Damage strikes the creature"
}

pub fn the_cast_start_and_confirm_carry_the_creature_as_primary_target_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, effects) =
    parent_pressed(plans: support.plans_with(spell: parent_of_the_punch()))
  assert list.map(support.confirmed_in(effects:), fn(confirmed) {
      confirmed.primary_target_unit_id
    })
    == [support.creature_in_sight_unit_id]
    as "the caster's 0x7fd names the creature, which the client stores at the cast's 0x158 (HandleSpellConfirmCast 0x1405a4e60)"
  let assert [CastStarted(start: started), ..] = support.tells(effects:)
    as "the map is told the cast started"
  assert started.primary_target_unit_id == support.creature_in_sight_unit_id
    as "the 0x7ff the viewers get names the creature (HandleSpellStart reads the primary target into the cast's +0x24)"
  let #(_, attack) = default_attack()
  assert list.map(support.started_in(effects: attack), fn(start) {
      start.primary_target_unit_id
    })
    == [support.creature_in_sight_unit_id]
    as "a default attack has no client cast id, so the caster gets the 0x7ff, and it names the creature"
}

// ---- the checks of the target ----

/// The parent of the punch's mechanics, given what the target checks read of it: the target's
/// life, the crowd-control states its mask names and the limits of its range.
fn aimed_parent(
  target_death target_death: spell_plan.CasterDeath,
  target_cc_mask target_cc_mask: Int,
  limits limits: spell_plan.Limits,
) -> Spell {
  let base = parent_of_the_punch()
  Spell(
    ..base,
    target_death:,
    target_cc_mask:,
    target_aim: spell_plan.TargetAim(..base.target_aim, limits:),
  )
}

/// The effects of a 0x9a of `spell` at the creature in sight, which is `creature`, taken by
/// the rule with the client's cast id 9.
fn pressed_at_the_creature(
  spell spell: Spell,
  creature creature: activate.Target,
) -> List(Effect) {
  let assert Ok(#(_, effects)) =
    cast.take(
      target_of: fn(unit_id) {
        case unit_id == support.creature_in_sight_unit_id {
          True -> creature
          False -> activate.Unseen
        }
      },
      cast: cast_state.new(),
      asked: intent_support.pressed(body: support.press_body(
        client_cast_id: 9,
        bag_index: 0,
        target: support.creature_in_sight_unit_id,
        press: 1,
      )),
      caster: holding_the_parent(),
      plans: support.plans_with(spell:),
      now: support.at(ms: 1000),
    )
    as "the press is taken"
  effects
}

/// The creature in sight as a harvest node the caster may not gather.
fn a_barred_node() -> activate.Target {
  let assert activate.Usable(..) as node = support.a_creature()
  activate.Usable(..node, barred: True)
}

/// The limits of a spell with no minimum and no vertical range, reaching `max` metres.
fn reaching(max max: Float) -> spell_plan.Limits {
  spell_plan.Limits(min: 0.0, max:, vertical: -1.0)
}

/// The creature in sight standing `metres` east of the caster, with its usual radius.
fn standing_east(metres metres: Float) -> activate.Body {
  let body = support.creature_body()
  activate.Body(
    ..body,
    place: start_place.moved(
      place: body.place,
      x: start_place.x(body.place) +. metres,
      y: start_place.y(body.place),
      z: start_place.z(body.place),
    ),
  )
}

/// The creature in sight, barred as the unit works it out for a player with no tradeskill.
fn a_node_of(creature_id creature_id: Int) -> activate.Target {
  let tables = fixture_tables.shared()
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(creature_id))
    as "the fixture holds the node"
  let barred =
    tool_press.barred_of(
      tables:,
      activations: activate.activations(tables:),
      cast: cast_state.new(),
      caster: support.caster(),
    )(support.creature_in_sight_unit_id, row, -1)
  let assert activate.Usable(..) as node = support.a_creature()
  activate.Usable(..node, barred:)
}

pub fn a_player_with_no_tradeskill_may_strike_a_plant_test() -> Nil {
  use <- owned_test.run(60_000)
  assert dict.is_empty(support.caster().checker.tradeskill_tiers)
    as "the caster holds no tradeskill"
  let refused = fn(creature_id) {
    support.refusal_results(effects: pressed_at_the_creature(
      spell: aimed_parent(
        target_death: spell_plan.CannotBeDead,
        target_cc_mask: 0,
        limits: reaching(max: 35.0),
      ),
      creature: a_node_of(creature_id:),
    ))
  }
  // Creature2 38681 is a Prickly Cactus, 18563 an Iron Node; 181 is TradeskillTier, which
  // the client refuses every cast at a node with (`0x140466b90`).
  assert refused(38_681) == [] as "a plant bars no cast"
  assert refused(18_563) == [181] as "an Iron Node bars a player without Mining"
}

pub fn a_press_at_a_creature_its_state_or_gate_refuses_starts_no_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        "a spell whose target cannot be dead, at a dead creature: 106 Target_CannotBeDead",
        spell_plan.CannotBeDead,
        0,
        support.a_creature_as(
          alive: False,
          held: [],
          body: support.creature_body(),
        ),
        106,
      ),
      #(
        "a spell whose target must be dead, at a living creature: 107 Target_MustBeDead",
        spell_plan.MustBeDead,
        0,
        support.a_creature(),
        107,
      ),
      #(
        "the life is tested before the range: a dead creature beyond the reach is refused 106, not 105",
        spell_plan.CannotBeDead,
        0,
        support.a_creature_as(
          alive: False,
          held: [],
          body: standing_east(metres: 100.0),
        ),
        106,
      ),
      #(
        "a crowd-control state the spell's mask names, held by the creature: the target result of Stun (bit 0), after the life",
        spell_plan.AliveOrDead,
        1,
        support.a_creature_as(
          alive: True,
          held: [crowd_control_state.Stun],
          body: support.creature_body(),
        ),
        crowd_control.target_result(state: crowd_control_state.Stun),
      ),
      #(
        "a harvest node the caster may not gather, pressed with an ability: 181 TradeskillTier (`0x140466b90`)",
        spell_plan.CannotBeDead,
        0,
        a_barred_node(),
        181,
      ),
    ],
    fn(row) {
      let #(why, target_death, target_cc_mask, creature, result) = row
      let effects =
        pressed_at_the_creature(
          spell: aimed_parent(
            target_death:,
            target_cc_mask:,
            limits: reaching(max: 35.0),
          ),
          creature:,
        )
      assert support.refusal_results(effects:) == [result] as why
      assert support.started_spell4_ids(effects:) == []
        as "a refused press starts no cast"
    },
  )
}

pub fn a_press_at_a_creature_beyond_the_spells_range_is_refused_with_the_range_result_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        "a creature 100 m away, a reach of 35 m: 105 TargetRangeMax",
        reaching(max: 35.0),
        standing_east(metres: 100.0),
        Some(105),
      ),
      #(
        "a creature at the caster's side, a minimum of 5 m: 104 TargetRangeMin",
        spell_plan.Limits(min: 5.0, max: 35.0, vertical: -1.0),
        support.creature_body(),
        Some(104),
      ),
      #(
        "a creature in reach: the cast starts",
        reaching(max: 35.0),
        standing_east(metres: 20.0),
        None,
      ),
    ],
    fn(row) {
      let #(why, limits, body, result) = row
      let effects =
        pressed_at_the_creature(
          spell: aimed_parent(
            target_death: spell_plan.AliveOrDead,
            target_cc_mask: 0,
            limits:,
          ),
          creature: support.a_creature_as(alive: True, held: [], body:),
        )
      case result {
        Some(result) -> {
          assert support.refusal_results(effects:) == [result] as why
          assert support.started_spell4_ids(effects:) == []
            as "a refused press starts no cast"
        }
        None -> {
          assert support.refusal_results(effects:) == [] as why
          assert support.goes_asked(effects:) != []
            as "a press at a creature in reach asks for its go"
        }
      }
    },
  )
}

pub fn a_press_at_a_creature_the_client_refuses_and_the_server_does_not_read_is_listed_as_a_gap_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  list.each(
    [
      #(101, ["press at a creature", "facing"]),
      #(103, ["press at a creature", "(103)"]),
      #(96, ["press at a creature", "invulnerable"]),
      #(89, ["press at a creature", "(89)"]),
      #(108, ["press at a creature", "(108, 109)"]),
    ],
    fn(row) {
      let #(result, words) = row
      assert list.any(press.gaps(), fn(entry) {
        list.all(words, string.contains(entry.missing, _))
      })
        as {
          "the client's refusal "
          <> int.to_string(result)
          <> " of a press at a creature is not read, so the gap list holds an entry with "
          <> string.join(words, " and ")
        }
    },
  )
}

// ---- the client's tables ----

/// Whether an effect aims at the primary target alone: targetFlags holds the value 2 and not 4.
fn aims_at_the_primary_target_alone(
  effect effect: spell4_effects.Spell4Effects,
) -> Bool {
  int.bitwise_and(effect.target_flags, 2) == 2
  && int.bitwise_and(effect.target_flags, 4) == 0
}

pub fn a_press_at_a_creature_is_judged_ok_for_each_loaded_targeted_spell_with_a_primary_target_effect_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("world_data")
  use <- whole_data.sweep(needs: [whole_data.client_tables()])
  let tables = client_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  let effects = spell_plan.effects_by_spell(tables:)
  let drawn =
    list.map(spell4_telegraph.all(tables), fn(row) { row.spell4_id })
    |> set.from_list
  let shape =
    list.filter(spell4.all(tables), fn(row) {
      row.spell4_aoe_target_constraints_id == 0
      && !set.contains(drawn, row.id)
      && targeted(tables:, row:)
      && list.any(
        result.unwrap(dict.get(effects, row.id), []),
        aims_at_the_primary_target_alone,
      )
    })
  assert list.length(shape) == 24_407
    as "the client's tables hold 24,407 Spell4 rows with no area row and no telegraph row, of a Targeted base and with an effect aimed at the primary target alone (counted with tools/table_rows over Spell4, Spell4Base, Spell4TargetMechanics, Spell4Telegraph and Spell4Effects)"
  let loaded =
    list.filter_map(shape, fn(row) {
      spell_plan.spell_alone(tables:, sources:, spell4_id: row.id, chain: [])
    })
  assert list.length(loaded) >= 23_910
    as "of those rows, at least 23,910 load as a plan; the rest are refused at load by the plan's own readers (a row it does not read) and are never cast"
  list.each(loaded, fn(spell) {
    assert judged(spell:, named: support.creature_in_sight_unit_id)
      == Ok(the_creature_named())
      as {
        "Spell4 "
        <> int.to_string(spell.spell4_id.value)
        <> " is Targeted and its primary-target effect reaches the creature a press names"
      }
  })
}

/// Whether the row's Spell4Base is of the Targeted kind.
fn targeted(tables tables: store.Tables, row row: spell4.Spell4) -> Bool {
  target_mechanic.targeting_of(
    tables:,
    base_id: spell4.spell4_base_id_base_spell(row),
  )
  |> result.map(fn(targeting) { targeting.kind == Targeted })
  |> result.unwrap(False)
}
