//// How the character's learn of a crafting recipe ends, by what the store or the shell answers
//// (`character_ask` `Learning`, `character_rule`). Expected values come from these places.
//// - 0x085F is written once for each recipe the character's set lacked, whether the store's
////   `Learned` names it as added or not, when the player learned it (`opcode.0x85f`). The
////   client's learned list holds only what a 0x085F told it in this login, because the server sends no login list (0x856), so a recipe the set lacks is
////   one the client lacks, whether or not the store holds it; a recipe the set holds is told
////   nothing, because the set holds only recipes this login told the client or the entry loaded,
////   and a second frame would double the client's entry (it appends with no check, 0x140003460).
//// - A use of a recipe item saves the spend and the recipes in one store request
////   (`Spending.teaches`): the set and the frames change at `ItemsSaved` alone.
//// - An unanswered write may or may not have committed, so the set and the client are not told:
////   the connection ends with reason 8 and the next entry reads the rows (the death table of the
////   learn's design); a stopping server ends the wait with no frame.
//// - A recipe the set gains is owed to the type 44 achievements that list it (`achievement_earn`,
////   `State.achievements_owed`), on both routes that write the set: the learn's `Learned`
////   answer and a saved spend's recipes the set lacked. That a learn ticks a slot is the
////   server's marked guess, as is crediting a recipe the store held but the set lacked. A recipe
////   the store refused, a character another login holds and a recipe the set already held owe
////   nothing. The drain and the 0xAF frame are the kill's (`achievement_kill_test`).
//// - TradeskillSchematic2 row 374 is in the committed rows.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/achievement_earn
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{
  Answered, EndedBeforeAnswer, NoAnswerInTime, NotRunning, SavingAchievements,
  StoppedWaiting,
}
import genesis_prime/character/character_out.{
  type Out, Ask, Ends, Log, StopsWaiting, ToLink,
}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings
import genesis_prime/character/message as character_message
import genesis_prime/data/message/achievement_update.{type AchievementUpdate}
import genesis_prime/data/message/float32
import genesis_prime/data/message/schematic_learned
import genesis_prime/data/table/id.{TradeskillSchematic2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/link/message as link_message
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{LogDebug, LogError, LogWarning}
import genesis_prime/platform/store/item_gives
import genesis_prime/platform/store/store.{
  type HeldAchievement, ForItems, ForSchematics, ItemsNotSaved, ItemsSaved,
  Learned, NotHeld, SaveRefused, SchematicRefused,
}
import genesis_prime/shared/unit/copy
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import shared/item/item_charge_support as support_items
import support/achievement_support
import support/character_rule_driver_support as driver
import support/facts_support
import support/fixture_tables
import tools/owned_test

const recipe = 374

const frame_0x85f = 0x085F

type Row {
  Row(
    outcome: character_ask.Outcome,
    learned: Bool,
    written: List(Int),
    others: List(Out),
    why: String,
  )
}

pub fn a_learning_ask_resolves_by_outcome_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  let state = player.character
  let #(asking, asked) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Learn(
        from: state.unit,
        tradeskill_schematic2_id: recipe,
      ),
    )
  let assert [Ask(kind: character_ask.Learning(..), ..)] = asked
    as "a recipe with a row the character does not hold asks the store"
  assert asking.schematics == set.new() as "the set changes only at the answer"
  let ends = fn(why) {
    [
      Ends(
        level: LogError,
        text: "the learn of the recipe 374: the store " <> why,
      ),
    ]
  }
  list.each(
    [
      Row(
        Answered(ForSchematics(Learned(added: [recipe]))),
        True,
        [frame_0x85f],
        [],
        "added: the set and one 0x85F",
      ),
      Row(
        Answered(ForSchematics(Learned(added: []))),
        True,
        [frame_0x85f],
        [
          Log(
            level: LogDebug,
            text: "the recipe 374 was already stored: the character learned it before, and the answer was not seen; the client may not hold it, so it is told",
          ),
        ],
        "stored before: the set and one 0x85F, because the client holds only what this login told it",
      ),
      Row(
        Answered(store.Unavailable),
        False,
        [],
        ends("is unavailable"),
        "Unavailable: reason 8, the set unchanged, no frame",
      ),
      Row(
        Answered(ForSchematics(NotHeld)),
        False,
        [],
        [
          Log(
            level: LogWarning,
            text: "the learn of the recipe 374 changed nothing: a later login holds the character",
          ),
        ],
        "NotHeld: a warning, nothing changes",
      ),
      Row(
        Answered(ForSchematics(SchematicRefused(constraint: "a_check"))),
        False,
        [],
        [
          Log(
            level: LogError,
            text: "the database refused the recipe 374 by the constraint a_check; nothing was learned",
          ),
        ],
        "SchematicRefused: an error line, nothing changes, play goes on",
      ),
      Row(
        NotRunning,
        False,
        [],
        ends("was not running"),
        "NotRunning: reason 8, the set unchanged, no frame",
      ),
      Row(
        EndedBeforeAnswer,
        False,
        [],
        ends("ended before it answered"),
        "EndedBeforeAnswer: as NotRunning (the write may have committed)",
      ),
      Row(
        NoAnswerInTime,
        False,
        [],
        ends("gave no answer in time"),
        "NoAnswerInTime: as NotRunning",
      ),
      Row(StoppedWaiting, False, [], [StopsWaiting], "StoppedWaiting: Stopped"),
    ],
    fn(row) {
      let #(after, outs) =
        character_rule.step(
          state: asking,
          rules:,
          now: world_entry_support.now(),
          message: character_message.Answered(row.outcome),
        )
      assert after.asking == None as row.why
      assert after.schematics
        == case row.learned {
          True -> set.from_list([recipe])
          False -> set.new()
        }
        as row.why
      assert driver.written_ids(outs) == row.written as row.why
      assert list.filter(outs, fn(out) {
          case out {
            ToLink(..) | character_out.ToUnit(..) -> False
            _ -> True
          }
        })
        == row.others
        as row.why
      assert list.any(outs, fn(out) {
          case out {
            character_out.ToUnit(unit_message.Copy(
              change: copy.ItemsChanged(schematics:, ..),
              ..,
            )) -> schematics == after.schematics
            _ -> False
          }
        })
        == row.learned
        as { row.why <> ": the unit is given the set with an items copy" }
    },
  )
}

