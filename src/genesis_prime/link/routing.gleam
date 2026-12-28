//// The one table from a client message id to the feature of the game
//// connection's rule (genesis_prime/connection/connection) that takes it, and the
//// stage of the connection it is taken in. A new message of the player in the
//// world is one row here and the feature's own code and tests, or, for a feature
//// the message schema names, its entry's keys and no row here
//// (genesis_prime/data/message/client_route, which the generator writes).
////
//// ```
//// whole frame in the client's wrapper 0x0244 ─▶ route(stage, OnItsOwn, id)
////                                                 ─▶ the row's feature: the connection's own part, character select, world entry or the 0x038C wrapper
//// the frame inside 0x038C                    ─▶ route(stage, InsideWorldMessage, id)
////                                                 ─▶ the row's feature: one `Feature` variant for each group of messages
//// a message with no row, or one not taken at the stage ─▶ Error(Nil): the rule logs it as unhandled
//// ```
////
//// - **A row names its feature, its owner and the unit facts its rule reads.** The
////   feature's own dispatch is a case in the feature, over its own type
////   (genesis_prime/character/intent/character reads each message into the feature's
////   `Asked`).
//// - **A row has one owner** (the link, the unit, the character, or the
////   character after the unit), and the owner is the one the intents' shared
////   list gives the message (genesis_prime/connection/intent `owner_of`; the
////   routing test reads every row against it).
//// - **The stages** are where the connection is when a message is taken: before
////   the hello reply, in character select, or with the player in the world. In
////   any other state, with an ask out or a claim waiting, no frame is taken.
//// - **0x058F** is taken once, before the hello reply; a second one ends the
////   connection, which is the rule's shared part, not a feature's.
//// - **0x038C** carries one whole frame, which is every message the client sends
////   in the world (opcode.0x38c); the player's movement and camp messages are
////   taken from inside it with the player in the world, and any other is
////   unhandled.
//// - **The dropped messages** (genesis_prime/link/dropped) are taken and
////   answered with nothing: the reports and requests inside 0x038C with the
////   player in the world, and 0x241 on its own in character select and in the
////   world.

