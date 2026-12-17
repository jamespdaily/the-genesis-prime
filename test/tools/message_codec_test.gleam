//// The generated codec matches the schema. CLAUDE.md: the codec is generated,
//// states the size and byte order of every field, and is never edited by hand.
//// The full check runs this module with the other tests; `gleam run -m
//// tools/generate_messages -- check` makes the same comparison by
//// hand. These tests prove it sees a hand edit, a missing file and a stale one,
//// and that the committed files are the generated ones. Every case is planted from the generated files, so
//// no expected text is written here.

import genesis_prime/data/gap
import genesis_prime/data/message/ability_points.{AbilityPoints}
import genesis_prime/data/message/achievement_list
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/item_charges_changed.{ItemChargesChanged}
import genesis_prime/data/message/item_flags_changed.{ItemFlagsChanged}
import genesis_prime/data/message/movement_kind_4
import genesis_prime/data/message/movement_path
import genesis_prime/data/message/movement_timed_path
import genesis_prime/data/message/professions_list
import genesis_prime/data/message/quest_log
import genesis_prime/data/message/replay_level_up.{ReplayLevelUp}
import genesis_prime/data/message/reward_property_integer
import genesis_prime/data/message/shared_item
import genesis_prime/data/message/spell_damage_description
import genesis_prime/data/message/spell_effect_bit.{SpellEffectBit}
import genesis_prime/data/message/spell_effect_info.{SpellEffectInfo}
import genesis_prime/data/message/spell_effect_result
import genesis_prime/data/message/spell_missed
import genesis_prime/data/message/spell_started
import genesis_prime/data/message/spell_target_info.{
  type SpellTargetInfo, SpellTargetInfo,
}
import genesis_prime/data/message/unit_create_cast.{
  type UnitCreateCast, UnitCreateCast,
}
import genesis_prime/data/message/unit_create_tail
import genesis_prime/data/message/vendor_items
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import qcheck
import simplifile
import support/fact_file
import support/game_connection_support
import support/message_support
import tools/message_generator.{
  type GeneratedFile, Edited, GeneratedFile, Missing, Stale,
}
import tools/message_schema
import tools/owned_test
import unitest

fn generated() -> List(GeneratedFile) {
  let assert Ok(files) = message_generator.generated_files()
    as "the schema file reads and is a schema"
  files
}

fn committed() -> List(GeneratedFile) {
  let assert Ok(files) = message_generator.committed_files()
    as "the committed codec files read"
  files
}

fn file_named(files: List(GeneratedFile), name: String) -> GeneratedFile {
  let assert Ok(file) =
    list.find(files, fn(file) { string.ends_with(file.path, "/" <> name) })
    as { "the schema generates " <> name }
  file
}