const recipe_item = 13_025

const variant_item = 36_230

const item_guid = 4_000_010

/// A character in the world holding the item `item2` (one charge), whose set holds `known`,
/// on the fixture's rows: Item2 13025 casts Spell4 36956 (type 38 row 78310, schematic 982) and
/// Item2 36230 casts Spell4 58382 (row 139628, the variant 1256).
fn holding(
  item2 item2: Int,
  known known: List(Int),
) -> #(State, character_settings.Rules, UnitAddress) {
  holding_on(tables: fixture_tables.shared(), item2:, known:)
}

/// `holding` on these tables.
fn holding_on(
  tables tables: table_store.Tables,
  item2 item2: Int,
  known known: List(Int),
) -> #(State, character_settings.Rules, UnitAddress) {
  let held =
    support_items.held(
      guid: item_guid,
      item2:,
      location: 1,
      bag_index: 0,
      count: 1,
      charges: 1,
    )
  let #(_, played, entered) =
    world_entry_support.entry_holding_played(
      tables:,
      character: world_entry_support.character(
        class: 4,
        faction: 167,
        level: 12,
      ),
      items: [held],
    )
  let state =
    character.State(..played, items: [held], schematics: set.from_list(known))
    |> world_entry_support.judged
  #(
    state,
    world_entry_support.character_rules(character: played, tables:),
    entered.address,
  )
}

/// The schematic ids of the 0x085F frames the outs hand on, in order, whether the character
/// writes them to the link or gives them to the unit to write first (an items copy's `before`).
fn told(outs outs: List(Out)) -> List(Int) {
  list.map(framed(outs:), fn(message) { message.tradeskill_schematic2_id })
}

