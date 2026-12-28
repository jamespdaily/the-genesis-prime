//// The AMP reset's price and refusals (`genesis_prime/character/ability/amp_reset`) against the
//// client's own rule. Expected values come from these places.
//// - `0x1403d16c0`, the cost: the base is `max(1, trunc(powf(level + offset, exponent) * scale /
////   (level - 5)))` in single precision, with scale 0.117692, offset -4.6 and exponent 4.0 from
////   `GameFormula` 1118 and the Single multiplier 1.1 from `GameFormula` 1190 (`table_rows
////   GameFormula 1118 1190`). The vectors below come from a script that rounds to single
////   precision after each operation, in the client's order, and shares no code with the rule:
////   level 10 gives 20, 15 gives 137, 20 gives 441, 30 gives 1959, 50 gives 11111; a Single of
////   power 1 at level 10 gives 22 and of power 3 at level 20 gives 1455.
//// - `0x1403cde70`: the power held, summed as a 16-bit value, for all AMPs or one category's.
//// - `EldanAugmentation` (`table_rows EldanAugmentation 220 221 222 251 252 253 259 262 254 204`):
////   Spellslinger (class 7) 220 to 222 and 251 to 253 are tier 0 of category 1, cost 1 and chained
////   by `eldanAugmentationIdRequired`; 259 and 262 are its tier 1, cost 4; 254 is tier 2, cost 2;
////   204 is tier 0 of category 2, cost 1. Id 977 has no row. Category 99 has no row.
//// - `EldanAugmentationCategory`: tier 1 AMPs need 3 power spent in tier 0 and tier 2 AMPs 11
////   spent in tiers 0 and 1 (the client's Lua tier rule, `AbilityAMPs.lua`).
//// The refusals of a set that is not the active one, a dead player and a player in combat are this project's
//// marked guesses. A Single reset is refused when the list that remains fails the save's check
//// (`amp_spec.check`); for a list that passed it, that is the Lua tier rule's refusal.

