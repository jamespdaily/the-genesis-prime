//// The five messages of a residence owner's trip home against the client's own readers and
//// writer: the housing basics 0x010E, the residences 0x04DF, the plots of one residence 0x04E1,
//// the housing result 0x0536 and the client's take-me-home request 0x052E. Expected values come
//// from these places.
//// - `opcode.0x10e`, reader 0x14008e610: the residence id in 64 bits, a second 64-bit id, the
////   privacy in 32 bits. 160 bits, 20 bytes.
//// - `opcode.0x4df`, readers 0x14009e3d0 and 0x14009ccc0: a 32-bit count, then per residence the
////   realm in 14 bits, four 64-bit ids (the residence, the neighbourhood, the owner character and
////   the community owner), the type in 14 bits, the tile in 32, the name (a wide text), the
////   HousingPropertyInfo id in 32, eleven 32-bit values, 64 raw bytes (ReadBytesAsBits 0x40) and
////   the remove flag in 1 bit. A residence with an empty name is 14 + 256 + 14 + 32 + 8 + 32 +
////   352 + 512 + 1 = 1221 bits.
//// - `opcode.0x4e1`, readers 0x14009e6a0, 0x14009e5e0 and 0x14009e4a0: the realm in 14 bits, the
////   residence id in 64, a 32-bit count, then per plot the index, the plug item id, the plug
////   facing and the HousingPlotInfo id in 32 bits each, two blocks of 20 raw bytes, the upkeep
////   charges in 32, the upkeep time as a 32-bit float, the build state in 3 bits, the build stage
////   in 32, the build bonus and the build start time as 32-bit floats. A plot is 4 * 32 + 2 * 160
////   + 32 + 32 + 3 + 32 + 32 + 32 = 611 bits.
//// - `opcode.0x536`, reader 0x14009efa0: the realm in 14 bits, a 64-bit id, a wide text, the
////   result in 7 bits (0 to 127).
//// - `opcode.0x52e`: the writer is WriteEmptyBody, so the body has no byte.
//// The three plug messages of the Landscape window, held apart from the five above:
//// - `opcode.0x525`: the realm in 14 bits, the residence id in 64, the list kind in 2. 80 bits.
//// - `opcode.0x508`: a 32-bit count, per entry a 64-bit value and three 32-bit values with the
////   plug item id the first of the three, then the list kind in 2 bits.
//// - `opcode.0x510`: the realm in 14 bits, the residence id in 64, the HousingPlotInfo id, the
////   plug item id, the facing and a value left 0 in 32 bits each, the operation in 3 and five
////   blocks of 20 raw bytes. 14 + 64 + 128 + 3 + 800 = 1009 bits, 127 bytes.
//// None of the five has a vector in the fact file (no `vector.opcode.*` record names one), in the
//// repository, or in the recordings read with the recording dump, so the bytes below are the
//// widths of the client's code in its order (`message_support.packed`). Each message's fields are
//// also placed one at a time at a bit offset written out as a number, the sum of the widths
//// before it, so the order owes nothing to the codec under test. A float is held as its 32 bits,
//// so the values below are IEEE 754 single patterns: 0x3FC00000 is 1.5, 0x42C80000 is 100.0,
//// 0x40490FDB is the nearest single to pi and 0xC0000000 is -2.0.

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/housing_basics.{HousingBasics}
import genesis_prime/data/message/housing_plot.{type HousingPlot, HousingPlot}
import genesis_prime/data/message/housing_plots.{HousingPlots}
import genesis_prime/data/message/housing_plug_update.{HousingPlugUpdate}
import genesis_prime/data/message/housing_residence.{
  type HousingResidence, HousingResidence,
}
import genesis_prime/data/message/housing_residences.{HousingResidences}
import genesis_prime/data/message/housing_result.{HousingResult}
import genesis_prime/data/message/housing_vendor_entry.{HousingVendorEntry}
import genesis_prime/data/message/housing_vendor_list.{HousingVendorList}
import genesis_prime/data/message/housing_vendor_list_request.{
  HousingVendorListRequest,
}
import genesis_prime/data/message/take_me_home_request.{TakeMeHomeRequest}
import genesis_prime/data/message/visit_home_request.{
  type VisitHomeRequest, VisitHomeRequest,
}
import gleam/bit_array
import gleam/int
import gleam/list
import gleam/string
import qcheck
import support/message_support
import support/number_support
import tools/owned_test

const largest_64_bit_value = 18_446_744_073_709_551_615

const largest_32_bit_value = 4_294_967_295

const largest_14_bit_value = 16_383

const largest_7_bit_value = 127

const largest_3_bit_value = 7

/// The width and the value of raw bytes as the client's reader (ReadBytesAsBits) takes them: the
/// bytes one after the other from the current bit, so the first byte is the lowest.
fn raw_bits(bytes bytes: BitArray) -> #(Int, Int) {
  #(bit_array.bit_size(bytes), message_support.little_number(bytes))
}

/// `count` bytes that differ from one another and from those of another `base`, so a block put in
/// the wrong place or the wrong order shows.
fn block(count count: Int, base base: Int) -> BitArray {
  number_support.counting(from: 0, count:)
  |> list.map(fn(index) {
    let byte = int.bitwise_and(base + index * 7, 0xFF)
    <<byte>>
  })
  |> bit_array.concat
}

/// `count` bytes of zero.
fn zero_bytes(count count: Int) -> BitArray {
  <<0:size({ count * 8 })>>
}

/// The bytes of a body of `bits` bits of zero, rounded up to a whole byte.
fn zeros(bits bits: Int) -> BitArray {
  let bytes = { bits + 7 } / 8
  <<0:size({ bytes * 8 })>>
}

// ---- 0x010E: the housing basics ----

