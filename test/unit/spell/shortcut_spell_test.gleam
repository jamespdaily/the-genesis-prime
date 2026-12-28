//// The spells an item casts on its user (`genesis_prime/unit/spell/shortcut_spell`): which an item's
//// use plays, which it refuses and why, and which stay with the creature's activate cast.
//// Expected values come from these places.
//// - A spell is cast on its user when its Spell4TargetMechanics row is a Caster kind
////   (targetType 0, 2, 6, 7: `0x14055bdc0`); the other kinds are cast at a unit.
//// - The client's rows in the fixture, by Item2 -> ItemSpecial.spell4IdOnActivate:
////   14838 -> Spell4 34985 (Basic Medishot: Heal row 69917, parameter 18); 37649 -> 34993
////   (Heal row 69936, tick 2,000 ms for 20,000 ms); 4730 -> 3792 (a caster-aimed type 11
////   BaseHealth row 6403, no parameter); 14850 -> 35022 (type 11 row 69997 with a type 18
////   parameter, which the plan reads, so an item's use plays it); 13027 -> 28682 (type 38 row 49524); 2900 -> 1664 (Activate row 2530);
////   90021 -> 87129 (type 11 rows 227562, 227573 and 227574 holding the suspend
////   prerequisite 43393); 6914 -> 34776 (VitalModifier row 88371 of vital 15, 80 points of Focus,
////   which the plan reads); 5733 -> 5640 (a Ground kind); 6017 -> 7103 (which a quest
////   objective also names).

import genesis_prime/data/table/id.{Item2Id, PrerequisiteId, Spell4Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/item_special
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/platform/store/item_gives
import genesis_prime/shared/combat/player_change
import genesis_prime/shared/item/item_property
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/target_mechanic
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/spell/effect_row_read
import genesis_prime/unit/spell/shortcut_spell.{Aimed, CannotBePlanned, Planned}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test
import unit/cast/cast_support as support
import unitest

/// What an item's use of a spell comes to.
type Outcome {
  /// Planned, and an item's use plays every row of it.
  Plays
  /// Planned, and an item's use is refused with a reason that names these.
  Refused(naming: List(String))
  /// Not planned for an item's use: the creature's activate cast has it.
  LeftToActivations
}

pub fn an_item_spell_is_planned_or_refused_by_its_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  let shortcuts = shortcut_spell.shortcuts(tables: fixture_tables.shared())
  list.each(
    [
      #(34_985, Plays, "Heal row 69917 with parameter 18 is read"),
      #(34_993, Plays, "Heal 69936 ticks every 2,000 ms for 20,000 ms"),
      #(3792, Plays, "a caster-aimed type 11 row 6403 with no parameter"),
      #(
        35_022,
        Plays,
        "Spell4Effects 69997 is a type 11 row with a type 18 parameter, which the plan reads",
      ),
      #(28_682, Refused(["49524", "type 38"]), "no rule reads type 38"),
      #(1664, Refused(["2530", "Activate"]), "an Activate row is a unit's use"),
      #(
        87_129,
        Refused(["227562", "43393"]),
        "the suspend prerequisite 43393 is not read",
      ),
      #(
        34_776,
        Plays,
        "Rations: row 88371 gives 80 points of Focus, vital 15, which the plan reads",
      ),
      #(5640, LeftToActivations, "a Ground kind is cast at a place"),
    ],
    fn(row) {
      let #(spell4_id, outcome, why) = row
      let planned = shortcut_spell.planned_of(shortcuts:, spell4_id:)
      let refusal = shortcut_spell.item_refusal_of(shortcuts:, spell4_id:)
      case outcome {
        Plays -> {
          assert planned_spell(planned) == Ok(spell4_id) as why
          assert refusal == Error(Nil) as why
        }
        Refused(naming:) -> {
          assert planned_spell(planned) == Ok(spell4_id) as why
          assert names(refusal, naming) as why
        }
        LeftToActivations -> {
          assert planned_spell(planned) == Error(Nil) as why
          assert refusal == Error(Nil) as why
        }
      }
    },
  )
}

