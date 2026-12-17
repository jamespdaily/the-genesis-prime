//// Two connections of the game connection's rule (`genesis_prime/connection/connection`) hand
//// each other the friend invite: the sender's connection watches the invitee's and tells it the
//// invite, the invitee's connection holds it, shows it, times it out and tells the sender the
//// outcome. The tests drive the two states by hand and carry each tell from one to the other,
//// as the host does.
//// Expected values come from these places.
//// - `opcode.0x3ba`, `opcode.0x3bb`, `opcode.0x3bc`, `opcode.0x3c4`: the client's list of invites
////   shows what a 0x03BA gave and loses it to a 0x03BB; the answer is a 0x03BC with the invite id
////   and 2 for a decline; the sender's result is a 0x03C4 with the result number
////   (`lua.FriendshipLib.FriendshipResult`: 2 declined, 4 player offline, 8 timed out, 17 invited).
//// - The invite is held by the invitee's connection and its timer is that connection's: no
////   fixed wait is made, the test fires the timer the connection started.
//// - A tell of the invite reaches the invitee's connection whatever place its player is in; a
////   map change leaves the invite, its timer and its id counter as they were.
//// - A camp closes what the connection holds (the invitee's 0x03BB and result 4 for the sender)
////   and drops what it sent (the watch is released, nothing is written to the sender's client).

import genesis_prime/character/friendship/friend_invite
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/friendship_invite_removed
import genesis_prime/data/message/friendship_invites_received
import genesis_prime/data/message/friendship_result
import genesis_prime/platform/socket/exchange.{FromStore} as connection_exchange
import genesis_prime/platform/step/step.{
  type ConnectionStep, OwnEffect, OwnEvent, TimerFired, Unwatch, Watch,
  WatchEnded, WatchId, Woken,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/friendship/friend_tell.{type Tell as FriendTell}
import genesis_prime/unit/exchange.{type Request}
import gleam/list
import support/connection_rule_support as rule_support
import support/friend_invite_support as invites_support
import support/friendship_support
import support/game_connection_support as support
import support/message_support
import tools/owned_test

/// The character that sends the invites: the tests' player.
fn sender_in_world() -> game_connection.State {
  support.in_world()
}

/// The character that is invited: a second character in the world, named "Cd Ef".
fn invitee_in_world() -> game_connection.State {
  support.entered_as(
    store.Character(
      ..support.world_character(),
      character_id: store.character_id(43),
      name: "Cd Ef",
    ),
  ).0
}

/// The friend tells the step sends, in order: to a watched connection or to one by id.
fn tells_of(taken taken: ConnectionStep(Request)) -> List(FriendTell) {
  list.filter_map(rule_support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.TellWatched(
        request: connection_exchange.AskGame(exchange.TellFriend(tell)),
        ..,
      ))
      | OwnEffect(step.Tell(
          request: connection_exchange.AskGame(exchange.TellFriend(tell)),
          ..,
        )) -> Ok(tell)
      OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop ->
        Error(Nil)
    }
  })
}

/// The watch numbers the step releases.
fn unwatched(taken taken: ConnectionStep(Request)) -> List(Int) {
  list.filter_map(rule_support.effects_of(taken), fn(effect) {
    case effect {
      Unwatch(watch: WatchId(number)) -> Ok(number)
      OwnEffect(_) | Watch(..) | step.Log(..) | step.Stop -> Error(Nil)
    }
  })
}

/// The invite ids the step writes in 0x03BB frames, in order.
fn removed_ids(taken taken: ConnectionStep(Request)) -> List(Int) {
  list.map(
    support.decoded(
      support.written(taken:),
      friendship_invite_removed.message_id,
      friendship_invite_removed.decode,
    ),
    fn(removed) { removed.invite_id },
  )
}

/// The result number of each 0x03C4 the step writes, in order.
fn results_of(taken taken: ConnectionStep(Request)) -> List(Int) {
  list.map(
    support.decoded(
      support.written(taken:),
      friendship_result.message_id,
      friendship_result.decode,
    ),
    fn(sent) { sent.result },
  )
}

/// The invite ids the step shows the client in 0x03BA frames, in order.
fn shown_ids(taken taken: ConnectionStep(Request)) -> List(Int) {
  list.flat_map(
    support.decoded(
      support.written(taken:),
      friendship_invites_received.message_id,
      friendship_invites_received.decode,
    ),
    fn(received) { list.map(received.invites, fn(invite) { invite.invite_id }) },
  )
}

