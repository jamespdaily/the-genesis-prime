//// What a creature's held crowd-control states say about its movement
//// (`genesis_prime/unit/creature/creature_control` `stops_moving`, the mask
//// `genesis_prime/shared/spell/crowd_control` `stopping_mask` works out of the client's
//// CCStates table). Expected values come from the client's CCStates rows, read with
//// `table_rows -- CCStates`: the states whose `flags` hold the value 2 are 0 Stun
//// (30), 1 Sleep (30), 2 Root (195), 7 Hold (87), 8 Knockdown (30), 12 Disable (95),
//// 16 Knockback (30), 17 Pushback (22), 18 Pull (30), 19 PositionSwitch (6) and 26
//// DisableCinematic (95); the other 17 rows (3 Disarm 0, 4 Silence 0, 5 Polymorph 0, 6
//// Fear 4, 9 Vulnerability 37, 20 Tether 129, 21 Snare 129 ...) do not. The client's
//// own use of the value is `UnitHasCCStateFlag02` (0x14045e630): the player's own
//// movement input is dropped while a unit holds a state with it.

import genesis_prime/data/message/crowd_control_state.{
  type CrowdControlState, Fear, Polymorph, Root, Snare, Stun, Tether,
}
import genesis_prime/platform/step/step
import genesis_prime/shared/combat/hit.{Offence}
import genesis_prime/shared/combat/strike_tell.{type ControlTell, Key, Strike}
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/creature/creature_control
import gleam/int
import gleam/list
import gleam/option.{None}
import shared/creature/spawn_support
import shared/spell/crowd_control_support
import support/fixture_tables
import tools/owned_test

/// The creature holding these states, each landed by its own strike at 0 ms on a
/// creature with no armor.
fn holding(states states: List(CrowdControlState)) -> creature_control.State {
  list.index_fold(states, creature_control.new(), fn(state, held, index) {
    creature_control.land(
      state:,
      tell: strike_for(
        controls: [
          crowd_control_support.holding(
            state: held,
            duration_ms: 2000,
            instance_id: 100 + index,
          ),
        ],
        cast_id: index + 1,
      ),
      armor: creature_combat.NoArmor,
      refill_ms: 0,
      now_ms: 0,
    ).state
  })
}

fn strike_for(
  controls controls: List(ControlTell),
  cast_id cast_id: Int,
) -> strike_tell.Tell {
  strike_by(connection: 2, controls:, cast_id:)
}

/// A strike of the player of this connection's cast `cast_id`.
fn strike_by(
  connection connection: Int,
  controls controls: List(ControlTell),
  cast_id cast_id: Int,
) -> strike_tell.Tell {
  Strike(
    key: Key(cast_id:, occasion: strike_tell.AtGo(phase: 0), unit_id: 7),
    from: step.Connection(step.ConnectionId(connection)),
    striker: spawn_support.beast_striker(),
    offence: Offence(
      blows: [],
      crit_chance: 0.0,
      crit_severity: 1.5,
      strikethrough: 0.0,
    ),
    controls:,
    gates: [],
    stack: None,
  )
}

