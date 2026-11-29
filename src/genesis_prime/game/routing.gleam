//// The one table from a client message id to the feature of the game
//// connection's rule (genesis_prime/game/connection) that takes it, and the
//// stage of the connection it is taken in. A new message of the player in the
//// world is one row here and the feature's own code and tests.
////
//// ```
//// whole frame in the client's wrapper 0x0244 ─▶ route(stage, OnItsOwn, id)
////                                                 ─▶ Hello, CharacterSelect(message), WorldEntry or WorldMessage
//// the frame inside 0x038C                    ─▶ route(stage, InsideWorldMessage, id)
////                                                 ─▶ Movement(message), Camp(message), Chat(message), Cast(message),
////                                                    Activation, Shortcut, UnitActivation, ItemUse, Life(message), Innate(message), LevelUp, Dash, DashPress, LimitedActionSet, Interaction(message), Quest(message),
////                                                    QuestTurnIn, Inventory(message), VendorPurchase, VendorBuyback, VendorSale, VendorSellJunk or Dropped(message)
//// a message with no row, or one not taken at the stage ─▶ Error(Nil): the rule logs it as unhandled
//// ```
////
//// - **A row names the feature's own kind of message**, so each feature's
////   dispatch is a case in the feature, over its own type
////   (genesis_prime/game/character_select, genesis_prime/game/movement,
////   genesis_prime/game/camp).
//// - **A row names the message's owner** (the link, the unit, the character, or the
////   character after the unit) and the unit facts its rule reads.
//// - **The stages** are where the connection is when a message is taken: before
////   the hello reply, in character select, or with the player in the world. In
////   any other state, with an ask out or a claim waiting, no frame is taken.
//// - **0x058F** is taken once, before the hello reply; a second one ends the
////   connection, which is the rule's shared part, not a feature's.
//// - **0x038C** carries one whole frame, which is every message the client sends
////   in the world (opcode.0x38c); the player's movement and camp messages are
////   taken from inside it with the player in the world, and any other is
////   unhandled.
//// - **The dropped messages** (genesis_prime/game/dropped) are taken and
////   answered with nothing: the reports and requests inside 0x038C with the
////   player in the world, and 0x241 on its own in character select and in the
////   world.

import genesis_prime/client_connection
import genesis_prime/game/camp
import genesis_prime/game/cast/state as cast_state
import genesis_prime/game/character_select
import genesis_prime/game/chat
import genesis_prime/game/dropped
import genesis_prime/game/innate_choice
import genesis_prime/game/interaction
import genesis_prime/game/inventory
import genesis_prime/game/movement
import genesis_prime/game/player_life
import genesis_prime/game/quest
import genesis_prime/game/quest_turn_in
import genesis_prime/game/vendor_purchase
import genesis_prime/game/vendor_sale
import genesis_prime/gap
import genesis_prime/message/ability_hold
import genesis_prime/message/action_set_save
import genesis_prime/message/camp_finished
import genesis_prime/message/camp_request
import genesis_prime/message/cancel_cast
import genesis_prime/message/cast_ability
import genesis_prime/message/cast_activate
import genesis_prime/message/cast_objective_ability
import genesis_prime/message/character_select_start
import genesis_prime/message/choose_resurrection
import genesis_prime/message/client_activate_unit
import genesis_prime/message/client_control_echoed
import genesis_prime/message/client_option
import genesis_prime/message/client_side_interaction_result
import genesis_prime/message/create_character_carrier
import genesis_prime/message/credd_exchange_request
import genesis_prime/message/dash
import genesis_prime/message/dash_press
import genesis_prime/message/delete_character
import genesis_prime/message/dialog_responses_shown
import genesis_prime/message/fell_below_floor
import genesis_prime/message/frame_time_report
import genesis_prime/message/game_hello_reply
import genesis_prime/message/graphics_report
import genesis_prime/message/impact_severity
import genesis_prime/message/innate_index_chosen
import genesis_prime/message/input_key_set_request
import genesis_prime/message/interaction_request
import genesis_prime/message/item_delete
import genesis_prime/message/item_move
import genesis_prime/message/item_split
import genesis_prime/message/item_use
import genesis_prime/message/move_speed_setting
import genesis_prime/message/network_report
import genesis_prime/message/own_auctions_request
import genesis_prime/message/own_commodity_orders_request
import genesis_prime/message/play_character
import genesis_prime/message/player_movement
import genesis_prime/message/pre_game_activity
import genesis_prime/message/quest_abandon
import genesis_prime/message/quest_accept
import genesis_prime/message/quest_ignore
import genesis_prime/message/quest_mention
import genesis_prime/message/quest_retry
import genesis_prime/message/quest_track
import genesis_prime/message/rename_character
import genesis_prime/message/replay_level_up
import genesis_prime/message/scanbot_request
import genesis_prime/message/send_chat_line
import genesis_prime/message/send_whisper
import genesis_prime/message/statistic_event
import genesis_prime/message/terrain_loaded
import genesis_prime/message/trade_cancel
import genesis_prime/message/watchdog_report
import genesis_prime/message/world_entry_options
import genesis_prime/message/world_message
import genesis_prime/message/world_zone_changed
import gleam/list
import gleam/result

