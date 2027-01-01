//// The real rows of the order cover: one row for the listed variants of a told type, with
//// the cover that names the test or the reason. `told` lists the types whose every variant
//// has a row (`rows`), `families` the other inputs of the relation table, which are read
//// from their types or, for the connection's timers, from the arms that tell them apart
//// (`family_rows`).
////
//// - `Order` names a test that sends the variant itself, written as the type's constructor
////   in the test or the test support it reaches (`order_coverage.breaches_of`), in the orders
////   it can arrive in.
//// - `Owner` names the test of the decision the variant's owner makes on it, among them the
////   variants the code under test sends and the test only drives, by a client's bytes or a
////   timer, and sees the effect of.
//// - `Independent` gives why the relation does not read the variant: the map relays a news
////   unread (it reads only `Appeared`, the first of a snapshot), and the creature's own
////   decisions on facts the stream delivered meet it in the creature's mailbox, each
////   stream input complete when delivered.

import code_rule/order_coverage.{type Row, Independent, Order, Owner, Row}
import code_rule/source.{type SourceFile}
import gleam/list
import gleam/string

const connection = "genesis_prime/unit/exchange"

const platform_connection = "genesis_prime/platform/socket/exchange"

const news = "genesis_prime/shared/unit/unit_news"

const map_message = "genesis_prime/map/message"

const creature = "genesis_prime/unit/creature/creature"

const fight = "genesis_prime/unit/creature/creature_fight"

const guard = "genesis_prime/unit/creature/creature_guard"

const the_connection = "genesis_prime/connection/connection"

/// The types whose every variant has a row in `rows`: `#(module, type name)`.
pub fn told() -> List(#(String, String)) {
  [
    #(connection, "StaySent"),
    #(news, "News"),
    #(map_message, "Notice"),
    #(map_message, "Delivered"),
    #(map_message, "Payload"),
    #(map_message, "Inbound"),
    #(map_message, "Landing"),
    #(creature, "Message"),
    #(map_message, "Told"),
    #(map_message, "CharacterTold"),
    #(map_message, "Message"),
  ]
}

const unread_news =
  "the map relays it unread, in the order its owner sent it, on the one broadcast path of every news but Appeared"

const only_the_map =
  "only the map sends it, from its own handlers, for static objects no owner process streams, so no other sender's fact orders against it"

const lifecycle_input =
  "the creature's shell turns the creature message of the same meaning into it, and that message has its row"

const own_decision =
  "the creature's own decision on facts the stream delivered, taken in the creature's mailbox where each stream input is complete when delivered"

const not_a_relation_fact =
  "it does not meet a relation fact and the map does not touch it, and it is held while an ask is out"

const fenced_ask =
  "a fenced lifecycle ask: its answer is taken as the ask's outcome and the map does not order it against a stream"

const a_read =
  "a look only reads: it changes nothing in the map and sends nothing to a unit or a creature, so no other input's effect depends on where it arrives, and its answer is the map as it is when the look is taken"

/// The rows for the types the map and the processes tell each other.
pub fn rows() -> List(Row) {
  list.flatten([
    stay_sent(),
    news_rows(),
    notice_rows(),
    delivered_rows(),
    payload_rows(),
    inbound_rows(),
    landing_rows(),
    creature_message_rows(),
    map_message_rows(),
  ])
}

