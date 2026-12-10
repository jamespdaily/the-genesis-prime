//// What a sitting bot says of the trainer checks of the sitting list (the 26-check list, comment
//// 7537196600 on #1690: a trainer stands, and a click on it opens its window).
////
//// ```
//// level (0x0938), held tradeskills (0x0856) ─▶ took_level, took_held ─┐
//// creature book (the trainers shown) ─────────▶ next_step ─▶ Click ──┤  one bot, one faction,
////                                                          ─▶ Learn ──┼─▶ one trainer, one learn
//// 0x0860 for the learned tradeskill ──────────▶ took_update ─────────┤
//// the bot's clock ────────────────────────────▶ verdict, line ◀──────┘
//// ```
////
//// - **The wire has no reply to the click.** The server answers a trainer's 0x07EA (kind 43)
////   with nothing and holds the window on the unit; a learn (0x0857) is taken from that window
////   and answered with 0x0860, and a learn with no window is answered with nothing
////   (`genesis_prime/character/interaction`, `tradeskill_trainer.admits`). So the proof is
////   indirect: a click, then a learn of a tradeskill the trainer lists, then a 0x0860 for that
////   tradeskill. PASS says that the server held the window; the window the client draws is not
////   judged.
//// - **What the server needs for a click** is what the client would not send without: a
////   level of 10 or more (`0x140479560.trainer_kinds`), a creature that is not Hostile to the
////   player's faction, and reach (6.0 plus 3.0). The rule clicks only a trainer the bot
////   was shown that is not Hostile to its faction (`faction_level.hostile`), so an Exile bot
////   by a Dominion trainer says NOT SEEN, never FAIL: the client sends no click for it. The
////   bot's distance from the trainer is not measured, so a FAIL says that too.
//// - **The trainers are the eight of the sitting list** (`trainer_ids`); each row's faction
////   and trainer column come from the client's Creature2 table. A trainer lists the tradeskills
////   its column gives (`tradeskill_trainer.listed`).
//// - **The choice of spell is a marked guess:** the first tradeskill the clicked trainer lists
////   that the bot does not hold, in the table's order. A bot that holds the two tradeskills a
////   character may have is refused a plain learn (`tradeskill_book.learn`), so it says NOT SEEN
////   with that reason and sends no learn.
//// - **The wait for 0x0860 is a marked guess:** `reply_window_ms` after the learn is sent. A
////   0x0860 is read whenever it comes, so one after the FAIL turns it to PASS; one for another
////   tradeskill decides nothing.

import bots/sitting_bot/cast_checks.{type Verdict, Fail, NotSeen, Pass}
import bots/sitting_bot/creature_book
import genesis_prime/character/tradeskill/tradeskill_trainer
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/unit/faction_level
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// The Creature2 ids of the eight trainers the sitting list names: seven Dominion-friendly
/// (faction 170) and Molli (71172), Exile-friendly (faction 171).
pub const trainer_ids = [
  36_168, 36_447, 71_171, 36_167, 41_107, 41_115, 36_457, 71_172,
]

/// The level the client marks a trainer's unit from (`0x140479560.trainer_kinds`).
pub const trainer_level = 10

/// How long after the learn is sent the bot waits for a 0x0860, in milliseconds. A marked
/// guess: the check has no figure from the client or a recording.
pub const reply_window_ms = 5000

/// The most tradeskills a character holds active at once, past which a plain learn is
/// refused (`tradeskill_book.learn`).
const most_held = 2

/// One of the sitting list's trainers, as the client's tables hold it: its faction and the
/// Tradeskill ids its column lists.
pub type Trainer {
  Trainer(creature_id: Int, faction_id: Int, listed: List(Int))
}

/// The trainers, and the faction levels that say which of them a player may click.
pub type Rows {
  Rows(levels: faction_level.Levels, trainers: List(Trainer))
}

/// What the bot sends next.
pub type Step {
  /// A click (0x07EA, kind 43) on the unit the book holds as this trainer.
  Click(unit_id: Int, creature_id: Int)
  /// A learn (0x0857) of a tradeskill, no tradeskill to drop.
  Learn(tradeskill_id: Int)
}

/// What the rule has read and sent.
pub opaque type State {
  State(
    rows: Rows,
    own_faction_id: Int,
    level: Option(Int),
    held: List(Int),
    progress: Progress,
  )
}

type Progress {
  Nothing
  Clicked(unit_id: Int, creature_id: Int)
  Learned(creature_id: Int, tradeskill_id: Int, sent_ms: Int, replied: Bool)
}

