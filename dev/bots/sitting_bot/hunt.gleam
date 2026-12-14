//// What a sitting bot sends to hunt one kind of creature (`--hunt`): it draws its weapons,
//// targets a creature, presses the default attack and stops when the creature is dead.
////
//// ```
//// creature book ─▶ step ─▶ [DrawWeapons, SetTarget] ─▶ Attack every second ─▶ the target's death
////                                                       ─▶ [ClearTarget, SheatheWeapons]
//// the server's deaths, refusals, own death ─▶ took
//// ```

import bots/sitting_bot/creature_book
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}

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

/// How many kills a hunt makes: the loot bot kills twice, to take one drop of the first
/// kill and vacuum the rest after the second, and any other hunt kills once.
pub fn kills_for(looting looting: Bool) -> Int {
  case looting {
    True -> 2
    False -> kills_wanted
  }
}

/// How long the hunt waits between two presses of the default attack, in milliseconds.
pub const attack_every_ms = 1000

/// How long the hunt looks for a kill, in milliseconds from the sitting's start.
pub const deadline_ms = 120_000

/// What the hunt has decided and been told.
///
/// - The target is held from the step that sends it until its death or its removal from
///   sight; the dead set keeps every unit told dead, so a second news of one death changes
///   nothing.
/// - Each step does one thing: it looks for a target, or presses, or ends.
pub opaque type Hunt {
  Hunt(
    creature_id: Int,
    kills_wanted: Int,
    target: Option(Int),
    drawn: Bool,
    last_attack_ms: Option(Int),
    dead: Set(Int),
    /// A press of the default attack was sent.
    pressed: Bool,
    /// The units the hunt counts as its kills, in the order it was told they died.
    killed: List(Int),
    refusals: Dict(Int, Int),
    ending: Option(Ending),
  )
}

/// A hunt of the creature with this Creature2 id that ends after `kills_wanted` kills.
pub fn new(
  creature_id creature_id: Int,
  kills_wanted kills_wanted: Int,
) -> Hunt {
  Hunt(
    creature_id:,
    kills_wanted:,
    target: None,
    drawn: False,
    last_attack_ms: None,
    dead: set.new(),
    pressed: False,
    killed: [],
    refusals: dict.new(),
    ending: None,
  )
}

/// The hunt after the server told it something.
pub fn took(hunt hunt: Hunt, heard heard: Heard) -> Hunt {
  case heard {
    Died(unit_id:) ->
      case set.contains(hunt.dead, unit_id) {
        True -> hunt
        False ->
          Hunt(
            ..hunt,
            dead: set.insert(hunt.dead, unit_id),
            killed: case counts_as_a_kill(hunt, unit_id) {
              True -> list.append(hunt.killed, [unit_id])
              False -> hunt.killed
            },
          )
      }
    Revived(unit_id:) -> Hunt(..hunt, dead: set.delete(hunt.dead, unit_id))
    Refused(result:) ->
      Hunt(
        ..hunt,
        refusals: dict.upsert(hunt.refusals, result, fn(count) {
          option.unwrap(count, 0) + 1
        }),
      )
    OwnDied ->
      case hunt.ending {
        None -> Hunt(..hunt, ending: Some(OwnDeath))
        Some(_) -> hunt
      }
  }
}

/// Whether the death of a unit of the hunted creature is a kill of the hunt's: the unit it
/// holds, or any that dies after the hunt pressed its attack, which strikes every creature in
/// its reach, not only the one held. A unit that died before the hunt pressed and is not the
/// one held is not.
fn counts_as_a_kill(hunt: Hunt, unit_id: Int) -> Bool {
  hunt.pressed || hunt.target == Some(unit_id)
}