pub fn only_a_flag_two_state_stops_a_creature_moving_test() -> Nil {
  use <- owned_test.run(5000)
  let stopped_by = crowd_control.stopping_mask(tables: fixture_tables.shared())
  assert stopped_by
    == list.fold([0, 1, 2, 7, 8, 12, 16, 17, 18, 19, 26], 0, fn(mask, state) {
      int.bitwise_or(mask, int.bitwise_shift_left(1, state))
    })
    as "the mask is the states whose CCStates flags hold the value 2, none other"
  assert creature_control.stops_moving(
    state: holding(states: [Stun]),
    stopped_by:,
  )
    as "Stun, flags 30"
  assert creature_control.stops_moving(
    state: holding(states: [Root]),
    stopped_by:,
  )
    as "Root, flags 195"
  assert !creature_control.stops_moving(
    state: holding(states: [Snare]),
    stopped_by:,
  )
    as "Snare, flags 129"
  assert !creature_control.stops_moving(
    state: holding(states: [Polymorph]),
    stopped_by:,
  )
    as "Polymorph, flags 0"
  assert !creature_control.stops_moving(
    state: holding(states: [Fear]),
    stopped_by:,
  )
    as "Fear, flags 4"
  assert !creature_control.stops_moving(
    state: holding(states: [Tether]),
    stopped_by:,
  )
    as "Tether, flags 129"
  assert !creature_control.stops_moving(
    state: creature_control.new(),
    stopped_by:,
  )
    as "a creature holding nothing moves"
  assert creature_control.stops_moving(
    state: holding(states: [Snare, Fear, Root]),
    stopped_by:,
  )
    as "one state with the value among others stops it"
}

pub fn only_a_stun_a_knockdown_or_a_knockback_lets_a_creature_cast_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let hard =
    int.range(from: 27, to: -1, with: [], run: fn(found, number) {
      case
        creature_control.hard_held(
          state: holding(states: [crowd_control_state.from_value(number)]),
        )
      {
        True -> [number, ..found]
        False -> found
      }
    })
  assert hard == [0, 8, 16]
    as "the retail record (WildStar wiki, Combat, Moment of Opportunity) names Stun 0, Knockdown 8 and Knockback 16, and no other of the 28 states"
  assert !creature_control.hard_held(state: creature_control.new())
    as "a creature holding nothing casts"
  assert creature_control.hard_held(state: holding(states: [Snare, Fear, Stun]))
    as "one of the three among others refuses every cast"
}

/// What the creature holds when player 2's cast 1 landed a Stun (instance 101) and a Snare
/// (102), player 2's cast 2 a Stun (103) and player 3's cast 1 a Stun (104), each at 0 ms on
/// a creature with no armor; the controls are numbered 1 to 4 in that order.
fn held_by_two_players() -> creature_control.State {
  let land = fn(state, tell) {
    creature_control.land(
      state:,
      tell:,
      armor: creature_combat.NoArmor,
      refill_ms: 0,
      now_ms: 0,
    ).state
  }
  let holding = fn(state, instance_id) {
    crowd_control_support.holding(state:, duration_ms: 2000, instance_id:)
  }
  creature_control.new()
  |> land(
    strike_by(connection: 2, cast_id: 1, controls: [
      holding(Stun, 101),
      holding(Snare, 102),
    ]),
  )
  |> land(strike_by(connection: 2, cast_id: 2, controls: [holding(Stun, 103)]))
  |> land(strike_by(connection: 3, cast_id: 1, controls: [holding(Stun, 104)]))
}

/// The 0x880 each effect of `ended_by` asks for (state, cast id, instance id) and the numbers
/// of the controls whose timers it cancels, in order.
fn ended_in(
  effects effects: List(creature_control.Effect),
) -> #(List(#(CrowdControlState, Int, Int)), List(Int)) {
  #(
    list.filter_map(effects, fn(effect) {
      case effect {
        creature_control.ToViewers(unit_news.CrowdControlEnded(
          state:,
          cast_id:,
          instance_id:,
        )) -> Ok(#(state, cast_id, instance_id))
        creature_control.ToViewers(_)
        | creature_control.StartTimer(..)
        | creature_control.CancelTimer(..)
        | creature_control.StartRefill(..)
        | creature_control.CancelRefill -> Error(Nil)
      }
    }),
    list.filter_map(effects, fn(effect) {
      case effect {
        creature_control.CancelTimer(control:) -> Ok(control)
        creature_control.ToViewers(_)
        | creature_control.StartTimer(..)
        | creature_control.StartRefill(..)
        | creature_control.CancelRefill -> Error(Nil)
      }
    }),
  )
}

