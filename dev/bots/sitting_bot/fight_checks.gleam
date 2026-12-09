//// What a sitting bot says of the checks of the combat sitting that read a creature's
//// first strike and a quiet quest giver: 7 (it strikes a player who stands still) and 13
//// (a quest giver that used to attack).
////
//// ```
//// 0x0262 creature ─▶ took_creature ─┐ (the faction it was shown with)
//// 0x07FF started  ─▶ took_cast     ─┤
//// 0x07F4 went     ─▶ took_cast     ─┼─▶ lines (one per check, at the end)
//// 0x0908 / 0x090A ─▶ took_fight    ─┤        ▲
//// creature book (first sighting) ───┘        │ the bot's clock
//// ```
////
//// - **The creatures are the sitting list's** (the 26-check list, comment 7537196600 on
////   #1690): check 7 names the Megatech Battlebot (Creature2 24099, factionId 234) and
////   check 13 Commander Durek (Creature2 11066, factionId 171).
//// - **Both checks judge a standing Dominion bot** (`faction_level.dominion_faction`):
////   Creature2 24099 is Neutral to Dominion in the Faction2Relationship walk, and Durek
////   is Hostile to it (row 685, level 0), so for an Exile bot or one that walks the
////   list's case is not the bot's, and both checks say NOT SEEN with the reason.
//// - **A strike or a sign is read whenever it comes, and the clock only closes a
////   wait.** Check 7 passes when a cast of a unit the book holds as the Battlebot goes
////   with a target entry for the bot, whatever rows the entry holds (a hit, a miss, a
////   heal, or rows the bot cannot read, which `effects.read` keeps as an empty list:
////   the list says "strikes" and gives no damage); without one it says FAIL once the
////   book first sighted its Creature2 id 180 s before the report, and NOT SEEN before.
////   Check 13 fails at the first sign that Durek is after the bot: a 0x0908 or 0x090A
////   from a unit the book holds as Durek that names the bot with a threat above 0 (a
////   threat of 0 removes the entry, schema.toml 0x0908 and 0x090A), or a cast of his
////   that goes with a target entry for the bot (whatever rows it holds, as for check 7);
////   it passes once the book first sighted Durek 10 s before the report, with none.
//// - **A window counts from the first time the book sighted the Creature2 id**, anywhere
////   in the server's sight range, and the bot's distance from the creature is not
////   measured: a creature that stays far from the bot, or that has left, still counts
////   as in the window. So a sentence says the creature "was first shown" that long
////   before the report, never that it "has been in sight", and the FAIL of check 7 and
////   the PASS of check 13 say that the distance was not measured.
//// - **The 180 s and the 10 s are this tooling's marked guesses**: the list gives check
////   7 a median of 11 s and a p90 of 50 s for the wait and check 13 no time at all.
//// - **A creature the bot was not shown** (no first sighting in the book) says NOT SEEN,
////   never PASS. A 0x089A (`InCombat`) names no target and decides nothing.
//// - **A FAIL of check 7 names the faction the Battlebot was shown with** (the first
////   0x0262 of its Creature2 id), so the person at the sitting reads at once that the
////   server keeps it Neutral.

import bots/game_client.{type FightEvent}
import bots/sitting_bot/cast_checks.{type Verdict, Fail, NotSeen, Pass}
import bots/sitting_bot/cast_tracker
import bots/sitting_bot/creature_book
import bots/sitting_bot/effects.{type Effect}
import genesis_prime/shared/unit/faction_level
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// A check of the combat sitting that the fight frames and casts decide.
pub type Check {
  StrikesStandingPlayer
  QuestGiverQuiet
  StruckCreatureTagged
}

/// How a tag reached the bot: a 0x093E when it was made, or the tail of the 0x0262 that
/// showed the creature after it was made.
pub type How {
  Live
  OnArrival
}

/// How a unit that the book holds as Durek shows it is after the bot.
type Sign {
  Targeting(unit_id: Int, threat: Int)
  Threatening(unit_id: Int, threat: Int)
  Hitting(unit_id: Int, spell4_id: Int)
}

/// A cast of a creature a check names, as its 0x07FF gave it, kept until its 0x07FE.
type Cast {
  Cast(creature_id: Int, caster_unit_id: Int, spell4_id: Int)
}

/// What the rule has read: the bot's own, the faction each creature a check names was
/// first shown with, the casts of those creatures that are under way, the first strike
/// of the Battlebot on the bot and the first sign of Durek.
pub opaque type State {
  State(
    own_unit_id: Int,
    own_faction_id: Int,
    standing: Bool,
    factions: Dict(Int, Int),
    casts: Dict(Int, Cast),
    strike: Option(Cast),
    sign: Option(Sign),
  )
}

