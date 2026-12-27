//// What a character in the world knows of its account friends' status.

import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import genesis_prime/platform/who_table.{type LookedUp}
import genesis_prime/shared/chat/who.{type WhoPlayer}

/// The wait of the first round after the list was read, in milliseconds.
pub const first_delay_ms = 1

/// What the rule carries out, in order.
pub type Effect {
  Send(frame: Frame)
  Start(after_ms: Int)
  Read(account_ids: List(Int))
}

pub opaque type State {
  State
}

pub fn new() -> State {
  State
}

pub fn listed(
  state state: State,
  friends _friends: List(store.AccountFriend),
) -> #(State, List(Effect)) {
  #(state, [])
}

pub fn kept(
  state state: State,
  friendship_ids _friendship_ids: List(Int),
) -> State {
  state
}

pub fn entered(state state: State) -> #(State, List(Effect)) {
  #(state, [])
}

pub fn left(state state: State) -> State {
  state
}

pub fn fired(state state: State) -> #(State, List(Effect)) {
  #(state, [])
}

pub fn round(
  state state: State,
  found _found: Result(LookedUp(WhoPlayer), Nil),
  now_ms _now_ms: Int,
  realm_id _realm_id: Int,
) -> #(State, List(Effect)) {
  #(state, [])
}

pub fn asked(
  state _state: State,
  friendship_ids _friendship_ids: List(Int),
) -> List(#(Int, Int)) {
  []
}

pub fn zones(
  asked _asked: List(#(Int, Int)),
  found _found: Result(LookedUp(WhoPlayer), Nil),
  realm_id _realm_id: Int,
) -> List(Effect) {
  []
}

pub fn shows_name(state _state: State, name _name: List(Int)) -> Bool {
  False
}

pub fn shows_character(
  state _state: State,
  character_id _character_id: Int,
) -> Bool {
  False
}
