//// The whole-table rule: a test tagged `real_tables` runs in the check's real-tables part on
//// every pull request, so it reads the few rows its rule needs from the fixture
//// (`fixture_tables`), not a whole client table.
////
//// ```
//// test tagged real_tables ──► calls client_tables.shared, every_table or
////   (or a helper it calls)     with_content_tables
////                                │
////        ┌───────────────────────┼──────────────────────────┐
////        ▼                       ▼                          ▼
////   after `whole_data.sweep`   a test on the named list   a breach, at the call
////   (the nightly run)          (`named_data_checks`)
//// ```
////
//// A test without the tag runs in the gleam-test shards, where the client's tables are not
//// installed, so it is held to the same rule: a load is a breach there too unless the test is
//// on the counted list of older untagged loads (`older_untagged_loads`), which can only shrink.
//// An untagged test that calls the guard `client_tables.present` skips there and is not a load.
////
//// A load is allowed in a test of the named list, which holds data checks that run under 2 s
//// and each says why the real table is the thing checked, and in a test after its own
//// `whole_data.sweep(...)` call, which the world-data nightly runs and a pull request skips.
//// A listed test with no load left is a breach, so the list cannot go stale.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import code_rule/table_load_rule
import glance
import gleam/dict
import gleam/int
import gleam/list
import gleam/set
import gleam/string

/// A test that may load a whole table, with the reason.
pub type NamedCheck {
  NamedCheck(path: String, test_name: String, reason: String)
}

const tag = "real_tables"

const loader_module = "support/client_tables"

/// The loads of a whole table. A tagged test is also held to `client_tables.present`, the guard
/// of a test that needs the client's tables, which a test whose helper (in a support module)
/// loads them also writes.
const hard_loaders = ["shared", "every_table", "with_content_tables"]

const sweep_module = "support/whole_data"