fn spend_of(
  state state: State,
  rules rules: character_settings.Rules,
  address address: UnitAddress,
  teaches teaches: List(Int),
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Spend(
      from: address,
      ref: 1,
      item_guid:,
      facts: facts_support.none(),
      gives: item_gives.ItemGives(..item_gives.nothing, recipes: teaches),
    ),
  )
}

type SpendRow {
  SpendRow(
    outcome: character_ask.Outcome,
    known: List(Int),
    teaches: List(Int),
    set_after: List(Int),
    told: List(Int),
    ends: Bool,
    why: String,
  )
}

/// A spend that teaches recipes asks the store once and no `LearnSchematic`; the set and the
/// frames change only at `ItemsSaved`, and only for the ids the set lacked before the answer.
/// Every other end of the ask leaves both as they were, and a store that cannot say ends the
/// connection with reason 8 (the write may have committed, so the next entry reads the rows).
pub fn spend_with_recipes_asks_one_store_request_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      SpendRow(
        Answered(ForItems(ItemsSaved)),
        [],
        [982],
        [982],
        [982],
        False,
        "saved: the recipe joins the set and is told once",
      ),
      SpendRow(
        Answered(ForItems(ItemsSaved)),
        [982],
        [982, 1256],
        [982, 1256],
        [1256],
        False,
        "saved: a recipe the set held is not told again, one it lacked is",
      ),
      SpendRow(
        Answered(ForItems(ItemsNotSaved)),
        [],
        [982],
        [],
        [],
        False,
        "not saved (a later login, or the item not as held): no recipe, no frame",
      ),
      SpendRow(
        Answered(ForItems(SaveRefused(constraint: "a_check"))),
        [],
        [982],
        [],
        [],
        False,
        "refused by the database: nothing was spent, so nothing is learned",
      ),
      SpendRow(
        Answered(store.Unavailable),
        [],
        [982],
        [],
        [],
        True,
        "unavailable: reason 8, the set unchanged, no frame",
      ),
      SpendRow(
        NotRunning,
        [],
        [982],
        [],
        [],
        True,
        "not running: reason 8, the set unchanged, no frame",
      ),
      SpendRow(
        EndedBeforeAnswer,
        [],
        [982],
        [],
        [],
        True,
        "ended before it answered: reason 8, the set unchanged, no frame",
      ),
      SpendRow(
        NoAnswerInTime,
        [],
        [982],
        [],
        [],
        True,
        "no answer in time: reason 8, the set unchanged, no frame",
      ),
    ],
    fn(row) {
      let #(state, rules, address) =
        holding(item2: recipe_item, known: row.known)
      let #(asking, asked) =
        spend_of(state:, rules:, address:, teaches: row.teaches)
      let assert [
        Ask(
          request: store.Items(request),
          kind: character_ask.Spending(gives: kind_gives, ..),
        ),
      ] =
        list.filter(asked, fn(out) {
          case out {
            Ask(..) -> True
            _ -> False
          }
        })
        as { row.why <> ": one ask of the store's items, no LearnSchematic" }
      let assert store.DeleteItem(gives:, ..) = request
        as "the last charge is the delete, with the recipes in it"
      assert gives.recipes == row.teaches && kind_gives.recipes == row.teaches
        as row.why
      assert told(asked) == [] && asking.schematics == set.from_list(row.known)
        as { row.why <> ": the set and the frames wait for the answer" }
      let #(after, outs) =
        character_rule.step(
          state: asking,
          rules:,
          now: world_entry_support.now(),
          message: character_message.Answered(row.outcome),
        )
      assert after.schematics == set.from_list(row.set_after) as row.why
      assert told(outs) == row.told as row.why
      assert row.outcome != Answered(ForItems(ItemsNotSaved)) || warned(outs:)
        as { row.why <> ": a log line says nothing was saved" }
      assert list.any(outs, fn(out) {
          case out {
            Ends(..) -> True
            _ -> False
          }
        })
        == row.ends
        as row.why
      assert list.all(outs, fn(out) {
        case out {
          Ask(..) -> False
          _ -> True
        }
      })
        as { row.why <> ": the answer asks the store nothing more" }
    },
  )
}