import genesis_prime/data/gap
import genesis_prime/data/message/ability_hold
import genesis_prime/data/message/account_item_take_request
import genesis_prime/data/message/action_set_save
import genesis_prime/data/message/action_set_switch_request
import genesis_prime/data/message/amp_reset_request
import genesis_prime/data/message/bag_item_to_bank
import genesis_prime/data/message/bug_report
import genesis_prime/data/message/camp_finished
import genesis_prime/data/message/camp_request
import genesis_prime/data/message/cancel_buff
import genesis_prime/data/message/cancel_cast
import genesis_prime/data/message/cast_ability
import genesis_prime/data/message/cast_ability_at_point
import genesis_prime/data/message/cast_activate
import genesis_prime/data/message/cast_bar_shortcut
import genesis_prime/data/message/cast_bind_point
import genesis_prime/data/message/cast_objective_ability
import genesis_prime/data/message/chair_sit_request
import genesis_prime/data/message/challenge_choice
import genesis_prime/data/message/character_info_request
import genesis_prime/data/message/character_select_start
import genesis_prime/data/message/chat_channel_join_request
import genesis_prime/data/message/chat_channel_kick_request
import genesis_prime/data/message/chat_channel_leave_request
import genesis_prime/data/message/chat_channel_list_request
import genesis_prime/data/message/chat_channel_moderator_request
import genesis_prime/data/message/chat_channel_mute_request
import genesis_prime/data/message/chat_channel_owner_request
import genesis_prime/data/message/chat_channel_password_request
import genesis_prime/data/message/choose_resurrection
import genesis_prime/data/message/client_activate_unit
import genesis_prime/data/message/client_control_echoed
import genesis_prime/data/message/client_default_attack
import genesis_prime/data/message/client_option
import genesis_prime/data/message/client_route.{
  type Fact, ControlFact, LifeFact, PictureFact, PlaceFact,
}
import genesis_prime/data/message/client_set_target
import genesis_prime/data/message/client_side_interaction_result
import genesis_prime/data/message/combat_log_flag
import genesis_prime/data/message/combat_log_kinds
import genesis_prime/data/message/create_character_carrier
import genesis_prime/data/message/daily_login_rewards_request
import genesis_prime/data/message/dash
import genesis_prime/data/message/dash_press
import genesis_prime/data/message/delete_character
import genesis_prime/data/message/dialog_responses_shown
import genesis_prime/data/message/emote_request
import genesis_prime/data/message/fell_below_floor
import genesis_prime/data/message/flight_purchase_request
import genesis_prime/data/message/frame_time_report
import genesis_prime/data/message/friendship_add_by_identity
import genesis_prime/data/message/friendship_add_request
import genesis_prime/data/message/friendship_invite_response
import genesis_prime/data/message/friendship_invites_seen
import genesis_prime/data/message/friendship_remove_by_identity
import genesis_prime/data/message/friendship_remove_by_name
import genesis_prime/data/message/friendship_set_note
import genesis_prime/data/message/game_hello_reply
import genesis_prime/data/message/generic_unlock_request
import genesis_prime/data/message/graphics_report
import genesis_prime/data/message/group_invite
import genesis_prime/data/message/group_invite_response
import genesis_prime/data/message/group_kick
import genesis_prime/data/message/group_leave
import genesis_prime/data/message/group_promote
import genesis_prime/data/message/group_request_answer
import genesis_prime/data/message/group_request_join
import genesis_prime/data/message/guild_bank_tab_request
import genesis_prime/data/message/guild_invite_response
import genesis_prime/data/message/guild_operation_request
import genesis_prime/data/message/guild_perk_activate
import genesis_prime/data/message/guild_register
import genesis_prime/data/message/impact_severity
import genesis_prime/data/message/innate_index_chosen
import genesis_prime/data/message/input_key_set
import genesis_prime/data/message/input_key_set_request
import genesis_prime/data/message/input_key_set_select
import genesis_prime/data/message/instance_reset_request
import genesis_prime/data/message/instance_settings_chosen
import genesis_prime/data/message/instance_settings_closed
import genesis_prime/data/message/interaction_request
import genesis_prime/data/message/item_delete
import genesis_prime/data/message/item_move
import genesis_prime/data/message/item_salvage_request
import genesis_prime/data/message/item_split
import genesis_prime/data/message/item_use
import genesis_prime/data/message/leave_ride_request
import genesis_prime/data/message/loot_vacuum
import genesis_prime/data/message/mail_delete
import genesis_prime/data/message/mail_open
import genesis_prime/data/message/mail_pay_cod
import genesis_prime/data/message/mail_return
import genesis_prime/data/message/mail_send
import genesis_prime/data/message/mail_take_all
import genesis_prime/data/message/mail_take_credits
import genesis_prime/data/message/mail_take_item
import genesis_prime/data/message/move_speed_setting
import genesis_prime/data/message/network_report
import genesis_prime/data/message/path_change_request
import genesis_prime/data/message/path_place_request
import genesis_prime/data/message/path_unlock_request
import genesis_prime/data/message/pet_button_pressed
import genesis_prime/data/message/pet_command_pressed
import genesis_prime/data/message/pet_stance_chosen
import genesis_prime/data/message/play_character
import genesis_prime/data/message/player_movement
import genesis_prime/data/message/player_report
import genesis_prime/data/message/pre_game_activity
import genesis_prime/data/message/quest_abandon
import genesis_prime/data/message/quest_accept
import genesis_prime/data/message/quest_ignore
import genesis_prime/data/message/quest_mention
import genesis_prime/data/message/quest_retry
import genesis_prime/data/message/quest_track
import genesis_prime/data/message/quest_turn_in as quest_turn_in_message
import genesis_prime/data/message/random_roll_request
import genesis_prime/data/message/rapid_transport_request
import genesis_prime/data/message/rename_character
import genesis_prime/data/message/replay_level_up
import genesis_prime/data/message/reward_rotation_request
import genesis_prime/data/message/reward_track_claim_request
import genesis_prime/data/message/scanbot_request
import genesis_prime/data/message/send_chat_line
import genesis_prime/data/message/send_whisper
import genesis_prime/data/message/sprint
import genesis_prime/data/message/statistic_event
import genesis_prime/data/message/stuck_recall
import genesis_prime/data/message/suggestion
import genesis_prime/data/message/supply_satchel_move_in
import genesis_prime/data/message/supply_satchel_move_out
import genesis_prime/data/message/take_loot
import genesis_prime/data/message/terrain_loaded
import genesis_prime/data/message/title_show_request
import genesis_prime/data/message/toggle_weapons
import genesis_prime/data/message/tradeskill_additive_add
import genesis_prime/data/message/tradeskill_circuit_finish
import genesis_prime/data/message/tradeskill_craft
import genesis_prime/data/message/tradeskill_craft_abandon
import genesis_prime/data/message/tradeskill_grid_craft
import genesis_prime/data/message/tradeskill_grid_finish
import genesis_prime/data/message/tradeskill_learn as tradeskill_learn_message
import genesis_prime/data/message/tradeskill_talent_pick
import genesis_prime/data/message/tradeskill_talent_reset
import genesis_prime/data/message/vendor_buyback
import genesis_prime/data/message/vendor_purchase as vendor_purchase_message
import genesis_prime/data/message/vendor_sale as vendor_sale_message
import genesis_prime/data/message/vendor_sell_junk as vendor_sell_junk_message
import genesis_prime/data/message/watchdog_report
import genesis_prime/data/message/who_request
import genesis_prime/data/message/world_entry_options
import genesis_prime/data/message/world_message
import genesis_prime/data/message/world_zone_changed
import genesis_prime/platform/socket/client_refusal
import gleam/list
import gleam/result

