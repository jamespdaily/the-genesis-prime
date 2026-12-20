//// The plans of the activate spells (genesis_prime/shared/spell/activate) from the client's own
//// tables: every spell a Creature2 row names in an activate column, and the default spell,
//// is planned or has one named reason. Expected values come from the client's Spell4 and
//// Creature2 tables.

import connection/intent_support
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/spell_effect_result
import genesis_prime/data/message/spell_go
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Spell4ConditionsId, Spell4EffectsId, Spell4Id,
}
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_conditions
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/platform/step/step.{LogDebug, LogWarning}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/spell/activate.{
  CannotBePlanned, NoSpell4Row, Planned,
}
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_plan.{
  AliveOrDead, CannotBeDead, MustBeDead,
}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/set
import gleam/string
import support/client_tables
import support/fixture_tables
import support/place_support
import support/planted_table.{Integer}
import tools/coverage/effect_row
import tools/owned_test
import unit/cast/cast_support
import unitest

pub fn every_activate_spell_has_a_plan_or_a_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("registry")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let activations = activate.activations(tables:)
  let named =
    list.flat_map(creature2.all(tables), fn(row) {
      list.map(activate.creature_of(row:).columns, fn(column) {
        column.spell4_id
      })
    })
    |> list.filter(fn(spell4_id) { spell4_id != 0 })
    |> list.append([activations.default_spell])
    |> set.from_list
    |> set.to_list
    |> list.sort(by: int.compare)
  assert list.length(named) > 2000
    as "the client's Creature2 rows name more than 2000 distinct activate spells (2,124 at the time of writing, with the default spell)"
  assert list.all(named, fn(spell4_id) {
    dict.has_key(activations.spells, spell4_id)
  })
    as "the load holds a plan or a reason for every spell a column names, and for the default spell"
  let outcomes =
    list.map(named, fn(spell4_id) {
      let assert Ok(planned) = activate.planned_of(activations:, spell4_id:)
      #(spell4_id, planned)
    })
  assert list.filter_map(outcomes, fn(outcome) {
      case outcome.1 {
        NoSpell4Row -> Ok(outcome.0)
        Planned(..) | CannotBePlanned(..) -> Error(Nil)
      }
    })
    == [6754, 6755, 24_941, 30_850, 33_436, 34_250, 38_375]
    as "Spell4 has no row for exactly these seven activate spells of Creature2 (each is refused with result 4, SpellUnknown)"
  let reasons =
    list.filter_map(outcomes, fn(outcome) {
      case outcome.1 {
        CannotBePlanned(why:) -> Ok(#(outcome.0, why))
        Planned(..) | NoSpell4Row -> Error(Nil)
      }
    })
  assert list.all(reasons, fn(reason) { string.starts_with(reason.1, "the ") })
    as "each spell the plan cannot build holds the plan's own reason in words: the Spell4 row and the effect it does not read, or the table row it lacks"
  assert list.length(reasons) == 218
    as "218 of the activate spells cannot be planned: 43 hold an effect the plan does not read (1 an effect behind an apply prerequisite of a type the server does not decode: Spell4 58836 (effect 141445, type 149); a gate of type 117 is decided, no public event being active, so Spell4 47811 (effect 112402, caster apply 20380) and 56564 (effect 134965, caster apply 14401) are planned; a gate of type 12 is decided, so Spell4 32593 (effect 61526, target apply 22) is planned and Spell4 81708 is refused for its effect 214860, aimed at the target or an area, instead, the table's rows read with `table_rows -- Spell4Effects` and `-- Prerequisite`; a gate of type 44 over creature and faction groups is decided since #1802, so Spell4 72622 (effect 187557, target apply 31022) is planned, Spell4 35706 (effect 72383 of Spell4 35705, target apply 10088) and Spell4 33213 (effect 195954 of Spell4 33240, target apply 35197) are refused for a row that aims at the target or an area instead, and Spell4 50156 (effect 146924 of Spell4 60727, target apply 20183) for the DisguiseOutfit row 146936 of Spell4 41048; a lasting row behind a caster apply of an undecoded type is refused because no go can check it; a gate of type 76 is decided since #1802, so Spell4 48619 (effect 114668, target apply 20647) is planned and Spell4 82228 (its effect 216305 behind target apply 38432) is refused for its Fluff row instead; 4 an effect aimed past the caster behind a target apply prerequisite of type 15, which reads what the casts held on the unit it strikes hold (#569): Spell4 72314, 72315, 72316 and 72317, each through Spell4 75843's effect 198286; a gate of type 12 is read on a press target too, so Spell4 25911 (effect 42095, targetFlags 3, target apply 681) is planned; 2 a row that keeps a state on the area's units, aimed by flags 5 or 7 in a spell that hits no foes (#834): Spell4 31307 (effect 135752) and 51321 (effect 120818); 1 a UnitPropertyModifier row with a parameter that has a factor, which the plan does not read: Spell4 43113, the spell of Creature2 43108 Dodger's Finesse, whose effect 98517 (type 11, targetFlags 1, a 30-minute Finesse buff on the caster) holds a parameter of type 2 at 0.2, read with `table_rows -- Spell4Effects 98517`; then a DisguiseOutfit, a SpellForceRemove, a VitalModifier of a vital the plan does not read (Spell4 59770, 59771 and 59772, the Clarity Elixirs' ticking Focus gains, are planned since Focus is read), a Stealth or a Proxy row, a missing Spell4Base row, or a Proc row the caster holds beside a summon effect (type 98), which the server does not build: Spell4 73275 through its Proxy 193699 to Spell4 73125, whose Proc 189684 sits beside the Q9396 Probebot's summon 189689 of Creature2 63677) and 173 more hold an effect other than Activate aimed at the target or an area of a type some rule reads for that aim (a Proxy, Damage, Fluff, a ForcedMove aimed by flags 2, 4 or 6 and so on), which an activate cast, striking no one, would lose: the press is refused as not built, with the reason logged once; a row of a type no rule reads is dropped by every cast and refuses nothing, and so are a RavelSignal aimed at the target alone, behind no gate the server cannot read, and a Heal aimed at the target (the six spells that hold one are planned, see an_activate_spell_whose_target_row_is_a_heal_is_planned_test)"
  assert list.count(reasons, fn(reason) {
      string.contains(reason.1, "aims at the target or an area")
    })
    == 175
    as "175 of the 218 are refused for an effect aimed at the target or an area, Spell4 81708 (effect 214860) among them since its type 12 gate is decided, seven of them for a row aimed by flags 3, which the plan read as an unread aim before #794 (Spell4 29659, 34728, 40529, 44980, 47304, 64848 and 75778): Spell4 24240, 47193, 72381 and 76226, whose ForcedMove rows (targetFlags 2) the activate cast would lose, Spell4 82228, whose Fluff row 216478 (targetFlags 2) the activate cast would lose now that its RavelSignal row 216305 behind type 76 no longer refuses it, and Spell4 38392, whose ForcedMove 58586 of Spell4 31489 is planned since the plan reads a target apply prerequisite; Spell4 35706 and 33213 are among them since #1802 decides their type 44 gates: their effects 72384 and 64332, aimed at the primary target (targetFlags 2), are the reason"
  let assert Ok(friendly) = list.key_find(reasons, 71_989)
    as "Spell4 71989 cannot be planned"
  assert string.contains(friendly, "184889")
    && string.contains(friendly, "aims at the target or an area")
    as "Spell4 71989's Proxy reads as the caster alone, so the friendly-area sentence is gone and its effect 184889, aimed at the target or an area, is the reason: an activate cast strikes no one"
  let assert Ok(why) = list.key_find(reasons, 38_392)
    as "Spell4 38392 (Creature2 19232's spell) is among them"
  assert string.contains(why, "82255")
    as "its tree holds the Proxy 82255 aimed at the primary target (targetFlags 2) beside its Activate row 82254, which the activate cast, striking no one, would lose"
  let method_of = fn(spell4_id) {
    let assert Ok(Planned(spell:, ..)) =
      activate.planned_of(activations:, spell4_id:)
    spell.method
  }
  assert method_of(activations.default_spell) == spell_plan.Normal
    as "the default spell 8 is a plain cast (Spell4 8, castMethod 0)"
  assert method_of(1817) == spell_plan.Normal
    as "Spell4 1817, the Seaspine Mollusk's spell, is a plain cast"
  assert list.any(outcomes, fn(outcome) {
    case outcome.1 {
      Planned(spell:, ..) -> spell.method == spell_plan.ClientSideInteraction
      NoSpell4Row | CannotBePlanned(..) -> False
    }
  })
    as "some activate spells are castMethod 5 (client side interaction), which the cast rule does not build: the plan holds them and the press is refused as not built"
}

