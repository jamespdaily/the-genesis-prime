//// How the character's learn of a tradeskill is asked of the store and ends, by what the store or
//// the shell answers (`character_ask` `Tradeskilling`, `character_rule`). Expected values come
//// from these places.
//// - 0x0860 is written once for each entry a learn changes, in the order of the learn's changes:
////   the dropped entry first, then the learned one (a marked guess: the client handles each
////   frame alone, `0x1405e52f0`, so either order ends in the same list). It is the only message
////   after login that sets an entry's experience or active flag (`opcode.0x860`), so the client
////   holds only what a 0x0860 told it in this login, and an entry the store already held is told
////   again.
//// - The client sends one 0x0857 for each click and the link takes no client frame while an intent
////   is unsettled, so a learn's ask carries the intent's number and the intent settles with the
////   answer, in `Settled(seq, frames)`: the 0x0860 frames ride in it, and the next learn is
////   judged against the book this answer left (`link.intent_taken`, the ask of a move).
//// - An unanswered write may or may not have committed, so the book and the client are not told:
////   the connection ends with reason 8 and the next login loads the rows the table holds; a
////   stopping server ends the wait with no frame.
//// - The unit holds a copy of the tradeskill tiers (a gathering node's gate is read where the
////   press is judged, `tool_press`) and a copy of the recipe set (a recipe item is refused when
////   the caster's set holds the recipe): a step that changes either asks the unit for a new
////   copy. The quest accept reads the tiers from the character's book (`asker_of`).
//// - A learn adds the recipes the client learns for itself at the tradeskill's tier to the set
////   (`0x1405e52f0`: a 0x0860 that sets an entry's tier learns every recipe of the tradeskill
////   with flags bit 0 and a tier at most the new one), and tells the client no 0x085F for them.
////   TradeskillSchematic2 row 374 is tradeskill 17 tier 1 with flags 1.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{
  Answered, EndedBeforeAnswer, NoAnswerInTime, NotRunning, StoppedWaiting,
  Tradeskilling,
}
import genesis_prime/character/character_out.{
  type Out, Ask, Ends, Log, StopsWaiting, ToLink, ToUnit,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/chat/dev_command
import genesis_prime/character/experience
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest_log
import genesis_prime/character/world_entry
import genesis_prime/data/message/quest_objective_progress.{
  QuestObjectiveProgress,
}
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/schematic_learned.{SchematicLearned}
import genesis_prime/data/message/tradeskill_update
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogDebug, LogError, LogWarning}
import genesis_prime/platform/store/store.{
  type HeldTradeskill, BindSaved, ForBind, ForItems, ForMove, ForSchematics,
  ForTradeskills, ItemsNotSaved, ItemsSaved, PlaceSaved,
  TradeskillsAlreadyStored, TradeskillsNotHeld, TradeskillsRefused,
  TradeskillsSaved,
}
import genesis_prime/shared/player/after_save
import genesis_prime/shared/unit/copy
import genesis_prime/unit/message as unit_message
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/character_rule_driver_support as driver
import support/facts_support
import support/path_unlock_support
import support/quest_request_support
import support/quest_support
import support/tradeskill_learn_support as learning
import tools/owned_test

const seq = 7

const frame_0x860 = 0x0860

const exile = 167

fn by_id(book: List(HeldTradeskill)) -> List(HeldTradeskill) {
  list.sort(book, fn(a, b) { int.compare(a.tradeskill_id, b.tradeskill_id) })
}

/// The request and the kind of the ask a learn makes: the store is asked to save exactly the
/// entries `changes`, under the login's epoch.
fn asking_for(
  state state: State,
  rules rules: Rules,
  changes changes: List(HeldTradeskill),
  seq seq: Int,
) -> Out {
  Ask(
    request: store.Tradeskills(store.SaveTradeskills(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      changes:,
    )),
    kind: Tradeskilling(changes:, facts: facts_support.none(), seq: Some(seq)),
  )
}