pub fn the_schema_generates_one_module_for_each_message_and_record_and_the_client_and_server_message_modules_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tag("registry")
  let paths =
    generated()
    |> list.map(fn(file) { file.path })
    |> list.sort(string.compare)
  assert paths
    == [
      "src/genesis_prime/data/message/ability_hold.gleam",
      "src/genesis_prime/data/message/ability_points.gleam",
      "src/genesis_prime/data/message/ability_tier.gleam",
      "src/genesis_prime/data/message/ability_tiers.gleam",
      "src/genesis_prime/data/message/account_currency_list.gleam",
      "src/genesis_prime/data/message/account_currency_set.gleam",
      "src/genesis_prime/data/message/account_currency_total.gleam",
      "src/genesis_prime/data/message/account_entitlements.gleam",
      "src/genesis_prime/data/message/account_operation_result.gleam",
      "src/genesis_prime/data/message/achievement_entry.gleam",
      "src/genesis_prime/data/message/achievement_list.gleam",
      "src/genesis_prime/data/message/achievement_update.gleam",
      "src/genesis_prime/data/message/action_set.gleam",
      "src/genesis_prime/data/message/action_set_amps.gleam",
      "src/genesis_prime/data/message/action_set_save.gleam",
      "src/genesis_prime/data/message/action_set_saved.gleam",
      "src/genesis_prime/data/message/action_set_tier_change.gleam",
      "src/genesis_prime/data/message/action_shortcut.gleam",
      "src/genesis_prime/data/message/bind_point.gleam",
      "src/genesis_prime/data/message/buyback_added.gleam",
      "src/genesis_prime/data/message/buyback_entry.gleam",
      "src/genesis_prime/data/message/buyback_list.gleam",
      "src/genesis_prime/data/message/buyback_removed.gleam",
      "src/genesis_prime/data/message/camp_countdown.gleam",
      "src/genesis_prime/data/message/camp_finished.gleam",
      "src/genesis_prime/data/message/camp_request.gleam",
      "src/genesis_prime/data/message/cancel_buff.gleam",
      "src/genesis_prime/data/message/cancel_cast.gleam",
      "src/genesis_prime/data/message/cast_ability.gleam",
      "src/genesis_prime/data/message/cast_activate.gleam",
      "src/genesis_prime/data/message/cast_bind_point.gleam",
      "src/genesis_prime/data/message/cast_objective_ability.gleam",
      "src/genesis_prime/data/message/cast_result.gleam",
      "src/genesis_prime/data/message/challenge_choice.gleam",
      "src/genesis_prime/data/message/challenge_event.gleam",
      "src/genesis_prime/data/message/challenge_record.gleam",
      "src/genesis_prime/data/message/challenge_records.gleam",
      "src/genesis_prime/data/message/challenge_share_expired.gleam",
      "src/genesis_prime/data/message/challenge_shared.gleam",
      "src/genesis_prime/data/message/character_entitlement.gleam",
      "src/genesis_prime/data/message/character_info_full_answer.gleam",
      "src/genesis_prime/data/message/character_info_request.gleam",
      "src/genesis_prime/data/message/character_info_short_answer.gleam",
      "src/genesis_prime/data/message/character_list.gleam",
      "src/genesis_prime/data/message/character_list_entry.gleam",
      "src/genesis_prime/data/message/character_select_start.gleam",
      "src/genesis_prime/data/message/chat_channel_joined.gleam",
      "src/genesis_prime/data/message/chat_channel_result.gleam",
      "src/genesis_prime/data/message/chat_format.gleam",
      "src/genesis_prime/data/message/chat_format_article_id.gleam",
      "src/genesis_prime/data/message/chat_format_filter_mask.gleam",
      "src/genesis_prime/data/message/chat_format_item_guid.gleam",
      "src/genesis_prime/data/message/chat_format_item_id.gleam",
      "src/genesis_prime/data/message/chat_format_item_record.gleam",
      "src/genesis_prime/data/message/chat_format_kind_0.gleam",
      "src/genesis_prime/data/message/chat_format_kind_1.gleam",
      "src/genesis_prime/data/message/chat_format_kind_11.gleam",
      "src/genesis_prime/data/message/chat_format_kind_2.gleam",
      "src/genesis_prime/data/message/chat_format_kind_3.gleam",
      "src/genesis_prime/data/message/chat_format_navigation_point.gleam",
      "src/genesis_prime/data/message/chat_format_quest_id.gleam",
      "src/genesis_prime/data/message/chat_item_record.gleam",
      "src/genesis_prime/data/message/chat_line.gleam",
      "src/genesis_prime/data/message/chat_line_accepted.gleam",
      "src/genesis_prime/data/message/chat_result.gleam",
      "src/genesis_prime/data/message/chat_zone_named.gleam",
      "src/genesis_prime/data/message/choose_realm.gleam",
      "src/genesis_prime/data/message/choose_resurrection.gleam",
      "src/genesis_prime/data/message/client_activate_unit.gleam",
      "src/genesis_prime/data/message/client_control_echoed.gleam",
      "src/genesis_prime/data/message/client_control_granted.gleam",
      "src/genesis_prime/data/message/client_control_withdrawn.gleam",
      "src/genesis_prime/data/message/client_default_attack.gleam",
      "src/genesis_prime/data/message/client_message.gleam",
      "src/genesis_prime/data/message/client_option.gleam",
      "src/genesis_prime/data/message/client_set_target.gleam",
      "src/genesis_prime/data/message/client_side_interaction_result.gleam",
      "src/genesis_prime/data/message/client_wrapper.gleam",
      "src/genesis_prime/data/message/close_notice.gleam",
      "src/genesis_prime/data/message/combat_log.gleam",
      "src/genesis_prime/data/message/combat_log_cc_state.gleam",
      "src/genesis_prime/data/message/combat_log_cc_state_break.gleam",
      "src/genesis_prime/data/message/combat_log_death.gleam",
      "src/genesis_prime/data/message/combat_log_entry.gleam",
      "src/genesis_prime/data/message/combat_log_flag.gleam",
      "src/genesis_prime/data/message/combat_log_immunity.gleam",
      "src/genesis_prime/data/message/combat_log_interrupted.gleam",
      "src/genesis_prime/data/message/combat_log_kinds.gleam",
      "src/genesis_prime/data/message/combat_log_modify_interrupt_armor.gleam",
      "src/genesis_prime/data/message/combat_log_resurrect.gleam",
      "src/genesis_prime/data/message/combat_log_stealth.gleam",
      "src/genesis_prime/data/message/combat_result.gleam",
      "src/genesis_prime/data/message/create_character.gleam",
      "src/genesis_prime/data/message/create_character_carrier.gleam",
      "src/genesis_prime/data/message/create_character_result.gleam",
      "src/genesis_prime/data/message/create_result.gleam",
      "src/genesis_prime/data/message/credd_exchange_request.gleam",
      "src/genesis_prime/data/message/crowd_control_result.gleam",
      "src/genesis_prime/data/message/crowd_control_state.gleam",
      "src/genesis_prime/data/message/currency_changed.gleam",
      "src/genesis_prime/data/message/currency_gained.gleam",
      "src/genesis_prime/data/message/daily_login_rewards_request.gleam",
      "src/genesis_prime/data/message/daily_login_update.gleam",
      "src/genesis_prime/data/message/damage_type.gleam",
      "src/genesis_prime/data/message/dash.gleam",
      "src/genesis_prime/data/message/dash_press.gleam",
      "src/genesis_prime/data/message/delete_character.gleam",
      "src/genesis_prime/data/message/delete_character_result.gleam",
      "src/genesis_prime/data/message/delete_result.gleam",
      "src/genesis_prime/data/message/dialog_responses_shown.gleam",
      "src/genesis_prime/data/message/disconnect_notice.gleam",
      "src/genesis_prime/data/message/disconnect_reason.gleam",
      "src/genesis_prime/data/message/discovered_schematic.gleam",
      "src/genesis_prime/data/message/enter_world.gleam",
      "src/genesis_prime/data/message/experience_gained.gleam",
      "src/genesis_prime/data/message/fell_below_floor.gleam",
      "src/genesis_prime/data/message/frame_time_report.gleam",
      "src/genesis_prime/data/message/friendship_add_by_identity.gleam",
      "src/genesis_prime/data/message/friendship_add_request.gleam",
      "src/genesis_prime/data/message/friendship_added.gleam",
      "src/genesis_prime/data/message/friendship_entry.gleam",
      "src/genesis_prime/data/message/friendship_invite.gleam",
      "src/genesis_prime/data/message/friendship_invite_answer.gleam",
      "src/genesis_prime/data/message/friendship_invite_removed.gleam",
      "src/genesis_prime/data/message/friendship_invite_response.gleam",
      "src/genesis_prime/data/message/friendship_invites_received.gleam",
      "src/genesis_prime/data/message/friendship_invites_seen.gleam",
      "src/genesis_prime/data/message/friendship_list.gleam",
      "src/genesis_prime/data/message/friendship_note_changed.gleam",
      "src/genesis_prime/data/message/friendship_presence.gleam",
      "src/genesis_prime/data/message/friendship_remove_by_identity.gleam",
      "src/genesis_prime/data/message/friendship_remove_by_name.gleam",
      "src/genesis_prime/data/message/friendship_removed.gleam",
      "src/genesis_prime/data/message/friendship_result.gleam",
      "src/genesis_prime/data/message/friendship_set_note.gleam",
      "src/genesis_prime/data/message/friendship_status.gleam",
      "src/genesis_prime/data/message/friendship_type_changed.gleam",
      "src/genesis_prime/data/message/game_hello_reply.gleam",
      "src/genesis_prime/data/message/game_server_handoff.gleam",
      "src/genesis_prime/data/message/generic_error.gleam",
      "src/genesis_prime/data/message/generic_unlock_added.gleam",
      "src/genesis_prime/data/message/generic_unlock_list.gleam",
      "src/genesis_prime/data/message/generic_unlock_request.gleam",
      "src/genesis_prime/data/message/generic_unlock_result.gleam",
      "src/genesis_prime/data/message/good_contracts.gleam",
      "src/genesis_prime/data/message/graphics_report.gleam",
      "src/genesis_prime/data/message/group_action_result.gleam",
      "src/genesis_prime/data/message/group_add.gleam",
      "src/genesis_prime/data/message/group_character.gleam",
      "src/genesis_prime/data/message/group_character_entry.gleam",
      "src/genesis_prime/data/message/group_info.gleam",
      "src/genesis_prime/data/message/group_invite.gleam",
      "src/genesis_prime/data/message/group_invite_response.gleam",
      "src/genesis_prime/data/message/group_invite_result.gleam",
      "src/genesis_prime/data/message/group_invited.gleam",
      "src/genesis_prime/data/message/group_join.gleam",
      "src/genesis_prime/data/message/group_join_request.gleam",
      "src/genesis_prime/data/message/group_kick.gleam",
      "src/genesis_prime/data/message/group_leave.gleam",
      "src/genesis_prime/data/message/group_left.gleam",
      "src/genesis_prime/data/message/group_mark.gleam",
      "src/genesis_prime/data/message/group_member.gleam",
      "src/genesis_prime/data/message/group_member_flags_changed.gleam",
      "src/genesis_prime/data/message/group_member_promoted.gleam",
      "src/genesis_prime/data/message/group_operation_result.gleam",
      "src/genesis_prime/data/message/group_place.gleam",
      "src/genesis_prime/data/message/group_promote.gleam",
      "src/genesis_prime/data/message/group_remove.gleam",
      "src/genesis_prime/data/message/group_remove_reason.gleam",
      "src/genesis_prime/data/message/group_request_answer.gleam",
      "src/genesis_prime/data/message/group_request_join.gleam",
      "src/genesis_prime/data/message/group_request_result.gleam",
      "src/genesis_prime/data/message/group_result.gleam",
      "src/genesis_prime/data/message/group_stat.gleam",
      "src/genesis_prime/data/message/guild_bank_state.gleam",
      "src/genesis_prime/data/message/guild_data.gleam",
      "src/genesis_prime/data/message/guild_invite.gleam",
      "src/genesis_prime/data/message/guild_invite_response.gleam",
      "src/genesis_prime/data/message/guild_joined.gleam",
      "src/genesis_prime/data/message/guild_list.gleam",
      "src/genesis_prime/data/message/guild_member.gleam",
      "src/genesis_prime/data/message/guild_member_change.gleam",
      "src/genesis_prime/data/message/guild_member_removed.gleam",
      "src/genesis_prime/data/message/guild_nameplate_change.gleam",
      "src/genesis_prime/data/message/guild_operation.gleam",
      "src/genesis_prime/data/message/guild_operation_request.gleam",
      "src/genesis_prime/data/message/guild_perk.gleam",
      "src/genesis_prime/data/message/guild_rank.gleam",
      "src/genesis_prime/data/message/guild_ranks.gleam",
      "src/genesis_prime/data/message/guild_register.gleam",
      "src/genesis_prime/data/message/guild_removed.gleam",
      "src/genesis_prime/data/message/guild_result.gleam",
      "src/genesis_prime/data/message/guild_result_notice.gleam",
      "src/genesis_prime/data/message/guild_result_notice_second.gleam",
      "src/genesis_prime/data/message/guild_roster.gleam",
      "src/genesis_prime/data/message/guild_standard.gleam",
      "src/genesis_prime/data/message/guild_standard_part.gleam",
      "src/genesis_prime/data/message/guild_unit_name.gleam",
      "src/genesis_prime/data/message/held_entitlement.gleam",
      "src/genesis_prime/data/message/held_item.gleam",
      "src/genesis_prime/data/message/housing_basics.gleam",
      "src/genesis_prime/data/message/housing_plot.gleam",
      "src/genesis_prime/data/message/housing_plots.gleam",
      "src/genesis_prime/data/message/housing_residence.gleam",
      "src/genesis_prime/data/message/housing_residences.gleam",
      "src/genesis_prime/data/message/housing_result.gleam",
      "src/genesis_prime/data/message/impact_severity.gleam",
      "src/genesis_prime/data/message/innate_index_chosen.gleam",
      "src/genesis_prime/data/message/innate_index_set.gleam",
      "src/genesis_prime/data/message/input_key_set_request.gleam",
      "src/genesis_prime/data/message/interaction_request.gleam",
      "src/genesis_prime/data/message/interaction_result.gleam",
      "src/genesis_prime/data/message/item_action_failed.gleam",
      "src/genesis_prime/data/message/item_added.gleam",
      "src/genesis_prime/data/message/item_charges_changed.gleam",
      "src/genesis_prime/data/message/item_count_changed.gleam",
      "src/genesis_prime/data/message/item_delete.gleam",
      "src/genesis_prime/data/message/item_flags_changed.gleam",
      "src/genesis_prime/data/message/item_move.gleam",
      "src/genesis_prime/data/message/item_moved.gleam",
      "src/genesis_prime/data/message/item_place.gleam",
      "src/genesis_prime/data/message/item_removed.gleam",
      "src/genesis_prime/data/message/item_salvage_request.gleam",
      "src/genesis_prime/data/message/item_split.gleam",
      "src/genesis_prime/data/message/item_use.gleam",
      "src/genesis_prime/data/message/item_visual.gleam",
      "src/genesis_prime/data/message/items_swapped.gleam",
      "src/genesis_prime/data/message/leave_world.gleam",
      "src/genesis_prime/data/message/login_accepted.gleam",
      "src/genesis_prime/data/message/login_refused.gleam",
      "src/genesis_prime/data/message/login_request.gleam",
      "src/genesis_prime/data/message/loot_item.gleam",
      "src/genesis_prime/data/message/loot_master_entry.gleam",
      "src/genesis_prime/data/message/loot_notify.gleam",
      "src/genesis_prime/data/message/loot_remove.gleam",
      "src/genesis_prime/data/message/loot_taken.gleam",
      "src/genesis_prime/data/message/loot_vacuum.gleam",
      "src/genesis_prime/data/message/mail_attachment.gleam",
      "src/genesis_prime/data/message/mail_delete.gleam",
      "src/genesis_prime/data/message/mail_deleted.gleam",
      "src/genesis_prime/data/message/mail_entry.gleam",
      "src/genesis_prime/data/message/mail_inbox.gleam",
      "src/genesis_prime/data/message/mail_open.gleam",
      "src/genesis_prime/data/message/mail_result.gleam",
      "src/genesis_prime/data/message/mail_send.gleam",
      "src/genesis_prime/data/message/max_character_level.gleam",
      "src/genesis_prime/data/message/miss_reason.gleam",
      "src/genesis_prime/data/message/move_speed_setting.gleam",
      "src/genesis_prime/data/message/movement_command.gleam",
      "src/genesis_prime/data/message/movement_face_point.gleam",
      "src/genesis_prime/data/message/movement_face_unit.gleam",
      "src/genesis_prime/data/message/movement_float_vector.gleam",
      "src/genesis_prime/data/message/movement_half_vector.gleam",
      "src/genesis_prime/data/message/movement_kind_10.gleam",
      "src/genesis_prime/data/message/movement_kind_12.gleam",
      "src/genesis_prime/data/message/movement_kind_13.gleam",
      "src/genesis_prime/data/message/movement_kind_15.gleam",
      "src/genesis_prime/data/message/movement_kind_16.gleam",
      "src/genesis_prime/data/message/movement_kind_17.gleam",
      "src/genesis_prime/data/message/movement_kind_20.gleam",
      "src/genesis_prime/data/message/movement_kind_21.gleam",
      "src/genesis_prime/data/message/movement_kind_22.gleam",
      "src/genesis_prime/data/message/movement_kind_23.gleam",
      "src/genesis_prime/data/message/movement_kind_25.gleam",
      "src/genesis_prime/data/message/movement_kind_26.gleam",
      "src/genesis_prime/data/message/movement_kind_28.gleam",
      "src/genesis_prime/data/message/movement_kind_29.gleam",
      "src/genesis_prime/data/message/movement_kind_3.gleam",
      "src/genesis_prime/data/message/movement_kind_4.gleam",
      "src/genesis_prime/data/message/movement_kind_5.gleam",
      "src/genesis_prime/data/message/movement_kind_6.gleam",
      "src/genesis_prime/data/message/movement_kind_7.gleam",
      "src/genesis_prime/data/message/movement_kind_9.gleam",
      "src/genesis_prime/data/message/movement_mode.gleam",
      "src/genesis_prime/data/message/movement_move_asked.gleam",
      "src/genesis_prime/data/message/movement_path.gleam",
      "src/genesis_prime/data/message/movement_platform.gleam",
      "src/genesis_prime/data/message/movement_rotation.gleam",
      "src/genesis_prime/data/message/movement_send_interval.gleam",
      "src/genesis_prime/data/message/movement_state_flags.gleam",
      "src/genesis_prime/data/message/movement_time.gleam",
      "src/genesis_prime/data/message/movement_timed_path.gleam",
      "src/genesis_prime/data/message/movement_velocity.gleam",
      "src/genesis_prime/data/message/network_report.gleam",
      "src/genesis_prime/data/message/own_auctions_request.gleam",
      "src/genesis_prime/data/message/own_commodity_orders_request.gleam",
      "src/genesis_prime/data/message/owned_title_entry.gleam",
      "src/genesis_prime/data/message/owned_title_update.gleam",
      "src/genesis_prime/data/message/owned_titles.gleam",
      "src/genesis_prime/data/message/path_change_request.gleam",
      "src/genesis_prime/data/message/path_change_result.gleam",
      "src/genesis_prime/data/message/path_clear.gleam",
      "src/genesis_prime/data/message/path_current_episode.gleam",
      "src/genesis_prime/data/message/path_episode_progress.gleam",
      "src/genesis_prime/data/message/path_experience.gleam",
      "src/genesis_prime/data/message/path_mission_progress.gleam",
      "src/genesis_prime/data/message/path_unlock_request.gleam",
      "src/genesis_prime/data/message/path_unlock_result.gleam",
      "src/genesis_prime/data/message/ping.gleam",
      "src/genesis_prime/data/message/play_character.gleam",
      "src/genesis_prime/data/message/play_character_refused.gleam",
      "src/genesis_prime/data/message/play_refusal.gleam",
      "src/genesis_prime/data/message/player_character_state.gleam",
      "src/genesis_prime/data/message/player_entered_world.gleam",
      "src/genesis_prime/data/message/player_health.gleam",
      "src/genesis_prime/data/message/player_movement.gleam",
      "src/genesis_prime/data/message/player_path.gleam",
      "src/genesis_prime/data/message/player_pet.gleam",
      "src/genesis_prime/data/message/pong.gleam",
      "src/genesis_prime/data/message/pre_game_activity.gleam",
      "src/genesis_prime/data/message/premium_lockbox_key_request.gleam",
      "src/genesis_prime/data/message/premium_tier.gleam",
      "src/genesis_prime/data/message/profession_entry.gleam",
      "src/genesis_prime/data/message/professions_list.gleam",
      "src/genesis_prime/data/message/quest_abandon.gleam",
      "src/genesis_prime/data/message/quest_accept.gleam",
      "src/genesis_prime/data/message/quest_active.gleam",
      "src/genesis_prime/data/message/quest_completed.gleam",
      "src/genesis_prime/data/message/quest_ignore.gleam",
      "src/genesis_prime/data/message/quest_known.gleam",
      "src/genesis_prime/data/message/quest_log.gleam",
      "src/genesis_prime/data/message/quest_mention.gleam",
      "src/genesis_prime/data/message/quest_objective_progress.gleam",
      "src/genesis_prime/data/message/quest_periodic_reset.gleam",
      "src/genesis_prime/data/message/quest_retry.gleam",
      "src/genesis_prime/data/message/quest_spell_shortcut.gleam",
      "src/genesis_prime/data/message/quest_state.gleam",
      "src/genesis_prime/data/message/quest_track.gleam",
      "src/genesis_prime/data/message/quest_turn_in.gleam",
      "src/genesis_prime/data/message/realm_entry.gleam",
      "src/genesis_prime/data/message/realm_handoff.gleam",
      "src/genesis_prime/data/message/realm_list.gleam",
      "src/genesis_prime/data/message/realm_select_start.gleam",
      "src/genesis_prime/data/message/recall_action.gleam",
      "src/genesis_prime/data/message/relayed_movement.gleam",
      "src/genesis_prime/data/message/rename_character.gleam",
      "src/genesis_prime/data/message/rename_character_result.gleam",
      "src/genesis_prime/data/message/rename_result.gleam",
      "src/genesis_prime/data/message/replay_level_up.gleam",
      "src/genesis_prime/data/message/reputation.gleam",
      "src/genesis_prime/data/message/reputation_changed.gleam",
      "src/genesis_prime/data/message/reputation_list.gleam",
      "src/genesis_prime/data/message/resurrection_window.gleam",
      "src/genesis_prime/data/message/reward_properties.gleam",
      "src/genesis_prime/data/message/reward_property_entry.gleam",
      "src/genesis_prime/data/message/reward_property_integer.gleam",
      "src/genesis_prime/data/message/reward_property_modifier.gleam",
      "src/genesis_prime/data/message/reward_rotation.gleam",
      "src/genesis_prime/data/message/reward_rotation_entry.gleam",
      "src/genesis_prime/data/message/reward_rotation_request.gleam",
      "src/genesis_prime/data/message/reward_track_entry.gleam",
      "src/genesis_prime/data/message/reward_track_update.gleam",
      "src/genesis_prime/data/message/reward_tracks_reload.gleam",
      "src/genesis_prime/data/message/scanbot_request.gleam",
      "src/genesis_prime/data/message/schematic_learned.gleam",
      "src/genesis_prime/data/message/send_chat_line.gleam",
      "src/genesis_prime/data/message/send_whisper.gleam",
      "src/genesis_prime/data/message/server_hello.gleam",
      "src/genesis_prime/data/message/server_message.gleam",
      "src/genesis_prime/data/message/server_tutorial.gleam",
      "src/genesis_prime/data/message/shared_item.gleam",
      "src/genesis_prime/data/message/spell_cast_confirmed.gleam",
      "src/genesis_prime/data/message/spell_cast_refused.gleam",
      "src/genesis_prime/data/message/spell_damage_description.gleam",
      "src/genesis_prime/data/message/spell_effect_bit.gleam",
      "src/genesis_prime/data/message/spell_effect_damage.gleam",
      "src/genesis_prime/data/message/spell_effect_info.gleam",
      "src/genesis_prime/data/message/spell_effect_result.gleam",
      "src/genesis_prime/data/message/spell_effect_tick.gleam",
      "src/genesis_prime/data/message/spell_failed.gleam",
      "src/genesis_prime/data/message/spell_finished.gleam",
      "src/genesis_prime/data/message/spell_go.gleam",
      "src/genesis_prime/data/message/spell_hit_entry.gleam",
      "src/genesis_prime/data/message/spell_initial_position.gleam",
      "src/genesis_prime/data/message/spell_miss.gleam",
      "src/genesis_prime/data/message/spell_missed.gleam",
      "src/genesis_prime/data/message/spell_missile_info.gleam",
      "src/genesis_prime/data/message/spell_position.gleam",
      "src/genesis_prime/data/message/spell_stack_removed.gleam",
      "src/genesis_prime/data/message/spell_started.gleam",
      "src/genesis_prime/data/message/spell_target_info.gleam",
      "src/genesis_prime/data/message/spell_targets_removed.gleam",
      "src/genesis_prime/data/message/spell_telegraph_position.gleam",
      "src/genesis_prime/data/message/spell_threshold_closed.gleam",
      "src/genesis_prime/data/message/spell_threshold_ended.gleam",
      "src/genesis_prime/data/message/spell_threshold_index.gleam",
      "src/genesis_prime/data/message/spell_threshold_opened.gleam",
      "src/genesis_prime/data/message/spell_update.gleam",
      "src/genesis_prime/data/message/sprint.gleam",
      "src/genesis_prime/data/message/start_movement.gleam",
      "src/genesis_prime/data/message/static_unit_type.gleam",
      "src/genesis_prime/data/message/statistic_event.gleam",
      "src/genesis_prime/data/message/stuck_recall.gleam",
      "src/genesis_prime/data/message/supply_satchel_move_in.gleam",
      "src/genesis_prime/data/message/supply_satchel_move_out.gleam",
      "src/genesis_prime/data/message/supply_satchel_update.gleam",
      "src/genesis_prime/data/message/take_loot.gleam",
      "src/genesis_prime/data/message/take_me_home_request.gleam",
      "src/genesis_prime/data/message/terrain_loaded.gleam",
      "src/genesis_prime/data/message/text_group.gleam",
      "src/genesis_prime/data/message/title_show_request.gleam",
      "src/genesis_prime/data/message/toggle_weapons.gleam",
      "src/genesis_prime/data/message/trade_cancel.gleam",
      "src/genesis_prime/data/message/tradeskill_craft.gleam",
      "src/genesis_prime/data/message/tradeskill_craft_result.gleam",
      "src/genesis_prime/data/message/tradeskill_learn.gleam",
      "src/genesis_prime/data/message/tradeskill_update.gleam",
      "src/genesis_prime/data/message/unit_cc_state_applied.gleam",
      "src/genesis_prime/data/message/unit_cc_state_ended.gleam",
      "src/genesis_prime/data/message/unit_combat_state.gleam",
      "src/genesis_prime/data/message/unit_create_bind_point.gleam",
      "src/genesis_prime/data/message/unit_create_cast.gleam",
      "src/genesis_prime/data/message/unit_create_creature.gleam",
      "src/genesis_prime/data/message/unit_create_door.gleam",
      "src/genesis_prime/data/message/unit_create_ghost.gleam",
      "src/genesis_prime/data/message/unit_create_mailbox.gleam",
      "src/genesis_prime/data/message/unit_create_pinata.gleam",
      "src/genesis_prime/data/message/unit_create_player.gleam",
      "src/genesis_prime/data/message/unit_create_portal.gleam",
      "src/genesis_prime/data/message/unit_create_static.gleam",
      "src/genesis_prime/data/message/unit_create_tail.gleam",
      "src/genesis_prime/data/message/unit_death_state.gleam",
      "src/genesis_prime/data/message/unit_destroyed.gleam",
      "src/genesis_prime/data/message/unit_dialog_open.gleam",
      "src/genesis_prime/data/message/unit_float_stat_changed.gleam",
      "src/genesis_prime/data/message/unit_health.gleam",
      "src/genesis_prime/data/message/unit_is_player.gleam",
      "src/genesis_prime/data/message/unit_item_visuals_changed.gleam",
      "src/genesis_prime/data/message/unit_movement.gleam",
      "src/genesis_prime/data/message/unit_position_command.gleam",
      "src/genesis_prime/data/message/unit_properties_changed.gleam",
      "src/genesis_prime/data/message/unit_property.gleam",
      "src/genesis_prime/data/message/unit_stat.gleam",
      "src/genesis_prime/data/message/unit_stat_absorption.gleam",
      "src/genesis_prime/data/message/unit_stat_change.gleam",
      "src/genesis_prime/data/message/unit_stat_changed.gleam",
      "src/genesis_prime/data/message/unit_stat_float.gleam",
      "src/genesis_prime/data/message/unit_stat_integer.gleam",
      "src/genesis_prime/data/message/unit_stat_interrupt_armor.gleam",
      "src/genesis_prime/data/message/unit_stat_level.gleam",
      "src/genesis_prime/data/message/unit_stat_sheathed.gleam",
      "src/genesis_prime/data/message/unit_stat_shield.gleam",
      "src/genesis_prime/data/message/unit_stat_value.gleam",
      "src/genesis_prime/data/message/unit_stealth.gleam",
      "src/genesis_prime/data/message/unit_tag.gleam",
      "src/genesis_prime/data/message/unit_target.gleam",
      "src/genesis_prime/data/message/unit_tether_anchor.gleam",
      "src/genesis_prime/data/message/unit_threat.gleam",
      "src/genesis_prime/data/message/unit_title.gleam",
      "src/genesis_prime/data/message/vendor_buyback.gleam",
      "src/genesis_prime/data/message/vendor_item.gleam",
      "src/genesis_prime/data/message/vendor_items.gleam",
      "src/genesis_prime/data/message/vendor_price_slot.gleam",
      "src/genesis_prime/data/message/vendor_purchase.gleam",
      "src/genesis_prime/data/message/vendor_sale.gleam",
      "src/genesis_prime/data/message/vendor_sell_junk.gleam",
      "src/genesis_prime/data/message/vendor_tab.gleam",
      "src/genesis_prime/data/message/watchdog_report.gleam",
      "src/genesis_prime/data/message/whisper_failed.gleam",
      "src/genesis_prime/data/message/world_entry_options.gleam",
      "src/genesis_prime/data/message/world_loading_screen_shown.gleam",
      "src/genesis_prime/data/message/world_message.gleam",
      "src/genesis_prime/data/message/world_zone_changed.gleam",
    ]
    as "the schema holds the 13 Milestone 1 messages of the issue and the 2 records inside the realm list, the 21 messages and 5 records of character select and entering the world, the network layer's 3 messages (ping, pong and close notice), the auth server's login refusal 0x63d, the 5 modules of the named values (the disconnect reasons, the create results, the play refusals, the delete results and the rename results), the 6 messages of the player moving that the client sends (0x637, 0x63a, 0xd5, 0x63b, 0xfb and 0xfc) with the union of the 30 movement commands, the 29 records its kinds read (kind 2 is the unit position command of 0x262) and the 2 records of their lists of vectors, the union of the two movement commands the server writes in 0x262 (kinds 2 and 14), the player's dash 0x15c, dash press 0xde, sprint key 0x17e and weapons toggle 0x177, the account's premium tier 0x97f and entitlements 0x968 with the record of one held entitlement, the account's currency totals 0x966 with the record of one total and one total changed 0x967, the 8 chat messages (0x1c3, 0x1d4, 0x1c2, 0x1c8, 0x1d3, 0x1d9, 0x1bc and 0x1da) with the union of the chat formats the client's reader takes (the 12 types, with the 12 records of their data) and the module of the chat results' named values, the 27 messages of combat core (the press 0x9a, the activate cast 0x97, the ability item 0x111, the ability tiers 0x1a0, the action set 0x19d, a creature's and a ghost's 0x262, the cast messages 0x7fc, 0x7fd, 0x7ff, 0x7f4, 0x7fe and 0x801, the cast taken off units 0x811 and the stack removed 0x813, the threshold messages 0x814 to 0x817, health 0x937 and 0x92f, a stat 0x938 and a float stat 0x935, the properties changed 0x93a, death 0x88c, threat 0x908 and 0x90a, combat 0x89a, the resurrection window 0x1b3 and choice 0x15a, and the combat log 0x247), the tick of a periodic effect 0x7f8, the unit stealth 0x8f5 with the combat log record of type 24, the one of type 18 (an immunity), the one of type 19 (an interrupt) and the one of type 14 (interrupt armor lost), the tether anchor 0x881, the unit's item visuals changed 0x933 (with the item visual record the 0x262's list also holds), the player character's own state 0x25e with the records of its items, reputations, pets and entitlements, with the records and unions inside them, the kind 4 path of the unit's move, the one record of the tail every unit create ends with and the union of a stat's two forms with their two records, and the modules of the named values (the cast results, the combat results and the damage types), the 13 reports and requests the client sends and the server drops (genesis_prime/link/dropped), the quest log 0x35f with the records of its completed, known and active quests and the periodic reset 0x362, the experience gained 0x1ac with the level form of a stat's value, the vendor's window 0x90b with the records of its tab, item and price slot, the buyback list 0xbc, the entry added 0xba with its record and the entry removed 0xbd, the credits' new total 0x919, the reputation change 0x1a5, the learned crafting recipe 0x85f, the tradeskill entry 0x860, the press of Craft at a station 0x852 and its result 0x853, the vendor purchase 0xbe, the vendor sale 0x166, the sale of junk 0x167 and the buy back 0xbb and the generic error 0x106, the cast's client-side interaction answer 0x805 with its result values, the bind at a Transmat Terminal (the client's cast 0x98, the server's bind point 0x16d and the 0x262 of a bind point), the Stuck window's recall press 0x831 with the module of its named actions, the spell update 0x17b that makes the Recall frame redraw, the two frames of an in-world move only the server writes (the loading screen shown 0x83c and the control withdrawn 0x639), the friendship list 0x3be with the record of its entry, the player's own account status 0x3a6 and the module of the presence states, the 3 friendship messages the client sends to add and remove an entry (0x3b4, 0x3c1 and 0x3c2) and the 4 the server sends to add one, remove one, answer a request and change an entry's type (0x3b5 with the entry record of the list, 0x3c3, 0x3c4 and 0x3cb), the owned titles 0x18b with the record of its entry, the owned title 0x18a, the title shown on a unit 0x189 and the client's request to show a title 0x78e, the path experience 0x1aa, the character info request 0x597 with its short answer 0x598 and full answer 0x599, the achievement list 0xae with the record of its entry, the housing basics 0x10e, the residences 0x4df with the record of its entry, the plots of one residence 0x4e1 with the record of its entry, the housing result 0x536 and the client's take-me-home request 0x52e, the 2 path messages the client sends to change and unlock a path (0x6b2 and 0x6bd) and the 2 the server answers with (0x6b3 and 0x6be), the daily login window's state 0x96e, the account operation result 0x970 and the 2 requests the client sends to claim the daily login rewards 0x78f and the premium lockbox key 0x79e, the generic unlock request 0x400, list 0x981, added 0x982 and result 0x985, the supply satchel's count of one material 0x199, the Challenge log's 5 messages and the reward track update 0x7cd (the records 0xc7 with the record of one challenge, the event 0xc6, the client's choice 0xc5 and the share 0xa9 and its expiry 0xaa), the group messages (the 7 the client sends: invite 0x416, join request 0x422, invite answer 0x41a, disband 0x42b, leave 0x428, promote 0x446 and join-request answer 0x453, and the 11 the server sends: 0x41f, 0x41d, 0x424, 0x456, 0x427, 0x405, 0x450, 0x42d, 0x447, 0x443 and 0x437) with their 7 records and 3 named-value modules, the 15 guild messages (0x481, 0x490, 0x4b1, 0x491, 0x493, 0x497, 0x4a0, 0x4a3, 0x4a2, 0x4ae, 0x4ac, 0x495, 0x4c9, 0x4ca and 0x4c5) with the 7 records inside them and the 2 modules of the guild operations and results, the 6 plain mail messages (the 3 the client sends: send 0x168, open 0x122 and delete 0x11e, and the 3 the server sends: the inbox 0x5a3, the result 0x5a2 and the deleted mail 0x5a7) with the 2 records inside the inbox (its entry and an attachment), and the client message module that decodes every message the client sends by its number"
}