/// The feature that takes a message, with the feature's own kind of it.
pub type Feature {
  /// The client's reply to the hello, 0x058F: the connection's own, shared
  /// part (the re-key and the hand-off).
  Hello
  /// The character select messages: the start, the create, the delete and the
  /// rename (genesis_prime/link/character_select).
  CharacterSelect
  /// The client's request to play a character, 0x07DD
  /// (genesis_prime/character/world_entry).
  WorldEntry
  /// 0x038C, which carries every message the client sends in the world.
  WorldMessage
  /// The player's movement messages (genesis_prime/unit/movement/movement).
  Movement
  /// The camp messages (genesis_prime/unit/player/camp).
  Camp
  /// A chat line or a whisper (genesis_prime/character/chat/chat).
  Chat
  /// The press or hold of an ability or the cancel of a cast
  /// (genesis_prime/unit/cast/cast).
  Cast
  /// A change of the player's decor, or the use of a decor item from the bags
  /// (genesis_prime/character/residence/decor).
  HousingDecor
  /// A change of a plot's plug, or the ask for its list
  /// (genesis_prime/character/residence/house).
  HousingPlug
  /// A visit of another player's home, or the way back to one's own
  /// (genesis_prime/character/residence/visit).
  HousingVisit
  /// The right-click of a unit, the client's cast of its activate spell
  /// (genesis_prime/unit/cast/cast `activate`).
  Activation
  /// The right-click of a Transmat Terminal, the client's cast of its bind spell
  /// (genesis_prime/unit/cast/cast `bind`).
  Binding
  /// The press of a recall button of the Stuck window, the client's cast of the recall spell
  /// (genesis_prime/unit/cast/cast `recall`).
  Recall
  /// The press of a rapid transport to a taxi node, the client's cast of the transport spell
  /// (genesis_prime/unit/cast/cast `rapid_transport`).
  RapidTransport
  /// The press of Craft for a plain recipe at a station, the client's cast of the craft spell
  /// (genesis_prime/unit/cast/cast `craft`).
  Craft
  /// A grid craft at a station: its start, 0x0851, an additive, 0x084A, its abandon, 0x084D
  /// (genesis_prime/character/tradeskill/grid_craft), and its finish, 0x0850, the client's cast
  /// of the craft spell (genesis_prime/unit/cast/cast `grid_finish`); and a circuit craft's
  /// finish, 0x084F, the same cast (`circuit_finish`).
  GridCraft
  /// The press of the button a cast-a-spell objective gave the player, the client's
  /// cast of the objective's spell (genesis_prime/unit/cast/cast `shortcut`).
  Shortcut
  /// The pet bar's stances and commands (genesis_prime/unit/summon/drive).
  PetBar
  /// The ask to get off a mount, 0x01AF.
  Ride
  /// The use of a unit whose creature has no activate spell, which the client sends at
  /// once with no cast (genesis_prime/unit/cast/cast `activate_unit`).
  UnitActivation
  /// The client's change of the player's target, 0x0185 (genesis_prime/unit/sight/held_target).
  Targeting
  /// The use of an item that casts a spell, 0x0943 (genesis_prime/unit/cast/cast `use_item`).
  ItemUse
  /// The player's choice of how to come back from death
  /// (genesis_prime/unit/life/player_life).
  Life
  /// The player's choice of an innate (genesis_prime/unit/player/innate_choice).
  Innate
  /// The player's answer to the dialog a dungeon's entrance showed
  /// (genesis_prime/unit/movement/portal).
  Portal
  /// The client's request for the fanfare of a level, 0x07A5 (genesis_prime/unit/spell/level_up).
  LevelUp
  /// The player's dash out of a knockdown, 0x015C (genesis_prime/unit/movement/dash).
  Dash
  /// The player's dash key press, 0x00DE (genesis_prime/unit/movement/dash).
  DashPress
  /// The player's sprint key, 0x017E (genesis_prime/shared/spell/sprint).
  Sprint
  /// The player's weapons toggle, 0x0177 (genesis_prime/unit/player/weapons).
  Weapons
  /// The ability builder's Save, 0x00B1, and its switch of the active set, 0x0174
  /// (genesis_prime/character/ability/limited_action_set).
  LimitedActionSet
  /// The client's request to reset the AMPs of an action set, 0x0151
  /// (genesis_prime/character/ability/amp_reset).
  AmpReset
  /// The player's request to talk to a unit, and the client's note that a dialog
  /// it opened has responses (genesis_prime/character/interaction).
  Interaction
  /// The player's accept of a quest and retry of a botched one
  /// (genesis_prime/character/quest/quest).
  Quest
  /// The player's turn-in of a quest, 0x035D (genesis_prime/character/quest/quest_turn_in).
  QuestTurnIn
  /// The player's move, split or delete of a held item (genesis_prime/character/item/inventory).
  Inventory
  /// The player's buy from the open vendor, 0x00BE (genesis_prime/character/vendor/vendor_purchase).
  VendorPurchase
  /// The player's buy back of an entry of their buyback list, 0x00BB
  /// (genesis_prime/character/vendor/vendor_purchase).
  VendorBuyback
  /// The player's sale of one stack or part of one to the open vendor, 0x0166
  /// (genesis_prime/character/vendor/vendor_sale).
  VendorSale
  /// The player's sale of all junk to the open vendor, 0x0167
  /// (genesis_prime/character/vendor/vendor_sale).
  VendorSellJunk
  /// The player's take of one held loot entry into the bags, 0x014F (genesis_prime/character/loot_take).
  LootTake
  /// The player's vacuum of every held loot entry in reach, 0x01AD (genesis_prime/character/loot_take).
  LootVacuum
  /// The player's learn of a tradeskill from the open trainer window, 0x0857
  /// (genesis_prime/character/tradeskill/tradeskill_trainer).
  TradeskillLearn
  /// A pick or a reset of crafting talents, 0x084E or 0x0858
  /// (genesis_prime/character/tradeskill/talents).
  TradeskillTalent
  /// The client's request for a character's name, faction, class, path, level and online
  /// state, 0x0597 (genesis_prime/character/info/info).
  Info
  /// The client's request to add a character to its ignore or rival list by name, 0x03B4, or
  /// to remove one by identity, 0x03C1, or by name, 0x03C2
  /// (genesis_prime/character/friendship/friendship).
  Friendship
  /// The client's send of a mail, 0x0168, its open, 0x0122, its delete, 0x011E, its take of an
  /// item, 0x0126, and of the credits, 0x0127 (genesis_prime/character/mail/mail).
  Mail
  /// The client's bug report, 0x0830, its suggestion, 0x0833, and its report of a player, 0x06C5
  /// (genesis_prime/character/support/report).
  Report
  /// The client's request for a key set, 0x0570, its save of one, 0x056F, and its choice of the
  /// set in use, 0x0571 (genesis_prime/character/keys/keys).
  Keys
  /// The client's claim of the daily login rewards, 0x078F (genesis_prime/character/daily_login).
  DailyLogin
  /// The client's choice of the title to show, 0x078E (genesis_prime/character/title_grant).
  TitleShow
  /// The client's use of the generic unlock of a held item, 0x0400
  /// (genesis_prime/character/generic_unlock).
  GenericUnlock
  /// The client's choice about a challenge, 0x00C5 (genesis_prime/character/challenge/challenge).
  Challenge
  /// The client's salvage of a held item, 0x015E (genesis_prime/character/loot_bag).
  ItemSalvage
  /// The client's request to unlock a path in the path window, 0x06BD
  /// (genesis_prime/character/path_window).
  PathUnlock
  /// The client's request to change the active path in the path window, 0x06B2
  /// (genesis_prime/character/path_window).
  PathChange
  /// The client's claim of a place of a path mission, 0x00F3
  /// (genesis_prime/character/path_mission).
  PathPlace
  /// The client's take of an entry of the account inventory, 0x0839
  /// (genesis_prime/character/account_inventory).
  AccountItemTake
  /// The client's request for the reward rotation of one content type, 0x07CC
  /// (genesis_prime/character/reward/reward_rotation).
  RewardRotation
  /// The client's claim of a reward track milestone, 0x07CE
  /// (genesis_prime/character/reward/contract_track).
  RewardTrackClaim
  /// The client's request for a random roll, 0x071B (genesis_prime/character/roll/roll).
  Roll
  /// The client's request to sit in the chair it clicked, 0x014E
  /// (genesis_prime/character/seat).
  ChairSit
  /// The client's emote message, 0x037E, of which the stand-up is the one the server answers
  /// (genesis_prime/character/seat).
  Emote
  /// The client's flight purchase or shuttle request, 0x00FF
  /// (genesis_prime/character/flight_purchase).
  FlightPurchase
  /// The client's seven group requests, 0x0416, 0x0422, 0x041A, 0x042B, 0x0428, 0x0446 and
  /// 0x0453 (genesis_prime/character/group/group).
  Group
  /// The founding of a guild at a registrar, 0x0481, and the guild operations, 0x04B1 and
  /// 0x04B3 (genesis_prime/character/guild/guild).
  Guild
  /// The client's join, leave and member list of a chat channel, 0x01BA, 0x01BE and 0x01D2
  /// (genesis_prime/character/chat/custom_channels).
  Channel
  /// The /who search.
  Who
  /// The player trade's messages, which the message schema names
  /// (genesis_prime/character/trade/trade).
  Trade
  /// The repair at the open vendor (genesis_prime/character/vendor/vendor_repair).
  Repair
  /// The requests that put runes into an item's slots
  /// (genesis_prime/character/item/rune_install).
  RuneSlots
  /// A resource conversion (genesis_prime/character/item/conversion).
  Conversion
  /// The messages of a dungeon's copy, which the message schema names
  /// (genesis_prime/character/instance).
  Instance
  /// The group finder's messages, which the message schema names
  /// (genesis_prime/character/group/finder).
  Finder
  /// The commodity exchange's messages, which the message schema names
  /// (genesis_prime/character/market/commodity).
  Market
  /// The auction house's messages, which the message schema names
  /// (genesis_prime/character/market/auction).
  Auction
  /// The messages of the friends window that read the unit's facts first, which the message
  /// schema names: the zones of friends and a note set by name
  /// (genesis_prime/character/friendship).
  FriendWindow
  /// The item store's messages, which the message schema names
  /// (genesis_prime/character/item_store/item_store).
  ItemStore
  /// A report or request taken and dropped (genesis_prime/link/dropped).
  Dropped
}

