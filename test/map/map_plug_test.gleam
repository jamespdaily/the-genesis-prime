//// The units of the plugs of a player's plot (`genesis_prime/map/map`, `StandPlugs`), run as
//// the pure rule it is. Expected values come from these places.
//// - `opcode.0x262.plug`: the client loads a plug's world for the plug unit of a socket, and
////   loads nothing while the socket holds one, so the old unit's 0x0355 goes first.
//// - HousingPlotInfo 165: the house plot's socket is 1159.
//// - HousingPlugItem 531 and 295: the plug worlds 3281 (the Construction Yard) and 1829.

import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{
  Asked, CallerId, ConnectionId, OwnEvent, Told,
}
import genesis_prime/shared/creature/static_object
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/set
import map/map_support
import support/connection_rule_support as support
import support/join_support
import support/map_spawn_support as spawns
import tools/owned_test

/// HousingPlotInfo.worldSocketId of the house plot.
const house_socket = 1159

pub fn an_objects_removal_reaches_the_player_before_the_unit_that_replaces_it_test() {
  use <- owned_test.run(5000)
  let state =
    map_support.with_objects(
      incarnation: 1,
      spawns: [],
      objects: [],
      kinds: spawns.default_kinds(),
    )
  let #(state, _) =
    spawns.feed(
      state:,
      at_ms: spawns.started_at_ms,
      event: OwnEvent(step.Started),
    )
  let #(state, joined) =
    spawns.step_with_start(
      state:,
      at_ms: 6000,
      event: OwnEvent(Asked(
        caller: CallerId(1),
        message: map_message.Join(
          joiner: ConnectionId(1),
          character: map_support.character(101),
          place: spawns.at(0.0),
          alive: True,
          hidden: set.new(),
          start: join_support.start(),
          ordinal: 1,
          stamp: step.Now(monotonic_ms: 0, filetime: 0),
          writer: None,
          plugs: [static_object.Plug(house_socket, 3281)],
        ),
      )),
    )
  let assert [yard] =
    list.flat_map(support.replies(joined), fn(reply) {
      case reply.1 {
        map_message.Joined(buildings:, ..) -> buildings
        _ -> []
      }
    })
    as "the join answers with the yard's unit"
  let #(_, stood) =
    spawns.feed(
      state:,
      at_ms: 7000,
      event: OwnEvent(
        Told(
          message: map_message.Tells(
            map_message.FromCharacter(
              map_message.StandPlugs(
                unit: map_support.unit(state:, connection: 1),
                plugs: [static_object.Plug(house_socket, 1829)],
              ),
            ),
          ),
        ),
      ),
    )
  let assert [#(1, gone), #(1, shown)] = spawns.player_sends(stood)
    as "the old unit's removal, then the new unit"
  assert gone == "Objects unseen " <> int.to_string(yard.unit_id)
  // The map gives unit ids in order, so the new unit has the next one.
  assert shown
    == "Plugs stood " <> int.to_string(yard.unit_id + 1) <> " of world 1829"
}