/// The Design's reasoning (F4): the client holds only the recipes a 0x085F told it in this
/// login, so a recipe the set lacks is one the client lacks, and a frame is right even when the
/// store held the recipe (`Learned` with nothing added); a recipe the set holds is not told
/// again, and a learn of it asks the store nothing.
pub fn an_already_stored_recipe_is_told_and_an_already_known_one_is_not_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, address) = holding(item2: recipe_item, known: [])
  let learn = fn(state, recipe) {
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Learn(
        from: address,
        tradeskill_schematic2_id: recipe,
      ),
    )
  }
  let answered = fn(state, answer) {
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Answered(Answered(ForSchematics(answer))),
    )
  }
  let #(asking, _) = learn(state, 982)
  let #(after, outs) = answered(asking, Learned(added: []))
  assert told(outs) == [982]
    as "the store holds the recipe and the set lacks it: the client lacks it too, so it is told"
  assert after.schematics == set.from_list([982])
  let #(held, outs) = learn(after, 982)
  assert told(outs) == [] && held == after
    as "a recipe the set holds asks the store nothing and writes nothing"
  assert list.all(outs, fn(out) {
    case out {
      Ask(..) -> False
      _ -> True
    }
  })
  // The same on the spend's answer: the recipe is in the store and not in the set.
  let #(with_set, rules, address) = holding(item2: recipe_item, known: [])
  let #(asking, _) = spend_of(state: with_set, rules:, address:, teaches: [982])
  let #(_, outs) =
    character_rule.step(
      state: asking,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Answered(Answered(ForItems(ItemsSaved))),
    )
  assert told(outs) == [982]
    as "the same for the combined write, whose store keeps a recipe it held"
}

/// The frame carries the schematic row's own vectorX and vectorY (TradeskillSchematic2: 0.0 on
/// every base row, non-zero on the 507 variant rows; Item2 36230 teaches the variant 1256 whose
/// vectors are (6.0, 2.0) and Item2 13025 the base 982, (0.0, 0.0)). The schema's two open
/// floats with no safe_by are checked in `schematic_learned_message_test`.
pub fn the_frame_carries_the_rows_own_vector_floats_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  list.each([#(982, 0.0, 0.0), #(1256, 6.0, 2.0)], fn(row) {
    let #(recipe, x, y) = row
    let assert Ok(table_row) =
      tradeskill_schematic2.get(tables:, id: TradeskillSchematic2Id(recipe))
      as "the fixture holds the row"
    assert table_row.vector_x == x && table_row.vector_y == y
      as "the row's vectors are the table's"
    let #(state, rules, address) = holding(item2: variant_item, known: [])
    let #(asking, _) = spend_of(state:, rules:, address:, teaches: [recipe])
    let #(_, outs) =
      character_rule.step(
        state: asking,
        rules:,
        now: world_entry_support.now(),
        message: character_message.Answered(Answered(ForItems(ItemsSaved))),
      )
    let assert [message] = framed(outs:)
    assert message.centre_x == float32.to_bits(x)
      && message.centre_y == float32.to_bits(y)
      as "the frame's two floats are the row's vectorX and vectorY"
  })
}

fn framed(outs outs: List(Out)) -> List(schematic_learned.SchematicLearned) {
  list.flat_map(outs, fn(out) {
    let frames = case out {
      ToLink(link_message.Frames(frames:)) -> frames
      character_out.ToUnit(unit_message.Copy(before:, ..)) -> before
      _ -> []
    }
    list.filter_map(frames, fn(frame) {
      case frame.message_id == frame_0x85f {
        True ->
          schematic_learned.decode(frame.body) |> result.replace_error(Nil)
        False -> Error(Nil)
      }
    })
  })
}

