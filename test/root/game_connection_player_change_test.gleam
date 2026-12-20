//// What the caster's game connection does with the changes its cast rule tells another
//// player (`genesis_prime/unit/spell/casting` `cast_effects`): it tells the connection
//// of that player, for the stay the cast's address names, `TellLanding` to the map of a
//// `Change` with its own connection and stay as the caster, and writes nothing to its own client. The
//// shell decides nothing: the rule chose the change, the source and whether it outlives
//// sight. Expected values come from these places.
//// - `genesis_prime/unit/sight/held_changes`: a start names the caster's connection and stay
////   (`from`, `from_stay`), which the player holds the change against; an end names the
////   caster's connection and the source.
//// - `genesis_prime/platform/client_connection` `TellLanding(.., to_stay, ChangeStart | ChangeEnd |
////   CastWent)`: the stay is the player's, from the address the go used (the map's `SeenBy`).
//// - The caster is the tests' connection 1 in the stay `world_entry_support` gives its
////   `Entered`; the ally is connection 2 in the stay `map_support.stay(count: 2)`.

import character/world_entry_support
import genesis_prime/data/table/id.{
  type Spell4Id, Spell4EffectsId, Spell4Id, UnitProperty2Id,
}
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/step/step.{type Effect, Now, OwnEffect}
import genesis_prime/root/server
import genesis_prime/shared/combat/player_change.{
  Absorb, KeptWhenUnseen, PlayerCastWent, PlayerChangeEnds, PlayerChangeStarts,
  Property,
}
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/unit/unit_casts.{type HeldEffect, EndsAt, HeldEffect}
import genesis_prime/shared/unit/unit_properties.{type Source, Change, Source}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/exchange
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/sight/player_address.{
  type PlayerAddress, PlayerAddress,
}
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/take as unit_take
import genesis_prime/unit/unit_settings
import gleam/dict
import gleam/list
import map/map_support
import support/game_connection_support as support
import tools/owned_test

const ally_connection = 2

fn address() -> PlayerAddress {
  PlayerAddress(
    address: map_support.address(number: ally_connection),
    unit_id: 40,
  )
}

fn source() -> Source {
  Source(cast_id: 2_147_500_000, effect_id: Spell4EffectsId(130_470))
}

fn modifier() -> unit_properties.Modifier {
  Change(
    property: UnitProperty2Id(161),
    mode: 3,
    multiplier: 0.86,
    flat: 0.0,
    per_level: 0.0,
  )
}

/// The spell of the cast that holds the change: Phantasmal Armor tier 9 (Spell4 54806).
fn spell4_id() -> Spell4Id {
  Spell4Id(54_806)
}

/// The effect the rule tells with the change, its start a monotonic time before the clock
/// origin so that a start taken as a delay, or as 0, differs from it.
fn held_effect() -> HeldEffect {
  HeldEffect(
    effect_id: source().effect_id,
    starts_ms: -4000,
    ends: EndsAt(ms: 6000),
  )
}

/// The tests' caster, in the world.
fn entered() -> unit_state.State {
  world_entry_support.entered_after(clock_origin_ms: 600)
}

fn unit_settings() -> unit_settings.UnitSettings {
  server.unit_settings_of(settings: support.settings())
}

/// What a tell to the ally's connection is, as the caster's connection sends it: to the
/// map, for the ally's connection and stay, with the caster's own connection and stay.
fn told_to_the_ally(
  change change: player_change.PlayerChange,
) -> Effect(step.ConnectionEffect(exchange.Request)) {
  let landing = case change {
    PlayerChangeStarts(..) -> map_message.ChangeStart(change:)
    PlayerChangeEnds(..) -> map_message.ChangeEnd(change:)
    PlayerCastWent(..) -> map_message.CastWent(change:)
  }
  OwnEffect(step.Tell(
    to: step.Map(map: entered().map, incarnation: entered().incarnation),
    request: connection_exchange.AskGame(
      exchange.TellMap(told: map_message.TellLanding(
        from: entered().address,
        to: address().address,
        landing:,
      )),
    ),
  ))
}

/// What the unit tells the map for `effects`, as the effects the connection carried out when the
/// unit was part of it; a write or any other out is a failure of the row.
fn carried(
  unit unit: unit_state.State,
  effects effects: List(cast_state.Effect),
) -> List(Effect(step.ConnectionEffect(exchange.Request))) {
  let now = Now(monotonic_ms: 0, filetime: 0)
  casting.cast_effects(
    entered: unit,
    unit_settings: unit_settings(),
    now:,
    effects:,
  ).1
  |> as_tells(unit:)
}

fn as_tells(
  outs outs: List(unit_out.Out),
  unit unit: unit_state.State,
) -> List(Effect(step.ConnectionEffect(exchange.Request))) {
  list.map(outs, fn(each) {
    case each {
      unit_out.TellMap(request:) ->
        OwnEffect(step.Tell(
          to: step.Map(map: unit.map, incarnation: unit.incarnation),
          request:,
        ))
      unit_out.Write(..)
      | unit_out.TellMove(..)
      | unit_out.StartTimer(..)
      | unit_out.CancelTimer(..)
      | unit_out.Log(..)
      | unit_out.ToCharacter(..)
      | unit_out.End(..) ->
        panic as "the unit made an out that is no tell to the map"
    }
  })
}

