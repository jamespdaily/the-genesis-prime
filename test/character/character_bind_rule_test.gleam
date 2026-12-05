//// How a bind ends, from the unit's `Bind` to the client's 0x016D (`character_ask` `Binding`,
//// `character_rule`). Expected values come from these places.
//// - `interaction.kind_4.offer` (`0x14045b830`): the client offers the bind only for a bind point
////   other than the one it holds, so a bind of the held id is one the client never sends: it asks
////   the store nothing and writes nothing.
//// - `opcode.0x16d` (`0x1403cbb10`): the client takes the id when 0x016D arrives and the
////   server writes it once the bind is stored, so a bind that is not stored is not told; the
////   body is the 16-bit id, little-endian.
//// - The bind is one fenced store statement (`save_bind_point.sql`): the id is the character's
////   only at `BindSaved`, so the state and the frame change at that answer alone. A newer login
////   that holds the character (`BindNotHeld`) or an id the database refused changes nothing,
////   tells nothing and play goes on; an unanswered write may have committed, so the connection
////   ends as it does for a learned recipe (the next entry reads the stored id).
//// - `opcode.0x17b` and `lua.RecallFrame.RefreshDefaultCommand`: the Recall frame shows its
////   button only while `HasBindPoint()` holds, and redraws on the client's AbilityBookChange,
////   which no bind raises; 0x017B raises it, and changes nothing for a base the book holds at
////   the tier given. Spell4 8568 is the tier 1 row of Spell4Base 7575, the Recall Ability item.
////   What the retail server sent after a bind is not known (guess: the 0x017B after the 0x016D,
////   in action set 0, activated).
//// - BindPoint 6 is in the committed rows (the fixture's).

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{
  Answered, Binding, EndedBeforeAnswer, StoppedWaiting,
}
import genesis_prime/character/character_rule.{
  type Out, Ask, Ends, Log, StopsWaiting, ToUnit,
}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/spell_update.{SpellUpdate}
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogError, LogWarning}
import genesis_prime/platform/store/store.{
  BindNotHeld, BindRefused, BindSaved, ForBind,
}
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import tools/owned_test

const the_point = 6

const frame_0x16d = 0x016D

const frame_0x17b = 0x017B

/// A medic at the world's start, holding this bind point.
fn holding(bind_point_id bind_point_id: Int) -> #(State, character_rule.Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  #(character.State(..player.character, bind_point_id:), rules)
}

fn bound_at(
  state state: State,
  rules rules: character_rule.Rules,
  bind_point_id bind_point_id: Int,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Bind(from: state.unit, bind_point_id:),
  )
}

pub fn a_bind_to_the_held_bind_point_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding(bind_point_id: the_point)
  let #(after, outs) = bound_at(state:, rules:, bind_point_id: the_point)
  assert after == state
    as "the bind point the character holds is already its own"
  assert after.asking == None as "no ask is waiting"
  assert list.filter(outs, fn(out) {
      case out {
        Ask(..) -> True
        _ -> False
      }
    })
    == []
    as "the store is asked nothing"
  assert driver.written_ids(outs) == []
    as "opcode.0x16d: the client is told nothing"
}

