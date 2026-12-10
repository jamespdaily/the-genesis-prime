//// What a sitting bot says of the trainer checks of the sitting list (the 26-check list, comment
//// 7537196600 on #1690: a trainer stands, and a click on it opens its window).
////
//// ```
//// level (own 0x0262, then 0x0938), held (0x0856) ─▶ new, took_level, took_held ─┐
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
////   level of 10 or more (`0x140479560.trainer_kinds`), which the bot reads from the stat 10 of
////   its own 0x0262 at entry (`new`, as the server tells a level there and sends 0x0938 only on
////   a rise, which `took_level` keeps), a creature that is not Hostile to the
////   player's faction, and reach (6.0 plus 3.0). The rule clicks only a trainer the bot
////   was shown that is not Hostile to its faction (`faction_level.hostile`), so an Exile bot
////   by a Dominion trainer says NOT SEEN, never FAIL: the client sends no click for it. The
////   bot's distance from the trainer is not measured, so a FAIL says that too.
//// - **The trainers are the eight of the sitting list** (`trainer_ids`); each row's faction
////   and trainer column come from the client's Creature2 table. A trainer lists the tradeskills
////   its column gives (`tradeskill_trainer.listed`).
//// - **The choice of spell follows the server's learn rule:** the first tradeskill the clicked
////   trainer lists for which `tradeskill_book.learn` of the bot's held tradeskills (0x0856)
////   answers Learned, so a hobby or Runecrafting the bot holds is not counted against it, as
////   the server does not count it. At the most the trainer window sends a swap, and the server
////   takes one (`tradeskill_book.learn` with `replaced_id` an active taught entry), so the learn
////   then names the first held trade the rule lets it drop and the check never runs out on a
////   reused character. A bot holding every tradeskill that is listed says NOT SEEN with that
////   reason and sends no learn.
//// - **The wait for 0x0860 is a marked guess:** `reply_window_ms` after the learn is sent. A
////   0x0860 is read whenever it comes, so one after the FAIL turns it to PASS; one for another
////   tradeskill decides nothing. No 0x0860 follows a learn the server held no window for and
////   also one it refused (`tradeskill_book.learn` answers Refused), so a FAIL names both.

import bots/sitting_bot/cast_checks.{type Verdict, Fail, NotSeen, Pass}
import bots/sitting_bot/creature_book
import genesis_prime/character/interaction
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/tradeskill/tradeskill_trainer
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store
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

/// How long after the learn is sent the bot waits for a 0x0860, in milliseconds. A marked
/// guess: the check has no figure from the client or a recording.
pub const reply_window_ms = 5000

/// One of the sitting list's trainers, as the client's tables hold it: its faction and the
/// Tradeskill ids its column lists.
pub type Trainer {
  Trainer(creature_id: Int, faction_id: Int, listed: List(Int))
}

/// The trainers, the faction levels that say which of them a player may click and the tables
/// the server's learn rule reads.
pub type Rows {
  Rows(
    tables: table_store.Tables,
    levels: faction_level.Levels,
    trainers: List(Trainer),
  )
}

/// What the bot sends next.
pub type Step {
  /// A click (0x07EA, kind 43) on the unit the book holds as this trainer.
  Click(unit_id: Int, creature_id: Int)
  /// A learn (0x0857) of a tradeskill, naming `replaced_id` to drop (0 for none, below the most).
  Learn(tradeskill_id: Int, replaced_id: Int)
}

/// What the rule has read and sent.
pub opaque type State {
  State(
    tables: table_store.Tables,
    own_unit_id: Int,
    own_faction_id: Int,
    friendly: List(Trainer),
    hostile: List(Trainer),
    level: Option(Int),
    held: List(store.HeldTradeskill),
    progress: Progress,
  )
}

type Progress {
  Nothing
  Clicked(creature_id: Int)
  Learned(creature_id: Int, tradeskill_id: Int, sent_ms: Int, replied: Bool)
}

/// Why the bot has no trainer to click.
pub type Reason {
  LevelNotTold
  BelowLevel(level: Int)
  NoneShown
  /// Every trainer the bot was shown is Hostile to its faction.
  AllShownHostile(shown: List(Trainer))
  /// The trainers the bot was shown list nothing the server's learn rule lets it learn, with a
  /// swap at the most: it holds what they list.
  HoldsEveryListed(shown: List(Trainer))
  /// The bot was shown trainers it could learn from, and none is in its picture now.
  ShownAndLeft(shown: List(Trainer))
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
  Rows(tables:, levels: faction_level.build(tables:), trainers:)
}

