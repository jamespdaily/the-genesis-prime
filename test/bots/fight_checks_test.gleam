//// What the sitting bot's rule for the fight checks of the combat sitting
//// (`bots/sitting_bot/fight_checks`) says of the strikes and signs a creature gives a
//// standing Dominion bot (checks 7 and 13) and of the tag another unit makes (check 14).
//// Expected values come from the sitting list's text for each check (the 26-check list,
//// comment 7537196600 on #1690), the client's Creature2, Faction2 and Faction2Relationship
//// rows and the frames' schema; each test names the one it uses. The three windows (180 s,
//// 10 s and 5 s) are this tooling's marked guesses, and the sentences are its own wording.

import bots/game_client.{type FightEvent, InCombat, Targeted, Threatens}
import bots/sitting_bot/cast_checks.{type Verdict, Fail, NotSeen, Pass}
import bots/sitting_bot/cast_tracker
import bots/sitting_bot/creature_book
import bots/sitting_bot/effects.{type Effect}
import bots/sitting_bot/fight_checks.{
  QuestGiverQuiet, StrikesStandingPlayer, StruckCreatureTagged,
}
import gleam/list
import gleam/string
import support/sitting_effect_support
import tools/owned_test

const bot_unit_id = 0x3001

const creature_unit_id = 0x2001

const second_creature_unit_id = 0x2002

const other_unit_id = 0x4001

/// The Megatech Battlebot of check 7: Creature2 24099, whose factionId is 234.
const battlebot = 24_099

const battlebot_faction = 234

/// Commander Durek of check 13: Creature2 11066, whose factionId is 171
/// (Faction2Relationship row 685 pairs 166 with it at level 0, Hostile).
const durek = 11_066

const durek_faction = 171

/// Grim of check 14: Creature2 36754, whose factionId is 171 (Faction2Relationship rows
/// 685 and 771 pair 166 with it at level 0, Hostile).
const grim = 36_754

const grim_faction = 171

/// The Ellevar Guard (Creature2 30280), a creature neither check names.
const ellevar_guard = 30_280

/// A Dominion player's faction (`faction_level.dominion_faction`) and an Exile's.
const dominion = 166

const exile = 167

/// Spell4 2764, a rifle shot: any spell does, as the rule reads that a cast landed.
const rifle = 2764

/// The time on the bot's clock at which each creature below is first shown: not 0, so
/// that a window counted from the start of the sitting would be wrong.
const shown_at_ms = 1000

/// Check 7's wait and check 13's quiet time, as the rule marks them (guesses).
const check_7_window_ms = 180_000

const check_13_window_ms = 10_000

/// Check 14's wait for a tag after a strike, as the rule marks it (a guess).
const check_14_window_ms = 5000

/// The time on the bot's clock at which the strikes of a scene go, unless the scene says
/// another.
const strike_at_ms = 3000

/// A creature the bot is shown: its unit, its Creature2 id, the faction its 0x0262 gave
/// it, and the time it was first shown.
type Shown {
  Shown(unit_id: Int, creature_id: Int, faction_id: Int, first_ms: Int)
}

/// A tag the bot is told: the unit, the unit that made it and how it came.
type Tagged {
  Tagged(unit_id: Int, tagger_unit_id: Int, how: fight_checks.How)
}

/// What the bot has been told when a check is read: the bot's faction, whether it
/// stands, the creatures shown, then the casts (at `casts_at_ms` on the bot's clock), the
/// tags and the fight events, each in order, and last the units that left the book and the
/// creatures shown after.
type Scene {
  Scene(
    bot_faction: Int,
    standing: Bool,
    shown: List(Shown),
    casts: List(Effect),
    casts_at_ms: Int,
    tags: List(Tagged),
    fights: List(FightEvent),
    gone: List(Int),
    shown_after: List(Shown),
  )
}

/// A standing Dominion bot that has been told nothing.
fn nothing_told() -> Scene {
  Scene(
    bot_faction: dominion,
    standing: True,
    shown: [],
    casts: [],
    casts_at_ms: strike_at_ms,
    tags: [],
    fights: [],
    gone: [],
    shown_after: [],
  )
}

fn battlebot_shown() -> Shown {
  Shown(
    unit_id: creature_unit_id,
    creature_id: battlebot,
    faction_id: battlebot_faction,
    first_ms: shown_at_ms,
  )
}