pub fn a_bind_asks_the_store_then_tells_the_client_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding(bind_point_id: 0)
  let #(asking, asked) = bound_at(state:, rules:, bind_point_id: the_point)
  assert asked
    == [
      Ask(
        request: store.Bind(store.SaveBindPoint(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          save_sequence: state.saves.save_sequence + 1,
          bind_point_id: the_point,
        )),
        kind: Binding(bind_point_id: the_point),
      ),
    ]
    as "a bind of a point the character does not hold asks the store to save it, in the login's epoch and the next save number"
  assert asking.asking == Some(Binding(bind_point_id: the_point))
    as "the ask waits for its answer"
  assert asking.bind_point_id == 0
    as "the id changes only at the answer: the client is not told a bind the store has not made"
  assert asking.saves.save_sequence == state.saves.save_sequence + 1
    as "the save took the next number"
  let answers = fn(outcome) {
    character_rule.step(
      state: asking,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Answered(outcome),
    )
  }
  let #(saved, told) = answers(Answered(ForBind(BindSaved)))
  assert saved.bind_point_id == the_point
    as "BindSaved: the id is the character's"
  assert saved.asking == None as "and the ask is over"
  assert list.filter(driver.written_ids(told), fn(id) { id == frame_0x16d })
    == [frame_0x16d]
    as "BindSaved: the client is told once, with 0x016D"
  assert bodies_of(frames: written_frames(outs: told), message_id: frame_0x16d)
    == [<<the_point, 0>>]
    as "opcode.0x16d: the body is the 16-bit id, low byte first"
  assert list.filter(told, fn(out) {
      case out {
        character_rule.ToLink(_) -> False
        _ -> True
      }
    })
    == [ToUnit(unit_message.BindHeld(from: state.address))]
    as "the unit is told the character holds a bind point, and nothing else follows the frames"
  assert list.first(told)
    == Ok(ToUnit(unit_message.BindHeld(from: state.address)))
    as "the unit holds the bind point before the client can press the Recall item (the tell goes before the frames)"
  let unchanged = fn(outcome, others) {
    let #(after, outs) = answers(outcome)
    assert after.bind_point_id == 0 as "the id is not taken"
    assert after.asking == None as "the ask is over"
    assert driver.written_ids(outs) == [] as "no frame is written"
    assert outs == others as "and these lines are all"
  }
  unchanged(Answered(ForBind(BindNotHeld)), [
    Log(
      level: LogWarning,
      text: "the bind at the bind point 6 changed nothing: a later login or a newer save holds the character",
    ),
  ])
  unchanged(Answered(ForBind(BindRefused(constraint: "a_check"))), [
    Log(
      level: LogError,
      text: "the database refused the bind point 6 by the constraint a_check; nothing was bound",
    ),
  ])
  unchanged(Answered(store.Unavailable), [
    Ends(
      level: LogError,
      text: "the bind at the bind point 6: the store is unavailable",
    ),
  ])
  unchanged(EndedBeforeAnswer, [
    Ends(
      level: LogError,
      text: "the bind at the bind point 6: the store ended before it answered",
    ),
  ])
  let #(stopped, outs) = answers(StoppedWaiting)
  assert stopped.bind_point_id == 0 && outs == [StopsWaiting]
    as "a stopping server ends the wait with no frame"
}

pub fn a_live_bind_is_followed_by_the_message_that_shows_the_recall_frame_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding(bind_point_id: 0)
  let #(asking, _) = bound_at(state:, rules:, bind_point_id: the_point)
  let #(_, told) =
    character_rule.step(
      state: asking,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Answered(Answered(ForBind(BindSaved))),
    )
  assert driver.written_ids(told) == [frame_0x16d, frame_0x17b]
    as "the 0x016D that holds the bind point, then the 0x017B that makes the client redraw the Recall frame, and nothing else"
  assert list.map(
      bodies_of(frames: written_frames(outs: told), message_id: frame_0x17b),
      spell_update.decode,
    )
    == [
      Ok(SpellUpdate(
        spell4_base_id: 7575,
        tier: 1,
        action_set_index: 0,
        activated: 1,
      )),
    ]
    as "the 0x017B repeats the Recall Ability item's tier 1, active, in set 0: the base the book already holds at that tier, so nothing changes but the redraw"
  // A bind to the point already held is one the client never sends: no frame follows it.
  let #(held, _) = holding(bind_point_id: the_point)
  let #(_, unchanged) = bound_at(state: held, rules:, bind_point_id: the_point)
  assert driver.written_ids(unchanged) == []
    as "a bind to the held point tells nothing, the 0x017B included"
}

/// The frames the outs write, in order.
fn written_frames(outs outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      character_rule.ToLink(link_message.Frames(frames:)) -> frames
      _ -> []
    }
  })
}

/// The bodies of the frames with this message id, in order.
fn bodies_of(
  frames frames: List(Frame),
  message_id message_id: Int,
) -> List(BitArray) {
  frames
  |> list.filter(fn(frame) { frame.message_id == message_id })
  |> list.map(fn(frame) { frame.body })
}