fn stay_sent() -> List(Row) {
  [
    Row(
      module: connection,
      type_name: "StaySent",
      variants: ["SentByPlayer"],
      cover: Order(
        "shared/unit/player_streams_test.a_heal_the_map_accepted_before_its_caster_left_sight_is_applied_and_one_for_a_stay_the_player_left_after_the_map_accepted_it_is_dropped_at_the_connection_test",
      ),
    ),
    Row(
      module: connection,
      type_name: "StaySent",
      variants: ["SentByKill", "SentByPushOff", "SentByGather", "SentByTrader"],
      cover: Independent(
        "the unit registry finds a process by the address alone and never reads the kind of send, so a send to an earlier address meets no unit whatever its kind (the lookup is checked in world_map_registry_test.the_map_issues_each_address_once_and_the_unit_registry_holds_no_member_of_an_earlier_one_test)",
      ),
    ),
    Row(
      module: connection,
      type_name: "StaySent",
      variants: ["SentByLine"],
      cover: Owner("character/character_rows_c1_test.chat_rows_3_test"),
    ),
    Row(
      module: connection,
      type_name: "StaySent",
      variants: ["SentByPeer", "SentByMove"],
      cover: Independent(
        "the unit registry finds a process by the address alone and never reads the kind of send, so a send to an earlier address meets no unit whatever its kind (the lookup is checked in world_map_registry_test.the_map_issues_each_address_once_and_the_unit_registry_holds_no_member_of_an_earlier_one_test)",
      ),
    ),
    Row(
      module: connection,
      type_name: "StaySent",
      variants: ["SentByMap"],
      cover: Independent(
        "the unit registry finds a process by the address alone and never reads the kind of send, so a send to an earlier address meets no unit whatever its kind (the lookup is checked in world_map_registry_test.the_map_issues_each_address_once_and_the_unit_registry_holds_no_member_of_an_earlier_one_test)",
      ),
    ),
    Row(
      module: connection,
      type_name: "StaySent",
      variants: ["SentByFoe", "SentByTarget"],
      cover: Owner(
        "map/map_relay_test.a_relay_from_an_address_that_ended_is_not_admitted_by_the_map_test",
      ),
    ),
  ]
}

