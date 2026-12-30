//// The player's request to talk to a unit: the client's 0x07EA, which it sends when
//// the player right-clicks a quest giver, and the client's 0x0356, a feature of the
//// game connection's rule (genesis_prime/connection/connection) taken from inside 0x038C
//// with the player in the world.
////
//// ```
//// 0x7EA {unit, 37}, inside 0x38C ─▶ take(Requested, ...) ─▶ a shown, alive creature or static object whose
////                                                           row gives or receives a quest the client would
////                                                           show, not Hostile, within reach: OpenDialog(unit)
////                                                        ─▶ any other: a log line, nothing written
//// 0x7EA {unit, 0x31}             ─▶ a shown, alive creature of the vendor table, within reach and not
////                                   Hostile: OpenVendor(unit, vendor)
////                                ─▶ any other: RefuseVendor(unit, the client's code) and a log line
//// 0x7EA {unit, 43}               ─▶ a shown, alive creature whose row holds a tradeskill trainer column, for a
////                                   player of level 10 or more, within reach and not Hostile: the trainer's
////                                   window is held on the unit and nothing is written (the client opens its own)
////                                ─▶ any other: a log line, nothing written
//// 0x7EA {unit, 44}               ─▶ a shown, alive creature or static object whose row holds a station column, for a
////                                   player of level 10 or more with an active tradeskill that fits the station,
////                                   within reach and not Hostile: the station's window is held on the unit and
////                                   nothing is written (the client opens its own)
////                                ─▶ any other: a log line, nothing written
//// 0x7EA {unit, 79}               ─▶ a shown, alive creature or static object whose row holds the
////                                   engraving station flag, within reach and not Hostile: the
////                                   engraving station's window is held on the unit and nothing is
////                                   written (the client opens its own)
////                                ─▶ any other: a log line, nothing written
//// 0x7EA {unit, 66 or 67}         ─▶ a shown, alive creature or static object whose row holds the
////                                   bank or realm bank flag, within reach and not Hostile: the
////                                   bank's window is held on the unit and nothing is written
////                                ─▶ any other: a log line, nothing written
//// 0x7EA {unit, 72}               ─▶ a shown, alive creature or static object whose row holds the
////                                   guild bank flag, within reach and not Hostile: the guild
////                                   bank's window is held on the unit and nothing is written
////                                ─▶ any other: a log line, nothing written
//// 0x7EA {unit, 40 or 41}         ─▶ a shown, alive creature whose row names a ResourceConversionGroup of
////                                   that kind, within reach and not Hostile: the converter's window
////                                   is held on the unit and nothing is written (the client opens its own)
////                                ─▶ any other: a log line, nothing written
//// 0x7EA {unit, 75}               ─▶ a shown, alive creature or static object whose row holds the
////                                   commodity exchange flag, within reach and not Hostile: the
////                                   broker's window is held on the unit and nothing is written
////                                ─▶ any other: a log line, nothing written
//// 0x7EA {unit, 76}               ─▶ a shown, alive creature or static object whose row holds the
////                                   auction house flag, within reach and not Hostile: the
////                                   auctioneer's window is held on the unit and nothing is
////                                   written (the client opens its own)
////                                ─▶ any other: a log line, nothing written
//// 0x7EA {unit, 68}               ─▶ nothing: the client opens its mail window itself
//// 0x7EA {0, 0x65}                ─▶ nothing: the client's own end of an interaction
//// 0x356 {}                       ─▶ nothing: the client shows a dialog with more than one response
//// ```
////
//// - **0x0357 alone opens the dialog** (`opcode.0x357`): a click sends the request
////   and nothing opens until the server answers. The client builds the responses
////   from its own quest state, and sends 0x0356 when there is more than one
////   (`opcode.0x356`), which needs no answer.
//// - **The client sends the request** only for a unit that is alive, not Hostile
////   to the player and one that marks a quest interaction kind with a click handler
////   (`0x14047a060`, `0x1405a8d40`), whatever its unit type: a static object (never
////   created dead) is answered as a creature is. So a unit that is not shown, another
////   player's, dead, Hostile, with no quest in its row or with none the player's log
////   shows is one the client would not have sent: it is logged and answered with nothing.
////   The connection goes on, since the picture is one news message stale at worst
////   (genesis_prime/unit/sight/shown).
//// - **The reach** is 6.0 for a quest kind, measured between the two bodies' edges
////   (`0x1403ad690`), plus the 3.0 a request may add (`opcode.0x7ea`). The distance here
////   is on the ground, with the hit radii at scale 1.0, from the player's place at
////   its last movement message; the 3.0 covers both for any distance the client opens at.
//// - **A quest to show** is what the client marks for the creature from the player's quest
////   log (`0x1405a8d40`), which `offers` says for the creature's row: a creature with
////   nothing to show gets no request, and one whose quest the server cannot decide for a
////   table row it lacks is logged and gets no dialog. The rule is
////   genesis_prime/character/quest/quest's (`offers`), which imports this module, so the connection
////   passes it in; the checks the client's accept makes of the log are its too. The
////   client marks the creature before any click, so the order of this check and the
////   reach changes only the reason that is logged.
//// - **A creature an objective names** is marked with the talk kind while an open type 3
////   objective of the player's log names its Creature2 id (`0x140553110`), whatever its
////   row gives, so the client sends the request for it. `take` answers it with the dialog
////   and then `TalkedTo`, which the connection counts (genesis_prime/character/quest/objective); a
////   creature that also offers a quest opens one dialog. Its dead, Hostile and reach checks
////   are the same.
//// - **A unit an open talk goal of the player's event holds** (`event_talk`, which its unit marks
////   from the goals it is told of) is answered with the dialog and then `TellTalk`, whatever its
////   row gives and with no quest to show. The dialog goes first: once the goal is closed the client
////   ignores 0x0357 (`opcode.0x357.order`). With no response to show the client ends the talk at
////   once (`opcode.0x357.no_response`).
//// - **A vendor's request** (kind 0x31) is checked as the client's CheckInteractionTarget
////   checks it (`opcode.0x7ea`), in its order: a unit not in the picture is 59, a unit that is
////   not a creature, a creature with no stock or a dead one is 16, a distance over the reach is
////   17, and a creature Hostile to the player is 62. The client sends none of these, so each
////   is answered as the client would be: 0x106 with the code, then a 0x90b that opens and
////   refuses, which ends the interaction (`opcode.0x90b`), and the log line says why. A
////   player under a crowd control state that takes actions away is 60 and a unit under one
////   61, checked after 59 (`CCStates.flags`). The combat checks are left to the client. The
////   window opens with the stock and the player's buyback list.
//// - **The vendor window ends with any 0x07EA but the one that opens a vendor**: the
////   client sets its interaction kind and closes the previous interaction's window before
////   it sends any 0x07EA, its own end (unit 0, kind 0x65) among them, and it sends 0x00BE only
////   while its kind is 0x31 (`opcode.0x7ea`, `opcode.0xbe`). Each result of `take` says whether the
////   window opens, closes or stays: 0x0356 keeps it, and a refused or unhandled 0x07EA closes it.
//// - **A trainer's click** (kind 43) is answered with nothing: the client opens its own window
////   inside the click (`0x1403a71f0`), so the server holds the window on the unit with the
////   tradeskills it lists (genesis_prime/character/tradeskill/tradeskill_trainer), which a
////   learn (0x0857) is taken from. The client marks a unit with kind 43 only when its Creature2
////   `tradeSkillIdTrainer` is not 0 and the player's level is at least 10
////   (`0x140479560.trainer_kinds`), and sends no click for a unit that is gone, dead, not a
////   creature, Hostile to the player or beyond the reach (`0x1403add00`,
////   `0x1403e85d0.interaction_check`), so the server refuses each as a value the client would
////   not send. The reach is the quest kinds' 6.0 plus the 3.0 a request may add
////   (`0x140c48150.43`), as for the vendor's.
//// - **A station's click** (kind 44) is answered with nothing too: the client opens its crafting
////   window inside the click (`0x14039d880`), so the server holds the window on the unit and
////   writes nothing. The client marks a unit with kind 44 only when its Creature2
////   `tradeSkillIdStation` is not 0, the player's level is at least 10 and an active
////   tradeskill fits (`0x140479560.station_kind`, `0x1403a0e80`): the Tradeskill row's flags hold
////   bit 4 or 8 and the station is -1 or the tradeskill's own id. The kind is not offered on a
////   dead unit or a Hostile one and has the trainer's reach (`0x140c48150`), so the server
////   refuses each as a value the client would not send.
//// - **An engraving station's click** (kind 79), where runes are made, is as the broker's: the
////   client opens its own window and marks a unit so when its Creature2 activationFlags hold bit
////   0x400000, with no level or tradeskill test (`Creature2.activationFlags.engraving`,
////   `0x140479560.engraving_kind`). A rune is crafted only while the window is held and its unit
////   passes the check again (`station_held`).
//// - **A banker's click** (kind 66, or 67 for the account's realm bank) is answered with
////   nothing: the client opens its own window, so the server holds the window on the unit.
////   The client marks a unit so when its Creature2 activationFlags hold bit 0x1 or
////   0x10000000 (`Creature2.activationFlags.bank`). The window opens a bank only while its
////   unit passes the same check at the move (`bank_held`), with the reach of 9.0. A banker
////   is spawned as a creature or as a static object.
//// - **A guild banker's click** (kind 72) is answered as a banker's: the client opens its
////   window itself (`0x1403a71f0`). The client marks a unit so when its Creature2
////   activationFlags hold bit 0x8000 (`0x140479560`). A money move (0x04A8) carries no unit,
////   so it is made only while this window is held and its unit passes the check again
////   (`guild_banker_held`).
//// - **A converter's click** (kind 40 for items into items, 41 for the kinds that give
////   reputation) is answered with nothing: the client opens its own window
////   (`Creature2.resourceConversionGroupId`). A conversion (0x00D7) carries no unit, so it is
////   taken only while the window is held and its unit passes the same check
////   (`converter_held`). The reach is the quest kinds' 6.0 plus the 3.0 a request may add.
//// - **A commodity broker's click** (kind 75) is answered with nothing: the client opens its own
////   window inside the click (`0x1403a71f0`), and marks a unit so when its Creature2
////   activationFlags hold bit 0x20000 (`Creature2.activationFlags.market`). A post is taken
////   only while the window is held and its unit passes the same check (`broker_held`); a
////   cancel, the prices and the player's own orders need no window.
//// - **An auctioneer's click** (kind 76) is as the broker's: the client opens its own window and
////   marks a unit so when its Creature2 activationFlags hold bit 0x40000
////   (`Creature2.activationFlags.market`). A post and a bid are taken only while the window is
////   held (`auctioneer_held`); a cancel, a search and the player's own auctions need no window.
//// - **A stylist's click** (kind 69) is as the broker's: the client opens its own window and
////   marks a unit so when its Creature2 activationFlags hold bit 0x1000
////   (`Creature2.activationFlags.stylist`). A new look is taken only while the window is held
////   (`stylist_held`).
//// - **A flight path creature's click** (kinds 45 to 48) is answered with no window of the
////   server's: the client opens its taxi map or the shuttle's prompt inside the click
////   (`0x140c48150.taxi_and_chair`), and the window is held on the unit. The client sends the one
////   kind it marks the creature with for this player (`taxi_unlock.chosen`), so a request of
////   another kind, of a creature with no node or of a node the client keeps out of its taxi graph
////   is refused. Kind 47, a node the player does not hold that is not open, also unlocks it
////   (`UnlockTaxiNode`). A purchase is taken only while the window is held and its unit passes
////   the click's own checks (`flight_path_held`).
//// - **One check serves the kinds that open a window on a creature** (`click_check`): the
////   shown unit, creature or static object, its life, its disposition, the reach and the
////   kind's own row check. The vendor's order is the client's CheckInteractionTarget. The
////   client sends no click of the quest, trainer and station kinds that fails a check, so the
////   order of theirs is the server's own choice; each kind keeps its own refusals.
//// - **A kind no step takes** is logged, not answered: any kind but 37, 0x31, 40, 41, 43 to 48, 66 to
////   70, 75 and 76 waits for a step of its own.
//// - **A log line** is a warning the first time its reason is met on the connection
////   and a debug line after, so a client that repeats a click is not a flood.

