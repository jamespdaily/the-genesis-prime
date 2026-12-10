//// The target join reads each target message (0x0185) the client sent against
//// the creature the message names. Expected values come from these places.
//// - SetPlayerTarget 0x14055b0e0: the body is the 32-bit unit id of the
////   target and 0 clears it (`opcode.0x185`); the function stops, without
////   storing a target or sending 0x0185, for a unit whose word 0x28, the
////   Creature2 row's `uiFlags`, has bit 0x4000 (`0x14039d4a0.faction`).
//// - The create layouts of `schema.toml` (0x0262): a creature, static, door,
////   mailbox, bind point and portal unit carry a Creature2 id; a player and a
////   ghost carry none. A destroy (0x0355) removes the unit. A unit id belongs to
////   the connection that was told it.
//// - The recorded bodies: every recorded 0x0185 body is 4 bytes, the unit id
////   in little-endian order.
//// - The committed fixture's Creature2 rows: 4064 has 0x4000 in its `uiFlags`,
////   4148 has none, and no row has the id 99999999. `combatant.refused_as_target`
////   is the server's reading of that bit and has its own tests.
//// The units and bodies are planted. No recording holds a unit whose row has
//// 0x4000 and a send at it, so the flagged rows are planted only.

import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/server_message.{type ServerMessage}
import genesis_prime/data/message/static_unit_type
import genesis_prime/data/message/unit_create_bind_point.{UnitCreateBindPoint}
import genesis_prime/data/message/unit_create_creature.{UnitCreateCreature}
import genesis_prime/data/message/unit_create_door.{UnitCreateDoor}
import genesis_prime/data/message/unit_create_ghost.{UnitCreateGhost}
import genesis_prime/data/message/unit_create_mailbox.{UnitCreateMailbox}
import genesis_prime/data/message/unit_create_player.{UnitCreatePlayer}
import genesis_prime/data/message/unit_create_portal.{UnitCreatePortal}
import genesis_prime/data/message/unit_create_static.{UnitCreateStatic}
import genesis_prime/data/message/unit_create_tail.{type UnitCreateTail}
import genesis_prime/data/message/unit_destroyed.{UnitDestroyed}
import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/id
import genesis_prime/platform/recording/wire_recording.{Accepted, Client, Read}
import genesis_prime/platform/socket/cipher
import genesis_prime/platform/socket/encrypted_frame
import genesis_prime/shared/unit/unit_fields
import gleam/dict
import gleam/list
import gleam/string
import support/fixture_tables
import support/recording_support
import tools/coverage/engine
import tools/coverage_support
import tools/owned_test
import tools/recorded_message.{
  type Opened, ClientToServer, Opened, ServerSent, ServerToClient,
  WithoutDecoder,
}
import tools/target_join.{
  type Class, Clear, Flagged, Malformed, NoCreate, NoCreatureId, NoRow,
  NotFlagged,
}
import tools/wire_replay_support as support
import unitest

/// The creature ids of the fixture's rows: one the client refuses as a target
/// (0x4000 in its `uiFlags`), one it takes, and one with no row.
const flagged = 4064

const not_flagged = 4148

const no_row = 99_999_999

/// The fixture's Creature2 row of an id, `Error(Nil)` for an id with no row.
fn row(creature_id: Int) -> Result(Creature2, Nil) {
  creature2.get(
    tables: fixture_tables.shared(),
    id: id.Creature2Id(creature_id),
  )
}

fn tail() -> UnitCreateTail {
  unit_fields.tail(
    stats: [],
    movement_commands: [],
    properties: [],
    item_visuals: [],
    faction_id: 0,
    base_faction_id: 0,
    world_object_id: 0,
    world_socket_id: 0,
    display_info_id: 0,
    outfit_info_id: 0,
    server_time_estimate_start: 0,
  )
}