/// The eight trainers' rows from the client's tables, or the Creature2 id of the first the
/// tables lack.
pub fn rows_of(tables tables: table_store.Tables) -> Result(Rows, Int) {
  use trainers <- result.map(
    list.try_map(trainer_ids, fn(creature_id) {
      creature2.get(tables, Creature2Id(creature_id))
      |> result.replace_error(creature_id)
      |> result.map(fn(row) {
        Trainer(
          creature_id:,
          faction_id: row.faction_id,
          listed: tradeskill_trainer.listed(
            tables:,
            trainer_column: row.trade_skill_id_trainer,
          )
            |> list.map(fn(tradeskill_id) { tradeskill_id.value }),
        )
      })
    }),
  )
  Rows(levels: faction_level.build(tables:), trainers:)
}

/// A rule that has read and sent nothing, for a bot of this faction.
pub fn new(rows rows: Rows, own_faction_id own_faction_id: Int) -> State {
  State(rows:, own_faction_id:, level: None, held: [], progress: Nothing)
}

/// The state after the bot's level is told (0x0938, stat 10).
pub fn took_level(state state: State, level level: Int) -> State {
  State(..state, level: Some(level))
}

/// The state after the tradeskills the bot holds active are told (0x0856).
pub fn took_held(state state: State, held held: List(Int)) -> State {
  State(..state, held:)
}

/// What to send next, from the creatures in sight: nothing until the bot is of level 10, and
/// then a click on a trainer the book holds that is not Hostile to the bot's faction and
/// teaches a tradeskill the bot lacks, then a learn of the first such tradeskill. Nothing again
/// once the learn is sent.
pub fn next_step(
  state state: State,
  creatures creatures: creature_book.Book,
) -> Option(Step) {
  case state.progress {
    Learned(..) -> None
    Clicked(creature_id:, ..) ->
      trainer_of(state:, creature_id:)
      |> result.try(first_to_learn(state:, trainer: _))
      |> option.from_result
      |> option.map(Learn)
    Nothing -> {
      use <- bool.guard(!old_enough(state), None)
      list.find_map(state.rows.trainers, fn(trainer) {
        use <- bool.guard(is_hostile(state:, trainer:), Error(Nil))
        use _ <- result.try(first_to_learn(state:, trainer:))
        creature_book.unit_of(book: creatures, creature_id: trainer.creature_id)
        |> result.map(fn(unit_id) {
          Click(unit_id:, creature_id: trainer.creature_id)
        })
      })
      |> option.from_result
    }
  }
}

/// The state after a step is sent at `at_ms` on the bot's clock.
pub fn sent(state state: State, step step: Step, at_ms at_ms: Int) -> State {
  case step, state.progress {
    Click(unit_id:, creature_id:), Nothing ->
      State(..state, progress: Clicked(unit_id:, creature_id:))
    Learn(tradeskill_id:), Clicked(creature_id:, ..) ->
      State(
        ..state,
        progress: Learned(
          creature_id:,
          tradeskill_id:,
          sent_ms: at_ms,
          replied: False,
        ),
      )
    Click(..), Clicked(..) | Click(..), Learned(..) -> state
    Learn(..), Nothing | Learn(..), Learned(..) -> state
  }
}

/// The state after a 0x0860 for a tradeskill is read: a reply to the learn when it names the
/// tradeskill the learn named, the first of them kept and a later one changing nothing.
pub fn took_update(
  state state: State,
  tradeskill_id tradeskill_id: Int,
) -> State {
  case state.progress {
    Learned(tradeskill_id: learned, ..) as progress
      if learned == tradeskill_id
    -> State(..state, progress: Learned(..progress, replied: True))
    Nothing | Clicked(..) | Learned(..) -> state
  }
}

/// Whether the reply to the learn has been read.
pub fn replied(state state: State) -> Bool {
  case state.progress {
    Learned(replied:, ..) -> replied
    Nothing | Clicked(..) -> False
  }
}

/// What the check says at `now_ms` on the bot's clock: PASS once the reply is read, FAIL when
/// none came `reply_window_ms` after the learn was sent, else NOT SEEN.
pub fn verdict(state state: State, now_ms now_ms: Int) -> Verdict {
  case state.progress {
    Learned(replied: True, ..) -> Pass
    Learned(sent_ms:, replied: False, ..) ->
      case now_ms - sent_ms >= reply_window_ms {
        True -> Fail
        False -> NotSeen
      }
    Nothing | Clicked(..) -> NotSeen
  }
}

