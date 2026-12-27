//// What each ability of a class's bag must do, read from the client's raw rows: the cast time
//// and the cooldown of the tier-1 Spell4 row, whom the Spell4TargetMechanics row says it is
//// cast at, and the effect types of its Spell4Effects rows. The server's spell plan is never
//// read, so a plan that disagrees with the client's tables shows as a difference.

import bots/sitting_bot/ability.{type Choice}
import genesis_prime/data/message/cast_result.{type CastResult}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{
  GameFormulaId, Spell4BaseId, Spell4Id, SpellCoolDownId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/table/spell_cool_down
import genesis_prime/shared/spell/target_mechanic.{type Kind}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set

/// One ability of a class, as the client's rows give it.
pub type Expected {
  Expected(
    class_id: Int,
    level: Int,
    spell4_base_id: Int,
    spell4_id: Int,
    name: String,
    cast_time_ms: Int,
    cooldown_ms: Int,
    /// Spell4.channelMaxTime: how long a channeled spell holds the caster (0 for none).
    channel_ms: Int,
    /// Spell4.thresholdTime: how long a charge-and-release spell can be held (0 for none).
    threshold_ms: Int,
    kind: Kind,
    effect_types: List(Int),
    /// Spell4.prerequisiteIdCasterCast: a condition on the caster the server checks at the press
    /// (0 for none); a bot that does not meet it is refused 151.
    caster_prerequisite_id: Int,
    /// Spell4.prerequisiteIdTargetCast: a condition on the target (0 for none); a target that
    /// does not meet it is refused 281.
    target_prerequisite_id: Int,
    /// Spell4.innateCostType0 or 1, or casterInnateRequirement0 or 1, is set: a bot that holds
    /// none of the class's resource is refused the cost's result (50 + the slot, 167 for Focus).
    resource_gated: Bool,
    /// The ability's cast gives the caster Spell Surge: a Spell4Effects row of effect type 26 (a
    /// spell cast) names GameFormula 913's spell, which the client's check `IsSpellSurgeActive`
    /// (`0x1405e7d10`) looks for. Under it the client swaps each later press to its alternate.
    surges: Bool,
    /// Spell4Base.castMethod.
    cast_method: Int,
    second_press: Option(CastResult),
    /// The Spell4TargetMechanics row passes a friendly unit and no hostile one, so a Targeted
    /// press with a grouped ally is made at the ally.
    at_ally: Bool,
  )
}

/// Why an ability has no expectation.
pub type Failure {
  NoTierOneRow(spell4_base_id: Int)
  NoTargetMechanic(spell4_base_id: Int)
  NoSurgeFormula
}

/// GameFormula 913, whose dataint0 is the Spell Surge spell (`0x1405e7d10`).
const surge_formula = 913

/// Spell4Effects.effectType of a spell cast: the effect's dataBits00 is the spell it casts.
const cast_spell_effect = 26

/// The queue window of the client's cooldown check (`0x1403b14c0`): a press with no more than
/// this left of its longest cooldown is held, not refused.
const queue_window_ms = 500

/// A second press is judged this long after the first press at the latest: it waits for the
/// first cast to end (a held press, within the queue window) and then meets the cooldown.
pub const second_press_by_ms = 1000

/// The expectation of each choice, or the first row the tables lack.
pub fn of_choices(
  tables tables: table_store.Tables,
  choices choices: List(Choice),
) -> Result(List(Expected), Failure) {
  let wanted =
    set.from_list(list.map(choices, fn(choice) { choice.spell4_base_id }))
  let tier_one = tier_one_rows(tables:, wanted:)
  let effects = effect_types_of(tables:, spells: tier_one)
  use surgers <- result.try(surgers_of(tables:))
  list.try_map(choices, fn(choice) {
    use row <- result.try(
      dict.get(tier_one, choice.spell4_base_id)
      |> result.replace_error(NoTierOneRow(
        spell4_base_id: choice.spell4_base_id,
      )),
    )
    use #(base, mechanics) <- result.map(
      target_mechanic.rows_of_base(
        tables:,
        base_id: Spell4BaseId(choice.spell4_base_id),
      )
      |> result.replace_error(NoTargetMechanic(
        spell4_base_id: choice.spell4_base_id,
      )),
    )
    Expected(
      class_id: choice.class_id,
      level: choice.level,
      spell4_base_id: choice.spell4_base_id,
      spell4_id: row.id,
      name: choice.name,
      cast_time_ms: row.cast_time,
      cooldown_ms: row.spell_cool_down,
      channel_ms: row.channel_max_time,
      threshold_ms: row.threshold_time,
      kind: target_mechanic.kind_of(target_type: mechanics.target_type),
      effect_types: dict.get(effects, row.id) |> result.unwrap([]),
      caster_prerequisite_id: row.prerequisite_id_caster_cast,
      target_prerequisite_id: row.prerequisite_id_target_cast,
      resource_gated: resource_gated(row:),
      surges: set.contains(surgers, row.id),
      cast_method: base.cast_method,
      second_press: second_press_of(
        tables:,
        row:,
        cast_method: base.cast_method,
      ),
      at_ally: target_mechanic.passes_friendly_only(flags: mechanics.flags),
    )
  })
}