/// A message the server sent, as the recording reads it.
fn served(message: ServerMessage) -> Opened {
  Opened(
    line: 1,
    direction: ServerToClient,
    carried: recorded_message.Wrapped,
    depth: 1,
    message_id: 0x0262,
    body: <<>>,
    reading: ServerSent(message:),
  )
}

/// A message of the client with a body no decoder reads, as 0x0185 is.
fn sent(id: Int, body: BitArray) -> Opened {
  Opened(
    line: 2,
    direction: ClientToServer,
    carried: recorded_message.Wrapped,
    depth: 2,
    message_id: id,
    body:,
    reading: WithoutDecoder,
  )
}

/// A target message at the unit.
fn target(unit_id: Int) -> Opened {
  sent(0x0185, <<unit_id:32-little>>)
}

fn creature(unit_id: Int, creature_id: Int) -> Opened {
  served(
    server_message.UnitCreateCreature(UnitCreateCreature(
      unit_id:,
      creature_id:,
      checklist_index: 0,
      tail: tail(),
    )),
  )
}

fn static(unit_id: Int, creature_id: Int) -> Opened {
  served(
    server_message.UnitCreateStatic(UnitCreateStatic(
      unit_id:,
      unit_type: static_unit_type.Simple,
      creature_id:,
      checklist_index: 0,
      tail: tail(),
    )),
  )
}

fn door(unit_id: Int, creature_id: Int) -> Opened {
  served(
    server_message.UnitCreateDoor(UnitCreateDoor(
      unit_id:,
      creature_id:,
      tail: tail(),
    )),
  )
}

fn mailbox(unit_id: Int, creature_id: Int) -> Opened {
  served(
    server_message.UnitCreateMailbox(UnitCreateMailbox(
      unit_id:,
      creature_id:,
      tail: tail(),
    )),
  )
}

fn bind_point(unit_id: Int, creature_id: Int) -> Opened {
  served(
    server_message.UnitCreateBindPoint(UnitCreateBindPoint(
      unit_id:,
      creature_id:,
      tail: tail(),
    )),
  )
}

fn portal(unit_id: Int, creature_id: Int) -> Opened {
  served(
    server_message.UnitCreatePortal(UnitCreatePortal(
      unit_id:,
      creature_id:,
      time_left: 0,
      tail: tail(),
    )),
  )
}

fn player(unit_id: Int) -> Opened {
  served(
    server_message.UnitCreatePlayer(UnitCreatePlayer(
      unit_id:,
      character_id: 1,
      realm_id: 1,
      name: "a",
      race_id: 1,
      class_id: 1,
      gender: 0,
      group_id: 0,
      owned_unit_ids: [],
      guild_name: "",
      guild_type: 0,
      guild_ids: [],
      bone_values: [],
      pvp_flags: 0,
      premium_tier: 0,
      title_id: 0,
      tail: tail(),
    )),
  )
}

fn ghost(unit_id: Int) -> Opened {
  served(
    server_message.UnitCreateGhost(UnitCreateGhost(
      unit_id:,
      character_id: 1,
      realm_id: 1,
      name: "a",
      race_id: 1,
      class_id: 1,
      gender: 0,
      group_id: 0,
      guild_name: "",
      guild_type: 0,
      guild_ids: [],
      bone_values: [],
      title_id: 0,
      tail: tail(),
    )),
  )
}

fn destroyed(unit_id: Int) -> Opened {
  served(
    server_message.UnitDestroyed(UnitDestroyed(
      unit_id:,
      chest_world_object_delay: 0,
    )),
  )
}