fn warned(outs outs: List(Out)) -> Bool {
  list.any(outs, fn(out) {
    case out {
      Log(level: LogWarning, ..) -> True
      _ -> False
    }
  })
}

// ---------------------------------------------------------------------------------------------
// The type 44 achievements a learned recipe is owed to
// ---------------------------------------------------------------------------------------------

/// The base recipe of Item2 13025 and the variant of Item2 36230.
const base_recipe = 982

const variant_recipe = 1256

/// The type 44 achievement of these tests: bit 0 is the base recipe and bit 1 the variant.
fn pair() -> achievement_support.Listed {
  achievement_support.schematic_listing(id: 20_001, schematics: [
    base_recipe,
    variant_recipe,
  ])
}

/// The end of an input.
fn end_of_input() -> character_message.Message {
  loot.end_of_input()
}

/// The store's answer to a learn.
fn learned_answer(
  answer answer: store.SchematicsAnswer,
) -> character_message.Message {
  character_message.Answered(Answered(ForSchematics(answer)))
}

type Owing {
  Owing(
    answer: store.SchematicsAnswer,
    held: Bool,
    owed: List(achievement_earn.Subject),
    changes: List(HeldAchievement),
    why: String,
  )
}

/// The learn's answer owes the recipe to the achievements that list it when the store added it or
/// already held it (a marked server guess, so a recipe the set missed still ticks); a character
/// another login holds, a refusal and a recipe the set already holds owe nothing. The answer owes
/// and asks nothing: the end of the input takes it.
pub fn a_learn_owes_the_schematic_when_the_store_added_it_or_already_held_it_and_not_when_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [pair()])
  let owed = [achievement_earn.Schematic(base_recipe)]
  let ticked = [achievement_support.ticked(id: 20_001, word_a: 1)]
  list.each(
    [
      Owing(
        Learned(added: [base_recipe]),
        False,
        owed,
        ticked,
        "added: the recipe is owed",
      ),
      Owing(
        Learned(added: []),
        False,
        owed,
        ticked,
        "stored before: owed too, the set lacking a recipe the store held",
      ),
      Owing(
        NotHeld,
        False,
        [],
        [],
        "NotHeld: a later login holds the character",
      ),
      Owing(
        SchematicRefused(constraint: "a_check"),
        False,
        [],
        [],
        "SchematicRefused: nothing was learned",
      ),
      Owing(
        Learned(added: [base_recipe]),
        True,
        [],
        [],
        "a recipe the set already holds when the answer comes owes nothing",
      ),
    ],
    fn(row) {
      let #(state, rules, address) =
        holding_on(tables:, item2: recipe_item, known: [])
      let #(asking, _) =
        driver.steps(state:, rules:, messages: [
          character_message.Learn(
            from: address,
            tradeskill_schematic2_id: base_recipe,
          ),
        ])
      assert asking.achievements_owed == []
        as { row.why <> ": the ask owes nothing before its answer" }
      let answering = case row.held {
        True ->
          character.State(..asking, schematics: set.from_list([base_recipe]))
        False -> asking
      }
      let #(answered, outs) =
        driver.steps(state: answering, rules:, messages: [
          learned_answer(answer: row.answer),
        ])
      assert answered.achievements_owed == row.owed as row.why
      assert driver.achievement_saves(outs:) == []
        as { row.why <> ": the answer asks no save, the end of the input does" }
      assert answered.asking == None as row.why
      let #(drained, drain) =
        driver.steps(state: answered, rules:, messages: [end_of_input()])
      assert driver.achievement_saves(outs: drain)
        == driver.achievement_saves_for(
          state: answered,
          rules:,
          changes: row.changes,
        )
        as { row.why <> ": the end of the input saves what is owed" }
      assert drained.achievements_owed == []
        as { row.why <> ": and the queue is empty" }
      assert drained.asking
        == case row.changes {
          [] -> None
          changes -> Some(SavingAchievements(changes:))
        }
        as {
          row.why
          <> ": the character waits for the save's answer only if it asked"
        }
    },
  )
}