/// The feature that takes a message, with the feature's own kind of it.
pub type Feature {
  /// The client's reply to the hello, 0x058F: the connection's own, shared
  /// part (the re-key and the hand-off).
  Hello
  CharacterSelect(message: character_select.Message)
  /// The client's request to play a character, 0x07DD
  /// (genesis_prime/game/world_entry).
  WorldEntry
  /// 0x038C, which carries every message the client sends in the world.
  WorldMessage
  Movement(message: movement.Message)
  Camp(message: camp.Message)
  /// A chat line or a whisper (genesis_prime/game/chat).
  Chat(message: chat.Message)
  /// The press or hold of an ability or the cancel of a cast
  /// (genesis_prime/game/cast).
  Cast(message: cast_state.Message)
  /// The right-click of a unit, the client's cast of its activate spell
  /// (genesis_prime/game/cast `activate`).
  Activation
  /// The press of the button a cast-a-spell objective gave the player, the client's
  /// cast of the objective's spell (genesis_prime/game/cast `shortcut`).
  Shortcut
  /// The use of a unit whose creature has no activate spell, which the client sends at
  /// once with no cast (genesis_prime/game/cast `activate_unit`).
  UnitActivation
  /// The use of an item that casts a spell, 0x0943 (genesis_prime/game/cast `use_item`).
  ItemUse
  /// The player's choice of how to come back from death
  /// (genesis_prime/game/player_life).
  Life(message: player_life.Message)
  /// The player's choice of an innate (genesis_prime/game/innate_choice).
  Innate(message: innate_choice.Message)
  /// The client's request for the fanfare of a level, 0x07A5 (genesis_prime/game/level_up).
  LevelUp
  /// The player's dash out of a knockdown, 0x015C (genesis_prime/game/dash).
  Dash
  /// The player's dash key press, 0x00DE (genesis_prime/game/dash).
  DashPress
  /// The ability builder's Save, 0x00B1 (genesis_prime/game/limited_action_set).
  LimitedActionSet
  /// The player's request to talk to a unit, and the client's note that a dialog
  /// it opened has responses (genesis_prime/game/interaction).
  Interaction(message: interaction.Message)
  /// The player's accept of a quest and retry of a botched one
  /// (genesis_prime/game/quest).
  Quest(message: quest.Message)
  /// The player's turn-in of a quest, 0x035D (genesis_prime/game/quest_turn_in).
  QuestTurnIn
  /// The player's move, split or delete of a held item (genesis_prime/game/inventory).
  Inventory(message: inventory.Message)
  /// The player's buy from the open vendor, 0x00BE (genesis_prime/game/vendor_purchase).
  VendorPurchase
  /// The player's buy back of an entry of their buyback list, 0x00BB
  /// (genesis_prime/game/vendor_purchase).
  VendorBuyback
  /// The player's sale of one stack or part of one to the open vendor, 0x0166
  /// (genesis_prime/game/vendor_sale).
  VendorSale
  /// The player's sale of all junk to the open vendor, 0x0167
  /// (genesis_prime/game/vendor_sale).
  VendorSellJunk
  /// A report or request taken and dropped (genesis_prime/game/dropped).
  Dropped(message: dropped.Message)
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
  /// The character's rule, which reads no unit fact.
  Character
  /// The character's rule, given what the unit knows when it has taken the
  /// message: the facts of the row's `reads`.
  CharacterAfterUnit
}

/// A fact about the unit that a rule of the character reads.
pub type Fact {
  /// The units the player has in view.
  PictureFact
  /// Whether the player is alive, and how.
  LifeFact
  /// Where the player is.
  PlaceFact
}

/// A message's feature with its owner and the unit facts its rule reads.
pub type Routed {
  Routed(feature: Feature, owner: Owner, reads: List(Fact))
}

/// One row: a message id, how it arrives, the feature that takes it, its owner
/// and the unit facts the feature's rule reads, and the stages it is taken in.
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

