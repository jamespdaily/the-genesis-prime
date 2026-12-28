//// The connection's part of the friends' status: the round's timer, the read of the who table it
//// asks for and the frames the answer leads to. The test fires the timer and answers each ask.
//// Expected values come from `opcode.0x3ca`, `opcode.0x3c6` and `opcode.0x599`; the first
//// round's delay (1 + the character's id) and the 5 s between rounds are the server's guesses.

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/friendship_level_changed
import genesis_prime/data/message/friendship_online_changed
import genesis_prime/platform/socket/exchange.{
  AskGame, AskStore, FromGame, FromStore,
} as _
import genesis_prime/platform/step/step.{
  type ConnectionStep, CancelTimer, OwnEffect, OwnEvent, StartTimer, TimerFired,
  TimerId, WatchEnded, WatchId,
}
import genesis_prime/platform/store/store
import genesis_prime/platform/who_table.{LookedUp}
import genesis_prime/shared/chat/who.{type WhoPlayer, WhoPlayer}
import genesis_prime/unit/exchange.{
  type Request, AskFriends, FromFriends, FromPresence,
}
import gleam/list
import support/character_info_support as info_support
import support/connection_rule_support as rule_support
import support/friendship_support
import support/game_connection_support as support
import support/who_support
import tools/owned_test

/// The friend the tests' character 42 holds.
const friend = 43

fn player(level level: Int) -> WhoPlayer {
  WhoPlayer(..who_support.player(character: friend, name: "Cd Ef"), level:)
}

/// The step that answers the read of the friends' rows with these, from a table old enough.
fn read_as(
  state state: game_connection.State,
  taken taken: ConnectionStep(Request),
  players players: List(WhoPlayer),
) -> #(game_connection.State, ConnectionStep(Request)) {
  assert support.ask_request(taken)
    == AskGame(AskFriends(asker: 42, named: who_table.Characters(ids: [friend])))
  support.answer(
    state:,
    taken:,
    outcome: step.Answer(
      FromGame(
        FromFriends(Ok(
          LookedUp(..who_support.looked_up(players:), start: 1, age_ms: 200_000),
        )),
      ),
    ),
  )
}

/// The round's timer fires: the next is started and the friends' rows are asked.
fn round(
  state state: game_connection.State,
  players players: List(WhoPlayer),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) =
    support.feed(state:, event: OwnEvent(TimerFired(TimerId(28))))
  assert list.contains(
    rule_support.effects_of(taken),
    OwnEffect(StartTimer(TimerId(28), 5000)),
  )
  read_as(state:, taken:, players:)
}

pub fn a_friend_round_reads_the_table_and_sends_the_news_test() -> Nil {
  use <- owned_test.run(60_000)
  let first = OwnEffect(StartTimer(TimerId(28), 43))
  let #(state, entry) =
    support.entered_holding_friendships([
      friendship_support.entry(
        id: friendship_support.first_id + 1,
        other: friend,
        number: 0,
        note: "",
      ),
    ])
  assert list.contains(rule_support.effects_of(entry), first)
    as "a character with a friend starts the rounds as it enters"

  // The client asks about the friend: no row and an old table, so the store reads it and the
  // registry says it is offline.
  // As a friend entry asks (`opcode.0x597`).
  let #(state, taken) =
    support.read(
      state:,
      bytes: info_support.client_bytes(request: info_support.request(
        kind: 2,
        realm: info_support.realm(),
        character_id: friend,
      )),
    )
  let #(state, taken) = read_as(state:, taken:, players: [])
  assert support.ask_request(taken)
    == AskStore(
      store.Info(store.ReadInfo(character_id: store.character_id(friend))),
    )
  let #(state, taken) =
    support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromStore(
          store.ForInfo(
            store.InfoFound(info_support.row(
              character_id: friend,
              name: "Cd Ef",
              faction_id: 166,
              class_id: 1,
              path: 0,
              level: 10,
            )),
          ),
        ),
      ),
    )
  let #(state, _) =
    support.answer(
      state:,
      taken:,
      outcome: step.Answer(FromGame(FromPresence(online: False))),
    )

  // The friend came.
  let #(state, sent) = round(state:, players: [player(level: 10)])
  let assert [came] =
    support.decoded(
      support.written(taken: sent),
      friendship_online_changed.message_id,
      friendship_online_changed.decode,
    )
  assert came.character_id == friend
  assert came.last_online_days == 0
  // It gained a level.
  let #(state, sent) = round(state:, players: [player(level: 11)])
  let assert [grew] =
    support.decoded(
      support.written(taken: sent),
      friendship_level_changed.message_id,
      friendship_level_changed.decode,
    )
  assert #(grew.character_id, grew.level) == #(friend, 11)
  // Nothing changed.
  let #(state, sent) = round(state:, players: [player(level: 11)])
  assert support.written_ids(sent) == []

  // Paused: the round's timer is cancelled and none is started until the claim is answered.
  let #(state, paused) =
    support.feed(state:, event: WatchEnded(WatchId(1), step.Crashed))
  let effects = rule_support.effects_of(paused)
  assert list.contains(effects, OwnEffect(CancelTimer(TimerId(28))))
  assert !list.any(effects, fn(effect) {
    case effect {
      OwnEffect(StartTimer(TimerId(28), _)) -> True
      _ -> False
    }
  })
  let #(state, claiming) =
    support.feed(state:, event: OwnEvent(TimerFired(TimerId(1))))
  let #(_, resumed) = support.claimed(state:, taken: claiming)
  assert list.contains(rule_support.effects_of(resumed), first)
}