pub fn an_activate_spell_whose_target_row_is_a_heal_is_planned_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let activations = activate.activations(tables: client_tables.shared())
  let assert Ok(Planned(effects:, dropped:, ..)) =
    activate.planned_of(activations:, spell4_id: 34_519)
    as "Spell4 34519 (a Creature2 activate spell) is planned: its one row, Spell4Effects 68328, is a Heal (effectType 10) aimed at the primary target (targetFlags 2), and the activate cast strikes no one, so the heal lands nothing at the creature, as before the heal rows were read"
  assert effects == [] as "Spell4 34519 holds no Activate row"
  assert dropped.signals == [] as "and no RavelSignal row"
  let effects = list.flat_map(activated(spell4_id: 34_519), fn(step) { step.1 })
  assert cast_support.caster_change_starts(effects:) == []
    as "an activate cast of Spell4 34519 changes nothing of the caster, its health included: its one row is a heal aimed at the creature"
  assert list.any(cast_support.logs(effects:), fn(line) {
    line.0 == LogDebug
    && string.contains(line.1, "68328")
    && string.contains(line.1, "is aimed at the unit 5000, not the caster")
  })
    as "and the go logs, at debug, that Spell4Effects 68328 is aimed at the creature, not the caster, so it lands nothing"
  list.each([39_299, 39_536, 54_204, 66_484, 66_599], fn(spell4_id) {
    assert case activate.planned_of(activations:, spell4_id:) {
      Ok(Planned(..)) -> True
      Ok(CannotBePlanned(..)) | Ok(NoSpell4Row) | Error(Nil) -> False
    }
      as "Spells 39299, 39536, 54204, 66484 and 66599 each hold a Heal row aimed at the primary target (targetFlags 2: Spell4Effects 85838, 86708, 128152, 167059 and 167201) beside Activate rows (effectType 7) and rows of types no rule reads for that aim (82, 107 and 112), so the heal is the only row that refused them"
  })
}