import genesis_prime/character/item/bank
import genesis_prime/character/item/conversion_window
import genesis_prime/character/taxi_unlock
import genesis_prime/character/tradeskill/tradeskill_trainer
import genesis_prime/character/vendor/vendor.{type Vendor, type Vendors}
import genesis_prime/data/gap
import genesis_prime/data/kind/conversion_kind
import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/message/dialog_responses_shown.{
  type DialogResponsesShown,
}
import genesis_prime/data/message/interaction_request.{type InteractionRequest}
import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/id.{type Creature2Id, TradeskillId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group.{type Unit}
import genesis_prime/platform/step/step.{type LogLevel, LogDebug, LogWarning}
import genesis_prime/platform/store/store.{type HeldTradeskill}
import genesis_prime/shared/combat/area
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/unit_facts.{type Facts}
import gleam/bool
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// An interaction message of the client, read.
pub type Asked {
  /// 0x07EA.
  RequestAsked(request: InteractionRequest)
  /// 0x0356, which carries nothing.
  ResponsesShownAsked(shown: DialogResponsesShown)
}

/// What the rule asks the connection to do.
pub type Effect {
  /// Write a log line.
  Log(level: LogLevel, text: String)
  /// Write 0x0357, which opens the unit's dialog.
  OpenDialog(unit_id: Int)
  /// The player talked to a creature that an open objective names (a type 3, or a type 18
  /// whose bit for the unit is clear): the connection counts the talk
  /// (genesis_prime/character/quest/objective), after the dialog is opened.
  TalkedTo(target: Unit, checklist_index: Int)
  /// The player talked to a unit that an open talk goal of its event holds: the connection
  /// tells its map, after the dialog is opened.
  TellTalk(unit_id: Int)
  /// Write 0x090B with the vendor's stock, which opens its window, then 0x00BC with the
  /// player's buyback list, which the connection holds.
  OpenVendor(unit_id: Int, vendor: Vendor)
  /// Write 0x0106 with the code the client's own check would have shown, then the 0x090B
  /// that refuses, which ends the interaction.
  RefuseVendor(unit_id: Int, code: Int)
  /// The player clicked a flight path creature whose node the client marked as new (kind 47):
  /// the connection saves the node as unlocked and writes 0x0186 after the store's answer.
  UnlockTaxiNode(node_id: Int)
}

/// The window the player has open: a vendor's, which a purchase is made from
/// (genesis_prime/character/vendor/vendor_purchase), a tradeskill trainer's, which a learn
/// is taken from (genesis_prime/character/tradeskill/tradeskill_trainer), or a crafting
/// station's, which the client opens on its own and which no request of the server
/// uses. The client has one interaction at a time, so the player holds one window.
pub type OpenWindow {
  /// The vendor's window is open on this unit.
  Vendor(opened: vendor.Opened)
  /// The tradeskill trainer's window is open on this unit.
  Trainer(opened: tradeskill_trainer.Opened)
  /// The crafting station's window is open on this unit.
  Station(unit_id: Int)
  /// The engraving station window is open on this unit, which runes are made at.
  EngravingStation(unit_id: Int)
  /// The bank window is open on this unit.
  Banker(unit_id: Int)
  /// The realm bank window is open on this unit.
  RealmBanker(unit_id: Int)
  /// The guild registrar's window is open on this unit.
  Registrar(unit_id: Int)
  /// The guild bank's window is open on this unit.
  GuildBanker(unit_id: Int)
  /// The commodity exchange window is open on this broker.
  Broker(unit_id: Int)
  /// The auction house window is open on this auctioneer.
  Auctioneer(unit_id: Int)
  /// The converter's window is open on this creature, opened by a click of `kind`.
  Converter(unit_id: Int, kind: Int)
  /// The stylist's window is open on this unit.
  Stylist(unit_id: Int)
  /// The taxi map or the shuttle's prompt is open on this flight path creature.
  FlightPath(unit_id: Int)
}

/// What a message does to the window the player has open.
pub type Window {
  /// This window is open.
  Opens(opened: OpenWindow)
  /// The player has no window open.
  Closes
  /// The window is as it was.
  Keeps
}

/// The vendor's window of the held window, if the held window is a vendor's.
pub fn vendor_of(window window: Option(OpenWindow)) -> Option(vendor.Opened) {
  case window {
    Some(Vendor(opened:)) -> Some(opened)
    _ -> None
  }
}

/// The trainer's window of the held window, if the held window is a trainer's.
pub fn trainer_of(
  window window: Option(OpenWindow),
) -> Option(tradeskill_trainer.Opened) {
  case window {
    Some(Trainer(opened:)) -> Some(opened)
    _ -> None
  }
}

/// The window after a message: what the message says, or the window as it was.
pub fn after(
  window window: Window,
  held held: Option(OpenWindow),
) -> Option(OpenWindow) {
  case window {
    Opens(opened:) -> Some(opened)
    Closes -> None
    Keeps -> held
  }
}

/// The effects of a message, what it does to the vendor window and the reasons now
/// logged on the connection.
pub type Taken {
  Taken(effects: List(Effect), window: Window, logged: Set(String))
}

/// What a player's quest log says of a creature's quests, as the client marks the
/// creature (`0x1405a8d40`).
pub type Offer {
  /// A quest of the creature shows its dialog.
  Offered
  /// No quest of the creature shows its dialog.
  NothingToOffer
  /// No quest of the creature shows its dialog, and a check of one needed a table row
  /// the tables lack: the quest and a sentence that says which row.
  Undecided(quest_id: Int, cause: String)
}

/// Why a request is answered with nothing.
type Declined {
  NotShown(unit_id: Int)
  NotACreature(unit_id: Int)
  Dead(unit_id: Int)
  HostileToPlayer(unit_id: Int)
  NoQuest(unit_id: Int, creature_id: Creature2Id)
  NothingOffered(unit_id: Int, creature_id: Creature2Id)
  OfferUndecided(
    unit_id: Int,
    creature_id: Creature2Id,
    quest_id: Int,
    cause: String,
  )
  TooFar(unit_id: Int)
  NotATrainer(unit_id: Int, creature_id: Creature2Id)
  BelowTrainerLevel(unit_id: Int, level: Int)
  NotAStation(unit_id: Int, creature_id: Creature2Id)
  /// The unit's Creature2 row lacks the activationFlags bit of the kind's window.
  Unflagged(window: FlaggedWindow, creature_id: Creature2Id)
  BelowStationLevel(unit_id: Int, level: Int)
  NoStationTradeskill(unit_id: Int, creature_id: Creature2Id, station: Int)
  NotAFlightPath(unit_id: Int, creature_id: Creature2Id)
  NoTaxiNodeRow(unit_id: Int, creature_id: Creature2Id, node_id: Int)
  NoTaxiNodeLocation(unit_id: Int, node_id: Int)
  TaxiNodeOutOfGraph(unit_id: Int, node_id: Int)
  TaxiNodeOfOtherFaction(unit_id: Int, node_id: Int, faction_enum: Int)
  TaxiKindNotChosen(unit_id: Int, node_id: Int, asked: Int, chosen: Int)
  KindNotTaken(kind: Int)
}

/// Why a vendor request is refused with the client's code: the unit, the code
/// (`opcode.0x7ea`), the reason that is logged once, and what to say of the unit.
pub type VendorRefusal {
  VendorRefusal(unit_id: Int, code: Int, reason: VendorReason, why: String)
}

/// The check a vendor request breaks, in the order of the client's
/// CheckInteractionTarget (`opcode.0x7ea`).
pub type VendorReason {
  PlayerUnderControl
  VendorUnderControl
  VendorNotShown
  VendorNotACreature
  VendorNoStock
  VendorDead
  VendorTooFar
  VendorHostile
}

/// Whether the vendor's window is checked against the reach of a request.
pub type ReachCheck {
  /// The distance between the two edges is no more than the request's reach.
  CheckReach
  /// The request has a range of its own, which the caller checks.
  SkipReach
}

/// The words a reason is logged under, one key for each reason.
pub fn reason_key(reason reason: VendorReason) -> String {
  case reason {
    PlayerUnderControl -> "player under control"
    VendorUnderControl -> "vendor under control"
    VendorNotShown -> "not shown"
    VendorNotACreature -> "not a creature"
    VendorNoStock -> "no stock"
    VendorDead -> "dead"
    VendorTooFar -> "too far"
    VendorHostile -> "hostile"
  }
}

/// The kind of a request to talk to a quest giver (`opcode.0x7ea`).
const talk_to = 37

/// The kinds of the click on a creature that converts resources: items into items, and every
/// kind that gives reputation (`Creature2.resourceConversionGroupId`).
const convert_item_kind = 40

const convert_rep_kind = 41

/// The kind of a request to open a vendor's window (`opcode.0x7ea`).
const vendor_kind = 0x31

/// The kind of a request to open a tradeskill trainer's window (`0x1403a71f0`).
pub const trainer_kind = 43

/// The kind of a request to open a crafting station's window (`0x140479560.station_kind`).
pub const station_kind = 44

/// The kind of a request to open an engraving station's window
/// (`0x140479560.engraving_kind`).
pub const engraving_kind = 79

/// The kind of a request to open the character's bank (`Creature2.activationFlags.bank`).
pub const bank_kind = 66

/// The kind of a request to open the account's realm bank.
pub const realm_bank_kind = 67

/// The kind of a click on a mailbox (`opcode.0xb3.doors`): the client opens its mail window
/// itself (`Mail.OnMailBoxActivate`) and expects no answer.
const mailbox_kind = 68

/// The kind of a request to open the guild registrar's window (`0x1403a71f0`): the client
/// opens the window itself and expects no answer.
pub const registrar_kind = 70

/// The Creature2 activationFlags bit of a guild registrar.
const registrar_flag = 0x100

/// The kind of a request to open a guild bank's window (`0x1403a71f0`): the client opens the
/// window itself and expects no answer.
pub const guild_bank_kind = 72

/// The Creature2 activationFlags bit of a guild banker (`0x140479560`).
const guild_bank_flag = 0x8000

/// The kind of a request to open a stylist's window (`Creature2.activationFlags.stylist`).
pub const stylist_kind = 69

/// The Creature2 activationFlags bit of a stylist (`Creature2.activationFlags.stylist`).
const stylist_flag = 0x1000

/// The kind of a request to open the commodity exchange's window (`0x1403a71f0`).
pub const commodity_kind = 75

/// The Creature2 activationFlags bit of a commodity broker (`Creature2.activationFlags.market`).
const commodity_flag = 0x20000

/// The kind of a request to open the auction house's window.
pub const auction_kind = 76

/// The Creature2 activationFlags bit of an auctioneer (`Creature2.activationFlags.market`).
const auction_flag = 0x40000

/// The Creature2 activationFlags bit of an engraving station
/// (`Creature2.activationFlags.engraving`).
const engraving_flag = 0x400000

/// The Creature2 activationFlags bit of a banker (`Creature2.activationFlags.bank`).
pub const bank_flag = 0x1

/// The Creature2 activationFlags bit of a realm banker (`Creature2.activationFlags.bank`).
pub const realm_bank_flag = 0x10000000

/// The lowest level at which the client marks a unit with the trainer kind
/// (`0x140479560.trainer_kinds`).
pub const trainer_level = 10

/// The kind, with unit 0, that ends an interaction (`opcode.0x7ea`).
const end = 0x65

/// Vendor_NoVendor, the client's code for a unit that is not in its picture.
const vendor_no_vendor = 59

/// Vendor_NotAVendor, the client's code for a unit that is not a creature of the
/// vendor table, or is dead.
const vendor_not_a_vendor = 16

/// Vendor_TooFar, the client's code for a vendor beyond the reach.
const vendor_too_far = 17

/// Vendor_Vendor_Disposition, the client's code for a vendor Hostile to the player.
const vendor_disposition = 62

/// Vendor_Buyer_NoActionCC.
const vendor_buyer_no_action = 60

/// Vendor_Vendor_NoActionCC.
const vendor_no_action = 61

/// The Tradeskill flags of a crafting profession: bit 4 (circuit board) or bit 8 (coordinate)
/// (`0x1403a0e80`).
const crafting_flags = 12

/// The edge to edge distance a request is answered within: 6.0 for a quest kind
/// (`0x1403ad690`) and for the vendor kind (`0x140c48160`, entry 0x31), and the 3.0 a
/// request may add (`opcode.0x7ea`).
const reach = 9.0

/// What a message is answered with: the dialog's opening for a request to talk to a
/// giver within reach, a log line for one that is declined, and nothing for the
/// client's own end and for 0x0356. `facts` are the units as they stand now.
pub fn take(
  asked asked: Asked,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
  vendors vendors: Vendors,
  offers offers: fn(Creature2) -> Offer,
  talk_targets talk_targets: fn(Unit, Int) -> Bool,
  tradeskills tradeskills: List(HeldTradeskill),
  taxi_nodes taxi_nodes: List(Int),
  logged logged: Set(String),
) -> Taken {
  case asked {
    ResponsesShownAsked(..) -> Taken(effects: [], window: Keeps, logged:)
    RequestAsked(request:) ->
      case request.kind, request.unit_id {
        kind, _ if kind == talk_to ->
          case
            talked_to(
              unit_id: request.unit_id,
              player:,
              facts:,
              tables:,
              offers:,
              talk_targets:,
            )
          {
            Ok(talked) ->
              Taken(
                effects: dialog_effects(unit_id: request.unit_id, talked:),
                window: Closes,
                logged:,
              )
            Error(declined) -> declined_with(declined:, logged:)
          }
        kind, _ if kind == vendor_kind ->
          case
            vendor_clicked(
              unit_id: request.unit_id,
              player:,
              facts:,
              tables:,
              vendors:,
            )
          {
            Ok(opened) ->
              Taken(
                effects: [
                  OpenVendor(unit_id: request.unit_id, vendor: opened),
                ],
                window: Opens(
                  opened: Vendor(opened: vendor.Opened(
                    unit_id: request.unit_id,
                    vendor: opened,
                  )),
                ),
                logged:,
              )
            Error(refusal) -> vendor_refused_with(refusal:, logged:)
          }
        kind, _ if kind == trainer_kind ->
          case
            trainer_opened(unit_id: request.unit_id, player:, facts:, tables:)
          {
            Ok(opened) ->
              Taken(
                effects: [],
                window: Opens(opened: Trainer(opened:)),
                logged:,
              )
            Error(declined) -> declined_with(declined:, logged:)
          }
        kind, _ if kind == station_kind ->
          case
            station_opened(
              unit_id: request.unit_id,
              player:,
              facts:,
              tables:,
              tradeskills:,
            )
          {
            Ok(Nil) ->
              Taken(
                effects: [],
                window: Opens(opened: Station(unit_id: request.unit_id)),
                logged:,
              )
            Error(declined) -> declined_with(declined:, logged:)
          }
        kind, _
          if kind >= taxi_unlock.shuttle_kind
          && kind <= taxi_unlock.known_node_kind
        ->
          case
            taxi_clicked(
              unit_id: request.unit_id,
              kind:,
              player:,
              facts:,
              tables:,
              taxi_nodes:,
            )
          {
            Ok(effects) ->
              Taken(
                effects:,
                window: Opens(opened: FlightPath(unit_id: request.unit_id)),
                logged:,
              )
            Error(declined) -> declined_with(declined:, logged:)
          }
        kind, _ if kind == mailbox_kind ->
          Taken(effects: [], window: Closes, logged:)
        kind, 0 if kind == end -> Taken(effects: [], window: Closes, logged:)
        kind, _ ->
          case flagged_window(kind:, unit_id: request.unit_id) {
            Ok(window) ->
              case flagged_checked(window:, player:, facts:, tables:) {
                Ok(_) ->
                  Taken(
                    effects: [],
                    window: Opens(opened: window.opened),
                    logged:,
                  )
                Error(declined) -> declined_with(declined:, logged:)
              }
            Error(Nil) -> declined_with(declined: KindNotTaken(kind:), logged:)
          }
      }
  }
}

/// A window a unit opens for what its Creature2 row holds: one bit of its activationFlags (a
/// bank, the guild registrar's, the commodity broker's, the auctioneer's and the engraving
/// station's), or a ResourceConversionGroup (a converter's).
type FlaggedWindow {
  FlaggedWindow(
    unit_id: Int,
    /// The kind of the click that opens it.
    kind: Int,
    /// The click its check is named by.
    click: Click,
    /// What the unit's row has, and what a row with it is.
    mark: Mark,
    named: String,
    /// The window held on the unit.
    opened: OpenWindow,
  )
}

/// What a Creature2 row holds for a window to open.
type Mark {
  /// This bit of its activationFlags.
  Flag(Int)
  /// A ResourceConversionGroup whose window the click's kind opens (`converter_kind`).
  Conversion
}

/// The window a click of `kind` on the unit opens for what its row holds; an error for a kind
/// that opens none so.
fn flagged_window(
  kind kind: Int,
  unit_id unit_id: Int,
) -> Result(FlaggedWindow, Nil) {
  let window = fn(click, mark, named, opened) {
    Ok(FlaggedWindow(unit_id:, kind:, click:, mark:, named:, opened:))
  }
  case kind {
    _ if kind == bank_kind ->
      window(BankClick, Flag(bank_flag), "a banker", Banker(unit_id:))
    _ if kind == realm_bank_kind ->
      window(
        BankClick,
        Flag(realm_bank_flag),
        "a banker",
        RealmBanker(unit_id:),
      )
    _ if kind == registrar_kind ->
      window(
        RegistrarClick,
        Flag(registrar_flag),
        "a guild registrar",
        Registrar(unit_id:),
      )
    _ if kind == guild_bank_kind ->
      window(
        BankClick,
        Flag(guild_bank_flag),
        "a guild banker",
        GuildBanker(unit_id:),
      )
    _ if kind == commodity_kind ->
      window(
        MarketClick,
        Flag(commodity_flag),
        "a commodity broker",
        Broker(unit_id:),
      )
    _ if kind == auction_kind ->
      window(
        MarketClick,
        Flag(auction_flag),
        "an auctioneer",
        Auctioneer(unit_id:),
      )
    _ if kind == stylist_kind ->
      window(StylistClick, Flag(stylist_flag), "a stylist", Stylist(unit_id:))
    _ if kind == engraving_kind ->
      window(
        StationClick,
        Flag(engraving_flag),
        "an engraving station",
        EngravingStation(unit_id:),
      )
    _ if kind == convert_item_kind || kind == convert_rep_kind ->
      window(
        ConverterClick,
        Conversion,
        "a converter",
        Converter(unit_id:, kind:),
      )
    _ -> Error(Nil)
  }
}

/// Whether the player may use the window's unit now: the click's check with reach (shown,
/// alive, not Hostile to the player), then that the unit's Creature2 row holds what opens the
/// window. Gives that row.
fn flagged_checked(
  window window: FlaggedWindow,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Result(Creature2, Declined) {
  let FlaggedWindow(unit_id:, click:, mark:, kind:, ..) = window
  click_check(
    click:,
    unit_id:,
    player:,
    facts:,
    tables:,
    reach: CheckReach,
    own: fn(talkable) {
      let creature_id = talkable.creature_id
      let row = spawn.row_of_spawned(tables:, creature_id:)
      let marked = case mark {
        Flag(flag) -> int.bitwise_and(row.activation_flags, flag) != 0
        Conversion ->
          converter_kind(tables:, group_id: row.resource_conversion_group_id)
          == Ok(kind)
      }
      use <- bool.guard(
        when: !marked,
        return: Error(Unflagged(window:, creature_id:)),
      )
      Ok(row)
    },
  )
  |> result.map(fn(found) { found.1 })
  |> result.map_error(declined_by(refused: _, unit_id:))
}

/// Whether the registrar's window is held on the unit and the unit still passes the click's
/// check.
pub fn registrar_held(
  window window: Option(OpenWindow),
  unit_id unit_id: Int,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Bool {
  flagged_held(
    window:,
    kind: registrar_kind,
    unit_id:,
    player:,
    facts:,
    tables:,
  )
}

/// Whether a registrar's window is held and its unit still passes the click's check, for the
/// change of a guild's standard, which names no unit.
pub fn any_registrar_held(
  window window: Option(OpenWindow),
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Bool {
  unit_window_held(window:, kind: registrar_kind, player:, facts:, tables:)
}

/// Whether the window held is the one a click of `kind` opens on the unit, and the unit still
/// passes that click's check.
fn flagged_held(
  window window: Option(OpenWindow),
  kind kind: Int,
  unit_id unit_id: Int,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Bool {
  case flagged_window(kind:, unit_id:) {
    Ok(wanted) ->
      window == Some(wanted.opened)
      && result.is_ok(flagged_checked(window: wanted, player:, facts:, tables:))
    Error(Nil) -> False
  }
}

/// Whether the broker's window is held and its unit still passes the click's check.
pub fn broker_held(
  window window: Option(OpenWindow),
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Bool {
  unit_window_held(window:, kind: commodity_kind, player:, facts:, tables:)
}

/// Whether the auctioneer's window is held and its unit still passes the click's check.
pub fn auctioneer_held(
  window window: Option(OpenWindow),
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Bool {
  unit_window_held(window:, kind: auction_kind, player:, facts:, tables:)
}

/// Whether the stylist's window is held and its unit still passes the click's check.
pub fn stylist_held(
  window window: Option(OpenWindow),
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Bool {
  unit_window_held(window:, kind: stylist_kind, player:, facts:, tables:)
}

/// Whether a guild bank's window is held and its unit still passes the click's check.
pub fn guild_banker_held(
  window window: Option(OpenWindow),
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Bool {
  unit_window_held(window:, kind: guild_bank_kind, player:, facts:, tables:)
}

/// Whether the window held is the one a click of `kind` opens on the unit it holds, for a
/// request that names no unit (a market's, a guild's), and that unit still passes the
/// click's check.
fn unit_window_held(
  window window: Option(OpenWindow),
  kind kind: Int,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Bool {
  case window {
    Some(Broker(unit_id:))
    | Some(Auctioneer(unit_id:))
    | Some(GuildBanker(unit_id:))
    | Some(Registrar(unit_id:))
    | Some(Stylist(unit_id:)) ->
      flagged_held(window:, kind:, unit_id:, player:, facts:, tables:)
    None
    | Some(Vendor(..))
    | Some(Trainer(..))
    | Some(Station(..))
    | Some(EngravingStation(..))
    | Some(Banker(..))
    | Some(RealmBanker(..))
    | Some(Converter(..))
    | Some(FlightPath(..)) -> False
  }
}

/// What a click on a flight path creature does: the node is saved when the client marked it as
/// new (kind 47), and nothing is done for the other kinds. The kind must be the one the client
/// marks the creature with for this player (`taxi_unlock.chosen`). The unit is checked as any
/// creature a window opens on is.
fn taxi_clicked(
  unit_id unit_id: Int,
  kind kind: Int,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
  taxi_nodes taxi_nodes: List(Int),
) -> Result(List(Effect), Declined) {
  click_check(
    click: TaxiClick,
    unit_id:,
    player:,
    facts:,
    tables:,
    reach: CheckReach,
    own: fn(talkable) {
      let creature_id = talkable.creature_id
      let row = spawn.row_of_spawned(tables:, creature_id:)
      use #(node_id, chosen) <- result.try(
        taxi_unlock.chosen(
          tables:,
          row:,
          faction: player.faction,
          level: player.level,
          held: taxi_nodes,
        )
        |> result.map_error(taxi_declined(refused: _, unit_id:, creature_id:)),
      )
      let held_again =
        chosen == taxi_unlock.known_node_kind
        && list.contains(taxi_nodes, node_id)
      case kind == chosen, kind == taxi_unlock.new_node_kind {
        True, True -> Ok([UnlockTaxiNode(node_id:)])
        True, False -> Ok([])
        // The client may keep kind 47 on a unit already in view after the node is unlocked:
        // `0x140479560.taxi_kinds` leaves open whether the unit is rebuilt then. A held node is
        // taken as a no-op until that is settled, and is not blamed on the client.
        False, True if held_again ->
          Ok([
            Log(
              level: LogDebug,
              text: "0x07EA kind 47 names unit "
                <> int.to_string(unit_id)
                <> ", whose taxi node "
                <> int.to_string(node_id)
                <> " the player already holds: nothing is done",
            ),
          ])
        False, _ ->
          Error(TaxiKindNotChosen(unit_id:, node_id:, asked: kind, chosen:))
      }
    },
  )
  |> result.map(fn(found) { found.1 })
  |> result.map_error(declined_by(refused: _, unit_id:))
}

/// The reason a request is declined, from the reason the client marks the creature with no kind.
fn taxi_declined(
  refused refused: taxi_unlock.Refusal,
  unit_id unit_id: Int,
  creature_id creature_id: Creature2Id,
) -> Declined {
  case refused {
    taxi_unlock.NotAFlightPath -> NotAFlightPath(unit_id:, creature_id:)
    taxi_unlock.NoNodeRow(node_id:) ->
      NoTaxiNodeRow(unit_id:, creature_id:, node_id:)
    taxi_unlock.NoNodeLocation(node_id:) ->
      NoTaxiNodeLocation(unit_id:, node_id:)
    taxi_unlock.NodeOutOfGraph(node_id:) ->
      TaxiNodeOutOfGraph(unit_id:, node_id:)
    taxi_unlock.NodeOfOtherFaction(node_id:, faction_enum:) ->
      TaxiNodeOfOtherFaction(unit_id:, node_id:, faction_enum:)
  }
}

/// The unit the player talked to, whether an open objective counts the talk, and whether an open
/// talk goal of its event holds the unit.
type Talked {
  Talked(target: Unit, checklist_index: Int, counted: Bool, event_talk: Bool)
}

/// The dialog's opening, then the talk's count when an open objective names the creature, then the
/// tell of the map when an event's goal holds the unit.
fn dialog_effects(unit_id unit_id: Int, talked talked: Talked) -> List(Effect) {
  let counted = case talked.counted {
    True -> [
      TalkedTo(target: talked.target, checklist_index: talked.checklist_index),
    ]
    False -> []
  }
  let told = case talked.event_talk {
    True -> [TellTalk(unit_id:)]
    False -> []
  }
  list.flatten([[OpenDialog(unit_id:)], counted, told])
}

/// The unit whose dialog the player may open: the unit is a shown creature or static
/// object that is alive, not Hostile to the player and within reach, and either one an
/// open objective names (`talk_targets`, whatever its row gives), or one whose row gives
/// or receives a quest that `offers` says the player's log shows. The client's check
/// reads the unit's row, life, disposition and range and not its unit type
/// (`0x14047a060`, `0x1403add00`). The unit's Creature2 row and the player's Race row
/// are in the tables (the load fails otherwise), so a missing one crashes.
fn talked_to(
  unit_id unit_id: Int,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
  offers offers: fn(Creature2) -> Offer,
  talk_targets talk_targets: fn(Unit, Int) -> Bool,
) -> Result(Talked, Declined) {
  use #(talkable, #(talked, row)) <- result.try(
    click_check(
      click: TalkClick,
      unit_id:,
      player:,
      facts:,
      tables:,
      reach: CheckReach,
      own: fn(talkable) {
        let unit_facts.Talkable(creature_id:, checklist_index:, event_talk:, ..) =
          talkable
        let row = spawn.row_of_spawned(tables:, creature_id:)
        let unit =
          spawn.shown_unit(creature: row, faction_id: talkable.faction_id)
        let target = talk_targets(unit, checklist_index)
        use <- bool.guard(
          when: !target
            && !event_talk
            && !creature_quest.gives_or_receives_quest(row),
          return: Error(NoQuest(unit_id:, creature_id:)),
        )
        let talked =
          Talked(target: unit, checklist_index:, counted: target, event_talk:)
        Ok(#(talked, row))
      },
    )
    |> result.map_error(declined_by(refused: _, unit_id:)),
  )
  use <- bool.guard(
    when: talked.counted || talked.event_talk,
    return: Ok(talked),
  )
  let creature_id = talkable.creature_id
  case offers(row) {
    Offered -> Ok(talked)
    NothingToOffer -> Error(NothingOffered(unit_id:, creature_id:))
    Undecided(quest_id:, cause:) ->
      Error(OfferUndecided(unit_id:, creature_id:, quest_id:, cause:))
  }
}

/// A kind of click that opens a window on a creature, for the one check they share.
pub type Click {
  TalkClick
  VendorClick
  TrainerClick
  StationClick
  TaxiClick
  /// A chair, which the client lets a player sit in: a living, non-hostile creature or object.
  ChairClick
  /// A banker or realm banker, a creature or a static object.
  BankClick
  RegistrarClick
  MarketClick
  StylistClick
  /// A creature whose window converts resources.
  ConverterClick
}

/// Why the shared check refuses a click, or the refusal of the kind's own row check.
pub type ClickRefused(own) {
  ClickNotShown
  ClickNotACreature
  ClickDead
  ClickHostile
  ClickTooFar
  ClickOwn(refused: own)
}

/// The unit the player may click for this kind of click, with what the kind's own row check
/// found, or why not: the check every kind that opens a window on a creature shares. A unit
/// not in the picture, or another player's, is refused first. The kinds then differ only in
/// the order of the rest and in whether a static object may be clicked:
/// - the vendor's order is the client's CheckInteractionTarget (`opcode.0x7ea`): a creature
///   only, then the row (`own`), alive, the reach, not Hostile;
/// - the quest, trainer, station, chair, bank, guild registrar and broker kinds, which the client
///   sends only for a unit that passes each check (`0x1403e85d0.interaction_check`), are
///   checked alive, not Hostile, the row, the reach, for a creature or a static object.
/// `reach` says whether the distance is checked: a trade with a range of its own skips it.
pub fn click_check(
  click click: Click,
  unit_id unit_id: Int,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
  reach reach_check: ReachCheck,
  own own: fn(unit_facts.Talkable) -> Result(found, own),
) -> Result(#(unit_facts.Talkable, found), ClickRefused(own)) {
  use fact <- result.try(
    dict.get(facts.units, unit_id) |> result.replace_error(ClickNotShown),
  )
  use talkable <- result.try(case fact, click {
    unit_facts.Creature(talkable:), _ -> Ok(talkable)
    unit_facts.Object(talkable:), TalkClick
    | unit_facts.Object(talkable:), TrainerClick
    | unit_facts.Object(talkable:), StationClick
    | unit_facts.Object(talkable:), TaxiClick
    | unit_facts.Object(talkable:), ChairClick
    | unit_facts.Object(talkable:), BankClick
    | unit_facts.Object(talkable:), RegistrarClick
    | unit_facts.Object(talkable:), MarketClick
    | unit_facts.Object(talkable:), StylistClick
    | unit_facts.Object(talkable:), ConverterClick
    -> Ok(talkable)
    unit_facts.Object(..), VendorClick | unit_facts.AnotherPlayer(..), _ ->
      Error(ClickNotACreature)
  })
  let alive = fn() {
    use <- bool.guard(when: !talkable.alive, return: Error(ClickDead))
    Ok(Nil)
  }
  let in_reach = fn() {
    use <- bool.guard(
      when: reach_check == CheckReach
        && !within_reach(
        player:,
        tables:,
        place: talkable.place,
        unit_radius: talkable.hit_radius,
      ),
      return: Error(ClickTooFar),
    )
    Ok(Nil)
  }
  let not_hostile = fn() {
    use <- bool.guard(
      when: interaction_player.hostile_to(
        player:,
        hostile_to: talkable.hostile_to,
      ),
      return: Error(ClickHostile),
    )
    Ok(Nil)
  }
  let row = fn() { own(talkable) |> result.map_error(ClickOwn) }
  case click {
    VendorClick -> {
      use found <- result.try(row())
      use _ <- result.try(alive())
      use _ <- result.try(in_reach())
      use _ <- result.try(not_hostile())
      Ok(#(talkable, found))
    }
    TalkClick
    | TrainerClick
    | StationClick
    | TaxiClick
    | ChairClick
    | BankClick
    | RegistrarClick
    | MarketClick
    | StylistClick
    | ConverterClick -> {
      use _ <- result.try(alive())
      use _ <- result.try(not_hostile())
      use found <- result.try(row())
      use _ <- result.try(in_reach())
      Ok(#(talkable, found))
    }
  }
}

/// The reason a click is declined, from the shared check's refusal.
fn declined_by(
  refused refused: ClickRefused(Declined),
  unit_id unit_id: Int,
) -> Declined {
  case refused {
    ClickNotShown -> NotShown(unit_id:)
    ClickNotACreature -> NotACreature(unit_id:)
    ClickDead -> Dead(unit_id:)
    ClickHostile -> HostileToPlayer(unit_id:)
    ClickTooFar -> TooFar(unit_id:)
    ClickOwn(declined) -> declined
  }
}

/// The tradeskill trainer's window the player may open: the unit is a shown creature or static
/// object that is alive, not Hostile to the player, whose row holds a trainer column, for a
/// player of at least the level the client marks a trainer from, within reach. The window lists
/// what the unit's column says (`tradeskill_trainer.listed`).
fn trainer_opened(
  unit_id unit_id: Int,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Result(tradeskill_trainer.Opened, Declined) {
  use #(_, column) <- result.try(
    click_check(
      click: TrainerClick,
      unit_id:,
      player:,
      facts:,
      tables:,
      reach: CheckReach,
      own: fn(talkable) {
        let creature_id = talkable.creature_id
        let column =
          spawn.row_of_spawned(tables:, creature_id:).trade_skill_id_trainer
        use <- bool.guard(
          when: column == 0,
          return: Error(NotATrainer(unit_id:, creature_id:)),
        )
        use <- bool.guard(
          when: player.level < trainer_level,
          return: Error(BelowTrainerLevel(unit_id:, level: player.level)),
        )
        Ok(column)
      },
    )
    |> result.map_error(declined_by(refused: _, unit_id:)),
  )
  Ok(tradeskill_trainer.Opened(
    unit_id:,
    listed: tradeskill_trainer.listed(tables:, trainer_column: column),
  ))
}

/// The station window the player may open: the unit is a shown creature or static object that
/// is alive, not Hostile to the player, whose row holds a station column, for a player of at
/// least the level the client marks a station from, who holds an active tradeskill that
/// fits the station (`fits_station`), within reach. The station's tradeskill is not compared
/// with a recipe's: the client does not either (`interaction.gaps`).
fn station_opened(
  unit_id unit_id: Int,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
  tradeskills tradeskills: List(HeldTradeskill),
) -> Result(Nil, Declined) {
  click_check(
    click: StationClick,
    unit_id:,
    player:,
    facts:,
    tables:,
    reach: CheckReach,
    own: fn(talkable) {
      let creature_id = talkable.creature_id
      let station =
        spawn.row_of_spawned(tables:, creature_id:).trade_skill_id_station
      use <- bool.guard(
        when: station == 0,
        return: Error(NotAStation(unit_id:, creature_id:)),
      )
      use <- bool.guard(
        when: player.level < trainer_level,
        return: Error(BelowStationLevel(unit_id:, level: player.level)),
      )
      use <- bool.guard(
        when: !fits_station(tables:, station:, tradeskills:),
        return: Error(NoStationTradeskill(unit_id:, creature_id:, station:)),
      )
      Ok(Nil)
    },
  )
  |> result.map(fn(_) { Nil })
  |> result.map_error(declined_by(refused: _, unit_id:))
}

/// The click kind that opens the window of a group (`Creature2.resourceConversionGroupId`): 40
/// for one that gives items for items, 41 for one that gives reputation. The client marks a
/// creature of any other group with neither kind (`0x140479560`): a turn-in is a vendor's sale,
/// and the Primal Matrix window shows the currency exchanges.
fn converter_kind(
  tables tables: table_store.Tables,
  group_id group_id: Int,
) -> Result(Int, Nil) {
  use first <- result.try(
    list.first(conversion_window.offered(tables:, group_id:)),
  )
  case conversion_kind.of_row(first) {
    conversion_kind.ItemForItem -> Ok(convert_item_kind)
    conversion_kind.ItemForReputation
    | conversion_kind.AccountCurrencyForReputation -> Ok(convert_rep_kind)
    conversion_kind.TurnInSale
    | conversion_kind.CurrencyForCurrency
    | conversion_kind.Other(..) -> Error(Nil)
  }
}

/// The group of the converter's window the player holds, while its unit still passes the
/// click's check.
pub fn converter_held(
  window window: Option(OpenWindow),
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Option(Int) {
  case window {
    Some(Converter(unit_id:, kind:)) ->
      {
        use window <- result.try(flagged_window(kind:, unit_id:))
        flagged_checked(window:, player:, facts:, tables:)
        |> result.map(fn(row) { row.resource_conversion_group_id })
        |> result.replace_error(Nil)
      }
      |> option.from_result
    _ -> None
  }
}

/// Whether the window `of` opens on `unit_id` (a crafting station's or an engraving station's) is
/// the one the player holds and still stands at a craft's last go: the unit is still shown,
/// alive, not Hostile to the player and within reach. The window passed the row's check, and a
/// crafting station's the level and tradeskill checks, when it opened, and a craft never
/// compares the station's tradeskill with the recipe's (`interaction.gaps`), so only the checks
/// of the unit's own state are repeated.
pub fn station_held(
  window window: Option(OpenWindow),
  unit_id unit_id: Int,
  of opens: fn(Int) -> OpenWindow,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Result(Nil, StationLost) {
  let wanted = opens(unit_id)
  use <- bool.guard(
    when: window != Some(wanted),
    return: Error(NoStationWindow(wanted:, unit_id:)),
  )
  click_check(
    click: StationClick,
    unit_id:,
    player:,
    facts:,
    tables:,
    reach: CheckReach,
    own: fn(_) { Ok(Nil) },
  )
  |> result.map(fn(_) { Nil })
  |> result.map_error(StationChanged(unit_id:, refused: _))
}

/// The bank the player may move items into and out of now: the bank of the window held,
/// while its unit still passes the click's check.
pub fn bank_held(
  window window: Option(OpenWindow),
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Option(bank.Kind) {
  let held = case window {
    Some(Banker(unit_id:)) -> Some(#(unit_id, bank_kind, bank.CharacterBank))
    Some(RealmBanker(unit_id:)) ->
      Some(#(unit_id, realm_bank_kind, bank.RealmBank))
    Some(Vendor(..))
    | Some(Trainer(..))
    | Some(Station(..))
    | Some(EngravingStation(..))
    | Some(Registrar(..))
    | Some(GuildBanker(..))
    | Some(Broker(..))
    | Some(Auctioneer(..))
    | Some(Converter(..))
    | Some(Stylist(..))
    | Some(FlightPath(..))
    | None -> None
  }
  use #(unit_id, kind, bank) <- option.then(held)
  case flagged_held(window:, kind:, unit_id:, player:, facts:, tables:) {
    True -> Some(bank)
    False -> None
  }
}

/// Why a station window no longer stands at a craft's last go.
pub type StationLost {
  NoStationWindow(wanted: OpenWindow, unit_id: Int)
  StationChanged(unit_id: Int, refused: ClickRefused(Nil))
}

/// Why a flight path creature's window no longer stands at a purchase.
pub type FlightPathLost {
  NoFlightPathWindow
  FlightPathChanged(unit_id: Int, refused: ClickRefused(Nil))
}

/// The unit of the flight path window the player holds, with the taxi node of its row, while the
/// unit is still shown, alive, not Hostile to the player and within reach. The click's kind is
/// not compared again: a creature clicked as new (47) is a known one (48) once its node is
/// saved (`taxi_unlock.chosen`).
pub fn flight_path_held(
  window window: Option(OpenWindow),
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Result(#(Int, Int), FlightPathLost) {
  case window {
    Some(FlightPath(unit_id:)) ->
      click_check(
        click: TaxiClick,
        unit_id:,
        player:,
        facts:,
        tables:,
        reach: CheckReach,
        own: fn(talkable) {
          let row =
            spawn.row_of_spawned(tables:, creature_id: talkable.creature_id)
          Ok(creature2.taxi_node_id(row).value)
        },
      )
      |> result.map(fn(found) { #(unit_id, found.1) })
      |> result.map_error(FlightPathChanged(unit_id:, refused: _))
    _ -> Error(NoFlightPathWindow)
  }
}

/// The log's words for a lost flight path window.
pub fn flight_path_lost_text(lost: FlightPathLost) -> String {
  case lost {
    NoFlightPathWindow -> "the player holds no flight path creature's window"
    FlightPathChanged(unit_id:, refused:) ->
      "the flight path creature "
      <> int.to_string(unit_id)
      <> " "
      <> click_refused_text(refused:)
  }
}

/// What a unit fails of the shared click check, where the kind's own check never refuses, in
/// the log's words.
fn click_refused_text(refused refused: ClickRefused(Nil)) -> String {
  case refused {
    ClickNotShown -> "is not in the picture"
    ClickNotACreature -> "is no creature or static object"
    ClickDead -> "is dead"
    ClickHostile -> "is hostile"
    ClickTooFar -> "is out of reach"
    ClickOwn(Nil) -> "fails its own check"
  }
}

/// The log's words for a lost station window.
pub fn station_lost_text(lost: StationLost) -> String {
  case lost {
    NoStationWindow(wanted:, unit_id:) ->
      "the player holds no "
      <> case wanted == EngravingStation(unit_id:) {
        True -> "engraving station"
        False -> "station"
      }
      <> " window on the unit "
      <> int.to_string(unit_id)
    StationChanged(unit_id:, refused:) ->
      "the station "
      <> int.to_string(unit_id)
      <> " "
      <> click_refused_text(refused:)
  }
}

/// Whether one of the player's active tradeskills fits a station (`0x1403a0e80`): its
/// Tradeskill row has bit 4 or 8 of the flags, and the station is -1 or the tradeskill's id.
fn fits_station(
  tables tables: table_store.Tables,
  station station: Int,
  tradeskills tradeskills: List(HeldTradeskill),
) -> Bool {
  list.any(tradeskills, fn(held) {
    held.active
    && case tradeskill.get(tables:, id: TradeskillId(held.tradeskill_id)) {
      Ok(row) ->
        int.bitwise_and(row.flags, crafting_flags) != 0
        && { station == -1 || station == held.tradeskill_id }
      Error(Nil) -> False
    }
  })
}

/// Whether the unit, standing at `place`, is within reach of the player: the distance
/// between the two bodies' edges is no more than the reach. The player's Race row is
/// in the tables (the load fails otherwise), so a missing one crashes.
pub fn within_reach(
  player player: interaction_player.Player,
  tables tables: table_store.Tables,
  place place: Place,
  unit_radius unit_radius: Float,
) -> Bool {
  within(player:, tables:, place:, unit_radius:, range: reach)
}

/// Whether the unit, standing at `place`, is within `range` of the player, the distance
/// counted between the two bodies' edges. The player's Race row is in the tables (the
/// load fails otherwise), so a missing one crashes.
pub fn within(
  player player: interaction_player.Player,
  tables tables: table_store.Tables,
  place place: Place,
  unit_radius unit_radius: Float,
  range range: Float,
) -> Bool {
  let assert Ok(player_radius) =
    hit_radius.of_player(tables:, race_id: player.race_id)
    as "hit_radius.requirements fails the load when a playable race has no Race row"
  let gap =
    area.edge_gap(
      from: area.point_of(place: player.place),
      from_radius: player_radius,
      to: area.point_of(place:),
      to_radius: unit_radius,
    )
  gap <=. range
}

/// The vendor whose window the player may open: the unit is a shown creature that is
/// alive and has stock, within reach and not Hostile to the player, checked in the order
/// of the client's CheckInteractionTarget (`opcode.0x7ea`) by the shared `click_check`, or
/// the refusal the client's check would have given. `reach` says whether the distance is
/// checked: a trade with a range of its own skips it.
pub fn vendor_opened(
  unit_id unit_id: Int,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
  vendors vendors: Vendors,
  reach reach_check: ReachCheck,
) -> Result(Vendor, VendorRefusal) {
  click_check(
    click: VendorClick,
    unit_id:,
    player:,
    facts:,
    tables:,
    reach: reach_check,
    own: fn(talkable) {
      let creature_id = talkable.creature_id
      vendor.get(vendors:, creature_id:)
      |> result.replace_error(VendorRefusal(
        unit_id:,
        code: vendor_not_a_vendor,
        reason: VendorNoStock,
        why: "whose Creature2 row "
          <> int.to_string(creature_id.value)
          <> " has no stock",
      ))
    },
  )
  |> result.map(fn(checked) { checked.1 })
  |> result.map_error(fn(refused) {
    case refused {
      ClickNotShown ->
        VendorRefusal(
          unit_id:,
          code: vendor_no_vendor,
          reason: VendorNotShown,
          why: "which is not shown in the player's picture",
        )
      ClickNotACreature ->
        VendorRefusal(
          unit_id:,
          code: vendor_not_a_vendor,
          reason: VendorNotACreature,
          why: "which is not a creature",
        )
      ClickDead ->
        VendorRefusal(
          unit_id:,
          code: vendor_not_a_vendor,
          reason: VendorDead,
          why: "a dead creature",
        )
      ClickTooFar ->
        VendorRefusal(
          unit_id:,
          code: vendor_too_far,
          reason: VendorTooFar,
          why: "too far from the player: the client's reach is "
            <> float.to_string(reach)
            <> " between the two edges",
        )
      ClickHostile ->
        VendorRefusal(
          unit_id:,
          code: vendor_disposition,
          reason: VendorHostile,
          why: "a creature Hostile to the player",
        )
      ClickOwn(refusal) -> refusal
    }
  })
}

/// The vendor's window a right-click opens: `vendor_opened` with the reach, after the two
/// control states the client's CheckInteractionTarget asks of a unit it holds, the player's
/// (60) then the unit's (61) (`opcode.0x7ea`). A unit that is not in the picture is 59
/// before either.
fn vendor_clicked(
  unit_id unit_id: Int,
  player player: interaction_player.Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
  vendors vendors: Vendors,
) -> Result(Vendor, VendorRefusal) {
  use _ <- result.try(case dict.has_key(facts.units, unit_id) {
    False -> Ok(Nil)
    True ->
      player_has_actions(unit_id:, facts:, tables:)
      |> result.try(fn(_) { vendor_has_actions(unit_id:, facts:, tables:) })
  })
  vendor_opened(unit_id:, player:, facts:, tables:, vendors:, reach: CheckReach)
}

/// The refusal 60 of a request to the vendor `unit_id` while the player holds a crowd
/// control state that takes its actions away (`0x1403d3a60`, `CCStates.flags`).
pub fn player_has_actions(
  unit_id unit_id: Int,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Result(Nil, VendorRefusal) {
  without_action_states(held: facts.control.held_states, tables:)
  |> result.map_error(fn(state) {
    VendorRefusal(
      unit_id:,
      code: vendor_buyer_no_action,
      reason: PlayerUnderControl,
      why: "while the player holds crowd control state "
        <> int.to_string(crowd_control_state.to_value(state))
        <> ", which takes its actions away",
    )
  })
}

/// The refusal 61 of a request to the vendor `unit_id` while that unit holds such a state.
pub fn vendor_has_actions(
  unit_id unit_id: Int,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Result(Nil, VendorRefusal) {
  let held = case dict.get(facts.units, unit_id) {
    Ok(unit_facts.Creature(talkable:)) -> talkable.held
    Ok(unit_facts.Object(..)) | Ok(unit_facts.AnotherPlayer(..)) | Error(Nil) -> []
  }
  without_action_states(held:, tables:)
  |> result.map_error(fn(state) {
    VendorRefusal(
      unit_id:,
      code: vendor_no_action,
      reason: VendorUnderControl,
      why: "a unit that holds crowd control state "
        <> int.to_string(crowd_control_state.to_value(state))
        <> ", which takes its actions away",
    )
  })
}

/// `Ok` when none of `held` takes actions away, else the first that does.
fn without_action_states(
  held held: List(CrowdControlState),
  tables tables: table_store.Tables,
) -> Result(Nil, CrowdControlState) {
  case
    crowd_control.first_masked(
      mask: crowd_control.no_action_mask(tables:),
      held:,
    )
  {
    Ok(state) -> Error(state)
    Error(Nil) -> Ok(Nil)
  }
}

/// The answer to a vendor request the client would have refused: the log line, then the
/// client's code and the refusing window. One warning for each reason, a debug line after.
fn vendor_refused_with(
  refusal refusal: VendorRefusal,
  logged logged: Set(String),
) -> Taken {
  let #(log, logged) =
    log_once(
      key: "vendor " <> reason_key(reason: refusal.reason),
      text: "0x07EA kind 0x31 names unit "
        <> int.to_string(refusal.unit_id)
        <> ", "
        <> refusal.why
        <> ": the client would refuse it with code "
        <> int.to_string(refusal.code)
        <> ", so the server sends that",
      logged:,
    )
  Taken(
    effects: [log, RefuseVendor(unit_id: refusal.unit_id, code: refusal.code)],
    window: Closes,
    logged:,
  )
}

/// The log line for a reason: a warning the first time the key is met on the
/// connection and a debug line after, with the keys met so far.
fn log_once(
  key key: String,
  text text: String,
  logged logged: Set(String),
) -> #(Effect, Set(String)) {
  let #(level, logged) = log_level(key:, logged:)
  #(Log(level:, text:), logged)
}

/// The level a reason is logged at: a warning the first time its key is met on the
/// connection and a debug line after, with the keys met so far.
pub fn log_level(
  key key: String,
  logged logged: Set(String),
) -> #(LogLevel, Set(String)) {
  let level = case set.contains(logged, key) {
    True -> LogDebug
    False -> LogWarning
  }
  #(level, set.insert(logged, key))
}

/// The log line of a declined request: a warning the first time its reason is met,
/// a debug line after.
fn declined_with(
  declined declined: Declined,
  logged logged: Set(String),
) -> Taken {
  let #(log, logged) =
    log_once(key: reason_of(declined:), text: describe(declined:), logged:)
  Taken(effects: [log], window: Closes, logged:)
}

/// The reason of a declined request, one for each kind of reason.
fn reason_of(declined declined: Declined) -> String {
  case declined {
    NotShown(..) -> "not shown"
    NotACreature(..) -> "not a creature"
    Dead(..) -> "dead"
    HostileToPlayer(..) -> "hostile"
    NoQuest(..) -> "no quest"
    NothingOffered(..) -> "nothing offered"
    OfferUndecided(..) -> "offer undecided"
    TooFar(..) -> "too far"
    NotATrainer(..) -> "not a trainer"
    Unflagged(window:, ..) -> "not " <> window.named
    BelowTrainerLevel(..) -> "below trainer level"
    NotAStation(..) -> "not a station"
    BelowStationLevel(..) -> "below station level"
    NoStationTradeskill(..) -> "no station tradeskill"
    NotAFlightPath(..) -> "not a flight path"
    NoTaxiNodeRow(..) -> "no taxi node row"
    NoTaxiNodeLocation(..) -> "no taxi node location"
    TaxiNodeOutOfGraph(..) -> "taxi node out of graph"
    TaxiNodeOfOtherFaction(..) -> "taxi node of other faction"
    TaxiKindNotChosen(asked:, chosen:, ..) ->
      "taxi kind " <> int.to_string(asked) <> " not " <> int.to_string(chosen)
    KindNotTaken(kind:) -> "kind " <> int.to_string(kind)
  }
}

/// A sentence that says why the request is answered with nothing, for the log.
fn describe(declined declined: Declined) -> String {
  case declined {
    NotShown(unit_id:) ->
      "0x07EA names unit "
      <> int.to_string(unit_id)
      <> ", which is not shown in the player's picture: nothing is answered"
    NotACreature(unit_id:) ->
      "0x07EA names unit "
      <> int.to_string(unit_id)
      <> ", which is not a creature: the client sends no request for it"
    Dead(unit_id:) ->
      "0x07EA names unit "
      <> int.to_string(unit_id)
      <> ", a dead creature: the client sends no request for one"
    HostileToPlayer(unit_id:) ->
      "0x07EA names unit "
      <> int.to_string(unit_id)
      <> ", a creature Hostile to the player: the client sends no request for one"
    NoQuest(unit_id:, creature_id:) ->
      "0x07EA names unit "
      <> int.to_string(unit_id)
      <> ", whose Creature2 row "
      <> int.to_string(creature_id.value)
      <> " has no quest to give or receive: the client sends no request for it"
    NothingOffered(unit_id:, creature_id:) ->
      "0x07EA names unit "
      <> int.to_string(unit_id)
      <> ", whose Creature2 row "
      <> int.to_string(creature_id.value)
      <> " has no quest to show for the player's log: the client sends no request for it"
    OfferUndecided(unit_id:, creature_id:, quest_id:, cause:) ->
      "0x07EA names unit "
      <> int.to_string(unit_id)
      <> ", whose Creature2 row "
      <> int.to_string(creature_id.value)
      <> " has no quest to show unless quest "
      <> int.to_string(quest_id)
      <> " can be decided, which needs a row the tables lack ("
      <> cause
      <> "): nothing is answered"
    TooFar(unit_id:) ->
      "0x07EA names unit "
      <> int.to_string(unit_id)
      <> ", too far from the player: the client's reach is "
      <> float.to_string(reach)
      <> " between the two edges"
    NotATrainer(unit_id:, creature_id:) ->
      "0x07EA kind 43 names unit "
      <> int.to_string(unit_id)
      <> ", whose Creature2 row "
      <> int.to_string(creature_id.value)
      <> " is not a tradeskill trainer: the client marks no such unit with kind 43"
    BelowTrainerLevel(unit_id:, level:) ->
      "0x07EA kind 43 names unit "
      <> int.to_string(unit_id)
      <> ", but the player is below level "
      <> int.to_string(trainer_level)
      <> " (level "
      <> int.to_string(level)
      <> "): the client marks a trainer with kind 43 only from level "
      <> int.to_string(trainer_level)
    NotAStation(unit_id:, creature_id:) ->
      "0x07EA kind 44 names unit "
      <> int.to_string(unit_id)
      <> ", whose Creature2 row "
      <> int.to_string(creature_id.value)
      <> " has no station: the client marks no such unit with kind 44"
    BelowStationLevel(unit_id:, level:) ->
      "0x07EA kind 44 names unit "
      <> int.to_string(unit_id)
      <> ", but the player is below level "
      <> int.to_string(trainer_level)
      <> " (level "
      <> int.to_string(level)
      <> "): the client marks a station with kind 44 only from level "
      <> int.to_string(trainer_level)
    NoStationTradeskill(unit_id:, creature_id:, station:) ->
      "0x07EA kind 44 names unit "
      <> int.to_string(unit_id)
      <> ", whose Creature2 row "
      <> int.to_string(creature_id.value)
      <> " has station "
      <> int.to_string(station)
      <> ", but the player holds no active crafting tradeskill that fits it: the client marks no such unit with kind 44"
    Unflagged(window: FlaggedWindow(unit_id:, kind:, mark:, ..), creature_id:) ->
      "0x07EA kind "
      <> int.to_string(kind)
      <> " names unit "
      <> int.to_string(unit_id)
      <> ", whose Creature2 row "
      <> int.to_string(creature_id.value)
      <> case mark {
        Flag(flag) -> " has no activationFlags bit 0x" <> int.to_base16(flag)
        Conversion ->
          " names no ResourceConversionGroup whose window that kind opens"
      }
      <> ": the client marks no such unit with that kind"
    NotAFlightPath(unit_id:, creature_id:) ->
      "0x07EA kind 45 to 48 names unit "
      <> int.to_string(unit_id)
      <> ", whose Creature2 row "
      <> int.to_string(creature_id.value)
      <> " is not a flight path creature (taxiNodeId 0): the client marks no such unit with a taxi kind"
    NoTaxiNodeRow(unit_id:, creature_id:, node_id:) ->
      "0x07EA kind 45 to 48 names unit "
      <> int.to_string(unit_id)
      <> ", whose Creature2 row "
      <> int.to_string(creature_id.value)
      <> " names taxi node "
      <> int.to_string(node_id)
      <> ", which has no TaxiNode row: the client marks no such unit with a taxi kind"
    NoTaxiNodeLocation(unit_id:, node_id:) ->
      "0x07EA kind 45 to 48 names unit "
      <> int.to_string(unit_id)
      <> ", whose taxi node "
      <> int.to_string(node_id)
      <> " has no WorldLocation2 row, so the client keeps it out of its taxi graph and marks no taxi kind"
    TaxiNodeOutOfGraph(unit_id:, node_id:) ->
      "0x07EA kind 45 to 48 names unit "
      <> int.to_string(unit_id)
      <> ", whose taxi node "
      <> int.to_string(node_id)
      <> " is of type 2, which the client keeps out of its taxi graph: it marks no taxi kind"
    TaxiNodeOfOtherFaction(unit_id:, node_id:, faction_enum:) ->
      "0x07EA kind 47 or 48 names unit "
      <> int.to_string(unit_id)
      <> ", whose taxi node "
      <> int.to_string(node_id)
      <> " has faction value "
      <> int.to_string(faction_enum)
      <> ", which does not fit the player's faction: the client marks no taxi kind"
    TaxiKindNotChosen(unit_id:, node_id:, asked:, chosen:) ->
      "0x07EA kind "
      <> int.to_string(asked)
      <> " names unit "
      <> int.to_string(unit_id)
      <> ", whose taxi node "
      <> int.to_string(node_id)
      <> " the client marks with kind "
      <> int.to_string(chosen)
      <> " for this player and not kind "
      <> int.to_string(asked)
    KindNotTaken(kind:) ->
      "0x07EA kind "
      <> int.to_string(kind)
      <> " is taken by no step yet: nothing is answered"
  }
}

/// What the checks of a request do not do that the client's do.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Bank window",
      missing: "the purchase of a bank bag slot or of more realm bank slots: the server answers neither, so neither is bought and the realm bank grows only by a SharedRealmBankSlots entitlement taken from the account inventory",
    ),
    gap.Entry(
      area: "Bank window",
      missing: "a loot bag opened from the realm bank: the store changes nothing and the bag is kept, while one in the character's own bank opens",
    ),
    gap.Entry(
      area: "Vendor window",
      missing: "the refusal of a vendor's request for a player in combat: the server opens the window for a player in combat",
    ),
    gap.Entry(
      area: "Trainer window",
      missing: "a click on a class trainer (a creature whose trainerClassIdMask is not 0) is not answered, and the interaction kind the client sends for it is not recorded: the request is logged and no window opens",
    ),
    gap.Entry(
      area: "Station window",
      missing: "a comparison of the station's tradeskill with the recipe's: the server holds the window for any matching active tradeskill, as the client's click test does (0x1403a0e80)",
    ),
    gap.Entry(
      area: "Flight path",
      missing: "the purchase of a flight, a shuttle ride and a settler node's use: a click of kind 45, 46 or 48 is taken and answers nothing",
    ),
    gap.Entry(
      area: "Station window",
      missing: "the item location 5 (96 slots, 0x1403faa60) has no name and no step builds it",
    ),
  ]
}