/// An item spell whose row the plan refuses stays unplanned: the item's use of Spell4 35022 plays
/// it (its type 11 row 69997 holds a type 18 parameter, which the plan reads), and the same row
/// with a parameter of type 6, a factor on the weapon that the plan leaves open, cannot be
/// planned, so the use names the row and its parameter and the press-aim answer is the plan not
/// built (`aimed_or_why`). The edit is on the real row: `table_rows -- Spell4Effects 69997`.
pub fn an_item_spell_with_a_weapon_factor_row_cannot_be_planned_and_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  assert shortcut_spell.aimed_or_why(
      shortcuts: shortcut_spell.shortcuts(tables: fixture_tables.shared()),
      spell4_id: 35_022,
    )
    == Error(shortcut_spell.AimedAtTheCaster)
    as "Spell4 35022 plans as it is, aimed at the caster"
  fixture_tables.changed(
    table: "Spell4Effects",
    id: 69_997,
    with: [#("parameterType00", Integer(6))],
    body: fn(tables) {
      let shortcuts = shortcut_spell.shortcuts(tables:)
      let assert Ok(CannotBePlanned(why:)) =
        shortcut_spell.planned_of(shortcuts:, spell4_id: 35_022)
        as "a weapon factor leaves the spell unplanned"
      assert string.contains(why, "69997")
        && string.contains(why, "parameter of type 6")
        as "the reason names the row and its parameter"
      assert shortcut_spell.aimed_or_why(shortcuts:, spell4_id: 35_022)
        == Error(shortcut_spell.PlanNotBuilt(why:))
        as "the press-aim answer is the plan not built, with the same reason"
    },
  )
}

pub fn a_spell_an_objective_and_an_item_both_name_keeps_the_objectives_plan_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let sources = spell_plan.sources_of(tables:)
  let assert Ok(alone) =
    spell_plan.spell_alone(tables:, sources:, spell4_id: 25_306, chain: [])
    as "Spell4 25306 plans on its own"
  assert shortcut_spell.planned_of(shortcuts:, spell4_id: 25_306)
    == Ok(Planned(spell: alone))
    as "the quest button's cast of Spell4 25306 is the plan it had before an item named it"
  assert names(shortcut_spell.item_refusal_of(shortcuts:, spell4_id: 25_306), [
    "Activate",
  ])
    as "an item's use of it is refused for its Activate row, whatever the button does"
}

fn planned_spell(
  planned: Result(shortcut_spell.Planned, Nil),
) -> Result(Int, Nil) {
  case planned {
    Ok(Planned(spell:)) -> Ok(spell.spell4_id.value)
    Ok(Aimed(..)) | Ok(CannotBePlanned(..)) | Ok(shortcut_spell.NoSpell4Row) ->
      Error(Nil)
    Error(Nil) -> Error(Nil)
  }
}

fn names(refusal: Result(String, Nil), naming: List(String)) -> Bool {
  case refusal {
    Ok(why) -> list.all(naming, fn(word) { string.contains(why, word) })
    Error(Nil) -> False
  }
}

pub fn every_item_spell_of_the_client_has_one_outcome_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let shortcuts = shortcut_spell.shortcuts(tables:)
  let activations = activate.activations(tables:)
  let item_spells = item_property.spells_on_activate(tables:)
  let kinds =
    list.filter_map(item_spells, fn(spell4_id) {
      case spell4.get(tables:, id: Spell4Id(spell4_id)) {
        Ok(row) ->
          case shortcut_spell.target_type_of(tables:, row:) {
            Ok(target_type) ->
              Ok(#(spell4_id, target_mechanic.kind_of(target_type:)))
            Error(Nil) -> Error(Nil)
          }
        Error(Nil) -> Error(Nil)
      }
    })
  let casters =
    list.filter(kinds, fn(found) { found.1 == target_mechanic.Caster })
  assert list.length(casters) > 3000
    as "the client's item spells are mostly cast on the user"
  list.each(kinds, fn(found) {
    let #(spell4_id, kind) = found
    let planned = shortcut_spell.planned_of(shortcuts:, spell4_id:)
    let refusal = shortcut_spell.item_refusal_of(shortcuts:, spell4_id:)
    case kind {
      target_mechanic.Caster ->
        case planned, refusal {
          Ok(Planned(..)), _ | Ok(CannotBePlanned(..)), Ok(_) -> Nil
          Ok(Aimed(..)), _
          | Ok(shortcut_spell.NoSpell4Row), _
          | Ok(CannotBePlanned(..)), Error(Nil)
          | Error(Nil), _
          ->
            panic as {
              "the item spell "
              <> int.to_string(spell4_id)
              <> " has no outcome: it is neither planned nor refused"
            }
        }
      target_mechanic.Targeted
      | target_mechanic.Ground
      | target_mechanic.Unread(..) -> {
        assert refusal == Error(Nil)
          as "a spell cast at a unit or a place has no refusal: it stays with the activate cast"
      }
    }
  })
  let caster_spells = set.from_list(list.map(casters, fn(found) { found.0 }))
  dict.each(activations.spells, fn(spell4_id, _) {
    case set.contains(caster_spells, spell4_id) {
      True -> Nil
      False -> {
        assert shortcut_spell.item_refusal_of(shortcuts:, spell4_id:)
          == Error(Nil)
          as "a spell the activate cast holds that is not cast on the user has no item refusal"
      }
    }
  })
}