/// The tell a connection receives from its friend.
fn delivered(
  state state: game_connection.State,
  tell tell: FriendTell,
) -> #(game_connection.State, ConnectionStep(Request)) {
  support.feed(state:, event: OwnEvent(Woken(exchange.SentByFriend(tell:))))
}

/// The sender's client adds "Cd Ef" as a friend (type 0, the note "Hi"); the find is answered
/// with the character 43. Gives the sender after it and the step that sent the invite.
fn invites(
  sender sender: game_connection.State,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(sender, finding) =
    support.read(
      state: sender,
      bytes: friendship_support.client_bytes(
        message: friendship_support.message(
          name: "Cd Ef",
          realm_name: "",
          number: 0,
          note: "Hi",
        ),
      ),
    )
  assert support.written_ids(finding) == []
    as "nothing is written before the find has answered"
  support.answer(
    state: sender,
    taken: finding,
    outcome: step.Answer(
      FromStore(
        store.ForFriendships(answer: store.CharacterFound(
          character_id: store.character_id(43),
          name: "Cd Ef",
        )),
      ),
    ),
  )
}

/// The one invite tell a step sends.
fn the_invite(taken taken: ConnectionStep(Request)) -> FriendTell {
  let assert [tell] = tells_of(taken:) as "the step sends one tell: the invite"
  tell
}

/// The sender and invitee after the invite is sent, held and told held: the sender, the invitee
/// and the step on the invitee that held it.
fn invited() -> #(
  game_connection.State,
  game_connection.State,
  ConnectionStep(Request),
) {
  let #(sender, sending) = invites(sender: sender_in_world())
  let #(invitee, holding) =
    delivered(state: invitee_in_world(), tell: the_invite(taken: sending))
  let assert [held] = tells_of(taken: holding)
    as "the invitee tells the sender the invite is held"
  let #(sender, told) = delivered(state: sender, tell: held)
  assert results_of(taken: told) == [invites_support.friend_invited]
    as "the sender's client is told the friend was invited"
  #(sender, invitee, holding)
}

/// The decline the client sends for the invite `id`: a 0x03BC with the answer 2.
fn decline_bytes(id id: Int) -> BitArray {
  support.keyed_world_message(
    message_id: 0x03BC,
    body: message_support.packed([#(64, id), #(3, 2)]),
  )
}

pub fn game_connection_friend_invite_decline_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(sender, sending) = invites(sender: sender_in_world())
  assert support.written_ids(sending) == []
    as "the sender's client is told nothing until the other connection answers"
  let assert [Watch(watch: WatchId(watch), ..), ..] =
    rule_support.effects_of(sending)
    as "the sender's connection watches the invitee's"
  assert watch == invites_support.first_watch
    as "the first watch of the invites is the first of their range"
  let #(invitee, holding) =
    delivered(state: invitee_in_world(), tell: the_invite(taken: sending))
  assert shown_ids(taken: holding) == [invites_support.first_invite_id]
    as "the invitee's client is shown the invite with the first id"
  assert list.map(support.timers_started(taken: holding), fn(started) {
      started.1
    })
    == [friend_invite.timeout_ms]
    as "its timer is started for the timeout"
  let assert [held] = tells_of(taken: holding)
    as "the invitee tells the sender the invite is held"
  let #(sender, told) = delivered(state: sender, tell: held)
  assert results_of(taken: told) == [invites_support.friend_invited]
    as "the sender's client is told the friend was invited"
  let #(_, declining) =
    support.read(
      state: invitee,
      bytes: decline_bytes(id: invites_support.first_invite_id),
    )
  assert removed_ids(taken: declining) == [invites_support.first_invite_id]
    as "the invitee's client loses the invite"
  assert rule_support.timers_cancelled(declining)
    == [connection_state.invite_timer(invite: invites_support.first_invite_id)]
    as "its timer is cancelled"
  let assert [refused] = tells_of(taken: declining)
    as "the invitee tells the sender"
  let #(_, refusal) = delivered(state: sender, tell: refused)
  assert results_of(taken: refusal) == [invites_support.declined]
    as "the sender's client is told the invite was declined"
  assert unwatched(taken: refusal) == [watch]
    as "the sender's connection releases the watch"
}

pub fn game_connection_friend_invite_timeout_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(sender, invitee, holding) = invited()
  let assert [#(timer, after_ms)] = support.timers_started(taken: holding)
    as "the invitee's connection started one timer"
  assert after_ms == friend_invite.timeout_ms as "for the timeout"
  let #(_, timing_out) =
    support.feed(state: invitee, event: OwnEvent(TimerFired(timer:)))
  assert removed_ids(taken: timing_out) == [invites_support.first_invite_id]
    as "the invitee's client loses the invite"
  let assert [refused] = tells_of(taken: timing_out)
    as "the invitee tells the sender"
  let #(_, refusal) = delivered(state: sender, tell: refused)
  assert results_of(taken: refusal) == [invites_support.invite_timed_out]
    as "the sender's client is told the invite timed out"
  let #(_, again) =
    support.feed(state: invitee_in_world(), event: OwnEvent(TimerFired(timer:)))
  assert support.written_ids(again) == [] && tells_of(taken: again) == []
    as "a timer of an invite the connection does not hold writes and tells nothing"
}

pub fn game_connection_friend_invite_target_logs_out_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(sender, sending) = invites(sender: sender_in_world())
  let assert [Watch(watch: WatchId(watch), ..), ..] =
    rule_support.effects_of(sending)
    as "the sender's connection watches the invitee's"
  let #(sender, ended) =
    support.feed(state: sender, event: WatchEnded(WatchId(watch), step.Crashed))
  assert results_of(taken: ended) == [invites_support.player_offline]
    && !rule_support.stops(ended)
    as "the invitee's connection ended: the sender's client is told the player is offline and the connection goes on"
  let #(_, again) =
    support.feed(state: sender, event: WatchEnded(WatchId(watch), step.Crashed))
  assert results_of(taken: again) == []
    as "the same end again tells the client nothing more"
}