/// The Megatech Battlebot of check 7 (Creature2 24099).
const battlebot = 24_099

/// Commander Durek of check 13 (Creature2 11066).
const durek = 11_066

/// How long check 7 waits for a strike, in milliseconds from the first time the Battlebot
/// was shown: the sitting list gives no time for its FAIL (a marked guess).
const check_7_window_ms = 180_000

/// How long check 13 needs with no sign, in milliseconds from the first time Durek was
/// shown: the sitting list gives no time for its PASS (a marked guess).
const check_13_window_ms = 10_000

/// A rule that has read nothing, for the bot with this unit id and faction, that
/// stands or walks.
pub fn new(
  own_unit_id own_unit_id: Int,
  own_faction_id own_faction_id: Int,
  standing standing: Bool,
) -> State {
  State(
    own_unit_id:,
    own_faction_id:,
    standing:,
    factions: dict.new(),
    casts: dict.new(),
    strike: None,
    sign: None,
  )
}

/// The checks, in the order the sitting list numbers them.
pub fn all() -> List(Check) {
  [StrikesStandingPlayer, QuestGiverQuiet, StruckCreatureTagged]
}

/// Whether a check names the creature.
fn is_named(creature_id: Int) -> Bool {
  creature_id == battlebot || creature_id == durek
}

/// The name the sitting list gives a creature a check names.
fn name_of(creature_id: Int) -> String {
  use <- bool.guard(creature_id == battlebot, "Megatech Battlebot")
  "Commander Durek"
}

/// The state after a creature of this Creature2 id is shown with this faction: the first
/// faction a creature a check names was shown with stays, as its first sighting does.
pub fn took_creature(
  state state: State,
  creature_id creature_id: Int,
  faction_id faction_id: Int,
) -> State {
  use <- bool.guard(!is_named(creature_id), state)
  use <- bool.guard(dict.has_key(state.factions, creature_id), state)
  State(..state, factions: dict.insert(state.factions, creature_id, faction_id))
}

/// The state after a cast effect the bot is told: a cast a creature a check names starts
/// and is kept, and its go with a row on the bot is a strike of the Battlebot or a sign
/// of Durek.
pub fn took_cast(
  state state: State,
  effect effect: Effect,
  tracker _tracker: cast_tracker.Tracker,
  creatures creatures: creature_book.Book,
  at_ms _at_ms: Int,
) -> State {
  case effect {
    effects.CastStarted(cast_id:, spell4_id:, caster_unit_id:, ..) ->
      started(state:, creatures:, cast_id:, spell4_id:, caster_unit_id:)
    effects.CastWent(cast_id:, rows:, ..) -> went(state:, cast_id:, rows:)
    effects.CastFinished(cast_id:, ..) ->
      State(..state, casts: dict.delete(state.casts, cast_id))
    effects.PressRefused(..)
    | effects.PressConfirmed(..)
    | effects.CastTicked(..)
    | effects.TargetsRemoved(..)
    | effects.OwnHealth(..)
    | effects.UnitStat(..)
    | effects.PropertiesChanged(..) -> state
  }
}

/// The state after a tag the bot is told for a unit (a stub: it reads none).
pub fn took_tag(
  state state: State,
  unit_id _unit_id: Int,
  tagger_unit_id _tagger_unit_id: Int,
  how _how: How,
  creatures _creatures: creature_book.Book,
) -> State {
  state
}

/// A cast that starts: kept when a unit the book holds as a creature a check names casts it.
fn started(
  state state: State,
  creatures creatures: creature_book.Book,
  cast_id cast_id: Int,
  spell4_id spell4_id: Int,
  caster_unit_id caster_unit_id: Int,
) -> State {
  let creature_id =
    creature_book.creature_of(book: creatures, unit_id: caster_unit_id)
    |> result.try(fn(creature_id) {
      case is_named(creature_id) {
        True -> Ok(creature_id)
        False -> Error(Nil)
      }
    })
  case creature_id {
    Ok(creature_id) ->
      State(
        ..state,
        casts: dict.insert(
          state.casts,
          cast_id,
          Cast(creature_id:, caster_unit_id:, spell4_id:),
        ),
      )
    Error(Nil) -> state
  }
}

