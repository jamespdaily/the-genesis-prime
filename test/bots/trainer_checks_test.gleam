//// What the sitting bot's rule for the trainer check (`bots/sitting_bot/trainer_checks`) says of a
//// click on a tradeskill trainer, a learn and the 0x0860 that answers it. The wire has no reply to
//// the click: the server holds the trainer's window and answers a learn from it
//// (`genesis_prime/character/interaction`, `tradeskill_trainer.admits`), so the rule judges click,
//// then learn, then 0x0860. Expected values come from that rule, from the client's Creature2,
//// Tradeskill and Faction2Relationship rows in the fixture, and each test names the one it uses.
//// The wait for the 0x0860 (5 s) and the choice of spell (the first the trainer lists that the server's learn rule lets the bot learn) are this tooling's marked guesses, and the sentences are its own wording.

import bots/sitting_bot/cast_checks.{Fail, NotSeen, Pass}
import bots/sitting_bot/creature_book
import bots/sitting_bot/trainer_checks.{Click, Learn}
import genesis_prime/character/interaction
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/platform/store/store
import gleam/list
import gleam/option.{Some}
import gleam/string
import support/fixture_tables
import support/sitting_trainer_support
import support/trainer_support
import tools/owned_test

/// A player's faction ids: Dominion and Exile.
const dominion = 166

const exile = 167

/// The bot's own unit.
const bot_unit = 1

/// The time on the bot's clock at which the trainer is shown, the click and the learn are sent.
const shown_at_ms = 1000

const click_at_ms = 2000

const learn_at_ms = 3000

