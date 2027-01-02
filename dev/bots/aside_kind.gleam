//// Why the bot set a quest aside, as a closed value: the baseline records it beside the words,
//// and the bot measure ranks the kinds by the rows each blocks.
////
//// ```
//// quest_plan.Reason ─▶ kind ─┐
//// tutorial_bot.Stop ─▶ kind ─┴▶ quest_plan.Aside ─▶ baseline entry ─▶ bot_measure.blocked_by
//// ```
////
//// - A kind names the symptom, not a cause the evidence has not settled: a creature none of
////   whose units stands in sight (`NoUnitStands`) may have more than one cause, and all are
////   one kind.
//// - A kind has one name, which the baseline writes and reads back (`name`, `named`).

import gleam/list

/// What kept a quest from being played.
pub type Kind {
  /// No creature gives the quest.
  NoGiver
  /// A slot's objective is of a type the bot has no action for.
  UnhandledObjective
  /// A collect slot's item has no source the server gives.
  NoCollectSource
  /// A checklist slot has no creature the bot can press for the server to count.
  NoChecklistWay
  /// A type 32 slot no creature links, and no kill of a creature of its pane counts.
  NoVirtualWay
  /// A type 5 slot the server holds open, which no action of the bot finishes.
  HeldObjective
  /// A tool slot whose reward pane lists no creature the bot can name a unit of.
  NoToolUnit
  /// The client's tables hold no row of the quest, or of one of its objectives.
  UnknownQuest
  /// No terminal of the departure's group lands where the bot's receiver is.
  NoTerminal
  /// A quest that completes without being taken has no creature that receives it.
  NoReceiver
  /// Every creature a slay of the quest could kill is one the bot leaves out of its fights.
  NothingToFight
  /// A creature the quest needs has no spawn row in the landing world's data.
  NoSpawnRow
  /// No unit of a creature the quest needs stands within sight of its spawn rows' places the
  /// bot went to.
  NoUnitStands
  /// Every unit found of a creature a press needs out of combat stayed in a fight.
  UnitsFighting
  /// A step past the landing could not go on and names no evidence.
  StuckAfterTheLanding
  /// A creature the quest needs is made for a group, and the bot plays alone.
  GroupCreature
  /// The bot's unit died too often on the quest.
  RepeatedDeath
  /// A zone goal that only a ride reaches.
  NeedsRide
  /// A zone goal that names no marker.
  NoZoneMarker
  /// A slot waits on a quest the bot neither holds nor is offered.
  WaitsOnQuest
  /// A cast goal with no unit to aim at and no marker to press it at.
  NoCastPlace
  /// The server refused a step of the quest with 0x106 code 27 (Item_InventoryFull): the
  /// bot's bags had no room.
  BagsFull
  /// The bot lost a Soldier holdout as often as it tries one.
  EventLost
  /// A use of or talk with a Soldier holdout's starter started nothing: no 0x67b came.
  EventNotStarted
  /// A Soldier holdout was won (0x67c, result 9) and its goal did not count.
  EventWonUncounted
  /// Every unit of a creature the quest needs costs more to fight, or to reach, than the
  /// bot's health allows.
  TooDear
}

/// Every kind, once.
pub fn all() -> List(Kind) {
  [
    NoGiver,
    UnhandledObjective,
    NoCollectSource,
    NoChecklistWay,
    NoVirtualWay,
    HeldObjective,
    NoToolUnit,
    UnknownQuest,
    NoTerminal,
    NoReceiver,
    NothingToFight,
    NoSpawnRow,
    NoUnitStands,
    UnitsFighting,
    StuckAfterTheLanding,
    GroupCreature,
    RepeatedDeath,
    NeedsRide,
    NoZoneMarker,
    WaitsOnQuest,
    NoCastPlace,
    BagsFull,
    EventLost,
    EventNotStarted,
    EventWonUncounted,
    TooDear,
  ]
}

/// The kind's name, as a baseline entry and a ranking line print it.
pub fn name(kind kind: Kind) -> String {
  case kind {
    NoGiver -> "no_giver"
    UnhandledObjective -> "unhandled_objective"
    NoCollectSource -> "no_collect_source"
    NoChecklistWay -> "no_checklist_way"
    NoVirtualWay -> "no_virtual_way"
    HeldObjective -> "held_objective"
    NoToolUnit -> "no_tool_unit"
    UnknownQuest -> "unknown_quest"
    NoTerminal -> "no_terminal"
    NoReceiver -> "no_receiver"
    NothingToFight -> "nothing_to_fight"
    NoSpawnRow -> "no_spawn_row"
    NoUnitStands -> "no_unit_stands"
    UnitsFighting -> "units_fighting"
    StuckAfterTheLanding -> "stuck_after_the_landing"
    GroupCreature -> "group_creature"
    RepeatedDeath -> "repeated_death"
    NeedsRide -> "needs_ride"
    NoZoneMarker -> "no_zone_marker"
    WaitsOnQuest -> "waits_on_quest"
    NoCastPlace -> "no_cast_place"
    BagsFull -> "bags_full"
    EventLost -> "event_lost"
    EventNotStarted -> "event_not_started"
    EventWonUncounted -> "event_won_uncounted"
    TooDear -> "too_dear"
  }
}

/// The kind of this name, or none for a name no kind has.
pub fn named(name text: String) -> Result(Kind, Nil) {
  list.find(all(), fn(kind) { name(kind:) == text })
}