pub fn the_committed_codec_is_what_the_schema_generates_test() -> Nil {
  use <- owned_test.run(10_000)
  assert message_generator.mismatches(generated(), committed()) == []
    as "CLAUDE.md: the codec is generated and never edited by hand; run `gleam run -m tools/generate_messages`"
}

pub fn generated_codecs_are_current_and_fact_records_name_the_three_messages_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x0597, "character_info_request", message_schema.ClientToServer),
    #(0x0598, "character_info_short_answer", message_schema.ServerToClient),
    #(0x0599, "character_info_full_answer", message_schema.ServerToClient),
  ])
}

pub fn generated_codecs_are_current_and_fact_records_name_the_seven_messages_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x03B4, "friendship_add_request", message_schema.ClientToServer),
    #(0x03C1, "friendship_remove_by_identity", message_schema.ClientToServer),
    #(0x03C2, "friendship_remove_by_name", message_schema.ClientToServer),
    #(0x03B5, "friendship_added", message_schema.ServerToClient),
    #(0x03C3, "friendship_removed", message_schema.ServerToClient),
    #(0x03C4, "friendship_result", message_schema.ServerToClient),
    #(0x03CB, "friendship_type_changed", message_schema.ServerToClient),
    #(0x03C9, "friendship_note_changed", message_schema.ServerToClient),
  ])
}

