//// The neighbour list as the character holds it: an evict, a level, the list sent at a play and
//// the news of a neighbour that comes or goes (`character_rule`,
//// `character/residence/neighbours`, `character/friendship/friend_status`). Expected values come
//// from these places.
//// - `opcode.0x507`, `opcode.0x507.entry`: the list, and that the client files an entry by its
////   first value. `opcode.0x507.kept`, only fairly sure, has the client keep the list over a map
////   change; the live check confirms it.
//// - `opcode.0x515`, `opcode.0x518`, `opcode.0x519`: the client's evict and level, and the
////   change it is sent.
//// - `opcode.0x519.refresh`: after a change 3 the client asks 0x0597 with the kind 4.
//// - `HousingLib.NeighborPermissionLevel`: 0 Normal, 1 Roommate, 2 Account.
//// - `opcode.0x536.neighbour`: 7 not valid, 14 not a level.
//// - The limit of 25 and the round of 5 seconds are marked guesses.

import character/character_take_support
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, type Rules}
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/neighbours.{type Neighbour, Neighbour}
import genesis_prime/character/world_entry
import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest,
}
import genesis_prime/data/message/friend_window_asked.{type FriendWindowAsked}
import genesis_prime/data/message/friendship_level_changed
import genesis_prime/data/message/neighbour_change
import genesis_prime/data/message/neighbour_changed
import genesis_prime/data/message/neighbour_entry.{NeighbourEntry}
import genesis_prime/data/message/neighbour_level
import genesis_prime/data/message/neighbour_list
import genesis_prime/data/table/id.{ClassId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import genesis_prime/platform/who_table.{LookedUp}
import genesis_prime/shared/chat/who.{type WhoPlayer, WhoPlayer}
import genesis_prime/shared/friendship/neighbour_tell.{Removed}
import gleam/list
import support/character_info_support
import support/character_tables
import support/facts_support
import support/friendship_support
import support/neighbour_support
import support/who_support
import tools/owned_test

fn pressed(
  state: State,
  rules: Rules,
  asked: FriendWindowAsked,
) -> #(State, List(Out)) {
  neighbour_support.step(
    state:,
    rules:,
    message: character_take_support.forwarded(
      intent: intent_character.FriendWindow(asked:),
      facts: facts_support.none(),
    ),
  )
}

fn other() -> Neighbour {
  Neighbour(character_id: 44, name: "Cy Dee", level: neighbour_level.Roommate)
}

/// The player with the other player and one more as neighbours.
fn two_neighbours() -> #(State, Rules) {
  let #(resident, rules) = neighbour_support.a_resident()
  #(
    neighbour_support.listing(resident, [neighbour_support.friend(), other()]),
    rules,
  )
}