/// A rule that has read and sent nothing, for the bot of this unit and faction, at `level`:
/// the stat 10 of the bot's own 0x0262, or none if that holds none. The trainers
/// are split once into those the bot's faction may click and those Hostile to it.
pub fn new(
  rows rows: Rows,
  own_unit_id own_unit_id: Int,
  own_faction_id own_faction_id: Int,
  level level: Option(Int),
) -> State {
  let #(hostile, friendly) =
    list.partition(rows.trainers, fn(trainer) {
      faction_level.hostile(
        levels: rows.levels,
        from: own_faction_id,
        to: trainer.faction_id,
      )
    })
  State(
    tables: rows.tables,
    own_unit_id:,
    own_faction_id:,
    friendly:,
    hostile:,
    level:,
    held: [],
    progress: Nothing,
  )
}

/// The state after a level is told (0x0938, stat 10, which the server sends on a rise) of a
/// unit: the bot's own is kept, any other is not the bot's.
pub fn took_level(
  state state: State,
  unit_id unit_id: Int,
  level level: Int,
) -> State {
  use <- bool.guard(unit_id != state.own_unit_id, state)
  State(..state, level: Some(level))
}

/// The state after the tradeskills the bot holds are told (0x0856), active or not.
pub fn took_held(
  state state: State,
  held held: List(store.HeldTradeskill),
) -> State {
  State(..state, held:)
}