fn durek_shown() -> Shown {
  Shown(
    unit_id: creature_unit_id,
    creature_id: durek,
    faction_id: durek_faction,
    first_ms: shown_at_ms,
  )
}

fn grim_shown() -> Shown {
  Shown(
    unit_id: creature_unit_id,
    creature_id: grim,
    faction_id: grim_faction,
    first_ms: shown_at_ms,
  )
}

/// The Ellevar Guard, shown under the second creature unit.
fn guard_shown() -> Shown {
  Shown(
    unit_id: second_creature_unit_id,
    creature_id: ellevar_guard,
    faction_id: 9,
    first_ms: shown_at_ms,
  )
}

fn cast_started(
  cast_id cast_id: Int,
  caster_unit_id caster_unit_id: Int,
) -> Effect {
  sitting_effect_support.cast_started(
    cast_id:,
    spell4_id: rifle,
    caster_unit_id:,
  )
}

/// A go of the cast with one hit as its row on `unit_id`.
fn cast_went_on(cast_id cast_id: Int, unit_id unit_id: Int) -> Effect {
  sitting_effect_support.cast_went(cast_id:, spell4_id: rifle, rows: [
    #(unit_id, [
      sitting_effect_support.hit(
        amount: 12,
        overkill: 0,
        absorbed: 0,
        shield_absorbed: 0,
      ),
    ]),
  ])
}

/// The creature book after these creatures are shown, each booked and sighted at the time
/// the scene gives it.
fn booked(
  book book: creature_book.Book,
  shown shown: List(Shown),
) -> creature_book.Book {
  list.fold(shown, book, fn(book, shown) {
    let #(book, _added) =
      creature_book.shown(
        book:,
        unit_id: shown.unit_id,
        creature_id: shown.creature_id,
      )
    creature_book.sighted(
      book:,
      creature_id: shown.creature_id,
      at_ms: shown.first_ms,
    )
  })
}

/// The rule and the tracker after a cast effect, as the sitting bot feeds them: the
/// tracker takes it first, then the rule reads it with the tracker as it is after it.
fn cast_taken(
  state state: fight_checks.State,
  tracker tracker: cast_tracker.Tracker,
  effect effect: Effect,
  creatures creatures: creature_book.Book,
  at_ms at_ms: Int,
) -> #(fight_checks.State, cast_tracker.Tracker) {
  let tracker = cast_tracker.took(tracker:, effect:, creatures:)
  #(
    fight_checks.took_cast(state:, effect:, tracker:, creatures:, at_ms:),
    tracker,
  )
}

/// The creature book and the rule after the scene, as the sitting bot feeds them: each
/// creature booked and sighted, then taken by the rule, then the casts, the tags and the
/// fight events; the book returned is the one after the units left it and the creatures
/// shown after.
fn rule_after(scene scene: Scene) -> #(fight_checks.State, creature_book.Book) {
  let book = booked(book: creature_book.new(), shown: scene.shown)
  let state =
    fight_checks.new(
      own_unit_id: bot_unit_id,
      own_faction_id: scene.bot_faction,
      standing: scene.standing,
    )
  let state =
    list.fold(scene.shown, state, fn(state, shown) {
      fight_checks.took_creature(
        state:,
        creature_id: shown.creature_id,
        faction_id: shown.faction_id,
      )
    })
  let #(state, _tracker) =
    list.fold(scene.casts, #(state, cast_tracker.new()), fn(taken, effect) {
      let #(state, tracker) = taken
      cast_taken(
        state:,
        tracker:,
        effect:,
        creatures: book,
        at_ms: scene.casts_at_ms,
      )
    })
  let state =
    list.fold(scene.tags, state, fn(state, tag) {
      fight_checks.took_tag(
        state:,
        unit_id: tag.unit_id,
        tagger_unit_id: tag.tagger_unit_id,
        how: tag.how,
        creatures: book,
      )
    })
  let state =
    list.fold(scene.fights, state, fn(state, event) {
      fight_checks.took_fight(state:, event:, creatures: book)
    })
  let book =
    list.fold(scene.gone, book, fn(book, unit_id) {
      creature_book.gone(book:, unit_id:)
    })
  #(state, booked(book:, shown: scene.shown_after))
}