/// One row of the table: what it shows, the connections' messages and how many
/// target messages of each class there are across them.
type Row {
  Row(
    shows: String,
    connections: List(List(Opened)),
    counted: List(#(Class, Int)),
  )
}

pub fn join_class_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    Row(
      shows: "a body of 0 is a clear, with or without a unit, and a message that is no target is no send",
      connections: [
        [
          sent(0x0036, <<3, 0, 0, 0>>),
          target(0),
          creature(7, not_flagged),
          target(0),
        ],
      ],
      counted: [#(Clear, 2)],
    ),
    Row(
      shows: "a creature whose row lacks bit 0x4000 is not flagged",
      connections: [[creature(7, not_flagged), target(7)]],
      counted: [#(NotFlagged, 1)],
    ),
    Row(
      shows: "a creature whose row has bit 0x4000 is flagged",
      connections: [[creature(7, flagged), target(7)]],
      counted: [#(Flagged, 1)],
    ),
    Row(
      shows: "a static, a door, a mailbox, a portal and a bind point are each joined by their creature id",
      connections: [
        [
          static(1, not_flagged),
          door(2, flagged),
          mailbox(3, not_flagged),
          portal(4, flagged),
          bind_point(5, not_flagged),
          target(1),
          target(2),
          target(3),
          target(4),
          target(5),
        ],
      ],
      counted: [#(NotFlagged, 3), #(Flagged, 2)],
    ),
    Row(
      shows: "a player and a ghost carry no creature id",
      connections: [[player(1), ghost(2), target(1), target(2)]],
      counted: [#(NoCreatureId, 2)],
    ),
    Row(
      shows: "the latest create of a unit id is the one a target is joined to",
      connections: [
        [
          creature(10, flagged),
          target(10),
          creature(10, not_flagged),
          target(10),
          player(10),
          target(10),
        ],
      ],
      counted: [#(Flagged, 1), #(NotFlagged, 1), #(NoCreatureId, 1)],
    ),
    Row(
      shows: "a destroyed unit has no create",
      connections: [[creature(10, flagged), destroyed(10), target(10)]],
      counted: [#(NoCreate, 1)],
    ),
    Row(
      shows: "a create of another unit, as a world entry sends the player's, leaves a unit as it is",
      connections: [[creature(10, flagged), player(11), target(10)]],
      counted: [#(Flagged, 1)],
    ),
    Row(
      shows: "a unit id never created has no create, and a destroy of another unit leaves a unit as it is",
      connections: [
        [creature(10, flagged), destroyed(11), target(12), target(10)],
      ],
      counted: [#(NoCreate, 1), #(Flagged, 1)],
    ),
    Row(
      shows: "a creature id with no row has no row",
      connections: [[creature(10, no_row), target(10)]],
      counted: [#(NoRow, 1)],
    ),
    Row(
      shows: "a body that is not 4 bytes is malformed",
      connections: [
        [
          creature(10, not_flagged),
          sent(0x0185, <<10, 0, 0>>),
          sent(0x0185, <<10, 0, 0, 0, 0>>),
          sent(0x0185, <<>>),
        ],
      ],
      counted: [#(Malformed, 3)],
    ),
    Row(
      shows: "two connections join independently: a unit id created on one is not created on the other",
      connections: [
        [creature(10, flagged), target(10)],
        [creature(10, not_flagged), target(10)],
        [target(10)],
      ],
      counted: [#(Flagged, 1), #(NotFlagged, 1), #(NoCreate, 1)],
    ),
  ]
  list.each(rows, fn(example) {
    assert target_join.join(example.connections, row:).sends
      == dict.from_list(example.counted)
      as example.shows
  })
}

/// A folder holding one game connection that was told of a flagged creature as
/// unit 100 and sent a target at unit 100 and then a clear.
fn planted_folder(folder: String) -> Nil {
  let base = cipher.base()
  let assert Ok(body) =
    unit_create_creature.encode(UnitCreateCreature(
      unit_id: 100,
      creature_id: flagged,
      checklist_index: 0,
      tail: tail(),
    ))
    as "the create encodes"
  support.write(
    folder:,
    connections: [
      support.Planted(
        rule: game_connection.rule_name,
        seed: support.seed(1),
        ordinal: 1,
      ),
    ],
    steps: [
      support.In(0, support.now_at(1), Accepted),
      support.Out(
        0,
        support.wrapped(
          encrypted_frame.GameWrapper,
          id: 0x0262,
          body:,
          cipher: base,
        ),
      ),
      support.In(
        0,
        support.now_at(2),
        Read(support.sent(id: 0x0185, body: <<100:32-little>>)),
      ),
      support.In(
        0,
        support.now_at(3),
        Read(support.sent(id: 0x0185, body: <<0:32-little>>)),
      ),
      support.Closed(0, Client),
    ],
  )
}

/// A folder holding one game connection that sent a message other than 0x0185.
fn untargeted_folder(folder: String) -> Nil {
  support.write(
    folder:,
    connections: [
      support.Planted(
        rule: game_connection.rule_name,
        seed: support.seed(1),
        ordinal: 1,
      ),
    ],
    steps: [
      support.In(0, support.now_at(1), Accepted),
      support.In(
        0,
        support.now_at(2),
        Read(support.sent(id: 0x0FFF, body: <<>>)),
      ),
      support.Closed(0, Client),
    ],
  )
}

pub fn target_counts_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  planted_folder(folder)
  let outcome = target_join.run([folder], row:)
  assert outcome.lines
    == [
      folder <> "  total  messages: 2",
      folder <> "  clear  messages: 1",
      folder <> "  flagged  messages: 1",
      folder <> "  flagged units created  units: 1",
    ]
    as "the total and the two counts, one flagged send and one clear, then the one flagged creature created, each with its unit and its folder"
  assert outcome.status == 1
    as "a send at a unit whose row has 0x4000 ends with 1"
}

pub fn flagged_units_created_test() -> Nil {
  use <- owned_test.run(5000)
  let joined =
    target_join.join(
      [
        [
          creature(1, flagged),
          creature(2, not_flagged),
          creature(3, flagged),
          creature(4, no_row),
          player(5),
          static(6, flagged),
        ],
        [creature(1, flagged)],
      ],
      row:,
    )
  assert joined.flagged_units == 3
    as "the creature creates of a flagged row, over both connections: not a not flagged one, one with no row, a player, or a static"
  assert joined.sends == dict.new() as "and no target message is counted"
}

pub fn target_exit_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  planted_folder(folder)
  let unflagged = fn(_creature_id) { row(not_flagged) }
  assert target_join.run([folder], row: unflagged).status == 0
    as "a send at no flagged unit ends with 0"
  assert target_join.run([], row: unflagged).status == 2
    as "no folder ends with 2"
  use empty <- recording_support.in_folder
  let none = target_join.run([empty], row: unflagged)
  assert none.status == 3 as "a folder with no recording read ends with 3"
  assert none.lines
    == [
      empty <> "  total  messages: 0",
      empty <> "  flagged units created  units: 0",
    ]
    as "and prints its total of 0"
  use untargeted <- recording_support.in_folder
  untargeted_folder(untargeted)
  let read = target_join.run([untargeted], row: unflagged)
  assert read.status == 3
    as "a folder with a recording read and no 0x0185 message ends with 3"
  assert read.lines
    == [
      untargeted <> "  total  messages: 0",
      untargeted <> "  flagged units created  units: 0",
    ]
    as "and prints its total of 0"
}

pub fn target_gap_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["coverage"])
  let routing = coverage_support.engine_named("Client message routing")
  let assert [gap] =
    list.filter(routing.missing, fn(gap) { gap.type_number == 0x0185 })
    as "the routing engine lists 0x0185 as a message the server does not handle"
  assert gap.fact_key == "opcode.0x185"
  assert !list.contains(engine.handled_client_message_ids(), 0x0185)
    as "no rule names 0x0185"
  assert string.contains(gap.reason, "No rule reads client message 0x0185")
    && string.contains(gap.reason, "logged as unhandled")
    as "the gap says no rule reads the message and it is logged as unhandled"
  assert string.contains(gap.reason, "uiFlags 0x4000")
    && string.contains(gap.reason, "stealth level above 1")
    && string.contains(gap.reason, "the server refuses neither")
    as "the gap names both refusals of the client and says the server makes neither"
  assert !string.contains(gap.reason, "#") as "the gap names no issue"
}