/// The intents the outs settle, each with the 0x0860 frames it carries as (tradeskill id,
/// experience, active word).
fn settled(outs outs: List(Out)) -> List(#(Int, List(#(Int, Int, Int)))) {
  list.filter_map(outs, fn(out) {
    case out {
      ToLink(link_message.Settled(seq:, frames:)) -> Ok(#(seq, told(frames:)))
      _ -> Error(Nil)
    }
  })
}

fn told(frames frames: List(Frame)) -> List(#(Int, Int, Int)) {
  list.map(frames, fn(frame) {
    assert frame.message_id == frame_0x860
      as "a frame the learn writes is a 0x0860"
    let assert Ok(update) = tradeskill_update.decode(frame.body)
      as "the frame is a body the codec reads"
    #(update.entry.tradeskill_id, update.entry.experience, update.entry.active)
  })
}

/// The outs that are neither frames for the link nor the settling of the intent.
fn others(outs outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(out) {
    case out {
      ToLink(..) -> False
      _ -> True
    }
  })
}

type Row {
  Row(
    book: List(HeldTradeskill),
    learn_id: Int,
    replaced_id: Int,
    asked: List(HeldTradeskill),
    logged: List(Out),
    why: String,
  )
}

const at_max_text =
  "the learn of the tradeskill 17 is refused: the character holds the most tradeskills and named none to drop"

pub fn a_learn_asks_the_store_only_when_the_rule_allows_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  list.each(
    [
      Row(
        book: [],
        learn_id: 1,
        replaced_id: 0,
        asked: [learning.held_active(1, 0)],
        logged: [],
        why: "a learn on an empty book asks for the one entry {1, 0, active}",
      ),
      Row(
        book: [learning.held_active(12, 300), learning.held_active(13, 700)],
        learn_id: 1,
        replaced_id: 13,
        asked: [learning.held_inactive(13, 700), learning.held_active(1, 0)],
        logged: [],
        why: "a swap at two active asks for both entries, the dropped one first, with its experience",
      ),
      Row(
        book: [learning.held_active(12, 0), learning.held_active(13, 0)],
        learn_id: 17,
        replaced_id: 0,
        asked: [],
        logged: [Log(level: LogWarning, text: at_max_text)],
        why: "a third tradeskill is refused: no ask, a warning the first time",
      ),
      Row(
        book: [],
        learn_id: 99,
        replaced_id: 0,
        asked: [],
        logged: [
          Log(
            level: LogWarning,
            text: "the learn of the tradeskill 99 is refused: the Tradeskill table has no row for it",
          ),
        ],
        why: "an id with no row is refused: no ask, a warning of its own reason",
      ),
      Row(
        book: [learning.held_active(1, 0)],
        learn_id: 1,
        replaced_id: 0,
        asked: [],
        logged: [
          Log(
            level: LogDebug,
            text: "the learn of the tradeskill 1 changed nothing: the character holds it as an active entry",
          ),
        ],
        why: "an active entry learned again: no ask, a debug line",
      ),
    ],
    fn(row) {
      let state = State(..player.character, tradeskills: row.book)
      let #(after, outs) =
        learning.clicked(
          state:,
          rules:,
          seq:,
          learn_id: row.learn_id,
          replaced_id: row.replaced_id,
        )
      assert after.tradeskills == row.book
        as { row.why <> ": the book changes only at the answer" }
      assert driver.written_ids(outs) == []
        as { row.why <> ": no frame goes out at the ask or the refusal" }
      case row.asked {
        [] -> {
          assert after.asking == None as { row.why <> ": no ask is out" }
          assert outs
            == list.append(row.logged, [
              ToLink(link_message.Settled(seq:, frames: [])),
            ])
            as { row.why <> ": the intent settles at once with no frame" }
        }
        changes -> {
          assert after.asking
            == Some(Tradeskilling(
              changes:,
              facts: facts_support.none(),
              seq: Some(seq),
            ))
            as { row.why <> ": the ask is held" }
          assert outs == [asking_for(state:, rules:, changes:, seq:)]
            as {
              row.why
              <> ": one ask and nothing else, so the intent is not settled yet"
            }
        }
      }
    },
  )
  // A reason is a warning the first time it is met on the connection and a debug line after.
  let full =
    State(..player.character, tradeskills: [
      learning.held_active(12, 0),
      learning.held_active(13, 0),
    ])
  let #(once, outs) =
    learning.clicked(state: full, rules:, seq:, learn_id: 17, replaced_id: 0)
  assert others(outs) == [Log(level: LogWarning, text: at_max_text)]
    as "the first refusal of the reason warns"
  let #(_, outs) =
    learning.clicked(state: once, rules:, seq:, learn_id: 17, replaced_id: 0)
  assert outs
    == [
      Log(level: LogDebug, text: at_max_text),
      ToLink(link_message.Settled(seq:, frames: [])),
    ]
    as "the same reason a second time is a debug line"
  let #(_, outs) =
    learning.clicked(state: once, rules:, seq:, learn_id: 99, replaced_id: 0)
  assert driver.warnings(outs)
    == [
      "the learn of the tradeskill 99 is refused: the Tradeskill table has no row for it",
    ]
    as "another reason still warns the first time it is met"
}