/// What the check says at `now_ms` after the scene: its verdict and its line.
fn read_after(
  scene scene: Scene,
  check check: fight_checks.Check,
  now_ms now_ms: Int,
) -> #(Verdict, String) {
  let #(state, creatures) = rule_after(scene:)
  #(
    fight_checks.verdict(state:, creatures:, now_ms:, check:),
    fight_checks.line(state:, creatures:, now_ms:, check:),
  )
}

/// Each row's check says the verdict, and its line holds the words, at the row's time.
fn assert_rows(
  check check: fight_checks.Check,
  rows rows: List(#(String, Scene, Int, Verdict, String)),
) -> Nil {
  list.each(rows, fn(row) {
    let #(name, scene, now_ms, verdict, says) = row
    let #(got, line) = read_after(scene:, check:, now_ms:)
    assert got == verdict as { name <> ": the verdict" }
    assert string.contains(line, says)
      as {
        name
        <> ": the line says \""
        <> says
        <> "\", and it is \""
        <> line
        <> "\""
      }
  })
}

pub fn a_battlebot_that_strikes_the_standing_dominion_bot_passes_check_7_and_one_that_has_not_in_180_s_fails_it_test() -> Nil {
  use <- owned_test.run(5000)
  let struck =
    Scene(..nothing_told(), shown: [battlebot_shown()], casts: [
      cast_started(cast_id: 1, caster_unit_id: creature_unit_id),
      cast_went_on(cast_id: 1, unit_id: bot_unit_id),
    ])
  let unstruck = Scene(..nothing_told(), shown: [battlebot_shown()])
  // Sitting list, check 7: "Pass: it walks into range and strikes you." "Fail: it walks
  // past you again and again with no strike." The list gives no time for the fail; the
  // 180 s, counted from the first time the Battlebot was shown, is the tool's guess.
  assert_rows(StrikesStandingPlayer, [
    #(
      "a go with a row on the bot from a Battlebot's cast",
      struck,
      shown_at_ms + 5000,
      Pass,
      "Megatech Battlebot (unit 8193) hit unit 12289",
    ),
    #(
      "no strike 179.9 s after the Battlebot was first shown",
      unstruck,
      shown_at_ms + check_7_window_ms - 100,
      NotSeen,
      "was first shown 179 s before this report, of the 180 s the check waits for a strike.",
    ),
    #(
      "no strike 180 s after the Battlebot was first shown",
      unstruck,
      shown_at_ms + check_7_window_ms,
      Fail,
      "(shown with faction 234) was first shown 180 s before this report and did not strike the bot; the bot's distance from it was not measured.",
    ),
    #(
      "a strike that comes after the 180 s",
      struck,
      shown_at_ms + check_7_window_ms + 20_000,
      Pass,
      "Megatech Battlebot (unit 8193) hit",
    ),
    #(
      "a row on another unit than the bot",
      Scene(..struck, casts: [
        cast_started(cast_id: 1, caster_unit_id: creature_unit_id),
        cast_went_on(cast_id: 1, unit_id: other_unit_id),
      ]),
      shown_at_ms + check_7_window_ms,
      Fail,
      "faction 234",
    ),
    #(
      "a go of a cast that never started",
      Scene(..struck, casts: [
        cast_went_on(cast_id: 9, unit_id: bot_unit_id),
      ]),
      shown_at_ms + check_7_window_ms,
      Fail,
      "faction 234",
    ),
    #(
      "a strike by a unit booked as another creature",
      Scene(..struck, shown: [battlebot_shown(), guard_shown()], casts: [
        cast_started(cast_id: 1, caster_unit_id: second_creature_unit_id),
        cast_went_on(cast_id: 1, unit_id: bot_unit_id),
      ]),
      shown_at_ms + check_7_window_ms,
      Fail,
      "faction 234",
    ),
    #(
      "a FAIL names the faction the Battlebot was shown with, whatever it is",
      Scene(..unstruck, shown: [
        Shown(..battlebot_shown(), faction_id: 235),
      ]),
      shown_at_ms + check_7_window_ms,
      Fail,
      "faction 235",
    ),
    #(
      "a Battlebot that a second unit shows again keeps the faction it was first shown with",
      Scene(..unstruck, shown: [
        battlebot_shown(),
        Shown(
          unit_id: second_creature_unit_id,
          creature_id: battlebot,
          faction_id: 300,
          first_ms: shown_at_ms + 60_000,
        ),
      ]),
      shown_at_ms + check_7_window_ms,
      Fail,
      "faction 234",
    ),
    #(
      "no Battlebot shown",
      nothing_told(),
      shown_at_ms + 1_000_000,
      NotSeen,
      "not in sight",
    ),
    #(
      "an Exile bot, though a Battlebot struck it and the 180 s are over",
      Scene(..struck, bot_faction: exile),
      shown_at_ms + check_7_window_ms,
      NotSeen,
      "faction 167",
    ),
    #(
      "a bot that walks, though a Battlebot struck it and the 180 s are over",
      Scene(..struck, standing: False),
      shown_at_ms + check_7_window_ms,
      NotSeen,
      "walks",
    ),
  ])
  // A strike told after the verdict was read as FAIL turns it to PASS: the strike is
  // judged whenever it comes, and the clock only closes the wait.
  let #(state, creatures) = rule_after(scene: unstruck)
  let at_200_s = shown_at_ms + check_7_window_ms + 20_000
  assert fight_checks.verdict(
      state:,
      creatures:,
      now_ms: shown_at_ms + check_7_window_ms,
      check: StrikesStandingPlayer,
    )
    == Fail
    as "a Battlebot that has not struck in 180 s fails"
  let #(state, tracker) =
    cast_taken(
      state:,
      tracker: cast_tracker.new(),
      effect: cast_started(cast_id: 1, caster_unit_id: creature_unit_id),
      creatures:,
      at_ms: at_200_s,
    )
  let #(state, _tracker) =
    cast_taken(
      state:,
      tracker:,
      effect: cast_went_on(cast_id: 1, unit_id: bot_unit_id),
      creatures:,
      at_ms: at_200_s,
    )
  assert fight_checks.verdict(
      state:,
      creatures:,
      now_ms: at_200_s,
      check: StrikesStandingPlayer,
    )
    == Pass
    as "a strike at 200 s after the first sight passes the check"
}

