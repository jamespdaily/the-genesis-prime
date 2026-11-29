//// What the character copies to the unit and the unit applies (the Design of #1483, 4.3 and
//// 4.5): the kinds of copy, what each holds and the revision of each kind. Pure vocabulary
//// that both processes read; the messages that carry it are genesis_prime/unit/message
//// (`Copy`) and genesis_prime/character/message (`Applied`).
////
//// - **A copy is the character's value of something the unit reads**, with a revision of its
////   own kind that the character counts up. The unit applies a copy only above the revision it
////   holds (genesis_prime/game/copies).
//// - **The player's level is no copy of its own:** the unit's stat 10 holds it, and
////   `LevelKind` only numbers the changes. The player's race and faction never change in a
////   play and are made into the unit at its start.
//// - **`QuestsKind` carries the quest view and the spell buttons the client holds** (7a2): what
////   the unit reads of the log (`state.quests_of`, the departures a use opens) and the spells a
////   press may cast for an open objective (`cast.shortcut`). 7b1 adds the items and the gear.

import genesis_prime/connection/frame.{type Frame}
import genesis_prime/shared/quest_view.{type QuestView}
import genesis_prime/table/id.{type EldanAugmentationId, type Spell4BaseId}
import gleam/set.{type Set}

/// The kinds of copy.
pub type Kind {
  BarsKind
  LevelKind
  QuestsKind
}

/// What one copy holds.
pub type Change {
  /// The bars the unit reads, whole.
  BarsChanged(bars: Bars)
  /// The quest view and the buttons the unit reads, whole.
  QuestsChanged(quests: Quests)
  /// The player reached `level`: the unit sets stat 10, its properties and the gear's bases at
  /// it, writes 0x938, then `after_stat` (the points 0x169, the abilities 0x111 and 0x1a0, and
  /// the frames the kill that rose the level made for its objectives, which must follow 0x938:
  /// part 0 row C; they come before the gear's 0x93a, an order the server chose: the client reads
  /// none, since 0x93a only raises one throttled `PersonaUpdateCharacterStats` that no quest
  /// listener hears, `0x1403da360`), tells its
  /// viewers the news of the level, and then writes the gear's bases at the level (0x93a, and
  /// the viewers' news of the bases): the order the experience wrote them in before the
  /// copy. The gear it reads is `entered.character.gear` until 7b1 gives it a copy.
  LevelChanged(level: Int, after_stat: List(Frame))
}

/// The tiers above 1 and the AMPs the player holds in the active set: what a press reads
/// (`held_plans_of`) and what the standing spells follow (`amp_wanted`). The other sets and
/// the slots are the character's; no rule of the unit reads them.
pub type Bars {
  Bars(
    held_tiers: List(#(Spell4BaseId, Int)),
    held_amps: List(EldanAugmentationId),
  )
}

/// What the unit reads of the quest log: the view (`quest_log.view`) and the Spell4 ids of the
/// buttons the client holds for the log's open cast objectives (`objective.buttons`; the unit
/// reads the spell ids only).
pub type Quests {
  Quests(view: QuestView, held_buttons: Set(Int))
}

/// The last revision of each kind: what the character has sent, or what the unit holds. A
/// unit is made with the character's, so a copy sent to a unit that left leaves no barrier
/// waiting on the next one.
pub type Revisions {
  Revisions(bars: Int, level: Int, quests: Int)
}

/// The kind a change is of.
pub fn kind_of(change change: Change) -> Kind {
  case change {
    BarsChanged(..) -> BarsKind
    LevelChanged(..) -> LevelKind
    QuestsChanged(..) -> QuestsKind
  }
}