/// Where the connection is when it takes a message.
pub type Stage {
  /// The hello is sent and the reply 0x058F awaited.
  BeforeHelloReply
  /// The client is in character select.
  AtCharacterSelect
  /// The player is in the world.
  AtWorld
}

/// Where a message arrives: on its own, in the client's wrapper, or inside
/// 0x038C.
pub type Arrival {
  OnItsOwn
  InsideWorldMessage
}

/// Who owns the decision a message starts, which says which part of the
/// connection's rule takes it.
pub type Owner {
  /// The connection's own: the hello, the character select, world entry and the
  /// carrier 0x038C, and the messages taken and dropped.
  Link
  /// The unit's rule, from the unit's own state.
  Unit
  /// The character's rule. The connection gives every character rule the facts of the unit
  /// as they stand (`unit_facts.Facts`: the units, the player's life and its place), so a row's
  /// `reads` names what the rule may read and a code rule checks it (`code_rule/import_rule`, row `UnitFacts`).
  Character
  /// The character's rule for a message that reads the unit's facts: the unit takes it
  /// first, reads the facts at that moment and forwards it with them (`Forwarded`).
  CharacterAfterUnit
}

/// A message's feature with its owner and the unit facts its rule reads.
pub type Routed {
  Routed(feature: Feature, owner: Owner, reads: List(Fact))
}

/// One row: a message id, how it arrives, the feature that takes it, the owner
/// of the decision it starts, the unit facts the feature's rule reads, and the
/// stages it is taken in.
type Row {
  Row(
    message_id: Int,
    arrival: Arrival,
    feature: Feature,
    owner: Owner,
    reads: List(Fact),
    taken_in: List(Stage),
  )
}