import character/ability/limited_action_set_support as limited
import character/character_take_support
import character/world_entry_support
import genesis_prime/character/ability/amp_reset.{type Refusal, type Reset}
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/character.{State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{Ask, ToUnit}
import genesis_prime/character/character_rule
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/data/message/action_set_amps
import genesis_prime/data/message/action_set_switch_request.{
  ActionSetSwitchRequest,
}
import genesis_prime/data/message/amp_reset_request.{AmpResetRequest}
import genesis_prime/data/message/amp_reset_result
import genesis_prime/data/table/eldan_augmentation
import genesis_prime/data/table/id.{
  type EldanAugmentationId, ClassId, EldanAugmentationCategoryId,
  EldanAugmentationId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import genesis_prime/shared/spell/amp_spec
import genesis_prime/unit/message as unit_message
import gleam/int
import gleam/list
import gleam/string
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/fixture_tables
import support/game_connection_support as support
import support/planted_table.{Float}
import tools/owned_test

const spellslinger = 7

fn specs() -> amp_spec.Specs {
  amp_spec.specs(tables: fixture_tables.shared())
}

fn ids(values: List(Int)) -> List(EldanAugmentationId) {
  list.map(values, EldanAugmentationId)
}

fn values(ids: List(EldanAugmentationId)) -> List(Int) {
  list.map(ids, fn(id) { id.value })
}

/// A Spellslinger at the level, alive, out of combat and holding the credits.
fn player(level level: Int, credits credits: Int) -> amp_reset.Player {
  amp_reset.Player(
    level:,
    class_id: ClassId(spellslinger),
    credits:,
    dead: False,
    in_combat: False,
    active_set: 0,
  )
}

const rich = 1_000_000_000

/// A Full reset of set 0.
fn full() -> amp_reset_request.AmpResetRequest {
  AmpResetRequest(action_set_index: 0, reset_type: 0, id: 0)
}

fn section(category: Int) -> amp_reset_request.AmpResetRequest {
  AmpResetRequest(action_set_index: 0, reset_type: 1, id: category)
}

fn single(amp: Int) -> amp_reset_request.AmpResetRequest {
  AmpResetRequest(action_set_index: 0, reset_type: 2, id: amp)
}

/// The rule's answer to a request from a Spellslinger of the level who can pay any price.
fn taken(
  level level: Int,
  request request: amp_reset_request.AmpResetRequest,
  held held: List(Int),
) -> Result(Reset, Refusal) {
  amp_reset.take(
    specs: specs(),
    player: player(level:, credits: rich),
    request:,
    held: ids(held),
  )
}

fn cost_of(
  level level: Int,
  request request: amp_reset_request.AmpResetRequest,
  held held: List(Int),
) -> Int {
  let assert Ok(reset) = taken(level:, request:, held:)
    as "the request is one the client would send"
  reset.cost
}

/// Tier 0 of category 1 (7 power in all with 259), held in two chains and a tier 1 AMP.
const category_1_held = [220, 221, 222, 251, 252, 253, 259]

pub fn the_cost_per_power_point_is_20_at_level_10_test() -> Nil {
  use <- owned_test.run(10_000)
  assert amp_reset.base_cost(specs: specs(), level: 10) == 20
    as "powf(10 - 4.6, 4.0) * 0.117692 / 5 is 20.0 in single precision"
}

pub fn the_cost_per_power_point_is_441_at_level_20_test() -> Nil {
  use <- owned_test.run(10_000)
  let specs = specs()
  assert amp_reset.base_cost(specs:, level: 20) == 441
    as "powf(20 - 4.6, 4.0) * 0.117692 / 15 truncates to 441"
  assert amp_reset.base_cost(specs:, level: 15) == 137
    as "powf(15 - 4.6, 4.0) * 0.117692 / 10 truncates to 137"
  assert amp_reset.base_cost(specs:, level: 30) == 1959
    as "powf(30 - 4.6, 4.0) * 0.117692 / 25 truncates to 1959"
}

pub fn the_cost_per_power_point_is_11111_at_level_50_test() -> Nil {
  use <- owned_test.run(10_000)
  let specs = specs()
  assert amp_reset.base_cost(specs:, level: 50) == 11_111
    as "powf(50 - 4.6, 4.0) * 0.117692 / 45 truncates to 11111"
  assert amp_reset.base_cost(specs:, level: 5) == 1
    as "at level 5 the divisor is 0, the quotient is +infinity, its integer's low word is 0 and the client's base is 1"
  assert amp_reset.base_cost(specs:, level: 1) == 1
    as "below level 5 the unsigned divisor wraps to about 4.29e9, the quotient truncates to 0 and the client's base is 1"
}

pub fn a_full_reset_costs_the_base_times_the_power_of_every_held_amp_test() -> Nil {
  use <- owned_test.run(10_000)
  assert cost_of(level: 20, request: full(), held: [220, 221, 222, 259]) == 3087
    as "7 power at 441 each"
  assert cost_of(level: 20, request: full(), held: [220, 221, 222, 259, 204])
    == 3528
    as "the AMP of another category counts in a Full reset: 8 power at 441 each"
  assert cost_of(level: 10, request: full(), held: [220, 221, 222]) == 60
    as "3 power at 20 each"
  assert cost_of(level: 50, request: full(), held: [
      220,
      221,
      222,
      251,
      252,
      253,
      259,
      262,
      254,
    ])
    == 177_776
    as "16 power at 11111 each"
}

pub fn a_section_reset_counts_only_the_amps_of_that_category_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = [220, 221, 222, 259, 204]
  assert cost_of(level: 20, request: section(1), held:) == 3087
    as "category 1 holds 7 power; 204 of category 2 does not count"
  assert cost_of(level: 20, request: section(2), held:) == 441
    as "category 2 holds the 1 power of 204"
}

pub fn a_single_reset_costs_1_1_times_the_base_times_the_power_of_the_amp_and_its_held_dependants_test() -> Nil {
  use <- owned_test.run(10_000)
  assert cost_of(level: 10, request: single(222), held: [220, 221, 222]) == 22
    as "the end of a chain has no dependant: 20 * 1.1 * 1 truncates to 22 in single precision"
  assert cost_of(level: 20, request: single(220), held: category_1_held) == 1455
    as "220, 221 and 222 are 3 power: 441 * 1.1 * 3 truncates to 1455 in single precision"
  assert cost_of(level: 20, request: single(259), held: category_1_held) == 1940
    as "259 costs 4 power at 441 * 1.1"
}

pub fn a_single_reset_walks_dependants_through_the_chain_and_skips_those_not_held_test() -> Nil {
  use <- owned_test.run(10_000)
  assert cost_of(level: 20, request: single(221), held: [220, 221, 222]) == 970
    as "221 and its dependant 222 are 2 power; 220 is below it and stays"
  assert cost_of(level: 20, request: single(220), held: [220, 221]) == 970
    as "222 is not held and does not count: 220 and 221 are 2 power"
  assert cost_of(level: 20, request: single(220), held: [220, 222]) == 970
    as "the walk goes through 221 though it is not held, and 222 counts: 2 power"
  assert cost_of(level: 20, request: single(220), held: [220]) == 485
    as "no dependant held: 1 power at 441 * 1.1"
}

pub fn a_reset_costing_nothing_is_refused_and_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  assert taken(level: 20, request: full(), held: [])
    == Error(amp_reset.FreeReset)
    as "a Full reset of an empty list costs nothing: the client edits its own picks and sends nothing"
  assert taken(level: 20, request: section(2), held: [220, 221, 222])
    == Error(amp_reset.FreeReset)
    as "a Section with no held AMP in it costs nothing"
}