pub fn generated_codecs_are_current_and_fact_records_name_the_four_messages_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x018B, "owned_titles", message_schema.ServerToClient),
    #(0x018A, "owned_title_update", message_schema.ServerToClient),
    #(0x0189, "unit_title", message_schema.ServerToClient),
    #(0x078E, "title_show_request", message_schema.ClientToServer),
  ])
  assert_record_names_facts("owned_title_entry")
}

pub fn generated_codecs_are_current_and_every_housing_field_is_named_or_open_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x010E, "housing_basics", message_schema.ServerToClient),
    #(0x04DF, "housing_residences", message_schema.ServerToClient),
    #(0x04E1, "housing_plots", message_schema.ServerToClient),
    #(0x0536, "housing_result", message_schema.ServerToClient),
  ])
  assert_empty_body_codec_current_and_facts_named(#(
    0x052E,
    "take_me_home_request",
    message_schema.ClientToServer,
  ))
  assert_record_names_facts("housing_residence")
  assert_record_names_facts("housing_plot")
}

pub fn generated_codecs_are_current_and_the_0x1aa_entry_cites_fact_records_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x01AA, "path_experience", message_schema.ServerToClient),
  ])
}

pub fn every_refund_field_of_the_item_record_is_named_and_traced_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("gaps")
  // The record's whole codec is the generator's output. Its other open fields carry their own
  // questions, so only the refund fields are checked for their records below.
  assert file_named(committed(), "shared_item.gleam")
    == file_named(generated(), "shared_item.gleam")
    as "the committed item record codec is the generator's output"
  let assert Ok(text) = simplifile.read(message_generator.schema_path)
    as "the schema file reads"
  let assert Ok(schema) = message_schema.parse(text)
    as "the schema file is a schema"
  let assert Ok(record) =
    list.find(schema.records, fn(record) { record.name == "shared_item" })
    as "the schema holds the item record"
  // The window and the two price entries are what the client's copy 0x140569d30 reads: a
  // nonzero window starts the deadline and keeps the entries of kind 1, 2 and 3.
  let refund_fields = [
    "refund_window_ms",
    "refund_cost_0_kind",
    "refund_cost_0_value_a",
    "refund_cost_0_value_b",
    "refund_cost_1_kind",
    "refund_cost_1_value_a",
    "refund_cost_1_value_b",
  ]
  list.each(refund_fields, fn(name) {
    let assert Ok(field) =
      list.find(record.fields, fn(field) { field.name == name })
      as { name <> " is a field of the item record" }
    assert field.open == None
      as {
        name <> " is traced, not open: the server sends a window and a price"
      }
    assert field.named_by == Some("0x140569d30.refund")
      as {
        name <> " is named by the record of the client's copy that reads it"
      }
    assert fact_file.statement(record: "0x140569d30.refund") |> result.is_ok
      as "the record of the copy is in the fact file"
  })
  assert !list.any(shared_item.gaps(), fn(entry) {
    string.contains(entry.missing, "refund")
  })
    as "no gap says the window's length or its price is unread"
}

