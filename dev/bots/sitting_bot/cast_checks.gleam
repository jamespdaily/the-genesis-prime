//// What a sitting bot says of the checks of the combat sitting that read the casts a
//// creature sends: 16 (punching and the rifle), 17 (real damage from a guard), 21 (from
//// an Exile guard) and 23 (from a Grimvault guard).
////
//// ```
//// 0x07FF started ─▶ cast tracker ─▶ took ─▶ findings ─▶ lines (one per check, at the end)
//// 0x07F4 went    ─▶ cast tracker ─▶ took                          ▲
//// creature book (first sighting) ─────────────────────────────────┘
//// ```
////
//// - **The creatures and spells are the sitting list's** (the 26-check list, comment
////   7537196600 on #1690): check 16 the Vandarin Farmhand (Creature2 24175) and Reaper
////   (24176); 17 the Ellevar Guard (30280); 21 Corporal Bridgewater (18917) and the
////   Exile Guard (20400); 23 the Dominion Guard (38638) and the Ranged Guard (38640).
//// - **Check 16 reads a cast's start (0x07FF).** The Farmhand holds a rifle and the
////   Reaper claws, so the spells that pass are Spell4 2764 and Spell4 2605 and 2607
////   (`creature_attack_guess.spells_of`); the class punch 5649 fails either, and the
////   Reaper's swing of the rifle fails. The table is the server's own guess, and range
////   is not judged.
//// - **Checks 17, 21 and 23 read a go (0x07F4) of a creature they name that has a row
////   on the bot's unit.** The hit fails when it does 0 damage or when the cast's own
////   spell has a blank or missing name in the client's text; it passes when the spell
////   is Spell4 2764, does damage and is named "Plasma Shot" (Spell4 2764 names
////   Spell4Base 2764, whose text 42079 is "Plasma Shot"); Spell4 2764 under another
////   name fails; any other named spell that does damage decides nothing.
//// - **The damage is a marked guess.** Only the amount less the overkill is the
////   client's own figure: it equals the combat log's `nDamageAmount`
////   (0x140563dc0 `LogEffectResult`). This project adds the absorption and the
////   shield's absorption to it, so that a hit they take in full still counts as
////   damage; the client's text does not say they do.
//// - **A check passes when each creature it names has a case that passed and none
////   failed**: the list says "each strikes" and "they strike". A check that saw no
////   case, or only some, says NOT SEEN and never PASS.
//// - A cast is judged by the creature the book held for its caster when it started (the
////   cast tracker saves it), so a creature the bot was never shown decides nothing, and
////   a person's cast never reaches a check.
//// - A creature a check names that showed no case reads as in sight when the book has
////   a first sighting for its Creature2 id, and as not in sight when it has none.

import bots/sitting_bot/ability.{type SpellName, Blank, Missing, Named}
import bots/sitting_bot/cast_tracker
import bots/sitting_bot/creature_book
import bots/sitting_bot/effects.{type Effect, type Row}
import genesis_prime/data/message/damage_type
import genesis_prime/shared/creature/creature_attack_guess.{Claws, Rifle}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// A check of the combat sitting that the casts decide.
pub type Check {
  PunchingAndTheRifle
  GuardDamage
  ExileGuardDamage
  GrimvaultGuardDamage
}

/// How long a check waits for the server's answer to a message the bot sent, in milliseconds.
/// The client gives no time, so this tooling picks one: a marked guess shared by the trainer,
/// check 14 and the equip checks.
pub const reply_window_ms = 5000

/// When the wait for the answer to a message sent at `sent_ms` ends.
pub fn window_ends_ms(sent_ms sent_ms: Int) -> Int {
  sent_ms + reply_window_ms
}

/// Whether a frame read at `at_ms` is inside the window of a message sent at `sent_ms`.
pub fn inside_window(sent_ms sent_ms: Int, at_ms at_ms: Int) -> Bool {
  at_ms >= sent_ms && at_ms < window_ends_ms(sent_ms:)
}

/// What a check says: a case it judges passed or failed, or it saw no case.
pub type Verdict {
  Pass
  Fail
  NotSeen
}

/// One case a check judged: the Creature2 id of the creature that cast, its unit, the
/// unit the cast hit (none for a check that reads only a cast's start), and the
/// sentence that says what was found.
pub type Finding {
  Finding(
    check: Check,
    verdict: Verdict,
    creature_id: Int,
    caster_unit_id: Int,
    target_unit_id: Option(Int),
    what: String,
  )
}