type Teaching {
  Teaching(
    known: List(Int),
    answer: store.ItemsAnswer,
    owed: List(achievement_earn.Subject),
    changes: List(HeldAchievement),
    told: List(Int),
    why: String,
  )
}

/// A saved spend that teaches two recipes owes each recipe the set lacked, once, and the end of the
/// input takes both in one ask; a recipe the set held is not owed, and a spend that is not saved
/// teaches and owes nothing.
pub fn a_spend_that_teaches_two_schematics_owes_each_one_a_slot_names_and_drains_once_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [pair()])
  list.each(
    [
      Teaching(
        [],
        ItemsSaved,
        [
          achievement_earn.Schematic(base_recipe),
          achievement_earn.Schematic(variant_recipe),
        ],
        [
          achievement_support.held(
            id: 20_001,
            word_a: 3,
            completed: world_entry_support.filetime,
          ),
        ],
        [base_recipe, variant_recipe],
        "two new recipes: each is owed and the one entry completes at the input's time",
      ),
      Teaching(
        [base_recipe],
        ItemsSaved,
        [achievement_earn.Schematic(variant_recipe)],
        [achievement_support.ticked(id: 20_001, word_a: 2)],
        [variant_recipe],
        "one held and one new: only the new one is owed",
      ),
      Teaching(
        [],
        ItemsNotSaved,
        [],
        [],
        [],
        "not saved: no recipe is taught, so none is owed",
      ),
    ],
    fn(row) {
      let #(state, rules, address) =
        holding_on(tables:, item2: recipe_item, known: row.known)
      let #(asking, _) =
        spend_of(state:, rules:, address:, teaches: [
          base_recipe,
          variant_recipe,
        ])
      assert asking.achievements_owed == []
        as { row.why <> ": the ask owes nothing before its answer" }
      let #(answered, outs) =
        driver.steps(state: asking, rules:, messages: [
          loot.answered(row.answer),
        ])
      assert told(outs) == row.told as row.why
      assert answered.achievements_owed == row.owed as row.why
      assert driver.achievement_saves(outs:) == []
        as { row.why <> ": the answer asks no save, the end of the input does" }
      let #(drained, drain) =
        driver.steps(state: answered, rules:, messages: [end_of_input()])
      assert driver.achievement_saves(outs: drain)
        == driver.achievement_saves_for(
          state: answered,
          rules:,
          changes: row.changes,
        )
        as { row.why <> ": one ask holds every change" }
      assert drained.achievements_owed == []
        as { row.why <> ": and the queue is empty" }
    },
  )
}

