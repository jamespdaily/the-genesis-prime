//// The target join reads each target message (0x0185) the client sent against
//// the creature the message names. Expected values come from these places.
//// - SetPlayerTarget 0x14055b0e0: the body is the 32-bit unit id of the
////   target and 0 clears it; the function returns before it stores a target or
////   sends 0x0185 for a unit whose word 0x28, the Creature2 row's `uiFlags`,
////   has bit 0x4000 (`opcode.0x185`).
//// - The create layouts of `schema.toml` (0x0262): a creature, static, door,
////   mailbox, bind point and portal unit carry a Creature2 id; a player and a
////   ghost carry none. A destroy (0x0355) removes the unit. A unit id belongs to
////   the connection that was told it.
//// - The recorded bodies: every recorded 0x0185 body is 4 bytes, the unit id
////   in little-endian order.
//// The units, bodies and flags are planted. No recording holds a unit whose row
//// has 0x4000 and a send at it, so the flagged rows are planted only.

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
import genesis_prime/data/message/unit_create_tail.{
  type UnitCreateTail, UnitCreateTail,
}
import genesis_prime/data/message/unit_destroyed.{UnitDestroyed}
import genesis_prime/platform/recording/wire_recording.{Accepted, Client, Read}
import genesis_prime/platform/socket/cipher
import genesis_prime/platform/socket/encrypted_frame
import gleam/list
import gleam/string
import support/recording_support
import tools/coverage/gaps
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

/// The `uiFlags` of the planted Creature2 rows: 1 has none, 2 has 0x4000 only,
/// 3 has every bit but 0x4000, 4 has 0x4000 and every other bit; any other id
/// has no row.
fn flags(creature_id: Int) -> Result(Int, Nil) {
  case creature_id {
    1 -> Ok(0)
    2 -> Ok(0x4000)
    3 -> Ok(0xBFFF)
    4 -> Ok(0xFFFF)
    _ -> Error(Nil)
  }
}

fn tail() -> UnitCreateTail {
  UnitCreateTail(
    create_flags: 0,
    stats: [],
    server_time_estimate_start: 0,
    movement_commands: [],
    properties: [],
    item_visuals: [],
    casts: [],
    cast_id: 0,
    faction_id: 0,
    base_faction_id: 0,
    tagged_by_unit_id: 0,
    tagged_by_group_id: 0,
    unread_14: 0,
    world_object_id: 0,
    world_socket_id: 0,
    cluster_id: 0,
    field_20: 0,
    minimap_marker_id: 0,
    display_info_id: 0,
    outfit_info_id: 0,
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
  Opened(
    ..served(
      server_message.UnitDestroyed(UnitDestroyed(
        unit_id:,
        chest_world_object_delay: 0,
      )),
    ),
    message_id: 0x0355,
  )
}

/// One row of the table: what it shows, the connections' messages and the class
/// of each target message in order across them.
type Row {
  Row(shows: String, connections: List(List(Opened)), classes: List(Class))
}

pub fn join_class_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    Row(
      shows: "a body of 0 is a clear, with or without a unit, and a message that is no target is no send",
      connections: [
        [sent(0x0036, <<3, 0, 0, 0>>), target(0), creature(7, 1), target(0)],
      ],
      classes: [Clear, Clear],
    ),
    Row(
      shows: "a creature whose row lacks bit 0x4000 is not flagged, even with every other bit set",
      connections: [[creature(7, 1), creature(8, 3), target(7), target(8)]],
      classes: [NotFlagged, NotFlagged],
    ),
    Row(
      shows: "a creature whose row has bit 0x4000 is flagged, alone or with every other bit",
      connections: [[creature(7, 2), creature(8, 4), target(7), target(8)]],
      classes: [Flagged, Flagged],
    ),
    Row(
      shows: "a static, a door, a mailbox, a portal and a bind point are each joined by their creature id",
      connections: [
        [
          static(1, 1),
          door(2, 2),
          mailbox(3, 1),
          portal(4, 2),
          bind_point(5, 1),
          target(1),
          target(2),
          target(3),
          target(4),
          target(5),
        ],
      ],
      classes: [NotFlagged, Flagged, NotFlagged, Flagged, NotFlagged],
    ),
    Row(
      shows: "a player and a ghost carry no creature id",
      connections: [[player(1), ghost(2), target(1), target(2)]],
      classes: [NoCreatureId, NoCreatureId],
    ),
    Row(
      shows: "the latest create of a unit id is the one a target is joined to",
      connections: [
        [
          creature(10, 2),
          target(10),
          creature(10, 1),
          target(10),
          player(10),
          target(10),
        ],
      ],
      classes: [Flagged, NotFlagged, NoCreatureId],
    ),
    Row(
      shows: "a destroyed unit has no create",
      connections: [[creature(10, 2), destroyed(10), target(10)]],
      classes: [NoCreate],
    ),
    Row(
      shows: "a unit id never created has no create, and a destroy of another unit leaves a unit as it is",
      connections: [[creature(10, 2), destroyed(11), target(12), target(10)]],
      classes: [NoCreate, Flagged],
    ),
    Row(
      shows: "a creature id with no row has no row",
      connections: [[creature(10, 99), target(10)]],
      classes: [NoRow],
    ),
    Row(
      shows: "a body that is not 4 bytes is malformed",
      connections: [
        [
          creature(10, 1),
          sent(0x0185, <<10, 0, 0>>),
          sent(0x0185, <<10, 0, 0, 0, 0>>),
          sent(0x0185, <<>>),
        ],
      ],
      classes: [Malformed, Malformed, Malformed],
    ),
    Row(
      shows: "two connections join independently: a unit id created on one is not created on the other",
      connections: [
        [creature(10, 2), target(10)],
        [creature(10, 1), target(10)],
        [target(10)],
      ],
      classes: [Flagged, NotFlagged, NoCreate],
    ),
    Row(
      shows: "another player's create does not reset the table",
      connections: [
        [creature(10, 2), player(20), ghost(21), target(10), target(20)],
      ],
      classes: [Flagged, NoCreatureId],
    ),
  ]
  list.each(rows, fn(row) {
    assert target_join.join(row.connections, flags:) == row.classes as row.shows
  })
}