pub fn a_quest_giver_that_stays_quiet_for_10_s_in_sight_passes_check_13_and_one_that_targets_threatens_or_hits_the_standing_dominion_bot_fails_it_test() -> Nil {
  use <- owned_test.run(5000)
  let quiet = Scene(..nothing_told(), shown: [durek_shown()])
  let after_10_s = shown_at_ms + check_13_window_ms
  // Sitting list, check 13: "Pass: he stands and does not attack you." "Fail: he
  // attacks." The list gives no time; the 10 s in sight, counted from the first time
  // Durek was shown, is the tool's guess. A target or a threat of 0 removes the entry
  // (schema.toml, 0x0908 and 0x090A), so it is no sign.
  assert_rows(QuestGiverQuiet, [
    #(
      "shown 10 s with no sign",
      quiet,
      after_10_s,
      Pass,
      "was first shown 10 s before this report and did not target, threaten or hit the bot; the bot's distance from him was not measured.",
    ),
    #(
      "shown 9.9 s",
      quiet,
      after_10_s - 100,
      NotSeen,
      "was first shown 9 s before this report, of the 10 s the check needs with no sign.",
    ),
    #(
      "a target naming the bot with threat 5",
      Scene(..quiet, fights: [
        Targeted(
          unit_id: creature_unit_id,
          target_unit_id: bot_unit_id,
          threat: 5,
        ),
      ]),
      shown_at_ms + 1000,
      Fail,
      "targeted unit 12289",
    ),
    #(
      "a threat naming the bot with threat 5",
      Scene(..quiet, fights: [
        Threatens(
          unit_id: creature_unit_id,
          other_unit_id: bot_unit_id,
          threat: 5,
        ),
      ]),
      shown_at_ms + 1000,
      Fail,
      "threatened unit 12289",
    ),
    #(
      "a target naming the bot with threat 0",
      Scene(..quiet, fights: [
        Targeted(
          unit_id: creature_unit_id,
          target_unit_id: bot_unit_id,
          threat: 0,
        ),
      ]),
      after_10_s,
      Pass,
      "was first shown 10 s before this report",
    ),
    #(
      "a threat naming the bot with threat 0",
      Scene(..quiet, fights: [
        Threatens(
          unit_id: creature_unit_id,
          other_unit_id: bot_unit_id,
          threat: 0,
        ),
      ]),
      after_10_s,
      Pass,
      "was first shown 10 s before this report",
    ),
    #(
      "a go with a row on the bot from a cast Durek started",
      Scene(..quiet, casts: [
        cast_started(cast_id: 1, caster_unit_id: creature_unit_id),
        cast_went_on(cast_id: 1, unit_id: bot_unit_id),
      ]),
      after_10_s,
      Fail,
      "hit unit 12289",
    ),
    #(
      "a go of Durek's cast with a row on another unit",
      Scene(..quiet, casts: [
        cast_started(cast_id: 1, caster_unit_id: creature_unit_id),
        cast_went_on(cast_id: 1, unit_id: other_unit_id),
      ]),
      after_10_s,
      Pass,
      "was first shown 10 s before this report",
    ),
    #(
      "a target on another unit than the bot",
      Scene(..quiet, fights: [
        Targeted(
          unit_id: creature_unit_id,
          target_unit_id: other_unit_id,
          threat: 5,
        ),
      ]),
      after_10_s,
      Pass,
      "was first shown 10 s before this report",
    ),
    #(
      "a target naming the bot by a unit booked as another creature",
      Scene(..quiet, shown: [durek_shown(), guard_shown()], fights: [
        Targeted(
          unit_id: second_creature_unit_id,
          target_unit_id: bot_unit_id,
          threat: 5,
        ),
      ]),
      after_10_s,
      Pass,
      "was first shown 10 s before this report",
    ),
    #(
      "a fight state alone",
      Scene(..quiet, fights: [
        InCombat(unit_id: creature_unit_id, in_combat: True),
      ]),
      after_10_s,
      Pass,
      "was first shown 10 s before this report",
    ),
    #("Durek not shown", nothing_told(), after_10_s, NotSeen, "not in sight"),
    #(
      "an Exile bot, though Durek targeted it and 10 s are over",
      Scene(..quiet, bot_faction: exile, fights: [
        Targeted(
          unit_id: creature_unit_id,
          target_unit_id: bot_unit_id,
          threat: 5,
        ),
      ]),
      after_10_s,
      NotSeen,
      "faction 167",
    ),
    #(
      "a bot that walks, though Durek targeted it and 10 s are over",
      Scene(..quiet, standing: False, fights: [
        Targeted(
          unit_id: creature_unit_id,
          target_unit_id: bot_unit_id,
          threat: 5,
        ),
      ]),
      after_10_s,
      NotSeen,
      "walks",
    ),
  ])
  // A sign told after the verdict was read as PASS turns it to FAIL.
  let #(state, creatures) = rule_after(scene: quiet)
  assert fight_checks.verdict(
      state:,
      creatures:,
      now_ms: after_10_s,
      check: QuestGiverQuiet,
    )
    == Pass
    as "Durek in sight 10 s with no sign passes"
  let state =
    fight_checks.took_fight(
      state:,
      event: Threatens(
        unit_id: creature_unit_id,
        other_unit_id: bot_unit_id,
        threat: 5,
      ),
      creatures:,
    )
  assert fight_checks.verdict(
      state:,
      creatures:,
      now_ms: after_10_s + 1000,
      check: QuestGiverQuiet,
    )
    == Fail
    as "a sign after a PASS was read fails the check"
}