/// A go of a cast the rule kept: with a target entry for the bot, whatever rows the entry
/// holds, it is the first strike of the Battlebot, or the first sign of Durek.
fn went(
  state state: State,
  cast_id cast_id: Int,
  rows rows: List(#(Int, List(effects.Row))),
) -> State {
  let on_the_bot = list.any(rows, fn(pair) { pair.0 == state.own_unit_id })
  case dict.get(state.casts, cast_id) {
    Ok(cast) if on_the_bot ->
      case cast.creature_id == battlebot {
        True -> State(..state, strike: option.or(state.strike, Some(cast)))
        False -> {
          let hit = Hitting(cast.caster_unit_id, cast.spell4_id)
          State(..state, sign: option.or(state.sign, Some(hit)))
        }
      }
    Ok(_) | Error(Nil) -> state
  }
}

/// The state after a fight event the bot is told: a target or a threat of Durek that
/// names the bot with a threat above 0 is the first sign.
pub fn took_fight(
  state state: State,
  event event: FightEvent,
  creatures creatures: creature_book.Book,
) -> State {
  let sign = case event {
    game_client.Targeted(unit_id:, target_unit_id:, threat:) ->
      pointed(
        state:,
        creatures:,
        unit_id:,
        at: target_unit_id,
        threat:,
        sign: Targeting(unit_id:, threat:),
      )
    game_client.Threatens(unit_id:, other_unit_id:, threat:) ->
      pointed(
        state:,
        creatures:,
        unit_id:,
        at: other_unit_id,
        threat:,
        sign: Threatening(unit_id:, threat:),
      )
    game_client.InCombat(..)
    | game_client.LevelIs(..)
    | game_client.ShieldIs(..)
    | game_client.InterruptArmorIs(..)
    | game_client.AbsorptionIs(..)
    | game_client.OwnHealthIs(..)
    | game_client.Moves(..)
    | game_client.Went(..)
    | game_client.Started(..)
    | game_client.HealthIs(..) -> None
  }
  State(..state, sign: option.or(state.sign, sign))
}

/// The sign a frame is when a unit the book holds as Durek names the bot with a threat
/// above 0.
fn pointed(
  state state: State,
  creatures creatures: creature_book.Book,
  unit_id unit_id: Int,
  at at: Int,
  threat threat: Int,
  sign sign: Sign,
) -> Option(Sign) {
  let from_durek =
    creature_book.creature_of(book: creatures, unit_id:) == Ok(durek)
  case from_durek && at == state.own_unit_id && threat > 0 {
    True -> Some(sign)
    False -> None
  }
}

/// What a check says at `now_ms` on the bot's clock: NOT SEEN for a bot the list's case
/// is not the bot's, else what the check has read.
pub fn verdict(
  state state: State,
  creatures creatures: creature_book.Book,
  now_ms now_ms: Int,
  check check: Check,
) -> Verdict {
  judged(state:, creatures:, now_ms:, check:).0
}

/// What a check says at `now_ms`, with the sentence that says why.
fn judged(
  state state: State,
  creatures creatures: creature_book.Book,
  now_ms now_ms: Int,
  check check: Check,
) -> #(Verdict, String) {
  use <- bool.guard(!state.standing, #(
    NotSeen,
    "the bot walks, and the check needs one that stands still, so nothing was judged.",
  ))
  use <- bool.guard(state.own_faction_id != faction_level.dominion_faction, #(
    NotSeen,
    "the bot is faction "
      <> int.to_string(state.own_faction_id)
      <> ", and the check needs a Dominion bot (faction "
      <> int.to_string(faction_level.dominion_faction)
      <> "), so nothing was judged.",
  ))
  case check {
    StrikesStandingPlayer -> strike_judged(state:, creatures:, now_ms:)
    QuestGiverQuiet -> quiet_judged(state:, creatures:, now_ms:)
    StruckCreatureTagged -> #(NotSeen, "nothing was judged.")
  }
}

/// Check 7: PASS at the first strike, FAIL when the Battlebot was first shown the wait
/// ago with none, else NOT SEEN.
fn strike_judged(
  state state: State,
  creatures creatures: creature_book.Book,
  now_ms now_ms: Int,
) -> #(Verdict, String) {
  let named = named(creature_id: battlebot)
  case state.strike, shown_ms_ago(creatures:, creature_id: battlebot, now_ms:) {
    Some(Cast(caster_unit_id:, spell4_id:, ..)), _ -> #(
      Pass,
      name_of(battlebot)
        <> " (unit "
        <> int.to_string(caster_unit_id)
        <> ") hit unit "
        <> int.to_string(state.own_unit_id)
        <> " with Spell4 "
        <> int.to_string(spell4_id)
        <> ".",
    )
    None, Error(Nil) -> #(NotSeen, named <> " was not in sight.")
    None, Ok(shown_ms) if shown_ms >= check_7_window_ms -> #(
      Fail,
      named
        <> " (shown with "
        <> faction_text(state:, creature_id: battlebot)
        <> ") was first shown "
        <> seconds(shown_ms)
        <> " before this report and did not strike the bot; the bot's distance from it was not measured.",
    )
    None, Ok(shown_ms) -> #(
      NotSeen,
      named
        <> " was first shown "
        <> seconds(shown_ms)
        <> " before this report, of the "
        <> seconds(check_7_window_ms)
        <> " the check waits for a strike.",
    )
  }
}