/// The line a person at the sitting reads: the verdict and what it rests on, or for NOT SEEN
/// the reason no case was judged.
pub fn line(
  state state: State,
  creatures creatures: creature_book.Book,
  now_ms now_ms: Int,
) -> String {
  let verdict = verdict(state:, now_ms:)
  "trainer click: "
  <> cast_checks.word(verdict:)
  <> ". "
  <> case state.progress, verdict {
    Learned(creature_id:, tradeskill_id:, replied: True, ..), _ ->
      "the bot clicked Creature2 "
      <> int.to_string(creature_id)
      <> ", sent a learn of tradeskill "
      <> int.to_string(tradeskill_id)
      <> " and read 0x0860 for it, so the server held the trainer's window; the window the client draws is not judged"
    Learned(creature_id:, tradeskill_id:, ..), Fail ->
      "the bot clicked Creature2 "
      <> int.to_string(creature_id)
      <> ", sent a learn of tradeskill "
      <> int.to_string(tradeskill_id)
      <> " and read no 0x0860 for it in "
      <> int.to_string(reply_window_ms)
      <> " ms, so the server did not hold the window (the bot's distance from the trainer is not measured: beyond 9 units the server holds none)"
    Learned(tradeskill_id:, ..), _ ->
      "the learn of tradeskill "
      <> int.to_string(tradeskill_id)
      <> " was sent and no 0x0860 for it has been read yet"
    Clicked(creature_id:, ..), _ ->
      "the bot clicked Creature2 "
      <> int.to_string(creature_id)
      <> " and has not sent a learn yet"
    Nothing, _ -> unseen_reason(state:, creatures:)
  }
}

/// Why a bot that sent nothing judged nothing.
fn unseen_reason(
  state state: State,
  creatures creatures: creature_book.Book,
) -> String {
  let shown =
    list.filter(state.rows.trainers, fn(trainer) {
      creature_book.first_sighting(
        book: creatures,
        creature_id: trainer.creature_id,
      )
      |> result.is_ok
    })
  let friendly =
    list.filter(shown, fn(trainer) { !is_hostile(state:, trainer:) })
  case state.level, shown, friendly {
    None, _, _ -> "the bot's level was not told (0x0938), so no click was sent"
    Some(level), _, _ if level < trainer_level ->
      "the bot is level "
      <> int.to_string(level)
      <> ", below "
      <> int.to_string(trainer_level)
      <> ", and the client marks no trainer for a click below it, so none was sent"
    Some(_), [], _ ->
      "the bot was not shown any of the trainers "
      <> ids_text(state.rows.trainers)
    Some(_), _, [] ->
      "every trainer the bot was shown ("
      <> ids_text(shown)
      <> ") is Hostile to its faction "
      <> int.to_string(state.own_faction_id)
      <> ", and the client sends no click for one"
    Some(_), _, _ ->
      case list.any(friendly, fn(trainer) { is_teaching(state:, trainer:) }) {
        True ->
          "a trainer the bot was shown ("
          <> ids_text(friendly)
          <> ") has not been clicked yet"
        False ->
          "the bot holds "
          <> int.to_string(list.length(state.held))
          <> " tradeskills and the trainers it was shown teach none it lacks, or it holds "
          <> int.to_string(most_held)
          <> " and a plain learn is refused, so none was sent"
      }
  }
}

fn ids_text(trainers: List(Trainer)) -> String {
  list.map(trainers, fn(trainer) { int.to_string(trainer.creature_id) })
  |> string.join(", ")
}

fn old_enough(state: State) -> Bool {
  case state.level {
    Some(level) -> level >= trainer_level
    None -> False
  }
}

fn is_hostile(state state: State, trainer trainer: Trainer) -> Bool {
  faction_level.hostile(
    levels: state.rows.levels,
    from: state.own_faction_id,
    to: trainer.faction_id,
  )
}

fn trainer_of(
  state state: State,
  creature_id creature_id: Int,
) -> Result(Trainer, Nil) {
  list.find(state.rows.trainers, fn(trainer) {
    trainer.creature_id == creature_id
  })
}

fn is_teaching(state state: State, trainer trainer: Trainer) -> Bool {
  result.is_ok(first_to_learn(state:, trainer:))
}

/// The first tradeskill the trainer lists that the bot does not hold, when the bot holds fewer
/// than the most a character may (a marked guess: see the module's notes).
fn first_to_learn(
  state state: State,
  trainer trainer: Trainer,
) -> Result(Int, Nil) {
  use <- bool.guard(list.length(state.held) >= most_held, Error(Nil))
  list.find(trainer.listed, fn(tradeskill_id) {
    !list.contains(state.held, tradeskill_id)
  })
}