pub fn housing_basics_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(60_000)
  // Written out byte by byte: the residence id 0x8000000000000001 (top bit set) is 01 then six
  // zeros then 80, the second id 0x0102030405060708 is 08 07 .. 01 and the privacy 0x0A0B0C0D is
  // 0D 0C 0B 0A.
  message_support.assert_codec(
    name: "0x10e written byte by byte",
    body: <<
      0x01,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
      0x80,
      0x08,
      0x07,
      0x06,
      0x05,
      0x04,
      0x03,
      0x02,
      0x01,
      0x0D,
      0x0C,
      0x0B,
      0x0A,
    >>,
    value: HousingBasics(
      residence_id: 0x8000000000000001,
      field_2: 0x0102030405060708,
      privacy: 0x0A0B0C0D,
    ),
    encode: housing_basics.encode,
    decode: housing_basics.decode,
  )
  // The residence id at 0 and at the top bit alone, each with the other fields at their ends.
  list.each([0, 0x8000000000000000, largest_64_bit_value], fn(residence_id) {
    list.each([0, largest_64_bit_value], fn(field_2) {
      list.each([0, largest_32_bit_value], fn(privacy) {
        message_support.assert_codec(
          name: "0x10e with the residence "
            <> int.to_string(residence_id)
            <> ", the second id "
            <> int.to_string(field_2)
            <> " and the privacy "
            <> int.to_string(privacy),
          body: message_support.packed([
            #(64, residence_id),
            #(64, field_2),
            #(32, privacy),
          ]),
          value: HousingBasics(residence_id:, field_2:, privacy:),
          encode: housing_basics.encode,
          decode: housing_basics.decode,
        )
      })
    })
  })
  // Past the width of a field is an error, never a wrapped value.
  assert housing_basics.encode(HousingBasics(
      residence_id: largest_64_bit_value + 1,
      field_2: 0,
      privacy: 0,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "residence_id",
      bits: 64,
      value: 18_446_744_073_709_551_616,
    ))
    as "a residence id of 65 bits does not fit the client's 64"
  assert housing_basics.encode(HousingBasics(
      residence_id: 0,
      field_2: largest_64_bit_value + 1,
      privacy: 0,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "field_2",
      bits: 64,
      value: 18_446_744_073_709_551_616,
    ))
    as "a second id of 65 bits does not fit the client's 64"
  assert housing_basics.encode(HousingBasics(
      residence_id: 0,
      field_2: 0,
      privacy: largest_32_bit_value + 1,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "privacy",
      bits: 32,
      value: 4_294_967_296,
    ))
    as "a privacy of 33 bits does not fit the client's 32"
  // A byte after the privacy is left unread.
  assert housing_basics.decode(<<0:size(160), 0>>)
    == Error(bit_stream.TrailingBytes(1))
    as "a byte after the body is left unread"
  // Any ids and privacy, their edges drawn now and then.
  use #(residence_id, field_2, privacy) <- qcheck.given(qcheck.tuple3(
    message_support.unsigned_of(64),
    message_support.unsigned_of(64),
    message_support.unsigned_of(32),
  ))
  message_support.assert_codec(
    name: "0x10e over any values",
    body: message_support.packed([
      #(64, residence_id),
      #(64, field_2),
      #(32, privacy),
    ]),
    value: HousingBasics(residence_id:, field_2:, privacy:),
    encode: housing_basics.encode,
    decode: housing_basics.decode,
  )
}

// ---- 0x04DF: the residences ----

/// A residence of which every field differs from the others and from another `base`, so a swap of
/// two fields shows. The ids carry the top bit or other high bits, the name and the remove flag
/// are the caller's.
fn residence_of(
  base base: Int,
  name name: String,
  remove remove: Int,
) -> HousingResidence {
  HousingResidence(
    realm: 100 + base,
    residence_id: 0x8000000000000000 + base,
    field_3: 0x2000000000000000 + base,
    owner_character_id: 0x3000000000000000 + base,
    community_owner_id: 0x4000000000000000 + base,
    residence_type: 5 + base,
    tile: 0x10000000 + base,
    name:,
    property_info_id: 0x20000000 + base,
    residence_info_id: 0x30000000 + base,
    wallpaper_info_id: 0x31000000 + base,
    entryway_decor_info_id: 0x32000000 + base,
    roof_decor_info_id: 0x33000000 + base,
    door_decor_info_id: 0x34000000 + base,
    field_15: 0x35000000 + base,
    field_16: 0x36000000 + base,
    field_17: 0x37000000 + base,
    field_18: 0x38000000 + base,
    field_19: 0x39000000 + base,
    field_20: 0x3A000000 + base,
    field_21: block(count: 64, base:),
    remove:,
  )
}

/// A residence with every number 0, no name and 64 bytes of zero.
fn empty_residence() -> HousingResidence {
  HousingResidence(
    realm: 0,
    residence_id: 0,
    field_3: 0,
    owner_character_id: 0,
    community_owner_id: 0,
    residence_type: 0,
    tile: 0,
    name: "",
    property_info_id: 0,
    residence_info_id: 0,
    wallpaper_info_id: 0,
    entryway_decor_info_id: 0,
    roof_decor_info_id: 0,
    door_decor_info_id: 0,
    field_15: 0,
    field_16: 0,
    field_17: 0,
    field_18: 0,
    field_19: 0,
    field_20: 0,
    field_21: zero_bytes(count: 64),
    remove: 0,
  )
}

