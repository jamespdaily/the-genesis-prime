//// What a sitting bot sends to hunt one kind of creature (`--hunt`): it draws its weapons,
//// targets a creature, presses the default attack and stops when the creature is dead.
////
//// ```
//// creature book ─▶ step ─▶ [DrawWeapons, SetTarget] ─▶ Attack every second ─▶ the target's death
////                                                       ─▶ [ClearTarget, SheatheWeapons]
//// the server's deaths, refusals, own death ─▶ took
//// ```

import bots/sitting_bot/creature_book
import gleam/option.{type Option, None}

/// What the hunt has the bot send.
pub type Send {
  /// 0x0177 with the sheathe bit 0.
  DrawWeapons
  /// 0x0185 with the unit's id.
  SetTarget(unit_id: Int)
  /// 0x0185 with the id 0.
  ClearTarget
  /// 0x00E3 with the button bit 1.
  Attack
  /// 0x0177 with the sheathe bit 1.
  SheatheWeapons
}

/// What the server told the hunt.
pub type Heard {
  /// 0x088C dead of a unit, or 0x0937 with health 0.
  Died(unit_id: Int)
  /// 0x088C alive of a unit.
  Revived(unit_id: Int)
  /// 0x07FC refused a press with this result.
  Refused(result: Int)
  /// The bot's own unit died.
  OwnDied
}

/// Why the hunt ended.
pub type Ending {
  Killed
  OwnDeath
  TimedOut
}

/// How many kills the hunt makes before it ends.
pub const kills_wanted = 1

/// How long the hunt waits between two presses of the default attack, in milliseconds.
pub const attack_every_ms = 1000

/// How long the hunt looks for a kill, in milliseconds from the sitting's start.
pub const deadline_ms = 120_000

/// What the hunt has decided and been told.
pub opaque type Hunt {
  Hunt(creature_id: Int, kills_wanted: Int)
}

/// A hunt of the creature with this Creature2 id that ends after `kills_wanted` kills.
pub fn new(
  creature_id creature_id: Int,
  kills_wanted kills_wanted: Int,
) -> Hunt {
  Hunt(creature_id:, kills_wanted:)
}

/// The hunt after the server told it something.
pub fn took(hunt hunt: Hunt, heard _heard: Heard) -> Hunt {
  hunt
}

/// What the hunt sends at `at_ms` since the sitting began, and the hunt after it.
pub fn step(
  hunt hunt: Hunt,
  creatures _creatures: creature_book.Book,
  at_ms _at_ms: Int,
) -> #(Hunt, List(Send)) {
  #(hunt, [])
}

/// The results the server refused the press with, each with how many times, by result.
pub fn refusals(hunt _hunt: Hunt) -> List(#(Int, Int)) {
  []
}

/// How many kills the hunt has made.
pub fn kills(hunt _hunt: Hunt) -> Int {
  0
}

/// Why the hunt ended, when it has.
pub fn ending(hunt _hunt: Hunt) -> Option(Ending) {
  None
}

/// The unit the hunt holds as its target, when it holds one.
pub fn target(hunt _hunt: Hunt) -> Option(Int) {
  None
}