pub fn a_reset_of_a_category_with_no_row_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  assert taken(level: 20, request: section(99), held: [220, 221, 222])
    == Error(amp_reset.NoCategoryRow(EldanAugmentationCategoryId(99)))
    as "the client sends no Section reset of a category it has no row for"
  assert taken(level: 20, request: section(0), held: [220, 221, 222])
    == Error(amp_reset.NoCategoryRow(EldanAugmentationCategoryId(0)))
    as "category 0 has no row either"
}

pub fn a_single_reset_of_an_amp_with_no_row_or_not_held_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  assert taken(level: 20, request: single(977), held: [220, 221, 222])
    == Error(amp_reset.NoAmpRow(EldanAugmentationId(977)))
    as "977 has no EldanAugmentation row"
  assert taken(level: 20, request: single(204), held: [220, 221, 222])
    == Error(amp_reset.NotHeld(EldanAugmentationId(204)))
    as "204 has a row and is not held"
  assert taken(level: 20, request: single(221), held: [220, 222])
    == Error(amp_reset.NotHeld(EldanAugmentationId(221)))
    as "an AMP not held is refused though one that depends on it is held"
}

pub fn a_reset_type_above_2_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each([3, 4, 7], fn(reset_type) {
    let request = AmpResetRequest(action_set_index: 0, reset_type:, id: 220)
    assert taken(level: 20, request:, held: [220, 221, 222])
      == Error(amp_reset.UnknownType(reset_type))
      as {
        "type " <> int.to_string(reset_type) <> " is none of the client's three"
      }
  })
}

pub fn a_reset_of_a_set_that_is_not_active_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  // The set the player plays, and the sets a reset may not name then.
  list.each([#(0, [1, 2, 3, 7]), #(1, [0, 2, 3, 7])], fn(row) {
    let #(active, others) = row
    let player =
      amp_reset.Player(..player(level: 20, credits: rich), active_set: active)
    let asked = fn(set) {
      amp_reset.take(
        specs: specs(),
        player:,
        request: AmpResetRequest(action_set_index: set, reset_type: 0, id: 0),
        held: ids([220, 221, 222]),
      )
    }
    list.each(others, fn(set) {
      assert asked(set) == Error(amp_reset.OtherSet(set))
        as {
          "set "
          <> int.to_string(set)
          <> " is not active while "
          <> int.to_string(active)
          <> " is"
        }
    })
    let assert Ok(_) = asked(active) as "the active set is reset"
  })
}

pub fn a_reset_by_a_dead_player_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let dead = amp_reset.Player(..player(level: 20, credits: rich), dead: True)
  assert amp_reset.take(
      specs: specs(),
      player: dead,
      request: full(),
      held: ids([220, 221, 222]),
    )
    == Error(amp_reset.Dead)
    as "the client's reset button needs the player alive"
}