/// A recipe no slot names is not owed on either route, when the tables hold a type 44 row of
/// other recipes and when they hold none: the queue holds only the recipe a slot names, the
/// connection fires a completion only for that one, and the end of the input asks nothing for the
/// other.
pub fn a_schematic_no_slot_names_owes_nothing_and_asks_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  // The achievement names the base recipe only; the variant is learned beside it on each route.
  let named = [achievement_earn.Schematic(base_recipe)]
  let learns = fn(tables, route, owed, changes) {
    let #(state, rules, address) =
      holding_on(tables:, item2: recipe_item, known: [])
    let after = case route {
      "learn" ->
        list.fold([base_recipe, variant_recipe], state, fn(state, recipe) {
          let #(asking, _) =
            driver.steps(state:, rules:, messages: [
              character_message.Learn(
                from: address,
                tradeskill_schematic2_id: recipe,
              ),
            ])
          driver.steps(state: asking, rules:, messages: [
            learned_answer(answer: Learned(added: [recipe])),
          ]).0
        })
      _ -> {
        let #(spending, _) =
          spend_of(state:, rules:, address:, teaches: [
            base_recipe,
            variant_recipe,
          ])
        driver.steps(state: spending, rules:, messages: [
          loot.answered(ItemsSaved),
        ]).0
      }
    }
    assert after.schematics == set.from_list([base_recipe, variant_recipe])
      as { route <> ": both recipes are learned" }
    assert after.achievements_owed == owed
      as { route <> ": only a recipe a slot names is owed" }
    assert character.owes_completion(state: after) == { owed != [] }
      as {
        route
        <> ": the connection fires a completion only when something is owed"
      }
    let #(drained, outs) =
      driver.steps(state: after, rules:, messages: [end_of_input()])
    assert driver.achievement_saves(outs:)
      == driver.achievement_saves_for(state: after, rules:, changes:)
      as { route <> ": the end of the input asks only for what a slot names" }
    assert drained.achievements_owed == [] as route
  }
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.schematic_listing(id: 20_001, schematics: [base_recipe]),
  ])
  let met = [achievement_support.met(id: 20_001)]
  learns(tables, "learn", named, met)
  learns(tables, "spend", named, met)
  // A type 44 row that names neither recipe.
  use other <- achievement_support.with_listed(listed: [
    achievement_support.schematic_listing(id: 20_001, schematics: [recipe]),
  ])
  learns(other, "learn", [], [])
  learns(other, "spend", [], [])
  // The fixture, which holds no type 44 row.
  learns(fixture_tables.shared(), "learn", [], [])
  learns(fixture_tables.shared(), "spend", [], [])
}

/// One input in which the character learns `recipe` (the learn, the store's answer, the end of the
/// input and the answer to the save): the state it leaves, the changes the save asked for and the
/// updates its answer wrote.
fn learned_in_an_input(
  state state: State,
  rules rules: character_settings.Rules,
  address address: UnitAddress,
  recipe recipe: Int,
) -> #(State, List(HeldAchievement), List(AchievementUpdate)) {
  let #(waiting, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.Learn(from: address, tradeskill_schematic2_id: recipe),
      learned_answer(answer: Learned(added: [recipe])),
      end_of_input(),
    ])
  let assert [
    Ask(
      request: store.Achievements(store.SaveAchievements(changes:, ..)),
      kind: SavingAchievements(..),
    ),
  ] = driver.achievement_saves(outs:)
    as "the end of the input asks the store once to save the achievements"
  let #(saved, answer_outs) =
    driver.steps(state: waiting, rules:, messages: [
      driver.an_achievements_answer(answer: store.AchievementsSaved),
    ])
  #(saved, changes, loot.achievement_updates(outs: answer_outs))
}

/// Two learns of the two recipes of one achievement, one in each input: the first leaves the entry
/// part way, with the time 0, and the second completes it with the FILETIME of the input that
/// drains it. Each save's answer sends one 0xAF of the whole entry.
pub fn two_learns_in_two_inputs_leave_the_entry_part_way_and_then_complete_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [pair()])
  let #(state, rules, address) =
    holding_on(tables:, item2: recipe_item, known: [])
  let part_way = achievement_support.ticked(id: 20_001, word_a: 1)
  let complete =
    achievement_support.held(
      id: 20_001,
      word_a: 3,
      completed: world_entry_support.filetime,
    )
  let #(first, first_changes, first_updates) =
    learned_in_an_input(state:, rules:, address:, recipe: base_recipe)
  assert first_changes == [part_way]
    as "the first input asks for the entry with the base recipe's bit and the time 0"
  assert first.achievements == [part_way] as "the entry is held part way"
  assert first_updates == [achievement_support.update_of(entries: [part_way])]
    as "one 0xAF sends the part-way entry"
  let #(second, second_changes, second_updates) =
    learned_in_an_input(state: first, rules:, address:, recipe: variant_recipe)
  assert second_changes == [complete]
    as "the second input asks for both bits and the input's FILETIME"
  assert second.achievements == [complete] as "the entry is held complete"
  assert second_updates == [achievement_support.update_of(entries: [complete])]
    as "one 0xAF sends the whole entry, replacing the part-way one"
  assert complete.completed_filetime != 0 as "the completion time is not 0"
}