pub fn game_connection_friend_invite_target_changes_map_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(sender, invitee, holding) = invited()
  let assert [#(timer, _)] = support.timers_started(taken: holding)
    as "the invitee's connection started one timer"
  let #(dead, _) =
    support.killed(support.watched_by(state: invitee, viewers: [2]))
  let #(invitee, _) = support.at_the_holocrypt_from(dead:)
  let #(_, timing_out) =
    support.feed(state: invitee, event: OwnEvent(TimerFired(timer:)))
  assert removed_ids(taken: timing_out) == [invites_support.first_invite_id]
    as "the timer still fires once after the map change and removes the invite"
  let assert [refused] = tells_of(taken: timing_out) as "and tells the sender"
  let #(_, refusal) = delivered(state: sender, tell: refused)
  assert results_of(taken: refusal) == [invites_support.invite_timed_out]
    as "the sender is told the invite timed out"
}

pub fn game_connection_friend_invite_sender_changes_map_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(sender, sending) = invites(sender: sender_in_world())
  let assert [Watch(watch: WatchId(watch), ..), ..] =
    rule_support.effects_of(sending)
    as "the sender's connection watches the invitee's"
  let #(dead, _) =
    support.killed(support.watched_by(state: sender, viewers: [2]))
  let #(sender, _) = support.at_the_holocrypt_from(dead:)
  let #(_, holding) =
    delivered(state: invitee_in_world(), tell: the_invite(taken: sending))
  let assert [held] = tells_of(taken: holding)
    as "the invitee tells the sender the invite is held"
  let #(sender, told) = delivered(state: sender, tell: held)
  assert results_of(taken: told) == [invites_support.friend_invited]
    as "the reply reaches the sender after its map change"
  let #(_, ended) =
    support.feed(state: sender, event: WatchEnded(WatchId(watch), step.Crashed))
  assert results_of(taken: ended) == [invites_support.player_offline]
    && !rule_support.stops(ended)
    as "the later end of the watch tells the sender the player is offline and does not end the connection"
}

pub fn game_connection_friend_invite_target_camps_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(sender, invitee, holding) = invited()
  let assert [#(timer, _)] = support.timers_started(taken: holding)
    as "the invitee's connection started one timer"
  let #(_, steps) = support.camp_steps(state: invitee)
  assert list.flat_map(steps, fn(step) { removed_ids(taken: step) })
    == [invites_support.first_invite_id]
    as "the invitee's client is told the invite is removed once"
  let assert [refused] =
    list.flat_map(steps, fn(step) { tells_of(taken: step) })
    as "the invitee tells the sender once"
  let #(_, refusal) = delivered(state: sender, tell: refused)
  assert results_of(taken: refusal) == [invites_support.player_offline]
    as "the sender's client is told the player is offline"
  assert list.contains(
    list.flat_map(steps, fn(step) { rule_support.timers_cancelled(step) }),
    timer,
  )
    as "the invite's timer is cancelled, so none fires later"
}

