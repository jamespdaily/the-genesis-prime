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
//// - The accept is a 0x03BC with the answer 0 (`opcode.0x3bc`, `lua.FriendshipLib.FriendshipResponse`
////   Mutual): the connection asks the store for both rows once, writes the 0x03B5 of the new
////   entry and the 0x03BB of the invite only after the store's answer, and tells the sender, whose
////   connection writes its own 0x03B5. The rows the stores answers hold are the tests' own, and the
////   client's list after a relog is the 0x03BE (`opcode.0x3be`) of the rows the 0x03B5 frames gave.
//// - The invite is held by the invitee's connection and its timer is that connection's: no
////   fixed wait is made, the test fires the timer the connection started.
//// - A tell of the invite reaches the invitee's connection whatever place its player is in; a
////   map change leaves the invite, its timer and its id counter as they were.
//// - A camp closes what the connection holds (the invitee's 0x03BB and result 4 for the sender)
////   and drops what it sent (the watch is released, nothing is written to the sender's client).

import character/world_entry_support
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/character/friendship/friend_invite
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/friendship_added
import genesis_prime/data/message/friendship_entry.{type FriendshipEntry}
import genesis_prime/data/message/friendship_invite_removed
import genesis_prime/data/message/friendship_invites_received
import genesis_prime/data/message/friendship_result
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/exchange.{FromGame, FromStore} as connection_exchange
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
  invites_to(sender:, name: "Cd Ef", target: 43)
}

/// The sender's client adds the character `name` as a friend (type 0, the note "Hi"); the find
/// is answered with the character `target`. Gives the sender after it and the step that sent the
/// invite.
fn invites_to(
  sender sender: game_connection.State,
  name name: String,
  target target: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(sender, finding) =
    support.read(
      state: sender,
      bytes: friendship_support.client_bytes(
        message: friendship_support.message(
          name:,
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
          character_id: store.character_id(target),
          account_id: store.AccountId(8),
          name:,
          faction_id: 166,
        )),
      ),
    ),
  )
}

/// The one tell a step sends: the invite, or the reply to it.
fn the_tell(taken taken: ConnectionStep(Request)) -> FriendTell {
  let assert [tell] = tells_of(taken:) as "the step sends one tell"
  tell
}

/// The sender and invitee after the invite is sent, held and told held: the sender, the invitee
/// and the step on the invitee that held it.
fn invited() -> #(
  game_connection.State,
  game_connection.State,
  ConnectionStep(Request),
) {
  let #(sender, invitee, holding, _) = invited_by_tell()
  #(sender, invitee, holding)
}

/// `invited`, with the invite tell the sender sent.
fn invited_by_tell() -> #(
  game_connection.State,
  game_connection.State,
  ConnectionStep(Request),
  FriendTell,
) {
  let #(sender, sending) = invites(sender: sender_in_world())
  let invite = the_tell(taken: sending)
  let #(invitee, holding) = delivered(state: invitee_in_world(), tell: invite)
  let assert [held] = tells_of(taken: holding)
    as "the invitee tells the sender the invite is held"
  let #(sender, told) = delivered(state: sender, tell: held)
  assert results_of(taken: told) == [invites_support.friend_invited]
    as "the sender's client is told the friend was invited"
  #(sender, invitee, holding, invite)
}