type Outcome {
  Outcome(
    outcome: character_ask.Outcome,
    held: Bool,
    settled: List(#(Int, List(#(Int, Int, Int)))),
    others: List(Out),
    why: String,
  )
}

const kept = 300

pub fn a_tradeskill_ask_resolves_by_outcome_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  let book = [learning.held_active(12, kept)]
  let changes = [learning.held_active(1, 0)]
  let asking =
    State(
      ..player.character,
      tradeskills: book,
      asking: Some(Tradeskilling(
        changes:,
        facts: facts_support.none(),
        seq: Some(seq),
      )),
    )
  let ends = fn(why) {
    [
      Ends(
        level: LogError,
        text: "the save of the tradeskills 1: the store " <> why,
      ),
    ]
  }
  let learned = [#(seq, [#(1, 0, 1)])]
  let nothing_told = [#(seq, [])]
  list.each(
    [
      Outcome(
        Answered(ForTradeskills(TradeskillsSaved)),
        True,
        learned,
        [],
        "Saved: the book holds the entry active, one 0x0860 {1, 0, 1} settles the intent, and nothing else is told",
      ),
      Outcome(
        Answered(ForTradeskills(TradeskillsAlreadyStored)),
        True,
        learned,
        [
          Log(
            level: LogDebug,
            text: "the save of the tradeskills 1 was already stored: an earlier save whose answer was not seen wrote it; the client may not hold it, so it is told",
          ),
        ],
        "AlreadyStored: the book and the client are told, because the client holds only what this login told it",
      ),
      Outcome(
        Answered(ForTradeskills(TradeskillsNotHeld)),
        False,
        nothing_told,
        [
          Log(
            level: LogWarning,
            text: "the save of the tradeskills 1 changed nothing: a later login holds the character",
          ),
        ],
        "NotHeld: a warning, the book unchanged, no frame, the intent settled",
      ),
      Outcome(
        Answered(ForTradeskills(TradeskillsRefused(constraint: "a_check"))),
        False,
        nothing_told,
        [
          Log(
            level: LogError,
            text: "the database refused the save of the tradeskills 1 by the constraint a_check; nothing was saved",
          ),
        ],
        "Refused: an error line, nothing told, play goes on",
      ),
      Outcome(
        Answered(store.Unavailable),
        False,
        [],
        ends("is unavailable"),
        "Unavailable: reason 8, the book unchanged, no frame",
      ),
      Outcome(
        NotRunning,
        False,
        [],
        ends("was not running"),
        "NotRunning: reason 8, the book unchanged, no frame",
      ),
      Outcome(
        EndedBeforeAnswer,
        False,
        [],
        ends("ended before it answered"),
        "EndedBeforeAnswer: as NotRunning (the write may have committed; the next login loads the rows)",
      ),
      Outcome(
        NoAnswerInTime,
        False,
        [],
        ends("gave no answer in time"),
        "NoAnswerInTime: as NotRunning",
      ),
      Outcome(
        StoppedWaiting,
        False,
        [],
        [StopsWaiting],
        "StoppedWaiting: the character stops waiting, nothing is told",
      ),
    ],
    fn(row) {
      let #(after, outs) =
        learning.answered(state: asking, rules:, outcome: row.outcome)
      assert after.asking == None as { row.why <> ": the ask is over" }
      assert by_id(after.tradeskills)
        == case row.held {
          True -> [learning.held_active(1, 0), learning.held_active(12, kept)]
          False -> book
        }
        as { row.why <> ": the book" }
      assert settled(outs) == row.settled as row.why
      assert list.filter(others(outs), fn(out) { tiers_told(outs: [out]) == [] })
        == row.others
        as row.why
      assert tiers_told(outs:)
        == case row.held {
          True -> [dict.from_list([#(1, 1), #(12, 2)])]
          False -> []
        }
        as { row.why <> ": the unit's copy of the tiers" }
    },
  )
}

pub fn the_two_0x860_frames_of_a_swap_go_dropped_first_then_learned_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  let state =
    State(..player.character, tradeskills: [
      learning.held_active(12, 300),
      learning.held_active(13, 700),
    ])
  let #(asking, _) =
    learning.clicked(state:, rules:, seq:, learn_id: 1, replaced_id: 13)
  let #(after, outs) =
    learning.answered(
      state: asking,
      rules:,
      outcome: Answered(ForTradeskills(TradeskillsSaved)),
    )
  assert settled(outs) == [#(seq, [#(13, 700, 0), #(1, 0, 1)])]
    as "the dropped entry keeps its experience and goes first, inactive; the learned one follows, active"
  assert by_id(after.tradeskills)
    == [
      learning.held_active(1, 0),
      learning.held_active(12, 300),
      learning.held_inactive(13, 700),
    ]
    as "the book holds the learned entry active and the dropped one inactive with its experience"
  assert driver.written_ids(outs) == []
    as "the frames ride in the settled intent, not as frames of their own"
}

pub fn a_second_learn_is_decided_against_the_book_the_first_answer_left_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  let state =
    State(..player.character, tradeskills: [learning.held_active(12, 0)])
  // Message 1: the ask goes out and the intent is not settled.
  let #(asking, outs) =
    learning.clicked(state:, rules:, seq: 1, learn_id: 1, replaced_id: 0)
  assert outs
    == [
      asking_for(state:, rules:, changes: [learning.held_active(1, 0)], seq: 1),
    ]
    as "the first learn asks the store and settles nothing"
  assert settled(outs) == []
    as "the intent stays unsettled while its ask is out"
  assert asking.tradeskills == [learning.held_active(12, 0)]
    as "the book is the one before the answer"
  // The answer settles it, with the frame.
  let #(after, outs) =
    learning.answered(
      state: asking,
      rules:,
      outcome: Answered(ForTradeskills(TradeskillsSaved)),
    )
  assert settled(outs) == [#(1, [#(1, 0, 1)])]
    as "the first intent settles with the answer, carrying its 0x0860"
  assert by_id(after.tradeskills)
    == [learning.held_active(1, 0), learning.held_active(12, 0)]
    as "the answer leaves the book with the learned entry"
  // Message 2 is judged against that book: the same tradeskill is already held.
  let #(same, outs) =
    learning.clicked(state: after, rules:, seq: 2, learn_id: 1, replaced_id: 0)
  assert same.asking == None as "a repeat asks nothing"
  assert outs
    == [
      Log(
        level: LogDebug,
        text: "the learn of the tradeskill 1 changed nothing: the character holds it as an active entry",
      ),
      ToLink(link_message.Settled(seq: 2, frames: [])),
    ]
    as "a repeat of the learned tradeskill is already active: settled with no frame"
  // A third tradeskill is refused: the two held are the most.
  let #(third, outs) =
    learning.clicked(state: after, rules:, seq: 2, learn_id: 17, replaced_id: 0)
  assert third.asking == None as "a third tradeskill asks nothing"
  assert outs
    == [
      Log(level: LogWarning, text: at_max_text),
      ToLink(link_message.Settled(seq: 2, frames: [])),
    ]
    as "a third tradeskill is refused against the book the first answer left"
  assert by_id(third.tradeskills)
    == [learning.held_active(1, 0), learning.held_active(12, 0)]
    as "no race lets the character hold three"
}

pub fn a_tradeskill_ask_meets_only_its_own_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  let changes = [learning.held_active(1, 0)]
  let tradeskilling =
    Tradeskilling(changes:, facts: facts_support.none(), seq: Some(3))
  let not_its_own =
    character_ask.Ended(character_ask.NotAsked(
      text: "the save of the tradeskills 1: the answer is none a tradeskill save asked for",
    ))
  // The new kind meeting the answer of every other family of the store.
  list.each(
    [
      #("an items answer", ForItems(ItemsSaved)),
      #("an items answer the store did not save", ForItems(ItemsNotSaved)),
      #("a schematics answer", ForSchematics(store.Learned(added: []))),
      #("a bind answer", ForBind(BindSaved)),
      #("a move answer", ForMove(PlaceSaved)),
    ],
    fn(row) {
      let #(name, answer) = row
      assert character_ask.next(kind: tradeskilling, outcome: Answered(answer))
        == not_its_own
        as { "the tradeskill save met by " <> name <> " is not asked for" }
    },
  )
  // Its own answers are read.
  list.each(
    [
      TradeskillsSaved,
      TradeskillsAlreadyStored,
      TradeskillsNotHeld,
      TradeskillsRefused(constraint: "a_check"),
    ],
    fn(answer) {
      assert character_ask.next(
          kind: tradeskilling,
          outcome: Answered(ForTradeskills(answer)),
        )
        // The table carries the kind's changes, facts and seq with the answer, so the rule
        // that reads it never matches the kind again.
        == character_ask.ReadStore(
          reading: character_ask.ForTradeskill(character_ask.ReadTradeskilling(
            changes:,
            facts: facts_support.none(),
            seq: Some(3),
            answer:,
          )),
        )
        as "the tradeskill save reads the answer of the tradeskills"
    },
  )
  // Every other kind meeting the tradeskill answer is not asked for. The kinds that hold a
  // whole turn-in, move or purchase are left out: the table names the answer group of each kind
  // in one match, which the compiler lists.
  list.each(
    [
      #(
        character_ask.SavingPlace(then: after_save.Playing),
        "the answer is none a save of the player's place asked for",
      ),
      #(
        character_ask.Granting(grant: dev_command.Grant(
          currency_type_id: 1,
          held: 5,
        )),
        "dev command !currency 1: the answer is none a currency set asked for",
      ),
      #(
        character_ask.Learning(messages: [
          SchematicLearned(
            tradeskill_id: 17,
            tradeskill_schematic2_id: 374,
            centre_x: 0,
            centre_y: 0,
          ),
        ]),
        "the learn of the recipe 374: the answer is none a learn asked for",
      ),
      #(
        character_ask.Binding(bind_point_id: 3),
        "the bind at the bind point 3: the answer is none a bind asked for",
      ),
      #(
        character_ask.Summoning(creature2_id: Creature2Id(1), level: None),
        "the answer is none a summon asked for",
      ),
      #(character_ask.Loading, "the answer is none world entry asked for"),
      #(character_ask.Joining, "the answer is none world entry asked for"),
    ],
    fn(row) {
      let #(kind, text) = row
      assert character_ask.next(
          kind:,
          outcome: Answered(ForTradeskills(TradeskillsSaved)),
        )
        == character_ask.Ended(character_ask.NotAsked(text:))
        as { "a kind that asked for none of the tradeskills: " <> text }
    },
  )
}