/// The tests that check the data itself and stay in the real-tables part, each with its reason:
/// the sweeps of the issue's named list, or a check that runs in under 2 s over the loaded tables.
pub fn named_data_checks() -> List(NamedCheck) {
  [
    NamedCheck(
      path: "test/priv/places_test.gleam",
      test_name: "every_place_loads_over_the_clients_tables_test",
      reason: "runs the server's content load over every place's rows against the client's tables, so a new place needs no fixture rows (checks the places)",
    ),
    NamedCheck(
      path: "test/priv/places_test.gleam",
      test_name: "every_place_goes_from_its_first_goal_to_its_end_test",
      reason: "walks every place's event over the client's rows of it, so a new place needs no fixture rows (checks the places)",
    ),
    NamedCheck(
      path: "test/priv/places_test.gleam",
      test_name: "every_door_of_a_place_has_a_rule_that_can_open_it_test",
      reason: "holds every place's doors against its event's rules and steps, so a new place needs no fixture rows (checks the places)",
    ),
    NamedCheck(
      path: "test/priv/zone_places_test.gleam",
      test_name: "every_step_of_a_zone_has_the_units_its_count_needs_test",
      reason: "holds every zone's stands against every objective of its quests, so a new zone needs no fixture rows (checks the places)",
    ),
    NamedCheck(
      path: "test/priv/zone_places_test.gleam",
      test_name: "no_giver_or_receiver_of_a_zone_can_be_attacked_by_its_quests_side_test",
      reason: "reads the quests every stand of every zone gives or receives, so a new zone needs no fixture rows (checks the places)",
    ),
    NamedCheck(
      path: "test/priv/zone_places_test.gleam",
      test_name: "no_player_sees_two_units_of_one_name_at_one_place_test",
      reason: "holds the names of every unit of every zone's world apart, so a new zone needs no fixture rows (checks the places)",
    ),
    NamedCheck(
      path: "test/priv/zone_places_test.gleam",
      test_name: "every_stand_of_a_zone_has_an_area_of_that_zone_test",
      reason: "holds the area of every stand of every zone against the WorldZone tree, so a new zone needs no fixture rows (checks the places)",
    ),
    NamedCheck(
      path: "test/platform/guilds/guild_change_test.gleam",
      test_name: "guild_kind_rights_are_the_rows_of_its_type_test",
      reason: "reads the GuildPermission rows (30) against the rights of each guild type the server has; the server loads no such table, so no fixture can hold its rows (under 2 s over the loaded tables)",
    ),
    NamedCheck(
      path: "test/bots/spell_sweep/plan_test.gleam",
      test_name: "every_swept_ability_is_planned_or_listed_unplanned_with_its_sentence_test",
      reason: "reads the plan of every ability of the six classes and the list of what the plans leave out (checks the plans)",
    ),
    NamedCheck(
      path: "test/bots/spell_sweep/plan_test.gleam",
      test_name: "every_tier_two_to_nine_row_of_a_swept_ability_is_planned_or_listed_unplanned_test",
      reason: "reads every tier 2 to 9 row of every ability of the six classes against the tier plans (checks the plans)",
    ),
    NamedCheck(
      path: "test/character/item/giving_test.gleam",
      test_name: "what_may_be_given_away_matches_the_clients_test_for_every_item_row_test",
      reason: "reads what every Item2 row gives of its binding against what may be given away (checks the table)",
    ),
    NamedCheck(
      path: "test/character/character_account_inventory_table_test.gleam",
      test_name: "every_account_item_row_is_taken_or_listed_as_a_gap_test",
      reason: "reads every AccountItem row against what a take of it does, and counts the taken and the refused ones (checks the table)",
    ),
    NamedCheck(
      path: "test/character/ability/limited_action_set_test.gleam",
      test_name: "every_ability_the_book_offers_has_tier_data_for_every_class_and_faction_at_level_50_test",
      reason: "reads the tier data of every ability the book offers to each class and faction at level 50 (checks the tables)",
    ),
    NamedCheck(
      path: "test/character/ability/limited_action_set_test.gleam",
      test_name: "every_ability_the_book_offers_the_bar_is_a_class_ability_of_its_own_class_test",
      reason: "reads every ability the book offers each class and faction and checks its class (checks the tables)",
    ),
    NamedCheck(
      path: "test/character/ability/limited_action_set_test.gleam",
      test_name: "every_classs_entry_bar_fits_the_slots_open_at_level_1_and_is_accepted_at_every_level_test",
      reason: "reads every class's entry bar against the slots of every level (checks the tables)",
    ),
    NamedCheck(
      path: "test/character/ability/limited_action_set_test.gleam",
      test_name: "the_slots_open_at_the_levels_the_client_tables_give_test",
      reason: "reads every table the unlock rows use, at each level 1 to 50 (checks the tables)",
    ),
    NamedCheck(
      path: "test/character/tradeskill/talents_test.gleam",
      test_name: "every_talent_point_row_belongs_to_one_tradeskill_test",
      reason: "puts each TradeskillAchievementReward row that gives a talent point under one tradeskill's achievement category, and counts the rows and each tradeskill's points (checks the tables)",
    ),
    NamedCheck(
      path: "test/character/item/equip_digit_test.gleam",
      test_name: "a_slotted_row_with_no_slot_flags_has_digit_0_test",
      reason: "counts the Item2 rows that are slotted and carry no slot flags (55) over the whole table",
    ),
    NamedCheck(
      path: "test/character/item/equip_digit_test.gleam",
      test_name: "a_proxy_row_has_digit_0_test",
      reason: "counts every deprecated Item2 row (13,086) over the whole table",
    ),
    NamedCheck(
      path: "test/character/item/equip_sweep_test.gleam",
      test_name: "the_sweep_counts_every_cell_it_does_not_judge_and_names_why_test",
      reason: "counts the cells of the sweep over every Item2 row that it does not judge",
    ),
    NamedCheck(
      path: "test/character/item/equip_sweep_test.gleam",
      test_name: "a_row_with_a_race_or_class_mask_is_refused_to_a_player_outside_it_test",
      reason: "reads the class and race masks of every slotted Item2 row",
    ),
    NamedCheck(
      path: "test/character/item/equip_sweep_test.gleam",
      test_name: "every_bag_row_goes_only_to_a_bag_slot_and_no_other_item_does_test",
      reason: "reads every Item2 row for the 142 bags",
    ),
    NamedCheck(
      path: "test/character/item/equip_sweep_test.gleam",
      test_name: "every_proxy_row_is_refused_a_slot_and_is_not_equippable_test",
      reason: "reads every deprecated Item2 row (13,086)",
    ),
    NamedCheck(
      path: "test/character/item/equip_sweep_test.gleam",
      test_name: "every_slotted_item_agrees_with_the_clients_requirement_rule_for_every_profile_test",
      reason: "checks every slotted Item2 row against the requirement rule for every profile",
    ),
    NamedCheck(
      path: "test/character/item/equip_sweep_test.gleam",
      test_name: "every_item_row_agrees_with_the_clients_slot_rule_at_every_destination_test",
      reason: "checks every Item2 row against the slot rule at every destination",
    ),
    NamedCheck(
      path: "test/character/quest/quest_start_item_test.gleam",
      test_name: "every_quest_start_item_in_the_real_tables_agrees_with_the_clients_faction_rule_test",
      reason: "checks every quest-start item of the tables against the faction rule",
    ),
    NamedCheck(
      path: "test/character/quest/quest_turn_in_reward_test.gleam",
      test_name: "reward_rows_hold_no_stand_in_test",
      reason: "reads every quest reward row for a deprecated item",
    ),
    NamedCheck(
      path: "test/character/world_entry_loadout_test.gleam",
      test_name: "starting_gear_holds_no_stand_in_test",
      reason: "reads every novice starting-gear row for a deprecated item",
    ),
    NamedCheck(
      path: "test/data/table/table_cache_test.gleam",
      test_name: "a_saved_table_cache_loads_the_same_tables_as_the_client_files_test",
      reason: "compares every table loaded from the saved cache with the client's files; the cache is what it tests",
    ),
    NamedCheck(
      path: "test/shared/column_reading_tables_test.gleam",
      test_name: "every_stat_modifier_row_of_the_real_tables_reads_or_names_an_open_question_and_the_refusal_names_the_first_kind_test",
      reason: "reads every stat-modifier row of the tables",
    ),
    NamedCheck(
      path: "test/shared/combat/cast_player_change_test.gleam",
      test_name: "the_rows_a_node_lists_on_a_player_a_press_names_are_the_changes_the_ledger_is_told_test",
      reason: "reads every row that a planned player press lists (checks the plans)",
    ),
    NamedCheck(
      path: "test/shared/creature/boss_ability_test.gleam",
      test_name: "every_committed_boss_ability_loads_on_its_boss_test",
      reason: "the committed kits are checked over the tables the server's load reads, with each boss started as a spawn (1.1 s measured on a loaded laptop)",
    ),
    NamedCheck(
      path: "test/shared/creature/creature_attack_guess_tables_test.gleam",
      test_name: "the_word_agrees_with_the_look_share_for_every_creature_both_reach_test",
      reason: "reads every creature row of the tables the guess goes to (Creature2, Spell4 and the kill table: under 2 s measured)",
    ),
    NamedCheck(
      path: "test/shared/creature/creature_attack_guess_tables_test.gleam",
      test_name: "a_species_word_creature_with_a_spawn_is_of_the_family_race_test",
      reason: "reads every creature row of the tables the guess goes to (Creature2, Spell4 and the kill table: under 2 s measured)",
    ),
    NamedCheck(
      path: "test/shared/creature/creature_attack_guess_tables_test.gleam",
      test_name: "every_species_and_turret_spell_loads_and_is_worth_something_at_its_creatures_difficulties_test",
      reason: "reads every creature row of the tables the guess goes to (Creature2, Spell4 and the kill table: under 2 s measured)",
    ),
    NamedCheck(
      path: "test/shared/creature/creature_attack_guess_tables_test.gleam",
      test_name: "the_11_attackable_species_word_creatures_are_guessed_their_family_spells_test",
      reason: "reads every creature row of the tables the guess goes to (Creature2, Spell4 and the kill table: under 2 s measured)",
    ),
    NamedCheck(
      path: "test/shared/creature/creature_attack_guess_tables_test.gleam",
      test_name: "the_creatures_of_spells_22659_and_22660_keep_their_rows_test",
      reason: "reads every creature row of the tables the guess goes to (Creature2, Spell4 and the kill table: under 2 s measured)",
    ),
    NamedCheck(
      path: "test/shared/creature/creature_attack_guess_tables_test.gleam",
      test_name: "the_five_creatures_of_spell_7504_are_guessed_2764_from_their_rifles_test",
      reason: "reads every creature row of the tables the guess goes to (Creature2, Spell4 and the kill table: under 2 s measured)",
    ),
    NamedCheck(
      path: "test/shared/creature/creature_attack_guess_tables_test.gleam",
      test_name: "no_guess_the_real_tables_give_is_worth_nothing_test",
      reason: "reads every creature row of the tables the guess goes to (Creature2, Spell4 and the kill table: under 2 s measured)",
    ),
    NamedCheck(
      path: "test/shared/creature/creature_attack_guess_tables_test.gleam",
      test_name: "the_kill_table_does_not_change_the_other_ten_test",
      reason: "reads every creature row of the tables the guess goes to (Creature2, Spell4 and the kill table: under 2 s measured)",
    ),
    NamedCheck(
      path: "test/shared/creature/creature_attack_guess_tables_test.gleam",
      test_name: "kill_named_reads_the_kill_table_pane_test",
      reason: "reads every creature row of the tables the guess goes to (Creature2, Spell4 and the kill table: under 2 s measured)",
    ),
    NamedCheck(
      path: "test/shared/creature/creature_attack_guess_tables_test.gleam",
      test_name: "no_creature_of_the_no_strike_class_fights_on_sight_over_the_clients_tables_test",
      reason: "reads every creature row of the tables the guess goes to (Creature2, Spell4 and the kill table: under 2 s measured)",
    ),
    NamedCheck(
      path: "test/shared/creature/creature_attack_guess_tables_test.gleam",
      test_name: "every_guess_the_tables_give_loads_for_the_creatures_it_goes_to_test",
      reason: "reads every creature row of the tables the guess goes to (Creature2, Spell4 and the kill table: under 2 s measured)",
    ),
    NamedCheck(
      path: "test/shared/creature/creature_attack_guess_tables_test.gleam",
      test_name: "each_weapon_folder_a_creature_holds_is_a_family_or_a_listed_gap_test",
      reason: "reads every creature row of the tables the guess goes to (Creature2, Spell4 and the kill table: under 2 s measured)",
    ),
    NamedCheck(
      path: "test/shared/creature/creature_attack_guess_tables_test.gleam",
      test_name: "each_family_spell_is_a_client_spell_whose_text_names_its_family_test",
      reason: "reads every creature row of the tables the guess goes to (Creature2, Spell4 and the kill table: under 2 s measured)",
    ),
    NamedCheck(
      path: "test/shared/creature/spawn_test.gleam",
      test_name: "over_the_clients_tables_only_twenty_creatures_change_and_each_is_hostile_and_attackable_to_both_test",
      reason: "reads every Creature2 row (56,369) and counts those it names (about 0.2 s over the loaded table)",
    ),
    NamedCheck(
      path: "test/shared/creature/spawn_test.gleam",
      test_name: "only_a_creature_the_client_draws_dead_and_no_kill_objective_names_stays_out_of_fights_test",
      reason: "reads every Creature2 row (56,369) and counts those it names (about 0.2 s over the loaded table)",
    ),
    NamedCheck(
      path: "test/shared/creature/spawn_test.gleam",
      test_name: "a_bit_0_creature_the_retail_record_gives_a_row_fights_with_it_and_without_it_only_if_a_kill_objective_names_it_test",
      reason: "reads every Creature2 row (56,369) and counts those it names (about 0.2 s over the loaded table)",
    ),
    NamedCheck(
      path: "test/shared/creature/spawn_test.gleam",
      test_name: "every_creature2_row_that_gives_or_receives_a_quest_with_no_kind_row_or_kill_objective_stays_out_of_fights_test",
      reason: "reads every Creature2 row (56,369) and counts those it names (about 0.2 s over the loaded table)",
    ),
    NamedCheck(
      path: "test/shared/creature/spawn_test.gleam",
      test_name: "the_ui_flags_0x4000_sweep_covers_4221_creature2_rows_test",
      reason: "reads every Creature2 row (56,369) and counts those it names (about 0.2 s over the loaded table)",
    ),
    NamedCheck(
      path: "test/shared/creature/spawn_test.gleam",
      test_name: "every_creature2_row_with_flags_bit_0_and_no_kind_row_or_kill_objective_stays_out_of_fights_test",
      reason: "reads every Creature2 row (56,369) and counts those it names (about 0.2 s over the loaded table)",
    ),
    NamedCheck(
      path: "test/shared/spell/held_tier_test.gleam",
      test_name: "a_held_tier_plan_keeps_the_abilitys_base_and_its_tiers_own_spell4_id_for_every_tier_test",
      reason: "checks every tier of every held ability's plan",
    ),
    NamedCheck(
      path: "test/shared/spell/lasts_test.gleam",
      test_name: "no_spell_effect_row_both_lasts_until_removed_and_names_a_duration_test",
      reason: "reads every Spell4Effects row",
    ),
    NamedCheck(
      path: "test/shared/spell/prerequisite_type_tables_test.gleam",
      test_name: "no_refusal_names_type_44_except_for_a_gate_whose_tree_reads_a_set_or_unit_race_or_whose_struck_unit_needs_a_faction_test",
      reason: "reads every Prerequisite and Spell4Effects row for the gate types the plan refuses (checks the tables)",
    ),
    NamedCheck(
      path: "test/shared/spell/prerequisite_type_tables_test.gleam",
      test_name: "a_creature_a_type_44_group_lists_passes_comparison_1_and_creature_0_never_does_test",
      reason: "reads every Prerequisite and Spell4Effects row for the gate types the plan refuses (checks the tables)",
    ),
    NamedCheck(
      path: "test/shared/spell/prerequisite_type_tables_test.gleam",
      test_name: "every_prerequisite_that_holds_or_nests_type_44_loads_and_stays_unread_only_where_its_tree_reads_a_set_or_unit_race_test",
      reason: "reads every Prerequisite and Spell4Effects row for the gate types the plan refuses (checks the tables)",
    ),
    NamedCheck(
      path: "test/shared/spell/prerequisite_type_tables_test.gleam",
      test_name: "every_gate_on_a_stub_type_or_295_decodes_to_a_condition_its_row_names_test",
      reason: "reads every Prerequisite and Spell4Effects row for the gate types the plan refuses (checks the tables)",
    ),
    NamedCheck(
      path: "test/shared/spell/prerequisite_type_tables_test.gleam",
      test_name: "no_refusal_of_a_spell_row_names_a_stub_type_or_295_test",
      reason: "reads every Prerequisite and Spell4Effects row for the gate types the plan refuses (checks the tables)",
    ),
    NamedCheck(
      path: "test/shared/spell/prerequisite_type_tables_test.gleam",
      test_name: "every_true_level_condition_in_the_table_is_read_test",
      reason: "reads every Prerequisite row for its 220 conditions of type 177 and decides the 138 rows of one condition at six true levels (checks the tables, 1 s)",
    ),
    NamedCheck(
      path: "test/shared/spell/prerequisite_type_tables_test.gleam",
      test_name: "the_numbers_no_record_explains_hold_no_prerequisite_type_row_test",
      reason: "reads every Prerequisite and Spell4Effects row for the gate types the plan refuses (checks the tables)",
    ),
    NamedCheck(
      path: "test/shared/spell/prerequisite_type_tables_test.gleam",
      test_name: "every_type_behind_a_refused_gate_is_a_prerequisite_type_row_test",
      reason: "reads every Prerequisite and Spell4Effects row for the gate types the plan refuses (checks the tables)",
    ),
    NamedCheck(
      path: "test/shared/spell/prerequisite_type_tables_test.gleam",
      test_name: "every_refused_target_row_type_has_a_type_record_test",
      reason: "reads every Prerequisite and Spell4Effects row for the gate types the plan refuses (checks the tables)",
    ),
    NamedCheck(
      path: "test/shared/spell/prerequisite_type_tables_test.gleam",
      test_name: "every_refused_apply_row_names_a_recorded_question_test",
      reason: "reads every Prerequisite and Spell4Effects row for the gate types the plan refuses (checks the tables)",
    ),
    NamedCheck(
      path: "test/shared/spell/prerequisite_type_tables_test.gleam",
      test_name: "the_refused_rows_of_types_15_59_129_are_the_rows_the_ledger_cannot_settle_test",
      reason: "reads every Prerequisite and Spell4Effects row for the gate types the plan refuses (checks the tables)",
    ),
    NamedCheck(
      path: "test/shared/spell/prerequisite_type_tables_test.gleam",
      test_name: "every_remaining_refusal_names_a_gap_in_the_gap_list_test",
      reason: "reads every Prerequisite and Spell4Effects row for the gate types the plan refuses (checks the tables)",
    ),
    NamedCheck(
      path: "test/shared/spell/prerequisite_type_tables_test.gleam",
      test_name: "no_row_with_a_settled_type_is_refused_for_that_type_alone_test",
      reason: "reads every Prerequisite and Spell4Effects row for the gate types the plan refuses (checks the tables)",
    ),
    NamedCheck(
      path: "test/shared/spell/prerequisite_type_tables_test.gleam",
      test_name: "every_type_15_59_129_gate_that_names_a_spell_names_a_row_of_spell4_test",
      reason: "reads every Prerequisite and Spell4Effects row for the gate types the plan refuses (checks the tables)",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "every_spell_a_tier_plan_starts_has_an_area_entry_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "blade_dance_strikes_its_five_damage_rows_together_at_each_of_its_five_pulses_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "a_spell_that_holds_a_proxy_naming_its_spell_in_data_bits01_beside_a_random_row_or_a_hit_on_the_target_is_planned_and_an_ally_one_is_refused_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "the_clients_rows_hold_collapse_by_furthest_and_the_friendly_heals_and_ally_proxies_by_health_select_and_no_other_spell_ordered_by_health_does_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "the_targeted_spells_of_the_planned_trees_select_no_area_and_the_two_children_with_an_area_of_their_own_start_on_an_ally_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "a_throw_only_spell_aimed_at_the_target_strikes_the_primary_target_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "a_periodic_damage_row_strikes_with_its_schedule_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "crushs_knockdown_aimed_at_both_selects_the_area_and_strikes_the_primary_target_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "gates_stun_and_staggers_stun_select_their_area_and_strike_though_they_carry_no_damage_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "each_kit_crowd_control_row_decodes_as_a_stun_or_a_knockdown_with_its_time_and_aim_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "every_threshold_stage_spell_and_its_proxies_have_an_area_on_the_clients_tables_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "the_clients_tables_build_every_areas_kick_has_5_units_8_m_180_degrees_and_a_cone_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "the_gaps_name_the_tick_timing_guess_and_the_until_removed_damage_rows_still_open_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "a_damage_row_that_lasts_until_removed_in_an_aura_gets_an_open_schedule_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "the_anchor_of_a_planned_spell_is_read_from_its_hit_rows_on_the_clients_rows_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "the_window_the_client_draws_a_row_in_holds_the_go_its_phase_names_for_every_planned_phased_spell_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "every_phase_of_every_planned_spell_that_selects_the_area_has_hit_shapes_when_the_spell_has_hit_rows_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "a_channel_of_the_level_1_abilities_has_a_phase_for_each_pulse_and_none_after_the_last_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "every_pulse_of_electrocutes_channel_strikes_through_its_one_damage_effect_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_area_test.gleam",
      test_name: "gamma_rays_centre_spell_strikes_through_its_own_row_and_each_side_spell_through_its_own_test",
      reason: "takes the area of its named spell from `spell_area.areas`, which plans every ability's tree from the whole tables, so the rows it needs are not a few",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_plan_heal_test.gleam",
      test_name: "no_heal_row_of_the_clients_tables_holds_a_type_37_prerequisite_test",
      reason: "reads every heal row for a type 37 prerequisite",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_plan_heal_test.gleam",
      test_name: "every_periodic_heal_row_of_an_ability_pressed_at_a_player_is_read_as_a_ticking_heal_at_the_primary_target_test",
      reason: "reads every periodic heal row of every ability pressed at a player",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_plan_later_test.gleam",
      test_name: "a_tier_the_plans_leave_out_differs_from_the_tier_that_plays_it_only_in_the_columns_each_named_with_its_reason_test",
      reason: "compares every tier the plans leave out with the tier that plays it",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_plan_later_test.gleam",
      test_name: "every_tier_of_a_planned_ability_is_planned_or_listed_unplanned_test",
      reason: "checks every tier of every planned ability",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_plan_later_test.gleam",
      test_name: "every_non_heal_row_aimed_at_the_area_of_an_ally_finding_spell_in_the_planned_trees_is_a_modifier_read_for_allies_or_a_lasting_row_with_no_life_test",
      reason: "reads every non-heal row aimed at an ally-finding area in the planned trees",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_plan_later_test.gleam",
      test_name: "every_proxy_row_with_no_ticktime_aimed_at_the_area_of_an_ally_finding_spell_starts_its_child_on_each_ally_test",
      reason: "reads every Proxy row with no tick time aimed at an ally-finding area",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_plan_proc_test.gleam",
      test_name: "every_focus_drops_row_reads_and_gates_on_vital_15_test",
      reason: "reads every kind 152 Proc row",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_plan_proc_test.gleam",
      test_name: "each_ally_proc_row_the_plan_reads_waits_for_a_trigger_a_creatures_blow_raises_test",
      reason: "reads every ally Proc row of the planned trees",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_plan_proc_test.gleam",
      test_name: "every_landing_kind_row_of_the_clients_tables_is_read_or_left_out_for_a_named_reason_test",
      reason: "reads every Proc row of kinds 27, 229, 230 and 231 (about 0.3 s)",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_plan_proc_test.gleam",
      test_name: "each_client_proc_row_reads_its_filter_in_the_id_space_its_kind_names_test",
      reason: "reads every Proc row the plan reads",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_plan_proc_test.gleam",
      test_name: "each_client_proc_row_beside_a_summon_row_refuses_its_spell_and_no_other_does_test",
      reason: "reads every Proc row beside a summon row",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_plan_proc_test.gleam",
      test_name: "no_proc_row_fails_the_load_test",
      reason: "reads every Proc row for a failed load",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_plan_proc_test.gleam",
      test_name: "the_proc_rows_of_a_planned_tree_held_by_another_unit_are_read_for_an_ally_or_left_out_for_their_reason_test",
      reason: "reads every Proc row of the planned trees held by another unit",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_plan_true_level_test.gleam",
      test_name: "rows_behind_true_level_plan_without_the_not_read_refusal_test",
      reason: "reads every Spell4Effects row of effect type 4 for the 49 behind a type 177 caster gate (checks the tables, 0.5 s)",
    ),
    NamedCheck(
      path: "test/shared/spell/spell_tier_test.gleam",
      test_name: "the_tiers_of_every_base_the_book_can_hold_have_the_clients_costs_levels_and_count_test",
      reason: "reads the tiers of every Spell4Base the book can hold",
    ),
    NamedCheck(
      path: "test/tools/equip_string_test.gleam",
      test_name: "the_tool_prints_one_digit_per_item_id_test",
      reason: "prints one digit for every Item2 id; the whole table is the tool's input",
    ),
    NamedCheck(
      path: "test/unit/cast/spell_sweep_rule_test.gleam",
      test_name: "press_past_bag_refused_test",
      reason: "presses every ability of each class's bag past the bag (156 abilities at level 50)",
    ),
    NamedCheck(
      path: "test/unit/cast/spell_sweep_rule_test.gleam",
      test_name: "unplanned_abilities_refused_unknown_spell_test",
      reason: "presses each of the 13 abilities the plans leave out",
    ),
    NamedCheck(
      path: "test/unit/cast/spell_sweep_rule_test.gleam",
      test_name: "targeted_ability_without_target_refused_test",
      reason: "presses every targeted ability of each class with no target",
    ),
    NamedCheck(
      path: "test/unit/cast/spell_sweep_rule_test.gleam",
      test_name: "second_press_in_cooldown_refused_with_table_kind_test",
      reason: "presses every instant ability a second time in its cooldown",
    ),
    NamedCheck(
      path: "test/unit/cast/spell_sweep_rule_test.gleam",
      test_name: "every_planned_ability_casts_with_table_times_test",
      reason: "casts every planned ability of each class (156 at level 50)",
    ),
    NamedCheck(
      path: "test/unit/cast/spell_sweep_rule_test.gleam",
      test_name: "the_target_the_client_sends_is_the_casters_own_unit_for_each_caster_kind_row_test",
      reason: "reads the target type and cast method of every ability of the six classes (168) against the client's picker",
    ),
    NamedCheck(
      path: "test/unit/cast/spell_sweep_rule_test.gleam",
      test_name: "a_caster_kind_press_naming_the_casters_own_id_casts_as_one_naming_0_test",
      reason: "casts every planned Caster-kind ability of each class twice, naming 0 and the caster's own unit id",
    ),
    NamedCheck(
      path: "test/shared/item/sent_words_test.gleam",
      test_name: "every_armor_and_weapon_row_is_sent_as_version_1_with_a_type_in_each_counted_slot_test",
      reason: "counts the slots of every armor and weapon row (37,492) of the whole Item2 table (checks the tables)",
    ),
  ]
}