/// The expectation of each tier row, in the order of `tiers`, which names for each the base, the
/// tier (2 to 9) and the tier's Spell4 id. A tier row is its ability's tier-1 expectation (in
/// `tier_ones`) with what the tier's own Spell4 row changes: its id, cast time, cooldown, channel,
/// threshold, effects, prerequisites, cost gate and Spell Surge. The sweep makes no second press
/// of a tier row, because the tier pass buys many rows and each second press costs a wait.
pub fn of_tiers(
  tables tables: table_store.Tables,
  tier_ones tier_ones: List(Expected),
  tiers tiers: List(#(Int, Int, Int)),
) -> Result(List(Expected), Failure) {
  use rows <- result.try(
    list.try_map(tiers, fn(entry) {
      spell4.get(tables:, id: Spell4Id(entry.2))
      |> result.replace_error(NoTierOneRow(spell4_base_id: entry.0))
    }),
  )
  let effects =
    effect_types_of(
      tables:,
      spells: list.map(rows, fn(row) { #(row.id, row) }) |> dict.from_list,
    )
  use surgers <- result.try(surgers_of(tables:))
  list.zip(tiers, rows)
  |> list.try_map(fn(entry) {
    let #(#(base, tier, _), row) = entry
    use one <- result.map(
      list.find(tier_ones, fn(one) { one.spell4_base_id == base })
      |> result.replace_error(NoTierOneRow(spell4_base_id: base)),
    )
    Expected(
      ..one,
      spell4_id: row.id,
      name: one.name <> " tier " <> int.to_string(tier),
      cast_time_ms: row.cast_time,
      cooldown_ms: row.spell_cool_down,
      channel_ms: row.channel_max_time,
      threshold_ms: row.threshold_time,
      effect_types: dict.get(effects, row.id) |> result.unwrap([]),
      caster_prerequisite_id: row.prerequisite_id_caster_cast,
      target_prerequisite_id: row.prerequisite_id_target_cast,
      resource_gated: resource_gated(row:),
      surges: set.contains(surgers, row.id),
      second_press: None,
    )
  })
}

/// The castMethod the server casts for a field alone (`cost.is_built`): of its two planned
/// abilities of the six classes Defense Grid is a field, and Recursive Matrix is refused 285, a
/// gap that nothing counts.
pub const unbuilt_cast_method = 10

/// The result of a Focus cost the bot cannot pay (`0x1403b3320` case 0xe): the other costs
/// are refused 50 + the vital slot, 51 to 57.
const focus_cost_result = 167

/// Whether the spell costs a resource or asks the caster for one: the client may refuse its cast
/// with a result of `resource_refusals`.
pub fn resource_gated(row row: spell4.Spell4) -> Bool {
  row.innate_cost_type0 != 0
  || row.innate_cost_type1 != 0
  || row.caster_innate_requirement0 != 0
  || row.caster_innate_requirement1 != 0
}

/// The results a cost the bot cannot pay or a requirement it does not meet is refused with:
/// 50 + the vital slot (51 to 57) and the Focus cost's 167.
pub const resource_refusals = [51, 52, 53, 54, 55, 56, 57, focus_cost_result]

/// The results a press of the ability may be refused with, and no other, when the bot meets
/// everything else: 151 for a caster prerequisite the bot's state does not meet, 281 for a
/// target prerequisite its target does not meet, 285 for the cast method the server does not
/// build. An ability with none of these is never refused.
pub fn explained_refusals(row row: Expected) -> List(Int) {
  list.flatten([
    case row.caster_prerequisite_id != 0 {
      True -> [cast_result.to_value(cast_result.PrereqCasterCast)]
      False -> []
    },
    case row.target_prerequisite_id != 0 {
      True -> [cast_result.to_value(cast_result.PrereqTargetCast)]
      False -> []
    },
    case row.cast_method == unbuilt_cast_method {
      True -> [cast_result.to_value(cast_result.IllegalSpellCast)]
      False -> []
    },
    case row.resource_gated {
      True -> resource_refusals
      False -> []
    },
  ])
}

/// The tier-1 Spell4 row of each wanted Spell4Base, by the base's id.
fn tier_one_rows(
  tables tables: table_store.Tables,
  wanted wanted: set.Set(Int),
) -> Dict(Int, spell4.Spell4) {
  list.fold(spell4.all(tables), dict.new(), fn(found, row) {
    case
      row.tier_index == 1 && set.contains(wanted, row.spell4_base_id_base_spell)
    {
      True -> dict.insert(found, row.spell4_base_id_base_spell, row)
      False -> found
    }
  })
}

/// The Spell4 rows whose cast gives the caster Spell Surge.
fn surgers_of(
  tables tables: table_store.Tables,
) -> Result(set.Set(Int), Failure) {
  game_formula.get(tables:, id: GameFormulaId(surge_formula))
  |> result.map(fn(formula) { casters_of(tables:, spell: formula.dataint0) })
  |> result.replace_error(NoSurgeFormula)
}

/// The Spell4 rows with an effect that casts the spell.
fn casters_of(
  tables tables: table_store.Tables,
  spell spell: Int,
) -> set.Set(Int) {
  spell4_effects.all(tables)
  |> list.filter(fn(effect) {
    effect.effect_type == cast_spell_effect && effect.data_bits00 == spell
  })
  |> list.map(fn(effect) { effect.spell_id })
  |> set.from_list
}

/// The effectType of each Spell4Effects row of the tier-1 spells, in the order of the rows'
/// ids, by the spell's id.
pub fn effect_types_of(
  tables tables: table_store.Tables,
  spells spells: Dict(Int, spell4.Spell4),
) -> Dict(Int, List(Int)) {
  let spell_ids =
    set.from_list(list.map(dict.values(spells), fn(row) { row.id }))
  spell4_effects.all(tables)
  |> list.filter(fn(effect) { set.contains(spell_ids, effect.spell_id) })
  |> list.sort(by: fn(a, b) { int.compare(a.id, b.id) })
  |> list.fold(dict.new(), fn(found, effect) {
    dict.upsert(found, effect.spell_id, fn(types) {
      list.append(option.unwrap(types, []), [effect.effect_type])
    })
  })
}

/// The result a second press made by 1000 ms after the first of an instant spell is refused
/// with, as the client's check 0x1403b14c0 gives it: when the longest cooldown the first press
/// started is over the queue window, the group's, else the own, else the global. A spell with a
/// cast time, a channel or a threshold has no instant second press, and a spell the first press
/// may refuse (a prerequisite, an unbuilt cast method) starts no cooldown.
fn second_press_of(
  tables tables: table_store.Tables,
  row row: spell4.Spell4,
  cast_method cast_method: Int,
) -> Option(CastResult) {
  let groups = group_times_of(tables:, row:)
  let global = global_time_of(tables:, row:, kinds: [0])
  let longest = list.fold([row.spell_cool_down, global, ..groups], 0, int.max)
  case
    row.cast_time == 0
    && row.channel_max_time == 0
    && row.threshold_time == 0
    && row.prerequisite_id_caster_cast == 0
    && row.prerequisite_id_target_cast == 0
    && cast_method != unbuilt_cast_method
    && longest - second_press_by_ms > queue_window_ms
  {
    False -> None
    True ->
      Some(
        case list.any(groups, fn(time) { time > 0 }), row.spell_cool_down > 0 {
          True, _ -> cast_result.SpellGroupCooldown
          False, True -> cast_result.SpellCooldown
          False, False -> cast_result.SpellGlobalCooldown
        },
      )
  }
}

/// The time each cooldown group of the row runs: the SpellCoolDown row's cooldownTime, and for
/// a row of 0 on a spell with a tag of 1, 2 or 7, the spell's own cooldown (`0x1404823c0`).
pub fn group_times_of(
  tables tables: table_store.Tables,
  row row: spell4.Spell4,
) -> List(Int) {
  let scaled =
    list.any(
      [
        row.spell4_tag_id00,
        row.spell4_tag_id01,
        row.spell4_tag_id02,
        row.spell4_tag_id03,
        row.spell4_tag_id04,
      ],
      fn(tag) { tag == 1 || tag == 2 || tag == 7 },
    )
  [row.spell_cool_down_id00, row.spell_cool_down_id01, row.spell_cool_down_id02]
  |> list.filter(fn(group) { group != 0 })
  |> list.map(fn(group) {
    case spell_cool_down.get(tables:, id: SpellCoolDownId(group)) {
      Ok(found) ->
        case found.cooldown_time, scaled {
          0, True -> row.spell_cool_down
          time, _ -> time
        }
      Error(Nil) -> 0
    }
  })
}

/// How long the spell's global cooldown runs once it is cast: the SpellCoolDown row of
/// `spellCoolDownIdGlobal` when the row's global cooldown kind is one of `kinds`, 0 for any other
/// kind. The spell sweep passes the kind 0 that the client refuses presses during; the item sweep
/// the kinds 0 and 1 that start the cooldown.
pub fn global_time_of(
  tables tables: table_store.Tables,
  row row: spell4.Spell4,
  kinds kinds: List(Int),
) -> Int {
  use <- bool.guard(
    when: !list.contains(kinds, row.global_cooldown_enum)
      || row.spell_cool_down_id_global == 0,
    return: 0,
  )
  spell_cool_down.get(
    tables:,
    id: SpellCoolDownId(row.spell_cool_down_id_global),
  )
  |> result.map(fn(found) { found.cooldown_time })
  |> result.unwrap(0)
}

/// How many slots the bag of the abilities at this level holds: each ability the level has
/// given, the `gated` abilities an AMP unlocks (the sweep does not press them, so `abilities`
/// leaves them out) and the Recall Ability, House and Escape House items.
pub fn bag_slots(
  abilities abilities: List(Expected),
  gated gated: Int,
  level level: Int,
) -> Int {
  list.count(abilities, fn(row) { row.level <= level }) + gated + 3
}

/// How long the bot waits after a press before the next: the longest cast time, channel, threshold
/// and cooldown of the class's raw rows, so no cooldown of the class still runs.
pub fn recovery_ms(abilities abilities: List(Expected)) -> Int {
  list.fold(abilities, 0, fn(longest, row) {
    int.max(
      longest,
      row.cast_time_ms + row.channel_ms + row.threshold_ms + row.cooldown_ms,
    )
  })
}