pub fn an_evict_empties_both_lists_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = two_neighbours()
  let realm = rules.realm_id
  let evicts = [
    #("by identity", realm, neighbour_support.friend_id, ""),
    #("by name in another case", 0, 0, "BEA OWNER"),
  ]
  list.each(evicts, fn(row) {
    let #(why, realm_id, character_id, name) = row
    let #(asking, outs) =
      pressed(
        state,
        rules,
        neighbour_support.evict(realm_id:, character_id:, name:),
      )
    assert neighbour_support.settled(outs) as why
    assert neighbour_support.writes(outs)
      == [
        store.EvictNeighbour(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          neighbour: store.character_id(neighbour_support.friend_id),
        ),
      ]
      as why
    assert neighbour_support.changes(outs) == [] as why
    // An evict that deleted no row is answered as one that did (the store's answer).
    let #(after, outs) =
      neighbour_support.written(
        state: asking,
        rules:,
        answer: store.NeighbourEvicted,
      )
    assert neighbour_support.changes(outs)
      == [
        #(
          neighbour_change.Removed,
          neighbour_support.friend_id,
          neighbour_level.Normal,
        ),
      ]
      as why
    assert after.neighbouring.neighbours == [other()] as why
    assert neighbour_support.tells(outs)
      == [neighbour_support.telling(state, Removed)]
      as why
  })
  let refused = [
    #("a name not listed", 0, 0, "No One", "No One"),
    #("an identity not listed", realm, 99, "", ""),
    #(
      "an identity of another realm",
      realm + 1,
      neighbour_support.friend_id,
      "",
      "",
    ),
    #(
      "both a name and an identity",
      realm,
      neighbour_support.friend_id,
      neighbour_support.friend_name,
      "",
    ),
    #("neither", 0, 0, "", ""),
  ]
  list.each(refused, fn(row) {
    let #(why, realm_id, character_id, name, told) = row
    let #(after, outs) =
      pressed(
        state,
        rules,
        neighbour_support.evict(realm_id:, character_id:, name:),
      )
    assert neighbour_support.results(outs) == [#(7, told)] as why
    assert neighbour_support.writes(outs) == [] as why
    assert after.neighbouring == state.neighbouring as why
  })
  let #(asking, _) =
    pressed(
      state,
      rules,
      neighbour_support.evict(
        realm_id: realm,
        character_id: neighbour_support.friend_id,
        name: "",
      ),
    )
  let #(after, outs) =
    neighbour_support.written(
      state: asking,
      rules:,
      answer: store.NeighbourNotHeld,
    )
  assert neighbour_support.changes(outs) == []
  assert neighbour_support.tells(outs) == []
  assert after.neighbouring == state.neighbouring
    as "a later login holds the character, so nothing changes"
  let #(_, outs) =
    neighbour_support.outcome(
      state: asking,
      rules:,
      outcome: character_ask.Answered(store.Unavailable),
    )
  assert neighbour_support.ends(outs)
  // The other side of an evict.
  let #(evicted, outs) = neighbour_support.told(state:, rules:, news: Removed)
  assert neighbour_support.changes(outs)
    == [
      #(
        neighbour_change.Removed,
        neighbour_support.friend_id,
        neighbour_level.Normal,
      ),
    ]
  assert evicted.neighbouring.neighbours == [other()]
  let #(again, outs) =
    neighbour_support.told(state: evicted, rules:, news: Removed)
  assert neighbour_support.changes(outs) == []
    as "a `Removed` of one not held changes nothing"
  assert again.neighbouring == evicted.neighbouring
}

pub fn a_level_is_stored_and_shown_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = two_neighbours()
  let realm = rules.realm_id
  let asks = fn(character_id, name, level) {
    pressed(
      state,
      rules,
      neighbour_support.level(
        realm_id: case character_id {
          0 -> 0
          _ -> realm
        },
        character_id:,
        name:,
        level:,
      ),
    )
  }
  list.each([neighbour_level.Normal, neighbour_level.Roommate], fn(level) {
    let #(asking, outs) = asks(neighbour_support.friend_id, "", level)
    assert neighbour_support.writes(outs)
      == [
        store.SetNeighbourLevel(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          neighbour: store.character_id(neighbour_support.friend_id),
          level:,
        ),
      ]
    let #(after, outs) =
      neighbour_support.written(
        state: asking,
        rules:,
        answer: store.NeighbourLevelSet,
      )
    assert neighbour_support.changes(outs)
      == [#(neighbour_change.LevelSet, neighbour_support.friend_id, level)]
    assert after.neighbouring.neighbours
      == [other(), Neighbour(..neighbour_support.friend(), level:)]
      as "the other neighbour's level stays"
    assert neighbour_support.tells(outs) == []
      as "the level is the home's own, and the other player is told nothing"
  })
  let refused = [
    #(
      "Account",
      neighbour_support.friend_id,
      "",
      neighbour_level.Account,
      #(14, ""),
    ),
    #(
      "no level",
      neighbour_support.friend_id,
      "",
      neighbour_level.Other(3),
      #(14, ""),
    ),
    #(
      "a name not listed",
      0,
      "No One",
      neighbour_level.Roommate,
      #(7, "No One"),
    ),
    #("an identity not listed", 99, "", neighbour_level.Roommate, #(7, "")),
    #(
      "a name not listed is looked at before the level",
      0,
      "No One",
      neighbour_level.Account,
      #(7, "No One"),
    ),
  ]
  list.each(refused, fn(row) {
    let #(why, character_id, name, level, expected) = row
    let #(_, outs) = asks(character_id, name, level)
    assert neighbour_support.results(outs) == [expected] as why
    assert neighbour_support.writes(outs) == [] as why
  })
  let #(asking, _) =
    asks(neighbour_support.friend_id, "", neighbour_level.Roommate)
  // The neighbour evicted the player or was deleted: no row holds the level.
  let #(after, outs) =
    neighbour_support.written(
      state: asking,
      rules:,
      answer: store.NeighbourMissing,
    )
  assert neighbour_support.results(outs)
    == [#(7, neighbour_support.friend_name)]
  assert neighbour_support.changes(outs)
    == [
      #(
        neighbour_change.Removed,
        neighbour_support.friend_id,
        neighbour_level.Normal,
      ),
    ]
  assert after.neighbouring.neighbours == [other()]
  let #(after, outs) =
    neighbour_support.written(
      state: asking,
      rules:,
      answer: store.NeighbourNotHeld,
    )
  assert neighbour_support.results(outs) == []
  assert neighbour_support.changes(outs) == []
  assert after.neighbouring == state.neighbouring
}