/// The widths of the client's reader for one residence, in its order, with the name as the UTF-16
/// units given.
fn residence_bits_with(
  residence residence: HousingResidence,
  name_units name_units: List(Int),
) -> List(#(Int, Int)) {
  list.flatten([
    [
      #(14, residence.realm),
      #(64, residence.residence_id),
      #(64, residence.field_3),
      #(64, residence.owner_character_id),
      #(64, residence.community_owner_id),
      #(14, residence.residence_type),
      #(32, residence.tile),
    ],
    message_support.wide_text_bits(units: name_units),
    [
      #(32, residence.property_info_id),
      #(32, residence.residence_info_id),
      #(32, residence.wallpaper_info_id),
      #(32, residence.entryway_decor_info_id),
      #(32, residence.roof_decor_info_id),
      #(32, residence.door_decor_info_id),
      #(32, residence.field_15),
      #(32, residence.field_16),
      #(32, residence.field_17),
      #(32, residence.field_18),
      #(32, residence.field_19),
      #(32, residence.field_20),
      raw_bits(residence.field_21),
      #(1, residence.remove),
    ],
  ])
}

/// The widths of the client's reader for one residence whose name has no character above the
/// basic plane.
fn residence_bits(residence residence: HousingResidence) -> List(#(Int, Int)) {
  residence_bits_with(
    residence:,
    name_units: message_support.basic_units(residence.name),
  )
}

pub fn housing_residences_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(60_000)
  // The count alone is 4 bytes of zero.
  message_support.assert_codec(
    name: "0x4df with no residence",
    body: message_support.counted(count_bits: 32, entries: []),
    value: HousingResidences(residences: []),
    encode: housing_residences.encode,
    decode: housing_residences.decode,
  )
  assert message_support.counted(count_bits: 32, entries: []) == <<0, 0, 0, 0>>
    as "a count of 0 in 32 bits is four zero bytes"
  // One residence, then two, in the order of the list; the second has the remove flag set.
  let first = residence_of(base: 1, name: "Home", remove: 0)
  let second = residence_of(base: 2, name: "Away", remove: 1)
  message_support.assert_codec(
    name: "0x4df with one residence",
    body: message_support.counted(count_bits: 32, entries: [
      residence_bits(first),
    ]),
    value: HousingResidences(residences: [first]),
    encode: housing_residences.encode,
    decode: housing_residences.decode,
  )
  message_support.assert_codec(
    name: "0x4df with two residences",
    body: message_support.counted(count_bits: 32, entries: [
      residence_bits(first),
      residence_bits(second),
    ]),
    value: HousingResidences(residences: [first, second]),
    encode: housing_residences.encode,
    decode: housing_residences.decode,
  )
  // Each field placed alone in a body of one empty residence, at the bit offset the widths before
  // it add up to: the count takes bits 0 to 31, so the residence starts at bit 32.
  //   realm 0 (14), residence id 14 (64), neighbourhood id 78 (64), owner character id 142 (64),
  //   community owner id 206 (64), type 270 (14), tile 284 (32), the empty name 316 (8: the flag
  //   bit and the 7-bit count), HousingPropertyInfo id 324 (32), the eleven values from 356 (32
  //   each, the last at 676), the 64 raw bytes 708 (512) and the remove flag 1220 (1): 1221 bits.
  let empty = empty_residence()
  let raw_block = block(count: 64, base: 9)
  let #(_, raw_number) = raw_bits(raw_block)
  let rows = [
    #("realm", 0, 14, 0x2ABC, HousingResidence(..empty, realm: 0x2ABC)),
    #(
      "residence id",
      14,
      64,
      0x8000000000000001,
      HousingResidence(..empty, residence_id: 0x8000000000000001),
    ),
    #(
      "neighbourhood id",
      78,
      64,
      0x1122334455667788,
      HousingResidence(..empty, field_3: 0x1122334455667788),
    ),
    #(
      "owner character id",
      142,
      64,
      0x2233445566778899,
      HousingResidence(..empty, owner_character_id: 0x2233445566778899),
    ),
    #(
      "community owner id",
      206,
      64,
      0x33445566778899AA,
      HousingResidence(..empty, community_owner_id: 0x33445566778899AA),
    ),
    #("type", 270, 14, 5, HousingResidence(..empty, residence_type: 5)),
    #("tile", 284, 32, 0xDEADBEEF, HousingResidence(..empty, tile: 0xDEADBEEF)),
    #(
      "HousingPropertyInfo id",
      324,
      32,
      0x01020304,
      HousingResidence(..empty, property_info_id: 0x01020304),
    ),
    #(
      "value 1",
      356,
      32,
      0x10000001,
      HousingResidence(..empty, residence_info_id: 0x10000001),
    ),
    #(
      "value 2",
      388,
      32,
      0x10000002,
      HousingResidence(..empty, wallpaper_info_id: 0x10000002),
    ),
    #(
      "value 3",
      420,
      32,
      0x10000003,
      HousingResidence(..empty, entryway_decor_info_id: 0x10000003),
    ),
    #(
      "value 4",
      452,
      32,
      0x10000004,
      HousingResidence(..empty, roof_decor_info_id: 0x10000004),
    ),
    #(
      "value 5",
      484,
      32,
      0x10000005,
      HousingResidence(..empty, door_decor_info_id: 0x10000005),
    ),
    #(
      "value 6",
      516,
      32,
      0x10000006,
      HousingResidence(..empty, field_15: 0x10000006),
    ),
    #(
      "value 7",
      548,
      32,
      0x10000007,
      HousingResidence(..empty, field_16: 0x10000007),
    ),
    #(
      "value 8",
      580,
      32,
      0x10000008,
      HousingResidence(..empty, field_17: 0x10000008),
    ),
    #(
      "value 9",
      612,
      32,
      0x10000009,
      HousingResidence(..empty, field_18: 0x10000009),
    ),
    #(
      "value 10",
      644,
      32,
      0x1000000A,
      HousingResidence(..empty, field_19: 0x1000000A),
    ),
    #(
      "value 11",
      676,
      32,
      0x1000000B,
      HousingResidence(..empty, field_20: 0x1000000B),
    ),
    #(
      "64 raw bytes",
      708,
      512,
      raw_number,
      HousingResidence(..empty, field_21: raw_block),
    ),
    #("remove flag", 1220, 1, 1, HousingResidence(..empty, remove: 1)),
  ]
  let one_empty_residence =
    message_support.set_bits(body: zeros(32 + 1221), at: 0, width: 32, to: 1)
  list.each(rows, fn(row) {
    let #(field, at, width, value, residence) = row
    message_support.assert_codec(
      name: "0x4df with only the " <> field <> " set",
      body: message_support.set_bits(
        body: one_empty_residence,
        at: 32 + at,
        width:,
        to: value,
      ),
      value: HousingResidences(residences: [residence]),
      encode: housing_residences.encode,
      decode: housing_residences.decode,
    )
  })
  // Past the width of a field is an error, never a wrapped value, and a block of other than 64
  // bytes is refused.
  let encode_one = fn(residence) {
    housing_residences.encode(HousingResidences(residences: [residence]))
  }
  assert encode_one(HousingResidence(..empty, realm: largest_14_bit_value + 1))
    == Error(bit_stream.ValueDoesNotFit(field: "realm", bits: 14, value: 16_384))
    as "a realm of 15 bits does not fit the client's 14"
  assert encode_one(
      HousingResidence(..empty, residence_type: largest_14_bit_value + 1),
    )
    == Error(bit_stream.ValueDoesNotFit(
      field: "residence_type",
      bits: 14,
      value: 16_384,
    ))
    as "a type of 15 bits does not fit the client's 14"
  assert encode_one(
      HousingResidence(..empty, residence_id: largest_64_bit_value + 1),
    )
    == Error(bit_stream.ValueDoesNotFit(
      field: "residence_id",
      bits: 64,
      value: 18_446_744_073_709_551_616,
    ))
    as "a residence id of 65 bits does not fit the client's 64"
  assert encode_one(HousingResidence(..empty, tile: largest_32_bit_value + 1))
    == Error(bit_stream.ValueDoesNotFit(
      field: "tile",
      bits: 32,
      value: 4_294_967_296,
    ))
    as "a tile of 33 bits does not fit the client's 32"
  assert encode_one(HousingResidence(..empty, remove: 2))
    == Error(bit_stream.ValueDoesNotFit(field: "remove", bits: 1, value: 2))
    as "a remove flag of 2 does not fit the client's 1 bit"
  assert encode_one(
      HousingResidence(..empty, field_21: block(count: 63, base: 0)),
    )
    == Error(bit_stream.WrongByteCount(
      field: "field_21",
      expected: 64,
      actual: 63,
    ))
    as "63 raw bytes are not the client's 64"
  // A byte after the last residence is left unread.
  assert housing_residences.decode(<<0, 0, 0, 0, 0>>)
    == Error(bit_stream.TrailingBytes(1))
    as "a byte after the list is left unread"
  // Any residences, each field's edges drawn now and then; the name's length at 0, 127 (the last
  // the 7-bit count holds) and 128 (the first that needs the 15-bit count).
  let name =
    qcheck.from_weighted_generators(
      #(
        7,
        qcheck.generic_string(
          qcheck.bounded_codepoint(from: 0x20, to: 0xD7FF),
          qcheck.bounded_int(from: 0, to: 40),
        ),
      ),
      [
        #(1, qcheck.return("")),
        #(1, qcheck.return(string.repeat("n", 127))),
        #(1, qcheck.return(string.repeat("n", 128))),
      ],
    )
  use residence <- qcheck.given(
    qcheck.map(message_support.few(residence_generator(name)), fn(residences) {
      residences
    }),
  )
  message_support.assert_codec(
    name: "0x4df over any residences",
    body: message_support.counted(
      count_bits: 32,
      entries: list.map(residence, residence_bits),
    ),
    value: HousingResidences(residences: residence),
    encode: housing_residences.encode,
    decode: housing_residences.decode,
  )
}