/// A book that holds each creature as a unit and has sighted it at `shown_at_ms`.
fn shown(trainers: List(#(Int, Int))) -> creature_book.Book {
  list.fold(trainers, creature_book.new(), fn(book, trainer) {
    let #(book, _) =
      creature_book.shown(book:, unit_id: trainer.0, creature_id: trainer.1)
    creature_book.sighted(book:, creature_id: trainer.1, at_ms: shown_at_ms)
  })
}

/// A bot of this faction at level 10, the level the client marks a trainer from.
fn bot_of(faction_id faction_id: Int) -> trainer_checks.State {
  trainer_checks.new(
    rows: sitting_trainer_support.rows(),
    own_unit_id: bot_unit,
    own_faction_id: faction_id,
    level: Some(interaction.trainer_level),
  )
}

/// A Dominion bot that has clicked Trixion and sent the learn the rule chose, as it would,
/// and the tradeskill it chose.
fn learning() -> #(trainer_checks.State, Int) {
  let creatures = shown([#(trainer_support.unit, trainer_support.trixion)])
  let state = bot_of(faction_id: dominion)
  let assert Some(Click(unit_id:, creature_id:) as click) =
    trainer_checks.next_step(state:, creatures:)
    as "a Dominion bot at level 10 clicks Trixion"
  assert unit_id == trainer_support.unit
    && creature_id == trainer_support.trixion
  let state = trainer_checks.sent(state:, step: click, at_ms: click_at_ms)
  let assert Some(Learn(tradeskill_id:, ..) as learn) =
    trainer_checks.next_step(state:, creatures:)
    as "after the click the bot learns"
  #(trainer_checks.sent(state:, step: learn, at_ms: learn_at_ms), tradeskill_id)
}

// ---- no click sent ----

/// A bot that sent no click judged no case: it says NOT SEEN, with the reason, whether or not
/// the trainer was shown, and never PASS or FAIL.
pub fn a_trainer_check_with_no_click_sent_says_not_seen_test() -> Nil {
  use <- owned_test.run(5000)
  let nothing_shown = shown([])
  let state = bot_of(faction_id: dominion)
  assert trainer_checks.verdict(state:, now_ms: 1_000_000_000) == NotSeen
    as "a bot that was shown no trainer"
  assert string.contains(
    trainer_checks.line(state:, creatures: nothing_shown, now_ms: 1_000_000_000),
    "trainer click: NOT SEEN. the bot was not shown any of the trainers",
  )
    as "the line says no trainer was shown"
  // Trixion is shown and the bot is of level 10, but no step was sent: the check judged nothing.
  let creatures = shown([#(trainer_support.unit, trainer_support.trixion)])
  assert string.contains(
    trainer_checks.line(state:, creatures:, now_ms: 1_000_000_000),
    "has not been clicked yet",
  )
    as "the line says the trainer was not clicked"
  // A click with no learn after it judged nothing either.
  let assert Some(click) = trainer_checks.next_step(state:, creatures:)
  let clicked = trainer_checks.sent(state:, step: click, at_ms: click_at_ms)
  assert trainer_checks.verdict(state: clicked, now_ms: 1_000_000_000)
    == NotSeen
    as "a click with no learn"
}

// ---- the learn is answered ----

/// Click, then learn of a tradeskill the trainer lists, then 0x0860 for that tradeskill: the
/// server held the window, so PASS. Creature2 36167 has the trainer column -1, which lists every
/// trainable tradeskill (`tradeskill_trainer.listed`), and the rule picks the first.
pub fn a_click_then_learn_then_a_reply_for_that_spell_passes_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, tradeskill_id) = learning()
  let assert [first, ..] = sitting_trainer_support.listed_by_every_trainer()
  assert tradeskill_id == first
    as "the choice is the first tradeskill the trainer lists that the bot lacks"
  assert trainer_checks.verdict(state:, now_ms: learn_at_ms + 1) == NotSeen
    as "before the reply the check waits"
  let state = trainer_checks.took_update(state:, tradeskill_id:)
  assert trainer_checks.replied(state:)
  assert trainer_checks.verdict(state:, now_ms: 1_000_000_000) == Pass
    as "a reply read stays a PASS however late the report is"
  assert string.contains(
    trainer_checks.line(
      state:,
      creatures: shown([#(trainer_support.unit, trainer_support.trixion)]),
      now_ms: learn_at_ms + 10,
    ),
    "trainer click: PASS.",
  )
}

/// A learn with no 0x0860 inside the window means the server took no learn: it held no window
/// (`tradeskill_trainer.admits` answers a learn with no window with nothing) or it refused the
/// learn (`tradeskill_book.learn` answers Refused with nothing): FAIL. The window
/// is a marked guess of 5 s.
pub fn a_click_then_learn_with_no_reply_in_the_window_fails_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, tradeskill_id) = learning()
  assert trainer_checks.verdict(
      state:,
      now_ms: learn_at_ms + trainer_checks.reply_window_ms - 1,
    )
    == NotSeen
    as "inside the window the check waits"
  assert trainer_checks.verdict(
      state:,
      now_ms: learn_at_ms + trainer_checks.reply_window_ms,
    )
    == Fail
    as "at the window's end the learn is unanswered"
  let line =
    trainer_checks.line(
      state:,
      creatures: shown([#(trainer_support.unit, trainer_support.trixion)]),
      now_ms: learn_at_ms + trainer_checks.reply_window_ms,
    )
  assert string.contains(line, "trainer click: FAIL.")
  assert string.contains(line, "distance from the trainer is not measured")
    as "the line says the distance was not measured"
  assert string.contains(line, "or it refused the learn")
    as "the line says a refused learn is answered with no 0x0860 as well"
  // A reply after the FAIL is read whenever it comes: it turns the check to PASS.
  let state = trainer_checks.took_update(state:, tradeskill_id:)
  assert trainer_checks.verdict(
      state:,
      now_ms: learn_at_ms + 10 * trainer_checks.reply_window_ms,
    )
    == Pass
}

/// A 0x0860 for a tradeskill other than the one the learn named is not the learn's reply: it
/// does not pass the check, inside the window or after it.
pub fn a_reply_for_another_spell_does_not_pass_the_check_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, tradeskill_id) = learning()
  let assert Ok(other) =
    sitting_trainer_support.listed_by_every_trainer()
    |> list.find(fn(listed) { listed != tradeskill_id })
    as "the trainer lists more than one tradeskill"
  let state = trainer_checks.took_update(state:, tradeskill_id: other)
  assert !trainer_checks.replied(state:)
  assert trainer_checks.verdict(state:, now_ms: learn_at_ms + 1) == NotSeen
    as "inside the window the other tradeskill's reply decides nothing"
  assert trainer_checks.verdict(
      state:,
      now_ms: learn_at_ms + trainer_checks.reply_window_ms,
    )
    == Fail
    as "after the window the learn is unanswered"
}

// ---- a trainer of the other faction ----

/// The eight trainers of the sitting list, and which player factions the client sends a click
/// for: Creature2 rows 36168, 36447, 71171, 36167, 41107, 41115 and 36457 have factionId 170,
/// which Faction2Relationship 686 makes Hostile to an Exile (770 makes it Friendly to a
/// Dominion player), and Molli (71172) has 171, which 685 makes Hostile to a Dominion player.
/// The server refuses a click on a Hostile creature, and the client sends none, so a bot of
/// the other faction says NOT SEEN and sends nothing.
pub fn an_exile_bot_at_a_dominion_trainer_says_not_seen_not_fail_test() -> Nil {
  use <- owned_test.run(5000)
  let trainers = [
    #(36_168, 170, True),
    #(36_447, 170, True),
    #(71_171, 170, True),
    #(36_167, 170, True),
    #(41_107, 170, True),
    #(41_115, 170, True),
    #(36_457, 170, True),
    #(sitting_trainer_support.molli, 171, False),
  ]
  assert list.map(trainers, fn(trainer) { trainer.0 })
    == trainer_checks.trainer_ids
    as "the table is the eight trainers of the sitting list"
  list.each(trainers, fn(trainer) {
    let #(creature_id, faction_id, dominion_may_click) = trainer
    let assert Ok(row) =
      creature2.get(fixture_tables.shared(), Creature2Id(creature_id))
      as "the fixture holds the trainer's row"
    assert row.faction_id == faction_id
      as "the trainer's row has the faction the sitting list gives it"
    let creatures = shown([#(trainer_support.unit, creature_id)])
    list.each(
      [#(dominion, dominion_may_click), #(exile, !dominion_may_click)],
      fn(player) {
        let #(player_faction, may_click) = player
        let state = bot_of(faction_id: player_faction)
        case may_click {
          True -> {
            let assert Some(Click(unit_id:, creature_id: clicked)) =
              trainer_checks.next_step(state:, creatures:)
              as "a bot of a faction the trainer is not Hostile to clicks it"
            assert unit_id == trainer_support.unit && clicked == creature_id
          }
          False -> {
            assert trainer_checks.next_step(state:, creatures:) == option.None
              as "a bot of a faction the trainer is Hostile to sends no click"
            assert trainer_checks.verdict(state:, now_ms: 1_000_000_000)
              == NotSeen
              as "and says NOT SEEN, not FAIL"
            assert string.contains(
              trainer_checks.line(state:, creatures:, now_ms: 1_000_000_000),
              "is Hostile to its faction",
            )
              as "the line says why"
          }
        }
      },
    )
  })
}

// ---- the choice of tradeskill is the server's learn rule ----

/// The server counts only the tradeskills a trainer teaches (`tradeskill_book.learn`): a hobby
/// the bot holds (Cooking, Tradeskill 2, flags 9) is no part of the count, so a bot holding
/// Cooking and one trade still learns a second, and the rule picks the first the trainer lists
/// that it lacks.
pub fn a_hobby_and_one_trade_held_still_learns_a_second_test() -> Nil {
  use <- owned_test.run(5000)
  let cooking = 2
  let assert [first, second, ..] =
    sitting_trainer_support.listed_by_every_trainer()
    as "a trainer of column -1 lists at least two tradeskills"
  let creatures = shown([#(trainer_support.unit, trainer_support.trixion)])
  let state =
    bot_of(faction_id: dominion)
    |> trainer_checks.took_held(held: [
      store.HeldTradeskill(tradeskill_id: cooking, experience: 0, active: True),
      store.HeldTradeskill(tradeskill_id: first, experience: 0, active: True),
    ])
  let assert Some(Click(..) as click) =
    trainer_checks.next_step(state:, creatures:)
    as "a bot holding a hobby and one trade clicks the trainer"
  let state = trainer_checks.sent(state:, step: click, at_ms: click_at_ms)
  assert trainer_checks.next_step(state:, creatures:)
    == Some(Learn(tradeskill_id: second, replaced_id: 0))
    as "and learns the first listed tradeskill it does not hold"
}

/// A bot that holds two trades the trainer teaches is at the most the server's learn rule
/// allows, so a learn with no drop is refused. The trainer window sends a swap there, and the
/// server takes one (`tradeskill_book.learn` with `replaced_id` an active taught entry), so the
/// bot clicks, then learns the first tradeskill it lacks and names a trade it holds to drop. A
/// bot that holds one trade names none.
pub fn a_bot_at_the_most_tradeskills_learns_by_a_swap_test() -> Nil {
  use <- owned_test.run(5000)
  let assert [first, second, third, ..] =
    sitting_trainer_support.listed_by_every_trainer()
    as "a trainer of column -1 lists at least three tradeskills"
  let creatures = shown([#(trainer_support.unit, trainer_support.trixion)])
  let held = fn(tradeskill_ids) {
    list.map(tradeskill_ids, fn(tradeskill_id) {
      store.HeldTradeskill(tradeskill_id:, experience: 0, active: True)
    })
  }
  let state =
    bot_of(faction_id: dominion)
    |> trainer_checks.took_held(held: held([first, second]))
  let assert Some(Click(..) as click) =
    trainer_checks.next_step(state:, creatures:)
    as "a bot at the most clicks the trainer, it is not refused for being there"
  let state = trainer_checks.sent(state:, step: click, at_ms: click_at_ms)
  assert trainer_checks.next_step(state:, creatures:)
    == Some(Learn(tradeskill_id: third, replaced_id: first))
    as "and learns the first tradeskill it lacks, dropping a trade it holds"
  let one =
    bot_of(faction_id: dominion)
    |> trainer_checks.took_held(held: held([first]))
  let assert Some(Click(..) as click) =
    trainer_checks.next_step(state: one, creatures:)
  let one = trainer_checks.sent(state: one, step: click, at_ms: click_at_ms)
  assert trainer_checks.next_step(state: one, creatures:)
    == Some(Learn(tradeskill_id: second, replaced_id: 0))
    as "a bot below the most names none to drop"
}

/// A bot that holds every tradeskill the trainer lists has none to learn: it sends no click and
/// says so.
pub fn a_bot_that_holds_every_listed_tradeskill_says_not_seen_with_that_reason_test() -> Nil {
  use <- owned_test.run(5000)
  let creatures = shown([#(trainer_support.unit, trainer_support.trixion)])
  let state =
    bot_of(faction_id: dominion)
    |> trainer_checks.took_held(
      held: list.map(
        sitting_trainer_support.listed_by_every_trainer(),
        fn(tradeskill_id) {
          store.HeldTradeskill(tradeskill_id:, experience: 0, active: True)
        },
      ),
    )
  assert trainer_checks.next_step(state:, creatures:) == option.None
    as "a bot that holds what the trainer lists sends no click"
  let line = trainer_checks.line(state:, creatures:, now_ms: 1_000_000_000)
  assert string.starts_with(line, "trainer click: NOT SEEN.")
  assert string.contains(line, "holds every tradeskill")
    as "the line says the bot holds them"
}

// ---- the level the rule starts from ----

/// The bot's level is told at entry in its own 0x0262, which the rule is given at the start; a
/// 0x0938 of its own unit changes it on a rise and one of another unit does not.
pub fn the_level_the_rule_starts_from_gates_the_click_and_a_rise_lifts_it_test() -> Nil {
  use <- owned_test.run(5000)
  let creatures = shown([#(trainer_support.unit, trainer_support.trixion)])
  let bot = fn(level) {
    trainer_checks.new(
      rows: sitting_trainer_support.rows(),
      own_unit_id: bot_unit,
      own_faction_id: dominion,
      level:,
    )
  }
  let below = bot(Some(interaction.trainer_level - 1))
  assert trainer_checks.next_step(state: below, creatures:) == option.None
    as "a bot told level 9 at entry sends no click"
  assert string.contains(
    trainer_checks.line(state: below, creatures:, now_ms: 1_000_000_000),
    "level 9",
  )
    as "and says the level that held it back"
  let risen =
    trainer_checks.took_level(
      state: below,
      unit_id: bot_unit,
      level: interaction.trainer_level,
    )
  assert option.is_some(trainer_checks.next_step(state: risen, creatures:))
    as "a rise to level 10 lets it click"
  let other =
    trainer_checks.took_level(
      state: below,
      unit_id: bot_unit + 1,
      level: interaction.trainer_level,
    )
  assert trainer_checks.next_step(state: other, creatures:) == option.None
    as "another unit's level is not the bot's"
  let told = bot(Some(interaction.trainer_level))
  assert option.is_some(trainer_checks.next_step(state: told, creatures:))
    as "a bot told level 10 at entry clicks with no 0x0938"
  let unknown = bot(option.None)
  assert string.contains(
    trainer_checks.line(state: unknown, creatures:, now_ms: 1_000_000_000),
    "told neither in its own 0x0262",
  )
    as "a bot with no level says so"
}

/// A trainer the bot was shown and that has since left its picture is not "not clicked yet":
/// the line says it left.
pub fn a_trainer_that_has_left_is_reported_as_left_test() -> Nil {
  use <- owned_test.run(5000)
  let creatures =
    shown([#(trainer_support.unit, trainer_support.trixion)])
    |> creature_book.gone(unit_id: trainer_support.unit)
  let state = bot_of(faction_id: dominion)
  assert trainer_checks.next_step(state:, creatures:) == option.None
    as "a trainer that left is not clicked"
  let line = trainer_checks.line(state:, creatures:, now_ms: 1_000_000_000)
  assert string.contains(line, "has left its picture")
    as "the line says it left, not that it was not clicked yet"
}