/// What the rule has read and judged.
pub opaque type State {
  State(
    own_unit_id: Int,
    name_of: fn(Int) -> SpellName,
    findings: List(Finding),
  )
}

/// A cast of a creature a check names, as the cast tracker holds it, with the creature a
/// check names that cast it.
type Cast {
  Cast(creature: Watched, caster_unit_id: Int, spell4_id: Int)
}

/// A creature a check names, with the name the sitting list gives it.
type Watched {
  Watched(check: Check, creature_id: Int, name: String)
}

/// Spell4 2764, the Humanoid Shared Rifle auto-attack, that checks 17, 21 and 23 judge.
const rifle = 2764

/// What the client's text calls Spell4 2764 (sitting list, checks 17, 21 and 23).
const plasma_shot = "Plasma Shot"

/// Spell4 5649, the unarmed punch of the default attack row
/// (`creature_attack_guess`), which check 16 fails.
const punch = 5649

/// The Vandarin Farmhand, the creature of check 16 that holds a rifle.
const farmhand = 24_175

/// A rule that has read nothing, for the bot with this unit id, finding a spell's name
/// by `name_of`.
pub fn new(
  own_unit_id own_unit_id: Int,
  name_of name_of: fn(Int) -> SpellName,
) -> State {
  State(own_unit_id:, name_of:, findings: [])
}

/// The checks, in the order the sitting list numbers them.
pub fn all() -> List(Check) {
  [PunchingAndTheRifle, GuardDamage, ExileGuardDamage, GrimvaultGuardDamage]
}

/// The creatures each check names (the sitting list's text for the check).
fn watched() -> List(Watched) {
  [
    Watched(PunchingAndTheRifle, farmhand, "Vandarin Farmhand"),
    Watched(PunchingAndTheRifle, 24_176, "Vandarin Reaper"),
    Watched(GuardDamage, 30_280, "Ellevar Guard"),
    Watched(ExileGuardDamage, 18_917, "Corporal Bridgewater"),
    Watched(ExileGuardDamage, 20_400, "Exile Guard"),
    Watched(GrimvaultGuardDamage, 38_638, "Dominion Guard"),
    Watched(GrimvaultGuardDamage, 38_640, "Ranged Guard"),
  ]
}

/// How check 16 judges the spell a creature starts, none when it decides nothing. The
/// table is the server's own guess: the Farmhand's rifle and the Reaper's claws
/// (`creature_attack_guess.spells_of`) pass, the punch fails both, and the Reaper's
/// rifle fails.
fn check_16_spell(
  creature_id creature_id: Int,
  spell4_id spell4_id: Int,
) -> Option(Verdict) {
  let rifles = creature_attack_guess.spells_of(family: Rifle)
  let holds_the_rifle = creature_id == farmhand
  let own = case holds_the_rifle {
    True -> rifles
    False -> creature_attack_guess.spells_of(family: Claws)
  }
  let foreign_rifle = !holds_the_rifle && list.contains(rifles, spell4_id)
  case list.contains(own, spell4_id), spell4_id == punch || foreign_rifle {
    True, _ -> Some(Pass)
    False, True -> Some(Fail)
    False, False -> None
  }
}

/// The state after an effect the bot is told, judging the cases it completes. The cast
/// tracker has taken the effect already.
pub fn took(
  state state: State,
  effect effect: Effect,
  tracker tracker: cast_tracker.Tracker,
) -> State {
  case effect {
    effects.CastStarted(cast_id:, ..) -> started(state:, tracker:, cast_id:)
    effects.CastWent(cast_id:, rows:, ..) ->
      went(state:, tracker:, cast_id:, rows:)
    effects.CastFinished(..)
    | effects.PressRefused(..)
    | effects.PressConfirmed(..)
    | effects.CastTicked(..)
    | effects.TargetsRemoved(..)
    | effects.OwnHealth(..)
    | effects.UnitStat(..)
    | effects.PropertiesChanged(..) -> state
  }
}

/// The cast the tracker holds under this cast id, when a creature a check names cast it.
fn watched_cast(
  tracker tracker: cast_tracker.Tracker,
  cast_id cast_id: Int,
) -> Result(Cast, Nil) {
  use kept <- result.try(cast_tracker.cast_of(tracker:, cast_id:))
  use creature_id <- result.try(option.to_result(kept.creature_id, Nil))
  use creature <- result.map(
    list.find(watched(), fn(named) { named.creature_id == creature_id }),
  )
  Cast(
    creature:,
    caster_unit_id: kept.caster_unit_id,
    spell4_id: kept.spell4_id,
  )
}