fn card(id: Int) -> store.CharacterInfo {
  store.CharacterInfo(
    character_id: store.character_id(id),
    name: "Neighbour",
    faction_id: 166,
    class_id: ClassId(1),
    path: 0,
    level: 9,
    last_saved_ms: 5,
  )
}

/// The 0x0507 frames among a play's or a join's effects.
fn lists(effects: List(world_entry.Effect)) -> List(Frame) {
  list.filter_map(effects, fn(effect) {
    case effect {
      world_entry.Send(frame:) if frame.message_id == 0x0507 -> Ok(frame)
      _ -> Error(Nil)
    }
  })
}

pub fn the_list_is_sent_once_for_each_play_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each([0, 1, 25], fn(count) {
    let held =
      list.repeat(Nil, count)
      |> list.index_map(fn(_, index) {
        store.HeldNeighbour(
          card: card(1000 + index),
          level: neighbour_level.Roommate,
        )
      })
    let #(effects, played, unit) =
      world_entry_support.entry_with_neighbours(
        tables: character_tables.shared(),
        character: world_entry_support.character(
          class: 4,
          faction: 166,
          level: 3,
        ),
        neighbours: held,
      )
    let assert [frame] = lists(effects) as "a play sends one 0x0507"
    let assert Ok(sent) = neighbour_list.decode(frame.body)
    let ids = list.index_map(held, fn(_, index) { 1000 + index })
    assert sent.neighbours
      == list.map(ids, fn(id) {
        NeighbourEntry(
          key: id,
          unread_2: 0,
          realm_id: 1,
          character_id: id,
          level: neighbour_level.Roommate,
        )
      })
    let #(moved, _, effects) =
      world_entry_support.rejoined_at(
        character: played,
        entered: unit,
        landing: world_entry_support.landing_place(),
      )
    assert lists(effects) == [] as "a join from inside the world sends none"
    assert list.map(moved.neighbouring.neighbours, fn(held) {
        held.character_id
      })
      == ids
  })
}

// ---- the status of a neighbour ----

const realm = 1

const now = 10_000_000

/// A who table older than the time it needs to have been told every player again.
const old = 200_000

const young = 1000

fn online(level: Int) -> List(WhoPlayer) {
  [
    WhoPlayer(
      ..who_support.player(
        character: neighbour_support.friend_id,
        name: neighbour_support.friend_name,
      ),
      level:,
    ),
  ]
}

fn asks_of_kind(kind: Int) -> CharacterInfoRequest {
  character_info_support.request(
    kind:,
    realm:,
    character_id: neighbour_support.friend_id,
  )
}

/// The kind of the 0x0597 the neighbour entry sends, and the friend entry's.
const neighbour_kind = 4

const friend_kind = 2

/// The status of the other player, a neighbour and, where `held` says, a friend, told as
/// `online` to the windows of these kinds.
fn told(
  held: List(store.HeldFriendship),
  kinds: List(Int),
  online online: Bool,
) -> friend_status.State {
  let row = store.CharacterInfo(..card(neighbour_support.friend_id), level: 10)
  list.fold(kinds, friend_status.loaded(cards: [row]), fn(state, kind) {
    friend_status.presented(
      state:,
      held:,
      neighbours: [neighbour_support.friend()],
      asked: asks_of_kind(kind),
      row:,
      online:,
    )
  })
}

/// What a round sends: each frame as its number, with the change of a 0x0519.
fn round(
  state: friend_status.State,
  held: List(store.HeldFriendship),
  neighbours listed: List(Neighbour),
  players players: List(WhoPlayer),
  age age_ms: Int,
) -> #(friend_status.State, List(Int)) {
  let #(state, effects) =
    friend_status.round(
      state:,
      held:,
      neighbours: listed,
      found: Ok(LookedUp(players:, start: 1, age_ms:)),
      now_ms: now,
      realm_id: realm,
    )
  let sent =
    list.map(effects, fn(effect) {
      let assert friend_status.Send(frame:) = effect
      case frame.message_id == neighbour_changed.message_id {
        True -> {
          let assert Ok(changed) = neighbour_changed.decode(frame.body)
          assert changed.change == neighbour_change.AskAgain
          assert changed.entry.character_id == neighbour_support.friend_id
          frame.message_id
        }
        False -> frame.message_id
      }
    })
  #(state, sent)
}

