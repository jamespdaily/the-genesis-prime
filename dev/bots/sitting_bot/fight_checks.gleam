//// What a sitting bot says of the checks of the combat sitting that read a creature's
//// first strike, a quiet quest giver and a tag: 7 (it strikes a player who stands still),
//// 13 (a quest giver that used to attack) and 14 (a creature a player struck first is
//// tagged for other players).
////
//// ```
//// 0x0262 creature ─▶ took_creature (its faction) ──────────┐
//// 0x0262 tail, 0x093E ─▶ took_tag ─────────────────────────┤
//// 0x07FF, 0x07F4 ─▶ cast tracker ─▶ took_cast ─────────────┼─▶ lines (one per check, at the end)
//// 0x0908 / 0x090A ─▶ took_fight ───────────────────────────┤        ▲
//// creature book (first sighting) ──────────────────────────┘        │ the bot's clock
//// ```
////
//// - **The creatures are the sitting list's** (the 26-check list, comment 7537196600 on
////   #1690): check 7 names the Megatech Battlebot (Creature2 24099, factionId 234),
////   check 13 Commander Durek (Creature2 11066, factionId 171) and check 14 Grim
////   (Creature2 36754, factionId 171).
//// - **Checks 7 and 13 judge a standing Dominion bot** (`faction_level.dominion_faction`):
////   Creature2 24099 is Neutral to Dominion in the Faction2Relationship walk, and Durek
////   is Hostile to it (row 685, level 0), so for an Exile bot or one that walks the
////   list's case is not the bot's, and both checks say NOT SEEN with the reason. Check
////   14 judges any bot: the tag the client reads is the same for each.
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
//// - **Check 14 passes at the first tag by another unit on a unit the book holds as
////   Grim**, in a 0x093E (live) or in the tail of the 0x0262 that showed Grim (on
////   arrival); the client reads either with `SetUnitTagger` (0x14045bcd0). It ignores a
////   0x093E for an unknown unit or for the player's own unit, and a tag with both ids 0
////   clears the tag, so a both-0 tag decides nothing. The check reads a tag another unit
////   made, so a tag by the bot's own unit decides nothing either (this tooling's choice,
////   not the client's). The server always sends group id 0, so a tag with a group and no
////   tagger decides nothing. PASS says that the server sent the tag, never that the
////   nameplate is grey.
//// - **Check 14 fails when the first strike on Grim by another unit was read 5 s
////   before the report with no tag.** A strike is a go (0x07F4) of a cast with a row on
////   a unit the book holds as Grim, by a unit the book did not hold as a creature when
////   the cast started and that is not the bot. A tag is read whenever it comes, so one
////   after the FAIL turns it to PASS. A strike on a unit the book no longer holds as
////   Grim says NOT SEEN. The 5 s is this tooling's marked guess: the list gives no time
////   between the strike and the tag. The server tags only a strike that leaves Grim
////   fighting, so a first strike that kills Grim tags nobody, and the FAIL line says so.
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

/// The first strike on a unit the book holds as Grim by a unit that is not the bot or a
/// creature: the unit struck, its caster and spell, and the bot's clock at its go.
type Strike {
  Strike(unit_id: Int, caster_unit_id: Int, spell4_id: Int, at_ms: Int)
}

/// The first tag the bot is told for a unit the book holds as Grim, by a unit other than
/// the bot, and how it came.
type Tag {
  Tag(unit_id: Int, tagger_unit_id: Int, how: How)
}