/// The trainer to click and the unit the book holds it as: the first trainer, in the table's
/// order, the bot was shown and is in its picture, that is not Hostile to the bot's faction
/// and lists a tradeskill the server's learn rule lets the bot learn; or why there is none.
/// The bot must be level 10 or more first (`interaction.trainer_level`).
pub fn candidate(
  state state: State,
  creatures creatures: creature_book.Book,
) -> Result(#(Trainer, Int), Reason) {
  use level <- result.try(option.to_result(state.level, LevelNotTold))
  use <- bool.guard(
    level < interaction.trainer_level,
    Error(BelowLevel(level:)),
  )
  let friendly = list.filter(state.friendly, is_shown(creatures:, trainer: _))
  let hostile = list.filter(state.hostile, is_shown(creatures:, trainer: _))
  use <- bool.guard(friendly == [] && hostile == [], Error(NoneShown))
  use <- bool.guard(friendly == [], Error(AllShownHostile(shown: hostile)))
  let teaching =
    list.filter(friendly, fn(trainer) {
      result.is_ok(learn_of(state:, trainer:))
    })
  use <- bool.guard(teaching == [], Error(HoldsEveryListed(shown: friendly)))
  list.find_map(teaching, fn(trainer) {
    creature_book.unit_of(book: creatures, creature_id: trainer.creature_id)
    |> result.map(fn(unit_id) { #(trainer, unit_id) })
  })
  |> result.replace_error(ShownAndLeft(shown: teaching))
}

/// What to send next, from the creatures in sight: the click on the trainer `candidate`
/// gives, then a learn of the tradeskill the server's rule lets the bot learn from it, naming
/// a held trade to drop when it holds the most.
/// Nothing once the learn is sent.
pub fn next_step(
  state state: State,
  creatures creatures: creature_book.Book,
) -> Option(Step) {
  case state.progress {
    Learned(..) -> None
    Clicked(creature_id:) ->
      list.find(state.friendly, fn(trainer) {
        trainer.creature_id == creature_id
      })
      |> result.try(learn_of(state:, trainer: _))
      |> option.from_result
    Nothing ->
      candidate(state:, creatures:)
      |> result.map(fn(found) {
        let #(trainer, unit_id) = found
        Click(unit_id:, creature_id: trainer.creature_id)
      })
      |> option.from_result
  }
}

/// The state after a step is sent at `at_ms` on the bot's clock.
pub fn sent(state state: State, step step: Step, at_ms at_ms: Int) -> State {
  case step, state.progress {
    Click(creature_id:, ..), Nothing ->
      State(..state, progress: Clicked(creature_id:))
    Learn(tradeskill_id:, ..), Clicked(creature_id:) ->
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
      bool.guard(
        when: now_ms - sent_ms < reply_window_ms,
        return: NotSeen,
        otherwise: fn() { Fail },
      )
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
      <> " ms, so the server took no learn: it held no window (the bot's distance from the trainer is not measured: beyond 9 units the server holds none) or it refused the learn"
    Learned(tradeskill_id:, ..), _ ->
      "the learn of tradeskill "
      <> int.to_string(tradeskill_id)
      <> " was sent and no 0x0860 for it has been read yet"
    Clicked(creature_id:), _ ->
      "the bot clicked Creature2 "
      <> int.to_string(creature_id)
      <> " and has not sent a learn yet"
    Nothing, _ ->
      case candidate(state:, creatures:) {
        Ok(#(trainer, _)) ->
          "the trainer the bot was shown (Creature2 "
          <> int.to_string(trainer.creature_id)
          <> ") has not been clicked yet"
        Error(reason) -> reason_text(state:, reason:)
      }
  }
}

/// Why a bot that sent nothing judged nothing.
fn reason_text(state state: State, reason reason: Reason) -> String {
  case reason {
    LevelNotTold ->
      "the bot's level was told neither in its own 0x0262 at entry nor in a 0x0938, so no click was sent"
    BelowLevel(level:) ->
      "the bot is level "
      <> int.to_string(level)
      <> ", below "
      <> int.to_string(interaction.trainer_level)
      <> ", and the client marks no trainer for a click below it, so none was sent"
    NoneShown ->
      "the bot was not shown any of the trainers "
      <> string.join(list.map(trainer_ids, int.to_string), ", ")
    AllShownHostile(shown:) ->
      "every trainer the bot was shown ("
      <> ids_text(shown)
      <> ") is Hostile to its faction "
      <> int.to_string(state.own_faction_id)
      <> ", and the client sends no click for one"
    HoldsEveryListed(shown:) ->
      "the bot holds every tradeskill the trainers it was shown ("
      <> ids_text(shown)
      <> ") list that the server's learn rule would let it learn, even by a swap, so none was sent"
    ShownAndLeft(shown:) ->
      "a trainer the bot was shown ("
      <> ids_text(shown)
      <> ") has left its picture, so no click was sent"
  }
}

fn ids_text(trainers: List(Trainer)) -> String {
  list.map(trainers, fn(trainer) { int.to_string(trainer.creature_id) })
  |> string.join(", ")
}

fn is_shown(
  creatures creatures: creature_book.Book,
  trainer trainer: Trainer,
) -> Bool {
  creature_book.first_sighting(
    book: creatures,
    creature_id: trainer.creature_id,
  )
  |> result.is_ok
}

/// The first tradeskill the trainer lists for which the server's learn rule lets the bot learn,
/// with the tradeskill to drop (`dropped`).
fn learn_of(state state: State, trainer trainer: Trainer) -> Result(Step, Nil) {
  list.find_map(trainer.listed, fn(tradeskill_id) {
    dropped(state:, tradeskill_id:)
    |> result.map(fn(replaced_id) { Learn(tradeskill_id:, replaced_id:) })
  })
}

/// What a learn of the tradeskill names to drop, by the server's learn rule: 0 when it takes the
/// learn as it is, else the first active held tradeskill it takes as the one to swap out (at the
/// most), or none when no drop makes it learn.
fn dropped(
  state state: State,
  tradeskill_id tradeskill_id: Int,
) -> Result(Int, Nil) {
  let held_active =
    list.filter_map(state.held, fn(entry) {
      case entry.active {
        True -> Ok(entry.tradeskill_id)
        False -> Error(Nil)
      }
    })
  list.find([0, ..held_active], fn(replaced_id) {
    case learn(state:, tradeskill_id:, replaced_id:) {
      tradeskill_book.Learned(..) -> True
      tradeskill_book.AlreadyActive | tradeskill_book.Refused(..) -> False
    }
  })
}

fn learn(
  state state: State,
  tradeskill_id tradeskill_id: Int,
  replaced_id replaced_id: Int,
) -> tradeskill_book.Learn {
  tradeskill_book.learn(
    book: state.held,
    tables: state.tables,
    tradeskill_id:,
    replaced_id:,
  )
}