pub fn an_activate_spell_with_a_despawn_row_still_plans_and_drops_the_row_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects 2821 is the Activate row of Spell4 1817 (targetFlags 2, delay 0,
  // `Spell4Effects.effectType.7`). A DespawnUnit row (type 97) aimed at the target is added
  // beside it, the shape of the 218 client rows in spells that hold an Activate row
  // ("Instant Activate + Despawn"); the fixture's one row in an activate spell, 163634 of
  // Spell4 29217, sits beside a CCStateSet row that refuses the spell for another reason,
  // so the row is added as a copy.
  // The activate cast strikes no unit, so a plan that read the row would refuse the spell
  // (result 285) and stop the activation that works today.
  fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 2821,
    id: 99_097,
    with: [#("effectType", Integer(97))],
    body: fn(tables) {
      let activations = activate.activations(tables:)
      let assert Ok(Planned(effects:, dropped:, ..)) =
        activate.planned_of(activations:, spell4_id: 1817)
        as "Spell4 1817 is still planned"
      assert list.map(effects, fn(effect) { effect.effect_id.value }) == [2821]
        as "its Activate row stays, so it still activates"
      assert list.map(dropped.despawns, fn(effect_id) { effect_id.value })
        == [99_097]
        as "the despawn row is the one the activate cast drops"
      assert dropped.signals == []
      let assert Ok(row) =
        spell4_effects.get(tables:, id: Spell4EffectsId(99_097))
      assert effect_row.unread_by_type(tables:, effects: [row])
        == dict.from_list([#(97, 1)])
        as "the measure counts the dropped row missing, not read"
    },
  )
}

pub fn a_despawn_row_in_a_spell_a_creature_names_with_no_activate_row_is_dropped_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects 2821 is the one Activate row of Spell4 1817, which a Creature2 activate
  // column names. Its type becomes DespawnUnit (97, aimed at the target by targetFlags 2),
  // so the spell holds a despawn row and no Activate row, the shape of the spells a
  // creature's activate column names with no Activate row of their own.
  // The activate cast still plans the spell and drops the row, so the measure must not
  // count it read.
  fixture_tables.changed(
    table: "Spell4Effects",
    id: 2821,
    with: [#("effectType", Integer(97))],
    body: fn(tables) {
      let activations = activate.activations(tables:)
      let assert Ok(Planned(effects:, dropped:, ..)) =
        activate.planned_of(activations:, spell4_id: 1817)
        as "Spell4 1817 is still planned"
      assert effects == [] as "the spell holds no Activate row"
      assert list.map(dropped.despawns, fn(effect_id) { effect_id.value })
        == [2821]
        as "the despawn row is the one the activate cast drops"
      let assert Ok(row) =
        spell4_effects.get(tables:, id: Spell4EffectsId(2821))
      assert effect_row.unread_by_type(tables:, effects: [row])
        == dict.from_list([#(97, 1)])
        as "the measure counts the dropped row missing, not read"
    },
  )
}

/// The press of an activate cast of `spell4_id` on a creature at the caster's own place,
/// whose caster holds 500 of its 736 health and 250 of its 450 shield, with the timed steps
/// that follow it: the first step is the press itself, at 1000 ms. The spell is named by
/// the creature's one column behind no prerequisite, and a cast time of 2000 ms.
fn activated(
  spell4_id spell4_id: Int,
) -> List(#(Int, List(cast_state.Effect))) {
  let activations = activate.activations(tables: client_tables.shared())
  let place =
    place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x: 4096.0,
      y: 0.0,
      z: 512.0,
    )
  let caster =
    cast_state.Caster(
      ..cast_support.caster(),
      place:,
      vitals: damage.Vitals(
        health: 500,
        max_health: 736,
        shield: 250,
        max_shield: 450,
      ),
    )
  let assert Ok(body) =
    cast_activate.encode(CastActivate(client_cast_id: 9, target_unit_id: 5000))
    as "the message fits"
  let assert Ok(#(state, pressed)) =
    cast.activate(
      cast: cast_state.new(),
      press: intent_support.activation(body:),
      caster:,
      activations:,
      target_of: fn(_) {
        activate.Usable(
          spawn_id: SpawnId(1),
          creature_id: 26_462,
          creature: activate.Creature(
            columns: [activate.Column(prerequisite_id: 0, spell4_id:)],
            cast_time_ms: 2000,
            min_range: 0.0,
            max_range: 5.0,
            flags: 0,
          ),
          checklist_index: 0,
          link: activate.NoLink,
          body: activate.Body(place:, radius: 0.25),
          alive: True,
          in_combat: False,
          held: [],
          unit_states: [],
          withheld: option.None,
        )
      },
      caster_radius: 0.5,
      now: cast_support.at(ms: 1000),
    )
    as "the press of a spell the plan reads is taken"
  let #(_, fired) =
    cast_support.run_timers_each(
      caster:,
      state:,
      effects: pressed,
      from_ms: 1000,
      struck_of: fn(_) { [] },
    )
  [#(1000, pressed), ..fired]
}

/// The go of the cast, decoded, and the time of the step that wrote it.
fn go_of(
  steps steps: List(#(Int, List(cast_state.Effect))),
) -> #(Int, spell_go.SpellGo) {
  let assert [#(at_ms, go)] =
    list.flat_map(steps, fn(step) {
      list.map(
        cast_support.frames_of(message_id: spell_go.message_id, effects: step.1),
        fn(frame) { #(step.0, frame) },
      )
    })
    as "the cast goes once"
  let assert Ok(decoded) = spell_go.decode(go.body)
    as "a 0x7f4 the rule wrote decodes"
  #(at_ms, decoded)
}

/// The time of each step that starts this heal of the caster.
fn heals_started(
  steps steps: List(#(Int, List(cast_state.Effect))),
  cast_id cast_id: Int,
  effect_id effect_id: Int,
  amount amount: Int,
) -> List(Int) {
  list.filter_map(steps, fn(step) {
    case
      list.contains(
        step.1,
        cast_state.CasterChangeStarts(
          source: cast_support.source_of(cast_id:, effect_id:),
          change: cast_state.Heal(
            vital: effect_kind.Health,
            amount:,
            critical: False,
          ),
        ),
      )
    {
      True -> Ok(step.0)
      False -> Error(Nil)
    }
  })
}

pub fn an_activate_cast_of_spell_37605_lands_its_delayed_heal_on_the_player_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  // Spell4Effects 80113 (Spell4 37605, effectType 10, targetFlags 1: the caster, delay 500)
  // holds multiplier 1.5, flat part 0 and no parameter, so its value is 0 (`0x140565600`):
  // the heal is read, the go lists it on the caster with a Heal description of 0 and it
  // lands on the caster 500 ms after the go, healing nothing.
  let steps = activated(spell4_id: 37_605)
  let #(go_at, go) = go_of(steps:)
  assert heals_started(
      steps:,
      cast_id: go.cast_id,
      effect_id: 80_113,
      amount: 0,
    )
    == [go_at + 500]
    as "the heal row is read: it lands on the caster at the go plus its delay of 500, with 1.5 x 0"
  let assert [heal] =
    list.flat_map(go.targets, fn(target) { target.effects })
    |> list.filter(fn(info) { info.spell4_effects_id == 80_113 })
    as "the go lists row 80113 once"
  assert heal.delay_ms == 500
    as "opcode.0x7f4.target_info: the go lists the heal at its delay of 500"
  let assert spell_effect_result.Damage(shown) = heal.result
    as "listed with a damage description"
  assert shown.description.health_damage_with_overkill == 0
    && shown.description.overkill == 0
    && shown.description.damage_type == damage_type.Heal
    as "spell.heal_result_log: the description is a Heal of 0 with no overheal"
}

pub fn the_hoverboard_activate_spell_is_planned_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let activations = activate.activations(tables: client_tables.shared())
  let assert Ok(Planned(spell:, ..)) =
    activate.planned_of(activations:, spell4_id: 86_744)
    as "Spell4 86744, the tutorial hoverboard's activate spell (Creature2 73419), is planned: its Proxy chain 85562 to 85563 holds only rows the plan reads"
  let assert [mount] = spell_plan.payloads(spell:, as_kind: spell_plan.as_proxy)
    as "Spell4Effects 226437 is the Proxy to Spell4 85562"
  assert mount.spell.spell4_id == Spell4Id(85_562)
  let assert [ride] =
    spell_plan.payloads(spell: mount.spell, as_kind: spell_plan.as_proxy)
    as "Spell4Effects 224969 is 85562's Proxy to Spell4 85563 (SummonMount 224965 is left out until the ride is read)"
  assert ride.spell.spell4_id == Spell4Id(85_563)
  assert list.map(
      spell_plan.payloads(spell: ride.spell, as_kind: spell_plan.as_control),
      fn(control) { control.effect_id },
    )
    == [Spell4EffectsId(224_967)]
    as "85563's CCStateSet 224967 is its one state"
  assert list.map(
      spell_plan.restrictions_in_phase(
        spell: ride.spell,
        phase: 0,
        spent: option.None,
      ),
      fn(control) {
        #(
          control.aim,
          control.row.state,
          lasts.is_until_removed(control.row.lasts),
        )
      },
    )
    == [
      #(spell_plan.AimsAtCaster, crowd_control_state.AbilityRestriction, True),
    ]
    as "224967 holds Ability Restriction (dataBits00 27) on the caster until removed (targetFlags 1, flags 2)"
}

pub fn the_probe_console_activate_spell_is_not_planned_because_its_probebot_summon_is_not_built_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.guard(client_tables.present())
  let activations = activate.activations(tables: client_tables.shared())
  let assert Ok(activate.CannotBePlanned(why:)) =
    activate.planned_of(activations:, spell4_id: 73_275)
    as "Spell4 73275, the activate spell of Creature2 63712 (Eldan Maintenance Controls, the Q9396 Probe Console), has an activate entry"
  assert string.contains(
    why,
    "its summon (type 98, Creature2 63677) is not built",
  )
    as "Spell4 73125's Proc 189684 lands on the caster without the Probebot its summon 189689 makes, so the spell stays unplanned for the summon"
  assert string.contains(why, "189684") && string.contains(why, "189689")
    as "the reason names the Proc row and the summon row"
}

/// What the plan holds of the spell's target death, from the fixture's rows.
fn target_death_of(
  activations activations: activate.Activations,
  spell4_id spell4_id: Int,
) -> spell_plan.CasterDeath {
  let assert Ok(Planned(spell:, ..)) =
    activate.planned_of(activations:, spell4_id:)
    as "the spell is planned"
  spell.target_death
}

pub fn an_activate_spells_target_row_says_whether_its_target_may_be_dead_test() -> Nil {
  use <- owned_test.run(60_000)
  let activations = activate.activations(tables: fixture_tables.shared())
  assert target_death_of(activations:, spell4_id: 1817) == CannotBeDead
    as "Spell4 1817's target row is Spell4Conditions 15 (mask 129, value 0): bit 0 is in the mask and not in the value, so a dead target is refused (0x1403b2240 lines 63-77)"
  assert target_death_of(activations:, spell4_id: 6772) == AliveOrDead
    as "Spell4 6772's target row is Spell4Conditions 4 (mask 0): the cast tests no death"
  // No activate spell has a must-be-dead target; Spell4Conditions 16 (mask 225, value 1)
  // is the client's own must-be-dead row, which Spell4 596 names.
  let must_be_dead =
    fixture_tables.changed(
      table: "Spell4",
      id: 1817,
      with: [#("spell4ConditionsIdTarget", Integer(16))],
      body: fn(tables) {
        target_death_of(
          activations: activate.activations(tables:),
          spell4_id: 1817,
        )
      },
    )
  assert must_be_dead == MustBeDead
    as "Spell4Conditions 16 holds bit 0 in the mask and in the value: a living target is refused"
}

/// The target death the row of the spell's target conditions asks for, read from the
/// mask and value bits (0x1403b2240 lines 63-77), not from the plan.
fn death_of_row(
  row row: spell4_conditions.Spell4Conditions,
) -> spell_plan.CasterDeath {
  case
    int.bitwise_and(row.condition_mask, 1),
    int.bitwise_and(row.condition_value, 1)
  {
    0, _ -> AliveOrDead
    _, 0 -> CannotBeDead
    _, _ -> MustBeDead
  }
}

pub fn every_activate_creatures_target_death_matches_its_conditions_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let activations = activate.activations(tables:)
  let spells_of_creatures =
    list.filter_map(creature2.all(tables), fn(row) {
      case
        list.filter(activate.creature_of(row:).columns, fn(column) {
          column.spell4_id != 0
        })
      {
        [] -> Error(Nil)
        columns -> Ok(list.map(columns, fn(column) { column.spell4_id }))
      }
    })
  assert list.length(spells_of_creatures) == 8463
    as "8,463 Creature2 rows name an activate spell (a count of the table's dump)"
  let target_row_of = fn(spell4_id) {
    // A spell with no Spell4 row has no conditions to read.
    case spell4.get(tables:, id: Spell4Id(spell4_id)) {
      Error(Nil) -> Error(Nil)
      Ok(row) ->
        case spell4.spell4_conditions_id_target(row).value {
          0 -> Ok(spell4_conditions.Spell4Conditions(0, 0, 0))
          conditions_id -> {
            let assert Ok(conditions) =
              spell4_conditions.get(
                tables:,
                id: Spell4ConditionsId(conditions_id),
              )
              as "the Spell4 row's target conditions row exists"
            Ok(conditions)
          }
        }
    }
  }
  assert list.count(spells_of_creatures, fn(spells) {
      list.any(spells, fn(spell4_id) {
        case target_row_of(spell4_id) {
          Ok(row) -> death_of_row(row:) == CannotBeDead
          Error(Nil) -> False
        }
      })
    })
    == 7903
    as "7,903 of the 8,463 creatures have an activate spell whose target row refuses a dead target; the count is an own count over the dumps of Creature2, Spell4 and Spell4Conditions"
  let distinct = list.flatten(spells_of_creatures) |> list.unique
  assert list.all(distinct, fn(spell4_id) {
    case target_row_of(spell4_id) {
      Ok(row) -> int.bitwise_and(row.condition_mask, int.bitwise_not(227)) == 0
      Error(Nil) -> True
    }
  })
    as "no activate spell's target row tests a bit but 0, 1, 5, 6 and 7 (mask 227): the plan reads those and refuses a spell with another"
  let planned =
    list.filter_map(distinct, fn(spell4_id) {
      case activate.planned_of(activations:, spell4_id:) {
        Ok(Planned(spell:, ..)) -> Ok(#(spell4_id, spell.target_death))
        Ok(NoSpell4Row) | Ok(CannotBePlanned(..)) | Error(Nil) -> Error(Nil)
      }
    })
  assert planned != [] as "some activate spells are planned"
  assert list.all(planned, fn(spell) {
    let assert Ok(row) = target_row_of(spell.0)
    spell.1 == death_of_row(row:)
  })
    as "each planned spell's target death is its target row's bit 0 and value"
  assert list.all(planned, fn(spell) { spell.1 != MustBeDead })
    as "no activate spell has a must-be-dead target"
}

pub fn an_activate_spell_whose_target_row_tests_a_bit_the_plan_does_not_model_is_not_planned_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Conditions 2 has the mask 1773: bits 0, 2, 3, 5, 6, 7, 9 and 10; the plan reads
  // bits 0, 1, 5, 6 and 7 of the target row, so bits 2, 3, 9 and 10 are not planned.
  let #(planned, pressed) =
    fixture_tables.changed(
      table: "Spell4",
      id: 1817,
      with: [#("spell4ConditionsIdTarget", Integer(2))],
      body: fn(tables) {
        let activations = activate.activations(tables:)
        let assert Ok(planned) =
          activate.planned_of(activations:, spell4_id: 1817)
        #(planned, pressed_with(activations:))
      },
    )
  let assert CannotBePlanned(why:) = planned
    as "a target row with a bit the plan does not model is a plan the server cannot judge"
  assert string.starts_with(why, "the ")
    && string.contains(why, "1817")
    && string.contains(why, "1773")
    as "the reason names the spell and the row's mask"
  assert cast_support.refusal_results(effects: pressed)
    == [cast_result.to_value(cast_result.IllegalSpellCast)]
    as "a press of a spell the plan cannot build is refused as not built (285)"
  let assert [#(LogWarning, line)] = cast_support.logs(effects: pressed)
    as "the refusal is logged"
  assert string.contains(line, "1773")
}

/// The effects of a press at a creature of Spell4 1817 standing in range.
fn pressed_with(
  activations activations: activate.Activations,
) -> List(cast_state.Effect) {
  let place =
    place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x: 4096.0,
      y: 0.0,
      z: 512.0,
    )
  let assert Ok(body) =
    cast_activate.encode(CastActivate(client_cast_id: 9, target_unit_id: 5000))
    as "the message fits"
  let assert Ok(#(_, effects)) =
    cast.activate(
      cast: cast_state.new(),
      press: intent_support.activation(body:),
      caster: cast_state.Caster(..cast_support.caster(), place:),
      activations:,
      target_of: fn(_) {
        activate.Usable(
          spawn_id: SpawnId(1),
          creature_id: 26_462,
          creature: activate.Creature(
            columns: [activate.Column(prerequisite_id: 0, spell4_id: 1817)],
            cast_time_ms: 2000,
            min_range: 0.0,
            max_range: 5.0,
            flags: 0,
          ),
          checklist_index: 0,
          link: activate.NoLink,
          body: activate.Body(place:, radius: 0.25),
          alive: True,
          in_combat: False,
          held: [],
          unit_states: [],
          withheld: option.None,
        )
      },
      caster_radius: 0.5,
      now: cast_support.at(ms: 1000),
    )
    as "a refusal is an answer, not an error"
  effects
}