/// What the rule has read: the bot's own, the faction each creature a check names was
/// first shown with, the first strike of the Battlebot on the bot, the first sign of
/// Durek, and Grim's first strike by another unit and first tag.
pub opaque type State {
  State(
    own_unit_id: Int,
    own_faction_id: Int,
    standing: Bool,
    factions: Dict(Int, Int),
    strike: Option(cast_tracker.Cast),
    sign: Option(Sign),
    struck: Option(Strike),
    tag: Option(Tag),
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

/// Grim of check 14 (Creature2 36754, factionId 171).
const grim = 36_754

/// How long check 14 waits for a tag after the first strike on Grim, in milliseconds from
/// the go the bot read: the sitting list gives no time between them (a marked guess).
const check_14_window_ms = 5000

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
    strike: None,
    sign: None,
    struck: None,
    tag: None,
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
  use <- bool.guard(creature_id == grim, "Grim")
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

/// The state after a cast effect the bot is told, which the cast tracker has taken
/// already: a go with a row on the bot of a cast of a creature a check names is a strike
/// of the Battlebot or a sign of Durek, and a go of a cast by a person with a row on a
/// unit the book holds as Grim is a strike on Grim, `at_ms` after the sitting began.
pub fn took_cast(
  state state: State,
  effect effect: Effect,
  tracker tracker: cast_tracker.Tracker,
  creatures creatures: creature_book.Book,
  at_ms at_ms: Int,
) -> State {
  case effect {
    effects.CastWent(cast_id:, rows:, ..) ->
      went(state:, tracker:, cast_id:, rows:)
      |> struck_grim(tracker:, creatures:, cast_id:, rows:, at_ms:)
    effects.CastStarted(..)
    | effects.CastFinished(..)
    | effects.PressRefused(..)
    | effects.PressConfirmed(..)
    | effects.CastTicked(..)
    | effects.TargetsRemoved(..)
    | effects.OwnHealth(..)
    | effects.UnitStat(..)
    | effects.PropertiesChanged(..)
    | effects.ItemMoved(..)
    | effects.ItemsSwapped(..)
    | effects.ItemRefused(..)
    | effects.LookChanged(..) -> state
  }
}

/// The state after a tag the bot is told for a unit, by a 0x093E (`Live`) or the tail of
/// the 0x0262 that showed it (`OnArrival`): the first tag by another unit on a unit the
/// book holds as Grim is kept. A tag with both ids 0 clears the client's tag, and the
/// check reads a tag another unit made, so neither it nor a tag by the bot's own unit
/// decides anything.
pub fn took_tag(
  state state: State,
  unit_id unit_id: Int,
  tagger_unit_id tagger_unit_id: Int,
  how how: How,
  creatures creatures: creature_book.Book,
) -> State {
  let by_another = tagger_unit_id != 0 && tagger_unit_id != state.own_unit_id
  let on_grim = creature_book.creature_of(book: creatures, unit_id:) == Ok(grim)
  use <- bool.guard(!by_another || !on_grim, state)
  State(
    ..state,
    tag: option.or(state.tag, Some(Tag(unit_id:, tagger_unit_id:, how:))),
  )
}

/// A go of a cast by a unit that is neither the bot nor a unit the book held as a creature
/// when it started, with a row on a unit the book holds as Grim: the first strike on Grim.
fn struck_grim(
  state state: State,
  tracker tracker: cast_tracker.Tracker,
  creatures creatures: creature_book.Book,
  cast_id cast_id: Int,
  rows rows: List(#(Int, List(effects.Row))),
  at_ms at_ms: Int,
) -> State {
  let on_grim =
    list.find(rows, fn(pair) {
      creature_book.creature_of(book: creatures, unit_id: pair.0) == Ok(grim)
    })
  case cast_tracker.cast_of(tracker:, cast_id:), on_grim {
    Ok(cast_tracker.Cast(caster_unit_id:, creature_id: None, spell4_id:)),
      Ok(#(unit_id, _))
      if caster_unit_id != state.own_unit_id
    ->
      State(
        ..state,
        struck: option.or(
          state.struck,
          Some(Strike(unit_id:, caster_unit_id:, spell4_id:, at_ms:)),
        ),
      )
    Ok(_), _ | Error(Nil), _ -> state
  }
}

/// A go of a cast of a creature a check names: with a target entry for the bot, whatever
/// rows the entry holds, it is the first strike of the Battlebot, or the first sign of
/// Durek.
fn went(
  state state: State,
  tracker tracker: cast_tracker.Tracker,
  cast_id cast_id: Int,
  rows rows: List(#(Int, List(effects.Row))),
) -> State {
  let on_the_bot = list.any(rows, fn(pair) { pair.0 == state.own_unit_id })
  case cast_tracker.cast_of(tracker:, cast_id:) {
    Ok(cast) if on_the_bot ->
      case cast.creature_id {
        Some(creature_id) if creature_id == battlebot ->
          State(..state, strike: option.or(state.strike, Some(cast)))
        Some(creature_id) if creature_id == durek -> {
          let hit = Hitting(cast.caster_unit_id, cast.spell4_id)
          State(..state, sign: option.or(state.sign, Some(hit)))
        }
        Some(_) | None -> state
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
  case check, not_the_bots_case(state:) {
    StruckCreatureTagged, _ -> tag_judged(state:, creatures:, now_ms:)
    StrikesStandingPlayer, Some(why) | QuestGiverQuiet, Some(why) -> #(
      NotSeen,
      why,
    )
    StrikesStandingPlayer, None -> strike_judged(state:, creatures:, now_ms:)
    QuestGiverQuiet, None -> quiet_judged(state:, creatures:, now_ms:)
  }
}

/// Why checks 7 and 13 judge nothing when the bot is not a standing Dominion bot, none
/// when it is. Check 14 judges any bot, as the client's tag is the same for each.
fn not_the_bots_case(state state: State) -> Option(String) {
  case state.standing, state.own_faction_id == faction_level.dominion_faction {
    False, _ ->
      Some(
        "the bot walks, and the check needs one that stands still, so nothing was judged.",
      )
    True, False ->
      Some(
        "the bot is faction "
        <> int.to_string(state.own_faction_id)
        <> ", and the check needs a Dominion bot (faction "
        <> int.to_string(faction_level.dominion_faction)
        <> "), so nothing was judged.",
      )
    True, True -> None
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
    Some(cast_tracker.Cast(caster_unit_id:, spell4_id:, ..)), _ -> #(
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

/// Check 14: PASS at the first tag by another unit, FAIL when the first strike on Grim
/// by another unit was read the wait ago with none, else NOT SEEN.
fn tag_judged(
  state state: State,
  creatures creatures: creature_book.Book,
  now_ms now_ms: Int,
) -> #(Verdict, String) {
  let named = named(creature_id: grim)
  case state.tag, state.struck {
    Some(Tag(unit_id:, tagger_unit_id:, how:)), _ -> #(
      Pass,
      name_of(grim)
        <> " (unit "
        <> int.to_string(unit_id)
        <> ") was tagged by unit "
        <> int.to_string(tagger_unit_id)
        <> ": the server sent the tag "
        <> how_text(how)
        <> ", and whether the nameplate shows grey is left to the person.",
    )
    None, Some(strike) -> untagged_judged(strike:, creatures:, now_ms:)
    None, None ->
      case shown_ms_ago(creatures:, creature_id: grim, now_ms:) {
        Error(Nil) -> #(NotSeen, named <> " was not in sight.")
        Ok(shown_ms) -> #(
          NotSeen,
          named
            <> " was first shown "
            <> seconds(shown_ms)
            <> " before this report, and the bot read no strike on it by another unit.",
        )
      }
  }
}

/// Check 14 after a strike on Grim with no tag: NOT SEEN when the book no longer holds
/// the struck unit as Grim, FAIL once the wait is over, else NOT SEEN.
fn untagged_judged(
  strike strike: Strike,
  creatures creatures: creature_book.Book,
  now_ms now_ms: Int,
) -> #(Verdict, String) {
  let struck =
    name_of(grim)
    <> " (unit "
    <> int.to_string(strike.unit_id)
    <> ") was struck by unit "
    <> int.to_string(strike.caster_unit_id)
    <> " with Spell4 "
    <> int.to_string(strike.spell4_id)
  let ago_ms = now_ms - strike.at_ms
  let held =
    creature_book.creature_of(book: creatures, unit_id: strike.unit_id)
    == Ok(grim)
  case held, ago_ms >= check_14_window_ms {
    False, _ -> #(
      NotSeen,
      struck
        <> ", but the book does not hold unit "
        <> int.to_string(strike.unit_id)
        <> " as "
        <> name_of(grim)
        <> " at this report, so no tag was judged.",
    )
    True, True -> #(
      Fail,
      struck
        <> " "
        <> seconds(ago_ms)
        <> " before this report and no tag arrived; the server tags nobody for a first strike that kills "
        <> name_of(grim)
        <> " (a gap of the server) or for one that is deflected, refused, told after its striker died, told by a unit that does not see "
        <> name_of(grim)
        <> ", or made while it walks home, so a FAIL after one of those is judged by eye.",
    )
    True, False -> #(
      NotSeen,
      struck
        <> " "
        <> seconds(ago_ms)
        <> " before this report, of the "
        <> seconds(check_14_window_ms)
        <> " the check waits for a tag.",
    )
  }
}

/// How a tag reached the bot, as a sentence says it.
fn how_text(how: How) -> String {
  case how {
    Live -> "live"
    OnArrival -> "on arrival"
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