/// A residence of any values, each number's edges drawn now and then and the name as given.
fn residence_generator(
  name name: qcheck.Generator(String),
) -> qcheck.Generator(HousingResidence) {
  use realm <- qcheck.bind(message_support.unsigned_of(14))
  use ids <- qcheck.bind(qcheck.fixed_length_list_from(
    message_support.unsigned_of(64),
    4,
  ))
  use residence_type <- qcheck.bind(message_support.unsigned_of(14))
  use name <- qcheck.bind(name)
  use words <- qcheck.bind(qcheck.fixed_length_list_from(
    message_support.unsigned_of(32),
    13,
  ))
  use raw <- qcheck.bind(qcheck.fixed_size_byte_aligned_bit_array(64))
  use remove <- qcheck.bind(qcheck.bounded_int(from: 0, to: 1))
  let assert [residence_id, field_3, owner_character_id, community_id] = ids
    as "four ids were drawn"
  let assert [
    tile,
    property_info_id,
    residence_info_id,
    wallpaper_info_id,
    entryway_decor_info_id,
    roof_decor_info_id,
    door_decor_info_id,
    field_15,
    field_16,
    field_17,
    field_18,
    field_19,
    field_20,
  ] = words
    as "thirteen 32-bit values were drawn"
  qcheck.return(HousingResidence(
    realm:,
    residence_id:,
    field_3:,
    owner_character_id:,
    community_owner_id: community_id,
    residence_type:,
    tile:,
    name:,
    property_info_id:,
    residence_info_id:,
    wallpaper_info_id:,
    entryway_decor_info_id:,
    roof_decor_info_id:,
    door_decor_info_id:,
    field_15:,
    field_16:,
    field_17:,
    field_18:,
    field_19:,
    field_20:,
    field_21: raw,
    remove:,
  ))
}

// ---- 0x04E1: the plots of one residence ----