/// A cast that starts: judged at once by check 16 when a creature that check names casts
/// it.
fn started(
  state state: State,
  tracker tracker: cast_tracker.Tracker,
  cast_id cast_id: Int,
) -> State {
  case watched_cast(tracker:, cast_id:) {
    Error(Nil) -> state
    Ok(cast) ->
      case cast.creature.check {
        PunchingAndTheRifle ->
          case check_16_spell(cast.creature.creature_id, cast.spell4_id) {
            Some(verdict) -> add(state, started_finding(cast:, verdict:))
            None -> state
          }
        GuardDamage | ExileGuardDamage | GrimvaultGuardDamage -> state
      }
  }
}

fn started_finding(cast cast: Cast, verdict verdict: Verdict) -> Finding {
  let outcome = case verdict {
    Pass -> ", one of its own"
    Fail | NotSeen -> ", which it should not cast"
  }
  Finding(
    check: cast.creature.check,
    verdict:,
    creature_id: cast.creature.creature_id,
    caster_unit_id: cast.caster_unit_id,
    target_unit_id: None,
    what: who(cast)
      <> " started Spell4 "
      <> int.to_string(cast.spell4_id)
      <> outcome,
  )
}

/// A cast that goes off: judged by checks 17, 21 and 23 when a creature a check names
/// cast it and a row of it is on the bot's unit.
fn went(
  state state: State,
  tracker tracker: cast_tracker.Tracker,
  cast_id cast_id: Int,
  rows rows: List(#(Int, List(Row))),
) -> State {
  case hit_finding(state:, tracker:, cast_id:, rows:) {
    Ok(finding) -> add(state, finding)
    Error(Nil) -> state
  }
}

fn hit_finding(
  state state: State,
  tracker tracker: cast_tracker.Tracker,
  cast_id cast_id: Int,
  rows rows: List(#(Int, List(Row))),
) -> Result(Finding, Nil) {
  use cast <- result.try(watched_cast(tracker:, cast_id:))
  use <- bool.guard(cast.creature.check == PunchingAndTheRifle, Error(Nil))
  let on_the_bot = list.filter(rows, fn(pair) { pair.0 == state.own_unit_id })
  use <- bool.guard(list.is_empty(on_the_bot), Error(Nil))
  let damage =
    list.fold(on_the_bot, 0, fn(sum, pair) {
      list.fold(pair.1, sum, fn(sum, row) { sum + damage_of(row) })
    })
  let problems =
    list.flatten([
      case damage > 0 {
        True -> []
        False -> ["the hit does 0 damage"]
      },
      case state.name_of(cast.spell4_id) {
        Named(text:) if cast.spell4_id != rifle || text == plasma_shot -> []
        Named(text:) -> ["the spell is named \"" <> text <> "\""]
        Blank -> ["the spell name is blank"]
        Missing -> ["the client's text has no name for the spell"]
      },
    ])
  // A named spell that does damage and is not the rifle is not judged.
  use <- bool.guard(
    list.is_empty(problems) && cast.spell4_id != rifle,
    Error(Nil),
  )
  let #(verdict, outcome) = case problems {
    [] -> #(
      Pass,
      " \"" <> plasma_shot <> "\" for " <> int.to_string(damage) <> " damage",
    )
    _ -> #(Fail, ": " <> string.join(problems, " and "))
  }
  Ok(Finding(
    check: cast.creature.check,
    verdict:,
    creature_id: cast.creature.creature_id,
    caster_unit_id: cast.caster_unit_id,
    target_unit_id: Some(state.own_unit_id),
    what: who(cast)
      <> " hit unit "
      <> int.to_string(state.own_unit_id)
      <> " with Spell4 "
      <> int.to_string(cast.spell4_id)
      <> outcome,
  ))
}

/// The damage a row shows: for a hit, the amount less the overkill (the client's combat
/// log figure) with the absorption and the shield's absorption added, which is this
/// project's guess; a heal or a row with no numbers shows none.
fn damage_of(row: Row) -> Int {
  case row {
    effects.Described(
      damage_type: damage_type.Physical,
      amount:,
      overkill:,
      absorbed:,
      shield_absorbed:,
      ..,
    )
    | effects.Described(
        damage_type: damage_type.Tech,
        amount:,
        overkill:,
        absorbed:,
        shield_absorbed:,
        ..,
      )
    | effects.Described(
        damage_type: damage_type.Magic,
        amount:,
        overkill:,
        absorbed:,
        shield_absorbed:,
        ..,
      ) -> amount - overkill + absorbed + shield_absorbed
    effects.Described(..) | effects.EffectBit(..) -> 0
  }
}