pub fn a_caster_ending_its_cast_ends_the_states_that_cast_landed_and_no_other_state_test() -> Nil {
  use <- owned_test.run(5000)
  // Each state of the cast ends with its own 0x880 naming the cast and the instance the go
  // gave it (`opcode.0x880`), and its timer is cancelled; a state of the same player's other
  // cast, or of another player's cast of the same id, stays (a cast id names its caster's).
  let mask = fn(state) {
    int.bitwise_shift_left(1, crowd_control_state.to_value(state))
  }
  list.each(
    [
      #(
        2,
        1,
        [#(Stun, 1, 101), #(Snare, 1, 102)],
        [1, 2],
        True,
        False,
        "both states of player 2's cast 1 end, in the order they landed, and the Stuns of player 2's cast 2 and player 3's cast 1 stay",
      ),
      #(
        3,
        1,
        [#(Stun, 1, 104)],
        [4],
        True,
        True,
        "player 3's cast 1 ends its one Stun, though player 2 holds states of a cast with the same id",
      ),
      #(
        2,
        2,
        [#(Stun, 2, 103)],
        [3],
        True,
        True,
        "player 2's cast 2 ends its Stun alone",
      ),
      #(2, 3, [], [], True, True, "a cast that landed no state ends nothing"),
      #(9, 1, [], [], True, True, "a player that landed no state ends nothing"),
    ],
    fn(row) {
      let #(connection, cast_id, ended, cancelled, holds_stun, holds_snare, why) =
        row
      let caster = step.Connection(step.ConnectionId(connection))
      let #(state, effects) =
        creature_control.ended_by(
          state: held_by_two_players(),
          caster:,
          cast_id:,
        )
      assert ended_in(effects:) == #(ended, cancelled) as why
      assert creature_control.refuses(state:, mask: mask(Stun)) == holds_stun
        as { "Stun held afterwards: " <> why }
      assert creature_control.refuses(state:, mask: mask(Snare)) == holds_snare
        as { "Snare held afterwards: " <> why }
      let #(_, again) = creature_control.ended_by(state:, caster:, cast_id:)
      assert again == []
        as { "a second end of the same cast does nothing: " <> why }
    },
  )
}

/// What a creature holds when player 2's cast 1 landed a Snare (instance 101) that lasts until
/// removed and its cast 2 a Stun (102) for 2000 ms, and player 3's cast 1 a Stun (103) that
/// lasts until removed, each at 0 ms on a creature with no armor; the controls are numbered 1
/// to 3 in that order.
fn held_until_removed_by_two_players() -> creature_control.State {
  let land = fn(state, tell) {
    creature_control.land(
      state:,
      tell:,
      armor: creature_combat.NoArmor,
      refill_ms: 0,
      now_ms: 0,
    ).state
  }
  creature_control.new()
  |> land(
    strike_by(connection: 2, cast_id: 1, controls: [
      crowd_control_support.holding_until_removed(
        state: Snare,
        instance_id: 101,
      ),
    ]),
  )
  |> land(
    strike_by(connection: 2, cast_id: 2, controls: [
      crowd_control_support.holding(
        state: Stun,
        duration_ms: 2000,
        instance_id: 102,
      ),
    ]),
  )
  |> land(
    strike_by(connection: 3, cast_id: 1, controls: [
      crowd_control_support.holding_until_removed(state: Stun, instance_id: 103),
    ]),
  )
}