/// A plot of which every field differs from the others and from another `index`, in the build
/// state given.
fn plot_of(index index: Int, build_state build_state: Int) -> HousingPlot {
  HousingPlot(
    index:,
    plug_item_id: 1000 + index,
    plug_facing: 20 + index,
    plot_info_id: 300 + index,
    field_5: block(count: 20, base: index),
    field_6: block(count: 20, base: 100 + index),
    upkeep_charges: 5 + index,
    upkeep_time: 0x3FC00000 + index,
    build_state:,
    build_stage: 40 + index,
    build_bonus: 0x40490FDB + index,
    build_start_time: 0x42C80000 + index,
  )
}

/// A plot with every number 0 and two blocks of 20 zero bytes.
fn empty_plot() -> HousingPlot {
  HousingPlot(
    index: 0,
    plug_item_id: 0,
    plug_facing: 0,
    plot_info_id: 0,
    field_5: zero_bytes(count: 20),
    field_6: zero_bytes(count: 20),
    upkeep_charges: 0,
    upkeep_time: 0,
    build_state: 0,
    build_stage: 0,
    build_bonus: 0,
    build_start_time: 0,
  )
}

/// The widths of the client's reader for one plot, in its order.
fn plot_bits(plot plot: HousingPlot) -> List(#(Int, Int)) {
  [
    #(32, plot.index),
    #(32, plot.plug_item_id),
    #(32, plot.plug_facing),
    #(32, plot.plot_info_id),
    raw_bits(plot.field_5),
    raw_bits(plot.field_6),
    #(32, plot.upkeep_charges),
    #(32, plot.upkeep_time),
    #(3, plot.build_state),
    #(32, plot.build_stage),
    #(32, plot.build_bonus),
    #(32, plot.build_start_time),
  ]
}

