//// The messages of the player moving that the client sends in the world:
//// 0x637 with its list of movement commands, and 0x63A, 0xD5, 0x63B, 0xFB and
//// 0xFC. Expected values come from these places.
//// - The fact file's `vector.opcode.0x637.body`: the bytes the client's own
////   writer gives for clock 0x1234 and three commands (a time of 0x1335, a
////   position (1.0, 2.0, -3.0) with its bit set, a kind 8 of the half floats
////   1.0, 0.0 and -1.0 with its bit set), run by the emulator.
//// - The fact `0x140c1f070`: the layout of each command kind 0 to 29 in wire
////   order, which every kind's bytes below are packed by with the packer in
////   this file, written for the test and no part of the codec, so a field read
////   at the wrong width or in the wrong place shows. A kind of 30 or more fails
////   the client's reader (`0x1400af930`), and so does a count that promises
////   more commands than the bytes hold (`0x1400b06f0`).
//// - The facts `opcode.0x63a`, `opcode.0xd5`, `opcode.0x63b`, `opcode.0xfb` and
////   `opcode.0xfc`: the widths of each message's values in wire order.
//// - The IEEE 754 binary32 and binary16 patterns: 1.0 is 0x3F800000 and 0x3C00,
////   2.0 is 0x40000000, -3.0 is 0xC0400000, -1.0 is 0xBC00, and an exponent of
////   all ones with a zero fraction is infinity, 0x7C00 in 16 bits.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/client_message
import genesis_prime/data/message/dash.{Dash}
import genesis_prime/data/message/dash_press.{DashPress}
import genesis_prime/data/message/fell_below_floor.{FellBelowFloor}
import genesis_prime/data/message/half_float.{Finite, Infinite}
import genesis_prime/data/message/impact_severity.{ImpactSeverity}
import genesis_prime/data/message/move_speed_setting.{MoveSpeedSetting}
import genesis_prime/data/message/movement_command.{
  type MovementCommand, FacePoint, FaceUnit, Kind10, Kind12, Kind13, Kind15,
  Kind16, Kind17, Kind20, Kind21, Kind22, Kind23, Kind25, Kind26, Kind28, Kind29,
  Kind3, Kind4, Kind5, Kind6, Kind7, Kind9, Mode, MoveAsked, Platform, Position,
  Rotation, StateFlags, Time, Velocity,
}
import genesis_prime/data/message/movement_face_point.{MovementFacePoint}
import genesis_prime/data/message/movement_face_unit.{MovementFaceUnit}
import genesis_prime/data/message/movement_float_vector.{MovementFloatVector}
import genesis_prime/data/message/movement_half_vector.{MovementHalfVector}
import genesis_prime/data/message/movement_kind_10.{MovementKind10}
import genesis_prime/data/message/movement_kind_12.{MovementKind12}
import genesis_prime/data/message/movement_kind_13.{MovementKind13}
import genesis_prime/data/message/movement_kind_15.{MovementKind15}
import genesis_prime/data/message/movement_kind_16.{MovementKind16}
import genesis_prime/data/message/movement_kind_17.{MovementKind17}
import genesis_prime/data/message/movement_kind_20.{MovementKind20}
import genesis_prime/data/message/movement_kind_21.{MovementKind21}
import genesis_prime/data/message/movement_kind_22.{MovementKind22}
import genesis_prime/data/message/movement_kind_23.{MovementKind23}
import genesis_prime/data/message/movement_kind_25.{MovementKind25}
import genesis_prime/data/message/movement_kind_26.{MovementKind26}
import genesis_prime/data/message/movement_kind_28.{MovementKind28}
import genesis_prime/data/message/movement_kind_29.{MovementKind29}
import genesis_prime/data/message/movement_kind_3.{MovementKind3}
import genesis_prime/data/message/movement_kind_4.{MovementKind4}
import genesis_prime/data/message/movement_kind_5.{MovementKind5}
import genesis_prime/data/message/movement_kind_6.{MovementKind6}
import genesis_prime/data/message/movement_kind_7.{MovementKind7}
import genesis_prime/data/message/movement_kind_9.{MovementKind9}
import genesis_prime/data/message/movement_mode.{MovementMode}
import genesis_prime/data/message/movement_move_asked.{MovementMoveAsked}
import genesis_prime/data/message/movement_platform.{MovementPlatform}
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/movement_state_flags.{MovementStateFlags}
import genesis_prime/data/message/movement_time.{MovementTime}
import genesis_prime/data/message/movement_velocity.{MovementVelocity}
import genesis_prime/data/message/player_movement.{PlayerMovement}
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/sprint.{Sprint}
import genesis_prime/data/message/start_movement
import genesis_prime/data/message/unit_movement.{UnitMovement}
import genesis_prime/data/message/unit_position_command.{UnitPositionCommand}
import genesis_prime/data/message/world_entry_options.{WorldEntryOptions}
import genesis_prime/data/message/world_zone_changed.{WorldZoneChanged}
import gleam/int
import gleam/list
import gleam/result
import support/message_support
import tools/owned_test