pub fn the_six_healing_potions_and_brace_for_impact_are_played_on_the_user_and_give_it_a_heal_or_an_absorb_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let shortcuts = shortcut_spell.shortcuts(tables:)
  // Spell4 35008 to 35013 are "Consumable - Potion - Healing - AoE Heal", tiers 1 to 6, and
  // 83615 is "Gadget - Brace for Impact": each holds a Proxy aimed at the caster and the
  // area of a spell that hits no foes, which starts a heal or an absorb of the user. The
  // area's allies are not found, so the user takes the effect alone.
  let spells = [
    #(35_008, Heal),
    #(35_009, Heal),
    #(35_010, Heal),
    #(35_011, Heal),
    #(35_012, Heal),
    #(35_013, Heal),
    #(83_615, Absorb),
  ]
  let naming_rows =
    list.count(item_special.all(tables), fn(row) {
      list.any(spells, fn(spell) { spell.0 == row.spell4_id_on_activate })
    })
  list.each(spells, fn(spell) {
    let #(spell4_id, gives) = spell
    let assert shortcut_spell.PlayedOnUser(spell: planned, ..) =
      shortcut_spell.item_spell_of(shortcuts:, spell4_id:)
      as {
        "Spell4 "
        <> int.to_string(spell4_id)
        <> " is played on the user ("
        <> int.to_string(naming_rows)
        <> " ItemSpecial rows name these seven spells)"
      }
    let #(effects, steps) =
      support.pressed_and_run(
        spell: planned,
        caster: support.hurt(caster: support.caster()),
        press_ms: 1000,
        until_ms: 16_000,
      )
    let press_and_steps = [#(1000, effects), ..steps]
    let starts =
      list.flat_map(press_and_steps, fn(step) {
        list.map(support.caster_change_starts(effects: step.1), fn(start) {
          start.1
        })
      })
    assert support.refusal_results(effects:) == [] as "the press is accepted"
    assert support.target_changes(
        effects: list.flat_map(press_and_steps, fn(step) { step.1 }),
      )
      == []
      as "nothing lands on another unit"
    case gives, starts {
      Heal, [cast_state.Heal(vital: effect_kind.Health, amount:, ..)] -> {
        assert amount > 0 as "the potion heals the user"
      }
      Absorb, [cast_state.HeldChange(player_change.Absorb(amount:, ..))] -> {
        assert amount > 0 as "the gadget gives the user an absorb pool"
      }
      _, _ ->
        panic as {
          "Spell4 "
          <> int.to_string(spell4_id)
          <> " gives the user one change of the kind its name says, not "
          <> int.to_string(list.length(starts))
          <> " changes"
        }
    }
  })
}

/// What an item spell gives its user.
type Gives {
  Heal
  Absorb
}