/// The bytes of a 0x04E1 as the client's reader takes them: the realm, the residence id, the count
/// of plots, then each plot.
fn plots_body(
  realm realm: Int,
  residence_id residence_id: Int,
  plots plots: List(HousingPlot),
) -> BitArray {
  message_support.packed(
    list.flatten([
      [#(14, realm), #(64, residence_id), #(32, list.length(plots))],
      list.flat_map(plots, plot_bits),
    ]),
  )
}

pub fn housing_plots_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(60_000)
  // No plot: the realm and the residence id then a count of 0.
  message_support.assert_codec(
    name: "0x4e1 with no plot",
    body: plots_body(realm: 3, residence_id: 0x8000000000000001, plots: []),
    value: HousingPlots(realm: 3, residence_id: 0x8000000000000001, plots: []),
    encode: housing_plots.encode,
    decode: housing_plots.decode,
  )
  // Seven plots, each in another build state (0 to 6), so a plot read in another order shows.
  let seven =
    list.map(number_support.counting(from: 0, count: 7), fn(index) {
      plot_of(index:, build_state: index)
    })
  message_support.assert_codec(
    name: "0x4e1 with seven plots",
    body: plots_body(realm: 9, residence_id: 77, plots: seven),
    value: HousingPlots(realm: 9, residence_id: 77, plots: seven),
    encode: housing_plots.encode,
    decode: housing_plots.decode,
  )
  // Every build state of the 3 bits, the highest (7) included.
  list.each(number_support.counting(from: 0, count: 8), fn(build_state) {
    let plots = [plot_of(index: 1, build_state:)]
    message_support.assert_codec(
      name: "0x4e1 with the build state " <> int.to_string(build_state),
      body: plots_body(realm: 1, residence_id: 2, plots:),
      value: HousingPlots(realm: 1, residence_id: 2, plots:),
      encode: housing_plots.encode,
      decode: housing_plots.decode,
    )
  })
  // Each field placed alone in a body of one empty plot, at the bit offset the widths before it
  // add up to: the realm takes bits 0 to 13, the residence id 14 to 77 and the count 78 to 109, so
  // the plot starts at bit 110, and within it:
  //   index 0 (32), plug item id 32, plug facing 64, HousingPlotInfo id 96, the first 20 bytes 128
  //   (160), the second 20 bytes 288 (160), upkeep charges 448 (32), upkeep time 480 (32), build
  //   state 512 (3), build stage 515 (32), build bonus 547 (32) and build start time 579 (32):
  //   611 bits.
  let empty = empty_plot()
  let first_block = block(count: 20, base: 3)
  let second_block = block(count: 20, base: 11)
  let #(_, first_number) = raw_bits(first_block)
  let #(_, second_number) = raw_bits(second_block)
  let plot_start = 14 + 64 + 32
  let rows = [
    #("index", 0, 32, 0x01020304, HousingPlot(..empty, index: 0x01020304)),
    #(
      "plug item id",
      32,
      32,
      0x0A0B0C0D,
      HousingPlot(..empty, plug_item_id: 0x0A0B0C0D),
    ),
    #(
      "plug facing",
      64,
      32,
      0x00000090,
      HousingPlot(..empty, plug_facing: 0x90),
    ),
    #(
      "HousingPlotInfo id",
      96,
      32,
      0x00001234,
      HousingPlot(..empty, plot_info_id: 0x1234),
    ),
    #(
      "first 20 bytes",
      128,
      160,
      first_number,
      HousingPlot(..empty, field_5: first_block),
    ),
    #(
      "second 20 bytes",
      288,
      160,
      second_number,
      HousingPlot(..empty, field_6: second_block),
    ),
    #(
      "upkeep charges",
      448,
      32,
      0x00000007,
      HousingPlot(..empty, upkeep_charges: 7),
    ),
    #(
      "upkeep time",
      480,
      32,
      0x3FC00000,
      HousingPlot(..empty, upkeep_time: 0x3FC00000),
    ),
    #("build state", 512, 3, 5, HousingPlot(..empty, build_state: 5)),
    #("build stage", 515, 32, 0x00000003, HousingPlot(..empty, build_stage: 3)),
    #(
      "build bonus",
      547,
      32,
      0x40490FDB,
      HousingPlot(..empty, build_bonus: 0x40490FDB),
    ),
    #(
      "build start time",
      579,
      32,
      0x42C80000,
      HousingPlot(..empty, build_start_time: 0x42C80000),
    ),
  ]
  let one_empty_plot =
    message_support.set_bits(
      body: zeros(plot_start + 611),
      at: 78,
      width: 32,
      to: 1,
    )
  list.each(rows, fn(row) {
    let #(field, at, width, value, plot) = row
    message_support.assert_codec(
      name: "0x4e1 with only the " <> field <> " set",
      body: message_support.set_bits(
        body: one_empty_plot,
        at: plot_start + at,
        width:,
        to: value,
      ),
      value: HousingPlots(realm: 0, residence_id: 0, plots: [plot]),
      encode: housing_plots.encode,
      decode: housing_plots.decode,
    )
  })
  // The realm and the residence id, each at its place in the body of no plot.
  list.each(
    [
      #(
        "realm",
        0,
        14,
        0x2ABC,
        HousingPlots(realm: 0x2ABC, residence_id: 0, plots: []),
      ),
      #(
        "residence id",
        14,
        64,
        0x8000000000000001,
        HousingPlots(realm: 0, residence_id: 0x8000000000000001, plots: []),
      ),
    ],
    fn(row) {
      let #(field, at, width, value, message) = row
      message_support.assert_codec(
        name: "0x4e1 with only the " <> field <> " set",
        body: message_support.set_bits(
          body: zeros(14 + 64 + 32),
          at:,
          width:,
          to: value,
        ),
        value: message,
        encode: housing_plots.encode,
        decode: housing_plots.decode,
      )
    },
  )
  // A build state above 7 is refused by the encoder, never wrapped; a block of other than 20
  // bytes is refused too.
  let encode_one = fn(plot) {
    housing_plots.encode(HousingPlots(realm: 0, residence_id: 0, plots: [plot]))
  }
  assert encode_one(HousingPlot(..empty, build_state: largest_3_bit_value + 1))
    == Error(bit_stream.ValueDoesNotFit(field: "build_state", bits: 3, value: 8))
    as "a build state of 4 bits does not fit the client's 3"
  assert encode_one(HousingPlot(..empty, field_5: block(count: 19, base: 0)))
    == Error(bit_stream.WrongByteCount(
      field: "field_5",
      expected: 20,
      actual: 19,
    ))
    as "19 raw bytes are not the client's 20"
  assert encode_one(HousingPlot(..empty, field_6: block(count: 21, base: 0)))
    == Error(bit_stream.WrongByteCount(
      field: "field_6",
      expected: 20,
      actual: 21,
    ))
    as "21 raw bytes are not the client's 20"
  assert encode_one(HousingPlot(..empty, index: largest_32_bit_value + 1))
    == Error(bit_stream.ValueDoesNotFit(
      field: "index",
      bits: 32,
      value: 4_294_967_296,
    ))
    as "an index of 33 bits does not fit the client's 32"
  assert housing_plots.encode(
      HousingPlots(realm: largest_14_bit_value + 1, residence_id: 0, plots: []),
    )
    == Error(bit_stream.ValueDoesNotFit(field: "realm", bits: 14, value: 16_384))
    as "a realm of 15 bits does not fit the client's 14"
  // A byte after the last plot is left unread.
  assert housing_plots.decode(<<0:size(112), 0>>)
    == Error(bit_stream.TrailingBytes(1))
    as "a byte after the list is left unread"
  // Any plots: each number's edges drawn now and then, floats as any 32 bits (a not-a-number and
  // a negative zero included, as the client keeps the bits it reads), the build state 0 to 7.
  let plot_generator =
    qcheck.tuple6(
      qcheck.fixed_length_list_from(message_support.unsigned_of(32), 4),
      qcheck.fixed_size_byte_aligned_bit_array(20),
      qcheck.fixed_size_byte_aligned_bit_array(20),
      qcheck.fixed_length_list_from(message_support.unsigned_of(32), 5),
      qcheck.bounded_int(from: 0, to: largest_3_bit_value),
      qcheck.from_weighted_generators(#(4, message_support.unsigned_of(32)), [
        #(1, qcheck.return(0x7FC00001)),
        #(1, qcheck.return(0x80000000)),
      ]),
    )
  use #(realm, residence_id, drawn) <- qcheck.given(qcheck.tuple3(
    message_support.unsigned_of(14),
    message_support.unsigned_of(64),
    message_support.few(plot_generator),
  ))
  let plots =
    list.map(drawn, fn(plot) {
      let #(words, first_block, second_block, more, build_state, odd_float) =
        plot
      let assert [index, plug_item_id, plug_facing, plot_info_id] = words
        as "four 32-bit values were drawn"
      let assert [upkeep_charges, upkeep_time, build_stage, build_bonus, _] =
        more
        as "five 32-bit values were drawn"
      HousingPlot(
        index:,
        plug_item_id:,
        plug_facing:,
        plot_info_id:,
        field_5: first_block,
        field_6: second_block,
        upkeep_charges:,
        upkeep_time:,
        build_state:,
        build_stage:,
        build_bonus:,
        build_start_time: odd_float,
      )
    })
  message_support.assert_codec(
    name: "0x4e1 over any plots",
    body: plots_body(realm:, residence_id:, plots:),
    value: HousingPlots(realm:, residence_id:, plots:),
    encode: housing_plots.encode,
    decode: housing_plots.decode,
  )
}

// ---- 0x0536: the housing result ----

