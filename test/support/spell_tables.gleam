//// The spell tables a plan test builds from: the client's own rows, which a test
//// may change or add to (`fixture_rows`), and `with_loaded`, which loads the tables
//// the plan reads from them so that a test can take a row away or add one.

import genesis_prime/data/table/cc_state_additional_data
import genesis_prime/data/table/class
import genesis_prime/data/table/eldan_augmentation
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/data/table/level_up_unlock
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/loader/tbl_file
import genesis_prime/data/table/positional_requirement
import genesis_prime/data/table/prerequisite
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_aoe_target_constraints
import genesis_prime/data/table/spell4_base
import genesis_prime/data/table/spell4_conditions
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/table/spell4_group_list
import genesis_prime/data/table/spell4_stack_group
import genesis_prime/data/table/spell4_target_mechanics
import genesis_prime/data/table/spell4_telegraph
import genesis_prime/data/table/spell4_thresholds
import genesis_prime/data/table/spell4_valid_targets
import genesis_prime/data/table/spell_cool_down
import genesis_prime/data/table/spell_level
import genesis_prime/data/table/spell_phase
import genesis_prime/data/table/telegraph_damage
import genesis_prime/data/table/unit_property2
import genesis_prime/root/table_loader/server_table
import genesis_prime/shared/combat/area
import genesis_prime/shared/item/loadout
import genesis_prime/shared/quest/prerequisite as quest_prerequisite
import genesis_prime/shared/spell/amp_spec
import genesis_prime/shared/spell/class_start
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/held_tier
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/server_proxy
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/spell_tier
import genesis_prime/unit/spell/effect_row_read
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/result
import gleam/set
import support/client_tables
import support/database_support
import support/fixture_tables
import support/planted_table.{type Cell, Float, Integer}

/// The planted rows of each table the plan reads.
pub type Rows {
  Rows(
    spell_levels: List(List(Cell)),
    spell4: List(List(Cell)),
    spell4_conditions: List(List(Cell)),
    spell4_base: List(List(Cell)),
    spell4_target_mechanics: List(List(Cell)),
    spell4_effects: List(List(Cell)),
    spell4_thresholds: List(List(Cell)),
    spell4_aoe_target_constraints: List(List(Cell)),
    spell4_valid_targets: List(List(Cell)),
    spell4_telegraph: List(List(Cell)),
    telegraph_damage: List(List(Cell)),
    spell_phases: List(List(Cell)),
    spell_cool_downs: List(List(Cell)),
    classes: List(List(Cell)),
    prerequisites: List(List(Cell)),
    spell4_group_lists: List(List(Cell)),
    spell4_stack_groups: List(List(Cell)),
    unit_properties: List(List(Cell)),
    eldan_augmentations: List(List(Cell)),
    level_up_unlocks: List(List(Cell)),
    positional_requirements: List(List(Cell)),
    cc_state_additional_datas: List(List(Cell)),
  )
}

/// How many SpellLevel rows of the class an AMP gates (`loadout.gated_rows`) at the level or
/// below: the abilities the client's bag holds that no bot presses until its AMP is picked.
pub fn gated_rows_of(
  tables tables: table_store.Tables,
  class_id class_id: Int,
  level level: Int,
) -> Int {
  let assert Ok(gated) = loadout.gated_rows(tables:)
    as "every SpellLevel row's Prerequisite row is in the tables"
  list.count(gated, fn(entry) {
    { entry.0 }.class_id == class_id && { entry.0 }.character_level <= level
  })
}

/// The EldanAugmentation ids the row's kept conditions of type 227 name, whatever their
/// comparison: read from the conditions alone, so a table test can count the rows an AMP is
/// asked on without the gate rule that picks among them.
pub fn amps_named_by(row row: prerequisite.Prerequisite) -> List(Int) {
  list.filter_map(quest_prerequisite.kept_conditions(row:), fn(condition) {
    case condition {
      #(227, _, object_id, _) -> Ok(object_id)
      _ -> Error(Nil)
    }
  })
}

/// The rows in the order of their ids, which the tables' files hold them in.
pub fn sorted_by_id(rows: List(List(Cell))) -> List(List(Cell)) {
  list.sort(rows, by_id)
}

/// A Spell4Effects row of a spell: its type, the unit it names, its delay after
/// the go, its phases and the first data value, which a Proxy (type 26) takes
/// as the spell it starts.
pub fn effect_row(
  id id: Int,
  spell spell: Int,
  type_ type_: Int,
  target_flags target_flags: Int,
  delay delay: Int,
  phases phases: Int,
  data data: Int,
  order order: Int,
) -> List(Cell) {
  planted_table.row(spell4_effects.schema, [
    #("ID", Integer(id)),
    #("spellId", Integer(spell)),
    #("targetFlags", Integer(target_flags)),
    #("effectType", Integer(type_)),
    #("delayTime", Integer(delay)),
    #("phaseFlags", Integer(phases)),
    #("dataBits00", Integer(data)),
    #("orderIndex", Integer(order)),
  ])
}

/// The values of Spell4Effects 182477, the Stealth row of Spell4 34970 (aimed at the caster,
/// durationTime 3000, dataBits02 1), as a row of Telekinetic Strike under an id no client row
/// holds.
pub fn timed_stealth_row() -> List(Cell) {
  planted_table.row(spell4_effects.schema, [
    #("ID", Integer(99_836)),
    #("spellId", Integer(32_893)),
    #("targetFlags", Integer(1)),
    #("effectType", Integer(83)),
    #("durationTime", Integer(3000)),
    #("dataBits02", Integer(1)),
    #("phaseFlags", Integer(-1)),
    #("orderIndex", Integer(9)),
  ])
}

/// A Spell4Effects row in memory with every column 0 but its id, spell, type, aim and
/// phases (every one), for a test of a function that reads one row.
pub fn blank_effect(
  id id: Int,
  spell spell: Int,
  effect_type effect_type: Int,
  target_flags target_flags: Int,
) -> spell4_effects.Spell4Effects {
  spell4_effects.Spell4Effects(
    id:,
    spell_id: spell,
    target_flags:,
    effect_type:,
    damage_type: 0,
    delay_time: 0,
    tick_time: 0,
    duration_time: 0,
    flags: 0,
    data_bits00: 0,
    data_bits01: 0,
    data_bits02: 0,
    data_bits03: 0,
    data_bits04: 0,
    data_bits05: 0,
    data_bits06: 0,
    data_bits07: 0,
    data_bits08: 0,
    data_bits09: 0,
    innate_cost_per_tick_type0: 0,
    innate_cost_per_tick_type1: 0,
    innate_cost_per_tick0: 0,
    innate_cost_per_tick1: 0,
    emm_comparison: 0,
    emm_value: 0,
    threat_multiplier: 0.0,
    spell4_effect_group_list_id: 0,
    prerequisite_id_caster_apply: 0,
    prerequisite_id_target_apply: 0,
    prerequisite_id_caster_persistence: 0,
    prerequisite_id_target_persistence: 0,
    prerequisite_id_target_suspend: 0,
    parameter_type00: 0,
    parameter_type01: 0,
    parameter_type02: 0,
    parameter_type03: 0,
    parameter_value00: 0.0,
    parameter_value01: 0.0,
    parameter_value02: 0.0,
    parameter_value03: 0.0,
    phase_flags: -1,
    order_index: 0,
  )
}

/// A Spell4Effects row of a VitalModifier (type 1) aimed at the caster: the vital
/// (dataBits00) and the amount (dataBits01 and dataBits02, which hold the same
/// number in every starting-kit row), its delay, phases and caster prerequisite
/// (`Spell4Effects.effectType.1`).
pub fn vital_modifier_row(
  id id: Int,
  spell spell: Int,
  vital vital: Int,
  amount amount: Int,
  delay delay: Int,
  phases phases: Int,
  prerequisite prerequisite: Int,
  order order: Int,
) -> List(Cell) {
  vital_modifier_row_with(
    id:,
    spell:,
    vital:,
    amount:,
    delay:,
    phases:,
    prerequisite:,
    order:,
    more: [],
  )
}

