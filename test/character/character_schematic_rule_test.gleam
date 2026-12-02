//// How the character's learn of a crafting recipe ends, by what the store or the shell answers
//// (`character_ask` `Learning`, `character_rule`). Expected values come from these places.
//// - 0x085F is written once for each recipe the character's set lacked, on `Added` and on
////   `AlreadyStored` (`opcode.0x85f`). The client's learned list holds only what a 0x085F told it
////   in this login, because the server sends no login list (0x856), so a recipe the set lacks is
////   one the client lacks, whether or not the store holds it; a recipe the set holds is told
////   nothing, because the set holds only recipes this login told the client or the entry loaded,
////   and a second frame would double the client's entry (it appends with no check, 0x140003460).
//// - A use of a recipe item saves the spend and the recipes in one store request
////   (`Spending.teaches`): the set and the frames change at `ItemsSaved` alone.
//// - An unanswered write may or may not have committed, so the set and the client are not told:
////   the connection ends with reason 8 and the next entry reads the rows (the death table of the
////   learn's design); a stopping server ends the wait with no frame.
//// - TradeskillSchematic2 row 374 is in the committed rows.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{
  Answered, EndedBeforeAnswer, NoAnswerInTime, NotRunning, StoppedWaiting,
}
import genesis_prime/character/character_rule.{
  type Out, Ask, Ends, Log, StopsWaiting, ToLink,
}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/float32
import genesis_prime/data/message/schematic_learned
import genesis_prime/data/table/id.{TradeskillSchematic2Id}
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/link/message as link_message
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{LogDebug, LogError, LogWarning}
import genesis_prime/platform/store/store.{
  Added, AlreadyStored, ForItems, ForSchematics, ItemsNotSaved, ItemsSaved,
  NotHeld, SaveRefused, SchematicRefused,
}
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None}
import gleam/result
import gleam/set
import shared/item/item_charge_support as support_items
import simplifile
import support/character_rule_driver_support as driver
import support/facts_support
import support/fixture_tables
import tools/message_generator
import tools/message_schema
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
        Answered(ForSchematics(Added)),
        True,
        [frame_0x85f],
        [],
        "Added: the set and one 0x85F",
      ),
      Row(
        Answered(ForSchematics(AlreadyStored)),
        True,
        [frame_0x85f],
        [
          Log(
            level: LogDebug,
            text: "the recipe 374 was already stored: the character learned it before, and the answer was not seen; the client may not hold it, so it is told",
          ),
        ],
        "AlreadyStored: the set and one 0x85F, because the client holds only what this login told it",
      ),
      Row(
        Answered(store.Unavailable),
        False,
        [],
        ends("was unavailable"),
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
            ToLink(..) -> False
            _ -> True
          }
        })
        == row.others
        as row.why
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
) -> #(State, character_rule.Rules, UnitAddress) {
  let tables = fixture_tables.shared()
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
  #(
    state,
    world_entry_support.character_rules(character: played, tables:),
    entered.address,
  )
}

/// The schematic ids of the 0x085F frames the outs hand on, in order, whether the character
/// writes them to the link or gives them to the unit to write first (an items copy's `before`).
fn told(outs outs: List(Out)) -> List(Int) {
  list.flat_map(outs, fn(out) {
    let frames = case out {
      ToLink(link_message.Frames(frames:)) -> frames
      character_rule.ToUnit(unit_message.Copy(before:, ..)) -> before
      _ -> []
    }
    list.filter_map(frames, fn(frame) {
      case frame.message_id == frame_0x85f {
        True ->
          schematic_learned.decode(frame.body)
          |> result.map(fn(message) { message.tradeskill_schematic2_id })
          |> result.replace_error(Nil)
        False -> Error(Nil)
      }
    })
  })
}

fn spend_of(
  state state: State,
  rules rules: character_rule.Rules,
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
      teaches:,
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
          kind: character_ask.Spending(teaches: kind_teaches, ..),
        ),
      ] =
        list.filter(asked, fn(out) {
          case out {
            Ask(..) -> True
            _ -> False
          }
        })
        as { row.why <> ": one ask of the store's items, no LearnSchematic" }
      let assert store.DeleteItem(learn:, ..) = request
        as "the last charge is the delete, with the recipes in it"
      assert learn == row.teaches && kind_teaches == row.teaches as row.why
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
/// store held the recipe (`AlreadyStored`); a recipe the set holds is not told again, and a
/// learn of it asks the store nothing.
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
  let #(after, outs) = answered(asking, AlreadyStored)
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
/// vectors are (6.0, 2.0) and Item2 13025 the base 982, (0.0, 0.0)).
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
    assert message.field_3 == float32.to_bits(x)
      && message.field_4 == float32.to_bits(y)
      as "the frame's two floats are the row's vectorX and vectorY"
  })
  // The schema keeps the two floats open (the client's reader of them was not traced) and gives
  // them no safe_by.
  let assert Ok(text) = simplifile.read(message_generator.schema_path)
    as "the schema is readable"
  let assert Ok(schema) = message_schema.parse(text) as "the schema parses"
  let assert Ok(message) =
    list.find(schema.messages, fn(message) {
      message.name == "schematic_learned"
    })
    as "the schema holds 0x085F"
  let floats =
    list.filter(message.fields, fn(field) {
      field.name == "field_3" || field.name == "field_4"
    })
  assert list.length(floats) == 2
  assert list.all(floats, fn(field) {
    option.is_some(field.open) && field.safe_by == None
  })
    as "both floats carry the open question and no safe_by"
}

fn framed(outs outs: List(Out)) -> List(schematic_learned.SchematicLearned) {
  list.flat_map(outs, fn(out) {
    let frames = case out {
      ToLink(link_message.Frames(frames:)) -> frames
      character_rule.ToUnit(unit_message.Copy(before:, ..)) -> before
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