/// The bytes of a 0x0536 as the client's reader takes them: the realm, a 64-bit id, the name as
/// the UTF-16 units given, the result.
fn result_body(
  realm realm: Int,
  field_2 field_2: Int,
  name_units name_units: List(Int),
  result result: Int,
) -> BitArray {
  message_support.packed(
    list.flatten([
      [#(14, realm), #(64, field_2)],
      message_support.wide_text_bits(units: name_units),
      [#(7, result)],
    ]),
  )
}

pub fn housing_result_matches_the_clients_reader_test() -> Nil {
  use <- owned_test.run(60_000)
  // Each field placed alone in a body with an empty name, at the bit offset the widths before it
  // add up to: the realm 0 (14), the id 14 (64), the empty name 78 (8: the flag bit and the 7-bit
  // count) and the result 86 (7): 93 bits.
  let rows = [
    #(
      "realm",
      0,
      14,
      0x2ABC,
      HousingResult(realm: 0x2ABC, field_2: 0, name: "", result: 0),
    ),
    #(
      "id",
      14,
      64,
      0x8000000000000001,
      HousingResult(realm: 0, field_2: 0x8000000000000001, name: "", result: 0),
    ),
    #(
      "result",
      86,
      7,
      61,
      HousingResult(realm: 0, field_2: 0, name: "", result: 61),
    ),
  ]
  list.each(rows, fn(row) {
    let #(field, at, width, value, message) = row
    message_support.assert_codec(
      name: "0x536 with only the " <> field <> " set",
      body: message_support.set_bits(body: zeros(93), at:, width:, to: value),
      value: message,
      encode: housing_result.encode,
      decode: housing_result.decode,
    )
  })
  // A name between the id and the result, and every result of the 7 bits (0 to 127).
  list.each(number_support.counting(from: 0, count: 128), fn(result) {
    message_support.assert_codec(
      name: "0x536 with the result " <> int.to_string(result),
      body: result_body(
        realm: 5,
        field_2: 0x0102030405060708,
        name_units: message_support.basic_units("Jo"),
        result:,
      ),
      value: HousingResult(
        realm: 5,
        field_2: 0x0102030405060708,
        name: "Jo",
        result:,
      ),
      encode: housing_result.encode,
      decode: housing_result.decode,
    )
  })
  // Past the width of a field is an error, never a wrapped value.
  assert housing_result.encode(HousingResult(
      realm: 0,
      field_2: 0,
      name: "",
      result: largest_7_bit_value + 1,
    ))
    == Error(bit_stream.ValueDoesNotFit(field: "result", bits: 7, value: 128))
    as "a result of 8 bits does not fit the client's 7"
  assert housing_result.encode(HousingResult(
      realm: largest_14_bit_value + 1,
      field_2: 0,
      name: "",
      result: 0,
    ))
    == Error(bit_stream.ValueDoesNotFit(field: "realm", bits: 14, value: 16_384))
    as "a realm of 15 bits does not fit the client's 14"
  assert housing_result.encode(HousingResult(
      realm: 0,
      field_2: largest_64_bit_value + 1,
      name: "",
      result: 0,
    ))
    == Error(bit_stream.ValueDoesNotFit(
      field: "field_2",
      bits: 64,
      value: 18_446_744_073_709_551_616,
    ))
    as "an id of 65 bits does not fit the client's 64"
  // A byte after the result is left unread.
  assert housing_result.decode(<<0:size(96), 0>>)
    == Error(bit_stream.TrailingBytes(1))
    as "a byte after the body is left unread"
  // Any realm, id, name and result, edges drawn now and then; the name's length at 0, 127 and 128.
  let name =
    qcheck.from_weighted_generators(
      #(
        7,
        qcheck.generic_string(
          qcheck.bounded_codepoint(from: 0x20, to: 0xD7FF),
          qcheck.bounded_int(from: 0, to: 40),
        ),
      ),
      [
        #(1, qcheck.return("")),
        #(1, qcheck.return(string.repeat("n", 127))),
        #(1, qcheck.return(string.repeat("n", 128))),
      ],
    )
  use #(realm, field_2, name, result) <- qcheck.given(qcheck.tuple4(
    message_support.unsigned_of(14),
    message_support.unsigned_of(64),
    name,
    message_support.unsigned_of(7),
  ))
  message_support.assert_codec(
    name: "0x536 over any values",
    body: result_body(
      realm:,
      field_2:,
      name_units: message_support.basic_units(name),
      result:,
    ),
    value: HousingResult(realm:, field_2:, name:, result:),
    encode: housing_result.encode,
    decode: housing_result.decode,
  )
}

// ---- 0x052E: the take-me-home request ----

pub fn take_me_home_request_is_an_empty_body_test() -> Nil {
  use <- owned_test.run(10_000)
  // The writer is WriteEmptyBody (`opcode.0x52e`): the value is bare and writes no byte.
  message_support.assert_codec(
    name: "0x52E with its empty body",
    body: <<>>,
    value: TakeMeHomeRequest,
    encode: take_me_home_request.encode,
    decode: take_me_home_request.decode,
  )
  // The codec refuses a byte after the empty body.
  assert take_me_home_request.decode(<<0>>)
    == Error(bit_stream.TrailingBytes(1))
    as "one byte after the empty body is refused"
}

// ---- 0x0531: the visit ----