pub fn generated_codecs_are_current_and_every_path_field_is_named_test() -> Nil {
  use <- owned_test.run(10_000)
  assert_codecs_current_and_facts_named([
    #(0x06B2, "path_change_request", message_schema.ClientToServer),
    #(0x06B3, "path_change_result", message_schema.ServerToClient),
    #(0x06BD, "path_unlock_request", message_schema.ClientToServer),
    #(0x06BE, "path_unlock_result", message_schema.ServerToClient),
  ])
  // Every field of the four is traced by a record: none is open, and each is the one the client's
  // writer or reader gives, in its order.
  let assert Ok(text) = simplifile.read(message_generator.schema_path)
    as "the schema file reads"
  let assert Ok(schema) = message_schema.parse(text)
    as "the schema file is a schema"
  list.each(
    [
      #(0x06B2, ["path", "pays_to_skip_cooldown"]),
      #(0x06B3, ["result"]),
      #(0x06BD, ["path"]),
      #(0x06BE, ["result", "unlocked_paths"]),
    ],
    fn(expected) {
      let #(id, names) = expected
      let assert Ok(message) =
        list.find(schema.messages, fn(message) { message.id == id })
        as "the schema holds the message"
      assert list.map(message.fields, fn(field) { field.name }) == names
        as { message.name <> " holds the fields of the client's code" }
      list.each(message.fields, fn(field) {
        assert field.open == None as { field.name <> " is traced, not open" }
        assert option.is_some(field.named_by)
          as { field.name <> " names the record that traces it" }
      })
    },
  )
}