/// Check 13: FAIL at the first sign, PASS when Durek was first shown the quiet time ago
/// with none, else NOT SEEN.
fn quiet_judged(
  state state: State,
  creatures creatures: creature_book.Book,
  now_ms now_ms: Int,
) -> #(Verdict, String) {
  let named = named(creature_id: durek)
  case state.sign, shown_ms_ago(creatures:, creature_id: durek, now_ms:) {
    Some(sign), _ -> #(
      Fail,
      name_of(durek) <> " " <> sign_text(state:, sign:) <> ".",
    )
    None, Error(Nil) -> #(NotSeen, named <> " was not in sight.")
    None, Ok(shown_ms) if shown_ms >= check_13_window_ms -> #(
      Pass,
      named
        <> " was first shown "
        <> seconds(shown_ms)
        <> " before this report and did not target, threaten or hit the bot; the bot's distance from him was not measured.",
    )
    None, Ok(shown_ms) -> #(
      NotSeen,
      named
        <> " was first shown "
        <> seconds(shown_ms)
        <> " before this report, of the "
        <> seconds(check_13_window_ms)
        <> " the check needs with no sign.",
    )
  }
}

/// How a sentence names a creature a check names: its name and Creature2 id.
fn named(creature_id creature_id: Int) -> String {
  name_of(creature_id) <> " (Creature2 " <> int.to_string(creature_id) <> ")"
}

/// How long before `now_ms` the book first sighted the creature's Creature2 id, anywhere
/// in the server's sight range and whether or not it is still shown, or none for one the
/// book never sighted.
fn shown_ms_ago(
  creatures creatures: creature_book.Book,
  creature_id creature_id: Int,
  now_ms now_ms: Int,
) -> Result(Int, Nil) {
  creature_book.first_sighting(book: creatures, creature_id:)
  |> result.map(fn(first_ms) { now_ms - first_ms })
}

/// Whole seconds of a time in milliseconds, as a sentence gives them.
fn seconds(ms: Int) -> String {
  int.to_string(ms / 1000) <> " s"
}

/// The faction the creature was first shown with, as a sentence says it.
fn faction_text(state state: State, creature_id creature_id: Int) -> String {
  case dict.get(state.factions, creature_id) {
    Ok(faction_id) -> "faction " <> int.to_string(faction_id)
    Error(Nil) -> "a faction the bot was not told"
  }
}

/// What the sign says Durek did to the bot.
fn sign_text(state state: State, sign sign: Sign) -> String {
  let bot = "unit " <> int.to_string(state.own_unit_id)
  case sign {
    Targeting(unit_id:, threat:) ->
      "(unit "
      <> int.to_string(unit_id)
      <> ") targeted "
      <> bot
      <> " with threat "
      <> int.to_string(threat)
    Threatening(unit_id:, threat:) ->
      "(unit "
      <> int.to_string(unit_id)
      <> ") threatened "
      <> bot
      <> " with threat "
      <> int.to_string(threat)
    Hitting(unit_id:, spell4_id:) ->
      "(unit "
      <> int.to_string(unit_id)
      <> ") hit "
      <> bot
      <> " with Spell4 "
      <> int.to_string(spell4_id)
  }
}

/// The line a person at the sitting reads for a check at `now_ms` on the bot's clock: its
/// number and title, its verdict and the sentence that says why.
pub fn line(
  state state: State,
  creatures creatures: creature_book.Book,
  now_ms now_ms: Int,
  check check: Check,
) -> String {
  let title = case check {
    StrikesStandingPlayer ->
      "check 7 (a Battlebot strikes a player who stands still)"
    QuestGiverQuiet ->
      "check 13 (a quest giver that used to attack stays quiet)"
    StruckCreatureTagged ->
      "check 14 (a creature a player struck first is tagged for other players)"
  }
  let #(verdict, sentence) = judged(state:, creatures:, now_ms:, check:)
  title <> ": " <> cast_checks.word(verdict:) <> ". " <> sentence
}

/// The line for each check, in order, that a person at the sitting reads at its end.
pub fn lines(
  state state: State,
  creatures creatures: creature_book.Book,
  now_ms now_ms: Int,
) -> List(String) {
  list.map(all(), fn(check) { line(state:, creatures:, now_ms:, check:) })
}
