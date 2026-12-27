//// The achievement for the first neighbour (Achievement 4887 "Open House", type 109, value 1,
//// `Achievement.type109`), counted for the inviter and the accepter and, for one who holds a
//// neighbour already, at a play. That both earn it is read from its text and the mutual link.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/neighbour_level
import genesis_prime/platform/store/store
import genesis_prime/shared/friendship/friend_tell
import genesis_prime/shared/friendship/neighbour_tell
import gleam/list
import gleam/option.{Some}
import support/achievement_support
import support/character_rule_driver_support as driver
import support/neighbour_support
import tools/owned_test

const open_house = 4887

/// What the store is asked to save of 4887 after these messages and the end of an input.
fn saved_after(
  state state: State,
  rules rules: Rules,
  messages messages: List(character_message.Message),
) -> #(State, List(store.HeldAchievement)) {
  let #(state, _) = driver.steps(state:, rules:, messages:)
  let #(asking, outs) =
    driver.steps(state:, rules:, messages: [loot.end_of_input()])
  let changes = driver.achievement_changes(outs:)
  let state = case changes {
    [] -> asking
    _ -> achievement_support.saved(state: asking, rules:).0
  }
  #(
    state,
    list.flatten(changes)
      |> list.filter(fn(change) { change.achievement_id == open_house }),
  )
}

/// The other player's accept, as the inviter is told it.
fn accept_told(state: State) -> character_message.Message {
  character_message.FriendTold(
    tell: friend_tell.Neighbour(tell: neighbour_tell.Tell(
      to: neighbour_support.own_id(state),
      from: neighbour_support.friend_sender(),
      news: neighbour_tell.Accepted(
        card: neighbour_support.friend_card(),
        level: neighbour_level.Normal,
      ),
    )),
  )
}

pub fn a_first_neighbour_earns_open_house_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.object_listing(
      id: open_house,
      type_id: 109,
      object: 0,
      value: 1,
    ),
  ])
  let #(player, rules) = driver.a_player_in(tables:, level: 3, quests: [])
  let start = player.character
  let earned = [achievement_support.met(id: open_house)]
  let #(joined, saved) =
    saved_after(state: start, rules:, messages: [accept_told(start)])
  assert saved == earned as "the inviter's first neighbour"
  let #(_, again) =
    saved_after(state: joined, rules:, messages: [accept_told(joined)])
  assert again == [] as "the same neighbour told again counts nothing"
  let holding =
    neighbour_support.listing(start, [
      neighbour_support.neighbour(character_id: 1000, name: "Full House"),
    ])
  let #(_, second) =
    saved_after(state: holding, rules:, messages: [accept_told(holding)])
  assert second == [] as "a second neighbour counts nothing"
  // The accepter: the store's answer to its accept.
  let accepting =
    State(
      ..start,
      asking: Some(
        character_ask.Neighbouring(
          asked: character_ask.AcceptingInvite(
            inviter: neighbour_support.friend_sender(),
          ),
        ),
      ),
    )
  let #(_, accepted) =
    saved_after(state: accepting, rules:, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(
          store.ForNeighbours(store.NeighbourAccepted(
            neighbour: store.HeldNeighbour(
              card: neighbour_support.friend_card(),
              level: neighbour_level.Normal,
            ),
            their_level: neighbour_level.Normal,
          )),
        ),
      ),
    ])
  assert accepted == earned as "the accepter's first neighbour"
  // At login, for one who holds a neighbour already.
  let #(_, played, _) =
    world_entry_support.entry_with_neighbours(
      tables:,
      character: world_entry_support.character(class: 1, faction: 166, level: 3),
      neighbours: [
        store.HeldNeighbour(
          card: neighbour_support.friend_card(),
          level: neighbour_level.Normal,
        ),
      ],
    )
  let #(_, at_login) =
    saved_after(
      state: played,
      rules: world_entry_support.character_rules(character: played, tables:),
      messages: [],
    )
  assert at_login == earned as "a neighbour held at login"
}
