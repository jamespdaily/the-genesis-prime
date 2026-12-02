//// How the character's learn of a crafting recipe ends, by what the store or the shell answers
//// (`character_ask` `Learning`, `character_rule`). Expected values come from these places.
//// - 0x085F is written once, on `Added` (`opcode.0x85f`). A recipe the store already holds is added
////   to the set and told nothing; a frame would be right there, which the step that combines the
////   spend and the learn decides.
//// - An unanswered write may or may not have committed, so the set and the client are not told:
////   the connection ends with reason 8 and the next entry reads the rows (the death table of the
////   learn's design); a stopping server ends the wait with no frame.
//// - TradeskillSchematic2 row 374 is in the committed rows.

import character/world_entry_support
import genesis_prime/character/character_ask.{
  Answered, EndedBeforeAnswer, NoAnswerInTime, NotRunning, StoppedWaiting,
}
import genesis_prime/character/character_rule.{
  type Out, Ask, Ends, Log, StopsWaiting, ToLink,
}
import genesis_prime/character/message as character_message
import genesis_prime/platform/step/step.{LogDebug, LogError, LogWarning}
import genesis_prime/platform/store/store.{
  Added, AlreadyStored, ForSchematics, NotHeld, SchematicRefused,
}
import gleam/list
import gleam/option.{None}
import gleam/set
import support/character_rule_driver_support as driver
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
        [],
        [
          Log(
            level: LogDebug,
            text: "the recipe 374 was already stored: the character learned it before, and the answer was not seen",
          ),
        ],
        "AlreadyStored: the set, no frame",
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