/// What the hunt sends at `at_ms` since the sitting began, and the hunt after it. A hunt
/// that has ended sends nothing; a dead bot sends nothing either.
pub fn step(
  hunt hunt: Hunt,
  creatures creatures: creature_book.Book,
  at_ms at_ms: Int,
) -> #(Hunt, List(Send)) {
  let made = kills(hunt:) >= hunt.kills_wanted
  case hunt.ending, made, hunt.target {
    Some(_), _, _ -> #(hunt, [])
    None, True, _ -> finished(hunt)
    None, False, Some(unit_id) ->
      case set.contains(hunt.dead, unit_id) {
        True -> #(Hunt(..hunt, target: None), [ClearTarget])
        False ->
          case at_ms >= deadline_ms {
            True -> timed_out(hunt)
            False ->
              case creature_book.creature_of(creatures, unit_id) {
                // The client holds no unit to target once it is removed: nothing is sent
                // for it, and the next step looks again.
                Error(Nil) -> #(Hunt(..hunt, target: None), [])
                Ok(_) -> press(hunt, at_ms)
              }
          }
      }
    None, False, None ->
      case at_ms >= deadline_ms {
        True -> timed_out(hunt)
        False -> look(hunt, creatures)
      }
  }
}

/// The last kill is made: the target, when one is held, is cleared and the weapons, when
/// drawn, are sheathed.
fn finished(hunt: Hunt) -> #(Hunt, List(Send)) {
  let clear = case hunt.target {
    Some(_) -> [ClearTarget]
    None -> []
  }
  let sheathe = case hunt.drawn {
    True -> [SheatheWeapons]
    False -> []
  }
  #(
    Hunt(..hunt, target: None, ending: Some(Killed)),
    list.append(clear, sheathe),
  )
}

/// The deadline came: the target, when one is held, is cleared and the weapons, when
/// drawn, are sheathed.
fn timed_out(hunt: Hunt) -> #(Hunt, List(Send)) {
  let clear = case hunt.target {
    Some(_) -> [ClearTarget]
    None -> []
  }
  let sheathe = case hunt.drawn {
    True -> [SheatheWeapons]
    False -> []
  }
  #(
    Hunt(..hunt, target: None, ending: Some(TimedOut)),
    list.append(clear, sheathe),
  )
}

/// A held, living target: the press is sent when it has not been, or a second has passed.
fn press(hunt: Hunt, at_ms: Int) -> #(Hunt, List(Send)) {
  let due = case hunt.last_attack_ms {
    None -> True
    Some(last) -> at_ms - last >= attack_every_ms
  }
  case due {
    True -> #(Hunt(..hunt, last_attack_ms: Some(at_ms), pressed: True), [
      Attack,
    ])
    False -> #(hunt, [])
  }
}

/// No target is held: the lowest living unit of the hunted creature is targeted, and the
/// weapons are drawn before the first.
fn look(hunt: Hunt, creatures: creature_book.Book) -> #(Hunt, List(Send)) {
  let found =
    creature_book.unit_where(
      book: creatures,
      creature_id: hunt.creature_id,
      keep: fn(unit_id) { !set.contains(hunt.dead, unit_id) },
    )
  case found {
    Error(Nil) -> #(hunt, [])
    Ok(unit_id) -> {
      let held =
        Hunt(..hunt, target: Some(unit_id), drawn: True, last_attack_ms: None)
      case hunt.drawn {
        True -> #(held, [SetTarget(unit_id:)])
        False -> #(held, [DrawWeapons, SetTarget(unit_id:)])
      }
    }
  }
}

/// The results the server refused the press with, each with how many times, by result.
pub fn refusals(hunt hunt: Hunt) -> List(#(Int, Int)) {
  dict.to_list(hunt.refusals) |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
}

/// How many kills the hunt has made.
pub fn kills(hunt hunt: Hunt) -> Int {
  list.length(hunt.killed)
}

/// The units the hunt counts as killed, in the order it was told they died.
pub fn killed(hunt hunt: Hunt) -> List(Int) {
  hunt.killed
}

/// Why the hunt ended, when it has.
pub fn ending(hunt hunt: Hunt) -> Option(Ending) {
  hunt.ending
}

/// The unit the hunt holds as its target, when it holds one.
pub fn target(hunt hunt: Hunt) -> Option(Int) {
  hunt.target
}