/// The cast by which the unit strikes Grim's unit, as the rule is told it: its start, then
/// its go with a row on Grim.
fn strikes_grim(caster_unit_id caster_unit_id: Int) -> List(Effect) {
  [
    cast_started(cast_id: 1, caster_unit_id:),
    cast_went_on(cast_id: 1, unit_id: creature_unit_id),
  ]
}

pub fn a_tag_another_unit_made_reaches_the_bot_live_or_on_arrival_and_a_strike_on_grim_with_no_tag_in_5_s_fails_check_14_test() -> Nil {
  use <- owned_test.run(5000)
  let unstruck = Scene(..nothing_told(), shown: [grim_shown()])
  let struck =
    Scene(..unstruck, casts: strikes_grim(caster_unit_id: other_unit_id))
  let tagged = fn(how) {
    Scene(..unstruck, tags: [
      Tagged(unit_id: creature_unit_id, tagger_unit_id: other_unit_id, how:),
    ])
  }
  let live_tag =
    Tagged(
      unit_id: creature_unit_id,
      tagger_unit_id: other_unit_id,
      how: fight_checks.Live,
    )
  let cleared =
    Tagged(unit_id: creature_unit_id, tagger_unit_id: 0, how: fight_checks.Live)
  let after_strike = fn(ms) { strike_at_ms + ms }
  let guard_unit_as_guard = Shown(..guard_shown(), unit_id: creature_unit_id)
  let grim_under_the_second_unit =
    Shown(..grim_shown(), unit_id: second_creature_unit_id)
  // Sitting list, check 14: "a creature a player struck first is tagged for other
  // players". The client sets a unit's tagger from a 0x093E or the tail of its 0x0262
  // (SetUnitTagger 0x14045bcd0), ignores a 0x093E for an unknown unit or for the player's
  // own unit (HandleWorldMessage, case 0x1403ed98f), and clears the tag when both ids are
  // 0 (schema.toml 0x093E). The check reads a tag another unit made, so a tag by the bot's
  // own unit is no case (the tool's choice). The list gives no time between the strike
  // and the tag; the 5 s, counted from the go the bot saw, is the tool's guess.
  assert_rows(StruckCreatureTagged, [
    #(
      "a live tag by another unit",
      tagged(fight_checks.Live),
      shown_at_ms + 1000,
      Pass,
      "Grim (unit 8193) was tagged by unit 16385: the server sent the tag live, and whether the nameplate shows grey is left to the person.",
    ),
    #(
      "a tag in the tail of Grim's 0x0262 that names another unit",
      tagged(fight_checks.OnArrival),
      shown_at_ms + 1000,
      Pass,
      "the server sent the tag on arrival",
    ),
    #(
      "a tag made by the bot's own unit",
      Scene(..unstruck, tags: [
        Tagged(
          unit_id: creature_unit_id,
          tagger_unit_id: bot_unit_id,
          how: fight_checks.Live,
        ),
      ]),
      shown_at_ms + 1000,
      NotSeen,
      "the bot read no strike on it by another unit",
    ),
    #(
      "a tag for the bot's own unit, which the client ignores",
      Scene(..unstruck, tags: [
        Tagged(
          unit_id: bot_unit_id,
          tagger_unit_id: other_unit_id,
          how: fight_checks.Live,
        ),
      ]),
      shown_at_ms + 1000,
      NotSeen,
      "the bot read no strike on it by another unit",
    ),
    #(
      "both ids 0 after a tag keeps the PASS",
      Scene(..unstruck, tags: [live_tag, cleared]),
      shown_at_ms + 1000,
      Pass,
      "was tagged by unit 16385",
    ),
    #(
      "both ids 0 alone",
      Scene(..unstruck, tags: [cleared]),
      shown_at_ms + 1000,
      NotSeen,
      "the bot read no strike on it by another unit",
    ),
    #(
      "a strike by another unit and 4.9 s with no tag",
      struck,
      after_strike(check_14_window_ms - 100),
      NotSeen,
      "Grim (unit 8193) was struck by unit 16385 with Spell4 2764 4 s before this report, of the 5 s the check waits for a tag.",
    ),
    #(
      "a strike by another unit and 5 s with no tag",
      struck,
      after_strike(check_14_window_ms),
      Fail,
      "was struck by unit 16385 with Spell4 2764 5 s before this report and no tag arrived",
    ),
    #(
      "a FAIL names the strikes the server does not tag: a kill, a deflected or refused one, one told after its striker died or by a unit that does not see Grim, and one made while Grim walks home",
      struck,
      after_strike(check_14_window_ms),
      Fail,
      "the server tags nobody for a first strike that kills Grim (a gap of the server) or for one that is deflected, refused, told after its striker died, told by a unit that does not see Grim, or made while it walks home, so a FAIL after one of those is judged by eye.",
    ),
    #(
      "a tag at 4.9 s after a strike",
      Scene(..struck, tags: [live_tag]),
      after_strike(check_14_window_ms - 100),
      Pass,
      "was tagged by unit 16385",
    ),
    #(
      "a tag at 6 s after a strike",
      Scene(..struck, tags: [live_tag]),
      after_strike(6000),
      Pass,
      "was tagged by unit 16385",
    ),
    #(
      "a strike by the bot's own unit",
      Scene(..unstruck, casts: strikes_grim(caster_unit_id: bot_unit_id)),
      after_strike(check_14_window_ms),
      NotSeen,
      "the bot read no strike on it by another unit",
    ),
    #(
      "a strike by a unit the book holds as another creature",
      Scene(
        ..unstruck,
        shown: [grim_shown(), guard_shown()],
        casts: strikes_grim(caster_unit_id: second_creature_unit_id),
      ),
      after_strike(check_14_window_ms),
      NotSeen,
      "the bot read no strike on it by another unit",
    ),
    #(
      "a go with no row on Grim",
      Scene(..unstruck, casts: [
        cast_started(cast_id: 1, caster_unit_id: other_unit_id),
        cast_went_on(cast_id: 1, unit_id: bot_unit_id),
      ]),
      after_strike(check_14_window_ms),
      NotSeen,
      "the bot read no strike on it by another unit",
    ),
    #(
      "a go of a cast the tracker never took the start of",
      Scene(..unstruck, casts: [
        cast_went_on(cast_id: 9, unit_id: creature_unit_id),
      ]),
      after_strike(check_14_window_ms),
      NotSeen,
      "the bot read no strike on it by another unit",
    ),
    #(
      "a tag naming a unit the book holds as another creature",
      Scene(..unstruck, shown: [grim_shown(), guard_shown()], tags: [
        Tagged(
          unit_id: second_creature_unit_id,
          tagger_unit_id: other_unit_id,
          how: fight_checks.Live,
        ),
      ]),
      shown_at_ms + 1000,
      NotSeen,
      "the bot read no strike on it by another unit",
    ),
    #(
      "a 0x0262 of another creature under the unit id a tag names",
      Scene(..tagged(fight_checks.OnArrival), shown: [
        guard_unit_as_guard,
        grim_under_the_second_unit,
      ]),
      shown_at_ms + 1000,
      NotSeen,
      "the bot read no strike on it by another unit",
    ),
    #(
      "Grim's unit gone from the book with no tag",
      Scene(..struck, gone: [creature_unit_id]),
      after_strike(check_14_window_ms),
      NotSeen,
      "but the book does not hold unit 8193 as Grim at this report, so no tag was judged.",
    ),
    #(
      "Grim's unit held as another creature with no tag",
      Scene(..struck, gone: [creature_unit_id], shown_after: [
        guard_unit_as_guard,
      ]),
      after_strike(check_14_window_ms),
      NotSeen,
      "but the book does not hold unit 8193 as Grim at this report, so no tag was judged.",
    ),
    #(
      "a bot that walks, with a live tag by another unit",
      Scene(..tagged(fight_checks.Live), standing: False),
      shown_at_ms + 1000,
      Pass,
      "was tagged by unit 16385",
    ),
    #(
      "an Exile bot, with a live tag by another unit",
      Scene(..tagged(fight_checks.Live), bot_faction: exile),
      shown_at_ms + 1000,
      Pass,
      "was tagged by unit 16385",
    ),
    #(
      "Grim shown 5 s with no strike",
      unstruck,
      shown_at_ms + check_14_window_ms,
      NotSeen,
      "Grim (Creature2 36754) was first shown 5 s before this report, and the bot read no strike on it by another unit.",
    ),
    #(
      "a fight state alone",
      Scene(..unstruck, fights: [
        InCombat(unit_id: creature_unit_id, in_combat: True),
      ]),
      shown_at_ms + check_14_window_ms,
      NotSeen,
      "the bot read no strike on it by another unit",
    ),
    #(
      "Creature2 36754 not shown",
      nothing_told(),
      shown_at_ms + 1_000_000,
      NotSeen,
      "Grim (Creature2 36754) was not in sight.",
    ),
  ])
  // A tag told after the verdict was read as FAIL turns it to PASS: a tag is read
  // whenever it comes, and the clock only closes the wait.
  let #(state, creatures) = rule_after(scene: struck)
  assert fight_checks.verdict(
      state:,
      creatures:,
      now_ms: after_strike(check_14_window_ms),
      check: StruckCreatureTagged,
    )
    == Fail
    as "a strike with no tag in 5 s fails"
  let state =
    fight_checks.took_tag(
      state:,
      unit_id: creature_unit_id,
      tagger_unit_id: other_unit_id,
      how: fight_checks.Live,
      creatures:,
    )
  assert fight_checks.verdict(
      state:,
      creatures:,
      now_ms: after_strike(6000),
      check: StruckCreatureTagged,
    )
    == Pass
    as "a tag after a FAIL was read passes the check"
}