pub fn the_visit_message_reads_the_clients_bits_test() -> Nil {
  use <- owned_test.run(10_000)
  // `opcode.0x531`: a 64-bit value every sender leaves 0, a character identity (realm 14, id
  // 64), a character name, a community identity (14, 64) and a community name. A sender fills
  // one of the four.
  let empty = VisitHomeRequest(0, 0, 0, "", 0, 0, "")
  let cases = [
    #("a name", VisitHomeRequest(..empty, character_name: "Bea Owner")),
    #(
      "an identity",
      VisitHomeRequest(
        ..empty,
        character_realm: 0x2ABC,
        character_id: 0x8000000000000001,
      ),
    ),
    #(
      "a community name",
      VisitHomeRequest(..empty, community_name: "The Guild"),
    ),
    #(
      "a community identity",
      VisitHomeRequest(
        ..empty,
        community_realm: 5,
        community_id: largest_64_bit_value,
      ),
    ),
  ]
  list.each(cases, fn(row) {
    let #(named, value) = row
    message_support.assert_codec(
      name: "0x531 with " <> named,
      body: visit_body(value),
      value:,
      encode: visit_home_request.encode,
      decode: visit_home_request.decode,
    )
  })
}

/// The bytes of a 0x0531 as the client's writer lays them out.
fn visit_body(value value: VisitHomeRequest) -> BitArray {
  let text = fn(of: String) {
    message_support.wide_text_bits(units: message_support.basic_units(of))
  }
  message_support.packed(
    list.flatten([
      [#(64, value.unused), #(14, value.character_realm)],
      [#(64, value.character_id)],
      text(value.character_name),
      [#(14, value.community_realm), #(64, value.community_id)],
      text(value.community_name),
    ]),
  )
}

// ---- 0x0525, 0x0508 and 0x0510: the plug messages ----

pub fn the_plug_messages_read_and_write_the_clients_bits_test() -> Nil {
  use <- owned_test.run(10_000)
  let residence_id = 0x8000000000000003
  message_support.assert_codec(
    name: "0x525, the plug list asked",
    body: message_support.packed([#(14, 5), #(64, residence_id), #(2, 3)]),
    value: HousingVendorListRequest(residence_realm: 5, residence_id:, kind: 3),
    encode: housing_vendor_list_request.encode,
    decode: housing_vendor_list_request.decode,
  )
  let entry = fn(base: Int) {
    HousingVendorEntry(
      unread_1: 0x4000000000000000 + base,
      plug_item_id: 0x10000000 + base,
      unread_3: 0x20000000 + base,
      unread_4: 0x30000000 + base,
    )
  }
  let entry_bits = fn(entry: housing_vendor_entry.HousingVendorEntry) {
    [
      #(64, entry.unread_1),
      #(32, entry.plug_item_id),
      #(32, entry.unread_3),
      #(32, entry.unread_4),
    ]
  }
  list.each([[], [entry(1), entry(2)]], fn(entries) {
    message_support.assert_codec(
      name: "0x508, the plug list",
      body: message_support.packed(
        list.flatten([
          [#(32, list.length(entries))],
          list.flat_map(entries, entry_bits),
          [#(2, 2)],
        ]),
      ),
      value: HousingVendorList(entries:, kind: 2),
      encode: housing_vendor_list.encode,
      decode: housing_vendor_list.decode,
    )
  })
  let contributions =
    list.map([1, 2, 3, 4, 5], fn(base) { block(count: 20, base: base * 40) })
  let assert [first, second, third, fourth, fifth] = contributions
  let body =
    message_support.packed(
      list.flatten([
        [
          #(14, 7),
          #(64, residence_id),
          #(32, 165),
          #(32, 295),
          #(32, 4),
          #(32, 9),
          #(3, 5),
        ],
        list.map(contributions, raw_bits),
      ]),
    )
  assert bit_array.byte_size(body) == 127
  message_support.assert_codec(
    name: "0x510, a plug placed",
    body:,
    value: HousingPlugUpdate(
      residence_realm: 7,
      residence_id:,
      plot_info_id: 165,
      plug_item_id: 295,
      plug_facing: 4,
      unused: 9,
      operation: 5,
      contribution_0: first,
      contribution_1: second,
      contribution_2: third,
      contribution_3: fourth,
      contribution_4: fifth,
    ),
    encode: housing_plug_update.encode,
    decode: housing_plug_update.decode,
  )
}

// ---- the texts of 0x04DF and 0x0536 ----

pub fn housing_texts_keep_non_ascii_and_the_empty_text_test() -> Nil {
  use <- owned_test.run(10_000)
  // The name of a residence and of a result as UTF-16 units written out by hand: the empty text
  // (the flag bit and the count, 8 bits of zero), accents and a CJK character (U+00E9 and U+5BB6,
  // one unit each), a character above the basic plane (U+1F600, the surrogate pair 0xD83D 0xDE00),
  // and 130 units, which need the 15-bit count.
  let texts = [
    #("the empty text", "", []),
    #("accents and a CJK character", "Caf\u{E9} \u{5BB6}", [
      0x43,
      0x61,
      0x66,
      0xE9,
      0x20,
      0x5BB6,
    ]),
    #("a character above the basic plane", "Hut \u{1F600}", [
      0x48,
      0x75,
      0x74,
      0x20,
      0xD83D,
      0xDE00,
    ]),
    #("130 units", string.repeat("\u{5BB6}", 130), list.repeat(0x5BB6, 130)),
  ]
  list.each(texts, fn(text) {
    let #(label, name, units) = text
    let residence = residence_of(base: 4, name:, remove: 0)
    message_support.assert_codec(
      name: "0x4df with a residence named by " <> label,
      body: message_support.counted(count_bits: 32, entries: [
        residence_bits_with(residence:, name_units: units),
      ]),
      value: HousingResidences(residences: [residence]),
      encode: housing_residences.encode,
      decode: housing_residences.decode,
    )
    message_support.assert_codec(
      name: "0x536 with a name of " <> label,
      body: result_body(
        realm: 2,
        field_2: 0x0102030405060708,
        name_units: units,
        result: 21,
      ),
      value: HousingResult(
        realm: 2,
        field_2: 0x0102030405060708,
        name:,
        result: 21,
      ),
      encode: housing_result.encode,
      decode: housing_result.decode,
    )
  })
}