/// The recipes an item's use teaches: its spell is the one the item names, and the fixture holds
/// the rows of Item2 13025 (Spell4 36956, Spell4Effects 78310, schematic 982), Item2 36230
/// (Spell4 58382, row 139628, the variant 1256) and Item2 49348 (Spell4 77545, row 202733,
/// schematic 3296), read from the client's tables (`table_rows -- Spell4Effects effectType=38`
/// joined with `-- TradeskillSchematic2`). No item holds two rows that name a recipe, so the order
/// is shown on rows the test edits and says so.
pub fn an_item_spell_teaches_the_type_38_recipes_in_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let taught = fn(tables, spell4_id) {
    case
      shortcut_spell.item_spell_of(
        shortcuts: shortcut_spell.shortcuts(tables:),
        spell4_id:,
      )
    {
      shortcut_spell.PlayedOnUser(gives:, ..) -> Ok(gives.recipes)
      shortcut_spell.NotBuilt(why:) -> Error(why)
      shortcut_spell.OnAUnit | shortcut_spell.PlayedAtAUnit(..) ->
        Error("cast at a unit")
    }
  }
  let shared = fixture_tables.shared()
  assert taught(shared, 36_956) == Ok([982])
    as "Spell4 36956 holds one type 38 row naming the base schematic 982"
  assert taught(shared, 58_382) == Ok([1256])
    as "Spell4 58382 holds one type 38 row naming the variant schematic 1256"
  assert taught(shared, 77_545) == Ok([3296])
    as "Spell4 77545 (an item with maxCharges 0) names schematic 3296"
  let refused = taught(shared, 28_682)
  assert result.is_error(refused)
    as "Spell4 28682's type 38 row 49524 names schematic 25, which has no TradeskillSchematic2 row: the client ignores the message, so the item stays refused"
  let assert Error(why) = refused
  assert string.contains(why, "49524")
    && string.contains(why, "names the schematic 25,")
    as "the reason names the row and the schematic id it holds"
  // An edit: a second type 38 row on Spell4 36956 with a higher id and a lower orderIndex, so
  // the order is the orderIndex and not the row id.
  let assert Ok(rows) =
    fixture_tables.change(
      rows: fixture_tables.rows(),
      table: "Spell4Effects",
      id: 78_310,
      with: [#("orderIndex", Integer(1))],
    )
    as "Spell4Effects 78310 is in the fixture"
  let assert Ok(rows) =
    fixture_tables.add(
      rows:,
      table: "Spell4Effects",
      copy_of: 78_310,
      id: 900_001,
      with: [#("dataBits00", Integer(1256)), #("orderIndex", Integer(0))],
    )
    as "the row is added"
  fixture_tables.on_rows(rows:, reaching: [], body: fn(tables) {
    assert taught(tables, 36_956) == Ok([1256, 982])
      as "the ids follow orderIndex, not the row id"
  })
  // An edit: a type 38 row in a child spell of the tree (a Proxy row on Spell4 36956 naming
  // Spell4 58382) is not the item's own row, so the item is refused.
  let assert Ok(rows) =
    fixture_tables.add(
      rows: fixture_tables.rows(),
      table: "Spell4Effects",
      copy_of: 78_310,
      id: 900_002,
      with: [#("effectType", Integer(26)), #("dataBits00", Integer(58_382))],
    )
    as "the Proxy row is added"
  fixture_tables.on_rows(rows:, reaching: [], body: fn(tables) {
    let assert Error(why) = taught(tables, 36_956)
      as "a type 38 row below the item's own spell leaves the item refused"
    assert string.contains(why, "139628")
      as "the reason names the child spell's row"
  })
}

/// One spell id through the item entry and through the entries that are not an item's: the
/// quest objective's shortcut plan and the rule that reads a row.
pub fn the_same_spell_teaches_by_item_and_stays_unread_elsewhere_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest objective 13884 casts Spell4 40471; the edit makes it cast Spell4 36956, which Item2
  // 13025 also casts.
  fixture_tables.changed(
    table: "QuestObjective",
    id: 13_884,
    with: [#("data", Integer(36_956))],
    body: fn(tables) {
      let shortcuts = shortcut_spell.shortcuts(tables:)
      let assert shortcut_spell.PlayedOnUser(spell: through_the_item, gives:) =
        shortcut_spell.item_spell_of(shortcuts:, spell4_id: 36_956)
        as "the item entry plays Spell4 36956"
      assert gives == item_gives.ItemGives(..item_gives.nothing, recipes: [982])
        as "and teaches the recipe its type 38 row names"
      let assert Ok(Planned(spell: through_the_objective)) =
        shortcut_spell.planned_of(shortcuts:, spell4_id: 36_956)
        as "the objective's button is planned"
      assert through_the_objective.effects == []
        as "the plan the objective's press casts applies nothing: no rule reads the type 38 row there"
      assert through_the_item.effects == []
        as "the item's plan applies nothing either: the recipe goes to the character by the press, not by a go"
      let sources = spell_plan.sources_of(tables:)
      let place_of =
        effect_row_read.places(tables:, effects: spell4_effects.all(tables))
      let assert Some(why) =
        effect_row_read.first_unplayed(
          tables:,
          sources:,
          place_of:,
          spell: through_the_objective,
        )
        as "the row stays unread in the plan"
      assert string.contains(why, "78310") && string.contains(why, "type 38")
        as "with the row and its type named"
    },
  )
}

/// Item2 41263 casts Spell4 67740, whose one type 20 row, Spell4Effects 170048, names set 1
/// (`Spell4Effects.effectType.20`): the press carries the set and no go applies the row. A set the
/// client has no place for (4 and above) leaves the item refused with the row named.
pub fn an_unlock_item_press_opens_the_set_its_row_names_test() -> Nil {
  use <- owned_test.run(60_000)
  let played = fn(tables) {
    shortcut_spell.item_spell_of(
      shortcuts: shortcut_spell.shortcuts(tables:),
      spell4_id: 67_740,
    )
  }
  let assert shortcut_spell.PlayedOnUser(spell:, gives:) =
    played(fixture_tables.shared())
    as "the item entry plays Spell4 67740"
  assert gives.action_sets == [1] as "it opens the set its row names"
  assert gives.recipes == [] && spell.effects == []
    as "it teaches nothing and a go applies nothing: the set goes to the character by the press"
  fixture_tables.changed(
    table: "Spell4Effects",
    id: 170_048,
    with: [#("dataBits00", Integer(4))],
    body: fn(tables) {
      let assert shortcut_spell.NotBuilt(why:) = played(tables)
        as "a row naming a fifth set leaves the item refused"
      assert string.contains(why, "170048") as "with the row named"
    },
  )
}

/// Each unlock item, by Item2 -> ItemSpecial.spell4IdOnActivate, its spell's caster prerequisite
/// (one condition: type 239, comparison 2, "this set is not open") and its one type 20 row, all on
/// the same set.
pub fn every_unlock_item_opens_one_set_by_one_effect_type_20_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  let shortcuts = shortcut_spell.shortcuts(tables:)
  list.each(
    [
      #(41_266, 67_532, 36_091, 0),
      #(41_263, 67_740, 36_092, 1),
      #(41_264, 67_741, 36_093, 2),
      #(41_265, 67_742, 36_094, 3),
    ],
    fn(row) {
      let #(item2_id, spell4_id, prerequisite_id, action_set) = row
      let assert Ok(item) = item2.get(tables:, id: Item2Id(item2_id))
      let assert Ok(special) =
        item_special.get(tables:, id: item2.item_special_id00(item))
      assert item_special.spell4_id_on_activate(special) == Spell4Id(spell4_id)
      let assert Ok(spell) = spell4.get(tables:, id: Spell4Id(spell4_id))
      assert spell4.prerequisite_id_caster_cast(spell)
        == PrerequisiteId(prerequisite_id)
      let assert Ok(asked) =
        prerequisite_table.get(tables:, id: PrerequisiteId(prerequisite_id))
      assert #(
          asked.prerequisite_type_id0,
          asked.prerequisite_comparison_id0,
          asked.value0,
          asked.prerequisite_type_id1,
        )
        == #(239, 2, action_set, 0)
      assert spell_plan.effects_of(sources:, spell4_id:)
        |> list.map(fn(effect) { #(effect.effect_type, effect.data_bits00) })
        == [#(20, action_set)]
      let assert shortcut_spell.PlayedOnUser(gives:, ..) =
        shortcut_spell.item_spell_of(shortcuts:, spell4_id:)
        as "the item's use plays its spell"
      assert gives.action_sets == [action_set]
    },
  )
}
