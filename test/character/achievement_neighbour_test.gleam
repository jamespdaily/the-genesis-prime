//// The achievement for the first neighbour (Achievement 4887 "Open House", type 109, value 1,
//// `Achievement.type109`), counted for the inviter and the accepter and, for one who holds a
//// neighbour already, at a play. That both earn it is read from its text and the mutual link.

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/data/message/neighbour_level
import genesis_prime/platform/store/store
import genesis_prime/shared/friendship/neighbour_tell
import gleam/list
import gleam/option.{Some}
import support/achievement_support
import support/character_rule_driver_support as driver
import support/neighbour_support
import tools/owned_test

const open_house = 4887

/// What the store is asked to save of 4887 at the end of the next input.
fn saved_at_end(
  state state: State,
  rules rules: Rules,
) -> #(State, List(store.HeldAchievement)) {
  let #(asking, outs) = achievement_support.end_of_input_taken(state:, rules:)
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

/// The character after the other player's accept, as the inviter is told it.
fn accept_told(state state: State, rules rules: Rules) -> State {
  neighbour_support.told(
    state:,
    rules:,
    news: neighbour_tell.Accepted(
      card: neighbour_support.friend_card(),
      level: neighbour_level.Normal,
    ),
  ).0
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
    saved_at_end(state: accept_told(state: start, rules:), rules:)
  assert saved == earned as "the inviter's first neighbour"
  let #(_, again) =
    saved_at_end(state: accept_told(state: joined, rules:), rules:)
  assert again == [] as "the same neighbour told again counts nothing"
  let holding =
    neighbour_support.listing(start, [
      neighbour_support.neighbour(character_id: 1000, name: "Full House"),
    ])
  let #(_, second) =
    saved_at_end(state: accept_told(state: holding, rules:), rules:)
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
  let #(written, _) =
    neighbour_support.written(
      state: accepting,
      rules:,
      answer: store.NeighbourAccepted(
        neighbour: store.HeldNeighbour(
          card: neighbour_support.friend_card(),
          level: neighbour_level.Normal,
        ),
        their_level: neighbour_level.Normal,
      ),
    )
  let #(_, accepted) = saved_at_end(state: written, rules:)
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
    saved_at_end(
      state: played,
      rules: world_entry_support.character_rules(character: played, tables:),
    )
  assert at_login == earned as "a neighbour held at login"
}