pub fn a_neighbour_who_comes_or_goes_is_told_test() -> Nil {
  use <- owned_test.run(60_000)
  let listed = [neighbour_support.friend()]
  let change = 0x0519
  let level_changed = friendship_level_changed.message_id
  let rows = [
    #("came online", told([], [neighbour_kind], False), online(10), [change]),
    #("went offline", told([], [neighbour_kind], True), [], [change]),
    #("changed level", told([], [neighbour_kind], True), online(11), [change]),
    #("no change", told([], [neighbour_kind], True), online(10), []),
    #("nothing told yet", told([], [], True), online(10), []),
    #(
      "only the friends window asked",
      told([], [friend_kind], True),
      online(11),
      [],
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, state, players, expected) = row
    let #(after, sent) =
      round(state, [], neighbours: listed, players:, age: old)
    assert sent == expected as why
    let #(_, sent) = round(after, [], neighbours: listed, players:, age: old)
    assert sent == [] as why
  })
  let friends = [
    friendship_support.entry(
      id: 1,
      other: neighbour_support.friend_id,
      number: 0,
      note: "",
    ),
  ]
  let both = told(friends, [friend_kind, neighbour_kind], True)
  let #(_, sent) =
    round(both, friends, neighbours: listed, players: online(11), age: old)
  assert sent == [level_changed, change] as "a friend too gets both messages"
  // An evicted neighbour who stays a friend is told to the friends window only.
  let #(kept, _) =
    friend_status.held_changed(
      state: both,
      own: 1,
      held: friends,
      neighbours: [],
    )
  let #(_, sent) =
    round(kept, friends, neighbours: [], players: online(11), age: old)
  assert sent == [level_changed]
  // Answered by the registry while the who table is young, then online.
  let young_offline = told([], [neighbour_kind], False)
  let #(unknown, sent) =
    round(young_offline, [], neighbours: listed, players: [], age: young)
  assert sent == []
  let #(_, sent) =
    round(unknown, [], neighbours: listed, players: online(9), age: young)
  assert sent == [change]
  // The rounds: with neighbours only, and at a first neighbour.
  let #(_, effects) =
    friend_status.entered(
      state: friend_status.loaded(cards: []),
      own: 1,
      held: [],
      neighbours: listed,
    )
  let assert [friend_status.Start(..)] = effects
    as "a player with neighbours only has rounds"
  let #(idle, effects) =
    friend_status.entered(
      state: friend_status.loaded(cards: []),
      own: 1,
      held: [],
      neighbours: [],
    )
  assert effects == []
  let #(running, effects) =
    friend_status.held_changed(
      state: idle,
      own: 1,
      held: [],
      neighbours: listed,
    )
  let assert [friend_status.Start(..)] = effects
    as "a first neighbour starts the rounds"
  let #(_, effects) =
    friend_status.fired(state: running, held: [], neighbours: listed)
  let assert [friend_status.Start(..), friend_status.Read(character_ids:, ..)] =
    effects
  assert character_ids == [neighbour_support.friend_id]
  // The character: a first neighbour, by the invite it sent, starts the rounds.
  let #(resident, rules) = neighbour_support.a_resident()
  let #(entered, _) =
    neighbour_support.step(
      state: resident,
      rules:,
      message: character_message.FriendsEntered,
    )
  let #(joined, outs) =
    neighbour_support.told(
      state: entered,
      rules:,
      news: neighbour_tell.Accepted(
        card: neighbour_support.friend_card(),
        level: neighbour_level.Normal,
      ),
    )
  assert list.any(outs, fn(out) {
    case out {
      character_rule.StartsFriendRound(..) -> True
      _ -> False
    }
  })
  // The client then asks about it with the kind 4: the card held answers, with no store read.
  let #(_, outs) =
    neighbour_support.step(
      state: joined,
      rules:,
      message: character_message.Informed(
        asked: asks_of_kind(neighbour_kind),
        own_realm: rules.realm_id,
      ),
    )
  let assert [character_rule.ReadFriends(character_ids:, ..)] = outs
    as "the who table is read, and the store is not"
  assert character_ids == [neighbour_support.friend_id]
}