/// Spell ids as a sentence lists them: "2605 and 2607".
fn ids(spells: List(Int)) -> String {
  string.join(list.map(spells, int.to_string), " and ")
}

fn who(cast: Cast) -> String {
  cast.creature.name <> " (unit " <> int.to_string(cast.caster_unit_id) <> ")"
}

fn add(state: State, finding: Finding) -> State {
  State(..state, findings: [finding, ..state.findings])
}

/// The cases judged so far, the newest first.
pub fn findings(state state: State) -> List(Finding) {
  state.findings
}

/// The case that decides what a creature a check names has shown: one that failed, else
/// one that passed, none when it showed no case.
fn decided(state: State, creature: Watched) -> Result(Finding, Nil) {
  let own =
    list.filter(state.findings, fn(finding) {
      finding.check == creature.check
      && finding.creature_id == creature.creature_id
    })
  list.find(own, fn(finding) { finding.verdict == Fail })
  |> result.lazy_or(fn() {
    list.find(own, fn(finding) { finding.verdict == Pass })
  })
}

/// What a creature a check names has shown, as a sentence: the case that decided it, else
/// whether the book has sighted the creature.
fn sentence(
  state: State,
  creatures: creature_book.Book,
  creature: Watched,
) -> String {
  case decided(state, creature) {
    Ok(finding) -> finding.what
    Error(Nil) -> {
      let name =
        creature.name <> " (Creature2 " <> int.to_string(creature.creature_id)
      case
        creature_book.first_sighting(
          book: creatures,
          creature_id: creature.creature_id,
        )
      {
        Ok(_) -> name <> ") was in sight and judged nothing"
        Error(Nil) -> name <> ") was not in sight"
      }
    }
  }
}

/// What a check says: failed when a case failed, passed when each creature it names has
/// a case that passed, else NOT SEEN.
pub fn verdict(state state: State, check check: Check) -> Verdict {
  let verdicts =
    list.filter(watched(), fn(creature) { creature.check == check })
    |> list.map(fn(creature) {
      case decided(state, creature) {
        Ok(finding) -> finding.verdict
        Error(Nil) -> NotSeen
      }
    })
  case list.contains(verdicts, Fail), list.all(verdicts, fn(v) { v == Pass }) {
    True, _ -> Fail
    False, True -> Pass
    False, False -> NotSeen
  }
}

/// The line for each check, in order, that a person at the sitting reads at its end.
pub fn lines(
  state state: State,
  creatures creatures: creature_book.Book,
) -> List(String) {
  list.map(all(), fn(check) { line(state:, creatures:, check:) })
}

fn line(
  state state: State,
  creatures creatures: creature_book.Book,
  check check: Check,
) -> String {
  let #(title, note) = case check {
    PunchingAndTheRifle -> #(
      "check 16 (punching and the rifle)",
      " The cast table (the Farmhand's rifle "
        <> ids(creature_attack_guess.spells_of(family: Rifle))
        <> ", the Reaper's claws "
        <> ids(creature_attack_guess.spells_of(family: Claws))
        <> ", neither the punch "
        <> int.to_string(punch)
        <> ") is the server's own guess, and range is not judged.",
    )
    GuardDamage -> #("check 17 (real damage from a guard)", "")
    ExileGuardDamage -> #("check 21 (real damage from an Exile guard)", "")
    GrimvaultGuardDamage -> #(
      "check 23 (real damage from a Grimvault guard)",
      "",
    )
  }
  let said = word(verdict: verdict(state:, check:))
  let sentences =
    list.filter(watched(), fn(creature) { creature.check == check })
    |> list.map(fn(creature) { sentence(state, creatures, creature) <> "." })
  title <> ": " <> said <> ". " <> string.join(sentences, " ") <> note
}

/// The word a line gives a verdict: PASS, FAIL or NOT SEEN.
pub fn word(verdict verdict: Verdict) -> String {
  case verdict {
    Pass -> "PASS"
    Fail -> "FAIL"
    NotSeen -> "NOT SEEN"
  }
}