/// A folder holding one game connection that was told of creature 5 as unit
/// 100 and sent a target at unit 100 and then a clear.
fn planted_folder(folder: String) -> Nil {
  let base = cipher.base()
  let assert Ok(body) =
    unit_create_creature.encode(UnitCreateCreature(
      unit_id: 100,
      creature_id: 5,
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

/// The flags of the planted rows of a run over a folder: creature 5 has 0x4000.
fn planted_flags(creature_id: Int) -> Result(Int, Nil) {
  case creature_id {
    5 -> Ok(0x4000)
    _ -> Error(Nil)
  }
}

pub fn target_counts_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  planted_folder(folder)
  let outcome = target_join.run([folder], flags: planted_flags)
  assert outcome.lines
    == [
      folder <> "  clear  messages: 1",
      folder <> "  flagged  messages: 1",
    ]
    as "one flagged send and one clear are the only two counts, each with its unit and its folder"
}

pub fn target_exit_test() -> Nil {
  use <- owned_test.run(30_000)
  use folder <- recording_support.in_folder
  planted_folder(folder)
  assert target_join.run([folder], flags: planted_flags).status == 1
    as "a send at a unit whose row has 0x4000 ends with 1"
  let unflagged = fn(_creature_id) { Ok(0) }
  assert target_join.run([folder], flags: unflagged).status == 0
    as "no send at a flagged unit ends with 0"
  assert target_join.run([], flags: unflagged).status == 2
    as "no folder ends with 2"
}

pub fn target_gap_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let stated =
    list.filter(gaps.registry(), fn(entry) {
      string.contains(entry.missing, "0x0185")
    })
  let assert [entry] = stated
    as "the registry the coverage measure prints holds one entry on 0x0185"
  assert string.contains(entry.missing, "not stored")
    && string.contains(entry.missing, "unhandled")
    as "the gap says the target is not stored or answered and that the message is logged as unhandled"
  assert !string.contains(entry.missing, "#") as "the gap names no issue"
}