/// Checks that the committed codec is the generator's output, and that each expected message has
/// its entry in the schema (its name, the way it travels and its fields) with evidence keys that
/// are records of the fact file.
fn assert_codecs_current_and_facts_named(
  expected expected: List(#(Int, String, message_schema.Direction)),
) -> Nil {
  assert_codecs_current_and_facts_named_with(expected:, empty_body: False)
}

/// The same check for a message whose body the client's writer leaves empty: its entry has no
/// field, and so no field to name.
fn assert_empty_body_codec_current_and_facts_named(
  expected expected: #(Int, String, message_schema.Direction),
) -> Nil {
  assert_codecs_current_and_facts_named_with(
    expected: [expected],
    empty_body: True,
  )
}

fn assert_codecs_current_and_facts_named_with(
  expected expected: List(#(Int, String, message_schema.Direction)),
  empty_body empty_body: Bool,
) -> Nil {
  assert message_generator.mismatches(generated(), committed()) == []
    as "CLAUDE.md: the codec is generated and never edited by hand; run `gleam run -m tools/generate_messages`"
  let assert Ok(text) = simplifile.read(message_generator.schema_path)
    as "the schema file reads"
  let assert Ok(schema) = message_schema.parse(text)
    as "the schema file is a schema"
  list.each(expected, fn(expected) {
    let #(id, name, direction) = expected
    let label = name <> " (0x" <> int.to_base16(id) <> ")"
    let assert Ok(message) =
      list.find(schema.messages, fn(message) { message.id == id })
      as { "the schema holds an entry for " <> label }
    assert message.name == name as { label <> " has this name" }
    assert message.direction == direction
      as { label <> " travels the way the client's code shows" }
    assert fact_file.statement(record: message.evidence)
      |> result.is_ok
      as { label <> ": its evidence key is a record of the fact file" }
    case empty_body {
      True -> {
        assert message.fields == [] as { label <> " has an empty body" }
      }
      False -> {
        assert message.fields != [] as { label <> " has fields" }
        list.each(message.fields, assert_field_names_facts(label:, field: _))
      }
    }
    let generated_file = file_named(generated(), name <> ".gleam")
    assert file_named(committed(), name <> ".gleam") == generated_file
      as { label <> ": the committed codec is the generator's output" }
    assert string.starts_with(
      generated_file.text,
      message_generator.generated_marker,
    )
      as { label <> ": the codec carries the generated marker" }
  })
}

/// Checks that a field names its evidence and is either traced or open: a traced field names the
/// record that says what it is, an open one carries its question; the schema parser refuses both.
/// Each key named is a record of the fact file.
fn assert_field_names_facts(
  label label: String,
  field field: message_schema.Field,
) -> Nil {
  let field_label = label <> " field " <> field.name
  let assert Some(evidence) = field.evidence
    as { field_label <> " names its evidence" }
  assert fact_file.statement(record: evidence) |> result.is_ok
    as { field_label <> ": its evidence key is a record of the fact file" }
  case field.open {
    Some(question) -> {
      assert string.ends_with(question, ").")
        as {
          field_label
          <> ": its open question ends with the record it asks about"
        }
    }
    None -> {
      let assert Some(named_by) = field.named_by
        as { field_label <> " names the record that says what it is" }
      assert fact_file.statement(record: named_by) |> result.is_ok
        as { field_label <> ": its named_by key is a record of the fact file" }
    }
  }
}

/// Checks that a record of the schema has its evidence key and each field's keys in the fact file.
fn assert_record_names_facts(name name: String) -> Nil {
  let assert Ok(text) = simplifile.read(message_generator.schema_path)
    as "the schema file reads"
  let assert Ok(schema) = message_schema.parse(text)
    as "the schema file is a schema"
  let label = "record " <> name
  let assert Ok(record) =
    list.find(schema.records, fn(record) { record.name == name })
    as { "the schema holds " <> label }
  assert fact_file.statement(record: record.evidence)
    |> result.is_ok
    as { label <> ": its evidence key is a record of the fact file" }
  assert record.fields != [] as { label <> " has fields" }
  list.each(record.fields, assert_field_names_facts(label:, field: _))
  let generated_file = file_named(generated(), name <> ".gleam")
  assert file_named(committed(), name <> ".gleam") == generated_file
    as { label <> ": the committed codec is the generator's output" }
}

pub fn a_planted_hand_edit_to_a_generated_file_is_a_mismatch_test() -> Nil {
  use <- owned_test.run(10_000)
  let files = generated()
  let target = file_named(files, "server_hello.gleam")
  let edited =
    list.map(files, fn(file) {
      case file == target {
        True -> GeneratedFile(..file, text: file.text <> "\n// a hand edit\n")
        False -> file
      }
    })
  assert message_generator.mismatches(files, edited) == [Edited(target.path)]
    as "a committed file that differs from the generated text is named"
  let narrowed =
    list.map(files, fn(file) {
      case file == target {
        True ->
          GeneratedFile(
            ..file,
            text: string.replace(
              file.text,
              "\"unread_7\", message.unread_7, 5)",
              "\"unread_7\", message.unread_7, 6)",
            ),
          )
        False -> file
      }
    })
  assert narrowed != files
    as "the planted edit changes a field's width in the generated text"
  assert message_generator.mismatches(files, narrowed) == [Edited(target.path)]
    as "a one-digit edit to a width is seen"
}

pub fn a_generated_file_that_is_not_committed_is_a_mismatch_test() -> Nil {
  use <- owned_test.run(10_000)
  let files = generated()
  let target = file_named(files, "realm_list.gleam")
  let without = list.filter(files, fn(file) { file != target })
  assert message_generator.mismatches(files, without) == [Missing(target.path)]
    as "a file the schema generates and the repository lacks is named"
}

pub fn a_committed_generated_file_the_schema_no_longer_generates_is_a_mismatch_test() -> Nil {
  use <- owned_test.run(10_000)
  let files = generated()
  let old =
    GeneratedFile(
      path: "src/genesis_prime/data/message/removed_message.gleam",
      text: message_generator.generated_marker <> " from an older schema\n",
    )
  assert message_generator.mismatches(files, [old, ..files])
    == [Stale(old.path)]
    as "a generated file with no message or record in the schema is named"
}

pub fn a_hand_written_module_beside_the_generated_ones_is_not_a_mismatch_test() -> Nil {
  use <- owned_test.run(10_000)
  let files = generated()
  let hand_written =
    GeneratedFile(
      path: "src/genesis_prime/data/message/bit_stream.gleam",
      text: "//// How a message body is written and read.\n",
    )
  assert message_generator.mismatches(files, [hand_written, ..files]) == []
    as "only files that carry the generated marker are compared"
}

pub fn a_generated_encoder_states_the_width_of_every_field_test() -> Nil {
  use <- owned_test.run(10_000)
  let text = file_named(generated(), "server_hello.gleam").text
  assert string.contains(
    text,
    "bit_stream.write_unsigned(\"build\", message.build, 32)",
  )
    as "ReadMessage0003Body 0x1400a9140: the build is 32 bits, written in the code"
  assert string.contains(
    text,
    "bit_stream.write_unsigned(\"unread_5\", message.unread_5, 64)",
  )
    as "ReadMessage0003Body 0x1400a9140: the fifth value is 64 bits"
  assert string.contains(
    text,
    "bit_stream.write_unsigned(\"unread_7\", message.unread_7, 5)",
  )
    as "ReadMessage0003Body 0x1400a9140: the seventh value is 5 bits"
  assert string.contains(text, "bit_stream.read_unsigned(reader, 5)")
    as "the reader states the same width"
}

/// `opcode.0xca`: the client's reader (0x14008de20) takes the item's guid as a 64-bit value
/// and then 32 bits for the charges, so the body is those 96 bits, low byte first, and
/// nothing else. No recording holds the message.
pub fn item_charges_changed_reads_in_the_client_order_test() -> Nil {
  use <- owned_test.run(5000)
  let body = <<0x0123_4567_89AB_CDEF:64-little, 99:32-little>>
  assert item_charges_changed.decode(body)
    == Ok(ItemChargesChanged(item_guid: 0x0123_4567_89AB_CDEF, charges: 99))
    as "the guid is the first 64 bits and the charges the next 32"
  assert item_charges_changed.encode(ItemChargesChanged(
      item_guid: 0x0123_4567_89AB_CDEF,
      charges: 99,
    ))
    == Ok(body)
    as "the message writes the same bits"
  assert result.is_error(
    item_charges_changed.decode(<<
      0x0123_4567_89AB_CDEF:64-little,
      99:31-little,
    >>),
  )
    as "a body one bit short is refused"
}

/// `opcode.0x567.reader`: the client's reader (0x1400a48d0) takes the item's guid as a
/// 64-bit value and then 8 bits for the flags, so the body is those 72 bits, low byte first,
/// and nothing else. No recording holds the message.
pub fn item_flags_changed_reads_in_the_client_order_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([0x09, 0xFF], fn(flags) {
    let body = <<0x0123_4567_89AB_CDEF:64-little, flags:8>>
    assert item_flags_changed.decode(body)
      == Ok(ItemFlagsChanged(
        item_guid: 0x0123_4567_89AB_CDEF,
        item_flags: flags,
      ))
      as "the guid is the first 64 bits and the flags the next 8"
    assert item_flags_changed.encode(ItemFlagsChanged(
        item_guid: 0x0123_4567_89AB_CDEF,
        item_flags: flags,
      ))
      == Ok(body)
      as "the message writes the same bits"
  })
  assert result.is_error(
    item_flags_changed.decode(<<0x0123_4567_89AB_CDEF:64-little, 9:7>>),
  )
    as "a body one bit short is refused"
}

/// `table_rows -- Spell4CastResult 25`: the result 25 is ItemCharges; the values around it
/// that the schema names keep their numbers (22 ItemBad, 26 ItemTooHighLevel).
pub fn cast_result_25_is_item_charges_test() -> Nil {
  use <- owned_test.run(5000)
  assert cast_result.from_value(25) == cast_result.ItemCharges
    as "the value 25 names ItemCharges"
  assert cast_result.to_value(cast_result.ItemCharges) == 25
  assert cast_result.from_value(22) == cast_result.ItemBad
    && cast_result.from_value(26) == cast_result.ItemTooHighLevel
    as "the named neighbours are unchanged"
}

/// `opcode.0x169`: the client's reader (0x14007a040) takes two 32-bit values, the points to
/// spend and then the total, low byte first, and nothing else. No recording holds the
/// message, so the bodies are written by hand from the reader's layout, with fields that
/// differ so a swap fails.
pub fn the_ability_points_are_the_points_to_spend_then_the_total_in_32_bits_each_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(
        "both zero",
        <<0:32-little, 0:32-little>>,
        AbilityPoints(ability_points: 0, total_ability_points: 0),
      ),
      #(
        "3 to spend of 41",
        <<3, 0, 0, 0, 41, 0, 0, 0>>,
        AbilityPoints(ability_points: 3, total_ability_points: 41),
      ),
      #(
        "the total fills its 32 bits",
        <<1, 0, 0, 0, 4, 3, 2, 1>>,
        AbilityPoints(ability_points: 1, total_ability_points: 0x01020304),
      ),
    ],
    fn(case_) {
      let #(name, body, value) = case_
      message_support.assert_codec(
        name:,
        body:,
        value:,
        encode: ability_points.encode,
        decode: ability_points.decode,
      )
    },
  )
}