/// The table. A stage not listed for a row logs the message as unhandled, but
/// for 0x058F and a message before the hello reply (the rule ends the
/// connection for both).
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
    CharacterSelect(character_select.Started),
    Link,
    [],
    [AtCharacterSelect],
  ),
  Row(
    create_character_carrier.message_id,
    OnItsOwn,
    CharacterSelect(character_select.CreateAsked),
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
    CharacterSelect(character_select.DeleteAsked),
    Link,
    [],
    [AtCharacterSelect],
  ),
  Row(
    rename_character.message_id,
    OnItsOwn,
    CharacterSelect(character_select.RenameAsked),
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
    Movement(movement.PlayerMoved),
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    world_zone_changed.message_id,
    InsideWorldMessage,
    Movement(movement.ZoneChanged),
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    world_entry_options.message_id,
    InsideWorldMessage,
    Movement(movement.WorldEntryOptionsSent),
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    move_speed_setting.message_id,
    InsideWorldMessage,
    Movement(movement.SpeedChosen),
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    terrain_loaded.message_id,
    InsideWorldMessage,
    Movement(movement.TerrainReady),
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    impact_severity.message_id,
    InsideWorldMessage,
    Movement(movement.ImpactSeverityReported),
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    fell_below_floor.message_id,
    InsideWorldMessage,
    Movement(movement.FellBelowFloor),
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    client_control_echoed.message_id,
    InsideWorldMessage,
    Movement(movement.ControlEchoed),
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    send_chat_line.message_id,
    InsideWorldMessage,
    Chat(chat.LineSent),
    Character,
    [],
    [AtWorld],
  ),
  Row(
    send_whisper.message_id,
    InsideWorldMessage,
    Chat(chat.WhisperSent),
    Character,
    [],
    [AtWorld],
  ),
  Row(
    cast_ability.message_id,
    InsideWorldMessage,
    Cast(cast_state.Pressed),
    Unit,
    [],
    [AtWorld],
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
    cast_objective_ability.message_id,
    InsideWorldMessage,
    Shortcut,
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    client_activate_unit.message_id,
    InsideWorldMessage,
    UnitActivation,
    Unit,
    [],
    [AtWorld],
  ),
  Row(item_use.message_id, InsideWorldMessage, ItemUse, Unit, [], [AtWorld]),
  Row(
    ability_hold.message_id,
    InsideWorldMessage,
    Cast(cast_state.KeyHeld),
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    cancel_cast.message_id,
    InsideWorldMessage,
    Cast(cast_state.Cancelled),
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    client_side_interaction_result.message_id,
    InsideWorldMessage,
    Cast(cast_state.Answered),
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    choose_resurrection.message_id,
    InsideWorldMessage,
    Life(player_life.ResurrectionChosen),
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    innate_index_chosen.message_id,
    InsideWorldMessage,
    Innate(innate_choice.IndexChosen),
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    replay_level_up.message_id,
    InsideWorldMessage,
    LevelUp,
    Character,
    [],
    [AtWorld],
  ),
  Row(dash.message_id, InsideWorldMessage, Dash, Unit, [], [AtWorld]),
  Row(dash_press.message_id, InsideWorldMessage, DashPress, Unit, [], [AtWorld]),
  Row(
    action_set_save.message_id,
    InsideWorldMessage,
    LimitedActionSet,
    CharacterAfterUnit,
    [LifeFact],
    [AtWorld],
  ),
  Row(
    interaction_request.message_id,
    InsideWorldMessage,
    Interaction(interaction.Requested),
    CharacterAfterUnit,
    [PictureFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    dialog_responses_shown.message_id,
    InsideWorldMessage,
    Interaction(interaction.ResponsesShown),
    CharacterAfterUnit,
    [PictureFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    quest_accept.message_id,
    InsideWorldMessage,
    Quest(quest.Accept),
    CharacterAfterUnit,
    [PictureFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    quest_retry.message_id,
    InsideWorldMessage,
    Quest(quest.Retry),
    CharacterAfterUnit,
    [PictureFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    quest_abandon.message_id,
    InsideWorldMessage,
    Quest(quest.Abandon),
    Character,
    [],
    [AtWorld],
  ),
  Row(
    quest_mention.message_id,
    InsideWorldMessage,
    Quest(quest.Mention),
    Character,
    [],
    [AtWorld],
  ),
  Row(
    quest_track.message_id,
    InsideWorldMessage,
    Quest(quest.Track),
    Character,
    [],
    [AtWorld],
  ),
  Row(
    quest_ignore.message_id,
    InsideWorldMessage,
    Quest(quest.Ignore),
    Character,
    [],
    [AtWorld],
  ),
  Row(
    item_move.message_id,
    InsideWorldMessage,
    Inventory(inventory.MoveAsked),
    CharacterAfterUnit,
    [LifeFact],
    [AtWorld],
  ),
  Row(
    item_split.message_id,
    InsideWorldMessage,
    Inventory(inventory.SplitAsked),
    CharacterAfterUnit,
    [LifeFact],
    [AtWorld],
  ),
  Row(
    item_delete.message_id,
    InsideWorldMessage,
    Inventory(inventory.DeleteAsked),
    CharacterAfterUnit,
    [LifeFact],
    [AtWorld],
  ),
  Row(
    quest_turn_in.message_id,
    InsideWorldMessage,
    QuestTurnIn,
    CharacterAfterUnit,
    [PictureFact, LifeFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    vendor_purchase.message_id,
    InsideWorldMessage,
    VendorPurchase,
    CharacterAfterUnit,
    [PictureFact, LifeFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    vendor_purchase.buy_back_message_id,
    InsideWorldMessage,
    VendorBuyback,
    CharacterAfterUnit,
    [PictureFact, LifeFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    vendor_sale.sale_message_id,
    InsideWorldMessage,
    VendorSale,
    CharacterAfterUnit,
    [PictureFact, LifeFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    vendor_sale.junk_message_id,
    InsideWorldMessage,
    VendorSellJunk,
    CharacterAfterUnit,
    [PictureFact, LifeFact, PlaceFact],
    [AtWorld],
  ),
  Row(
    camp_request.message_id,
    InsideWorldMessage,
    Camp(camp.CampAsked),
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    camp_finished.message_id,
    InsideWorldMessage,
    Camp(camp.CampOver),
    Unit,
    [],
    [AtWorld],
  ),
  Row(
    watchdog_report.message_id,
    InsideWorldMessage,
    Dropped(dropped.WatchdogReport),
    Link,
    [],
    [AtWorld],
  ),
  Row(
    frame_time_report.message_id,
    InsideWorldMessage,
    Dropped(dropped.FrameTimeReport),
    Link,
    [],
    [AtWorld],
  ),
  Row(
    network_report.message_id,
    InsideWorldMessage,
    Dropped(dropped.NetworkReport),
    Link,
    [],
    [AtWorld],
  ),
  Row(
    graphics_report.message_id,
    InsideWorldMessage,
    Dropped(dropped.GraphicsReport),
    Link,
    [],
    [AtWorld],
  ),
  Row(
    statistic_event.message_id,
    InsideWorldMessage,
    Dropped(dropped.StatisticEvent),
    Link,
    [],
    [AtWorld],
  ),
  Row(
    client_option.message_id,
    InsideWorldMessage,
    Dropped(dropped.ClientOption),
    Link,
    [],
    [AtWorld],
  ),
  Row(
    scanbot_request.message_id,
    InsideWorldMessage,
    Dropped(dropped.ScanbotRequest),
    Link,
    [],
    [AtWorld],
  ),
  Row(
    own_auctions_request.message_id,
    InsideWorldMessage,
    Dropped(dropped.OwnAuctionsRequest),
    Link,
    [],
    [AtWorld],
  ),
  Row(
    own_commodity_orders_request.message_id,
    InsideWorldMessage,
    Dropped(dropped.OwnCommodityOrdersRequest),
    Link,
    [],
    [AtWorld],
  ),
  Row(
    credd_exchange_request.message_id,
    InsideWorldMessage,
    Dropped(dropped.CreddExchangeRequest),
    Link,
    [],
    [AtWorld],
  ),
  Row(
    trade_cancel.message_id,
    InsideWorldMessage,
    Dropped(dropped.TradeCancel),
    Link,
    [],
    [AtWorld],
  ),
  Row(
    input_key_set_request.message_id,
    InsideWorldMessage,
    Dropped(dropped.InputKeySetRequest),
    Link,
    [],
    [AtWorld],
  ),
  Row(
    pre_game_activity.message_id,
    OnItsOwn,
    Dropped(dropped.PreGameActivity),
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

fn find(
  arrival arrival: Arrival,
  message_id message_id: Int,
) -> Result(Row, Nil) {
  list.find(table, fn(row) {
    row.message_id == message_id && row.arrival == arrival
  })
}

fn placed_of(row: Row) -> Routed {
  Routed(feature: row.feature, owner: row.owner, reads: row.reads)
}

/// The ids of the messages that arrive this way, in the table's order, whatever
/// stage takes them.
pub fn message_ids(arrival arrival: Arrival) -> List(Int) {
  list.filter_map(table, fn(row) {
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
) -> Result(Nil, client_connection.Unwritten) {
  client_connection.written(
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