pub fn a_reset_in_combat_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let fighting =
    amp_reset.Player(..player(level: 20, credits: rich), in_combat: True)
  assert amp_reset.take(
      specs: specs(),
      player: fighting,
      request: full(),
      held: ids([220, 221, 222]),
    )
    == Error(amp_reset.InCombat)
    as "the client sends no reset in combat"
}

pub fn a_reset_costing_more_than_the_credits_held_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  assert amp_reset.take(
      specs: specs(),
      player: player(level: 20, credits: 3086),
      request: full(),
      held: ids([220, 221, 222, 259]),
    )
    == Error(amp_reset.NotEnoughCredits(cost: 3087, credits: 3086))
    as "one credit short of 7 power at 441"
}

pub fn a_reset_costing_exactly_the_credits_held_leaves_none_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(reset) =
    amp_reset.take(
      specs: specs(),
      player: player(level: 20, credits: 3087),
      request: full(),
      held: ids([220, 221, 222, 259]),
    )
    as "credits equal to the cost pay it"
  assert reset.cost == 3087
    as "the whole 3087 credits are spent and none is left"
}

/// Level 50 holds category 1's tiers 0 and 1 (6 power in tier 0, 4 and 4 in tier 1) and a tier 2
/// AMP: tier 2 needs 11 spent in tiers 0 and 1, which the 14 spent give; resetting a tier 1 AMP
/// leaves 10.
const tier_2_held = [220, 221, 222, 251, 252, 253, 259, 262, 254]

pub fn a_single_reset_that_leaves_tier_2_or_3_without_its_power_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let category = EldanAugmentationCategoryId(1)
  let locked = fn(tier, spent, needed) {
    Error(
      amp_reset.LeavesListRefused(refusal: amp_spec.LockedCategoryTier(
        category:,
        tier:,
        spent:,
        needed:,
      )),
    )
  }
  assert taken(level: 50, request: single(259), held: tier_2_held)
    == locked(2, 10, 11)
    as "259 leaves 6 + 4 = 10 power below tier 2's 11"
  assert taken(level: 50, request: single(262), held: tier_2_held)
    == locked(2, 10, 11)
    as "262 leaves 10 as well"
  assert taken(level: 20, request: single(220), held: [220, 221, 222, 259])
    == locked(1, 0, 3)
    as "220 with its dependants leaves 259 with no tier 0 power at all"
}

pub fn a_single_reset_in_the_top_tier_is_allowed_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(reset) =
    taken(level: 50, request: single(254), held: tier_2_held)
    as "tier 2 is the top tier: nothing rests on it"
  assert values(reset.removed) == [254]
  let assert Ok(reset) =
    taken(level: 20, request: single(259), held: category_1_held)
    as "259 is the top tier of this list: nothing rests on it"
  assert values(reset.removed) == [259]
  let assert Ok(reset) =
    taken(level: 20, request: single(220), held: category_1_held)
    as "the other chain still holds the 3 power tier 1 needs"
  assert values(reset.removed) == [220, 221, 222]
}

pub fn a_full_or_section_reset_is_never_blocked_by_a_tier_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(reset) = taken(level: 50, request: full(), held: tier_2_held)
    as "a Full reset removes every tier together"
  assert values(reset.removed) == tier_2_held
  assert reset.cost == 177_776 as "16 power at 11111 each"
  let assert Ok(reset) =
    taken(level: 50, request: section(1), held: tier_2_held)
    as "a Section reset removes the whole category"
  assert values(reset.removed) == tier_2_held
  let assert Ok(reset) =
    taken(level: 20, request: section(1), held: [220, 221, 222, 259])
    as "a Section reset needs no tier check even where a Single of 220 is refused"
  assert values(reset.removed) == [220, 221, 222, 259]
  assert reset.remaining == []
}

pub fn a_full_reset_leaves_the_set_empty_and_the_bars_and_tiers_unchanged_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = [220, 221, 222, 259, 204]
  let assert Ok(reset) = taken(level: 20, request: full(), held:)
  assert values(reset.removed) == held
    as "every held AMP is removed, in the order held"
  assert reset.remaining == [] as "the set is empty"
  assert list.map(amp_reset.answer(reset), fn(frame) { frame.message_id })
    == [0x0152, 0x01A3]
    as "the answer is the reset's result and the list that remains: no bar, tier or point frame"
}

