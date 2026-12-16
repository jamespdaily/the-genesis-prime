//// The tradeskill entries a turn-in changes, in the character's rule (`character_rule`: `ask_turn_in`,
//// `turn_in_answered`) and the quest turn-in's answer (`quest_turn_in.answered`). Expected values
//// come from these places.
//// - `opcode.0x860`, reader `0x1405e52f0`: the client handles each 0x0860 alone, replacing the
////   entry of its tradeskill, so a turn-in sends one for each entry it changes and none for an
////   entry it leaves as it is.
//// - The order is a marked choice of the server: the 0x0860 frames come after the reputation's and
////   before the quest-state frame (0x35C) that closes the turn-in's frames.
//// - `character_ask.gleam` and the store: a turn-in the store did not save (the answer
////   `ItemsNotSaved` or `SaveRefused`) changes no row, so the held book stays as it was.
//// - The player is the Exile of `dorian_support`, at Dorian Walker holding quest 7415 Achieved.
////   Quest 7415 has one fixed type 4 row (Quest2Reward 4138: tier 40, tradeskill 17, 50 percent of
////   questXp 10, so 5); the tables here move Quest2Reward 2471 (tier 1, tradeskill 1, 50 percent of
////   questXp 18, so 9) to it too, so the turn-in changes two entries. Quest 5084, which no
////   creature receives, is the server's own completion of row 2471.

import character/quest/dorian_support
import character/quest/quest_turn_in_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, type Rules, Ask}
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/data/message/tradeskill_update
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type HeldTradeskill}
import genesis_prime/shared/unit/copy
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None}
import gleam/set
import support/character_rule_driver_support as driver
import support/facts_support
import support/fixture_tables
import support/planted_table.{Integer}
import support/recipe_rows_support.{Recipe}
import support/tradeskill_learn_support
import tools/owned_test

/// The quest-state frame (`opcode.0x35c`) that closes a turn-in's frames.
const message_0x035c = 0x035C

/// The reputation frame (`opcode.0x1a5`) a turn-in sends before it.
const message_0x01a5 = 0x01A5

/// The changes that give quest 7415 two fixed tradeskill rows, with Dorian receiving it.
fn two_rows() -> List(#(String, Int, List(#(String, planted_table.Cell)))) {
  [
    quest_turn_in_support.receiving(7415),
    #("Quest2Reward", 2471, [#("quest2Id", Integer(7415))]),
  ]
}

/// A turn-in the character asked the store to save: the state that waits for the answer, the rules,
/// the turn-in and the tradeskill entries its request carries.
type Asked {
  Asked(
    state: State,
    rules: Rules,
    turn_in: quest_turn_in.TurnIn,
    changes: List(HeldTradeskill),
  )
}

/// The ask of the store the outs hold.
fn asked_from(
  state state: State,
  rules rules: Rules,
  outs outs: List(Out),
) -> Asked {
  let assert [
    Ask(
      request: store.Items(store.TurnInQuest(tradeskills:, ..)),
      kind: character_ask.TurningIn(turn_in:, ..),
    ),
  ] = outs
    as "an accepted turn-in asks the store once"
  Asked(state:, rules:, turn_in:, changes: tradeskills)
}

/// The 0x0860 entries among the frames as (tradeskill id, experience, active word), in order.
fn updates_of(frames frames: List(Frame)) -> List(#(Int, Int, Int)) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == tradeskill_update.message_id {
      False -> Error(Nil)
      True -> {
        let assert Ok(update) = tradeskill_update.decode(frame.body)
          as "the frame is a body the codec reads"
        Ok(#(
          update.entry.tradeskill_id,
          update.entry.experience,
          update.entry.active,
        ))
      }
    }
  })
}

/// The client's turn-in of quest 7415 at Dorian from a player who holds this book, up to the ask
/// of the store.
fn asked(
  tables tables: table_store.Tables,
  book book: List(HeldTradeskill),
) -> Asked {
  let #(entered, rules, facts) =
    dorian_support.a_player_at_dorian_holding(
      tables:,
      quest_id: 7415,
      tradeskills: book,
    )
  let #(state, outs) =
    dorian_support.turn_in_of_asked(entered:, rules:, facts:, quest_id: 7415)
  asked_from(state:, rules:, outs:)
}