/// `opcode.0x7a5`: the client's writer (`WriteUint32Body 0x14007d010`) writes one 32-bit
/// level, low byte first, and the client has no reader, so no body is received. The writer's
/// emulator vector is the one `vector.opcode.0x7df.body` holds, since the same writer
/// serves 0x07DF.
pub fn the_replay_level_up_is_one_32_bit_level_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #("level 4", <<4, 0, 0, 0>>, 4),
      #("level 50, the highest the unlocks window lists", <<0x32, 0, 0, 0>>, 50),
      #("byte order: the low byte comes first", <<4, 3, 2, 1>>, 0x01020304),
      #("the largest of 32 bits", <<0xFF, 0xFF, 0xFF, 0xFF>>, 0xFFFFFFFF),
    ],
    fn(case_) {
      let #(name, body, level) = case_
      message_support.assert_codec(
        name:,
        body:,
        value: ReplayLevelUp(level:),
        encode: replay_level_up.encode,
        decode: replay_level_up.decode,
      )
    },
  )
  assert replay_level_up.decode(<<>>) == Error(bit_stream.EndOfData)
    as "an empty body ends inside the level"
  assert replay_level_up.decode(<<4, 0, 0>>) == Error(bit_stream.EndOfData)
    as "three bytes end inside the 32-bit level"
  assert replay_level_up.decode(<<4, 0, 0, 0, 0>>)
    == Error(bit_stream.TrailingBytes(count: 1))
    as "the client's writer adds 32 bits, so a body of five bytes is longer than any the client writes"
}

/// The `gaps()` of each generated module the schema gives gaps, by the module's name.
fn generated_gaps() -> List(#(String, List(gap.Entry))) {
  [
    #("achievement_list", achievement_list.gaps()),
    #("movement_kind_4", movement_kind_4.gaps()),
    #("movement_path", movement_path.gaps()),
    #("movement_timed_path", movement_timed_path.gaps()),
    #("professions_list", professions_list.gaps()),
    #("quest_log", quest_log.gaps()),
    #("reward_property_integer", reward_property_integer.gaps()),
    #("shared_item", shared_item.gaps()),
    #("spell_damage_description", spell_damage_description.gaps()),
    #("spell_missed", spell_missed.gaps()),
    #("spell_started", spell_started.gaps()),
    #("vendor_items", vendor_items.gaps()),
  ]
}

