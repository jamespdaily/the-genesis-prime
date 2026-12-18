//// The state flags word the player's movement keeps (`genesis_prime/unit/movement/movement`).
//// Expected values come from these places.
//// - `unit.state_flags.source`: the player's word comes only from the kind 24 entries of its 0x637,
////   each of which replaces the word whole, and a frame with no kind 24 leaves it as it was; types
////   86 and 87 read bits 0x40 (jump) and 0x2 (move asked) of it.
//// - The client's own writer of kind 24 (movement_command.kind_24): a word of at most 0x3ffff, 18
////   bits, so a word above it ends the connection.
//// - The moving bit is bit 0x2 (`movement.started_moving`): a player is moving while it is set.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/unit/movement/movement
import support/place_support
import tools/owned_test

fn spot() -> Place {
  place_support.at(
    world_id: 3460,
    world_zone_id: 5967,
    x: -50.5,
    y: -861.4,
    z: 307.8,
  )
}

/// The movement of a player that has entered, after a frame with these commands.
fn after(
  state state: movement.State,
  commands commands: List(movement.Command),
) -> movement.State {
  let assert Ok(next) =
    movement.moved(
      state:,
      moves: movement.Moves(client_clock: 0x1234, commands:),
    )
    as "the commands are within what the client writes"
  next
}

pub fn a_state_flags_frame_keeps_the_whole_word_test() -> Nil {
  use <- owned_test.run(5000)
  let entered = movement.entered(place: spot())
  assert movement.state_flags(state: entered) == 0
    as "a player that has entered holds no flag"
  let jumping =
    after(state: entered, commands: [movement.StateFlags(flags: 0x842)])
  assert movement.state_flags(state: jumping) == 0x842
    as "the word is kept whole: the jump bit 0x40, the move bit 0x2 and the second jump bit 0x800"
  let later =
    after(state: jumping, commands: [
      movement.StateFlags(flags: 0x100),
      movement.StateFlags(flags: 0x40),
    ])
  assert movement.state_flags(state: later) == 0x40
    as "the last kind 24 of a frame replaces the word whole"
  let silent = after(state: later, commands: [movement.Mode(mode: 1)])
  assert movement.state_flags(state: silent) == 0x40
    as "a frame with no kind 24 leaves the word as it was"
  let widest =
    after(state: silent, commands: [movement.StateFlags(flags: 0x3ffff)])
  assert movement.state_flags(state: widest) == 0x3ffff
    as "the 18 bits the client writes are all kept"
  assert movement.moved(
      state: widest,
      moves: movement.Moves(client_clock: 1, commands: [
        movement.StateFlags(flags: 0x40000),
      ]),
    )
    == Error(movement.UnknownStateFlags(flags: 0x40000))
    as "a word above 0x3ffff is refused, and the word stays"
}

pub fn moving_is_derived_from_the_kept_word_test() -> Nil {
  use <- owned_test.run(5000)
  let entered = movement.entered(place: spot())
  let standing =
    after(state: entered, commands: [movement.StateFlags(flags: 0x40)])
  let moving =
    after(state: standing, commands: [movement.StateFlags(flags: 0x42)])
  assert !movement.is_moving(state: standing)
    as "a word with only the jump bit is not moving"
  assert movement.is_moving(state: moving)
    && movement.state_flags(state: moving) == 0x42
    as "bit 0x2 of the word is moving"
  assert movement.started_moving(from: standing, to: moving)
    as "the word going from 0x40 to 0x42 starts a move"
  assert !movement.started_moving(from: moving, to: standing)
    as "and 0x42 to 0x40 stops it"
  let joined = movement.entered_moving(place: spot(), moving: True)
  assert movement.is_moving(state: joined)
    && movement.state_flags(state: joined) == 0x2
    as "a join that keeps the moving bit holds a word with that bit alone"
  assert movement.state_flags(state: movement.entered_moving(
      place: spot(),
      moving: False,
    ))
    == 0
    as "and one that does not holds none"
}