pub fn a_saved_turn_in_sets_the_tradeskill_book_and_sends_one_0x860_per_changed_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- quest_turn_in_support.with_changes(changes: two_rows())
  let book = [
    tradeskill_learn_support.held_active(1, 100),
    tradeskill_learn_support.held_active(12, 7),
    tradeskill_learn_support.held_active(17, 30),
  ]
  let asked = asked(tables:, book:)
  assert asked.changes
    == [
      tradeskill_learn_support.held_active(1, 109),
      tradeskill_learn_support.held_active(17, 35),
    ]
    as "the request carries the two entries the rows change, whole, in the order of their rows"
  let #(state, frames) =
    dorian_support.after(
      state: asked.state,
      rules: asked.rules,
      message: dorian_support.saved(turn_in: asked.turn_in),
    )
  assert state.tradeskills
    == [
      tradeskill_learn_support.held_active(1, 109),
      tradeskill_learn_support.held_active(12, 7),
      tradeskill_learn_support.held_active(17, 35),
    ]
    as "the answer sets the book: the changed entries in place of the held ones, the other entry as it was"
  assert updates_of(frames:) == [#(1, 109, 1), #(17, 35, 1)]
    as "one 0x0860 for each changed entry, in the order of the request, and none for tradeskill 12"
  let ids = list.map(frames, fn(frame) { frame.message_id })
  let positions = fn(id) {
    list.index_map(ids, fn(found, index) { #(found, index) })
    |> list.filter_map(fn(pair) {
      case pair.0 == id {
        True -> Ok(pair.1)
        False -> Error(Nil)
      }
    })
  }
  let assert [closing] = positions(message_0x035c)
    as "the turn-in sends one quest-state frame"
  assert positions(tradeskill_update.message_id) == [closing - 2, closing - 1]
    as "the two 0x0860 come right before the quest-state frame"
  assert list.all(positions(message_0x01a5), fn(at) { at < closing - 2 })
    as "and after the reputation frames"
}

pub fn a_turn_in_the_store_did_not_save_changes_no_tradeskill_entry_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- quest_turn_in_support.with_changes(changes: two_rows())
  let book = [
    tradeskill_learn_support.held_active(1, 100),
    tradeskill_learn_support.held_active(17, 30),
  ]
  let asked = asked(tables:, book:)
  let refused = [
    #("the store did not save it", store.ItemsNotSaved),
    #("the database refused the row", store.SaveRefused(constraint: "c")),
  ]
  list.each(refused, fn(row) {
    let #(why, answer) = row
    let #(state, frames) =
      dorian_support.after(
        state: asked.state,
        rules: asked.rules,
        message: dorian_support.answered_with(answer:),
      )
    assert state.tradeskills == book
      as { why <> ": the book is as it was (the transaction rolled back)" }
    assert updates_of(frames:) == [] as { why <> ": no 0x0860 is sent" }
  })
  assert asked.changes
    == [
      tradeskill_learn_support.held_active(1, 109),
      tradeskill_learn_support.held_active(17, 35),
    ]
    as "the request carried the changes, so the answers above are the ones that leave them unset"
}

pub fn a_server_completed_quest_gives_its_tradeskill_experience_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 5084 is received by no creature, so the server completes it: it gives the fixed
  // tradeskill row 2471 (tier 1, 50 percent of 18) as a turn-in does.
  let tables = fixture_tables.shared()
  let #(entered, rules) =
    driver.a_player_in(tables:, level: 4, quests: [
      quest_turn_in_support.achieved(quest_id: 5084),
    ])
  let owing =
    State(..entered.character, completing: [5084], tradeskills: [
      tradeskill_learn_support.held_active(1, 100),
    ])
  let #(waiting, outs) =
    driver.steps(state: owing, rules:, messages: [
      character_message.Completing(facts: facts_support.none()),
    ])
  let #(state, outs) = case outs {
    [character_rule.Draw(count:)] ->
      driver.steps(state: waiting, rules:, messages: [
        character_message.Drawn(entropy: dorian_support.zeros(count:)),
      ])
    _ -> #(waiting, outs)
  }
  let asked = asked_from(state:, rules:, outs:)
  assert asked.changes == [tradeskill_learn_support.held_active(1, 109)]
    as "the request carries the entry the server's completion changes"
  let #(state, frames) =
    dorian_support.after(
      state: asked.state,
      rules: asked.rules,
      message: dorian_support.saved(turn_in: asked.turn_in),
    )
  assert state.tradeskills == [tradeskill_learn_support.held_active(1, 109)]
    as "the answer sets the book as a client's turn-in does"
  assert updates_of(frames:) == [#(1, 109, 1)] as "and sends the 0x0860"
}