/// The older untagged tests that load a whole table, each with its reason; the list only shrinks
/// (its length is pinned by the test of the scan).
pub fn older_untagged_loads() -> List(NamedCheck) {
  [
    NamedCheck(
      path: "test/root/real_start_test.gleam",
      test_name: "a_folder_with_no_tables_ends_the_node_before_its_ready_line_test",
      reason: "its helper `with_terrain` loads the content tables only for the client's own folder, and this test starts the node on an empty one; the scan follows calls, not branches",
    ),
  ]
}

/// Every test of the files that loads a whole table (itself or through a function of its
/// module) before its `whole_data.sweep` call, at the line of the first load, unless it is
/// tagged and on the named list or untagged and on the older list; and every listed test that
/// does not load one.
pub fn breaches(
  files files: List(SourceFile),
  named named: List(NamedCheck),
  older older: List(NamedCheck),
) -> List(Breach) {
  let found = list.flat_map(files, file_loads)
  let #(tagged, untagged) = list.partition(found, fn(load) { load.tagged })
  list.flatten([
    unlisted(
      tagged,
      named,
      "is tagged real_tables and loads a whole client table; read its rows from `fixture_tables`, or run it after `whole_data.sweep` if it checks the data itself",
    ),
    unlisted(
      untagged,
      older,
      "has no real_tables tag and loads a whole client table, which a gleam-test shard without the client cannot; read its rows from `fixture_tables`, or run it after `whole_data.sweep` if it checks the data itself",
    ),
    stale(
      tagged,
      named,
      "loads no whole table now (or is not tagged real_tables); take it off the list",
    ),
    stale(
      untagged,
      older,
      "loads no whole table now (or has gained the real_tables tag); take it off the older list",
    ),
  ])
}

