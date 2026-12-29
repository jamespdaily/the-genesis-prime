//// What the tests of a character's side of its group share: a connection's feature in the
//// world, the service's deliveries to the player 1, the service's crash and the frames written.

import genesis_prime/character/group/finder
import genesis_prime/character/group/group.{type Effect, type State, Send, Shell}
import genesis_prime/character/residence/residence_map
import genesis_prime/platform/address/map_id
import genesis_prime/platform/groups/groups_rule.{
  type Identity, Addressed, GroupId,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{ConnectionId}
import gleam/dict
import gleam/list
import gleam/option.{Some}
import support/fixture_tables
import support/groups_rule_support as groups

/// The feature of the player `number` on the connection of that number, in the world.
pub fn up(number number: Int) -> State {
  let #(state, _) =
    group.entered(
      group: group.new(),
      connection: ConnectionId(number),
      card: groups.card(number),
      map: map_id.MapId(world_id: 870, instance: 0),
      stand: residence_map.NoDungeonCopy,
    )
  state
}

/// The feature of a player in the group numbered `number`, led by the `leader`, the first of
/// its characters.
pub fn in_group(
  state state: State,
  number number: Int,
  leader leader: Identity,
  others others: List(Identity),
) -> State {
  let membership =
    group.Membership(
      group: GroupId(number),
      leader:,
      members: [leader, ..others],
      factions: dict.new(),
    )
  group.State(..state, membership: Some(membership))
}

/// The frames the effects write, in order.
pub fn frames(effects: List(Effect)) -> List(Frame) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Send(frame:) -> Ok(frame)
      group.Log(..)
      | Shell(..)
      | group.Chats(..)
      | group.CopiesToUnit(..)
      | group.MovesOut
      | group.Enters(..) -> Error(Nil)
    }
  })
}

/// The service's delivery to the player 1, with what it writes.
pub fn delivered(
  state: State,
  delivery: groups_rule.Delivery,
) -> #(State, List(Effect)) {
  let to = groups.id(1)
  group.delivered(
    group: state,
    connection: ConnectionId(1),
    card: fn(_) { groups.card(1) },
    addressed: Addressed(to:, delivery:),
    may_play: fn(_) { False },
    world_of: finder.world_of(fixture_tables.shared(), _),
  )
}

/// The feature after the crash of the service it watches, and what the crash writes.
pub fn crashed(state: State) -> #(State, List(Effect)) {
  let assert group.Up(watch:, ..) = state.service as "the service is watched"
  let assert Ok(crash) =
    group.watch_ended(group: state, watch:, end: step.Crashed)
    as "the watch is the group feature's"
  crash
}