pub fn a_section_and_a_single_reset_remove_exactly_the_costed_amps_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = [220, 221, 222, 259, 204]
  let assert Ok(reset) = taken(level: 20, request: section(1), held:)
  assert values(reset.removed) == [220, 221, 222, 259]
    as "category 1's held AMPs are the ones the 3087 pays for"
  assert values(reset.remaining) == [204]
  assert reset.cost == 3087
  let assert Ok(reset) =
    taken(level: 20, request: single(220), held: category_1_held)
  assert values(reset.removed) == [220, 221, 222]
    as "220 and its dependants are the 3 power the 1455 pays for"
  assert values(reset.remaining) == [251, 252, 253, 259]
  assert reset.cost == 1455
}

pub fn a_reset_answers_a_0x0152_naming_set_0_then_the_0x01a3_list_that_remains_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(reset) =
    taken(level: 20, request: single(220), held: category_1_held)
  let assert [result_frame, list_frame] = amp_reset.answer(reset)
    as "the answer is two frames"
  assert result_frame.message_id == amp_reset_result.message_id
  assert amp_reset_result.decode(result_frame.body)
    == Ok(amp_reset_result.AmpResetResult(set_indices: [0], results: [1]))
    as "set 0 with the result Ok, which empties set 0's list on the client"
  assert list_frame.message_id == action_set_amps.message_id
  assert amp_list_of(list_frame) == #(0, [251, 252, 253, 259])
    as "the 0x01A3 refills set 0 with the AMPs that remain, after the 0x0152 emptied it"
}

fn amp_list_of(frame: Frame) -> #(Int, List(Int)) {
  let assert Ok(message) = action_set_amps.decode(frame.body)
  #(message.action_set_index, message.amp_ids)
}

pub fn game_formula_1118_and_1190_hold_the_constants_the_cost_reads_test() -> Nil {
  use <- owned_test.run(10_000)
  // `table_rows GameFormula 1118 1190`: datafloat0 0x3df10881, datafloat01 0xc0933333,
  // datafloat02 0x40800000 and 0x3f8ccccd, each widened from single precision.
  let formulas = amp_spec.reset_formulas(specs: specs())
  assert formulas.scale == 0.1176920011639595
    as "GameFormula 1118 datafloat0 is 0.117692 as a single"
  assert formulas.offset == -4.599999904632568
    as "GameFormula 1118 datafloat01 is -4.6 as a single"
  assert formulas.exponent == 4.0 as "GameFormula 1118 datafloat02 is 4.0"
  assert formulas.single == 1.100000023841858
    as "GameFormula 1190 datafloat0 is 1.1 as a single"
  // The constants are read from the rows, not kept in the code.
  use tables <- fixture_tables.changed(table: "GameFormula", id: 1190, with: [
    #("datafloat0", Float(2.0)),
  ])
  assert { amp_spec.reset_formulas(specs: amp_spec.specs(tables:)) }.single
    == 2.0
    as "the Single multiplier follows GameFormula 1190's row"
  // A load with no row for either formula fails and names it.
  list.each([1118, 1190], fn(row) {
    let assert Ok(rows) =
      fixture_tables.remove(
        rows: fixture_tables.rows(),
        table: "GameFormula",
        id: row,
      )
    let assert Error(error) = fixture_tables.load(rows:)
      as "a load with no row of the reset's price fails"
    assert string.contains(
      table_store.describe(error),
      "GameFormula " <> int.to_string(row),
    )
      as "the load names the missing row"
  })
}