pub fn a_change_the_cast_rule_tells_a_player_is_sent_to_the_map_for_that_players_connection_and_stay_from_the_casters_own_connection_and_stay_test() -> Nil {
  use <- owned_test.run(10_000)
  let from = entered().address
  // The effect, what it tells and to whom; nothing is written to the caster's client.
  let rows = [
    #(
      "an absorb start: one tell to the map for the ally's connection and stay, from the caster's connection and stay, the sight as the rule gave it",
      cast_state.OtherPlayerChangeStarts(
        address: address(),
        source: source(),
        change: player_change.Applies(Absorb(amount: 300, mask: 7)),
        sight: KeptWhenUnseen,
        spell4_id: spell4_id(),
        effect: held_effect(),
      ),
      [
        told_to_the_ally(change: PlayerChangeStarts(
          from:,
          source: source(),
          change: player_change.Applies(Absorb(amount: 300, mask: 7)),
          sight: KeptWhenUnseen,
          spell4_id: spell4_id(),
          effect: held_effect(),
        )),
      ],
    ),
    #(
      "a property modifier start with the sight that ends when unseen",
      cast_state.OtherPlayerChangeStarts(
        address: address(),
        source: source(),
        change: player_change.Applies(Property(modifier: modifier())),
        sight: player_change.EndsWhenUnseen,
        spell4_id: spell4_id(),
        effect: held_effect(),
      ),
      [
        told_to_the_ally(change: PlayerChangeStarts(
          from:,
          source: source(),
          change: player_change.Applies(Property(modifier: modifier())),
          sight: player_change.EndsWhenUnseen,
          spell4_id: spell4_id(),
          effect: held_effect(),
        )),
      ],
    ),
    #(
      "a went: one tell to the map for the ally's connection and stay, from the caster's own connection, with the cast id as the rule gave it",
      cast_state.OtherPlayerCastWent(
        address: address(),
        cast_id: source().cast_id,
      ),
      [
        told_to_the_ally(change: PlayerCastWent(
          from:,
          cast_id: source().cast_id,
        )),
      ],
    ),
    #(
      "an end: one tell for the ally's stay naming the caster's connection and the source",
      cast_state.OtherPlayerChangeEnds(address: address(), source: source()),
      [
        told_to_the_ally(change: PlayerChangeEnds(from:, source: source())),
      ],
    ),
  ]
  list.each(rows, fn(row) {
    let #(reason, effect, expected) = row
    assert carried(unit: entered(), effects: [effect]) == expected as reason
  })
  // The player leaves the world holding a change it told: the unit tells the ally its end, for
  // the ally's own stay.
  let held =
    cast_state.HeldOnPlayer(
      source: source(),
      address: address(),
      sight: KeptWhenUnseen,
      spell4_id: spell4_id(),
      stack: lasting.Stack(
        group_id: 387,
        cap: 1,
        kind: lasting.PerCaster,
        priority: 100,
      ),
      started_ms: 0,
    )
  let leaving =
    unit_state.State(
      ..entered(),
      cast: cast_state.State(
        ..entered().cast,
        on_units: dict.from_list([#(source().cast_id, [held])]),
      ),
    )
  let #(_, outs) =
    unit_take.take(
      state: leaving,
      unit_settings: unit_settings(),
      now: Now(monotonic_ms: 0, filetime: 0),
      input: unit_input.FromCharacter(message: unit_message.Leave(
        from: leaving.character,
      )),
    )
  let tell = told_to_the_ally(change: PlayerChangeEnds(from:, source: source()))
  assert list.contains(as_tells(outs: tell_outs(outs:), unit: leaving), tell)
    as "the unit's leaving tells the ally the end of the change it holds, for the ally's stay"
  assert !list.any(outs, fn(each) {
    case each {
      unit_out.Write(..) -> True
      unit_out.TellMap(..)
      | unit_out.TellMove(..)
      | unit_out.StartTimer(..)
      | unit_out.CancelTimer(..)
      | unit_out.Log(..)
      | unit_out.ToCharacter(..)
      | unit_out.End(..) -> False
    }
  })
    as "nothing is written to the caster's client by it"
}

/// The tells to the map among the outs.
fn tell_outs(outs outs: List(unit_out.Out)) -> List(unit_out.Out) {
  list.filter(outs, fn(each) {
    case each {
      unit_out.TellMap(..) -> True
      unit_out.Write(..)
      | unit_out.TellMove(..)
      | unit_out.StartTimer(..)
      | unit_out.CancelTimer(..)
      | unit_out.Log(..)
      | unit_out.ToCharacter(..)
      | unit_out.End(..) -> False
    }
  })
}
