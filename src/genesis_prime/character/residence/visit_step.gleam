//// What a change of a visited home means to those who visit it.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_out.{
  type Out, MovesDeadline, OfVisit, Visitors,
}
import genesis_prime/character/character_step
import genesis_prime/character/residence/visit
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/player/map_answer
import gleam/bool
import gleam/list
import gleam/option.{None, Some}

/// A step that changed who may enter the player's home (its level, its neighbour list or whom
/// it ignores) tells those who visit that home. The same change may end a link by which the
/// player itself visits another, so it reads that visit again too. The store holds the change by
/// then.
pub fn entry_rights_changed(
  before before: State,
  state state: State,
) -> #(State, List(Out)) {
  use <- bool.guard(
    when: state.privacy == before.privacy
      && state.neighbouring.neighbours == before.neighbouring.neighbours
      && {
      state.friendships == before.friendships || state.ignored == before.ignored
    },
    return: #(state, []),
  )
  let told = case state.residence {
    Some(held) -> [
      Visitors(effect: visit.TellsVisitors(residence_id: held.residence_id)),
    ]
    None -> []
  }
  let #(state, reads) = visit_changed(state:, change: nothing_placed)
  #(state, list.append(told, reads))
}

/// A change of the visited home that moves no decor: only who may enter it.
pub const nothing_placed =
  map_answer.PlotChange(placed: [], gone: [], house: map_answer.SameHouse)

/// The visited home changed (`visit.changed`): the timer that reads it again starts, unless one
/// runs, or the player is on its way out, where the claim made again starts it.
pub fn visit_changed(
  state state: State,
  change change: map_answer.PlotChange,
) -> #(State, List(Out)) {
  let #(visiting, start) = visit.changed(visit: state.visiting, change:)
  let state = State(..state, visiting:)
  case
    start,
    character_step.between_maps(state) || character_step.stay_held(state:)
  {
    Some(after_ms), False -> #(state, [
      MovesDeadline(
        timer: OfVisit,
        move: deadline_timer.StartDeadlineTimer(after_ms:),
      ),
    ])
    Some(_), True | None, _ -> #(state, [])
  }
}

/// `effect` for the group of those who visit the home `visiting` is of, none when it is of none.
pub fn visitors_group(
  visiting visiting: visit.Visit,
  effect effect: fn(Int) -> visit.VisitorsEffect,
) -> List(Out) {
  case visit.stood_on(visit: visiting, own: None) {
    Some(held) -> [Visitors(effect: effect(held.residence_id))]
    None -> []
  }
}