/// The client's dependants walk reads a map built by `0x1404d0300`, keyed by the class and by
/// `eldanAugmentationIdRequired`, which leaves out a row whose class is 0 or above 22, whose
/// category has no row or whose tier is 3 or more. The server's walk follows `required` through
/// any row, so the two agree only where every row of a playable class that requires another AMP
/// is in the map and so is the AMP it requires. A row of class 0 is never held by a player
/// (the check refuses an AMP of another class), so it matters only as a link in a chain, and a
/// playable row that requires one fails the same-class test.
pub fn every_amp_of_a_playable_class_requires_an_amp_the_clients_dependants_map_holds_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let specs = amp_spec.specs(tables:)
  let rows = eldan_augmentation.all(tables)
  assert rows != [] as "the fixture holds the AMP rows"
  let playable = [1, 2, 3, 4, 5, 7]
  let in_map = fn(row: eldan_augmentation.EldanAugmentation) {
    row.class_id >= 1
    && row.class_id <= 22
    && amp_spec.has_category(
      specs:,
      category: eldan_augmentation.eldan_augmentation_category_id(row),
    )
    && row.category_tier < 3
  }
  let required_rows =
    list.filter(rows, fn(row) {
      list.contains(playable, row.class_id)
      && row.eldan_augmentation_id_required != 0
    })
  assert required_rows != [] as "some playable AMP requires another"
  list.each(required_rows, fn(row) {
    let name = "the AMP " <> int.to_string(row.id)
    assert in_map(row)
      as { name <> " is left out of the client's dependants map" }
    let assert Ok(parent) =
      eldan_augmentation.get(
        tables:,
        id: eldan_augmentation.eldan_augmentation_id_required(row),
      )
      as { name <> " requires an AMP with a row" }
    assert parent.class_id == row.class_id
      as {
        name
        <> " requires one of another class, which the dependants walk per class would miss"
      }
    assert in_map(parent)
      as {
        name
        <> " requires an AMP the client's dependants map leaves out, so the walk would stop there"
      }
  })
}

pub fn a_reset_after_a_switch_removes_the_active_sets_amps_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(entered, rules) =
    driver.a_character_of(class_id: spellslinger, level: 50)
  let #(held, _) =
    limited_action_set.with_opened(
      saved: limited.saved_with_amps(
        tables: character_tables.shared(),
        class_id: spellslinger,
        level: 50,
        amps: [#(0, 204), #(1, 220), #(1, 221)],
      ),
      sets: [1],
    )
  let start =
    State(
      ..entered.character,
      action_sets: held,
      currencies: currency.with_amount(
        currencies: entered.character.currencies,
        currency_type_id: currency.credits_type,
        total: 50_000,
      ),
    )
  let #(switched, _) =
    character_rule.step(
      state: start,
      rules:,
      now: world_entry_support.now(),
      message: character_take_support.forwarded(
        intent: intent_character.ActionSetSwitched(
          request: ActionSetSwitchRequest(action_set_index: 1),
        ),
        facts: facts_support.none(),
      ),
    )
  // A Single reset of 221, the end of its chain: 1 power at 11111 * 1.1 is 12222 credits.
  let #(asking, outs) =
    character_rule.step(
      state: switched,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Forwarded(
        seq: 2,
        intent: intent_character.AmpReset(request: AmpResetRequest(
          action_set_index: 1,
          reset_type: 2,
          id: 221,
        )),
        facts: facts_support.none(),
      ),
    )
  let assert [
    Ask(
      request: store.Items(store.ResetAmps(
        place_save:,
        credits_after: 37_778,
        ..,
      )),
      ..,
    ),
  ] = outs
    as "the reset of the active set is one ask of the store"
  assert place_save.action_sets.active == 1
  assert place_save.action_sets.amps
    == [limited.amp_row(#(0, 204)), limited.amp_row(#(1, 220))]
    as "221 leaves set 1 and set 0 stays as it was"
  let #(_, outs) =
    driver.steps(state: asking, rules:, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(
          answer: store.ForItems(answer: store.CurrencySet(amount: 37_778)),
        ),
      ),
    ])
  let assert [frames] =
    list.filter_map(outs, fn(out) {
      case out {
        ToUnit(unit_message.Copy(before:, ..)) -> Ok(before)
        _ -> Error(Nil)
      }
    })
    as "one copy of the bars, with the reset's answer"
  let assert [result] =
    support.decoded(
      frames,
      amp_reset_result.message_id,
      amp_reset_result.decode,
    )
  assert result.set_indices == [1]
  assert limited.amp_lists_in(frames:) == [#(1, [220])]
}