pub fn a_trainer_learn_of_a_tradeskill_adds_the_tier_1_auto_recipes_without_a_0x85f_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  let state = State(..player.character, tradeskills: [])
  assert !set.contains(state.schematics, 374)
    as "the set holds no recipe of tradeskill 17"
  let #(asking, outs) =
    learning.clicked(state:, rules:, seq:, learn_id: 17, replaced_id: 0)
  assert settled(outs) == [] as "the intent waits for the store"
  let #(after, outs) =
    learning.answered(
      state: asking,
      rules:,
      outcome: Answered(ForTradeskills(TradeskillsSaved)),
    )
  let #(after, released) = driver.applied_each(state: after, rules:, outs:)
  assert settled(list.append(outs, released)) == [#(seq, [#(17, 0, 1)])]
    as "one 0x0860 {17, 0, 1} settles the intent and no other frame goes out, so no 0x085F"
  assert driver.written_ids(list.append(outs, released)) == []
    as "no frame is written beside the settled one"
  assert set.contains(after.schematics, 374)
    as "the set holds the tier 1 recipe the client learns itself"
}

/// The tiers the outs send the unit a new copy of.
fn tiers_told(outs outs: List(Out)) -> List(Dict(Int, Int)) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(change: copy.TradeskillsChanged(tiers:), ..)) ->
        Ok(tiers)
      _ -> Error(Nil)
    }
  })
}