fn unlisted(
  found: List(Load),
  listed: List(NamedCheck),
  why: String,
) -> List(Breach) {
  list.filter_map(found, fn(load) {
    case
      list.any(listed, fn(check) {
        check.path == load.path && check.test_name == load.test_name
      })
    {
      True -> Error(Nil)
      False ->
        Ok(Breach(
          path: load.path,
          line: load.line,
          rule: "the test `" <> load.test_name <> "` " <> why,
        ))
    }
  })
}

fn stale(
  found: List(Load),
  listed: List(NamedCheck),
  why: String,
) -> List(Breach) {
  list.filter_map(listed, fn(check) {
    case
      list.any(found, fn(load) {
        load.path == check.path && load.test_name == check.test_name
      })
    {
      True -> Error(Nil)
      False ->
        Ok(Breach(
          path: check.path,
          line: 1,
          rule: "the listed check `" <> check.test_name <> "` " <> why,
        ))
    }
  })
}

type Load {
  Load(path: String, test_name: String, line: Int, tagged: Bool)
}

/// What one function of a test file holds, in source order: its loads of a whole table, its
/// calls of the guard `client_tables.present`, its calls of functions of the module, and its
/// `whole_data.sweep` calls.
type Body {
  Body(
    definition: glance.Function,
    loads: List(glance.Span),
    guards: List(glance.Span),
    callees: List(#(String, glance.Span)),
    sweeps: List(glance.Span),
  )
}

fn file_loads(file: SourceFile) -> List(Load) {
  let module = syntax.parse(file)
  let bodies =
    list.map(module.functions, fn(definition) {
      let alone = glance.Module(..module, functions: [definition])
      let spans = fn(from: String, named: List(String)) {
        syntax.references_to(alone, from: [from], named:)
        |> list.map(syntax.location_of)
      }
      Body(
        definition: definition.definition,
        loads: spans(loader_module, hard_loaders),
        guards: spans(loader_module, ["present"]),
        callees: list.filter_map(syntax.references(alone), fn(reference) {
          case reference {
            syntax.Unqualified(location:, name:) -> Ok(#(name, location))
            syntax.Qualified(..) -> Error(Nil)
          }
        }),
        sweeps: spans(sweep_module, ["sweep"]),
      )
    })
  let calls =
    dict.from_list(
      list.map(bodies, fn(body) {
        #(body.definition.name, list.map(body.callees, fn(call) { call.0 }))
      }),
    )
  let reaching = fn(has: fn(Body) -> Bool) {
    table_load_rule.reaching(
      calls:,
      from: list.filter(bodies, has)
        |> list.map(fn(body) { body.definition.name }),
    )
  }
  let loading = reaching(fn(body) { body.loads != [] || body.guards != [] })
  let hard_loading = reaching(fn(body) { body.loads != [] })
  let guarded = reaching(fn(body) { body.guards != [] })
  let names = set.from_list(list.map(bodies, fn(body) { body.definition.name }))
  list.filter_map(bodies, fn(body) {
    let tagged =
      list.contains(list.flat_map(body.definition.body, syntax.tags_of), tag)
    let is_test =
      body.definition.publicity == glance.Public
      && string.ends_with(body.definition.name, "_test")
    // A tagged test is held to every load and to the guard; an untagged one only to a load of
    // its own that no guard of the client's presence skips, because with the guard it never
    // loads in a shard without the client.
    let reaches = case tagged {
      True -> loading
      False -> hard_loading
    }
    let direct = case tagged {
      True -> list.append(body.loads, body.guards)
      False -> body.loads
    }
    let through =
      list.filter_map(body.callees, fn(call) {
        case set.contains(reaches, call.0) && set.contains(names, call.0) {
          True -> Ok(call.1)
          False -> Error(Nil)
        }
      })
    let starts =
      list.append(direct, through)
      |> list.map(fn(span) { span.start })
      |> list.sort(int.compare)
    let sweep_starts =
      list.map(body.sweeps, fn(span) { span.start })
      |> list.sort(int.compare)
    let guard_starts =
      body.callees
      |> list.filter(fn(call) { set.contains(guarded, call.0) })
      |> list.map(fn(call) { call.1 })
      |> list.append(body.guards)
      |> list.map(fn(span) { span.start })
    let skipped_without_the_client = !tagged && guard_starts != []
    case tagged || is_test, starts {
      True, [first, ..] if !skipped_without_the_client ->
        case sweep_starts {
          [sweep, ..] if sweep < first -> Error(Nil)
          _ ->
            Ok(Load(
              path: file.path,
              test_name: body.definition.name,
              line: syntax.line_of(file.text, first),
              tagged:,
            ))
        }
      _, _ -> Error(Nil)
    }
  })
}