pub fn the_committed_message_modules_equal_the_generator_output_and_hold_each_schema_gap_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("gaps")
  assert message_generator.mismatches(generated(), committed()) == []
    as "regeneration of the real schema reproduces every committed module"
  let assert Ok(text) = simplifile.read(message_generator.schema_path)
    as "the schema file reads"
  let assert Ok(schema) = message_schema.parse(text)
    as "the schema file is a schema"
  let schema_gaps =
    list.append(
      list.map(schema.messages, fn(message) { #(message.name, message.gaps) }),
      list.map(schema.records, fn(record) { #(record.name, record.gaps) }),
    )
    |> list.filter(fn(named) { named.1 != [] })
  assert list.sort(list.map(schema_gaps, fn(named) { named.0 }), string.compare)
    == list.sort(
      list.map(generated_gaps(), fn(named) { named.0 }),
      string.compare,
    )
    as "the modules this test checks are the messages and records the schema lists gaps for"
  list.each(schema_gaps, fn(named) {
    let #(name, schema_entries) = named
    let assert Ok(#(_, module_entries)) =
      list.find(generated_gaps(), fn(found) { found.0 == name })
      as { "the test lists the gaps of " <> name }
    assert module_entries
      == list.map(schema_entries, fn(entry) {
        gap.Entry(area: entry.area, missing: entry.missing)
      })
      as { name <> "'s gaps() holds the schema's entries, in order" }
  })
}

/// The numbers 1 to `most`.
fn counted(most: Int) -> List(Int) {
  list.index_map(list.repeat(Nil, most), fn(_, index) { index + 1 })
}

fn casts_encoded(
  casts: List(UnitCreateCast),
) -> Result(BitArray, bit_stream.EncodeError) {
  bit_stream.new_writer()
  |> bit_stream.write_array("casts", casts, 9, unit_create_cast.write)
  |> bit_stream.finish
}

fn casts_decoded(
  body: BitArray,
) -> Result(List(UnitCreateCast), bit_stream.DecodeError) {
  let reader = bit_stream.new_reader(body)
  use #(casts, reader) <- result.try(bit_stream.read_array(
    reader,
    9,
    unit_create_cast.read,
  ))
  use Nil <- result.map(bit_stream.finish_reading(reader))
  casts
}

/// One entry of the 0x262 cast list in the order `ReadUnitCreateCast
/// 0x140094bf0` reads it: caster 32, primary target 32, cast id 32, Spell4 id
/// 18, one bit, a count of 32 bits and the target infos, a count of 8 bits and
/// the initial positions, a count of 8 bits and the telegraph positions.
fn cast_bits(
  cast_id cast_id: Int,
  started started: Int,
  targets targets: List(List(#(Int, Int))),
) -> List(#(Int, Int)) {
  list.flatten([
    [
      #(32, 21),
      #(32, 22),
      #(32, cast_id),
      #(18, 32_893),
      #(1, started),
      #(32, list.length(targets)),
    ],
    list.flatten(targets),
    [#(8, 0), #(8, 0)],
  ])
}

fn cast_of(
  cast_id cast_id: Int,
  started started: Int,
  targets targets: List(SpellTargetInfo),
) -> UnitCreateCast {
  UnitCreateCast(
    caster_unit_id: 21,
    primary_target_unit_id: 22,
    cast_id:,
    spell4_id: 32_893,
    started:,
    targets:,
    initial_positions: [],
    telegraph_positions: [],
  )
}

/// A target info as `ReadSpellTargetInfo 0x140094aa0` reads it, each effect
/// an id of 19 bits, an instance id, a delay and a lifetime of 32 bits and a
/// result of kind 0 with its one bit (`0x140094890`).
fn target_bits(unit_id: Int, effects: List(Int)) -> List(#(Int, Int)) {
  list.flatten([
    [
      #(32, unit_id),
      #(8, 1),
      #(8, 0),
      #(16, 1),
      #(4, 2),
      #(8, list.length(effects)),
    ],
    list.flat_map(effects, fn(effect_id) {
      [#(19, effect_id), #(32, 1), #(32, 0), #(32, 4000), #(2, 0), #(1, 0)]
    }),
  ])
}

fn target_of(unit_id: Int, effects: List(Int)) -> SpellTargetInfo {
  SpellTargetInfo(
    unit_id:,
    index: 1,
    flags: 0,
    instance_count: 1,
    combat_result: combat_result.Hit,
    effects: list.map(effects, fn(effect_id) {
      SpellEffectInfo(
        spell4_effects_id: effect_id,
        instance_id: 1,
        delay_ms: 0,
        lifetime_ms: 4000,
        result: spell_effect_result.Bit(SpellEffectBit(unread_2: 0)),
      )
    }),
  )
}

/// `opcode.0x262.casts`: the list is a 9-bit count and its entries in the
/// reader's order, so 511 entries are the most it can hold. The codec refuses
/// no cast id 0: the schema has no kind for it, and `unit_casts.entry_of` and
/// the viewer's filter do.
pub fn unit_create_casts_codec_test() -> Nil {
  use <- owned_test.run(10_000)
  let many = counted(511)
  let rows = [
    #("no cast", [], [#(9, 0)]),
    #(
      "one cast with no target",
      [cast_of(cast_id: 7, started: 1, targets: [])],
      [#(9, 1), ..cast_bits(cast_id: 7, started: 1, targets: [])],
    ),
    #(
      "one cast with two targets of two effects each",
      [
        cast_of(cast_id: 7, started: 0, targets: [
          target_of(21, [100, 101]),
          target_of(33, [200, 201]),
        ]),
      ],
      [
        #(9, 1),
        ..cast_bits(cast_id: 7, started: 0, targets: [
          target_bits(21, [100, 101]),
          target_bits(33, [200, 201]),
        ])
      ],
    ),
    #(
      "three casts",
      [
        cast_of(cast_id: 3, started: 1, targets: []),
        cast_of(cast_id: 1, started: 0, targets: []),
        cast_of(cast_id: 2, started: 1, targets: []),
      ],
      list.flatten([
        [#(9, 3)],
        cast_bits(cast_id: 3, started: 1, targets: []),
        cast_bits(cast_id: 1, started: 0, targets: []),
        cast_bits(cast_id: 2, started: 1, targets: []),
      ]),
    ),
    #(
      "511 entries",
      list.map(many, fn(id) { cast_of(cast_id: id, started: 1, targets: []) }),
      [
        #(9, 511),
        ..list.flat_map(many, fn(id) {
          cast_bits(cast_id: id, started: 1, targets: [])
        })
      ],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, casts, bits) = row
    message_support.assert_codec(
      name:,
      body: message_support.packed(bits),
      value: casts,
      encode: casts_encoded,
      decode: casts_decoded,
    )
  })
  assert casts_encoded(
      list.map(counted(512), fn(id) {
        cast_of(cast_id: id, started: 1, targets: [])
      }),
    )
    == Error(bit_stream.ValueDoesNotFit(field: "casts", bits: 9, value: 512))
    as "512 entries do not fit the list's 9-bit count"
}

/// `opcode.0x262.casts`: a tail with any list of up to 511 entries, targets
/// and positions among them, reads back as written.
pub fn unit_create_tail_with_casts_roundtrips_test() -> Nil {
  use <- owned_test.run(60_000)
  let tail = game_connection_support.another_unit().tail
  use casts <- qcheck.given(
    qcheck.from_weighted_generators(
      #(9, qcheck.generic_list(cast_generator(), qcheck.bounded_int(0, 6))),
      [
        #(
          1,
          qcheck.map(cast_generator(), fn(cast) {
            list.repeat(cast, times: 511)
          }),
        ),
      ],
    ),
  )
  let assert Ok(body) =
    bit_stream.new_writer()
    |> unit_create_tail.write(unit_create_tail.UnitCreateTail(..tail, casts:))
    |> bit_stream.finish
    as "a list of up to 511 entries is within the 9-bit count"
  let assert Ok(#(read, reader)) =
    unit_create_tail.read(bit_stream.new_reader(body))
    as "the tail reads back"
  assert read.casts == casts as "the list reads back as written"
  assert bit_stream.finish_reading(reader) == Ok(Nil)
    as "the tail ends where the last field did"
}

fn cast_generator() -> qcheck.Generator(UnitCreateCast) {
  use cast_id <- qcheck.bind(qcheck.bounded_int(1, 0xFFFF_FFFF))
  use started <- qcheck.bind(qcheck.bounded_int(0, 1))
  use unit_ids <- qcheck.map(qcheck.generic_list(
    qcheck.bounded_int(1, 0xFFFF_FFFF),
    qcheck.bounded_int(0, 3),
  ))
  cast_of(
    cast_id:,
    started:,
    targets: list.index_map(unit_ids, fn(unit_id, index) {
      target_of(unit_id, counted(int.min(index + 1, 2)))
    }),
  )
}