/// The answer the client sends for the invite `id`: a 0x03BC with the response `response`
/// (0 Mutual, 2 Decline).
fn answer_bytes(id id: Int, response response: Int) -> BitArray {
  support.keyed_world_message(
    message_id: 0x03BC,
    body: message_support.packed([#(64, id), #(3, response)]),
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
    delivered(state: invitee_in_world(), tell: the_tell(taken: sending))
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
      bytes: answer_bytes(id: invites_support.first_invite_id, response: 2),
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
    delivered(state: invitee_in_world(), tell: the_tell(taken: sending))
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
    delivered(state: invitee_in_world(), tell: the_tell(taken: sending))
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
      bytes: answer_bytes(id: invites_support.first_invite_id, response: 2),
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
            account_id: store.AccountId(8),
            name: "Ab Cd",
            faction_id: 166,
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
    delivered(state: invitee_in_world(), tell: the_tell(taken: sending))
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

/// The friendship id of the invitee's row about the sender in the rows the store answers.
const accepter_row_id = 281_474_976_710_656

/// The friendship id of the sender's row about the invitee.
const inviter_row_id = 281_474_976_710_657

/// The invitee's row, about the sender (character 42), as the store holds it.
fn accepter_row() -> store.HeldFriendship {
  friendship_support.entry(id: accepter_row_id, other: 42, number: 0, note: "")
}

/// The sender's row, about the invitee (character 43), as the store holds it.
fn inviter_row() -> store.HeldFriendship {
  friendship_support.entry(id: inviter_row_id, other: 43, number: 0, note: "")
}

/// The store's answer that both rows are stored.
fn rows_stored() -> step.Outcome(exchange.Answer) {
  friendships_answered(answer: store.FriendshipsAccepted(
    accepter: accepter_row(),
    inviter: inviter_row(),
  ))
}

/// The store's answer to the accept: the answer of the friendships.
fn friendships_answered(
  answer answer: store.FriendshipsAnswer,
) -> step.Outcome(exchange.Answer) {
  step.Answer(FromStore(store.ForFriendships(answer:)))
}

/// The invitee's client accepts the invite `id`: the step of the accept, which asks the store.
fn accepts(
  invitee invitee: game_connection.State,
  id id: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  support.read(state: invitee, bytes: answer_bytes(id:, response: 0))
}

/// The entries of the 0x03B5 frames the step writes, in order.
fn added_entries(
  taken taken: ConnectionStep(Request),
) -> List(FriendshipEntry) {
  list.map(
    friendship_support.added_in(frames: support.written(taken:)),
    fn(added) { added.entry },
  )
}

/// The rows the 0x03B5 frames of the steps gave, as the store would hold them.
fn rows_told(
  steps steps: List(ConnectionStep(Request)),
) -> List(store.HeldFriendship) {
  list.flat_map(steps, fn(taken) {
    list.map(added_entries(taken:), fn(entry) {
      store.HeldFriendship(
        friendship_id: entry.friendship_id,
        other_character_id: entry.character_id,
        friendship_type: entry.friendship_type,
        note: entry.note,
      )
    })
  })
}

/// What the 0x03BE of a world entry shows of each entry, when the store held `rows`.
fn listed_after_a_relog(
  rows rows: List(store.HeldFriendship),
) -> List(#(Int, Int, String, Int)) {
  let #(_, entering) = support.entered_holding_friendships(friendships: rows)
  let assert [listing] =
    world_entry_support.friendship_lists(frames: support.written(
      taken: entering,
    ))
    as "the world entry writes one 0x03BE"
  list.map(listing.entries, friendship_support.without_realm)
}

pub fn game_connection_friend_invite_accept_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(sender, invitee, _, invite) = invited_by_tell()
  let assert friend_tell.Invite(sender: sent, ..) = invite
    as "the sender's tell is the invite"
  let #(invitee, asking) =
    accepts(invitee:, id: invites_support.first_invite_id)
  let assert store.Friendships(store.AcceptFriendship(
    accepter:,
    inviter:,
    limit:,
  )) = store_support.store_request(request: support.ask_request(asking))
    as "the accept asks the store for both rows"
  assert accepter.character_id == store.character_id(43)
    as "the accepter is the invitee's character"
  assert inviter
    == store.AcceptParty(
      account_id: sent.account_id,
      character_id: store.character_id(42),
      session_epoch: sent.epoch,
    )
    as "the inviter is the sender's character, with the account and epoch its invite carried"
  assert limit == friendship_support.list_limit
    as "each side's friends are held to the list's limit"
  assert support.written_ids(asking) == []
    as "nothing is written before the store has answered"
  assert rule_support.timers_cancelled(asking)
    == [connection_state.invite_timer(invite: invites_support.first_invite_id)]
    as "the invite's timer is cancelled by the accept"
  let #(_, answered) =
    support.answer(state: invitee, taken: asking, outcome: rows_stored())
  assert support.written_ids(answered)
    == [friendship_added.message_id, friendship_invite_removed.message_id]
    as "the invitee's client is shown the new entry, then loses the invite"
  assert list.map(
      added_entries(taken: answered),
      friendship_support.without_realm,
    )
    == [friendship_support.without_realm(entry: entry_of(row: accepter_row()))]
    as "the entry is the invitee's row about the sender"
  assert removed_ids(taken: answered) == [invites_support.first_invite_id]
    as "the invite that is lost is the one accepted"
  let tell = the_tell(taken: answered)
  assert tell
    == friend_tell.Accepted(
      watch: invites_support.first_watch,
      inviter: 42,
      invitee: 43,
      entry: inviter_row(),
    )
    as "the sender is told the invite was accepted, with its own row"
  let #(_, told) = delivered(state: sender, tell:)
  assert support.written_ids(told) == [friendship_added.message_id]
    as "the sender's client is shown its new entry, and nothing else"
  assert list.map(added_entries(taken: told), friendship_support.without_realm)
    == [friendship_support.without_realm(entry: entry_of(row: inviter_row()))]
    as "the entry is the sender's row about the invitee"
  assert unwatched(taken: told) == [invites_support.first_watch]
    as "the sender's connection releases the watch"
}

/// The entry a client is shown for a stored row: the realm of the tests' server.
fn entry_of(row row: store.HeldFriendship) -> FriendshipEntry {
  friendship_entry.FriendshipEntry(
    friendship_id: row.friendship_id,
    realm_id: friendship_support.realm(),
    character_id: row.other_character_id,
    note: row.note,
    friendship_type: row.friendship_type,
  )
}

pub fn game_connection_friend_invite_sender_logs_out_test() -> Nil {
  use <- owned_test.run(10_000)
  // The sender's connection ended, and its next play has not begun: the accept writes both rows,
  // the invitee is told, nothing reaches the sender, and its next 0x03BE lists the friend.
  let #(_, invitee, _) = invited()
  let #(invitee, asking) =
    accepts(invitee:, id: invites_support.first_invite_id)
  let #(_, answered) =
    support.answer(state: invitee, taken: asking, outcome: rows_stored())
  assert support.written_ids(answered)
    == [friendship_added.message_id, friendship_invite_removed.message_id]
    as "the invitee's client is shown the new entry and loses the invite"
  // World entry is fed the row the store would hold (the store tests hold that the accept stores
  // it), and lists it.
  assert listed_after_a_relog(rows: [inviter_row()])
    == [friendship_support.without_realm(entry: entry_of(row: inviter_row()))]
    as "the sender's next 0x03BE lists the friend row it is given"
  // The sender played again before the accept: its epoch is not the invite's, so the store holds
  // none of the two rows, and the invitee is told the request was not found.
  let #(sender, invitee, _) = invited()
  let #(camped, _) = support.camp_steps(state: sender)
  let #(again, _) =
    support.entered_again_from(
      in_character_select: camped,
      character: support.world_character(),
    )
  let #(invitee, asking) =
    accepts(invitee:, id: invites_support.first_invite_id)
  let #(_, refused) =
    support.answer(
      state: invitee,
      taken: asking,
      outcome: friendships_answered(answer: store.FriendshipAcceptRefused(
        role: store.Inviter,
        refusal: store.SideNotHeld,
      )),
    )
  assert results_of(taken: refused) == [invites_support.request_not_found]
    as "the invitee's client is told the request was not found"
  assert support.written_ids(refused)
    == [friendship_result.message_id, friendship_invite_removed.message_id]
    as "the result comes before the loss of the invite, and no entry is added"
  assert added_entries(taken: refused) == [] as "no 0x03B5 is written"
  let #(_, late) = delivered(state: again, tell: the_tell(taken: refused))
  assert support.written_ids(late) == [] && tells_of(taken: late) == []
    as "the new play of the sender takes nothing of the old invite"
}

pub fn game_connection_friend_late_accept_after_the_sender_changes_character_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(sender, invitee, _) = invited()
  let #(invitee, asking) =
    accepts(invitee:, id: invites_support.first_invite_id)
  let #(_, answered) =
    support.answer(state: invitee, taken: asking, outcome: rows_stored())
  let reply = the_tell(taken: answered)
  // The sender camps and plays another character, which invites the same player.
  let #(camped, _) = support.camp_steps(state: sender)
  let #(again, _) =
    support.entered_again_from(
      in_character_select: camped,
      character: store.Character(
        ..support.world_character(),
        character_id: store.character_id(44),
        name: "Ef Gh",
      ),
    )
  let #(again, sending) = invites(sender: again)
  let #(_, late) = delivered(state: again, tell: reply)
  assert support.written_ids(late) == [] && tells_of(taken: late) == []
    as "the late reply writes and tells nothing: the new character's list is as it was"
  assert unwatched(taken: late) == []
    as "and releases no watch of the new character's invite"
  // The new character's own invite still answers: the invitee's reply to it reaches it.
  let #(_, holding) =
    delivered(state: invitee_in_world(), tell: the_tell(taken: sending))
  let assert [held] = tells_of(taken: holding)
    as "the invitee tells the new invite's sender it is held"
  let #(_, told) = delivered(state: again, tell: held)
  assert results_of(taken: told) == [invites_support.friend_invited]
    as "the new character's pending invite was not touched by the late reply"
}

pub fn game_connection_friend_cross_invite_test() -> Nil {
  use <- owned_test.run(10_000)
  // A (42) invites B (43), and B invites A, before either has answered.
  let #(a, sending_a) = invites(sender: sender_in_world())
  let #(b, holding_b) =
    delivered(state: invitee_in_world(), tell: the_tell(taken: sending_a))
  let #(a, told_a) = delivered(state: a, tell: the_tell(taken: holding_b))
  assert results_of(taken: told_a) == [invites_support.friend_invited]
  let #(b, sending_b) = invites_to(sender: b, name: "Ab Cd", target: 42)
  let #(a, holding_a) = delivered(state: a, tell: the_tell(taken: sending_b))
  assert shown_ids(taken: holding_a) == [invites_support.first_invite_id]
    as "A is shown B's invite"
  let #(b, told_b) = delivered(state: b, tell: the_tell(taken: holding_a))
  assert results_of(taken: told_b) == [invites_support.friend_invited]
  let b_watch = invites_support.first_watch
  // B accepts A's invite.
  let #(b, asking) = accepts(invitee: b, id: invites_support.first_invite_id)
  let #(b, answered) =
    support.answer(state: b, taken: asking, outcome: rows_stored())
  assert list.map(
      added_entries(taken: answered),
      friendship_support.without_realm,
    )
    == [friendship_support.without_realm(entry: entry_of(row: accepter_row()))]
    as "B has one entry, about A"
  // A takes the accept: one entry, and B's invite to A, which A held, is dropped with result 3.
  let #(_, told_a) = delivered(state: a, tell: the_tell(taken: answered))
  assert list.map(
      added_entries(taken: told_a),
      friendship_support.without_realm,
    )
    == [friendship_support.without_realm(entry: entry_of(row: inviter_row()))]
    as "A has one entry, about B"
  assert removed_ids(taken: told_a) == [invites_support.first_invite_id]
    as "A's client loses B's invite"
  assert rule_support.timers_cancelled(told_a)
    == [connection_state.invite_timer(invite: invites_support.first_invite_id)]
    as "its timer is cancelled"
  let assert [refusal] = tells_of(taken: told_a)
    as "A tells B once: the invite is dropped"
  assert refusal
    == friend_tell.Refused(
      watch: b_watch,
      inviter: 43,
      invitee: 42,
      result: invites_support.already_friend,
    )
    as "with the result 3, the two are friends"
  let #(_, refused) = delivered(state: b, tell: refusal)
  assert results_of(taken: refused) == [invites_support.already_friend]
    as "B's client is told 3 for its own invite"
  assert added_entries(taken: refused) == [] as "and no second entry is added"
  assert unwatched(taken: refused) == [b_watch]
    as "B's connection releases the watch of its invite"
}

pub fn game_connection_friend_accept_write_fails_test() -> Nil {
  use <- owned_test.run(10_000)
  // The store refuses the two-row write: no entry for either, the invitee is told the request was
  // not found, and the sender is told the same.
  let #(sender, invitee, _) = invited()
  let #(invitee, asking) =
    accepts(invitee:, id: invites_support.first_invite_id)
  let #(_, refused) =
    support.answer(
      state: invitee,
      taken: asking,
      outcome: friendships_answered(answer: store.FriendshipRefused(
        constraint: "character_friendship_not_self",
      )),
    )
  assert support.written_ids(refused)
    == [friendship_result.message_id, friendship_invite_removed.message_id]
    as "the invitee's client gets the result, then loses the invite, and no entry"
  assert results_of(taken: refused) == [invites_support.request_not_found]
    as "the result is 7"
  let #(_, told) = delivered(state: sender, tell: the_tell(taken: refused))
  assert results_of(taken: told) == [invites_support.request_not_found]
    && added_entries(taken: told) == []
    as "the sender is told 7 and holds no entry"
  // The ask has no answer: the connection ends with reason 8 once the place is saved.
  let #(_, invitee, _) = invited()
  let #(invitee, asking) =
    accepts(invitee:, id: invites_support.first_invite_id)
  let #(invitee, lost) =
    support.answer(state: invitee, taken: asking, outcome: step.NoAnswerInTime)
  assert support.written_ids(lost) == [] && tells_of(taken: lost) == []
    as "a lost ask writes and tells nothing"
  let #(_, saved) =
    support.answer(state: invitee, taken: lost, outcome: support.place_saved())
  assert support.disconnect(saved, support.keyed()) == LostUserServer
    as "the connection ends with reason 8 after the place is saved"
}

pub fn game_connection_friend_invite_target_ends_after_the_write_tells_the_sender_offline_test() -> Nil {
  use <- owned_test.run(10_000)
  // The store commits both rows, and the invitee's connection ends before it tells the sender.
  let #(sender, invitee, _) = invited()
  let #(_, asking) = accepts(invitee:, id: invites_support.first_invite_id)
  let assert store.Friendships(store.AcceptFriendship(..)) =
    store_support.store_request(request: support.ask_request(asking))
    as "the accept asks the store, which may commit before the connection ends"
  assert support.written_ids(asking) == []
    as "the invitee's connection wrote nothing before it ended"
  let #(_, ended) =
    support.feed(
      state: sender,
      event: WatchEnded(WatchId(invites_support.first_watch), step.Crashed),
    )
  assert results_of(taken: ended) == [invites_support.player_offline]
    && !rule_support.stops(ended)
    as "the sender is told the player is offline"
  // That the accept stored the rows is the store tests'; here world entry is fed the row the store
  // would hold, and lists it.
  assert listed_after_a_relog(rows: [inviter_row()])
    == [friendship_support.without_realm(entry: entry_of(row: inviter_row()))]
    as "the sender's next 0x03BE lists the friend row it is given"
}

pub fn game_connection_friend_invite_accept_relog_lists_the_rows_the_0x3b5_gave_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(sender, invitee, _) = invited()
  let #(invitee, asking) =
    accepts(invitee:, id: invites_support.first_invite_id)
  let #(_, answered) =
    support.answer(state: invitee, taken: asking, outcome: rows_stored())
  let #(_, told) = delivered(state: sender, tell: the_tell(taken: answered))
  // Each client's list after a relog holds the rows its 0x03B5 gave, as the type 0 entry. The rows
  // are the 0x03B5's own, fed back to world entry: that the accept stored them is the store tests'.
  let accepter_rows = rows_told(steps: [answered])
  let inviter_rows = rows_told(steps: [told])
  assert list.map(listed_after_a_relog(rows: inviter_rows), fn(row) { row.3 })
    == [0]
    as "the sender's 0x03BE carries a friend entry"
  assert listed_after_a_relog(rows: inviter_rows)
    == [#(inviter_row_id, 43, "", 0)]
    as "about the invitee, with no note"
  assert listed_after_a_relog(rows: accepter_rows)
    == [#(accepter_row_id, 42, "", 0)]
    as "the invitee's 0x03BE carries a friend entry about the sender"
}

pub fn a_refused_rejoin_ends_the_friend_invites_and_keeps_their_numbers_test() -> Nil {
  use <- owned_test.run(60_000)
  // The player, dead, has one invite out and holds one from "Cd Ef".
  let #(player, sending) = invites(sender: support.dead_in_world().0)
  let assert [Watch(watch: WatchId(watch), ..), ..] =
    rule_support.effects_of(sending)
    as "the invite watches the invitee's connection"
  let #(_, other_sending) =
    invites_to(sender: invitee_in_world(), name: "Ab Cd", target: 42)
  let other = the_tell(taken: other_sending)
  let assert friend_tell.Invite(watch: others_watch, ..) = other
  let #(player, holding) = delivered(state: player, tell: other)
  assert shown_ids(taken: holding) == [invites_support.first_invite_id]

  // The Holocrypt's move is refused by the map: the client goes to character select.
  let #(state, taken) = support.read(state: player, bytes: support.holocrypt())
  let #(state, taken) =
    support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromGame(exchange.FromMap(map_message.Left))),
    )
  let #(state, refused) =
    support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromGame(
          exchange.FromMap(
            map_message.NotJoined(reason: map_message.NoLoadout(
              class_id: 1,
              faction_id: 166,
            )),
          ),
        ),
      ),
    )
  assert unwatched(taken: refused)
    |> list.contains(watch)
    as "the watch of the invite sent is released"
  assert tells_of(taken: refused)
    == [
      friend_tell.Refused(
        watch: others_watch,
        inviter: 43,
        invitee: 42,
        result: invites_support.player_offline,
      ),
    ]
    as "the sender of the invite held is told the player is offline"
  assert rule_support.timers_cancelled(refused)
    |> list.contains(connection_state.invite_timer(
      invite: invites_support.first_invite_id,
    ))

  // The next play of the connection never reuses a watch or an invite id.
  let #(state, _) =
    support.entered_again_from(
      in_character_select: state,
      character: support.world_character(),
    )
  let #(state, sending) = invites(sender: state)
  let assert [Watch(watch: WatchId(again), ..), ..] =
    rule_support.effects_of(sending)
  assert again > watch
  let #(_, holding) = delivered(state:, tell: other)
  let assert [shown] = shown_ids(taken: holding)
  assert shown > invites_support.first_invite_id
}