pub fn a_creature_holds_an_until_removed_state_with_no_timer_test() -> Nil {
  use <- owned_test.run(5000)
  // The client ends a state only by a 0x880, by the unit's death or when the unit is
  // destroyed, never by time (`cc_state.end`), so a state the plan keeps for its aura has no
  // timer: the aura's node ends it.
  let landing =
    creature_control.land(
      state: creature_control.new(),
      tell: strike_for(
        controls: [
          crowd_control_support.holding_until_removed(
            state: Snare,
            instance_id: 101,
          ),
        ],
        cast_id: 1,
      ),
      armor: creature_combat.NoArmor,
      refill_ms: 0,
      now_ms: 500,
    )
  let assert [landed] = landing.landed as "the state lands"
  assert landed.ends_at_ms == lasts.EndsUntilRemoved
    as "the caster is told it ends with no time"
  assert landing.effects
    == [
      creature_control.ToViewers(unit_news.CrowdControlApplied(
        state: Snare,
        instance_id: 101,
      )),
    ]
    as "the viewers are sent the 0x87f and no timer is started"
  assert creature_control.refuses(
    state: landing.state,
    mask: int.bitwise_shift_left(1, crowd_control_state.to_value(Snare)),
  )
    as "the creature holds the state"
}

pub fn a_creature_ends_an_until_removed_state_with_0x880_when_told_its_cast_ended_test() -> Nil {
  use <- owned_test.run(5000)
  let caster = step.Connection(step.ConnectionId(2))
  let #(state, effects) =
    creature_control.ended_by(
      state: held_until_removed_by_two_players(),
      caster:,
      cast_id: 1,
    )
  assert effects
    == [
      creature_control.ToViewers(unit_news.CrowdControlEnded(
        state: Snare,
        cast_id: 1,
        instance_id: 101,
      )),
    ]
    as "the Snare ends with its 0x880 naming the cast and the instance, and no timer is cancelled, as it has none"
  assert !creature_control.refuses(
    state:,
    mask: int.bitwise_shift_left(1, crowd_control_state.to_value(Snare)),
  )
    as "the creature no longer holds it"
  assert creature_control.refuses(
    state:,
    mask: int.bitwise_shift_left(1, crowd_control_state.to_value(Stun)),
  )
    as "the Stuns of player 2's other cast and of player 3's cast stay"
}

pub fn a_caster_gone_ends_that_casters_until_removed_states_and_no_other_test() -> Nil {
  use <- owned_test.run(5000)
  // A caster whose connection ended leaves no node to tell the creature. The states of its that
  // last until removed end at once, each with a 0x880; its state that has a timer ends at its
  // timer, and another caster's states stand.
  let #(state, effects) =
    creature_control.caster_gone(
      state: held_until_removed_by_two_players(),
      caster: step.Connection(step.ConnectionId(2)),
    )
  assert ended_in(effects:) == #([#(Snare, 1, 101)], [])
    as "player 2's Snare, held until removed, ends with its 0x880, and no timer is cancelled"
  let stun = int.bitwise_shift_left(1, crowd_control_state.to_value(Stun))
  assert creature_control.refuses(state:, mask: stun)
    as "player 2's timed Stun stays for its timer, and player 3's Stun stays"
  let #(_, again) =
    creature_control.caster_gone(
      state:,
      caster: step.Connection(step.ConnectionId(2)),
    )
  assert again == [] as "a second end of the same caster does nothing"
  let #(_, none) =
    creature_control.caster_gone(
      state:,
      caster: step.Connection(step.ConnectionId(9)),
    )
  assert none == [] as "a caster that landed no state ends nothing"
  let #(state, effects) =
    creature_control.caster_gone(
      state: held_until_removed_by_two_players(),
      caster: step.Connection(step.ConnectionId(3)),
    )
  assert ended_in(effects:) == #([#(Stun, 1, 103)], [])
    as "player 3's Stun ends alone"
  assert creature_control.refuses(state:, mask: stun)
    as "player 2's timed Stun stays"
}

pub fn a_creature_dying_drops_an_until_removed_state_without_a_0x880_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, effects) =
    creature_control.died(state: held_until_removed_by_two_players())
  assert effects == [creature_control.CancelTimer(control: 2)]
    as "only the timed Stun's timer is cancelled; the states with no timer have none, and no 0x880 is sent"
  assert !creature_control.refuses(state:, mask: 0xFFFFFFF)
    as "the creature holds no state"
}
