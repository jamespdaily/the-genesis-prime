//// The ride rule (genesis_prime/shared/spell/ride): none or one ride, and the one way each
//// cause ends it; and the mount's unit id. Expected values come from these places:
//// - Spell4Effects 224965 (85562, type 36): Creature2 58424 (dataBits00), UnitVehicle 411
////   (dataBits01), ItemDisplay 8581 (dataBits04). Spell4Effects 4742 (2823, type 36): the
////   ground mount Creature2 8725, UnitVehicle 1.
//// - `opcode.0x1af`: the client asks to get off. Spell4 56476 (Daze) takes a player off.
//// - `0x14047f0c0`: the client makes ids of its own from 0xC0000000.
//// - That every cause ends the ride and its cast, and that one hit does not, are the server's
////   choices; the second is a guess.

import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/table/id.{Creature2Id, Spell4EffectsId, Spell4Id}
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/ride
import genesis_prime/shared/spell/spell_plan.{type Spell}
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state.{type State} as cast_state
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import support/client_tables
import support/fixture_tables
import tools/owned_test
import unit/cast/cast_support as support
import unitest

const rider = 7

fn key(cast_id: Int) -> ride.Key {
  ride.Key(cast_id:, effect_id: Spell4EffectsId(224_965))
}

fn board() -> ride.Mount {
  ride.Mount(
    creature_id: Creature2Id(58_424),
    vehicle_id: 411,
    board_display_id: 8581,
  )
}

fn equivar() -> ride.Mount {
  ride.Mount(creature_id: Creature2Id(8725), vehicle_id: 1, board_display_id: 0)
}

fn mounted(
  state: ride.State,
  cast_id: Int,
  mount: ride.Mount,
  alive: Bool,
) -> #(ride.State, List(ride.Effect)) {
  ride.step(
    state:,
    input: ride.Mounted(owner: rider, key: key(cast_id), mount:, alive:),
  )
}

pub fn a_mount_row_gives_its_caster_one_ride_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, effects) = mounted(ride.new(), 100, board(), True)
  let assert Some(on) = ride.riding(state:) as "the caster rides"
  assert on.key == key(100) && on.mount == board()
  assert effects == [ride.Boarded(on)]
  // The same row of the same cast again gives no second ride.
  assert mounted(state, 100, board(), True) == #(state, [])
  let #(dead, effects) = mounted(ride.new(), 101, board(), False)
  assert ride.riding(state: dead) == None as "a dead caster gets no ride"
  assert effects == [ride.EndCast(101)]
}

pub fn a_second_summon_ends_the_first_ride_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) = mounted(ride.new(), 100, equivar(), True)
  let assert Some(first) = ride.riding(state:)
  let #(second_state, effects) = mounted(state, 200, board(), True)
  let assert Some(second) = ride.riding(state: second_state)
  assert effects == [ride.Left(first), ride.EndCast(100), ride.Boarded(second)]
    as "the first mount leaves before the second is boarded"
  assert second.unit_id != first.unit_id
  // The stack rule pushes the first cast off: whether its end comes after the second's go or
  // before it, the first ride ends once.
  assert ride.step(state: second_state, input: ride.CastEnded(100))
    == #(second_state, [])
  let #(state, effects) = ride.step(state:, input: ride.CastEnded(100))
  assert effects == [ride.Left(first), ride.EndCast(100)]
  assert ride.step(state:, input: ride.CastEnded(100)) == #(state, [])
  let #(_, effects) = mounted(state, 200, board(), True)
  let assert [ride.Boarded(_)] = effects
  Nil
}

fn stopping(state: crowd_control_state.CrowdControlState) -> ride.Input {
  ride.Held(
    states: [state],
    stopping_mask: crowd_control.stopping_mask(tables: fixture_tables.shared()),
  )
}

fn ride_spell(spell4_id: Int) -> Spell {
  let tables = client_tables.shared()
  let assert Ok(spell) =
    spell_plan.spell_alone(
      tables:,
      sources: spell_plan.sources_of(tables:),
      spell4_id:,
      chain: [],
    )
    as "the mount spell is planned"
  spell
}

