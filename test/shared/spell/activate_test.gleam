//// The activate cast's pick of a spell (genesis_prime/shared/spell/activate): which of a creature's
//// four activate columns the client casts when the player right-clicks it. Expected values
//// come from the client's pick, `0x14046c580` (fact `opcode.0x97.pick`), and the rows of the
//// Seaspine Mollusk, Creature2 26462, in the client's tables.

import genesis_prime/data/message/recall_action.{
  type RecallAction, Other, RecallBind, RecallDeath, RecallHouse,
}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id, Spell4EffectsId}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_base
import genesis_prime/shared/quest/prerequisite.{Fails, NotRead, Passes}
import genesis_prime/shared/spell/activate.{
  ActivateEffect, CannotBePlanned, Column, Creature, NoActivateSpell, Picked,
  Planned, Unread,
}
import genesis_prime/shared/spell/spell_plan
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/set
import gleam/string
import shared/quest/prerequisite_support
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test
import unitest

/// A creature of these columns, with the cast time and range of no row.
fn creature_of(columns columns: List(#(Int, Int))) -> activate.Creature {
  Creature(
    columns: list.map(columns, fn(column) {
      Column(prerequisite_id: column.0, spell4_id: column.1)
    }),
    cast_time_ms: 0,
    min_range: 0.0,
    max_range: 0.0,
    flags: 0,
  )
}

pub fn activate_pick_takes_first_passing_column_test() -> Nil {
  use <- owned_test.run(5000)
  // The prerequisites the check answers: 11 and 13 pass, 12 fails, 14 holds a condition the
  // server does not read.
  let check = fn(prerequisite_id) {
    case prerequisite_id {
      11 | 13 -> Passes
      14 -> NotRead(prerequisite_type: 999)
      _ -> Fails
    }
  }
  let picked = fn(columns) {
    activate.pick(creature: creature_of(columns:), default_spell: 8, check:)
  }
  assert picked([#(0, 100), #(11, 200)]) == Picked(spell4_id: 100)
    as "0x14046c580: a column whose prerequisite is 0 wins without a check"
  assert picked([#(12, 100), #(13, 200), #(11, 300)]) == Picked(spell4_id: 200)
    as "0x14046c580: a failing first column is skipped, and the first passing one wins even when a later one passes too"
  assert picked([#(12, 100), #(12, 200)]) == Picked(spell4_id: 8)
    as "0x14046c580: when no column passes the pick stays GameFormula 414's dataint0, 8"
  assert picked([#(12, 100), #(11, 0), #(13, 300)]) == NoActivateSpell
    as "0x14046c580: a passing column whose spell is 0 wins and the client refuses with result 100 (TargetIsNotUseable)"
  assert picked([#(0, 0)]) == NoActivateSpell
    as "0x14046c580: a column of prerequisite 0 and spell 0 is the same refusal"
  assert picked([#(12, 100), #(14, 200), #(11, 300)])
    == Unread(prerequisite_type: 999)
    as "a column the server cannot read stops the pick, so the cast is refused as not built, never another column's spell"
  assert picked([#(11, 100), #(14, 200)]) == Picked(spell4_id: 100)
    as "a column after the winner is never checked"
}

pub fn seaspine_mollusk_activates_with_1817_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(26_462))
    as "Creature2 26462, the Seaspine Mollusk, is a root of the fixture"
  let creature = activate.creature_of(row:)
  let activations = activate.activations(tables:)
  assert activations.default_spell == 8
    as "GameFormula 414's dataint0 (0x14046c580)"
  assert creature.cast_time_ms == 2000
    as "Creature2 26462's activateSpellCastTime is 2000"
  let player_with_it =
    prerequisite.Subject(
      ..prerequisite_support.holding(held: [], second_unit: Some(5000)),
      player: Some(prerequisite_support.player()),
    )
  assert activate.pick(
      creature:,
      default_spell: activations.default_spell,
      check: activate.checker(activations:, subject: player_with_it),
    )
    == Picked(spell4_id: 1817)
    as "the creature's first column names Prerequisite 9358, which passes for a player with no challenge record (type 125 comparison 2), so the pick is Spell4 1817"
  let assert Ok(Planned(effects:, ..)) =
    activate.planned_of(activations:, spell4_id: 1817)
    as "the load plans Spell4 1817"
  assert effects
    == [
      ActivateEffect(
        effect_id: Spell4EffectsId(2821),
        delay_ms: 0,
        phase_flags: 1,
      ),
    ]
    as "Spell4 1817's one Activate row is Spell4Effects 2821, delay 0"
}

pub fn activate_spell_that_strikes_cannot_be_planned_test() -> Nil {
  use <- owned_test.run(10_000)
  let activations = activate.activations(tables: fixture_tables.shared())
  let assert Ok(CannotBePlanned(why:)) =
    activate.planned_of(activations:, spell4_id: 38_392)
    as "Spell4 38392, Creature2 19232's activate spell, is held with a reason"
  assert string.contains(why, "82255") && string.contains(why, "38392")
    as "Spell4 38392's tree holds the Proxy 82255 (effectType 26) aimed at the primary target (targetFlags 2) beside its Activate row 82254, which the activate cast, striking no one, would lose; its ForcedMove 58586 of Spell4 31489 behind a target apply prerequisite is planned"
}

pub fn activate_spell_with_a_state_on_the_target_stays_refused_though_its_plan_drops_the_row_test() -> Nil {
  use <- owned_test.run(10_000)
  let activations = activate.activations(tables: fixture_tables.shared())
  let assert Ok(CannotBePlanned(why:)) =
    activate.planned_of(activations:, spell4_id: 29_217)
    as "Spell4 29217, Creature2 22105's activate spell, is held with a reason"
  assert string.contains(why, "163681") && string.contains(why, "29217")
    as "Spell4Effects 163681 of Spell4 29217 is a CCStateSet (effectType 4) aimed at the primary target (targetFlags 2); its other rows (effectTypes 97, 51 and 107) are of types no rule reads. The spell plan drops that row because it lasts until removed, but the activate cast strikes no one, so it still lands no state on the creature and the spell stays refused for the row's aim, as for every state on the target"
}

pub fn activate_spell_with_a_ravel_signal_aimed_at_the_target_is_planned_test() -> Nil {
  use <- owned_test.run(10_000)
  let activations = activate.activations(tables: fixture_tables.shared())
  let assert Ok(Planned(effects:, dropped:, ..)) =
    activate.planned_of(activations:, spell4_id: 39_244)
    as "Spell4 39244 is planned: its other row, Spell4Effects 85564, is a RavelSignal (effectType 81) aimed at the primary target (targetFlags 2), which starts a script on the server (Spell4Effects.effectType.81) that the server does not have yet, so the plan holds the row as dropped (`Dropped.signals`) and the cast logs it"
  assert list.length(effects) == 1 as "Spell4 39244 has one Activate row"
  assert dropped.signals == [Spell4EffectsId(85_564)]
    as "the RavelSignal row 85564 is the one the plan drops"
  assert case activate.planned_of(activations:, spell4_id: 85_452) {
    Ok(Planned(..)) -> True
    Ok(CannotBePlanned(..)) | Ok(activate.NoSpell4Row) | Error(Nil) -> False
  }
    as "Spell4 85452, the tutorial mine's activate spell, is planned: its rows are a RavelSignal aimed at the primary target (targetFlags 2) and a SetBusy (effectType 107), and nothing else strikes"
}

/// Spell4 8566, the bind spell (`spell4.8566`), holds two rows: Spell4Effects 48901, an Activate
/// row aimed at the target, and 22123, a UnitPropertyModifier of the caster's property 100 for
/// 2600 ms, whose dataBits01 2 and zero value no reader of the client settles.
pub fn the_bind_spell_leaves_out_its_listed_caster_row_by_its_id_test() -> Nil {
  use <- owned_test.run(10_000)
  let activations = activate.activations(tables: fixture_tables.shared())
  let assert Ok(Planned(spell:, effects:, dropped:, ..)) =
    activate.planned_of(activations:, spell4_id: 8566)
    as "Spell4 8566, the bind spell, is planned"
  assert effects
    == [
      ActivateEffect(
        effect_id: Spell4EffectsId(48_901),
        delay_ms: 0,
        phase_flags: 1,
      ),
    ]
    as "Spell4Effects 48901 is its one Activate row, delay 0, phase flag 1"
  assert list.map(dropped.left_out, fn(row) { row.effect_id })
    == [Spell4EffectsId(22_123)]
    as "Spell4Effects 22123 is the one row the plan leaves out, named by its id"
  assert list.all(dropped.left_out, fn(row) { row.why != "" })
    as "the left-out row says why in words"
  assert list.map(spell.effects, fn(effect) { effect.effect_id }) == []
    as "the spell's own plan holds no effect of that row, so no go applies it"
}

/// An effect row of the bind spell that no list names is the plan's to read: a copy of
/// Spell4Effects 22123 with another id is a second caster row of Spell4 8566.
pub fn another_caster_row_of_the_bind_spell_stays_in_its_plan_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 22_123,
    id: 500_001,
    with: [],
  )
  let activations = activate.activations(tables:)
  let assert Ok(Planned(spell:, dropped:, ..)) =
    activate.planned_of(activations:, spell4_id: 8566)
    as "Spell4 8566 with a second caster row is planned"
  assert list.map(dropped.left_out, fn(row) { row.effect_id })
    == [Spell4EffectsId(22_123)]
    as "only the listed id is left out"
  assert list.map(spell.effects, fn(effect) { effect.effect_id })
    == [Spell4EffectsId(500_001)]
    as "the other caster row stays in the spell's plan, where a go applies it"
}

pub fn activate_spell_with_an_unread_target_effect_is_planned_test() -> Nil {
  use <- owned_test.run(10_000)
  let activations = activate.activations(tables: fixture_tables.shared())
  let assert Ok(Planned(effects:, ..)) =
    activate.planned_of(activations:, spell4_id: 34_512)
    as "Spell4 34512 is planned: its only other row, Spell4Effects 179989, is effectType 107 aimed at the primary target (targetFlags 2), a type no server rule reads, which the strike drops on every path"
  assert effects
    == [
      ActivateEffect(
        effect_id: Spell4EffectsId(68_310),
        delay_ms: 0,
        phase_flags: 1,
      ),
    ]
    as "Spell4Effects 68310 is Spell4 34512's Activate row, delay 0"
}

pub fn every_client_side_interaction_activate_spell_is_planned_or_names_its_gap_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("registry")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let activations = activate.activations(tables:)
  let interaction_spells =
    list.flat_map(creature2.all(tables), fn(row) {
      list.map(activate.creature_of(row:).columns, fn(column) {
        column.spell4_id
      })
    })
    |> list.filter(fn(spell4_id) { spell4_id != 0 })
    |> set.from_list
    |> set.to_list
    |> list.sort(by: int.compare)
    |> list.filter(fn(spell4_id) {
      case spell4.get(tables:, id: id.Spell4Id(spell4_id)) {
        Ok(row) ->
          case
            spell4_base.get(tables:, id: spell4.spell4_base_id_base_spell(row))
          {
            Ok(base) -> base.cast_method == 5
            Error(Nil) -> False
          }
        Error(Nil) -> False
      }
    })
  assert list.length(interaction_spells) == 767
    as "Creature2 spell4IdActivate00-03 name 767 distinct spells whose Spell4Base castMethod is 5 (Spell.CodeEnumCastMethod: ClientSideInteraction)"
  let refusals =
    list.filter_map(interaction_spells, fn(spell4_id) {
      case activate.planned_of(activations:, spell4_id:) {
        Ok(Planned(spell:, ..)) -> {
          assert spell.method == spell_plan.ClientSideInteraction
            as "a planned castMethod 5 spell is planned as ClientSideInteraction"
          Error(Nil)
        }
        Ok(CannotBePlanned(why:)) -> Ok(refusal_reason(why:))
        Ok(activate.NoSpell4Row) | Error(Nil) ->
          panic as "a castMethod 5 activate spell is planned or names its reason, never refused as not built"
      }
    })
  let count_of = fn(reason) {
    list.count(refusals, fn(found) { found == reason })
  }
  assert count_of("aimed at the target") == 10
    as "10 hold a Spell4Effects row aimed at the target or an area that the strike applies and the activate cast does not put on the used unit (Spell4Effects targetFlags), among them Spell4 87571 (effect 229281, a CrowdControl row; its Fluff row 229208 on the used unit no longer refuses it). Spell4 29659 and 47304 (Fluff rows 52518 and 134966, flags 3) and 82228 (Fluff row 216478) are planned: a Fluff or Scale row on the used unit stays in the plan, and the go lists it"
  assert count_of("disguise") == 4
    as "4 hold a DisguiseOutfit effect the server does not read (Spell4Effects.effectType.112). Gap: the issue Spells work in depth on the real client (#336) owns it"
  assert count_of("force remove counts") == 2
    as "2 hold a SpellForceRemove effect whose dataBits03 differs from its dataBits04 (Spell4Effects.effectType.80). Gap: the issue Spells work in depth on the real client (#336) owns it"
  assert count_of("lasting aim") == 0
    as "none holds a Fluff, SpellForceRemove, Scale, ItemVisualSwap or RavelSignal effect aimed by flags the server does not read: Spell4 29659 (effect 52518, effectType 17, flags 3) and 47304 (effect 134966, effectType 17, flags 3) did before #794, and are planned now that a look on the used unit refuses nothing (read with `table_rows -- Spell4Effects spellId=<id>`)"
  assert count_of("stealth condition") == 1
    as "1 holds a Spell4Conditions row whose mask tests stealth, with the refusals 65 and 114 not checked. Gap: the issue Spells work in depth on the real client (#336) owns it"
  assert list.all([33_716, 33_966], fn(spell4_id) {
    case activate.planned_of(activations:, spell4_id:) {
      Ok(Planned(..)) -> True
      Ok(CannotBePlanned(..)) | Ok(activate.NoSpell4Row) | Error(Nil) -> False
    }
  })
    as "Spell4 33716 and 33966 are planned: each holds one CCStateSet row of state 11 (effects 191135 and 191167, read with `table_rows -- Spell4Effects`; 191135 behind caster apply 10128) and the plan reads a control row behind an apply prerequisite"
  assert list.length(refusals) == 17
    as "17 of the 767 are refused, each for one of the reasons above, so 750 are planned, among them Spell4 33716, 33966, 33742, 33743, 33967 and 33968 (state 11), 47274, 47396, 47446, 47509 and 47541 (state 26) and 82086 (a state aimed at the caster), which each hold a CCStateSet row of a state the server reads"
}

/// The short name of a refusal's reason, by the text of the plan's own reason; a reason
/// this list does not name stops the test.
fn refusal_reason(why why: String) -> String {
  let reasons = [
    #("aims at the target or an area", "aimed at the target"),
    #("DisguiseOutfit", "disguise"),
    #("differs from its dataBits04", "force remove counts"),
    #(
      "Fluff, SpellForceRemove, Scale, ItemVisualSwap or RavelSignal",
      "lasting aim",
    ),
    #("whose mask tests stealth", "stealth condition"),
  ]
  let assert Ok(#(_, reason)) =
    list.find(reasons, fn(reason) { string.contains(why, reason.0) })
    as { "the plan's reason is one the test names: " <> why }
  reason
}

/// Spell4 26663 (Spell4Effects 43805, effectType 7) and Spell4 1545 (Spell4Effects 2348,
/// effectType 7) are the ItemSpecial 4363 and 4350 spells of items 12444 and 12402; each
/// holds an Activate row. Spell4 41914 (ItemSpecial 5410's) holds only Spell4Effects
/// 94446, a RavelSignal (effectType 81), so it has no Activate row and is not planned.
pub fn the_activations_plan_item_spells_with_an_activate_effect_test() -> Nil {
  use <- owned_test.run(10_000)
  let activations = activate.activations(tables: fixture_tables.shared())
  let assert Ok(Planned(effects:, limits:, ..)) =
    activate.planned_of(activations:, spell4_id: 26_663)
    as "Spell4 26663, ItemSpecial 4363's spell, is planned"
  assert effects
    == [
      ActivateEffect(
        effect_id: Spell4EffectsId(43_805),
        delay_ms: 0,
        phase_flags: 1,
      ),
    ]
    as "Spell4Effects 43805 is its Activate row, delay 0, phaseFlags 1"
  assert limits == spell_plan.Limits(min: 0.0, max: 30.0, vertical: -1.0)
    as "Spell4 26663: targetMaxRange 30.0, no minimum, targetVerticalRange -1"
  let assert Ok(Planned(effects:, limits:, ..)) =
    activate.planned_of(activations:, spell4_id: 1545)
    as "Spell4 1545, ItemSpecial 4350's spell, is planned"
  assert effects
    == [
      ActivateEffect(
        effect_id: Spell4EffectsId(2348),
        delay_ms: 0,
        phase_flags: 1,
      ),
    ]
    as "Spell4Effects 2348 is its Activate row, delay 0, phaseFlags 1"
  assert limits.max == 5.0 as "Spell4 1545: targetMaxRange 5.0"
  assert activate.planned_of(activations:, spell4_id: 41_914) == Error(Nil)
    as "Spell4 41914 has no Activate row, so no plan is held"
}

/// What the client's cast-group check (`CheckCastActivateSpell` `0x1403b44b0`) says of a
/// creature, for a spell of cast group `group` (0 for none), where the creature's pick is
/// `picked`, its flags are `flags` and the group holds it or not.
fn cast_group_of(
  group group: Int,
  picked picked: activate.Pick,
  flags flags: Int,
  holds holds: Bool,
) -> activate.CastGroup {
  activate.passes_cast_group(
    spell4_id: 26_663,
    cast_group_id: group,
    creature: Creature(..creature_of(columns: [#(0, 26_663)]), flags:),
    picked:,
    in_cast_group: fn(_) { holds },
  )
}

pub fn a_spell_with_a_cast_group_passes_its_members_and_refuses_the_rest_test() -> Nil {
  use <- owned_test.run(5000)
  assert cast_group_of(
      group: 1691,
      picked: NoActivateSpell,
      flags: 0,
      holds: True,
    )
    == activate.InCastGroup
    as "a unit in the spell's group passes (TargetGroupContainsUnit answers 0)"
  assert cast_group_of(
      group: 1691,
      picked: NoActivateSpell,
      flags: 0,
      holds: False,
    )
    == activate.OutsideCastGroup
    as "a unit outside the group is refused 89 (TargetGroup)"
  assert cast_group_of(
      group: 1691,
      picked: Picked(spell4_id: 99),
      flags: 1,
      holds: False,
    )
    == activate.OutsideCastGroup
    as "the creature's activate spell being another spell does not pass it"
}

pub fn a_creature_whose_activate_spell_is_the_spell_passes_whatever_the_group_test() -> Nil {
  use <- owned_test.run(5000)
  assert cast_group_of(
      group: 1691,
      picked: Picked(spell4_id: 26_663),
      flags: 0,
      holds: False,
    )
    == activate.InCastGroup
    as "GetUnitActivateSpell equals the spell: the check passes before it reads the group"
  assert cast_group_of(
      group: 0,
      picked: Picked(spell4_id: 26_663),
      flags: 1,
      holds: False,
    )
    == activate.InCastGroup
    as "and before it reads the creature's flags bit 0"
}

pub fn a_spell_with_no_cast_group_refuses_a_creature_with_flags_bit_0_test() -> Nil {
  use <- owned_test.run(5000)
  assert cast_group_of(
      group: 0,
      picked: NoActivateSpell,
      flags: 16_385,
      holds: True,
    )
    == activate.OutsideCastGroup
    as "Creature2.flags 16385 (the Cartel Slaver Shack's) has bit 0: refused 89"
  assert cast_group_of(
      group: 0,
      picked: NoActivateSpell,
      flags: 24_576,
      holds: False,
    )
    == activate.InCastGroup
    as "Creature2.flags 24576 (the farmhand's) has bit 0 clear: passes"
}

pub fn a_pick_through_an_unread_prerequisite_is_judged_only_when_a_column_names_the_spell_test() -> Nil {
  use <- owned_test.run(5000)
  assert cast_group_of(
      group: 1691,
      picked: Unread(prerequisite_type: 76),
      flags: 0,
      holds: False,
    )
    == activate.CastGroupUnread(prerequisite_type: 76)
    as "a column names the spell, so whether it is the creature's activate spell is not told"
  assert activate.passes_cast_group(
      spell4_id: 26_663,
      cast_group_id: 1691,
      creature: creature_of(columns: [#(5, 41_914)]),
      picked: Unread(prerequisite_type: 76),
      in_cast_group: fn(_) { False },
    )
    == activate.OutsideCastGroup
    as "no column names the spell, so the unread pick cannot make it the activate spell"
}

pub fn the_cast_group_rule_follows_the_clients_three_branches_test() -> Nil {
  use <- owned_test.run(5000)
  // `CheckCastActivateSpell 0x1403b44b0`: a creature whose activate spell is the cast
  // spell passes; else a cast group decides; else Creature2.flags bit 0 refuses 89; else
  // the cast passes. Whichever branch passes first, the pick the group or the flags
  // already passed is not needed, so an unread one does not refuse the cast.
  assert cast_group_of(
      group: 1691,
      picked: Picked(spell4_id: 26_663),
      flags: 1,
      holds: False,
    )
    == activate.InCastGroup
    as "the creature's picked activate spell is the cast spell: it passes, whatever the group"
  assert cast_group_of(
      group: 1691,
      picked: Unread(prerequisite_type: 76),
      flags: 1,
      holds: True,
    )
    == activate.InCastGroup
    as "a group that holds the unit passes it, whichever spell the creature picks, so an unread pick does not matter"
  assert cast_group_of(
      group: 0,
      picked: Unread(prerequisite_type: 76),
      flags: 24_576,
      holds: False,
    )
    == activate.InCastGroup
    as "no group and flags bit 0 clear passes, whichever spell the creature picks"
  assert cast_group_of(
      group: 1691,
      picked: NoActivateSpell,
      flags: 0,
      holds: False,
    )
    == activate.OutsideCastGroup
    as "a group that does not hold the unit refuses it (89)"
  assert cast_group_of(
      group: 0,
      picked: NoActivateSpell,
      flags: 16_385,
      holds: False,
    )
    == activate.OutsideCastGroup
    as "no group and bit 0 set refuses it (89)"
  assert activate.passes_cast_group(
      spell4_id: 26_663,
      cast_group_id: 1691,
      creature: creature_of(columns: [#(5, 41_914)]),
      picked: Unread(prerequisite_type: 76),
      in_cast_group: fn(_) { False },
    )
    == activate.OutsideCastGroup
    as "outside the group, an unread pick no column of the creature ties to the spell is refused 89, not left open"
}

/// Whether the client can offer a click on the creature by its own row.
fn offers_click(
  tables tables: store.Tables,
  creature_id creature_id: Int,
) -> Bool {
  let assert Ok(row) = creature2.get(tables:, id: Creature2Id(creature_id))
    as "the creature is a root of the fixture"
  activate.offers_click(row:)
}

pub fn a_creature_offers_a_spell_click_only_when_its_row_says_so_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // Creature2 rows (`table_rows -- Creature2 51440 27996 9612 44498`): 51440 has activate
  // spell 1817 and no flags; 27996 has an activate spell and uiFlags 175 (bit 0x80, locked to
  // the path kinds); 9612 and 44498 have no activate column. The Spell kind (50) is offered
  // when the unit's activate spell is not 0, activationFlags bit 0x800 is clear and the
  // datacube words are 0 (`0x140479560`); a unit with uiFlags bit 0x80 on no path offers none
  // of the kinds (`0x14046c6a0`).
  list.each(
    [
      #(51_440, True, "an activate spell 1817 and nothing against it"),
      #(27_996, False, "uiFlags 0x80 locks its clicks to the path kinds"),
      #(9612, False, "no activate column names a spell"),
      #(44_498, False, "a mailbox: no activate column names a spell"),
    ],
    fn(row) {
      assert offers_click(tables:, creature_id: row.0) == row.1 as row.2
    },
  )
  // No client row has a datacube or activationFlags bit 0x800 beside a spell: each case is
  // Creature2 51440 with one cell edited.
  list.each(
    [
      #(
        "activationFlags",
        0x800,
        False,
        "activationFlags bit 0x800 keeps the Spell kind off",
      ),
      #(
        "activationFlags",
        0x1,
        True,
        "another activationFlags bit leaves the Spell kind on",
      ),
      #("datacubeId", 7, False, "a datacube leaves no click"),
      #("datacubeVolumeId", 7, False, "a datacube volume leaves no click"),
      #("uiFlags", 0x80, False, "uiFlags bit 0x80 locks it to the path kinds"),
      #("uiFlags", 0x20, True, "another uiFlags bit leaves the Spell kind on"),
    ],
    fn(edit) {
      let #(column, value, expected, why) = edit
      assert fixture_tables.changed(
          table: "Creature2",
          id: 51_440,
          with: [#(column, Integer(value))],
          body: fn(edited) { offers_click(tables: edited, creature_id: 51_440) },
        )
        == expected
        as why
    },
  )
}

/// The three recall actions and the GameFormula row whose dataint0 is each one's Spell4: the
/// client's Stuck window casts the spell of GameFormula 971 for the bind recall, 972 for the
/// house recall and 994 for the death recall (`opcode.0x831`, the caller `0x14053bfc0`).
fn recall_formulas() -> List(#(RecallAction, Int, Int)) {
  [
    #(RecallBind, 971, 49_881),
    #(RecallHouse, 972, 49_882),
    #(RecallDeath, 994, 52_577),
  ]
}

fn assert_recall_spells_named(
  tables tables: store.Tables,
  which which: String,
) -> Nil {
  let activations = activate.activations(tables:)
  list.each(recall_formulas(), fn(entry) {
    let #(action, formula, spell4_id) = entry
    assert activate.recall_spell(activations:, action:) == Ok(spell4_id)
      as {
        which
        <> ": GameFormula "
        <> int.to_string(formula)
        <> "'s dataint0 is the recall's Spell4 "
        <> int.to_string(spell4_id)
      }
  })
  assert activations.bind_spell == 8566
    as {
      which <> ": GameFormula 472's dataint0 is the bind spell, Spell4 8566"
    }
  list.each([0, 4, 5, 6, 7], fn(number) {
    assert activate.recall_spell(activations:, action: Other(number))
      == Error(Nil)
      as {
        which
        <> ": the client sends no action "
        <> int.to_string(number)
        <> ", so it names no spell"
      }
  })
}

pub fn every_recall_action_names_its_spell_from_the_tables_test() -> Nil {
  use <- owned_test.run(60_000)
  assert_recall_spells_named(
    tables: fixture_tables.shared(),
    which: "the fixture",
  )
  // A missing formula row fails the load, as the bind spell's (472) and the default spell's
  // (414) do: a server that cannot name a recall spell would answer the client's press with
  // nothing.
  list.each([971, 972, 994, 472], fn(formula) {
    let assert Ok(rows) =
      fixture_tables.remove(
        rows: fixture_tables.rows(),
        table: "GameFormula",
        id: formula,
      )
      as "the fixture holds the GameFormula row"
    let assert Error(store.DerivationFailed(name: "Activations", reason:)) =
      fixture_tables.load(rows:)
      as "a table without the row fails the activations' load"
    assert reason
      == "the table GameFormula has no row " <> int.to_string(formula)
      as "and the failure names the row"
  })
  use <- unitest.guard(client_tables.present())
  assert_recall_spells_named(
    tables: client_tables.shared(),
    which: "the client's table",
  )
}

pub fn escape_house_reads_its_spell_from_game_formula_801_test() -> Nil {
  use <- owned_test.run(60_000)
  // GameFormula 801's dataint0 is Spell4 41323, of Spell4Base 25520, which the client's
  // Escape button casts (`0x14077faa0`).
  let assert Ok(spell) =
    activate.escape_item_spell(
      activations: activate.activations(tables: fixture_tables.shared()),
    )
    as "the plans hold the Escape House spell"
  assert spell.spell4_id == id.Spell4Id(41_323)
    as "it is the spell the formula names"
  assert spell.spell4_base_id == id.Spell4BaseId(25_520)
    as "of the item's Spell4Base"
  let assert Ok(rows) =
    fixture_tables.remove(
      rows: fixture_tables.rows(),
      table: "GameFormula",
      id: 801,
    )
    as "the fixture holds the GameFormula row"
  let assert Error(store.DerivationFailed(name: "Activations", reason:)) =
    fixture_tables.load(rows:)
    as "a table without the row fails the load"
  assert reason == "the table GameFormula has no row 801"
    as "and the failure names the row"
}

pub fn a_fluff_or_scale_row_on_the_used_unit_is_kept_in_the_activate_plan_test() -> Nil {
  use <- owned_test.run(10_000)
  let activations = activate.activations(tables: fixture_tables.shared())
  // Spell4Effects 59759 of Spell4 31873 is a Fluff row (effectType 17) with targetFlags 2,
  // the used unit; 161628 of 64848 a Fluff row with targetFlags 3, the caster and the used
  // unit; 87984 of 39666 a Scale row (effectType 18) with targetFlags 2.
  use #(spell4_id, effect_id) <- list.each([
    #(31_873, 59_759),
    #(64_848, 161_628),
    #(39_666, 87_984),
  ])
  let assert Ok(Planned(spell:, ..)) =
    activate.planned_of(activations:, spell4_id:)
    as "a look on the used unit refuses no activate spell"
  assert list.any(spell.effects, fn(effect) {
    effect.effect_id == Spell4EffectsId(effect_id)
  })
    as "the plan keeps the row, so the go can list it on the used unit"
}

pub fn a_row_on_the_used_unit_the_cast_cannot_apply_is_left_out_and_named_test() -> Nil {
  use <- owned_test.run(10_000)
  let activations = activate.activations(tables: fixture_tables.shared())
  // Each row is aimed at the used unit (targetFlags 2): a SpellForceRemove (effectType 80) of
  // Spell4 63250 (quest 4515), a Proxy (26) of 31891 (quest 5897), a Damage (8) of 31153
  // (quest 5641) and a CrowdControlState (4) of 87571 (quest 10592). The activate cast
  // strikes no unit, so none of them can be applied, and the use of the object stands.
  list.each(
    [
      #(63_250, 159_028),
      #(31_891, 59_805),
      #(31_153, 57_530),
      #(87_571, 229_281),
    ],
    fn(row) {
      let #(spell4_id, effect_id) = row
      let planned = activate.planned_of(activations:, spell4_id:)
      let assert Ok(Planned(spell:, dropped:, ..)) = planned
        as string.inspect(planned)
      assert !list.any(spell.effects, fn(effect) {
        effect.effect_id == Spell4EffectsId(effect_id)
      })
        as "the plan holds no row it cannot apply"
      assert list.any(dropped.left_out, fn(left) {
        left.effect_id == Spell4EffectsId(effect_id)
        && string.contains(left.why, "used unit")
      })
        as "the cast names the row it leaves out and says why"
    },
  )
  // An area aim (targetFlags 4, or 6 with the used unit) and a row behind a target apply
  // prerequisite stay refused.
  use cells <- list.each([
    [#("targetFlags", Integer(4))],
    [#("targetFlags", Integer(6))],
    [#("prerequisiteIdTargetApply", Integer(9358))],
  ])
  use tables <- fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 59_805,
    id: 99_098,
    with: cells,
  )
  let refused =
    activate.planned_of(
      activations: activate.activations(tables:),
      spell4_id: 31_891,
    )
  let assert Ok(CannotBePlanned(why:)) = refused as string.inspect(refused)
  assert string.contains(why, "99098") as why
}

pub fn any_other_effect_on_the_used_unit_still_refuses_the_activate_spell_test() -> Nil {
  use <- owned_test.run(30_000)
  // Each row is a copy of the Fluff row 59759 of Spell4 31873, so it sits beside that row,
  // with the cells named replaced: a Proxy (effectType 26), Damage (8), ForcedMove (3),
  // CrowdControl (4), ForceRemove (80) and PropertyModifier (11) row on the used unit, a
  // Fluff row aimed at the area (targetFlags 4) or at the area and the used unit (6), and
  // one behind a target apply prerequisite. The ForceRemove row names a spell the
  // fixture holds (dataBits00 2, dataBits01), so the planner reads it.
  use cells <- list.each([
    [#("effectType", Integer(26))],
    [#("effectType", Integer(8))],
    [#("effectType", Integer(3))],
    [#("effectType", Integer(4))],
    [
      #("effectType", Integer(80)),
      #("dataBits00", Integer(2)),
      #("dataBits01", Integer(31_873)),
    ],
    [#("effectType", Integer(11))],
    [#("targetFlags", Integer(4))],
    [#("targetFlags", Integer(6))],
    [#("prerequisiteIdTargetApply", Integer(9358))],
  ])
  use tables <- fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 59_759,
    id: 99_096,
    with: cells,
  )
  assert activate.planned_of(
      activations: activate.activations(tables:),
      spell4_id: 31_873,
    )
    == Ok(CannotBePlanned(
      why: "the effect 99096 of the spell 31873 aims at the target or an area, and the activate cast strikes no one",
    ))
    as "the added row refuses the spell; the Fluff row beside it does not"
}

pub fn only_listed_activate_spells_with_fluff_or_scale_on_the_used_unit_stay_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("registry")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let activations = activate.activations(tables:)
  let sources = spell_plan.sources_of(tables:)
  let refused =
    activate.activated_spell_ids(tables:, sources:)
    |> set.to_list
    |> list.sort(by: int.compare)
    |> list.filter_map(fn(spell4_id) {
      let looks =
        list.any(spell_plan.effects_of(sources:, spell4_id:), fn(effect) {
          { effect.effect_type == 17 || effect.effect_type == 18 }
          && { effect.target_flags == 2 || effect.target_flags == 3 }
        })
      case looks, activate.planned_of(activations:, spell4_id:) {
        True, Ok(CannotBePlanned(why:)) -> Ok(#(spell4_id, why))
        _, _ -> Error(Nil)
      }
    })
  // Each spell left holds beside its look a row of another kind on a unit the cast does not
  // strike: that row's id, read from Spell4Effects with its effectType.
  assert refused
    == list.map(
      [
        // 3, ForcedMove, on the used unit.
        #(5409, 9643),
        // 8, Damage.
        #(31_153, 57_530),
        // 8, Damage.
        #(35_732, 96_433),
        // 4, CrowdControl.
        #(43_140, 129_938),
        // 3, ForcedMove.
        #(47_782, 112_326),
        // 4, CrowdControl, aimed at the area (targetFlags 4).
        #(81_708, 214_863),
        // 11, UnitPropertyModifier.
        #(81_759, 215_135),
        // 4, CrowdControl.
        #(87_571, 229_281),
      ],
      fn(one) {
        #(
          one.0,
          "the effect "
            <> int.to_string(one.1)
            <> " of the spell "
            <> int.to_string(one.0)
            <> " aims at the target or an area, and the activate cast strikes no one",
        )
      },
    )
    as "only these activate spells with a Fluff or Scale row on the used unit are still refused, each for its second row"
}