// ---- the packer: the bits of a body, value by value, written for the test ----

/// A value and the number of bits it takes.
type Bits =
  #(Int, Int)

fn u32(value: Int) -> Bits {
  #(32, value)
}

fn bit(value: Int) -> Bits {
  #(1, value)
}

fn half(value: Int) -> Bits {
  #(16, value)
}

/// The body of a 0x637 holding `commands`, each its kind (5 bits) and data.
fn movement_body(commands: List(#(Int, List(Bits)))) -> BitArray {
  message_support.packed([
    u32(0x1234),
    u32(list.length(commands)),
    ..list.flat_map(commands, fn(command) { [#(5, command.0), ..command.1] })
  ])
}

// ---- test 2: the vector the client's writer gives ----

pub fn the_clients_0x637_vector_is_a_clock_and_three_commands_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_vector(
    name: "vector.opcode.0x637.body",
    body: message_support.hex(
      "3412000003000000a066020040000000fe000000000100000147003c000000bc01",
    ),
    value: PlayerMovement(client_clock: 0x1234, commands: [
      Time(MovementTime(time: 0x1335)),
      Position(UnitPositionCommand(
        x: 0x3F800000,
        y: 0x40000000,
        z: 0xC0400000,
        blends: 1,
      )),
      Velocity(MovementVelocity(x: 0x3C00, y: 0, z: 0xBC00, blends: 1)),
    ]),
    encode: player_movement.encode,
    decode: player_movement.decode,
  )
}

// ---- test 3: every kind by its layout ----

/// A kind's data in wire order after its 5 bits, and the command it reads as.
type Kind {
  Kind(kind: Int, data: List(Bits), command: MovementCommand)
}

fn float_vectors() -> List(movement_float_vector.MovementFloatVector) {
  [
    MovementFloatVector(x: 0x3F800001, y: 0x40000002, z: 3),
    MovementFloatVector(x: 4, y: 0xC0400005, z: 6),
  ]
}

fn float_vector_data() -> List(Bits) {
  [u32(0x3F800001), u32(0x40000002), u32(3), u32(4), u32(0xC0400005), u32(6)]
}

fn half_vectors() -> List(movement_half_vector.MovementHalfVector) {
  [
    MovementHalfVector(x: 0x3C00, y: 0xBC00, z: 0x7C00),
    MovementHalfVector(x: 4, y: 5, z: 0xFFFF),
  ]
}

fn half_vector_data() -> List(Bits) {
  [half(0x3C00), half(0xBC00), half(0x7C00), half(4), half(5), half(0xFFFF)]
}

/// Each kind 0 to 29 with data that gives every field its own value, laid out
/// as the fact `0x140c1f070` lists it.
fn kinds() -> List(Kind) {
  [
    Kind(0, [u32(0x1335)], Time(MovementTime(time: 0x1335))),
    Kind(1, [u32(0x01020304)], Platform(MovementPlatform(unit_id: 0x01020304))),
    Kind(
      2,
      [u32(0x3F800000), u32(0x40000000), u32(0xC0400000), bit(1)],
      Position(UnitPositionCommand(
        x: 0x3F800000,
        y: 0x40000000,
        z: 0xC0400000,
        blends: 1,
      )),
    ),
    Kind(
      3,
      list.flatten([
        [#(10, 2), u32(11), u32(12)],
        float_vector_data(),
        [#(2, 3), u32(31), bit(1)],
      ]),
      Kind3(MovementKind3(
        times: [11, 12],
        points: float_vectors(),
        path_type: 3,
        time_offset: 31,
        blends: 1,
      )),
    ),
    Kind(
      4,
      list.flatten([
        [#(10, 2)],
        float_vector_data(),
        [#(16, 0x4900), #(2, 1), #(4, 9), u32(77), bit(1)],
      ]),
      Kind4(MovementKind4(
        points: float_vectors(),
        speed: 0x4900,
        path_type: 1,
        mode: 9,
        time_offset: 77,
        blends: 1,
      )),
    ),
    Kind(
      5,
      [
        u32(1),
        u32(0x3F800002),
        u32(0x3F800003),
        half(4),
        half(5),
        half(6),
        #(4, 7),
        u32(8),
        bit(1),
        bit(0),
        bit(1),
      ],
      Kind5(MovementKind5(
        spline_id: 1,
        speed: 0x3F800002,
        start_position: 0x3F800003,
        offset_x: 4,
        offset_y: 5,
        offset_z: 6,
        mode: 7,
        time_offset: 8,
        blends: 1,
        unread_11: 0,
        unread_12: 1,
      )),
    ),
    Kind(
      6,
      [
        #(10, 2),
        u32(21),
        u32(22),
        #(16, 23),
        u32(0x3F800024),
        u32(0x3F800025),
        u32(0x3F800026),
        half(27),
        half(28),
        half(29),
        #(4, 5),
        u32(31),
        u32(32),
        bit(1),
        bit(0),
      ],
      Kind6(MovementKind6(
        spline_ids: [21, 22],
        speed: 23,
        start_position: 0x3F800024,
        takeoff_height: 0x3F800025,
        landing_height: 0x3F800026,
        offset_x: 27,
        offset_y: 28,
        offset_z: 29,
        mode: 5,
        time_offset: 31,
        chain_flags: 32,
        blends: 1,
        unread_14: 0,
      )),
    ),
    Kind(
      7,
      [
        u32(0x3F800001),
        u32(0x3F800002),
        u32(0x3F800003),
        u32(0x3F800004),
        u32(0x3F800005),
        u32(0x3F800006),
        u32(7),
        u32(0x3F800008),
        u32(9),
        bit(1),
      ],
      Kind7(MovementKind7(
        end_x: 0x3F800001,
        end_y: 0x3F800002,
        end_z: 0x3F800003,
        start_x: 0x3F800004,
        start_y: 0x3F800005,
        start_z: 0x3F800006,
        flight_time_ms: 7,
        gravity: 0x3F800008,
        time_offset: 9,
        blends: 1,
      )),
    ),
    Kind(
      8,
      [half(0x3C00), half(0), half(0xBC00), bit(1)],
      Velocity(MovementVelocity(x: 0x3C00, y: 0, z: 0xBC00, blends: 1)),
    ),
    Kind(
      9,
      list.flatten([
        [#(10, 2), u32(41), u32(42)],
        half_vector_data(),
        [#(2, 2), u32(43), bit(1)],
      ]),
      Kind9(MovementKind9(
        times: [41, 42],
        velocities: half_vectors(),
        path_type: 2,
        time_offset: 43,
        blends: 1,
      )),
    ),
    Kind(10, [bit(1)], Kind10(MovementKind10(blends: 1))),
    Kind(
      11,
      [half(0x3C00), half(0xBC00), half(0x7C00), bit(0)],
      MoveAsked(MovementMoveAsked(x: 0x3C00, y: 0xBC00, z: 0x7C00, blends: 0)),
    ),
    Kind(
      12,
      list.flatten([
        [#(10, 2), u32(51), u32(52)],
        half_vector_data(),
        [#(2, 1), u32(53), bit(0)],
      ]),
      Kind12(MovementKind12(
        times: [51, 52],
        moves_asked: half_vectors(),
        path_type: 1,
        time_offset: 53,
        blends: 0,
      )),
    ),
    Kind(13, [bit(0)], Kind13(MovementKind13(blends: 0))),
    Kind(
      14,
      [u32(0x3F800001), u32(0xBF800002), u32(0), bit(1)],
      Rotation(MovementRotation(
        yaw: 0x3F800001,
        pitch: 0xBF800002,
        roll: 0,
        blends: 1,
      )),
    ),
    Kind(
      15,
      list.flatten([
        [#(10, 2), u32(61), u32(62)],
        float_vector_data(),
        [#(2, 0), u32(63), bit(1)],
      ]),
      Kind15(MovementKind15(
        times: [61, 62],
        rotations: float_vectors(),
        path_type: 0,
        time_offset: 63,
        blends: 1,
      )),
    ),
    Kind(
      16,
      [u32(1), #(16, 2), u32(0x3F800003), #(4, 4), u32(5), bit(1), bit(0)],
      Kind16(MovementKind16(
        spline_id: 1,
        speed: 2,
        start_position: 0x3F800003,
        mode: 4,
        time_offset: 5,
        blends: 1,
        unread_8: 0,
      )),
    ),
    Kind(
      17,
      [
        #(10, 2),
        u32(71),
        u32(72),
        #(16, 73),
        u32(0x3F800074),
        u32(0x3F800075),
        u32(0x3F800076),
        #(4, 6),
        u32(77),
        u32(78),
        bit(1),
      ],
      Kind17(MovementKind17(
        spline_ids: [71, 72],
        speed: 73,
        start_position: 0x3F800074,
        takeoff_height: 0x3F800075,
        landing_height: 0x3F800076,
        mode: 6,
        time_offset: 77,
        chain_flags: 78,
        blends: 1,
      )),
    ),
    Kind(
      18,
      [u32(0xFFFFFFFF), bit(1)],
      FaceUnit(MovementFaceUnit(unit_id: 0xFFFFFFFF, blends: 1)),
    ),
    Kind(
      19,
      [u32(0x3F800001), u32(0x3F800002), u32(0x3F800003), bit(1)],
      FacePoint(MovementFacePoint(
        x: 0x3F800001,
        y: 0x3F800002,
        z: 0x3F800003,
        blends: 1,
      )),
    ),
    Kind(
      20,
      [
        u32(0x3F800001),
        u32(0x3F800002),
        u32(0x3F800003),
        u32(4),
        #(16, 5),
        u32(6),
        bit(1),
      ],
      Kind20(MovementKind20(
        yaw: 0x3F800001,
        pitch: 0x3F800002,
        roll: 0x3F800003,
        duration_ms: 4,
        turn_rate: 5,
        time_offset: 6,
        blends: 1,
      )),
    ),
    Kind(21, [bit(1)], Kind21(MovementKind21(blends: 1))),
    Kind(
      22,
      [#(16, 0x1234), bit(1)],
      Kind22(MovementKind22(scale: 0x1234, blends: 1)),
    ),
    Kind(
      23,
      [
        #(8, 2),
        u32(81),
        u32(82),
        #(16, 83),
        #(16, 84),
        #(2, 3),
        u32(85),
        bit(1),
      ],
      Kind23(MovementKind23(
        times: [81, 82],
        scales: [83, 84],
        path_type: 3,
        time_offset: 85,
        blends: 1,
      )),
    ),
    Kind(24, [u32(0x3FFFF)], StateFlags(MovementStateFlags(flags: 0x3FFFF))),
    Kind(
      25,
      [#(8, 2), u32(91), u32(92), u32(93), u32(94), u32(95)],
      Kind25(MovementKind25(
        times: [91, 92],
        state_flags: [93, 94],
        time_offset: 95,
      )),
    ),
    Kind(26, [bit(0)], Kind26(MovementKind26(blends: 0))),
    Kind(27, [u32(3)], Mode(MovementMode(mode: 3))),
    Kind(
      28,
      [#(8, 1), u32(101), u32(102), u32(103)],
      Kind28(MovementKind28(times: [101], modes: [102], time_offset: 103)),
    ),
    Kind(29, [bit(1)], Kind29(MovementKind29(unread_2: 1))),
  ]
}

pub fn each_command_kind_0_to_29_is_read_by_its_layout_test() -> Nil {
  use <- owned_test.run(10_000)
  assert list.map(kinds(), fn(kind) { kind.kind })
    == int.range(from: 29, to: -1, with: [], run: fn(numbers, number) {
      [number, ..numbers]
    })
    as "0x140c1f070: the table holds a reader for each kind 0 to 29, and the test has a case for each"
  list.each(kinds(), fn(kind) {
    message_support.assert_codec(
      name: "kind " <> int.to_string(kind.kind) <> " by 0x140c1f070",
      body: movement_body([#(kind.kind, kind.data)]),
      value: PlayerMovement(client_clock: 0x1234, commands: [kind.command]),
      encode: player_movement.encode,
      decode: player_movement.decode,
    )
  })
}

pub fn all_thirty_kinds_in_one_message_are_read_each_after_the_one_before_test() -> Nil {
  use <- owned_test.run(10_000)
  let body =
    movement_body(list.map(kinds(), fn(kind) { #(kind.kind, kind.data) }))
  message_support.assert_codec(
    name: "the 30 kinds, one after the other, so each starts at another bit of a byte",
    body:,
    value: PlayerMovement(
      client_clock: 0x1234,
      commands: list.map(kinds(), fn(kind) { kind.command }),
    ),
    encode: player_movement.encode,
    decode: player_movement.decode,
  )
}

pub fn a_kind_of_30_or_31_is_refused_and_named_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([30, 31], fn(kind) {
    assert player_movement.decode(movement_body([#(kind, [u32(0)])]))
      == Error(bit_stream.UnexpectedValue(
        field: "movement_command",
        value: kind,
      ))
      as "0x1400af930: the client's reader fails a kind above 29, and the writer 0x1400af840 refuses it too"
  })
  assert player_movement.decode(
      movement_body([#(0, [u32(1)]), #(31, [u32(0)]), #(0, [u32(2)])]),
    )
    == Error(bit_stream.UnexpectedValue(field: "movement_command", value: 31))
    as "a kind of 31 after a good command refuses the whole message"
}

pub fn a_count_beyond_the_commands_the_body_holds_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let two = [#(0, [u32(1)]), #(0, [u32(2)])]
  let body = movement_body(two)
  assert player_movement.decode(set_count(body, 3))
    == Error(bit_stream.EndOfData)
    as "0x1400b06f0: the reader takes the count's commands one by one, so a third that the bytes do not hold fails the read"
  assert player_movement.decode(set_count(body, 0xFFFFFFFF))
    == Error(bit_stream.EndOfData)
    as "a count of billions fails where the bytes end"
  assert player_movement.decode(set_count(movement_body([]), 1))
    == Error(bit_stream.EndOfData)
    as "a count of 1 with no command"
}

/// The body with its 32-bit count (the second 32 bits) set to `count`.
fn set_count(body: BitArray, count: Int) -> BitArray {
  message_support.set_bits(body:, at: 32, width: 32, to: count)
}

// ---- test 4: kinds 8 and 11 are half floats ----

pub fn kind_18_and_kind_19_round_trip_with_their_named_fields_test() -> Nil {
  use <- owned_test.run(5000)
  // Kind 18 is the unit id in 32 bits then the blend bit, kind 19 three 32-bit floats then
  // the blend bit: the layouts of the client's reader (0x14007c340, 0x1400ad350) in the
  // table 0x140c1f070, whose fields 0x140715730 and 0x1407157f0 name.
  let one = 0x3F800000
  let body =
    message_support.packed([
      u32(0x0102),
      u32(0x0A0B),
      bit(0),
      bit(0),
      #(5, 2),
      #(5, 18),
      u32(0x01020304),
      bit(1),
      #(5, 19),
      u32(one),
      u32(0x40000000),
      u32(0xC0400000),
      bit(0),
    ])
  message_support.assert_codec(
    name: "0x638 holding kind 18 and kind 19",
    body:,
    value: UnitMovement(
      unit_id: 0x0102,
      server_time: 0x0A0B,
      reset_movement: 0,
      kept: 0,
      commands: [
        relayed_movement.FaceUnit(MovementFaceUnit(
          unit_id: 0x01020304,
          blends: 1,
        )),
        relayed_movement.FacePoint(MovementFacePoint(
          x: one,
          y: 0x40000000,
          z: 0xC0400000,
          blends: 0,
        )),
      ],
    ),
    encode: unit_movement.encode,
    decode: unit_movement.decode,
  )
}

pub fn kinds_10_13_21_and_26_round_trip_in_a_0x638_as_one_blend_bit_each_test() -> Nil {
  use <- owned_test.run(5000)
  // Each of the four defaults is its 5-bit kind then one bit, the blend bit
  // (`0x140c1f070`; `movement_command.kind_13`, `movement_command.kind_21` and
  // `movement_command.defaults_with_kind_4_path` name it), so a 0x638 holding
  // them in the order a creature's path frame sends them is the bits below.
  let body =
    message_support.packed([
      u32(0x0102),
      u32(0x0A0B),
      bit(0),
      bit(1),
      #(5, 4),
      #(5, 10),
      bit(1),
      #(5, 13),
      bit(1),
      #(5, 21),
      bit(1),
      #(5, 26),
      bit(1),
    ])
  message_support.assert_codec(
    name: "0x638 holding kinds 10, 13, 21 and 26",
    body:,
    value: UnitMovement(
      unit_id: 0x0102,
      server_time: 0x0A0B,
      reset_movement: 0,
      kept: 1,
      commands: [
        relayed_movement.VelocityDefault(MovementKind10(blends: 1)),
        relayed_movement.MoveDefault(MovementKind13(blends: 1)),
        relayed_movement.RotationDefault(MovementKind21(blends: 1)),
        relayed_movement.StateDefault(MovementKind26(blends: 1)),
      ],
    ),
    encode: unit_movement.encode,
    decode: unit_movement.decode,
  )
}

pub fn kinds_8_and_11_hold_half_floats_test() -> Nil {
  use <- owned_test.run(5000)
  let body =
    movement_body([
      #(8, [half(0x3C00), half(0xBC00), half(0x7C00), bit(0)]),
      #(11, [half(0x7C00), half(0x3C00), half(0xBC00), bit(1)]),
    ])
  let assert Ok(PlayerMovement(commands: [velocity, move_asked], ..)) =
    player_movement.decode(body)
    as "the two commands decode"
  let assert Velocity(MovementVelocity(x:, y:, z:, ..)) = velocity
    as "kind 8 is the velocity"
  assert result.all([
      half_float.from_bits(x),
      half_float.from_bits(y),
      half_float.from_bits(z),
    ])
    == Ok([Finite(1.0), Finite(-1.0), Infinite(negative: False)])
    as "0x1401c9800: 0x3c00 is 1.0, 0xbc00 is -1.0 and 0x7c00 is infinity"
  let assert MoveAsked(MovementMoveAsked(x:, y:, z:, ..)) = move_asked
    as "kind 11 is the move asked for"
  assert result.all([
      half_float.from_bits(x),
      half_float.from_bits(y),
      half_float.from_bits(z),
    ])
    == Ok([Infinite(negative: False), Finite(1.0), Finite(-1.0)])
    as "kind 11 holds half floats as kind 8 does"
}

// ---- the five small messages ----

pub fn world_zone_changed_is_two_values_of_15_bits_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_codec(
    name: "opcode.0x63a: the old value and the new value, 15 bits each",
    body: message_support.packed([#(15, 0x1234), #(15, 0x7FFF)]),
    value: WorldZoneChanged(
      old_world_zone_id: 0x1234,
      new_world_zone_id: 0x7FFF,
    ),
    encode: world_zone_changed.encode,
    decode: world_zone_changed.decode,
  )
}

pub fn the_world_entry_options_are_values_of_4_1_and_14_bits_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_codec(
    name: "opcode.0xd5: 4, 1 and 14 bits",
    body: message_support.packed([#(4, 0xA), #(1, 1), #(14, 0x2ABC)]),
    value: WorldEntryOptions(
      input_flags: 0xA,
      combat_log_hides_other_players: 1,
      combat_log_hidden_kinds: 0x2ABC,
    ),
    encode: world_entry_options.encode,
    decode: world_entry_options.decode,
  )
}

pub fn the_move_speed_setting_is_one_32_bit_value_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_codec(
    name: "opcode.0x63b: one 32-bit value",
    body: message_support.packed([u32(2)]),
    value: MoveSpeedSetting(move_speed: 2),
    encode: move_speed_setting.encode,
    decode: move_speed_setting.decode,
  )
}

pub fn a_dash_message_is_one_3_bit_direction_test() -> Nil {
  use <- owned_test.run(5000)
  assert dash.message_id == 0x015C as "opcode.0x15c: message 0x15c (348)"
  message_support.assert_codec(
    name: "opcode.0x15c: the direction in 3 bits (writer 0x14007edf0, WriteBitsSlow(direction, 3)), here 4, Right",
    body: message_support.packed([#(3, 4)]),
    value: Dash(direction: 4),
    encode: dash.encode,
    decode: dash.decode,
  )
  assert dash.encode(Dash(direction: 8)) |> result.is_error
    as "a direction of 8 does not fit the 3 bits the writer takes"
}

pub fn client_message_0x17e_decodes_one_bit_test() -> Nil {
  use <- owned_test.run(5000)
  assert sprint.message_id == 0x017E as "opcode.0x17e: message 0x17e (382)"
  // No 0x17E frame exists in a recording: the body is the client's writer 0x14007e610, one bit,
  // 1 at the start of a sprint and 0 at its stop.
  list.each([1, 0], fn(start) {
    message_support.assert_codec(
      name: "opcode.0x17e: the one bit (writer 0x14007e610), here "
        <> int.to_string(start),
      body: message_support.packed([#(1, start)]),
      value: Sprint(start:),
      encode: sprint.encode,
      decode: sprint.decode,
    )
    assert client_message.decode(
        message_id: 0x017E,
        body: message_support.packed([#(1, start)]),
      )
      == Ok(client_message.Sprint(message: Sprint(start:)))
      as "the client's frames reach the decoder by the message number"
  })
  assert sprint.encode(Sprint(start: 2)) |> result.is_error
    as "a 2 does not fit the one bit the writer takes"
  assert sprint.decode(<<1, 0>>) |> result.is_error
    as "a whole byte after the bit is refused"
}

pub fn the_dash_press_body_is_the_3_bit_direction_the_live_client_sent_test() -> Nil {
  use <- owned_test.run(5000)
  assert dash_press.message_id == 0x00DE as "opcode.0xde: message 0xde (222)"
  // The first three of the seven bodies of the sitting 2026-11-28-154508, one byte each:
  // 01 Forward, 04 Right, 03 Left (opcode.0xde, writer 0x14007edf0).
  list.each([1, 4, 3], fn(direction) {
    message_support.assert_codec(
      name: "opcode.0xde: the direction in 3 bits (writer 0x14007edf0, WriteBitsSlow(direction, 3)), live byte "
        <> int.to_string(direction),
      body: message_support.packed([#(3, direction)]),
      value: DashPress(direction:),
      encode: dash_press.encode,
      decode: dash_press.decode,
    )
  })
  assert dash_press.encode(DashPress(direction: 8)) |> result.is_error
    as "a direction of 8 does not fit the 3 bits the writer takes"
}

pub fn the_impact_severity_is_one_32_bit_float_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_codec(
    name: "opcode.0xfb: one float of 32 bits, here 2.0",
    body: message_support.packed([u32(0x40000000)]),
    value: ImpactSeverity(impact_severity: 0x40000000),
    encode: impact_severity.encode,
    decode: impact_severity.decode,
  )
}

pub fn falling_below_the_floor_is_a_bit_and_the_camera_position_test() -> Nil {
  use <- owned_test.run(5000)
  message_support.assert_codec(
    name: "opcode.0xfc: the no-ground bit, then three floats of 32 bits: 1.0, 2.0 and -3.0",
    body: message_support.packed([
      bit(1),
      u32(0x3F800000),
      u32(0x40000000),
      u32(0xC0400000),
    ]),
    value: FellBelowFloor(
      no_ground: 1,
      camera_x: 0x3F800000,
      camera_y: 0x40000000,
      camera_z: 0xC0400000,
    ),
    encode: fell_below_floor.encode,
    decode: fell_below_floor.decode,
  )
}

pub fn the_client_message_module_reads_each_by_its_number_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(0x0637, movement_body([#(0, [u32(1)])])),
      #(0x063A, message_support.packed([#(15, 1), #(15, 2)])),
      #(0x00D5, message_support.packed([#(4, 1), #(1, 0), #(14, 3)])),
      #(0x063B, message_support.packed([u32(1)])),
      #(0x00FB, message_support.packed([u32(0)])),
      #(0x00FC, message_support.packed([bit(0), u32(0), u32(0), u32(0)])),
    ],
    fn(entry) {
      let #(id, body) = entry
      let assert Ok(message) = client_message.decode(message_id: id, body:)
        as "the number names a message the client sends"
      assert client_message.message_id(message) == id
        as "the message names its own number"
      assert client_message.encode(message) == Ok(body)
        as "and encodes back to the body"
    },
  )
}

// ---- the server walks a unit along a route: kind 5 in a 0x638 and in a unit's start ----

/// The data of a kind 5 in wire order after its 5 bits (`0x140c1f070`, `movement_command.kind_5.fields`):
/// the spline id, the speed and the start position as 32-bit floats, the three offset half floats,
/// the 4-bit walk mode, the 32-bit time offset and the blend bit and the two unread bits, packed here
/// by the test's own packer, so a field at the wrong width or place shows.
fn kind_5_data(
  spline_id spline_id: Int,
  speed speed: Int,
  offset offset: #(Int, Int, Int),
  mode mode: Int,
  time_offset time_offset: Int,
) -> List(Bits) {
  [
    u32(spline_id),
    u32(speed),
    u32(0),
    half(offset.0),
    half(offset.1),
    half(offset.2),
    #(4, mode),
    u32(time_offset),
    bit(0),
    bit(0),
    bit(0),
  ]
}

/// A 0x638 for unit 0x0102 at server time 0x0A0B holding the commands, each a kind and its data.
fn unit_movement_body(commands: List(#(Int, List(Bits)))) -> BitArray {
  message_support.packed([
    u32(0x0102),
    u32(0x0A0B),
    bit(0),
    bit(1),
    #(5, list.length(commands)),
    ..list.flat_map(commands, fn(command) { [#(5, command.0), ..command.1] })
  ])
}

/// What a 0x638 holding a kind 5 reads and writes back as: the same bytes. The kinds the server writes
/// for a unit that walks a route are a time (kind 0) and the walk (kind 5).
pub fn a_kind_5_in_a_0x638_reads_and_writes_back_the_same_bytes_test() -> Nil {
  use <- owned_test.run(5000)
  // Speed -1.0 (0xBF800000) is the spline's own timing, and is kept as a 32-bit float; the offsets are
  // half floats: 4.0 (0x4400), 0.0 and -2.0 (0xC000).
  let body =
    unit_movement_body([
      #(0, [u32(0x0A0B)]),
      #(
        5,
        kind_5_data(
          spline_id: 14_061,
          speed: 0xBF800000,
          offset: #(0x4400, 0, 0xC000),
          mode: 2,
          time_offset: 123_456,
        ),
      ),
    ])
  let assert Ok(movement) = unit_movement.decode(body)
    as "0x140c1f070: the client's reader takes a kind 5 in a 0x638 (the server may send it)"
  assert movement.commands
    == [
      relayed_movement.Time(MovementTime(time: 0x0A0B)),
      relayed_movement.SplineWalk(MovementKind5(
        spline_id: 14_061,
        speed: 0xBF800000,
        start_position: 0,
        offset_x: 0x4400,
        offset_y: 0,
        offset_z: 0xC000,
        mode: 2,
        time_offset: 123_456,
        blends: 0,
        unread_11: 0,
        unread_12: 0,
      )),
    ]
    as "the commands are a time and the walk, with speed -1.0's bits kept"
  assert unit_movement.encode(movement) == Ok(body)
    as "the record writes back to the bytes it was read from"
}

/// The same record in a unit's start, whose command list is `start_movement`.
pub fn a_kind_5_in_a_units_start_reads_and_writes_back_the_same_bytes_test() -> Nil {
  use <- owned_test.run(5000)
  let body =
    message_support.packed([
      #(5, 5),
      ..kind_5_data(
        spline_id: 7,
        speed: 0x40A00000,
        offset: #(0, 0, 0),
        mode: 8,
        time_offset: 0xFFFF_FFFF,
      )
    ])
  let assert Ok(#(read, reader)) =
    start_movement.read(bit_stream.new_reader(body))
    as "0x140c1f070: the client's reader takes a kind 5 in a unit's command list"
  assert bit_stream.finish_reading(reader) == Ok(Nil)
    as "the record takes every bit of its layout"
  assert read
    == start_movement.SplineWalk(MovementKind5(
      spline_id: 7,
      speed: 0x40A00000,
      start_position: 0,
      offset_x: 0,
      offset_y: 0,
      offset_z: 0,
      mode: 8,
      time_offset: 0xFFFF_FFFF,
      blends: 0,
      unread_11: 0,
      unread_12: 0,
    ))
    as "the unit's start reads it as the spline walk"
  assert start_movement.write(bit_stream.new_writer(), read)
    |> bit_stream.finish
    == Ok(body)
    as "the record writes back to the bytes it was read from"
}

/// Every field of the record at its widest and narrowest, through the 0x638 reader and writer.
pub fn a_kind_5_round_trips_over_its_field_ranges_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #(0, 0, #(0, 0, 0), 0, 0),
      #(0xFFFF_FFFF, 0xFFFFFFFF, #(0xFFFF, 0xFFFF, 0xFFFF), 15, 0xFFFF_FFFF),
      #(1, 0xBF800000, #(0x7BFF, 0xFBFF, 0x0001), 8, 1),
      #(3617, 0x3F800000, #(0x4400, 0, 0xC000), 3, 1000),
    ],
    fn(row) {
      let #(spline_id, speed, offset, mode, time_offset) = row
      let body =
        unit_movement_body([
          #(5, kind_5_data(spline_id:, speed:, offset:, mode:, time_offset:)),
        ])
      let assert Ok(movement) = unit_movement.decode(body)
        as "a kind 5 of any field value is read"
      assert unit_movement.encode(movement) == Ok(body)
        as "and written back to the same bytes"
    },
  )
}