type Held {
  Held(
    book: List(HeldTradeskill),
    saved: HeldTradeskill,
    told: List(Dict(Int, Int)),
    why: String,
  )
}

pub fn the_unit_learns_the_tradeskill_tiers_its_character_holds_test() -> Nil {
  use <- owned_test.run(20_000)
  // Mining is tradeskill 13; its TradeskillTier rows ask 0 experience for tier 1 and 1200 for
  // tier 2.
  let #(player, rules) = driver.a_medic_at(level: 3)
  let character =
    world_entry_support.character(class: 4, faction: 166, level: 3)
  let #(_, loaded) =
    world_entry_support.loaded_with_tradeskills(
      tables: rules.tables,
      character:,
      unset: [],
      quests: [],
      tradeskills: [learning.held_active(13, 1200)],
    )
  let assert world_entry.Join(state: joining, ..) = loaded
    as "the store holds the character and its tradeskill"
  let assert Ok(start) =
    world_entry.start_at_join(
      state: joining,
      tables: rules.tables,
      origin: world_entry_support.origin(),
    )
  assert start.tradeskill_tiers == dict.from_list([#(13, 2)])
    as "the unit starts with the tiers of the rows the store held"
  list.each(
    [
      Held(
        book: [],
        saved: learning.held_active(13, 0),
        told: [dict.from_list([#(13, 1)])],
        why: "a learn is told",
      ),
      Held(
        book: [learning.held_active(13, 0)],
        saved: learning.held_active(13, 1200),
        told: [dict.from_list([#(13, 2)])],
        why: "a tier rise is told",
      ),
      Held(
        book: [learning.held_active(13, 0)],
        saved: learning.held_active(13, 1199),
        told: [],
        why: "experience within the tier changes nothing the unit reads",
      ),
    ],
    fn(row) {
      let asking =
        State(
          ..player.character,
          tradeskills: row.book,
          asking: Some(Tradeskilling(
            changes: [row.saved],
            facts: facts_support.none(),
            seq: Some(seq),
          )),
        )
      let #(_, outs) =
        learning.answered(
          state: asking,
          rules:,
          outcome: Answered(ForTradeskills(TradeskillsSaved)),
        )
      assert tiers_told(outs:) == row.told as row.why
    },
  )
}

/// A level 10 Exile (Quest2 9022 is Exile's, `questPlayerFactionEnum` 0) whose log holds
/// these rows, as the character holds it, and the rules over `tables`.
fn an_exile_of_level_10(
  tables tables: table_store.Tables,
  quests quests: List(store.QuestRow),
) -> #(State, Rules) {
  let #(player, rules) =
    driver.a_player_of_faction(tables:, faction: exile, level: 10, quests:)
  #(player.character, rules)
}

/// The character after a click that learns `learn_id` and the store's `outcome`, the unit
/// applying each copy it is sent, and the quest frames of every step, in order, each with
/// its message id.
fn learn_ending(
  state state: State,
  rules rules: Rules,
  learn_id learn_id: Int,
  outcome outcome: character_ask.Outcome,
) -> #(State, List(Frame)) {
  let #(asking, _) =
    learning.clicked(state:, rules:, seq:, learn_id:, replaced_id: 0)
  let #(answered, outs) = learning.answered(state: asking, rules:, outcome:)
  let #(applied, released) = driver.applied_each(state: answered, rules:, outs:)
  #(applied, driver.all_frames(outs: list.append(outs, released)))
}

/// The 0x0860, 0x0361 and 0x035C frames, in order: the learned tradeskill as (id, active
/// word), a progress as (quest, objective index, count) and a state as (quest, state).
type Told {
  Entry(tradeskill_id: Int, active: Int)
  Progress(quest_id: Int, objective_index: Int, count: Int)
  Moved(quest_id: Int, state: Int)
}

fn quest_news(frames frames: List(Frame)) -> List(Told) {
  list.map(frames, fn(frame) {
    case frame.message_id {
      0x0860 -> {
        let assert [#(tradeskill_id, _, active)] = told(frames: [frame])
          as "one frame, one entry"
        Entry(tradeskill_id, active)
      }
      0x0361 -> {
        let assert Ok(progress) = quest_objective_progress.decode(frame.body)
          as "a 0x0361 the codec reads"
        Progress(progress.quest_id, progress.objective_index, progress.progress)
      }
      0x035C -> {
        let assert Ok(moved) = quest_state.decode(frame.body)
          as "a 0x035C the codec reads"
        Moved(moved.quest_id, moved.state)
      }
      _ -> panic as "a learn writes only 0x0860, 0x0361 and 0x035C here"
    }
  })
}

const saved = Answered(ForTradeskills(TradeskillsSaved))

pub fn a_learn_sends_the_quest_progress_after_its_0x0860_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- quest_support.with_learning_trades_creature
  let #(state, rules) =
    an_exile_of_level_10(tables:, quests: [
      quest_support.accepted(quest_id: 9022, progress: [0]),
    ])
  let #(state, frames) =
    learn_ending(state:, rules:, learn_id: 1, outcome: saved)
  assert quest_news(frames:) == [Entry(1, 1), Progress(9022, 0, 1)]
    as "the first learn: its 0x0860, then 1 of 2"
  assert quest_log.stored_state(log: state.quests, quest_id: 9022) == 1
    as "the quest stays Accepted"
  let #(state, frames) =
    learn_ending(state:, rules:, learn_id: 12, outcome: saved)
  assert quest_news(frames:)
    == [Entry(12, 1), Progress(9022, 0, 2), Moved(9022, 2)]
    as "the second learn: its 0x0860, then 2 of 2 and the quest Achieved"
  assert quest_log.stored_state(log: state.quests, quest_id: 9022) == 2
    as "the log holds the quest Achieved"
}

pub fn a_learn_the_store_did_not_save_changes_no_quest_progress_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- quest_support.with_learning_trades_creature
  let #(state, rules) =
    an_exile_of_level_10(tables:, quests: [
      quest_support.accepted(quest_id: 9022, progress: [0]),
    ])
  // The control: the stored answer does count, so the silence of the others means something.
  let #(_, frames) = learn_ending(state:, rules:, learn_id: 1, outcome: saved)
  assert list.contains(quest_news(frames:), Progress(9022, 0, 1))
    as "a saved learn counts"
  list.each(
    [
      #(Answered(ForTradeskills(TradeskillsNotHeld)), "NotHeld"),
      #(
        Answered(ForTradeskills(TradeskillsRefused(constraint: "a_check"))),
        "Refused",
      ),
      #(Answered(store.Unavailable), "Unavailable"),
      #(NotRunning, "NotRunning"),
      #(EndedBeforeAnswer, "EndedBeforeAnswer"),
      #(NoAnswerInTime, "NoAnswerInTime"),
      #(StoppedWaiting, "StoppedWaiting"),
    ],
    fn(row) {
      let #(outcome, why) = row
      let #(after, frames) = learn_ending(state:, rules:, learn_id: 1, outcome:)
      assert quest_news(frames:) == [] as { why <> ": no 0x0860 and no 0x0361" }
      assert quest_support.progress_of(log: after.quests, quest_id: 9022) == [0]
        as { why <> ": the count stays" }
    },
  )
}

pub fn a_quest_accepted_with_two_tradeskills_held_is_achieved_at_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client's gate (Prerequisite 22591) asks that nine achievements are not held, and the
  // server earns none of them, so a character that holds two tradeskills is offered the quest.
  use tables <- quest_support.with_learning_trades_creature
  let #(state, rules) = an_exile_of_level_10(tables:, quests: [])
  let state =
    State(..state, tradeskills: [
      learning.held_active(1, 0),
      learning.held_active(12, 0),
    ])
  let #(after, outs) =
    quest_request_support.accepted_from(
      state:,
      rules:,
      quest_id: 9022,
      creature_id: 26_263,
    )
  let #(_, released) = driver.applied_each(state: after, rules:, outs:)
  assert quest_support.progress_of(log: after.quests, quest_id: 9022) == [2]
    as "the objective holds 2 at the accept"
  assert quest_log.stored_state(log: after.quests, quest_id: 9022) == 2
    as "the quest is Achieved at once"
  assert list.any(
    driver.all_frames(outs: list.append(outs, released)),
    fn(frame) {
      frame.message_id == 0x0361
      && quest_objective_progress.decode(frame.body)
      == Ok(QuestObjectiveProgress(
        quest_id: 9022,
        objective_index: 0,
        progress: 2,
      ))
    },
  )
    as "the client is told 2 of 2"
}

/// The tradeskill saves the outs ask the store for.
fn tradeskill_saves(outs outs: List(Out)) -> List(store.Request) {
  list.filter(path_unlock_support.asked(outs:), fn(request) {
    case request {
      store.Tradeskills(_) -> True
      _ -> False
    }
  })
}

/// A gain that raises the character to `level`.
fn rise(level level: Int) -> character_message.Message {
  character_message.Credited(
    credited: experience.Credited(
      progress: experience.Progress(
        experience: 3000,
        level:,
        rest_experience: 0,
      ),
      effects: [experience.LevelRose(level:)],
    ),
  )
}

/// The state after the gain that raises it to `level`, the unit's copies applied, and what the
/// end of that input does: the connection fires it only while the state owes something.
fn risen(
  state state: State,
  rules rules: Rules,
  level level: Int,
) -> #(State, List(Out)) {
  let #(state, outs) = driver.steps(state:, rules:, messages: [rise(level:)])
  let #(state, _) = driver.applied_each(state:, rules:, outs:)
  case character.owes_completion(state:) {
    True -> driver.steps(state:, rules:, messages: [loot.end_of_input()])
    False -> #(state, [])
  }
}

/// The client says Runecrafting is learned by itself at level 15 (LevelUpUnlock 131, text
/// 451472) and tells a tradeskill only by 0x860 after the login (`opcode.0x860`).
pub fn a_level_up_to_15_gives_runecrafting_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = driver.a_medic_at(level: 14)
  let cooking = learning.held_active(2, 0)
  let runecrafting = learning.held_active(22, 0)
  let state = State(..player.character, tradeskills: [cooking])
  let #(asking, asked) = risen(state:, rules:, level: 15)
  assert tradeskill_saves(outs: asked)
    == [
      store.Tradeskills(
        store.SaveTradeskills(
          account_id: rules.account_id,
          character_id: asking.character_id,
          session_epoch: asking.saves.session_epoch,
          changes: [runecrafting],
        ),
      ),
    ]
    as "the level-up asks the store to save Runecrafting"
  // No answer: the next play's load gives it, so play goes on.
  let #(_, unanswered) =
    driver.steps(state: asking, rules:, messages: [
      character_message.Answered(outcome: NoAnswerInTime),
    ])
  assert !driver.ends(outs: unanswered)
    as "a level-up's save with no answer does not end the connection"
  let #(saved, answered) =
    driver.steps(state: asking, rules:, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(ForTradeskills(TradeskillsSaved)),
      ),
    ])
  let #(saved, released) =
    driver.applied_each(state: saved, rules:, outs: answered)
  let outs = list.append(answered, released)
  assert by_id(saved.tradeskills) == [cooking, runecrafting]
    as "the character holds it"
  let learned =
    list.flat_map(outs, fn(out) {
      case out {
        ToLink(link_message.Frames(frames:)) ->
          told(list.filter(frames, fn(sent) { sent.message_id == frame_0x860 }))
        _ -> []
      }
    })
  assert learned == [#(22, 0, 1)] as "the client is told in one 0x860"
  assert list.any(outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(change: copy.TradeskillsChanged(tiers:), ..)) ->
        dict.get(tiers, 22) == Ok(1)
      _ -> False
    }
  })
    as "the unit's copy holds the tier"
  let #(_, again) =
    driver.steps(state: saved, rules:, messages: [loot.end_of_input()])
  assert tradeskill_saves(outs: again) == [] as "it is stored once"
  let #(_, later) = risen(state: saved, rules:, level: 16)
  assert tradeskill_saves(outs: later) == [] as "15 to 16 gives nothing"
}