pub fn a_quest_reward_tier_raise_adds_the_new_tiers_recipes_and_a_later_learn_of_one_sends_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // Tradeskill 1's tier 2 starts at 270 experience (TradeskillTier row 2): 262 plus the 9 of row
  // 2471 reaches it. The two rows added are tier 2 recipes of tradeskill 1, one with flags 1
  // (the client learns it with the tier, `0x1405e52f0`) and one with flags 0.
  use tables, added <- recipe_rows_support.with_recipes(
    recipes: [
      Recipe(tradeskill: 1, tier: 2, flags: 1),
      Recipe(tradeskill: 1, tier: 2, flags: 0),
    ],
    changes: two_rows(),
  )
  let assert [own, manual] = added
  let book = [
    tradeskill_learn_support.held_active(1, 262),
    tradeskill_learn_support.held_active(17, 30),
  ]
  let asked = asked(tables:, book:)
  assert !set.contains(asked.state.schematics, own)
    as "before the turn-in the character is at tier 1 and holds no tier 2 recipe"
  let #(state, outs) =
    driver.steps(state: asked.state, rules: asked.rules, messages: [
      dorian_support.saved(turn_in: asked.turn_in),
    ])
  let #(state, released) =
    driver.applied_each(state:, rules: asked.rules, outs:)
  let frames =
    list.append(
      dorian_support.frames_of(outs:),
      dorian_support.frames_of(outs: released),
    )
  assert updates_of(frames:) == [#(1, 271, 1), #(17, 35, 1)]
    as "the turn-in tells the new entries with one 0x0860 each"
  assert set.contains(state.schematics, own)
    as "the raise to tier 2 adds the tier 2 recipe the client learns itself"
  assert list.any(outs, fn(out) {
    case out {
      character_rule.ToUnit(unit_message.Copy(
        change: copy.ItemsChanged(schematics:, ..),
        ..,
      )) -> set.contains(schematics, own) && !set.contains(schematics, manual)
      _ -> False
    }
  })
    as "the unit is given the set with the new auto recipe in an items copy, so it refuses an item that teaches only that recipe"
  assert !set.contains(state.schematics, manual)
    as "a tier 2 recipe with flags 0 is not added"
  // A learn of the own recipe is told nothing and asks the store for nothing.
  let #(state, outs) =
    driver.steps(state:, rules: asked.rules, messages: [
      character_message.Learn(from: state.unit, tradeskill_schematic2_id: own),
    ])
  assert dorian_support.frames_of(outs:) == []
    as "the learn of the own recipe sends no 0x085F"
  assert list.all(outs, fn(out) {
    case out {
      Ask(..) -> False
      _ -> True
    }
  })
    as "and asks no store: the step only logs that the set holds it"
  assert state.asking == None as "no ask is out"
  // The recipe with flags 0 is learned as before: one ask, the 0x085F after its answer.
  let #(_, outs) =
    driver.steps(state:, rules: asked.rules, messages: [
      character_message.Learn(
        from: state.unit,
        tradeskill_schematic2_id: manual,
      ),
    ])
  let assert [Ask(kind: character_ask.Learning(..), ..)] = outs
    as "the recipe the client does not learn itself still asks the store"
  Nil
}