/// The same with more columns set, such as `tickTime`, `durationTime` or
/// `targetFlags`.
pub fn vital_modifier_row_with(
  id id: Int,
  spell spell: Int,
  vital vital: Int,
  amount amount: Int,
  delay delay: Int,
  phases phases: Int,
  prerequisite prerequisite: Int,
  order order: Int,
  more more: List(#(String, Int)),
) -> List(Cell) {
  let set = list.map(more, fn(column) { column.0 })
  planted_table.row(spell4_effects.schema, [
    #("ID", Integer(id)),
    #("spellId", Integer(spell)),
    #("effectType", Integer(1)),
    #("delayTime", Integer(delay)),
    #("phaseFlags", Integer(phases)),
    #("dataBits00", Integer(vital)),
    #("dataBits01", Integer(amount)),
    #("dataBits02", Integer(amount)),
    #("prerequisiteIdCasterApply", Integer(prerequisite)),
    #("orderIndex", Integer(order)),
    ..list.append(
      case list.contains(set, "targetFlags") {
        True -> []
        False -> [#("targetFlags", Integer(1))]
      },
      list.map(more, fn(column) { #(column.0, Integer(column.1)) }),
    )
  ])
}

/// An EldanAugmentation row (an AMP) of a class that names the spell it adds
/// (`EldanAugmentation.spell4IdAugment`).
pub fn eldan_augmentation_row(
  id id: Int,
  class class: Int,
  spell spell: Int,
) -> List(Cell) {
  planted_table.row(eldan_augmentation.schema, [
    #("ID", Integer(id)),
    #("classId", Integer(class)),
    #("spell4IdAugment", Integer(spell)),
  ])
}

/// A Prerequisite row: its id, flags and conditions as (type, comparison,
/// objectId, value).
pub fn prerequisite_row(
  id id: Int,
  flags flags: Int,
  conditions conditions: List(#(Int, Int, Int, Int)),
) -> List(Cell) {
  planted_table.row(prerequisite.schema, [
    #("ID", Integer(id)),
    #("flags", Integer(flags)),
    ..list.flatten(
      list.index_map(conditions, fn(condition, index) {
        let number = int.to_string(index)
        [
          #("prerequisiteTypeId" <> number, Integer(condition.0)),
          #("prerequisiteComparisonId" <> number, Integer(condition.1)),
          #("objectId" <> number, Integer(condition.2)),
          #("value" <> number, Integer(condition.3)),
        ]
      }),
    )
  ])
}

/// A Spell4Thresholds row: the spell it belongs to, the stage it casts, its place
/// and thresholdDuration, and its first cost.
pub fn threshold_row(
  id id: Int,
  parent parent: Int,
  to_cast to_cast: Int,
  order order: Int,
  duration duration: Int,
  cost cost: #(Int, Int),
) -> List(Cell) {
  planted_table.row(spell4_thresholds.schema, [
    #("ID", Integer(id)),
    #("spell4IdParent", Integer(parent)),
    #("spell4IdToCast", Integer(to_cast)),
    #("orderIndex", Integer(order)),
    #("thresholdDuration", Integer(duration)),
    #("vitalEnumCostType00", Integer(cost.0)),
    #("vitalCostValue00", Integer(cost.1)),
  ])
}

/// A LevelUpUnlock row of the Level system (levelUpUnlockSystemEnum 0): the level
/// at which it is offered.
pub fn level_up_unlock_row(id id: Int, level level: Int) -> List(Cell) {
  planted_table.row(level_up_unlock.schema, [
    #("ID", Integer(id)),
    #("levelUpUnlockSystemEnum", Integer(0)),
    #("level", Integer(level)),
  ])
}

/// The client's Spell4.spellCastStealthChange of these spells, and 0 for any other.
fn stealth_change(id: Int) -> Int {
  case id {
    38_765 -> 1
    _ -> 0
  }
}

/// The client's Spell4.propertyFlags of these spells, and 0 for any other.
fn property_flags(id: Int) -> Int {
  case id {
    32_893 -> 0x4000002
    58_832 -> 0x4000042
    38_765 -> 0x4040003
    _ -> 0
  }
}

/// A Spell4 row of a spell of the cast methods: the columns of the client's row
/// that the plan reads, and the more of them (`thresholdTime`, the channel times)
/// that this row sets.
pub fn method_spell_row(
  id id: Int,
  base base: Int,
  cast_time cast_time: Int,
  cooldown cooldown: Int,
  kind kind: Int,
  global global: Int,
  cost cost: #(Int, Int),
  more more: List(#(String, Int)),
) -> List(Cell) {
  planted_table.row(spell4.schema, [
    #("ID", Integer(id)),
    #("spell4BaseIdBaseSpell", Integer(base)),
    #("castTime", Integer(cast_time)),
    #("spellCoolDown", Integer(cooldown)),
    #("innateCostType0", Integer(cost.0)),
    #("innateCost0", Integer(cost.1)),
    #("globalCooldownEnum", Integer(kind)),
    #("spellCoolDownIdGlobal", Integer(global)),
    #("propertyFlags", Integer(property_flags(id))),
    #("spell4ConditionsIdCaster", Integer(43)),
    #("spellCastStealthChange", Integer(stealth_change(id))),
    ..list.map(more, fn(column) { #(column.0, Integer(column.1)) })
  ])
}

/// Every planted row holds its ID in its first cell.
fn by_id(first: List(Cell), second: List(Cell)) -> order.Order {
  let assert [Integer(first_id), ..] = first
    as "a planted row holds its ID first"
  let assert [Integer(second_id), ..] = second
    as "a planted row holds its ID first"
  int.compare(first_id, second_id)
}

/// The tables of these rows and the rows these roots reach with the plan's
/// derivation, which fails when the plan cannot be built: the error, or
/// `Ok(Nil)`.
pub fn derivation_result(
  rows rows: Rows,
  reaching roots: List(#(String, Int)),
) -> Result(Nil, table_store.LoadError) {
  case
    edited(rows:, roots:, derivations: [
      spell_plan.derivation(area_checked: spell_area.checker),
    ])
  {
    Ok(_) -> Ok(Nil)
    Error(error) -> Error(error)
  }
}

/// Medic Paralytic Surge, an ability with no alternate and nine tiers in the client's table.
pub const paralytic_surge = 26_543

/// Runs the body on the fixture's tables without the Spell4 rows of Paralytic Surge's tiers 2 to
/// 8, so its tiers 1 and 9 are the only rows: the client's table holds a row for every tier, so
/// this is the case of a base whose tiers have no row, which the fixture cannot hold by itself.
/// The shared tables are not touched.
pub fn with_paralytic_surge_tiers_2_to_8_missing(
  body body: fn(table_store.Tables) -> a,
) -> a {
  let middle =
    list.filter_map(spell4.all(fixture_tables.shared()), fn(row) {
      case
        row.spell4_base_id_base_spell == paralytic_surge
        && row.tier_index >= 2
        && row.tier_index <= 8
      {
        True -> Ok(row.id)
        False -> Error(Nil)
      }
    })
  assert middle != []
    as "the fixture holds Paralytic Surge's tiers 2 to 8, which the client's table holds"
  let assert Ok(rows) =
    list.try_fold(middle, fixture_tables.rows(), fn(rows, id) {
      fixture_tables.remove(rows:, table: "Spell4", id:)
    })
    as "the rows are Spell4 rows the fixture holds"
  let assert Ok(tables) = fixture_tables.load(rows:)
    as "the fixture loads without Paralytic Surge's tiers 2 to 8"
  body(tables)
}

/// The derivations the areas' build reads, in load order: the ability tiers, the plans, the
/// tier plans and the AMP plans. An edit of the shared tables forgets their derived values, so a test that builds
/// the areas on edited tables runs these first.
pub fn plan_derivations() -> List(table_store.Derivation) {
  [
    spell_tier.derivation(),
    spell_plan.derivation(area_checked: spell_area.checker),
    spell_plan.tier_derivation(area_checked: spell_area.checker),
    spell_plan.amp_derivation(area_checked: spell_area.checker),
  ]
}

/// The spell tables, then the server's other tables, which the spell rows name.
fn server_entries() -> List(table_store.Entry) {
  let spell_tables =
    list.map(entries(), fn(entry) { table_store.schema(entry).table })
  list.append(
    entries(),
    list.filter(server_table.entries(), fn(entry) {
      !list.contains(spell_tables, table_store.schema(entry).table)
    }),
  )
}

/// The shared tables edited into the tables of these rows and the rows these
/// roots reach: the rows the roots reach, each row the client's rows do not hold
/// as it is, and the rows those reach. The edit is built on the caller's heap,
/// and the derivations run on it.
fn edited(
  rows rows: Rows,
  roots roots: List(#(String, Int)),
  derivations derivations: List(table_store.Derivation),
) -> Result(table_store.Tables, table_store.LoadError) {
  let given =
    list.fold(tables_of(rows:), fixture_tables.rows(), fn(held, table) {
      dict.insert(held, { table.0 }.table, table.1)
    })
  // The plan's build reads the innate of every class.
  let classes =
    result.unwrap(dict.get(fixture_tables.rows(), class.schema.table), [])
    |> list.map(fn(row) {
      let assert [Integer(id), ..] = row as "a client row holds its ID first"
      #(class.schema.table, id)
    })
  // And the start passive of every class, which fails the load when its row is missing.
  let start_passives =
    class_start.spell4_ids()
    |> list.map(fn(spell4_id) { #(spell4.schema.table, spell4_id) })
  // The AMP plans start from the spell of every AMP of a playable class, and the load refuses
  // an AMP row whose Spell4 row is missing.
  let assert Ok(amps) = amp_spec.roots(tables: fixture_tables.shared())
    as "the client's rows give the AMP roots"
  let amp_spells =
    list.append(
      amps.spells,
      list.map(amps.abilities, fn(ability) { ability.spell4_id.value }),
    )
    |> list.map(fn(spell4_id) { #(spell4.schema.table, spell4_id) })
  let kept =
    fixture_tables.reached(
      rows: given,
      roots: list.flatten([roots, classes, start_passives, amp_spells]),
    )
  fixture_tables.edited(
    rows: kept,
    entries: server_entries(),
    requirements: [],
    derivations:,
  )
}

fn entries() -> List(table_store.Entry) {
  [
    spell_level.entry(),
    spell4.entry(),
    spell4_base.entry(),
    spell4_conditions.entry(),
    spell4_effects.entry(),
    spell4_group_list.entry(),
    spell4_stack_group.entry(),
    spell4_thresholds.entry(),
    spell4_aoe_target_constraints.entry(),
    spell4_valid_targets.entry(),
    spell4_telegraph.entry(),
    telegraph_damage.entry(),
    spell_phase.entry(),
    spell_cool_down.entry(),
    prerequisite.entry(),
    positional_requirement.entry(),
    class.entry(),
    unit_property2.entry(),
    eldan_augmentation.entry(),
    level_up_unlock.entry(),
    cc_state_additional_data.entry(),
  ]
}

fn tables_of(rows rows: Rows) -> List(#(tbl_file.Schema, List(List(Cell)))) {
  [
    #(spell_level.schema, rows.spell_levels),
    #(spell4.schema, rows.spell4),
    #(spell4_base.schema, rows.spell4_base),
    #(spell4_target_mechanics.schema, rows.spell4_target_mechanics),
    #(spell4_conditions.schema, rows.spell4_conditions),
    #(spell4_effects.schema, rows.spell4_effects),
    #(spell4_group_list.schema, rows.spell4_group_lists),
    #(spell4_stack_group.schema, rows.spell4_stack_groups),
    #(spell4_thresholds.schema, rows.spell4_thresholds),
    #(spell4_aoe_target_constraints.schema, rows.spell4_aoe_target_constraints),
    #(spell4_valid_targets.schema, rows.spell4_valid_targets),
    #(spell4_telegraph.schema, rows.spell4_telegraph),
    #(telegraph_damage.schema, rows.telegraph_damage),
    #(spell_phase.schema, rows.spell_phases),
    #(spell_cool_down.schema, rows.spell_cool_downs),
    #(class.schema, rows.classes),
    #(prerequisite.schema, rows.prerequisites),
    #(positional_requirement.schema, rows.positional_requirements),
    #(unit_property2.schema, rows.unit_properties),
    #(eldan_augmentation.schema, rows.eldan_augmentations),
    #(level_up_unlock.schema, rows.level_up_unlocks),
    #(cc_state_additional_data.schema, rows.cc_state_additional_datas),
  ]
}

/// The tables the plan reads, for the body to run on: the shared tables edited
/// on the body's heap, so nothing is stored and nothing is left to unload. The
/// edit holds the rows these roots reach, each row the client's rows do not hold
/// as it is, and the rows those reach.
pub fn with_loaded(
  rows rows: Rows,
  reaching roots: List(#(String, Int)),
  body body: fn(table_store.Tables) -> a,
) -> a {
  with_loaded_deriving(rows:, reaching: roots, derivations: [], body:)
}

/// The same, with these derivations run on the edit, which fails when one does.
pub fn with_loaded_deriving(
  rows rows: Rows,
  reaching roots: List(#(String, Int)),
  derivations derivations: List(table_store.Derivation),
  body body: fn(table_store.Tables) -> a,
) -> a {
  let assert Ok(tables) = edited(rows:, roots:, derivations:)
    as "the spell tables load"
  body(tables)
}

/// The effect ids of the rows a spell's own effects hold, in the order of the list (the
/// rows of its children are theirs).
pub fn listed_effect_ids(spell spell: spell_plan.Spell) -> List(Int) {
  list.map(spell.effects, fn(planned) { planned.effect_id.value })
}

/// The place of a spell no Proxy starts on each struck unit, that spends nothing and whose
/// rows hit no foes.
pub const pressed =
  spell_plan.RowPlace(
    struck_by: None,
    spends_all: False,
    hits_foes: False,
    throws_target: False,
    finds_allies: False,
    ends_as_aura: False,
  )

/// The place of a spell no Proxy starts on each struck unit, that spends nothing and that
/// hits foes (`spell_plan.spell_hits_foes`).
pub const pressed_hitting_foes =
  spell_plan.RowPlace(
    struck_by: None,
    spends_all: False,
    hits_foes: True,
    throws_target: False,
    finds_allies: False,
    ends_as_aura: False,
  )

/// The place of a spell no Proxy starts on each struck unit, that spends nothing, hits no
/// foes and whose area finds the caster's allies (`spell_plan.area_finds_allies`).
pub const pressed_finding_allies =
  spell_plan.RowPlace(
    struck_by: None,
    spends_all: False,
    hits_foes: False,
    throws_target: False,
    finds_allies: True,
    ends_as_aura: False,
  )

/// The place of an aura that ends (a castMethod 10 spell with a spellDuration above 0,
/// `spell_plan.spell_ends_as_aura`) whose area finds the caster's allies and that hits no foes.
pub const pressed_finding_allies_as_aura =
  spell_plan.RowPlace(..pressed_finding_allies, ends_as_aura: True)

/// The place of a spell the Proxy effect `proxy_effect_id` of Spell4 `spell4_id` starts on
/// each unit its area strikes.
pub fn started_on_each_struck(
  spell4_id spell4_id: Int,
  proxy_effect_id proxy_effect_id: Int,
) -> spell_plan.RowPlace {
  spell_plan.RowPlace(
    struck_by: Some(spell_plan.StruckBy(spell4_id:, proxy_effect_id:)),
    spends_all: False,
    hits_foes: False,
    throws_target: False,
    finds_allies: False,
    ends_as_aura: False,
  )
}

/// The Spell4Base ids of every spell in the tree of an ability among the plans of the tables
/// (`spell_plan.plans_with_later`), its alternate's tree included: the abilities a character
/// can cast by a press, a Proxy or a proc, whatever the tier. A spell of a base outside it is
/// cast by no class ability.
pub fn bases_the_plans_hold(tables tables: table_store.Tables) -> set.Set(Int) {
  dict.values(spell_plan.plans_with_later(tables:))
  |> list.flat_map(fn(ability) {
    let alternate = case ability.alternate {
      Some(alternate) ->
        spell_plan.tree(spell: alternate, started: fn(_) { True })
      None -> []
    }
    list.append(
      spell_plan.tree(spell: ability, started: fn(_) { True }),
      alternate,
    )
  })
  |> list.map(fn(spell) { spell.spell4_base_id.value })
  |> set.from_list
}

/// What the plan makes of each of these effect rows in a place (`spell_plan.read_row`),
/// over the client's rows, in the order given.
pub fn read_rows(
  effects effects: List(spell4_effects.Spell4Effects),
  place place: spell_plan.RowPlace,
) -> List(Result(spell_plan.RowReading, spell_plan.PlanError)) {
  let tables = fixture_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  list.map(effects, fn(effect) {
    spell_plan.read_row(tables:, sources:, place:, effect:)
  })
}

/// What the plan makes of one effect row in a place (`spell_plan.read_row`), over the
/// client's rows.
pub fn read_row(
  effect effect: spell4_effects.Spell4Effects,
  place place: spell_plan.RowPlace,
) -> Result(spell_plan.RowReading, spell_plan.PlanError) {
  let assert [reading] = read_rows(effects: [effect], place:)
  reading
}

/// Every row of `effect_type` in these tables with what the plan makes of it in the place its
/// spell gives it (`spell_plan.read_row`, `effect_row_read.places`), in table order.
pub fn rows_read(
  tables tables: table_store.Tables,
  effect_type effect_type: Int,
) -> List(
  #(
    spell4_effects.Spell4Effects,
    Result(spell_plan.RowReading, spell_plan.PlanError),
  ),
) {
  rows_read_where(tables:, keep: fn(effect) {
    effect.effect_type == effect_type
  })
}

/// Every row of these tables that `keep` accepts, with what the plan makes of it in the
/// place its spell gives it (`spell_plan.read_row`, `effect_row_read.places`), in table order.
pub fn rows_read_where(
  tables tables: table_store.Tables,
  keep keep: fn(spell4_effects.Spell4Effects) -> Bool,
) -> List(
  #(
    spell4_effects.Spell4Effects,
    Result(spell_plan.RowReading, spell_plan.PlanError),
  ),
) {
  let effects = spell4_effects.all(tables)
  let place_of = effect_row_read.places(tables:, effects:)
  let sources = spell_plan.sources_of(tables:)
  effects
  |> list.filter(keep)
  |> list.map(fn(effect) {
    #(
      effect,
      spell_plan.read_row(
        tables:,
        sources:,
        place: place_of(effect.spell_id),
        effect:,
      ),
    )
  })
}

/// The kinds a reading plans, in order: nothing for a reading that plans no effect of a
/// spell's list (a Proc, a Proxy, a row the area or the activation reads, a row left out).
pub fn planned_kinds(
  reading reading: spell_plan.RowReading,
) -> List(spell_plan.Kind) {
  case reading {
    spell_plan.Applied(spell_plan.ReadEffects(effects:))
    | spell_plan.Held(spell_plan.ReadEffects(effects:)) ->
      list.map(effects, fn(planned) { planned.kind })
    spell_plan.Applied(spell_plan.ReadProc(..))
    | spell_plan.Applied(spell_plan.ReadProxy(..))
    | spell_plan.Held(spell_plan.ReadProc(..))
    | spell_plan.Held(spell_plan.ReadProxy(..))
    | spell_plan.LeftOut(..)
    | spell_plan.ReadByArea
    | spell_plan.ReadByActivation -> []
  }
}

/// Whether the coverage measure counts the row read in a place, over the client's rows.
pub fn measure_reads(
  effect effect: spell4_effects.Spell4Effects,
  place place: spell_plan.RowPlace,
) -> Bool {
  use reads <- with_measure
  reads(effect, place)
}

/// The body gets the measure's per-row answer over the client's rows.
pub fn with_measure(
  body body: fn(fn(spell4_effects.Spell4Effects, spell_plan.RowPlace) -> Bool) ->
    a,
) -> a {
  let tables = fixture_tables.shared()
  let sources = spell_plan.sources_of(tables:)
  body(fn(effect, place) {
    effect_row_read.is_read(tables:, sources:, place:, effect:)
  })
}

/// Mind Burst's area among these areas.
pub fn mind_burst_in(areas areas: spell_area.Areas) -> spell_area.SpellArea {
  let assert Ok(area) = spell_area.of_spell(areas:, spell4_id: Spell4Id(32_809))
    as "Mind Burst is in the areas"
  area
}

/// Telekinetic Strike's Spell4Base, whose tree the planted rows hold, which the plan
/// tests of one effect type add a row to.
const strike_base = 19_102

/// The plan of Telekinetic Strike built from these planted rows, or why the build fails:
/// each call loads the planted tables once, so a test that needs it asks for it once.
pub fn planned_strike(
  rows rows: Rows,
) -> Result(spell_plan.Spell, spell_plan.PlanError) {
  // SpellLevel 647 is Telekinetic Strike's level-one row, which the plan
  // builds from.
  use tables <- with_loaded_deriving(
    rows:,
    reaching: [#("SpellLevel", 647)],
    derivations: [],
  )
  strike_in(tables:)
}

/// Telekinetic Strike's plan built from these loaded tables, or why the build fails.
fn strike_in(
  tables tables: table_store.Tables,
) -> Result(spell_plan.Spell, spell_plan.PlanError) {
  case spell_plan.build(tables:) {
    Ok(plans) -> {
      let assert Ok(spell) =
        spell_plan.in_plans(plans:, base: id.Spell4BaseId(strike_base))
        as "the plans hold Telekinetic Strike"
      Ok(spell)
    }
    Error(error) -> Error(error)
  }
}

/// The tables Telekinetic Strike's plan is built on, loaded once for the run: the planted
/// rows with no effect row of a test added.
pub fn strike_tables() -> table_store.Tables {
  database_support.once("strike_tables", fn() {
    // SpellLevel 647 is Telekinetic Strike's level-one row, which the plan builds from.
    let assert Ok(tables) =
      edited(
        rows: fixture_rows(),
        roots: [#("SpellLevel", 647)],
        derivations: [],
      )
      as "the strike tables load"
    tables
  })
}

/// The plan of Telekinetic Strike with this planted effect row, built on the tables of
/// `strike_tables`, which add only that row: the plan `planned_strike` builds for a row that
/// reaches no row the base does not hold.
pub fn planned_strike_on(
  base base: table_store.Tables,
  effect effect: List(Cell),
) -> Result(spell_plan.Spell, spell_plan.PlanError) {
  let assert Ok(tables) =
    table_store.edit(
      tables: base,
      with: [
        table_store.put_rows(
          spell4_effects.entry(),
          { planted_table.file(schema: spell4_effects.schema, rows: [effect]) }.1,
        ),
      ],
      requirements: [],
      derivations: [],
    )
    as "the strike tables take the planted effect row"
  strike_in(tables:)
}

/// Telekinetic Strike's plan with this planted effect row, which stops the test when the build
/// fails.
pub fn planned_with_row(row row: List(Cell)) -> spell_plan.Spell {
  let assert Ok(spell) = planned_strike(rows: rows_with_effect(effect: row))
    as "the plan builds"
  spell
}

/// The error of the build of Telekinetic Strike's plan with this planted effect row, which
/// stops the test when the build succeeds.
pub fn plan_error(row row: List(Cell)) -> spell_plan.PlanError {
  let assert Error(error) = planned_strike(rows: rows_with_effect(effect: row))
    as "the build fails"
  error
}

/// The payloads of one kind in Telekinetic Strike's plan with this planted effect row, which
/// stops the test when the build fails.
pub fn planned_payloads(
  row row: List(Cell),
  as_kind as_kind: fn(spell_plan.Kind) -> Result(payload, Nil),
) -> List(payload) {
  spell_plan.payloads(spell: planned_with_row(row:), as_kind:)
}

/// The payloads of one kind in Telekinetic Strike's plan built from these planted rows, which
/// stops the test when the build fails.
pub fn payloads_of_rows(
  rows rows: Rows,
  as_kind as_kind: fn(spell_plan.Kind) -> Result(payload, Nil),
) -> List(payload) {
  let assert Ok(spell) = planned_strike(rows:) as "the plan builds"
  spell_plan.payloads(spell:, as_kind:)
}

/// The lasting row of the planted effect id, which the plan holds or not. A planted row takes an
/// id no client row holds, since it would replace the client's row.
pub fn lasting_row_of(
  spell spell: spell_plan.Spell,
  effect_id effect_id: Int,
) -> Result(spell_plan.Lasting, Nil) {
  list.find(
    spell_plan.payloads(spell:, as_kind: spell_plan.as_lasting),
    fn(row) { row.effect_id == id.Spell4EffectsId(effect_id) },
  )
}

/// The Spell4 id of the spell `despawn_only_area` and `unit_state_only_area` hold, and the id
/// of their one row.
pub const despawn_only_spell4_id = 32_893

/// The area of a spell whose only effect is a planted DespawnUnit row (id 99097) aimed by
/// `target_flags`: the plan of Telekinetic Strike with the row planted and its other effects
/// taken away, and no damage, no telegraph and no crowd control.
pub fn despawn_only_area(
  target_flags target_flags: Int,
) -> spell_area.SpellArea {
  only_effect_area(effect_type: 97, target_flags:, columns: [])
}

/// The area of a spell whose only effect is a planted UnitStateSet row (id 99097) aimed by
/// `target_flags`, of state 6 for 5000 ms: as `despawn_only_area` is built.
pub fn unit_state_only_area(
  target_flags target_flags: Int,
) -> spell_area.SpellArea {
  only_effect_area(effect_type: 15, target_flags:, columns: [
    #("dataBits00", Integer(6)),
    #("durationTime", Integer(5000)),
  ])
}

fn only_effect_area(
  effect_type effect_type: Int,
  target_flags target_flags: Int,
  columns columns: List(#(String, Cell)),
) -> spell_area.SpellArea {
  let assert Ok(spell) =
    planned_strike(
      rows: rows_with_effect(
        effect: planted_table.row(spell4_effects.schema, [
          #("ID", Integer(99_097)),
          #("spellId", Integer(despawn_only_spell4_id)),
          #("effectType", Integer(effect_type)),
          #("targetFlags", Integer(target_flags)),
          #("phaseFlags", Integer(-1)),
          #("orderIndex", Integer(9)),
          ..columns
        ]),
      ),
    )
  spell_area.SpellArea(
    spell4_id: Spell4Id(despawn_only_spell4_id),
    row: None,
    inside_by_go: [Some(area.InsideRow)],
    anchor: area.FollowsTarget,
    damage: [],
    ticking: [],
    spell: spell_plan.Spell(
      ..spell,
      effects: list.filter(spell.effects, fn(planned) {
        planned.effect_id == id.Spell4EffectsId(99_097)
      }),
    ),
    finds_allies: False,
    aoe_group: None,
  )
}

/// The client's rows of the tables the plan reads, which a test may change or add
/// to before `with_loaded` loads them. The fixture holds only the server's tables,
/// so the coverage walk's two are not in it: EldanAugmentation is empty, and
/// LevelUpUnlock holds one planted row, 26, the level the walk's gates read.
/// Gap: LevelUpUnlock 26 is planted, not the client's row.
pub fn fixture_rows() -> Rows {
  // The planted row 26 holds the client's levelUpUnlockSystemEnum 0 and level 10
  // (`table_rows -- LevelUpUnlock 26`); its other columns read 0, where the client's
  // row holds levelUpUnlockTypeId 21 and its text and icon.
  let held = fixture_tables.rows()
  let of = fn(schema: tbl_file.Schema) {
    result.unwrap(dict.get(held, schema.table), [])
  }
  Rows(
    spell_levels: of(spell_level.schema),
    spell4: of(spell4.schema),
    spell4_conditions: of(spell4_conditions.schema),
    spell4_base: of(spell4_base.schema),
    spell4_target_mechanics: of(spell4_target_mechanics.schema),
    spell4_effects: of(spell4_effects.schema),
    spell4_thresholds: of(spell4_thresholds.schema),
    spell4_aoe_target_constraints: of(spell4_aoe_target_constraints.schema),
    spell4_valid_targets: of(spell4_valid_targets.schema),
    spell4_telegraph: of(spell4_telegraph.schema),
    telegraph_damage: of(telegraph_damage.schema),
    spell_phases: of(spell_phase.schema),
    spell_cool_downs: of(spell_cool_down.schema),
    classes: of(class.schema),
    prerequisites: of(prerequisite.schema),
    spell4_group_lists: of(spell4_group_list.schema),
    spell4_stack_groups: of(spell4_stack_group.schema),
    unit_properties: of(unit_property2.schema),
    eldan_augmentations: of(eldan_augmentation.schema),
    level_up_unlocks: [level_up_unlock_row(id: 26, level: 10)],
    positional_requirements: of(positional_requirement.schema),
    cc_state_additional_datas: of(cc_state_additional_data.schema),
  )
}

/// The client's rows with this Spell4Effects row added; its spell is Telekinetic
/// Strike when the row says so.
pub fn rows_with_effect(effect effect: List(Cell)) -> Rows {
  rows_with_effects(effects: [effect])
}

/// The client's rows with these Spell4Effects rows added, each of an id the client's
/// table does not hold.
pub fn rows_with_effects(effects effects: List(List(Cell))) -> Rows {
  let rows = fixture_rows()
  list.each(effects, fn(effect) {
    let assert [Integer(id), ..] = effect as "a planted row holds its ID first"
    assert !client_row(id:)
      as "a planted id the client's table holds would replace the client's row"
    assert id <= highest_planted_effect_id(rows:)
      as "a planted id is at most 1,000,000 above the client's highest, since the planted table's lookup holds an entry for every id up to the highest, and one far above builds billions of entries"
  })
  Rows(
    ..rows,
    spell4_effects: sorted_by_id(list.append(effects, rows.spell4_effects)),
  )
}

/// The highest Spell4Effects id a planted row may have: 1,000,000 above the highest row the
/// client's rows hold.
fn highest_planted_effect_id(rows rows: Rows) -> Int {
  1_000_000
  + list.fold(rows.spell4_effects, 0, fn(highest, row) {
    let assert [Integer(id), ..] = row as "a client row holds its id first"
    int.max(highest, id)
  })
}

/// Whether the client's Spell4Effects table holds a row of this id.
pub fn client_row(id id: Int) -> Bool {
  list.any(fixture_rows().spell4_effects, fn(row) {
    row == [Integer(id), ..list.drop(row, 1)]
  })
}

/// 1.0 as 32 float bits.
pub const one_as_float_bits = 1_065_353_216

/// A Proc row's columns that cast Spell4 30900, whose columns the plan reads: chance 1.0,
/// a window of 500 ms, a count of 1 and a durationTime for its life.
pub fn proc_columns(kind kind: Int) -> List(#(String, Cell)) {
  [
    #("dataBits00", Integer(kind)),
    #("dataBits01", Integer(30_900)),
    #("dataBits02", Integer(one_as_float_bits)),
    #("dataBits04", Integer(500)),
    #("dataBits05", Integer(1)),
    #("durationTime", Integer(5000)),
  ]
}

/// The rows of the planted spell, one for each kind the plan lists, the periodic heal, and
/// the two the plan leaves out: ids 90001 to 90012 are read, 90013 is behind a target apply
/// prerequisite the cast rule reads, 90014 is a periodic heal, 90015 is a Proc of kind 27
/// (a kind the plan does not read), 90016 a Proxy that names no spell (dataBits00 and dataBits01
/// 0) and 90019 a Proxy with dataBits00 0 that names Telekinetic Strike's child 30900 in
/// dataBits01.
pub fn planted_effects() -> List(List(Cell)) {
  [
    effect_row_with(id: 90_001, effect_type: 1, target_flags: 1, columns: [
      #("dataBits00", Integer(6)),
      #("dataBits02", Integer(5)),
    ]),
    effect_row_with(id: 90_002, effect_type: 17, target_flags: 1, columns: [
      #("durationTime", Integer(5000)),
    ]),
    effect_row_with(id: 90_003, effect_type: 80, target_flags: 1, columns: [
      #("dataBits00", Integer(2)),
      #("dataBits01", Integer(32_893)),
    ]),
    effect_row_with(id: 90_004, effect_type: 4, target_flags: 2, columns: [
      #("durationTime", Integer(1000)),
    ]),
    effect_row_with(id: 90_005, effect_type: 11, target_flags: 1, columns: [
      #("dataBits00", Integer(7)),
      #("durationTime", Integer(5000)),
    ]),
    effect_row_with(id: 90_006, effect_type: 3, target_flags: 1, columns: []),
    effect_row_with(id: 90_007, effect_type: 73, target_flags: 1, columns: [
      #("dataBits02", Integer(0)),
    ]),
    effect_row_with(id: 90_018, effect_type: 83, target_flags: 1, columns: []),
    effect_row_with(id: 90_009, effect_type: 84, target_flags: 1, columns: []),
    effect_row_with(id: 90_010, effect_type: 118, target_flags: 1, columns: [
      #("dataBits00", Integer(one_as_float_bits)),
      #("parameterType00", Integer(22)),
      #("parameterValue00", Float(0.3)),
    ]),
    effect_row_with(
      id: 90_011,
      effect_type: 14,
      target_flags: 1,
      columns: proc_columns(kind: 217),
    ),
    effect_row_with(id: 90_012, effect_type: 26, target_flags: 1, columns: [
      #("dataBits00", Integer(30_900)),
    ]),
    effect_row_with(id: 90_013, effect_type: 17, target_flags: 1, columns: [
      #("durationTime", Integer(5000)),
      #("prerequisiteIdTargetApply", Integer(11_311)),
    ]),
    effect_row_with(id: 90_014, effect_type: 118, target_flags: 1, columns: [
      #("dataBits00", Integer(one_as_float_bits)),
      #("parameterType00", Integer(22)),
      #("parameterValue00", Float(0.3)),
      #("tickTime", Integer(1000)),
      #("durationTime", Integer(8000)),
    ]),
    effect_row_with(
      id: 90_015,
      effect_type: 14,
      target_flags: 1,
      columns: proc_columns(kind: 3),
    ),
    effect_row_with(id: 90_016, effect_type: 26, target_flags: 1, columns: [
      #("dataBits00", Integer(0)),
    ]),
    effect_row_with(id: 90_019, effect_type: 26, target_flags: 1, columns: [
      #("dataBits00", Integer(0)),
      #("dataBits01", Integer(30_900)),
    ]),
  ]
}

/// A Spell4Effects row of Telekinetic Strike's planted spell of this type aimed by
/// `target_flags`, in every phase, with these columns beside its id, spell and type: the
/// row a plan test of one effect type adds (`rows_with_effect`).
pub fn effect_row_with(
  id id: Int,
  effect_type effect_type: Int,
  target_flags target_flags: Int,
  columns columns: List(#(String, Cell)),
) -> List(Cell) {
  let defaults = [
    #("ID", Integer(id)),
    #("spellId", Integer(32_893)),
    #("effectType", Integer(effect_type)),
    #("targetFlags", Integer(target_flags)),
    #("phaseFlags", Integer(-1)),
    #("orderIndex", Integer(9)),
  ]
  planted_table.row(
    spell4_effects.schema,
    list.append(
      list.filter(defaults, fn(default) {
        !list.any(columns, fn(given) { given.0 == default.0 })
      }),
      columns,
    ),
  )
}

/// A Spell4Effects row of Telekinetic Strike's planted spell like `effect_row_with`, whose
/// columns hold `defaults` besides, each unless `columns` sets the same column.
pub fn effect_row_over(
  id id: Int,
  effect_type effect_type: Int,
  target_flags target_flags: Int,
  defaults defaults: List(#(String, Cell)),
  columns columns: List(#(String, Cell)),
) -> List(Cell) {
  effect_row_with(
    id:,
    effect_type:,
    target_flags:,
    columns: list.append(
      list.filter(defaults, fn(default) {
        !list.any(columns, fn(given) { given.0 == default.0 })
      }),
      columns,
    ),
  )
}

/// A planted Spell4 row with one column set.
pub fn with_column(
  row row: List(Cell),
  name name: String,
  cell cell: Cell,
) -> List(Cell) {
  with_column_of(schema: spell4.schema, row:, name:, cell:)
}

/// A planted row of the table of `schema` with one column set.
fn with_column_of(
  schema schema: tbl_file.Schema,
  row row: List(Cell),
  name name: String,
  cell cell: Cell,
) -> List(Cell) {
  list.zip(schema.columns, row)
  |> list.map(fn(pair) {
    case pair.0.name == name {
      True -> cell
      False -> pair.1
    }
  })
}

/// `rows` with Telekinetic Strike a Multiphase spell (Spell4Base castMethod 8) of two gos,
/// its two SpellPhase rows planted, so a row's phaseFlags names a go of its own. The
/// fixture's strike is a Normal cast, whose one go also takes a row that names later gos
/// only (`spell_plan.effects_by_spell`).
pub fn with_two_gos(rows rows: Rows) -> Rows {
  let go = fn(order) {
    planted_table.row(spell_phase.schema, [
      #("ID", Integer(99_001 + order)),
      #("spell4IdOwner", Integer(32_893)),
      #("orderIndex", Integer(order)),
      #("phaseDelay", Integer(500 * order)),
    ])
  }
  Rows(
    ..rows,
    spell4_base: list.map(rows.spell4_base, fn(row) {
      case row {
        [Integer(id), ..] if id == strike_base ->
          with_column_of(
            schema: spell4_base.schema,
            row:,
            name: "castMethod",
            cell: Integer(8),
          )
        other -> other
      }
    }),
    spell_phases: sorted_by_id([go(0), go(1), ..rows.spell_phases]),
  )
}

/// The client's rows with Telekinetic Strike's Spell4 row changed in one column.
pub fn rows_with_strike(name name: String, cell cell: Cell) -> Rows {
  rows_with_strike_columns(columns: [#(name, cell)])
}

/// The client's rows with Telekinetic Strike's Spell4 row changed in these columns.
pub fn rows_with_strike_columns(
  columns columns: List(#(String, Cell)),
) -> Rows {
  rows_with_spell_columns(spell4_id: 32_893, columns:)
}

/// The client's rows with the Spell4 row `spell4_id` changed in these columns; the
/// row must be held.
pub fn rows_with_spell_columns(
  spell4_id spell4_id: Int,
  columns columns: List(#(String, Cell)),
) -> Rows {
  let rows = fixture_rows()
  assert list.any(rows.spell4, fn(row) {
    case row {
      [Integer(id), ..] -> id == spell4_id
      _ -> False
    }
  })
    as "the client's rows hold the Spell4 row a test changes"
  Rows(
    ..rows,
    spell4: list.map(rows.spell4, fn(row) {
      case row {
        [Integer(id), ..] if id == spell4_id ->
          list.fold(columns, row, fn(row, column) {
            with_column(row:, name: column.0, cell: column.1)
          })
        other -> other
      }
    }),
  )
}

/// The plan of one spell alone on these tables, or why it fails.
pub fn planned_alone(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Result(spell_plan.Spell, spell_plan.PlanError) {
  spell_plan.spell_alone(
    tables:,
    sources: spell_plan.sources_of(tables:),
    spell4_id:,
    chain: [],
  )
}

/// The condition of the remove row of this effect id in the spell.
pub fn remove_condition(
  spell spell: spell_plan.Spell,
  effect_id effect_id: Int,
) -> spell_plan.Condition {
  let assert Ok(row) =
    list.find(
      spell_plan.payloads(spell:, as_kind: spell_plan.as_remove),
      fn(row) { row.effect_id == id.Spell4EffectsId(effect_id) },
    )
    as "the plan lists the row among the spell's removes"
  row.condition
}

/// The CCStateSet row `effect_id` of the spell `spell4_id` in these tables, planned alone.
pub fn control_in(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
  effect_id effect_id: Int,
) -> spell_plan.CrowdControl {
  let assert Ok(spell) = planned_alone(tables:, spell4_id:)
    as "the client's spell plans"
  let assert Ok(row) =
    list.find(
      spell_plan.payloads(spell:, as_kind: spell_plan.as_control),
      fn(row) { row.effect_id == id.Spell4EffectsId(effect_id) },
    )
    as "the plan lists the row among the spell's states"
  row
}

/// The plan of one spell alone on these tables as a pressed ability, or why it fails.
pub fn ability_planned_alone(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Result(spell_plan.Spell, spell_plan.PlanError) {
  spell_plan.ability_alone(
    tables:,
    sources: spell_plan.sources_of(tables:),
    spell4_id:,
  )
}

/// The client's Spell4Effects row in these tables.
pub fn effect_row_in(
  tables tables: table_store.Tables,
  id id: Int,
) -> spell4_effects.Spell4Effects {
  let assert Ok(row) = spell4_effects.get(tables:, id: id.Spell4EffectsId(id))
    as "the tables hold the client's row"
  row
}

/// The CasterCast gate the plan builds for a Spell4 row, by the plan's own function.
pub fn cast_gate_of(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> quest_prerequisite.Prerequisite {
  let label = "Spell4 " <> int.to_string(spell4_id)
  let assert Ok(row) = spell4.get(tables:, id: Spell4Id(spell4_id))
    as { label <> " is in the tables" }
  let assert Ok(spell_plan.CastGate(prerequisite: gate)) =
    spell_plan.caster_cast_of(
      prerequisite_id: row.prerequisite_id_caster_cast,
      property_flags: row.property_flags,
      requirement_block: #(
        row.caster_innate_requirement0,
        row.caster_innate_requirement1,
        row.target_begin_innate_requirement,
      ),
      lookups: quest_prerequisite.lookups_of(tables:),
    )
    as { label <> " has a CasterCast gate" }
  gate
}

/// What the plan reads of this effect row in the pressed place.
pub fn read_pressed(
  effect effect: spell4_effects.Spell4Effects,
) -> Result(spell_plan.RowReading, spell_plan.PlanError) {
  read_row(effect:, place: pressed)
}

/// The rows with the row of the table and id changed in these columns, which stops the test
/// when the fixture lacks the row or a column (`fixture_tables.change`).
pub fn changed_rows(
  rows rows: fixture_tables.Rows,
  table table: String,
  id id: Int,
  with changes: List(#(String, Cell)),
) -> fixture_tables.Rows {
  let assert Ok(rows) = fixture_tables.change(rows:, table:, id:, with: changes)
    as "the fixture holds the row and its columns"
  rows
}

/// The planted rows with the effect row built by `effect_of` planted, its
/// `prerequisiteIdTargetApply` the planted prerequisite 99907 whose one condition is of
/// this type (operand 1, value 0, object 48404).
pub fn rows_gated_on_target_apply(
  condition_type condition_type: Int,
  effect_of effect_of: fn(List(#(String, Cell))) -> List(Cell),
) -> Rows {
  let rows =
    rows_with_effect(
      effect: effect_of([#("prerequisiteIdTargetApply", Integer(99_907))]),
    )
  Rows(
    ..rows,
    prerequisites: sorted_by_id([
      prerequisite_row(id: 99_907, flags: 0, conditions: [
        #(condition_type, 1, 0, 48_404),
      ]),
      ..rows.prerequisites
    ]),
  )
}

/// The ability of a Spell4Base in the plans of the fixture's rows.
pub fn planted_ability(base base: Int) -> spell_plan.Spell {
  let assert Ok(spell) =
    spell_plan.in_plans(plans: fixture_plans(), base: id.Spell4BaseId(base))
    as "the fixture's plans hold the ability"
  spell
}

/// The ability of a Spell4Base in the plans built afresh from the client's whole tables.
pub fn client_ability(base base: Int) -> spell_plan.Spell {
  let assert Ok(spell) =
    spell_plan.in_plans(
      plans: spell_plan.plans(client_tables.shared()),
      base: id.Spell4BaseId(base),
    )
    as { "the client's plans hold Spell4Base " <> int.to_string(base) }
  spell
}

/// The spell of the Spell4 id among the spells the tree of the client's ability of the
/// Spell4Base reaches.
pub fn in_tree(base base: Int, spell4_id spell4_id: Int) -> spell_plan.Spell {
  let assert Ok(spell) =
    spell_plan.tree(spell: client_ability(base:), started: fn(_) { True })
    |> list.find(fn(member) { member.spell4_id.value == spell4_id })
    as { "the tree holds Spell4 " <> int.to_string(spell4_id) }
  spell
}

/// The plans the client's rows build, built once.
pub fn fixture_plans() -> spell_plan.Plans {
  database_support.once("spell_tables_fixture_plans", fn() {
    let assert Ok(plans) = spell_plan.build(tables: fixture_tables.shared())
      as "the fixture's spell rows build"
    plans
  })
}

/// The plan of one client spell, alone, on the fixture's rows.
pub fn client_spell(spell4_id spell4_id: Int) -> spell_plan.Spell {
  let tables = fixture_tables.shared()
  let assert Ok(spell) =
    spell_plan.spell_alone(
      tables:,
      sources: spell_plan.sources_of(tables:),
      spell4_id:,
      chain: [],
    )
    as "the client's spell plans alone"
  spell
}

/// Telekinetic Strike's plan from the client's rows, built once.
pub fn fixture_strike() -> spell_plan.Spell {
  let assert Ok(spell) =
    spell_plan.in_plans(
      plans: fixture_plans(),
      base: id.Spell4BaseId(strike_base),
    )
    as "the plans hold Telekinetic Strike"
  spell
}

/// A spell of the client's rows that no level-1 ability's tree holds, planned on its own
/// (`spell_plan.spell_alone`) and set in an area with no row and no damage effect: the
/// spells the tests below read hold no damage row, and what they ask is only what a phase
/// of the plan selects.
pub fn area_alone(spell4_id spell4_id: Int) -> spell_area.SpellArea {
  area_alone_on(tables: fixture_tables.shared(), spell4_id:)
}

/// The same area on other tables, such as the fixture's with one row changed.
pub fn area_alone_on(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> spell_area.SpellArea {
  let assert Ok(spell) =
    spell_plan.spell_alone(
      tables:,
      sources: spell_plan.sources_of(tables:),
      spell4_id:,
      chain: [],
    )
    as "the spell plans on its own from the client's rows"
  spell_area.SpellArea(
    spell4_id: Spell4Id(spell4_id),
    row: None,
    inside_by_go: [Some(area.InsideRow)],
    anchor: area.FollowsTarget,
    damage: [],
    ticking: [],
    spell:,
    finds_allies: False,
    aoe_group: None,
  )
}

/// The areas the client's rows build, built once.
pub fn fixture_areas() -> spell_area.Areas {
  database_support.once("spell_tables_fixture_areas", fn() {
    let assert Ok(areas) = spell_area.build(tables: fixture_tables.shared())
      as "the fixture's spell rows build their areas"
    areas
  })
}

/// The seed row of migration 0018: Pulse Blast's base 26468, go 1, spell 42148.
pub fn volatility_row() -> server_proxy.Row {
  server_proxy.Row(spell4_base_id: 26_468, phase: 1, spell4_id: 42_148)
}

/// The row of migration 0151: Ricochet's base 25626, go 0, the gain 35741.
pub fn ricochet_row() -> server_proxy.Row {
  server_proxy.Row(spell4_base_id: 25_626, phase: 0, spell4_id: 35_741)
}

/// The server's Proxies of these rows, selected over the client's rows and these plans of
/// them, built once under the name.
fn selected_proxies(
  name name: String,
  rows rows: List(server_proxy.Row),
  plans plans: fn(table_store.Tables) -> spell_plan.Plans,
) -> server_proxy.ServerProxies {
  database_support.once(name, fn() {
    let tables = fixture_tables.shared()
    let assert Ok(proxies) =
      server_proxy.select(rows:, tables:, plans: plans(tables))
      as "the server's rows select"
    proxies
  })
}

/// The server's Proxies of the seed row and Ricochet's, selected over the plans of every
/// ability, later levels' included: Ricochet is learned at level 20.
pub fn proxies_with_ricochet() -> server_proxy.ServerProxies {
  selected_proxies(
    name: "spell_tables_proxies_with_ricochet",
    rows: [volatility_row(), ricochet_row()],
    plans: spell_plan.plans_with_later,
  )
}

/// The server's Proxies of the seed row, selected over the client's rows
/// (genesis_prime/shared/spell/server_proxy), built once. The value holds the planned spell
/// and no table, so a connection made with other tables can plant it.
pub fn server_proxies() -> server_proxy.ServerProxies {
  selected_proxies(
    name: "spell_tables_server_proxies",
    rows: [volatility_row()],
    plans: fn(tables) {
      let assert Ok(plans) = spell_plan.build(tables:)
        as "the fixture's rows build the spell plans"
      plans
    },
  )
}

/// The plans of the client's rows with the server's Proxy planted, built once.
pub fn plans_with_server_proxies() -> spell_plan.Plans {
  let proxies = server_proxies()
  database_support.once("spell_tables_plans_with_server_proxies", fn() {
    let assert Ok(plans) = spell_plan.build(tables: fixture_tables.shared())
      as "the fixture's rows build the spell plans"
    server_proxy.planted_into(plans:, proxies:)
  })
}

/// The plans of every ability of these tables, later levels' included, with each ability
/// (Spell4Base id, tier) held at the tier given, as a player who holds the tier casts it
/// (genesis_prime/shared/spell/held_tier).
pub fn plans_held(
  tables tables: table_store.Tables,
  held held: List(#(Int, Int)),
) -> spell_plan.Plans {
  held_tier.plans_of(
    plans: spell_plan.plans_with_later(tables:),
    tier_plans: spell_plan.tier_plans(tables),
    tiers: spell_tier.tiers(tables),
    held: list.map(held, fn(entry) { #(id.Spell4BaseId(entry.0), entry.1) }),
  )
}

/// The plans of the client's rows as a player holding this tier of this Spell4Base casts them
/// (`plans_held`), with the server's Proxy planted.
pub fn plans_with_server_proxies_at(
  base base: Int,
  tier tier: Int,
) -> spell_plan.Plans {
  server_proxy.planted_into(
    plans: plans_held(tables: fixture_tables.shared(), held: [#(base, tier)]),
    proxies: server_proxies(),
  )
}

/// The seven abilities whose only refusal was a hit row placed by flag 8, which the player's
/// reading builds: Leap, Bum Rush, Personal Defense Unit, Concentrated Blade, Fissure, Urgency
/// and Razor Disk (`table_rows -- TelegraphDamage` 3390, 723 to 724, 4029, 4081, 2998, 1721 and
/// 2123, each `targetTypeFlags` 8). Unsteady Miasma 41484 (row 10954) is not among them: its
/// child's only damage row lasts until removed, and it was planned only once an aura gave that
/// row an end.
pub const flag_8_abilities = [
  32_128, 59_080, 44_471, 44_641, 41_843, 41_551, 39_268,
]

/// The three abilities whose only refusal was a hit row placed on the cast's target (flags 0 or
/// 2), which the player's reading builds: Flash Bang, Bio Shell and Rapid Fire
/// (`table_rows -- TelegraphDamage` 1766, 15498, 204 and 137, each `targetTypeFlags` 2).
/// Telekinetic Storm 32814 and Pyrokinetic Flame 36821 are not among them: each holds a damage
/// row that lasts until removed, and each was planned only once an aura gave that row an end.
/// Field Probes 41398 is not among them
/// either: its Proxy 92875 casts a beneficial spell on the allies in its field, whom the
/// server does not find, so it stays unplanned.
pub const flag_0_or_2_abilities = [32_320, 41_341, 35_356]

/// Every damage row (effect type 8) of the tables that ticks (a tickTime above 0) and lasts
/// until removed (flags bit 2, `lasting_row_of`): the rows `spell_area.damage_row_of` read as
/// `TickingUntilRemoved` before an aura gave them an end.
pub fn until_removed_damage_rows(
  tables tables: table_store.Tables,
) -> List(spell4_effects.Spell4Effects) {
  spell4_effects.all(tables)
  |> list.filter(fn(effect) {
    effect_kind.kind_of(effect.effect_type) == effect_kind.Damage
    && effect.tick_time > 0
    && spell_plan.lasting_row_of(effect:).lasts == lasts.UntilRemoved
  })
}

/// What decides whether the client ends a spell's aura (`0x1407180c0`: castMethod 10 and a
/// spellDuration above 0), and whose spell it is (`class_id_player` 0 is a creature's).
pub type AuraColumns {
  AuraColumns(cast_method: Int, spell_duration: Int, class_id_player: Int)
}

/// The columns of the Spell4 row and its Spell4Base, `Error(Nil)` for a row the tables lack.
pub fn aura_columns_of(
  tables tables: table_store.Tables,
  spell4_id spell4_id: Int,
) -> Result(AuraColumns, Nil) {
  use row <- result.try(spell4.get(tables:, id: Spell4Id(spell4_id)))
  use base <- result.map(spell4_base.get(
    tables:,
    id: id.Spell4BaseId(row.spell4_base_id_base_spell),
  ))
  AuraColumns(
    cast_method: base.cast_method,
    spell_duration: row.spell_duration,
    class_id_player: base.class_id_player,
  )
}

/// Whether the client ends the aura of this spell: castMethod 10 and a spellDuration above 0.
pub fn ends_as_aura(columns columns: AuraColumns) -> Bool {
  columns.cast_method == 10 && columns.spell_duration > 0
}