/// The hoverboard's 85562 cast by the tests' player: the caster's state and the cast's id.
fn hoverboard_cast() -> #(State, Int) {
  let #(state, effects) =
    cast.level_up_started(
      cast: cast_state.new(),
      caster: support.caster(),
      spell: ride_spell(85_562),
      now: support.at(ms: 1000),
    )
  let #(state, _) = support.answered_with_no_targets(state:, effects:, at: 1000)
  let assert Ok(#(cast_id, _)) =
    list.find(cast_state.holders(cast: state), fn(entry) {
      { entry.1 }.spell.spell4_id == Spell4Id(85_562)
    })
    as "the cast stays held while its mount row lasts"
  #(state, cast_id)
}

/// The state after the input's persistence pass, which ends what no longer holds.
fn settled(state: State, at ms: Int) -> State {
  cast.persisted(
    cast: state,
    caster: support.caster(),
    now: support.at(ms:),
    place_of: fn(_) { Error(Nil) },
  ).0
}

pub fn each_cause_ends_a_ride_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, _) = mounted(ride.new(), 100, board(), True)
  let assert Some(on) = ride.riding(state:) as "the caster rides"
  let causes = [
    ride.LeaveAsked,
    ride.OwnerDied,
    ride.OwnerLeft,
    ride.ServerMoved,
    stopping(crowd_control_state.Stun),
    stopping(crowd_control_state.Knockdown),
    stopping(crowd_control_state.Daze),
    ride.CastEnded(100),
  ]
  list.each(causes, fn(cause) {
    let #(after, effects) = ride.step(state:, input: cause)
    assert effects == [ride.Left(on), ride.EndCast(100)]
    assert ride.riding(state: after) == None
    list.each(causes, fn(second) {
      assert ride.step(state: after, input: second) == #(after, [])
    })
  })
  list.each(
    [
      ride.HitTaken,
      ride.Held(states: [], stopping_mask: 0),
      stopping(crowd_control_state.AbilityRestriction),
      ride.CastEnded(999),
    ],
    fn(harmless) {
      assert ride.step(state:, input: harmless) == #(state, [])
    },
  )
  // The end of the cast, as the cast rule comes to it: the ride goes with the cast.
  use <- unitest.guard(client_tables.present())
  let #(held, cast_id) = hoverboard_cast()
  let assert Some(_) = ride.riding(state: held.ride)
  let assert Ok(#(removed, _)) =
    support.buff_cancelled_in(
      plans: dict.new(),
      state: held,
      cast_id:,
      at: 2000,
    )
    as "the player removes the buff"
  assert ride.riding(state: settled(removed, at: 2000).ride) == None
  // A push-off: a second mount takes the first's place in Spell4StackGroup 237.
  let #(pushed, effects) =
    cast.level_up_started(
      cast: held,
      caster: support.caster(),
      spell: ride_spell(85_562),
      now: support.at(ms: 3000),
    )
  let #(pushed, _) =
    support.answered_with_no_targets(state: pushed, effects:, at: 3000)
  let pushed = settled(pushed, at: 3000)
  let assert Some(next) = ride.riding(state: pushed.ride)
  assert next.key.cast_id != cast_id
  assert !dict.has_key(pushed.lingering, cast_id)
}

pub fn a_mount_id_meets_no_other_unit_test() -> Nil {
  use <- owned_test.run(5000)
  let ids =
    list.flat_map([1, rider, unit_id_range.unit_id_limit - 1], fn(rider) {
      list.map([0, 1, 1023], fn(count) {
        let id = unit_id_range.mount_unit_id(rider:, count:)
        assert id >= 0x8000_0000 && id < 0xC000_0000
          as "above every map unit's, ghost's, loot's and bot's id, below the client's own"
        assert unit_id_range.bot_owner(unit_id: id) == Error(Nil)
        id
      })
    })
  assert list.length(list.unique(ids)) == list.length(ids)
  assert unit_id_range.mount_unit_id(rider:, count: 1024)
    == unit_id_range.mount_unit_id(rider:, count: 0)
}