/// The rows of the messages whose entry in the message schema names no feature. A stage not
/// listed for a row logs the message as unhandled, but for 0x058F and a message before the
/// hello reply (the rule ends the connection for both).
const table = [
  Row(
    game_hello_reply.message_id,
    OnItsOwn,
    Hello,
    Link,
    [],
    [BeforeHelloReply, AtCharacterSelect, AtWorld],
  ),
  Row(
    character_select_start.message_id,
    OnItsOwn,
    CharacterSelect,
    Link,
    [],
    [AtCharacterSelect],
  ),
  Row(
    create_character_carrier.message_id,
    OnItsOwn,
    CharacterSelect,
    Link,
    [],
    [AtCharacterSelect],
  ),
  Row(
    play_character.message_id,
    OnItsOwn,
    WorldEntry,
    Link,
    [],
    [AtCharacterSelect],
  ),
  Row(
    delete_character.message_id,
    OnItsOwn,
    CharacterSelect,
    Link,
    [],
    [AtCharacterSelect],
  ),
  Row(
    rename_character.message_id,
    OnItsOwn,
    CharacterSelect,
    Link,
    [],
    [AtCharacterSelect],
  ),
  Row(
    world_message.message_id,
    OnItsOwn,
    WorldMessage,
    Link,
    [],
    [AtCharacterSelect, AtWorld],
  ),
  Row(
    player_movement.message_id,
    InsideWorldMessage,
    Movement,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    world_zone_changed.message_id,
    InsideWorldMessage,
    Movement,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    world_entry_options.message_id,
    InsideWorldMessage,
    Movement,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    combat_log_flag.message_id,
    InsideWorldMessage,
    Movement,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    combat_log_kinds.message_id,
    InsideWorldMessage,
    Movement,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    move_speed_setting.message_id,
    InsideWorldMessage,
    Movement,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    terrain_loaded.message_id,
    InsideWorldMessage,
    Movement,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    impact_severity.message_id,
    InsideWorldMessage,
    Movement,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    fell_below_floor.message_id,
    InsideWorldMessage,
    Movement,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    client_control_echoed.message_id,
    InsideWorldMessage,
    Movement,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    send_chat_line.message_id,
    InsideWorldMessage,
    Chat,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    send_whisper.message_id,
    InsideWorldMessage,
    Chat,
    Character,
    [],
    [AtWorld],
  ),
  Row(cast_ability.message_id, InsideWorldMessage, Cast, Unit, [], [AtWorld]),
  Row(
    cast_ability_at_point.message_id,
    InsideWorldMessage,
    Cast,
    Unit,
    [],
    [
      AtWorld,
    ],
  ),
  Row(
    cast_activate.message_id,
    InsideWorldMessage,
    Activation,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    cast_bind_point.message_id,
    InsideWorldMessage,
    Binding,
    Unit,
    [],
    [AtWorld],
  ),
  Row(stuck_recall.message_id, InsideWorldMessage, Recall, Unit, [], [AtWorld]),
  Row(
    rapid_transport_request.message_id,
    InsideWorldMessage,
    RapidTransport,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    tradeskill_craft.message_id,
    InsideWorldMessage,
    Craft,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    tradeskill_circuit_finish.message_id,
    InsideWorldMessage,
    GridCraft,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    tradeskill_grid_finish.message_id,
    InsideWorldMessage,
    GridCraft,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    tradeskill_grid_craft.message_id,
    InsideWorldMessage,
    GridCraft,
    CharacterAfterUnit,
    [PictureFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    tradeskill_additive_add.message_id,
    InsideWorldMessage,
    GridCraft,
    CharacterAfterUnit,
    [PictureFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    tradeskill_craft_abandon.message_id,
    InsideWorldMessage,
    GridCraft,
    CharacterAfterUnit,
    [],
    [AtWorld],
  ),
  Row(
    cast_objective_ability.message_id,
    InsideWorldMessage,
    Shortcut,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    cast_bar_shortcut.message_id,
    InsideWorldMessage,
    Cast,
    Unit,
    [],
    [
      AtWorld,
    ],
  ),
  Row(
    leave_ride_request.message_id,
    InsideWorldMessage,
    Ride,
    Unit,
    [],
    [
      AtWorld,
    ],
  ),
  Row(
    pet_stance_chosen.message_id,
    InsideWorldMessage,
    PetBar,
    Unit,
    [],
    [
      AtWorld,
    ],
  ),
  Row(
    pet_command_pressed.message_id,
    InsideWorldMessage,
    PetBar,
    Unit,
    [],
    [
      AtWorld,
    ],
  ),
  Row(
    pet_button_pressed.message_id,
    InsideWorldMessage,
    PetBar,
    Unit,
    [],
    [
      AtWorld,
    ],
  ),
  Row(
    client_activate_unit.message_id,
    InsideWorldMessage,
    UnitActivation,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    client_set_target.message_id,
    InsideWorldMessage,
    Targeting,
    Unit,
    [],
    [AtWorld],
  ),
  Row(item_use.message_id, InsideWorldMessage, ItemUse, Unit, [], [AtWorld]),
  Row(ability_hold.message_id, InsideWorldMessage, Cast, Unit, [], [AtWorld]),
  Row(
    client_default_attack.message_id,
    InsideWorldMessage,
    Cast,
    Unit,
    [],
    [AtWorld],
  ),
  Row(cancel_cast.message_id, InsideWorldMessage, Cast, Unit, [], [AtWorld]),
  Row(cancel_buff.message_id, InsideWorldMessage, Cast, Unit, [], [AtWorld]),
  Row(
    client_side_interaction_result.message_id,
    InsideWorldMessage,
    Cast,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    choose_resurrection.message_id,
    InsideWorldMessage,
    Life,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    instance_settings_chosen.message_id,
    InsideWorldMessage,
    Portal,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    instance_settings_closed.message_id,
    InsideWorldMessage,
    Portal,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    instance_reset_request.message_id,
    InsideWorldMessage,
    Portal,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    innate_index_chosen.message_id,
    InsideWorldMessage,
    Innate,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    replay_level_up.message_id,
    InsideWorldMessage,
    LevelUp,
    Unit,
    [],
    [AtWorld],
  ),
  Row(dash.message_id, InsideWorldMessage, Dash, Unit, [], [AtWorld]),
  Row(dash_press.message_id, InsideWorldMessage, DashPress, Unit, [], [AtWorld]),
  Row(sprint.message_id, InsideWorldMessage, Sprint, Unit, [], [AtWorld]),
  Row(
    toggle_weapons.message_id,
    InsideWorldMessage,
    Weapons,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    action_set_save.message_id,
    InsideWorldMessage,
    LimitedActionSet,
    CharacterAfterUnit,
    [LifeFact],
    [AtWorld],
  ),
  Row(
    action_set_switch_request.message_id,
    InsideWorldMessage,
    LimitedActionSet,
    CharacterAfterUnit,
    [LifeFact],
    [AtWorld],
  ),
  Row(
    daily_login_rewards_request.message_id,
    InsideWorldMessage,
    DailyLogin,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    title_show_request.message_id,
    InsideWorldMessage,
    TitleShow,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    generic_unlock_request.message_id,
    InsideWorldMessage,
    GenericUnlock,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    challenge_choice.message_id,
    InsideWorldMessage,
    Challenge,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    item_salvage_request.message_id,
    InsideWorldMessage,
    ItemSalvage,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    path_unlock_request.message_id,
    InsideWorldMessage,
    PathUnlock,
    CharacterAfterUnit,
    [LifeFact],
    [AtWorld],
  ),
  Row(
    path_change_request.message_id,
    InsideWorldMessage,
    PathChange,
    CharacterAfterUnit,
    [LifeFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    path_place_request.message_id,
    InsideWorldMessage,
    PathPlace,
    CharacterAfterUnit,
    [LifeFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    account_item_take_request.message_id,
    InsideWorldMessage,
    AccountItemTake,
    CharacterAfterUnit,
    [LifeFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    interaction_request.message_id,
    InsideWorldMessage,
    Interaction,
    CharacterAfterUnit,
    [PictureFact, PlaceFact, ControlFact],
    [AtWorld],
  ),
  Row(
    dialog_responses_shown.message_id,
    InsideWorldMessage,
    Interaction,
    CharacterAfterUnit,
    [PictureFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    quest_accept.message_id,
    InsideWorldMessage,
    Quest,
    CharacterAfterUnit,
    [PictureFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    quest_retry.message_id,
    InsideWorldMessage,
    Quest,
    CharacterAfterUnit,
    [PictureFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    quest_abandon.message_id,
    InsideWorldMessage,
    Quest,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    quest_mention.message_id,
    InsideWorldMessage,
    Quest,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    quest_track.message_id,
    InsideWorldMessage,
    Quest,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    quest_ignore.message_id,
    InsideWorldMessage,
    Quest,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    item_move.message_id,
    InsideWorldMessage,
    Inventory,
    CharacterAfterUnit,
    [PictureFact, LifeFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    item_split.message_id,
    InsideWorldMessage,
    Inventory,
    CharacterAfterUnit,
    [PictureFact, LifeFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    item_delete.message_id,
    InsideWorldMessage,
    Inventory,
    CharacterAfterUnit,
    [PictureFact, LifeFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    bag_item_to_bank.message_id,
    InsideWorldMessage,
    Inventory,
    CharacterAfterUnit,
    [PictureFact, LifeFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    supply_satchel_move_in.message_id,
    InsideWorldMessage,
    Inventory,
    CharacterAfterUnit,
    [LifeFact],
    [AtWorld],
  ),
  Row(
    supply_satchel_move_out.message_id,
    InsideWorldMessage,
    Inventory,
    CharacterAfterUnit,
    [LifeFact],
    [AtWorld],
  ),
  Row(
    quest_turn_in_message.message_id,
    InsideWorldMessage,
    QuestTurnIn,
    CharacterAfterUnit,
    [PictureFact, LifeFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    vendor_purchase_message.message_id,
    InsideWorldMessage,
    VendorPurchase,
    CharacterAfterUnit,
    [PictureFact, LifeFact, PlaceFact, ControlFact],
    [AtWorld],
  ),
  Row(
    vendor_buyback.message_id,
    InsideWorldMessage,
    VendorBuyback,
    CharacterAfterUnit,
    [PictureFact, LifeFact, PlaceFact, ControlFact],
    [AtWorld],
  ),
  Row(
    vendor_sale_message.message_id,
    InsideWorldMessage,
    VendorSale,
    CharacterAfterUnit,
    [PictureFact, LifeFact, PlaceFact, ControlFact],
    [AtWorld],
  ),
  Row(
    vendor_sell_junk_message.message_id,
    InsideWorldMessage,
    VendorSellJunk,
    CharacterAfterUnit,
    [PictureFact, LifeFact, PlaceFact, ControlFact],
    [AtWorld],
  ),
  Row(
    take_loot.message_id,
    InsideWorldMessage,
    LootTake,
    CharacterAfterUnit,
    [LifeFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    loot_vacuum.message_id,
    InsideWorldMessage,
    LootVacuum,
    CharacterAfterUnit,
    [LifeFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    tradeskill_learn_message.message_id,
    InsideWorldMessage,
    TradeskillLearn,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    tradeskill_talent_pick.message_id,
    InsideWorldMessage,
    TradeskillTalent,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    tradeskill_talent_reset.message_id,
    InsideWorldMessage,
    TradeskillTalent,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    character_info_request.message_id,
    InsideWorldMessage,
    Info,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    reward_rotation_request.message_id,
    InsideWorldMessage,
    RewardRotation,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    reward_track_claim_request.message_id,
    InsideWorldMessage,
    RewardTrackClaim,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    random_roll_request.message_id,
    InsideWorldMessage,
    Roll,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    amp_reset_request.message_id,
    InsideWorldMessage,
    AmpReset,
    CharacterAfterUnit,
    [LifeFact],
    [AtWorld],
  ),
  Row(
    chair_sit_request.message_id,
    InsideWorldMessage,
    ChairSit,
    CharacterAfterUnit,
    [PictureFact, PlaceFact, LifeFact, ControlFact],
    [AtWorld],
  ),
  Row(
    emote_request.message_id,
    InsideWorldMessage,
    Emote,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    flight_purchase_request.message_id,
    InsideWorldMessage,
    FlightPurchase,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    friendship_add_request.message_id,
    InsideWorldMessage,
    Friendship,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    friendship_remove_by_identity.message_id,
    InsideWorldMessage,
    Friendship,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    friendship_remove_by_name.message_id,
    InsideWorldMessage,
    Friendship,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    friendship_invite_response.message_id,
    InsideWorldMessage,
    Friendship,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    friendship_invites_seen.message_id,
    InsideWorldMessage,
    Friendship,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    friendship_set_note.message_id,
    InsideWorldMessage,
    Friendship,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    friendship_add_by_identity.message_id,
    InsideWorldMessage,
    Friendship,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    mail_send.message_id,
    InsideWorldMessage,
    Mail,
    CharacterAfterUnit,
    [],
    [AtWorld],
  ),
  Row(
    mail_open.message_id,
    InsideWorldMessage,
    Mail,
    CharacterAfterUnit,
    [],
    [AtWorld],
  ),
  Row(
    mail_delete.message_id,
    InsideWorldMessage,
    Mail,
    CharacterAfterUnit,
    [],
    [AtWorld],
  ),
  Row(
    mail_take_item.message_id,
    InsideWorldMessage,
    Mail,
    CharacterAfterUnit,
    [],
    [AtWorld],
  ),
  Row(
    mail_take_credits.message_id,
    InsideWorldMessage,
    Mail,
    CharacterAfterUnit,
    [],
    [AtWorld],
  ),
  Row(
    mail_pay_cod.message_id,
    InsideWorldMessage,
    Mail,
    CharacterAfterUnit,
    [],
    [AtWorld],
  ),
  Row(
    mail_return.message_id,
    InsideWorldMessage,
    Mail,
    CharacterAfterUnit,
    [],
    [AtWorld],
  ),
  Row(
    mail_take_all.message_id,
    InsideWorldMessage,
    Mail,
    CharacterAfterUnit,
    [],
    [AtWorld],
  ),
  Row(
    bug_report.message_id,
    InsideWorldMessage,
    Report,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    suggestion.message_id,
    InsideWorldMessage,
    Report,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    player_report.message_id,
    InsideWorldMessage,
    Report,
    Character,
    [],
    [AtWorld],
  ),
  Row(camp_request.message_id, InsideWorldMessage, Camp, Unit, [], [AtWorld]),
  Row(camp_finished.message_id, InsideWorldMessage, Camp, Unit, [], [AtWorld]),
  Row(
    watchdog_report.message_id,
    InsideWorldMessage,
    Dropped,
    Link,
    [],
    [AtWorld],
  ),
  Row(
    frame_time_report.message_id,
    InsideWorldMessage,
    Dropped,
    Link,
    [],
    [AtWorld],
  ),
  Row(
    network_report.message_id,
    InsideWorldMessage,
    Dropped,
    Link,
    [],
    [AtWorld],
  ),
  Row(
    graphics_report.message_id,
    InsideWorldMessage,
    Dropped,
    Link,
    [],
    [AtWorld],
  ),
  Row(
    statistic_event.message_id,
    InsideWorldMessage,
    Dropped,
    Link,
    [],
    [AtWorld],
  ),
  Row(
    client_option.message_id,
    InsideWorldMessage,
    Dropped,
    Link,
    [],
    [AtWorld],
  ),
  Row(
    scanbot_request.message_id,
    InsideWorldMessage,
    Dropped,
    Link,
    [],
    [AtWorld],
  ),
  Row(
    input_key_set_request.message_id,
    InsideWorldMessage,
    Keys,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    input_key_set.message_id,
    InsideWorldMessage,
    Keys,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    input_key_set_select.message_id,
    InsideWorldMessage,
    Keys,
    Character,
    [],
    [AtWorld],
  ),
  Row(who_request.message_id, InsideWorldMessage, Who, Character, [], [AtWorld]),
  Row(
    guild_register.message_id,
    InsideWorldMessage,
    Guild,
    CharacterAfterUnit,
    [PictureFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    guild_invite_response.message_id,
    InsideWorldMessage,
    Guild,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    guild_operation_request.message_id,
    InsideWorldMessage,
    Guild,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    guild_bank_tab_request.message_id,
    InsideWorldMessage,
    Guild,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    guild_perk_activate.message_id,
    InsideWorldMessage,
    Guild,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    chat_channel_join_request.message_id,
    InsideWorldMessage,
    Channel,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    chat_channel_leave_request.message_id,
    InsideWorldMessage,
    Channel,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    chat_channel_list_request.message_id,
    InsideWorldMessage,
    Channel,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    chat_channel_kick_request.message_id,
    InsideWorldMessage,
    Channel,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    chat_channel_moderator_request.message_id,
    InsideWorldMessage,
    Channel,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    chat_channel_mute_request.message_id,
    InsideWorldMessage,
    Channel,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    chat_channel_owner_request.message_id,
    InsideWorldMessage,
    Channel,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    chat_channel_password_request.message_id,
    InsideWorldMessage,
    Channel,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    group_invite.message_id,
    InsideWorldMessage,
    Group,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    group_request_join.message_id,
    InsideWorldMessage,
    Group,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    group_invite_response.message_id,
    InsideWorldMessage,
    Group,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    group_leave.message_id,
    InsideWorldMessage,
    Group,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    group_kick.message_id,
    InsideWorldMessage,
    Group,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    group_promote.message_id,
    InsideWorldMessage,
    Group,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    group_request_answer.message_id,
    InsideWorldMessage,
    Group,
    Character,
    [],
    [AtWorld],
  ),
  Row(
    pre_game_activity.message_id,
    OnItsOwn,
    Dropped,
    Link,
    [],
    [AtCharacterSelect, AtWorld],
  ),
]

/// The feature that takes the message with this id, arriving this way, at this
/// stage; `Error(Nil)` for a message with no row or one not taken at the
/// stage.
pub fn route(
  stage stage: Stage,
  arrival arrival: Arrival,
  message_id message_id: Int,
) -> Result(Feature, Nil) {
  routed(stage:, arrival:, message_id:)
  |> result.map(fn(routed) { routed.feature })
}

/// The feature, owner and unit facts of the message with this id, arriving this
/// way, at this stage; `Error(Nil)` for a message with no row or one not taken at
/// the stage.
pub fn routed(
  stage stage: Stage,
  arrival arrival: Arrival,
  message_id message_id: Int,
) -> Result(Routed, Nil) {
  use row <- result.try(find(arrival:, message_id:))
  case list.contains(row.taken_in, stage) {
    True -> Ok(placed_of(row))
    False -> Error(Nil)
  }
}

/// The feature, owner and unit facts of the message with this id, arriving this
/// way, whatever stage takes it.
pub fn placed(
  arrival arrival: Arrival,
  message_id message_id: Int,
) -> Result(Routed, Nil) {
  result.map(find(arrival:, message_id:), placed_of)
}

/// The row of the message with this id, arriving this way. The table comes first, since it holds
/// the moves, which a client sends most.
fn find(
  arrival arrival: Arrival,
  message_id message_id: Int,
) -> Result(Row, Nil) {
  list.find(table, fn(row) {
    row.message_id == message_id && row.arrival == arrival
  })
  |> result.lazy_or(fn() {
    list.find(client_route.after_unit, fn(route) {
      arrival == InsideWorldMessage && route.message_id == message_id
    })
    |> result.map(after_unit_row)
  })
}

/// Every row: the table's, then those of the messages that name their feature.
fn rows() -> List(Row) {
  list.append(table, list.map(client_route.after_unit, after_unit_row))
}

/// The row of a message the schema gives to its feature after the unit: the client sends it
/// inside 0x038C with the player in the world. The item store's two purchases (0x082A, 0x0828)
/// also come at character select, where the link refuses them itself
/// (genesis_prime/link/link `carried_at_select`).
fn after_unit_row(route: client_route.Route) -> Row {
  let feature = case route.feature {
    client_route.Trade -> Trade
    client_route.GuildBank -> Guild
    client_route.Repair -> Repair
    client_route.RuneSlots -> RuneSlots
    client_route.Conversion -> Conversion
    client_route.HousingDecor -> HousingDecor
    client_route.HousingPlug -> HousingPlug
    client_route.HousingVisit -> HousingVisit
    client_route.Instance -> Instance
    client_route.Finder -> Finder
    client_route.Market -> Market
    client_route.Auction -> Auction
    client_route.FriendWindow -> FriendWindow
    client_route.ItemStore -> ItemStore
  }
  Row(
    message_id: route.message_id,
    arrival: InsideWorldMessage,
    feature:,
    owner: CharacterAfterUnit,
    reads: route.reads,
    taken_in: [AtWorld],
  )
}

fn placed_of(row: Row) -> Routed {
  Routed(feature: row.feature, owner: row.owner, reads: row.reads)
}

/// The ids of the messages that arrive this way, in the rows' order, whatever
/// stage takes them.
pub fn message_ids(arrival arrival: Arrival) -> List(Int) {
  list.filter_map(rows(), fn(row) {
    case row.arrival == arrival {
      True -> Ok(row.message_id)
      False -> Error(Nil)
    }
  })
}

/// The values of 0x038C's 5-bit kind the client writes: 3 from the sender of
/// the world messages, 11 from the two senders of the second group and 19 from
/// the sender of the third, which carries the store catalog request that opens
/// every login (`opcode.0x38c.send_kind`).
const send_kinds = [3, 11, 19]

/// Whether the kind of a 0x038C is one the client writes, or the refusal that
/// says it is not. Character select and the world share the one game
/// connection, so one set serves both stages.
pub fn send_kind_written(
  send_kind send_kind: Int,
) -> Result(Nil, client_refusal.Unwritten) {
  client_refusal.written(
    message_id: world_message.message_id,
    field: "the kind",
    value: send_kind,
    only: send_kinds,
  )
}

/// What the routing leaves unchecked in 0x038C, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "World messages",
      missing: "A 0x038C is not refused for a kind that does not match the message it carries: the client sends each message id at one kind (chat and whispers at 11, the store catalog request at 19), and the server takes any message at any of the three kinds.",
    ),
  ]
}