fn news_rows() -> List(Row) {
  [
    Row(
      module: news,
      type_name: "News",
      variants: ["PetAppeared"],
      cover: Owner(
        "map/owned_unit_test.a_later_viewer_and_one_awaiting_a_snapshot_each_get_owner_then_bot_once_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["Appeared"],
      cover: Owner(
        "shared/unit/player_streams_test.a_pair_is_shown_by_the_owners_snapshot_and_one_that_leaves_and_returns_is_two_generations_and_needs_a_new_snapshot_in_every_legal_order_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["CreatureAppeared", "Health"],
      cover: Owner(
        "shared/creature/legal_order_test.a_viewer_that_arrives_or_leaves_as_the_creature_expires_is_shown_one_picture_in_every_legal_order_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["Removed"],
      cover: Owner(
        "shared/creature/legal_order_test.a_viewer_that_arrives_or_leaves_as_the_creature_expires_is_shown_one_picture_in_every_legal_order_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["CastStarted", "CastWent", "HeldCastStarted"],
      cover: Owner(
        "shared/unit/player_streams_test.an_ally_start_is_taken_after_its_casters_start_at_every_viewer_in_every_legal_order_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["CastFinished"],
      cover: Owner(
        "shared/unit/player_streams_test.a_cast_finished_at_a_viewer_before_the_allys_start_through_the_maps_relays_is_written_the_finish_and_no_start_in_both_orders_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["FieldStood", "FieldGone"],
      cover: Owner(
        "unit/creature/creature_field_test.a_field_unit_goes_after_its_finish_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["HeldCastEnded"],
      cover: Owner(
        "root/game_connection_viewers_test.a_cast_an_ally_listed_is_ended_for_the_viewer_by_the_ally_only_when_its_caster_did_not_tell_the_viewer_the_cast_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["CastTicked", "CastTargetsRemoved"],
      cover: Owner(
        "root/game_connection_viewers_test.a_cast_the_viewer_holds_as_written_gets_its_casters_frames_a_cast_it_never_got_the_start_of_gets_none_and_a_borrowed_one_none_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["CastStackRemoved"],
      cover: Owner(
        "root/game_connection_lasting_test.a_viewer_writes_0x811_and_0x813_only_for_a_cast_whose_start_it_wrote_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["DrainLogged"],
      cover: Owner(
        "unit/combat_log_options_test.a_viewer_reads_another_players_drain_unless_its_options_hide_it_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["CasterRestrictionApplied", "CasterRestrictionEnded"],
      cover: Owner(
        "root/game_connection_viewers_test.a_casters_own_restriction_news_is_written_only_for_a_cast_held_as_written_and_its_end_only_for_an_instance_the_picture_holds_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["CrowdControlApplied", "CrowdControlEnded"],
      cover: Owner(
        "root/game_connection_viewers_test.a_shown_units_crowd_control_news_is_written_as_0x87f_and_0x880_and_none_for_a_unit_not_shown_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["InterruptArmor"],
      cover: Owner(
        "root/game_connection_viewers_test.a_shown_units_interrupt_armor_news_is_written_as_0x938_of_stat_21_and_none_for_a_unit_not_shown_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["LookChanged"],
      cover: Owner(
        "root/game_connection_look_test.a_viewer_that_shows_the_unit_writes_its_0x933_and_one_that_does_not_writes_nothing_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["GroupChanged"],
      cover: Owner(
        "unit/player/group_copy_test.a_viewer_hears_the_group_of_a_unit_it_sees_and_of_no_other_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["TitleChanged"],
      cover: Owner(
        "root/game_connection_title_test.a_viewer_writes_0x189_only_for_a_shown_unit_in_its_current_stay_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["BonesChanged"],
      cover: Owner(
        "unit/player/body_copy_test.new_bones_reach_the_player_each_viewer_and_a_later_one_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["Died", "CameBack", "DeathLogged", "CameBackLogged"],
      cover: Owner(
        "root/game_connection_death_test.a_viewer_writes_a_players_death_and_coming_back_as_the_clients_frames_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["CreatureFaces"],
      cover: Owner(
        "root/game_connection_fight_test.a_viewer_writes_a_creatures_facing_as_0x638_only_when_the_unit_is_shown_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: ["CombatState"],
      cover: Owner(
        "unit/sight/shown_test.combat_news_marks_only_a_shown_creature_in_combat_test",
      ),
    ),
    Row(
      module: news,
      type_name: "News",
      variants: [
        "CastMissed",
        "CastInterrupted",
        "CreatureMoved",
        "CreaturePlaced",
        "Targeting",
        "Tagged",
        "Threat",
        "Shield",
        "Absorption",
        "Level",
        "Sheathed",
        "UnitStateHeld",
        "UnitStateEnded",
        "PropertiesChanged",
        "Stealth",
        "GuildChanged",
      ],
      cover: Independent(unread_news),
    ),
  ]
}

fn notice_rows() -> List(Row) {
  [
    Row(
      module: map_message,
      type_name: "Notice",
      variants: ["SeenBy"],
      cover: Owner(
        "shared/unit/player_streams_test.the_other_player_that_shows_a_player_who_joins_again_is_written_its_0x355_then_its_new_0x262_and_its_heals_reach_the_new_stay_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Notice",
      variants: ["UnseenBy"],
      cover: Owner(
        "shared/unit/player_streams_test.a_move_that_takes_a_viewer_out_of_sight_is_written_before_its_0x355_or_not_at_all_and_never_after_it_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Notice",
      variants: ["PlayerUnseen"],
      cover: Owner(
        "shared/unit/player_streams_test.a_viewer_that_leaves_the_casters_sight_between_its_go_and_the_allys_start_borrows_the_cast_on_the_ally_in_both_orders_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Notice",
      variants: ["UnitUnseen"],
      cover: Owner(
        "shared/creature/legal_order_test.an_unseen_and_the_creatures_news_write_nothing_after_the_unit_is_removed_in_every_legal_order_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Notice",
      variants: ["Gone"],
      cover: Owner(
        "map/map_relay_test.a_snapshot_in_the_maps_mailbox_when_its_creature_ends_is_relayed_and_gone_follows_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Notice",
      variants: ["ObjectsSeen", "ObjectsUnseen", "DoorStands"],
      cover: Independent(only_the_map),
    ),
    Row(
      module: map_message,
      type_name: "Notice",
      variants: ["PlugsStood"],
      cover: Owner(
        "root/game_wire_decor_test.a_home_owner_buys_a_house_and_sees_it_stand_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Notice",
      variants: ["ForCharacter"],
      cover: Owner(
        "unit/sight/map_answer_test.the_unit_adds_the_facts_and_passes_the_maps_chair_answer_to_the_character_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Notice",
      variants: ["ChairInUse"],
      cover: Owner(
        "root/game_connection_viewers_test.chair_in_use_after_objects_seen_writes_0x755_after_0x262_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Notice",
      variants: ["PublicEvent"],
      cover: Owner(
        "unit/sight/public_event_news_test.the_viewer_writes_public_event_news_to_its_own_connection_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Notice",
      variants: ["Duel"],
      cover: Owner(
        "root/game_wire_duel_test.a_player_asks_and_another_declines_test",
      ),
    ),
  ]
}

fn delivered_rows() -> List(Row) {
  [
    Row(
      module: map_message,
      type_name: "Delivered",
      variants: ["News"],
      cover: Owner(
        "map/world_relay_test.a_viewer_writes_the_creatures_snapshot_and_then_its_news_in_the_order_the_map_relayed_them_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Delivered",
      variants: ["Tell"],
      cover: Owner(
        "map/map_relay_test.a_relay_from_an_address_that_ended_is_not_admitted_by_the_map_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Delivered",
      variants: ["Landed"],
      cover: Owner(
        "shared/unit/map_player_relation_test.each_player_to_player_effect_is_delivered_by_its_kinds_checks_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Delivered",
      variants: ["Said"],
      cover: Owner(
        "shared/unit/player_streams_test.a_players_line_is_relayed_to_its_relaying_viewers_with_their_stay_and_before_the_snapshot_a_viewer_is_told_nothing_test",
      ),
    ),
  ]
}

fn payload_rows() -> List(Row) {
  [
    Row(
      module: map_message,
      type_name: "Payload",
      variants: ["Struck", "KillCredit"],
      cover: Owner(
        "map/world_relay_test.the_caster_is_told_the_answer_the_credit_and_the_health_news_in_that_order_while_the_maps_sends_are_held_back_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Payload",
      variants: ["Gathered"],
      cover: Owner(
        "character/character_gather_rule_test.a_gathered_node_asks_the_store_for_its_rolled_yield_and_experience_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Payload",
      variants: ["PushedOff"],
      cover: Owner(
        "shared/spell/cast_modifier_test.a_push_off_that_comes_before_the_round_closes_never_makes_the_node_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Payload",
      variants: ["Fight"],
      cover: Owner(
        "map/map_relay_test.a_relay_from_an_address_that_ended_is_not_admitted_by_the_map_test",
      ),
    ),
  ]
}

fn inbound_rows() -> List(Row) {
  [
    Row(
      module: map_message,
      type_name: "Inbound",
      variants: ["Strike"],
      cover: Order(
        "shared/creature/legal_order_test.a_strike_and_the_senders_move_out_of_sight_are_taken_in_the_order_the_sender_told_them_and_each_order_has_its_own_result_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Inbound",
      variants: ["StrikeAnswered"],
      cover: Order(
        "map/map_ring_test.the_map_relays_a_players_killing_answer_its_death_and_its_wake_to_a_creature_in_the_order_the_connection_told_them_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Inbound",
      variants: [
        "TargetMoved",
        "ModifierStarts",
        "ModifierEnds",
        "Thrown",
        "Despawn",
        "UnitStates",
        "CastViewSet",
        "CastViewEnds",
        "ControlsEnd",
      ],
      cover: Owner(
        "map/map_relay_test.a_players_tell_is_delivered_to_a_running_creature_unchanged_and_dropped_for_an_ended_one_or_an_earlier_life_test",
      ),
    ),
  ]
}

fn landing_rows() -> List(Row) {
  [
    Row(
      module: map_message,
      type_name: "Landing",
      variants: ["HealStrike"],
      cover: Owner(
        "shared/unit/player_streams_test.a_heal_the_map_accepted_before_its_caster_left_sight_is_applied_and_one_for_a_stay_the_player_left_after_the_map_accepted_it_is_dropped_at_the_connection_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Landing",
      variants: ["ChangeStart"],
      cover: Order(
        "shared/unit/player_streams_test.a_change_told_to_a_player_before_it_took_the_notice_of_its_caster_is_applied_in_every_order_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Landing",
      variants: ["HealAnswer", "ChangeEnd", "CastWent", "AllyEvent"],
      cover: Owner(
        "shared/unit/map_player_relation_test.each_player_to_player_effect_is_delivered_by_its_kinds_checks_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Landing",
      variants: ["FoeStrike", "FoeAnswer"],
      cover: Owner(
        "map/map_duel_test.a_blow_passes_only_between_two_duellists_and_an_answer_always_test",
      ),
    ),
  ]
}

fn creature_message_rows() -> List(Row) {
  [
    Row(
      module: creature,
      type_name: "Message",
      variants: ["Seen"],
      cover: Owner(
        "shared/creature/legal_order_test.news_before_a_snapshot_and_a_snapshot_of_an_earlier_generation_are_dropped_in_every_legal_order_test",
      ),
    ),
    Row(
      module: creature,
      type_name: "Message",
      variants: ["Unseen"],
      cover: Owner(
        "shared/creature/legal_order_test.an_unseen_and_the_creatures_news_write_nothing_after_the_unit_is_removed_in_every_legal_order_test",
      ),
    ),
    Row(
      module: creature,
      type_name: "Message",
      variants: ["Strike"],
      cover: Order(
        "shared/creature/legal_order_test.a_strike_and_the_senders_move_out_of_sight_are_taken_in_the_order_the_sender_told_them_and_each_order_has_its_own_result_test",
      ),
    ),
    Row(
      module: creature,
      type_name: "Message",
      variants: ["Retire"],
      cover: Owner(
        "unit/creature/creature_test.a_creature_told_to_retire_stops_with_nothing_to_send_test",
      ),
    ),
    Row(
      module: creature,
      type_name: "Message",
      variants: [
        "Approached",
        "Withdrew",
        "PlayerDied",
        "TargetMoved",
        "StrikeAnswered",
        "ModifierStarts",
        "ModifierEnds",
        "Thrown",
        "Walk",
        "Despawn",
        "PressedDeath",
        "UnitStates",
        "CastViewSet",
        "CastViewEnds",
        "ControlsEnd",
        "CasterGone",
      ],
      cover: Owner(
        "unit/creature/world_tell_fence_test.a_tell_to_the_life_that_ended_is_dropped_and_the_same_tell_to_the_life_that_replaced_it_is_taken_for_every_kind_of_tell_test",
      ),
    ),
  ]
}

fn map_message_rows() -> List(Row) {
  [
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["PlayerSnapshot"],
      cover: Owner(
        "shared/unit/player_streams_test.a_pair_is_shown_by_the_owners_snapshot_and_one_that_leaves_and_returns_is_two_generations_and_needs_a_new_snapshot_in_every_legal_order_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Message",
      variants: ["Join"],
      cover: Independent(fenced_ask),
    ),
    Row(
      module: map_message,
      type_name: "Message",
      variants: ["Leave"],
      cover: Independent(fenced_ask),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["Moved"],
      cover: Owner(
        "shared/unit/player_streams_test.a_move_that_takes_a_viewer_out_of_sight_is_written_before_its_0x355_or_not_at_all_and_never_after_it_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["TellCreature"],
      cover: Order(
        "shared/creature/legal_order_test.a_strike_and_the_senders_move_out_of_sight_are_taken_in_the_order_the_sender_told_them_and_each_order_has_its_own_result_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["Relay"],
      cover: Owner(
        "shared/creature/legal_order_test.a_strike_and_the_senders_move_out_of_sight_are_taken_in_the_order_the_sender_told_them_and_each_order_has_its_own_result_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["AnswerCreature"],
      cover: Order(
        "map/soldier_event_map_test.a_blow_or_an_answer_after_the_end_changes_nothing_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "CharacterTold",
      variants: ["ClaimChair"],
      cover: Order(
        "map/map_chair_test.claim_arriving_after_camp_or_unseen_is_refused_at_info_level_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "CharacterTold",
      variants: ["ReleaseChair"],
      cover: Order(
        "map/map_chair_test.release_carries_the_sender_and_a_non_holder_release_changes_nothing_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "CharacterTold",
      variants: ["StandProp"],
      cover: Order(
        "map/map_prop_test.the_props_of_a_plot_stay_until_its_last_player_leaves_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "CharacterTold",
      variants: ["RemoveProp"],
      cover: Order(
        "map/map_prop_test.a_chair_prop_that_goes_frees_its_claim_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "CharacterTold",
      variants: ["StandPlugs"],
      cover: Order(
        "map/map_plug_test.an_objects_removal_reaches_the_player_before_the_unit_that_replaces_it_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "CharacterTold",
      variants: ["PlotChanged"],
      cover: Order(
        "map/map_prop_test.an_old_view_neither_takes_down_nor_brings_back_a_prop_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "CharacterTold",
      variants: ["CallCreature"],
      cover: Owner(
        "map/map_guild_summon_test.guild_mobile_bank_opens_the_bank_and_leaves_after_ten_minutes_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "CharacterTold",
      variants: ["DuelTermsSet"],
      cover: Owner(
        "root/game_wire_duel_test.a_player_sets_ignore_and_is_not_asked_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "CharacterTold",
      variants: ["Released"],
      cover: Owner(
        "map/map_release_test.a_released_creature_is_gone_for_every_viewer_and_starts_again_after_the_release_time_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["Snapshot", "Broadcast", "Expired"],
      cover: Owner(
        "shared/creature/legal_order_test.a_viewer_that_arrives_or_leaves_as_the_creature_expires_is_shown_one_picture_in_every_legal_order_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["KillShared"],
      cover: Order(
        "map/map_kill_share_test.the_map_sends_each_player_owed_its_own_credit_once_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["Slain"],
      cover: Order(
        "map/map_dungeon_test.a_slain_of_an_old_life_or_in_a_shared_world_changes_nothing_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["PlayerBroadcast"],
      cover: Order(
        "shared/unit/map_player_relation_test.the_news_a_connection_sent_before_it_ended_is_relayed_before_its_removal_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["OwnedNews"],
      cover: Order(
        "map/owned_unit_test.the_map_drops_owned_news_whose_id_is_not_the_players_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["TellLanding"],
      cover: Order(
        "shared/unit/player_streams_test.at_the_ally_a_change_start_then_the_casters_unseen_ends_or_keeps_it_by_its_flag_and_the_unseen_first_refuses_the_start_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["UsedInCopy"],
      cover: Order(
        "map/map_dungeon_test.a_use_told_after_its_player_left_counts_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "CharacterTold",
      variants: ["TalkedInCopy"],
      cover: Order(
        "map/map_dungeon_test.a_talk_told_after_its_player_left_counts_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "CharacterTold",
      variants: ["Say"],
      cover: Owner(
        "shared/unit/player_streams_test.a_players_line_is_relayed_to_its_relaying_viewers_with_their_stay_and_before_the_snapshot_a_viewer_is_told_nothing_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["LifeChanged"],
      cover: Order(
        "map/map_ring_test.the_map_relays_a_players_killing_answer_its_death_and_its_wake_to_a_creature_in_the_order_the_connection_told_them_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["GroupChanged"],
      cover: Owner(
        "map/map_ring_test.the_map_takes_a_group_from_its_own_units_only_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["DuelAsked", "DuelDeclined"],
      cover: Order("map/map_duel_test.a_cancel_reaches_only_the_two_test"),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["DuelAccepted", "DuelForfeited"],
      cover: Owner(
        "root/game_wire_duel_test.two_players_agree_to_a_duel_and_one_gives_up_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["DuelYielded"],
      cover: Owner(
        "root/game_wire_duel_test.a_player_wins_a_duel_by_attacks_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["Ready"],
      cover: Owner(
        "map/map_ring_test.a_player_that_wakes_before_its_ready_is_only_marked_and_ready_sends_approached_to_each_ring_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["StealthChanged"],
      cover: Owner(
        "map/map_stealth_property_test.over_random_moves_readies_stealth_and_life_changes_and_creature_starts_the_ring_sends_alternate_and_the_last_is_approached_exactly_for_a_ready_unstealthed_living_player_in_the_ring_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["VisibilityChanged"],
      cover: Owner(
        "map/map_visibility_test.visibility_changed_shows_and_hides_the_units_in_sight_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Message",
      variants: ["Summon"],
      cover: Owner(
        "map/map_summon_test.a_summon_starts_the_creature_at_the_players_place_and_facing_for_the_players_who_see_that_place_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Message",
      variants: ["Look", "InUse"],
      cover: Independent(a_read),
    ),
    Row(
      module: map_message,
      type_name: "Message",
      variants: ["ResetCopy"],
      cover: Order(
        "map/map_dungeon_test.a_join_still_starting_keeps_the_copy_from_a_reset_test",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Told",
      variants: ["FromCharacter"],
      cover: Independent(
        "a wrapper the map unwraps into one of the rows of CharacterTold, so it orders nothing itself",
      ),
    ),
    Row(
      module: map_message,
      type_name: "Message",
      variants: ["Tells"],
      cover: Independent(
        "a wrapper the map unwraps into one of the rows of Told, so it orders nothing itself",
      ),
    ),
  ]
}

/// The families of inputs the relation table names besides the told types, as
/// `order_coverage.breaches_of` takes them: `#(#(module, name), members)`. The members of
/// a type are its variants; those of `Request` of the platform and of `GameAsk` are the
/// variants that start `Ask` but `AskGame`, the connection's asks (the other variants of
/// `GameAsk` are its tells to the map, which `Message` of the map covers); those of `timer_due` are the timers `order_coverage.connection_timers`
/// reads from the connection's source.
pub fn families(
  sources sources: List(SourceFile),
) -> List(#(#(String, String), List(String))) {
  let variants = fn(module, type_name) {
    order_coverage.variants_in(sources:, module:, type_name:)
  }
  let types =
    list.map(
      [
        #(connection, "Message"),
        #(fight, "Input"),
        #(fight, "Timer"),
        #(guard, "Input"),
        #(guard, "Timer"),
      ],
      fn(type_) { #(type_, variants(type_.0, type_.1)) },
    )
  let timers = case order_coverage.file_of(sources:, module: the_connection) {
    Ok(file) -> order_coverage.connection_timers(file:)
    Error(Nil) -> []
  }
  [
    #(
      #(platform_connection, "Request"),
      list.filter(variants(platform_connection, "Request"), fn(variant) {
        string.starts_with(variant, "Ask") && variant != "AskGame"
      }),
    ),
    #(
      #(connection, "GameAsk"),
      list.filter(variants(connection, "GameAsk"), string.starts_with(_, "Ask")),
    ),
    #(#(the_connection, "timer_due"), timers),
    ..types
  ]
}

/// The rows for the families of `families`.
pub fn family_rows() -> List(Row) {
  [
    Row(
      module: connection,
      type_name: "Message",
      variants: ["SentBySessions"],
      cover: Independent(
        "it comes from the account sessions, not from the map, and meets no relation fact",
      ),
    ),
    Row(
      module: connection,
      type_name: "Message",
      variants: ["SentToLink", "SentToCharacter"],
      cover: Owner(
        "root/game_connection_unit_host_test.a_message_from_an_address_that_is_not_the_attached_unit_is_dropped_at_the_host_for_each_kind_test",
      ),
    ),
    Row(
      module: connection,
      type_name: "Message",
      variants: ["SentByChat", "SentByFriend"],
      cover: Independent(
        "a whisper's reply, a friend invite or its reply, or a watch's end between characters, resolved by the reply or the watch end and outside the map",
      ),
    ),
    Row(
      module: connection,
      type_name: "Message",
      variants: [
        "SentByGroups", "SentByGroupPeer", "SentByGuilds", "SentByGuildPeer",
        "SentByChannels",
      ],
      cover: Independent(
        "what the groups service, the guilds service, the channels service or an inviter's connection sends, each from its one sender in the order sent and outside the map",
      ),
    ),
    Row(
      module: connection,
      type_name: "Message",
      variants: ["SentByTrades"],
      cover: Independent(
        "what the trades service sends, from that one sender in the order sent and outside the map",
      ),
    ),
    Row(
      module: connection,
      type_name: "Message",
      variants: ["SentByWho"],
      cover: Independent(
        "the connection reads the who table and sends itself what it read, so it has one sender, and it meets no relation fact",
      ),
    ),
    Row(
      module: platform_connection,
      type_name: "Request",
      variants: ["AskStore", "AskHandOff", "AskSessions"],
      cover: Independent(fenced_ask),
    ),
    Row(
      module: connection,
      type_name: "GameAsk",
      variants: ["AskMap", "AskMapRun", "AskRunning"],
      cover: Independent(fenced_ask),
    ),
    Row(
      module: connection,
      type_name: "GameAsk",
      variants: ["AskTrades"],
      cover: Owner(
        "platform/trades/trades_service_test.a_connection_killed_at_each_step_of_the_swap_loses_nothing_test",
      ),
    ),
    Row(
      module: connection,
      type_name: "GameAsk",
      variants: ["AskGuilds"],
      cover: Owner(
        "platform/guilds/guilds_service_test.guild_service_answers_no_one_twice_after_its_restart_test",
      ),
    ),
    Row(
      module: connection,
      type_name: "GameAsk",
      variants: ["AskPresence"],
      cover: Independent(
        "the directory only reads whether a name is in the registry's group: it changes nothing and sends nothing to a unit, the connection holds every other input while the ask is out, and the answer is the registry as it is when the directory reads it",
      ),
    ),
    Row(
      module: connection,
      type_name: "GameAsk",
      variants: ["AskFriends"],
      cover: Independent(
        "the directory only reads rows of the who table: it changes nothing and sends nothing to a unit, the connection holds every other input while the ask is out, and the answer is the table as it is when the directory reads it",
      ),
    ),
    Row(
      module: fight,
      type_name: "Input",
      variants: [
        "Approached",
        "Withdrew",
        "PlayerDied",
        "TargetMoved",
        "StruckBy",
        "Unseen",
        "StrikeAnswered",
        "Thrown",
      ],
      cover: Independent(lifecycle_input),
    ),
    Row(
      module: fight,
      type_name: "Input",
      variants: [
        "TimerFired",
        "LastBlow",
        "Killed",
        "Despawned",
        "Controlled",
        "ControlEnded",
        "SpeedChanged",
        "Reconsidered",
        "Restarted",
        "NoticeDue",
      ],
      cover: Independent(own_decision),
    ),
    Row(
      module: fight,
      type_name: "Input",
      variants: ["Led"],
      cover: Owner(
        "unit/creature/creature_test.a_fighting_or_dead_creature_drops_a_walk_test",
      ),
    ),
    Row(
      module: fight,
      type_name: "Input",
      variants: ["RingAtStart"],
      cover: Owner(
        "shared/creature/world_respawn_test.two_ring_players_are_both_aggroed_by_the_life_that_replaces_their_killed_creature_test",
      ),
    ),
    Row(
      module: fight,
      type_name: "Timer",
      variants: ["StrikeDeadline"],
      cover: Owner(
        "map/world_creature_test.an_answer_that_reaches_the_creature_after_its_round_closed_changes_nothing_test",
      ),
    ),
    Row(
      module: fight,
      type_name: "Timer",
      variants: [
        "AttackTick",
        "HomeArrival",
        "CastEnds",
        "FlightEnds",
        "ChaseArrival",
      ],
      cover: Independent(own_decision),
    ),
    Row(
      module: guard,
      type_name: "Input",
      variants: ["Interrupted", "TimerFired", "Killed", "Despawned"],
      cover: Independent(own_decision),
    ),
    Row(
      module: guard,
      type_name: "Timer",
      variants: ["OpeningEnds"],
      cover: Independent(own_decision),
    ),
    Row(
      module: the_connection,
      type_name: "timer_due",
      variants: [
        "save_timer",
        "save_retry_timer",
        "end_deadline_timer",
        "quest_reset_timer",
        "daily_login_timer",
        "group_retry_timer",
        "guild_retry_timer",
        "channel_retry_timer",
        "who_resend_timer",
        "friend_round_timer",
        "account_round_timer",
        "connection_world.deadline_due",
      ],
      cover: Independent(not_a_relation_fact),
    ),
  ]
}