pub fn game_connection_friend_invite_sender_camps_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(sender, sending) = invites(sender: sender_in_world())
  let assert [Watch(watch: WatchId(watch), ..), ..] =
    rule_support.effects_of(sending)
    as "the sender's connection watches the invitee's"
  let #(invitee, holding) =
    delivered(state: invitee_in_world(), tell: the_invite(taken: sending))
  let assert [held] = tells_of(taken: holding)
    as "the invitee tells the sender the invite is held"
  let #(camped, steps) = support.camp_steps(state: sender)
  assert list.contains(
    list.flat_map(steps, fn(step) { unwatched(taken: step) }),
    watch,
  )
    as "the camp releases the watch of the invite sent"
  assert list.flat_map(steps, fn(step) { removed_ids(taken: step) }) == []
    as "nothing is removed from the sender's own client"
  let #(_, declining) =
    support.read(
      state: invitee,
      bytes: decline_bytes(id: invites_support.first_invite_id),
    )
  assert removed_ids(taken: declining) == [invites_support.first_invite_id]
    as "the invitee still holds the invite and may decline it"
  let #(_, late) = delivered(state: camped, tell: held)
  assert support.written_ids(late) == [] && tells_of(taken: late) == []
    as "the reply that comes after the camp is dropped: nothing is written or told"
}

/// The invitee's client adds "Ab Cd" (the sender, character 42) as `number` (1 an ignore, 3 a
/// rival): the find is answered with the character 42 and the write with the entry saved. Gives
/// the invitee after it and the step of the write's answer.
fn marks_the_sender(
  invitee invitee: game_connection.State,
  number number: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(invitee, finding) =
    support.read(
      state: invitee,
      bytes: friendship_support.client_bytes(
        message: friendship_support.message(
          name: "ab cd",
          realm_name: case number {
            3 -> friendship_support.realm_name()
            _ -> ""
          },
          number:,
          note: "",
        ),
      ),
    )
  let #(invitee, writing) =
    support.answer(
      state: invitee,
      taken: finding,
      outcome: step.Answer(
        FromStore(
          store.ForFriendships(answer: store.CharacterFound(
            character_id: store.character_id(42),
            name: "Ab Cd",
          )),
        ),
      ),
    )
  support.answer(
    state: invitee,
    taken: writing,
    outcome: step.Answer(
      FromStore(
        store.ForFriendships(answer: store.FriendshipSaved(
          friendship_id: friendship_support.first_id,
        )),
      ),
    ),
  )
}

pub fn game_connection_friend_invite_new_ignore_or_rival_closes_the_held_invite_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each([1, 3], fn(number) {
    let #(sender, invitee, holding) = invited()
    let assert [#(timer, _)] = support.timers_started(taken: holding)
      as "the invitee's connection started one timer"
    let #(_, marked) = marks_the_sender(invitee:, number:)
    assert removed_ids(taken: marked) == [invites_support.first_invite_id]
      as "the invitee's client loses the invite of the character it now ignores or rivals"
    assert rule_support.timers_cancelled(marked) == [timer]
      as "its timer is cancelled"
    let assert [refused] = tells_of(taken: marked)
      as "the invitee tells the sender once"
    let #(_, refusal) = delivered(state: sender, tell: refused)
    assert results_of(taken: refusal) == [invites_support.declined]
      as "the sender's client is told the invite was declined"
  })
}

pub fn game_connection_friend_invite_reply_to_an_invite_of_an_earlier_play_is_dropped_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(sender, sending) = invites(sender: sender_in_world())
  let assert [Watch(watch: WatchId(first), ..), ..] =
    rule_support.effects_of(sending)
    as "the sender's connection watches the invitee's"
  let #(_, holding) =
    delivered(state: invitee_in_world(), tell: the_invite(taken: sending))
  let assert [held] = tells_of(taken: holding)
    as "the invitee tells the sender the invite is held"
  let #(camped, _) = support.camp_steps(state: sender)
  let #(again, _) =
    support.entered_again_from(
      in_character_select: camped,
      character: support.world_character(),
    )
  let #(again, second) = invites(sender: again)
  let assert [Watch(watch: WatchId(next), ..), ..] =
    rule_support.effects_of(second)
    as "the sender's connection of the second play watches the invitee's"
  assert next != first
    as "the watch of the second play's invite is not the first play's, so a reply to the first never names it"
  let #(_, late) = delivered(state: again, tell: held)
  assert support.written_ids(late) == [] && tells_of(taken: late) == []
    as "the reply of the first play's invite is dropped: nothing is written or told"
}
