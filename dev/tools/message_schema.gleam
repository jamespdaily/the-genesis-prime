//// The message schema as data: every message body, record and union, its
//// fields in wire order with each field's width or kind and the fact-file key
//// that proves it. The schema file is `src/genesis_prime/data/message/schema.toml`; this
//// module reads it for the generator and for the rule that every field names
//// its evidence.

import genesis_prime/data/ascii
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import tom.{type Toml}

/// Every message, every record and every union the schema holds.
pub type Schema {
  Schema(messages: List(Message), records: List(Record), unions: List(Union))
}

/// Which way a message travels.
pub type Direction {
  ClientToServer
  ServerToClient
  /// Either side sends it, such as the network layer's pong.
  Both
}

/// One message: its number, its name, which way it travels, the fact-file key
/// of its record, a sentence on what the client does with it, the `Route` of one
/// that names its feature, and the `Gap`s of its codec.
pub type Message {
  Message(
    id: Int,
    name: String,
    direction: Direction,
    evidence: String,
    summary: String,
    route: Option(Route),
    gaps: List(Gap),
    fields: List(Field),
  )
}

/// Who takes a message of the client: the feature it joins (`feature`, in snake
/// case), the path of the feature's module under `src/genesis_prime/` (`module`,
/// which the feature's `[[feature]]` entry gives), the process that module's
/// first folder names (`process`) and the facts of the unit the
/// feature reads for it (`reads`, none when the key is absent), and whether the
/// unit leaves its picture out of the message (`own_facts_alone`, no when the key
/// is absent).
pub type Route {
  Route(
    feature: String,
    process: Process,
    module: String,
    reads: List(Fact),
    own_facts_alone: Bool,
  )
}

/// The process whose feature takes a message, which the first folder of the
/// feature's module names.
pub type Process {
  /// `unit/`: the player's unit takes it.
  UnitProcess
  /// `character/`: the character takes it, after its unit.
  CharacterProcess
}

/// A fact of the unit that a feature reads for a message.
pub type Fact {
  PictureFact
  LifeFact
  PlaceFact
  ControlFact
}

/// A part of a message body that has fields of its own and repeats in an
/// array, such as one realm of the realm list.
pub type Record {
  Record(
    name: String,
    evidence: String,
    summary: String,
    gaps: List(Gap),
    fields: List(Field),
  )
}

/// One `Gap` of a message's or record's codec: the part of the game it is in and
/// one plain sentence of what the client's code does not show or the server
/// does not do. The generator writes each as a `gap.Entry` in the module's
/// `gaps` function.
pub type Gap {
  Gap(area: String, missing: String)
}

/// An item of a list that is one of several records, picked by the item's
/// leading kind, such as one movement command. The kind is the first
/// `tag_bits` bits of the item, and each variant's record reads them again as
/// its first field, a constant of that kind.
///
/// The client's reader refuses a kind from `refused_from` up (the width's own
/// limit, `2^tag_bits`, when it refuses none earlier). A kind below that which
/// is no variant is either one the client reads and the server must never send
/// (`never_tags`, each with the fact that says why) or one whose meaning is
/// still a question (`open_tags`). A kind in none of the three is untraced.
pub type Union {
  Union(
    name: String,
    evidence: String,
    summary: String,
    tag_bits: Int,
    variants: List(Variant),
    refused_from: Int,
    never_tags: List(NeverTag),
    open_tags: List(OpenTag),
  )
}

/// One variant of a union: the kind that picks it, its name (the constructor
/// the generated type gives it), the record that reads it, when the kind has a
/// name beyond its number the fact-file key that gives it, and, when what the
/// kind means is a question, that question.
pub type Variant {
  Variant(
    tag: Int,
    name: String,
    record: String,
    named_by: Option(String),
    open: Option(String),
  )
}

/// A kind the client reads and the server must not send, with its name and the
/// fact-file key that shows why (for example that the client builds the line
/// itself). It has no record, so the generated union refuses it on read.
pub type NeverTag {
  NeverTag(tag: Int, name: String, named_by: String)
}

/// A kind the client reads whose meaning or whose use by the server is still a
/// question, with the question and, when a fact holds the layout read so far,
/// its fact-file key. It has no record, so the generated union refuses it on
/// read.
pub type OpenTag {
  OpenTag(tag: Int, question: String, named_by: Option(String))
}

/// One field: its name, how its value is written, the fact-file key that gives
/// its width, the key that says what it is when it has a name beyond its
/// position, and, for a field with no name, the key that shows the value the
/// server sends is safe. A field the client's reader cannot settle carries
/// `open`, the question, instead of `named_by`, and keeps its position name. A
/// field with no `evidence` is read as such, so the rule that every field names
/// its evidence can report it.
pub type Field {
  Field(
    name: String,
    kind: Kind,
    evidence: Option(String),
    named_by: Option(String),
    safe_by: Option(String),
    open: Option(String),
  )
}

/// The values of an unsigned field that the schema names: the name of the
/// custom type the generator writes for the field, and each value with its
/// name. Any other value the field holds is the type's `Other` case.
pub type NamedValues {
  NamedValues(type_name: String, values: List(Value))
}

/// One named value: its number, its name and the fact-file key that shows the
/// client gives it that meaning. A value with no `evidence` is read as such,
/// so the rule that every value names its evidence can report it.
pub type Value {
  Value(value: Int, name: String, evidence: Option(String))
}

/// How a field's value is written on the wire.
pub type Kind {
  /// An unsigned value of 1 to 64 bits, with the values the client's code names
  /// when it names any: only an unsigned value has them.
  Unsigned(bits: Int, values: Option(NamedValues))
  /// An unsigned value of `bits` bits that is below `limit`: the encoder
  /// refuses a value at or above it and the decoder fails on one.
  UnsignedBelow(bits: Int, limit: Int)
  /// A half-precision float in 16 bits, kept as its bits like an unsigned
  /// value, that the encoder refuses and the decoder fails on unless the number
  /// is at least `minimum` by the client's converter (0x1401c9770): any
  /// exponent but 0 is a finite number there, exponent 31 included, and a
  /// pattern with the sign bit set is negative. The schema file writes the
  /// minimum as text, `minimum = "0.00001"`.
  HalfFloatAtLeast(minimum: Float)
  /// A 32-bit float kept as its bits.
  Float32
  /// A wide text with a 7-bit or 15-bit count.
  WideText
  /// A wide text as its UTF-16 units, each kept as it was read (`List(Int)`),
  /// for a text the server relays and measures in units.
  WideUnits
  /// A wide text with a 16-bit count and a terminating zero, of at most
  /// `max_units` units.
  CountedWideText(max_units: Int)
  /// A wide text with a 16-bit count of its units and no terminator, of at
  /// most `max_units` units: the name of message 0x598.
  CountedWideTextWithoutTerminator(max_units: Int)
  /// A 16-byte GUID.
  Guid
  /// An IPv4 address in 32 bits and a port in 16.
  Endpoint
  /// A fixed number of raw bytes at the bit position.
  RawBytes(count: Int)
  /// A whole inner frame after a move to the next whole byte.
  WholeFrame
  /// A count in `count_bits` bits, then that many wide texts.
  ArrayOfWideText(count_bits: Int)
  /// A count in `count_bits` bits, then that many of the named record or
  /// union.
  ArrayOfRecord(count_bits: Int, record: String)
  /// A count in `count_bits` bits, then that many unsigned values of `bits`
  /// bits each.
  ArrayOfUnsigned(count_bits: Int, bits: Int)
  /// A count in `count_bits` bits, then that many 32-bit floats kept as their
  /// bits.
  ArrayOfFloat32(count_bits: Int)
  /// Unsigned values of `bits` bits each, as many as the earlier array field
  /// `counted_by` holds, with no count of their own.
  UnsignedArrayCountedBy(counted_by: String, bits: Int)
  /// Records of the named record, as many as the earlier array field
  /// `counted_by` holds, with no count of their own.
  ArrayOfRecordCountedBy(counted_by: String, record: String)
  /// Unsigned values of `bits` bits each, as many as the earlier unsigned field
  /// `count_field` says, with no count of their own. The count field is no field
  /// of the type: the encoder writes the array's length there.
  UnsignedArrayCountedByField(count_field: String, bits: Int)
  /// Records of the named record, as many as the earlier unsigned field
  /// `count_field` says, with no count of their own. The count field is no field
  /// of the type: the encoder writes the array's length there, and the arrays
  /// after it that are counted by this array hold as many records.
  ArrayOfRecordCountedByField(count_field: String, record: String)
  /// A value of `bits` bits that is always `value`. It is no field of the
  /// type: the encoder writes it, and the decoder refuses any other value.
  Constant(bits: Int, value: Int)
  /// One record, or one union, of the schema, written and read where the field
  /// stands: the module of `record` writes and reads it, with no count.
  OneRecord(record: String)
}

/// Why the schema file is not a schema.
pub type SchemaError {
  /// The text is not TOML.
  NotToml
  /// A table lacks a key it needs.
  MissingKey(table: String, key: String)
  /// A key holds a value of another type, or outside the range the key allows.
  WrongTypeOfKey(table: String, key: String)
  /// A field's kind is none the generator writes.
  UnknownKind(field: String, kind: String)
  /// A message's direction is none of `client_to_server`, `server_to_client`
  /// and `both`.
  UnknownDirection(message: String, direction: String)
  /// A message's entry holds a key that is none of an entry's, such as a misspelt one.
  UnknownKey(message: String, key: String)
  /// A message that no client sends names a feature.
  RouteOfServerMessage(message: String)
  /// A key of a message's route holds a word that is none of its words.
  UnknownRouteWord(message: String, key: String, word: String)
  /// A message names a feature that no `[[feature]]` entry gives a module.
  FeatureWithoutModule(message: String, feature: String)
  /// The module of a `[[feature]]` entry is under no folder of a process that
  /// takes messages.
  FeatureOutsideProcessFolders(feature: String, module: String)
  /// A message of a unit feature has a key that says what the unit hands the
  /// character, and the unit reads its own state.
  UnitReadsItsOwnState(message: String, key: String)
  /// Two `[[feature]]` entries have one name, so one module would win in silence.
  FeatureNamedTwice(feature: String)
  /// A message says the unit leaves its picture out, and that its feature reads it.
  OwnFactsWithPicture(message: String)
  /// An array field names a record the schema does not hold.
  UnknownRecord(field: String, record: String)
  /// A field is counted by a field that is not an array before it in the same
  /// message or record.
  UnknownCountField(field: String, counted_by: String)
  /// An array field takes its count from a field that is no unsigned value.
  CountFieldNotUnsigned(field: String, count_field: String)
  /// Two array fields take their count from one number field.
  CountFieldUsedTwice(count_field: String)
  /// Two of a union's variants, never tags and open tags have one kind.
  DuplicateTag(union: String, tag: Int)
  /// A variant, never tag or open tag of a union has a kind at or above the
  /// union's `refused_from`, which the client's reader refuses.
  TagBeyondRefused(union: String, tag: Int)
  /// A field has both `named_by` and `open`, but one field is traced or open.
  OpenAndNamed(field: String)
  /// Two variants of a union have one name.
  DuplicateVariantName(union: String, name: String)
  /// A variant names a record the schema does not hold.
  UnknownVariantRecord(union: String, variant: String, record: String)
  /// A variant's record does not start with a constant of the variant's kind
  /// in the union's `tag_bits` bits, so the record could not read the kind its
  /// union picked it by.
  VariantKindDisagrees(union: String, variant: String)
  /// A field lists values and is not an unsigned value.
  ValuesOnOtherKind(field: String)
  /// A field lists one number for two values.
  DuplicateValue(field: String, value: Int)
  /// A field gives one name to two values.
  DuplicateValueName(field: String, name: String)
  /// A field names a value `other`, which is the case of the type's own
  /// fallback.
  ValueNamedOther(field: String)
  /// A message has two whole frames, but the generated `inner_frame` gives one.
  WholeFramesInMessage(message: String)
  /// A record has a whole frame, but the generated `inner_frame` reads the
  /// fields of the message itself.
  WholeFrameInRecord(record: String)
  /// Two fields have one `values_type` and different lists of values, so the
  /// type is two things.
  ConflictingValues(type_name: String)
}

/// Reads the text of the schema file.
pub fn parse(text: String) -> Result(Schema, SchemaError) {
  use document <- result.try(tom.parse(text) |> result.replace_error(NotToml))
  use record_tables <- result.try(tables(
    table: document,
    owner: "schema",
    key: "record",
  ))
  use message_tables <- result.try(tables(
    table: document,
    owner: "schema",
    key: "message",
  ))
  use union_tables <- result.try(
    case tables(table: document, owner: "schema", key: "union") {
      Error(MissingKey(..)) -> Ok([])
      found -> found
    },
  )
  use record_names <- result.try(
    list.try_map(record_tables, fn(table) {
      string_of(table:, owner: "record", key: "name")
    }),
  )
  use union_names <- result.try(
    list.try_map(union_tables, fn(table) {
      string_of(table:, owner: "union", key: "name")
    }),
  )
  let item_names = list.append(record_names, union_names)
  use records <- result.try(
    list.try_map(record_tables, parse_record(_, item_names)),
  )
  use unions <- result.try(list.try_map(union_tables, parse_union(_, records)))
  use feature_tables <- result.try(optional_tables(
    table: document,
    owner: "schema",
    key: "feature",
  ))
  use modules <- result.try(list.try_map(feature_tables, parse_feature))
  use Nil <- result.try(
    list.try_fold(modules, [], fn(seen, entry) {
      let #(name, _) = entry
      case list.contains(seen, name) {
        True -> Error(FeatureNamedTwice(feature: name))
        False -> Ok([name, ..seen])
      }
    })
    |> result.replace(Nil),
  )
  use messages <- result.try(
    list.try_map(message_tables, parse_message(
      _,
      item_names,
      dict.from_list(modules),
    )),
  )
  use Nil <- result.try(check_values_types(messages:, records:))
  Ok(Schema(messages:, records:, unions:))
}

fn parse_union(
  table: Dict(String, Toml),
  records: List(Record),
) -> Result(Union, SchemaError) {
  use name <- result.try(string_of(table:, owner: "union", key: "name"))
  use evidence <- result.try(string_of(table:, owner: name, key: "evidence"))
  use summary <- result.try(string_of(table:, owner: name, key: "summary"))
  use tag_bits <- result.try(int_in(
    table:,
    owner: name,
    key: "tag_bits",
    least: 1,
    most: 32,
  ))
  use variant_tables <- result.try(tables(table:, owner: name, key: "variants"))
  use variants <- result.try(
    list.try_map(variant_tables, parse_variant(_, tag_bits)),
  )
  use Nil <- result.try(check_variants_are_distinct(union: name, variants:))
  use Nil <- result.try(
    list.try_each(variants, fn(variant) {
      check_variant_record(union: name, tag_bits:, records:, variant:)
    }),
  )
  let tag_count = int.bitwise_shift_left(1, tag_bits)
  use refused_from <- result.try(case tom.get_int(table, ["refused_from"]) {
    Error(tom.NotFound(_)) -> Ok(tag_count)
    _ ->
      int_in(
        table:,
        owner: name,
        key: "refused_from",
        least: 1,
        most: tag_count,
      )
  })
  use never_tags <- result.try(
    optional_tables(table:, owner: name, key: "never_tags")
    |> result.try(list.try_map(_, parse_never_tag(_, tag_bits))),
  )
  use open_tags <- result.try(
    optional_tables(table:, owner: name, key: "open_tags")
    |> result.try(list.try_map(_, parse_open_tag(_, tag_bits))),
  )
  let tags =
    list.flatten([
      list.map(variants, fn(variant) { variant.tag }),
      list.map(never_tags, fn(never) { never.tag }),
      list.map(open_tags, fn(open) { open.tag }),
    ])
  use Nil <- result.try(check_tags_are_distinct(union: name, tags:))
  use Nil <- result.try(check_tags_are_below(union: name, refused_from:, tags:))
  Ok(Union(
    name:,
    evidence:,
    summary:,
    tag_bits:,
    variants:,
    refused_from:,
    never_tags:,
    open_tags:,
  ))
}

/// A `[[feature]]` entry: the feature's name, and the path of its module under
/// `src/genesis_prime/` with the process the module's first folder names.
fn parse_feature(
  table: Dict(String, Toml),
) -> Result(#(String, #(Process, String)), SchemaError) {
  use name <- result.try(string_of(table:, owner: "feature", key: "name"))
  use module <- result.try(string_of(table:, owner: name, key: "module"))
  use process <- result.map(case string.split_once(module, "/") {
    Ok(#("unit", _)) -> Ok(UnitProcess)
    Ok(#("character", _)) -> Ok(CharacterProcess)
    Ok(_) | Error(Nil) ->
      Error(FeatureOutsideProcessFolders(feature: name, module:))
  })
  #(name, #(process, module))
}

/// The tables of an array key, none when the key is absent.
fn optional_tables(
  table table: Dict(String, Toml),
  owner owner: String,
  key key: String,
) -> Result(List(Dict(String, Toml)), SchemaError) {
  case tables(table:, owner:, key:) {
    Error(MissingKey(..)) -> Ok([])
    found -> found
  }
}

fn parse_never_tag(
  table: Dict(String, Toml),
  tag_bits: Int,
) -> Result(NeverTag, SchemaError) {
  use name <- result.try(string_of(table:, owner: "never tag", key: "name"))
  use tag <- result.try(int_in(
    table:,
    owner: name,
    key: "tag",
    least: 0,
    most: int.bitwise_shift_left(1, tag_bits) - 1,
  ))
  use named_by <- result.try(text_of(table:, owner: name, key: "named_by"))
  Ok(NeverTag(tag:, name:, named_by:))
}

fn parse_open_tag(
  table: Dict(String, Toml),
  tag_bits: Int,
) -> Result(OpenTag, SchemaError) {
  use tag <- result.try(int_in(
    table:,
    owner: "open tag",
    key: "tag",
    least: 0,
    most: int.bitwise_shift_left(1, tag_bits) - 1,
  ))
  let owner = "open tag " <> int.to_string(tag)
  use question <- result.try(text_of(table:, owner:, key: "question"))
  use named_by <- result.try(optional_text(table:, owner:, key: "named_by"))
  Ok(OpenTag(tag:, question:, named_by:))
}

/// No kind is given twice among a union's variants, never tags and open tags.
fn check_tags_are_distinct(
  union union: String,
  tags tags: List(Int),
) -> Result(Nil, SchemaError) {
  let repeated =
    list.index_map(tags, fn(tag, index) { #(tag, list.take(tags, index)) })
    |> list.find(fn(tag_and_earlier) {
      list.contains(tag_and_earlier.1, tag_and_earlier.0)
    })
  case repeated {
    Ok(#(tag, _)) -> Error(DuplicateTag(union:, tag:))
    Error(Nil) -> Ok(Nil)
  }
}

/// No kind the union holds is one the client's reader refuses.
fn check_tags_are_below(
  union union: String,
  refused_from refused_from: Int,
  tags tags: List(Int),
) -> Result(Nil, SchemaError) {
  case list.find(tags, fn(tag) { tag >= refused_from }) {
    Ok(tag) -> Error(TagBeyondRefused(union:, tag:))
    Error(Nil) -> Ok(Nil)
  }
}

fn parse_variant(
  table: Dict(String, Toml),
  tag_bits: Int,
) -> Result(Variant, SchemaError) {
  use name <- result.try(string_of(table:, owner: "variant", key: "name"))
  use tag <- result.try(int_in(
    table:,
    owner: name,
    key: "tag",
    least: 0,
    most: int.bitwise_shift_left(1, tag_bits) - 1,
  ))
  use record <- result.try(string_of(table:, owner: name, key: "record"))
  use named_by <- result.try(optional_text(table:, owner: name, key: "named_by"))
  use open <- result.try(optional_text(table:, owner: name, key: "open"))
  Ok(Variant(tag:, name:, record:, named_by:, open:))
}

/// Where two items of a list share what must be unique: the number of the
/// later one, or its name when the numbers differ.
type Clash {
  SameNumber(number: Int)
  SameName(name: String)
}

/// The first item that has the number or the name of an item before it, with
/// the number checked first.
fn find_clash(
  items items: List(item),
  number number: fn(item) -> Int,
  name name: fn(item) -> String,
) -> Result(Nil, Clash) {
  find_clash_after(items:, number:, name:, seen: [])
}

fn find_clash_after(
  items items: List(item),
  number number: fn(item) -> Int,
  name name: fn(item) -> String,
  seen seen: List(item),
) -> Result(Nil, Clash) {
  case items {
    [] -> Ok(Nil)
    [item, ..rest] ->
      case
        list.any(seen, fn(earlier) { number(earlier) == number(item) }),
        list.any(seen, fn(earlier) { name(earlier) == name(item) })
      {
        True, _ -> Error(SameNumber(number(item)))
        False, True -> Error(SameName(name(item)))
        False, False ->
          find_clash_after(items: rest, number:, name:, seen: [item, ..seen])
      }
  }
}

fn check_variants_are_distinct(
  union union: String,
  variants variants: List(Variant),
) -> Result(Nil, SchemaError) {
  find_clash(
    items: variants,
    number: fn(variant) { variant.tag },
    name: fn(variant) { variant.name },
  )
  |> result.map_error(fn(clash) {
    case clash {
      SameNumber(number:) -> DuplicateTag(union:, tag: number)
      SameName(name:) -> DuplicateVariantName(union:, name:)
    }
  })
}

/// A variant's record is one of the schema's, and starts with the constant its
/// union picked it by.
fn check_variant_record(
  union union: String,
  tag_bits tag_bits: Int,
  records records: List(Record),
  variant variant: Variant,
) -> Result(Nil, SchemaError) {
  case list.find(records, fn(record) { record.name == variant.record }) {
    Error(Nil) ->
      Error(UnknownVariantRecord(
        union:,
        variant: variant.name,
        record: variant.record,
      ))
    Ok(record) ->
      case record.fields {
        [Field(kind: Constant(bits:, value:), ..), ..]
          if bits == tag_bits && value == variant.tag
        -> Ok(Nil)
        _ -> Error(VariantKindDisagrees(union:, variant: variant.name))
      }
  }
}

/// Every field that names a `values_type` lists the same values as every
/// other field with that name, so each type is one module.
fn check_values_types(
  messages messages: List(Message),
  records records: List(Record),
) -> Result(Nil, SchemaError) {
  let named =
    list.append(
      list.flat_map(messages, fn(message) { message.fields }),
      list.flat_map(records, fn(record) { record.fields }),
    )
    |> list.filter_map(fn(field) { option.to_result(named_values(field:), Nil) })
  list.try_fold(named, [], fn(seen: List(NamedValues), values) {
    case
      list.find(seen, fn(earlier) { earlier.type_name == values.type_name })
    {
      Ok(earlier) if earlier != values ->
        Error(ConflictingValues(values.type_name))
      Ok(_) -> Ok(seen)
      Error(Nil) -> Ok([values, ..seen])
    }
  })
  |> result.replace(Nil)
}

/// The keys a message's entry may hold.
const message_keys = [
  "id", "name", "direction", "feature", "reads", "own_facts_alone", "evidence",
  "summary", "gaps", "fields",
]

fn parse_message(
  table: Dict(String, Toml),
  record_names: List(String),
  modules: Dict(String, #(Process, String)),
) -> Result(Message, SchemaError) {
  use name <- result.try(string_of(table:, owner: "message", key: "name"))
  use Nil <- result.try(
    case
      list.find(dict.keys(table), fn(key) { !list.contains(message_keys, key) })
    {
      Ok(key) -> Error(UnknownKey(message: name, key:))
      Error(Nil) -> Ok(Nil)
    },
  )
  use id <- result.try(int_of(table:, owner: name, key: "id"))
  use direction_name <- result.try(string_of(
    table:,
    owner: name,
    key: "direction",
  ))
  use direction <- result.try(case direction_name {
    "client_to_server" -> Ok(ClientToServer)
    "server_to_client" -> Ok(ServerToClient)
    "both" -> Ok(Both)
    other -> Error(UnknownDirection(message: name, direction: other))
  })
  use evidence <- result.try(string_of(table:, owner: name, key: "evidence"))
  use summary <- result.try(string_of(table:, owner: name, key: "summary"))
  use route <- result.try(parse_route(
    table:,
    message: name,
    direction:,
    modules:,
  ))
  use gaps <- result.try(parse_gaps(table:, owner: name))
  use fields <- result.try(parse_fields(
    owner: table,
    owner_name: name,
    record_names:,
  ))
  use Nil <- result.try(case list.count(fields, is_whole_frame) > 1 {
    True -> Error(WholeFramesInMessage(message: name))
    False -> Ok(Nil)
  })
  Ok(Message(
    id:,
    name:,
    direction:,
    evidence:,
    summary:,
    route:,
    gaps:,
    fields:,
  ))
}

/// The route of a message, none when its entry holds no key of one. The
/// process is that of the feature's module, and a feature of the unit takes no
/// key of the facts the unit hands the character.
fn parse_route(
  table table: Dict(String, Toml),
  message message: String,
  direction direction: Direction,
  modules modules: Dict(String, #(Process, String)),
) -> Result(Option(Route), SchemaError) {
  let fact_keys = ["reads", "own_facts_alone"]
  use feature <- result.try(optional_text(
    table:,
    owner: message,
    key: "feature",
  ))
  case feature, list.find(fact_keys, dict.has_key(table, _)) {
    None, Error(Nil) -> Ok(None)
    None, Ok(_) -> Error(MissingKey(table: message, key: "feature"))
    Some(feature), fact_key -> {
      use Nil <- result.try(case direction {
        ClientToServer | Both -> Ok(Nil)
        ServerToClient -> Error(RouteOfServerMessage(message:))
      })
      use #(process, module) <- result.try(
        dict.get(modules, feature)
        |> result.replace_error(FeatureWithoutModule(message:, feature:)),
      )
      use Nil <- result.try(case process, fact_key {
        UnitProcess, Ok(key) -> Error(UnitReadsItsOwnState(message:, key:))
        UnitProcess, Error(Nil) | CharacterProcess, _ -> Ok(Nil)
      })
      use reads <- result.try(parse_reads(table:, message:))
      use own_facts_alone <- result.map(
        case tom.get_bool(table, ["own_facts_alone"]) {
          Error(tom.NotFound(_)) -> Ok(False)
          Error(tom.WrongType(..)) ->
            Error(WrongTypeOfKey(message, "own_facts_alone"))
          Ok(True) ->
            case list.contains(reads, PictureFact) {
              True -> Error(OwnFactsWithPicture(message:))
              False -> Ok(True)
            }
          Ok(False) -> Ok(False)
        },
      )
      Some(Route(feature:, process:, module:, reads:, own_facts_alone:))
    }
  }
}

/// The unit facts of a message's `reads`, none when the key is absent.
fn parse_reads(
  table table: Dict(String, Toml),
  message message: String,
) -> Result(List(Fact), SchemaError) {
  let wrong_type = WrongTypeOfKey(message, "reads")
  case tom.get_array(table, ["reads"]) {
    Error(tom.NotFound(_)) -> Ok([])
    Error(tom.WrongType(..)) -> Error(wrong_type)
    Ok(items) ->
      list.try_map(items, fn(item) {
        use word <- result.try(
          tom.as_string(item) |> result.replace_error(wrong_type),
        )
        case word {
          "picture" -> Ok(PictureFact)
          "life" -> Ok(LifeFact)
          "place" -> Ok(PlaceFact)
          "control" -> Ok(ControlFact)
          _ -> Error(UnknownRouteWord(message:, key: "reads", word:))
        }
      })
  }
}

fn parse_record(
  table: Dict(String, Toml),
  record_names: List(String),
) -> Result(Record, SchemaError) {
  use name <- result.try(string_of(table:, owner: "record", key: "name"))
  use evidence <- result.try(string_of(table:, owner: name, key: "evidence"))
  use summary <- result.try(string_of(table:, owner: name, key: "summary"))
  use gaps <- result.try(parse_gaps(table:, owner: name))
  use fields <- result.try(parse_fields(
    owner: table,
    owner_name: name,
    record_names:,
  ))
  use Nil <- result.try(case list.any(fields, is_whole_frame) {
    True -> Error(WholeFrameInRecord(record: name))
    False -> Ok(Nil)
  })
  Ok(Record(name:, evidence:, summary:, gaps:, fields:))
}

/// Whether the field holds a whole frame, which the generated `inner_frame`
/// gives.
pub fn is_whole_frame(field: Field) -> Bool {
  field.kind == WholeFrame
}

/// The `gaps` of a message or record, none when the key is absent.
fn parse_gaps(
  table table: Dict(String, Toml),
  owner owner: String,
) -> Result(List(Gap), SchemaError) {
  use gap_tables <- result.try(optional_tables(table:, owner:, key: "gaps"))
  list.try_map(gap_tables, fn(gap_table) {
    use area <- result.try(string_of(table: gap_table, owner:, key: "area"))
    use missing <- result.map(string_of(
      table: gap_table,
      owner:,
      key: "missing",
    ))
    Gap(area:, missing:)
  })
}

fn parse_fields(
  owner owner: Dict(String, Toml),
  owner_name owner_name: String,
  record_names record_names: List(String),
) -> Result(List(Field), SchemaError) {
  use field_tables <- result.try(tables(
    table: owner,
    owner: owner_name,
    key: "fields",
  ))
  use fields <- result.try(
    list.try_map(field_tables, parse_field(table: _, owner_name:, record_names:)),
  )
  use Nil <- result.try(check_counted_by(fields))
  use Nil <- result.try(check_count_fields(fields))
  Ok(fields)
}

/// Every field that is counted by another is counted by an array field before
/// it, so a decoder has read the count when it needs it.
fn check_counted_by(fields: List(Field)) -> Result(Nil, SchemaError) {
  check_counted_by_loop(fields:, earlier_arrays: [])
}

fn check_counted_by_loop(
  fields fields: List(Field),
  earlier_arrays earlier_arrays: List(String),
) -> Result(Nil, SchemaError) {
  case fields {
    [] -> Ok(Nil)
    [field, ..rest] ->
      case field.kind {
        UnsignedArrayCountedBy(counted_by:, ..) ->
          case list.contains(earlier_arrays, counted_by) {
            True -> check_counted_by_loop(fields: rest, earlier_arrays:)
            False -> Error(UnknownCountField(field: field.name, counted_by:))
          }
        ArrayOfRecordCountedBy(counted_by:, ..) ->
          case list.contains(earlier_arrays, counted_by) {
            True ->
              check_counted_by_loop(fields: rest, earlier_arrays: [
                field.name,
                ..earlier_arrays
              ])
            False -> Error(UnknownCountField(field: field.name, counted_by:))
          }
        ArrayOfWideText(..)
        | ArrayOfRecord(..)
        | ArrayOfRecordCountedByField(..)
        | ArrayOfUnsigned(..)
        | ArrayOfFloat32(..) ->
          check_counted_by_loop(fields: rest, earlier_arrays: [
            field.name,
            ..earlier_arrays
          ])
        Unsigned(..)
        | UnsignedBelow(..)
        | HalfFloatAtLeast(..)
        | Float32
        | WideText
        | WideUnits
        | CountedWideText(..)
        | CountedWideTextWithoutTerminator(..)
        | Guid
        | Endpoint
        | RawBytes(..)
        | WholeFrame
        | UnsignedArrayCountedByField(..)
        | Constant(..)
        | OneRecord(..) -> check_counted_by_loop(fields: rest, earlier_arrays:)
      }
  }
}

/// Every array that takes its count from a field has that field before it, as
/// an unsigned value without named values, and no other array takes it too.
fn check_count_fields(fields: List(Field)) -> Result(Nil, SchemaError) {
  check_count_fields_loop(fields:, earlier: [], used: [])
}

fn check_count_fields_loop(
  fields fields: List(Field),
  earlier earlier: List(Field),
  used used: List(String),
) -> Result(Nil, SchemaError) {
  case fields {
    [] -> Ok(Nil)
    [field, ..rest] ->
      case counting_field(field) {
        Ok(count_field) ->
          case list.find(earlier, fn(before) { before.name == count_field }) {
            Error(Nil) ->
              Error(UnknownCountField(
                field: field.name,
                counted_by: count_field,
              ))
            Ok(Field(kind: Unsigned(values: None, ..), ..)) ->
              case list.contains(used, count_field) {
                True -> Error(CountFieldUsedTwice(count_field:))
                False ->
                  check_count_fields_loop(
                    fields: rest,
                    earlier: [field, ..earlier],
                    used: [count_field, ..used],
                  )
              }
            Ok(_) ->
              Error(CountFieldNotUnsigned(field: field.name, count_field:))
          }
        Error(Nil) ->
          check_count_fields_loop(
            fields: rest,
            earlier: [field, ..earlier],
            used:,
          )
      }
  }
}

/// The name of the unsigned field an array field takes its count from, for an
/// array that does.
fn counting_field(field: Field) -> Result(String, Nil) {
  case field.kind {
    UnsignedArrayCountedByField(count_field:, ..)
    | ArrayOfRecordCountedByField(count_field:, ..) -> Ok(count_field)
    _ -> Error(Nil)
  }
}

/// The array field that takes its count from the field `name`, when one does.
pub fn counted_array(
  fields fields: List(Field),
  name name: String,
) -> Result(Field, Nil) {
  list.find(fields, fn(field) { counting_field(field) == Ok(name) })
}

fn parse_field(
  table table: Dict(String, Toml),
  owner_name owner_name: String,
  record_names record_names: List(String),
) -> Result(Field, SchemaError) {
  use name <- result.try(string_of(table:, owner: owner_name, key: "name"))
  use kind_name <- result.try(string_of(table:, owner: name, key: "kind"))
  use kind <- result.try(parse_kind(
    table:,
    field: name,
    kind: kind_name,
    record_names:,
  ))
  use Nil <- result.try(case kind {
    Unsigned(..) -> Ok(Nil)
    UnsignedBelow(..)
    | HalfFloatAtLeast(..)
    | Float32
    | WideText
    | WideUnits
    | CountedWideText(..)
    | CountedWideTextWithoutTerminator(..)
    | Guid
    | Endpoint
    | RawBytes(..)
    | WholeFrame
    | ArrayOfWideText(..)
    | ArrayOfRecord(..)
    | ArrayOfUnsigned(..)
    | ArrayOfFloat32(..)
    | UnsignedArrayCountedBy(..)
    | ArrayOfRecordCountedBy(..)
    | UnsignedArrayCountedByField(..)
    | ArrayOfRecordCountedByField(..)
    | Constant(..)
    | OneRecord(..) -> refuse_values(table:, field: name)
  })
  use evidence <- result.try(optional_text(table:, owner: name, key: "evidence"))
  use named_by <- result.try(optional_text(table:, owner: name, key: "named_by"))
  use safe_by <- result.try(optional_text(table:, owner: name, key: "safe_by"))
  use open <- result.try(optional_text(table:, owner: name, key: "open"))
  use Nil <- result.try(case named_by, open {
    Some(_), Some(_) -> Error(OpenAndNamed(field: name))
    _, _ -> Ok(Nil)
  })
  Ok(Field(name:, kind:, evidence:, named_by:, safe_by:, open:))
}

/// The values a field's kind names, none for any kind but an unsigned one.
pub fn named_values(field field: Field) -> Option(NamedValues) {
  case field.kind {
    Unsigned(values:, ..) -> values
    UnsignedBelow(..)
    | HalfFloatAtLeast(..)
    | Float32
    | WideText
    | WideUnits
    | CountedWideText(..)
    | CountedWideTextWithoutTerminator(..)
    | Guid
    | Endpoint
    | RawBytes(..)
    | WholeFrame
    | ArrayOfWideText(..)
    | ArrayOfRecord(..)
    | ArrayOfUnsigned(..)
    | ArrayOfFloat32(..)
    | UnsignedArrayCountedBy(..)
    | ArrayOfRecordCountedBy(..)
    | UnsignedArrayCountedByField(..)
    | ArrayOfRecordCountedByField(..)
    | Constant(..)
    | OneRecord(..) -> None
  }
}

/// A field of a kind that holds no named values lists none.
fn refuse_values(
  table table: Dict(String, Toml),
  field field: String,
) -> Result(Nil, SchemaError) {
  case tom.get_array(table, ["values"]) {
    Error(tom.NotFound(_)) -> Ok(Nil)
    Error(tom.WrongType(..)) -> Error(WrongTypeOfKey(field, "values"))
    Ok(_) -> Error(ValuesOnOtherKind(field))
  }
}

/// The named values of an unsigned field of `bits` bits, when it lists any:
/// each value is below `2^bits`, with no number and no name twice.
fn parse_named_values(
  table table: Dict(String, Toml),
  field field: String,
  bits bits: Int,
) -> Result(Option(NamedValues), SchemaError) {
  case tom.get_array(table, ["values"]) {
    Error(tom.NotFound(_)) -> Ok(None)
    Error(tom.WrongType(..)) -> Error(WrongTypeOfKey(field, "values"))
    Ok(_) -> {
      use type_name <- result.try(string_of(
        table:,
        owner: field,
        key: "values_type",
      ))
      use Nil <- result.try(case upper_camel_case(type_name) {
        True -> Ok(Nil)
        False -> Error(WrongTypeOfKey(field, "values_type"))
      })
      use value_tables <- result.try(tables(table:, owner: field, key: "values"))
      use values <- result.try(
        list.try_map(value_tables, parse_value(table: _, field:, bits:)),
      )
      use Nil <- result.try(
        case list.any(values, fn(value) { value.name == "other" }) {
          True -> Error(ValueNamedOther(field))
          False -> Ok(Nil)
        },
      )
      use Nil <- result.try(check_values_are_distinct(field:, values:))
      Ok(Some(NamedValues(type_name:, values:)))
    }
  }
}

/// A capital letter and then letters and digits: a Gleam type name, from which
/// the module's name is made.
fn upper_camel_case(name: String) -> Bool {
  case string.to_graphemes(name) {
    [first, ..rest] ->
      first != string.lowercase(first)
      && list.all([first, ..rest], ascii.is_alphanumeric)
    [] -> False
  }
}

fn parse_value(
  table table: Dict(String, Toml),
  field field: String,
  bits bits: Int,
) -> Result(Value, SchemaError) {
  use value <- result.try(int_in(
    table:,
    owner: field,
    key: "value",
    least: 0,
    most: int.bitwise_shift_left(1, bits) - 1,
  ))
  use name <- result.try(string_of(table:, owner: field, key: "name"))
  use evidence <- result.try(optional_text(
    table:,
    owner: field,
    key: "evidence",
  ))
  Ok(Value(value:, name:, evidence:))
}

fn check_values_are_distinct(
  field field: String,
  values values: List(Value),
) -> Result(Nil, SchemaError) {
  find_clash(items: values, number: fn(value) { value.value }, name: fn(value) {
    value.name
  })
  |> result.map_error(fn(clash) {
    case clash {
      SameNumber(number:) -> DuplicateValue(field:, value: number)
      SameName(name:) -> DuplicateValueName(field:, name:)
    }
  })
}

fn parse_kind(
  table table: Dict(String, Toml),
  field field: String,
  kind kind: String,
  record_names record_names: List(String),
) -> Result(Kind, SchemaError) {
  case kind {
    "unsigned" -> {
      use bits <- result.try(int_in(
        table:,
        owner: field,
        key: "bits",
        least: 1,
        most: 64,
      ))
      use values <- result.try(parse_named_values(table:, field:, bits:))
      Ok(Unsigned(bits:, values:))
    }
    "unsigned_below" -> {
      use bits <- result.try(int_in(
        table:,
        owner: field,
        key: "bits",
        least: 1,
        most: 64,
      ))
      use limit <- result.try(int_in(
        table:,
        owner: field,
        key: "limit",
        least: 1,
        most: int.bitwise_shift_left(1, bits),
      ))
      Ok(UnsignedBelow(bits:, limit:))
    }
    "half_float_at_least" -> {
      // The minimum is text because `tom` reads a float digit by digit with
      // repeated multiplication, so `0.00001` becomes 1.0000000000000004e-5.
      use text <- result.try(string_of(table:, owner: field, key: "minimum"))
      use minimum <- result.try(
        float.parse(text)
        |> result.replace_error(WrongTypeOfKey(field, "minimum")),
      )
      Ok(HalfFloatAtLeast(minimum:))
    }
    "record" -> {
      use record <- result.try(string_of(table:, owner: field, key: "record"))
      case list.contains(record_names, record) {
        True -> Ok(OneRecord(record:))
        False -> Error(UnknownRecord(field:, record:))
      }
    }
    "float32" -> Ok(Float32)
    "wide_text" -> Ok(WideText)
    "wide_units" -> Ok(WideUnits)
    "counted_wide_text" -> {
      use max_units <- result.try(max_units_of(table:, field:))
      Ok(CountedWideText(max_units:))
    }
    "counted_wide_text_without_terminator" -> {
      use max_units <- result.try(max_units_of(table:, field:))
      Ok(CountedWideTextWithoutTerminator(max_units:))
    }
    "guid" -> Ok(Guid)
    "endpoint" -> Ok(Endpoint)
    "raw_bytes" -> {
      use count <- result.try(int_in(
        table:,
        owner: field,
        key: "count",
        least: 1,
        most: 65_535,
      ))
      Ok(RawBytes(count:))
    }
    "whole_frame" -> Ok(WholeFrame)
    "array" -> parse_array(table:, field:, record_names:)
    "constant" -> {
      use bits <- result.try(int_in(
        table:,
        owner: field,
        key: "bits",
        least: 1,
        most: 64,
      ))
      use value <- result.try(int_in(
        table:,
        owner: field,
        key: "value",
        least: 0,
        most: int.bitwise_shift_left(1, bits) - 1,
      ))
      Ok(Constant(bits:, value:))
    }
    other -> Error(UnknownKind(field:, kind: other))
  }
}

/// An array field: the count is in `count_bits` bits or is the length of
/// an earlier array (`counted_by`), and the elements are wide texts, 32-bit
/// floats, unsigned values of `element_bits` bits, records or unions.
fn parse_array(
  table table: Dict(String, Toml),
  field field: String,
  record_names record_names: List(String),
) -> Result(Kind, SchemaError) {
  use element <- result.try(string_of(table:, owner: field, key: "element"))
  use counted_by <- result.try(optional_text(
    table:,
    owner: field,
    key: "counted_by",
  ))
  use count_field <- result.try(optional_text(
    table:,
    owner: field,
    key: "count_field",
  ))
  case counted_by, count_field {
    Some(_), Some(_) -> Error(WrongTypeOfKey(field, "count_field"))
    None, Some(count_field) ->
      case element, list.contains(record_names, element) {
        "unsigned", _ -> {
          use bits <- result.map(element_bits(table:, field:))
          UnsignedArrayCountedByField(count_field:, bits:)
        }
        _, True ->
          Ok(ArrayOfRecordCountedByField(count_field:, record: element))
        _, False -> Error(UnknownRecord(field:, record: element))
      }
    Some(counted_by), None -> {
      case element, list.contains(record_names, element) {
        "unsigned", _ -> {
          use bits <- result.map(element_bits(table:, field:))
          UnsignedArrayCountedBy(counted_by:, bits:)
        }
        _, True -> Ok(ArrayOfRecordCountedBy(counted_by:, record: element))
        _, False -> Error(UnknownRecord(field:, record: element))
      }
    }
    None, None -> {
      use count_bits <- result.try(int_in(
        table:,
        owner: field,
        key: "count_bits",
        least: 1,
        most: 64,
      ))
      parse_counted_array(table:, field:, element:, count_bits:, record_names:)
    }
  }
}

fn parse_counted_array(
  table table: Dict(String, Toml),
  field field: String,
  element element: String,
  count_bits count_bits: Int,
  record_names record_names: List(String),
) -> Result(Kind, SchemaError) {
  case element, list.contains(record_names, element) {
    "wide_text", _ -> Ok(ArrayOfWideText(count_bits:))
    "float32", _ -> Ok(ArrayOfFloat32(count_bits:))
    "unsigned", _ -> {
      use bits <- result.map(element_bits(table:, field:))
      ArrayOfUnsigned(count_bits:, bits:)
    }
    _, True -> Ok(ArrayOfRecord(count_bits:, record: element))
    _, False -> Error(UnknownRecord(field:, record: element))
  }
}

fn element_bits(
  table table: Dict(String, Toml),
  field field: String,
) -> Result(Int, SchemaError) {
  int_in(table:, owner: field, key: "element_bits", least: 1, most: 64)
}

fn tables(
  table table: Dict(String, Toml),
  owner owner: String,
  key key: String,
) -> Result(List(Dict(String, Toml)), SchemaError) {
  case tom.get_array(table, [key]) {
    Ok(items) ->
      list.try_map(items, fn(item) {
        tom.as_table(item) |> result.replace_error(WrongTypeOfKey(owner, key))
      })
    Error(tom.NotFound(_)) -> Error(MissingKey(owner, key))
    Error(tom.WrongType(..)) -> Error(WrongTypeOfKey(owner, key))
  }
}

fn string_of(
  table table: Dict(String, Toml),
  owner owner: String,
  key key: String,
) -> Result(String, SchemaError) {
  case tom.get_string(table, [key]) {
    Ok(value) -> Ok(value)
    Error(tom.NotFound(_)) -> Error(MissingKey(owner, key))
    Error(tom.WrongType(..)) -> Error(WrongTypeOfKey(owner, key))
  }
}

fn int_of(
  table table: Dict(String, Toml),
  owner owner: String,
  key key: String,
) -> Result(Int, SchemaError) {
  case tom.get_int(table, [key]) {
    Ok(value) -> Ok(value)
    Error(tom.NotFound(_)) -> Error(MissingKey(owner, key))
    Error(tom.WrongType(..)) -> Error(WrongTypeOfKey(owner, key))
  }
}

/// The `max_units` of a counted text kind: its 16-bit count, plus one when the
/// kind writes a terminator, must fit.
fn max_units_of(
  table table: Dict(String, Toml),
  field field: String,
) -> Result(Int, SchemaError) {
  int_in(table:, owner: field, key: "max_units", least: 1, most: 65_534)
}

fn int_in(
  table table: Dict(String, Toml),
  owner owner: String,
  key key: String,
  least least: Int,
  most most: Int,
) -> Result(Int, SchemaError) {
  use value <- result.try(int_of(table:, owner:, key:))
  case value >= least && value <= most {
    True -> Ok(value)
    False -> Error(WrongTypeOfKey(owner, key))
  }
}

/// The text of a key that must be there and hold something: a blank text is
/// refused like a missing key.
fn text_of(
  table table: Dict(String, Toml),
  owner owner: String,
  key key: String,
) -> Result(String, SchemaError) {
  use text <- result.try(string_of(table:, owner:, key:))
  case string.trim(text) {
    "" -> Error(MissingKey(owner, key))
    _ -> Ok(text)
  }
}

/// The text of an optional key: none when the key is absent. A key that holds
/// a value of another type, or a blank text, is refused and never read as
/// absent.
fn optional_text(
  table table: Dict(String, Toml),
  owner owner: String,
  key key: String,
) -> Result(Option(String), SchemaError) {
  case tom.get_string(table, [key]) {
    Ok(_) -> text_of(table:, owner:, key:) |> result.map(Some)
    Error(tom.NotFound(_)) -> Ok(None)
    Error(tom.WrongType(..)) -> Error(WrongTypeOfKey(owner, key))
  }
}

/// What is wrong with the schema file, in a sentence.
pub fn describe(error: SchemaError) -> String {
  case error {
    NotToml -> "the file is not TOML"
    MissingKey(table:, key:) -> table <> " has no " <> key
    WrongTypeOfKey(table:, key:) ->
      table <> " has a " <> key <> " of the wrong type or outside its range"
    UnknownKind(field:, kind:) -> field <> " has the unknown kind " <> kind
    UnknownDirection(message:, direction:) ->
      message <> " has the unknown direction " <> direction
    UnknownKey(message:, key:) -> message <> " has the unknown key " <> key
    RouteOfServerMessage(message:) ->
      message <> " names a feature, and no client sends it"
    FeatureWithoutModule(message:, feature:) ->
      message
      <> " names the feature "
      <> feature
      <> ", which no [[feature]] entry gives a module"
    FeatureOutsideProcessFolders(feature:, module:) ->
      "the feature "
      <> feature
      <> " has the module "
      <> module
      <> ", which is under neither unit/ nor character/, so no process takes its messages"
    UnitReadsItsOwnState(message:, key:) ->
      message
      <> " is taken by the unit, which reads its own state, so it takes no "
      <> key
    FeatureNamedTwice(feature:) -> "two [[feature]] entries name " <> feature
    OwnFactsWithPicture(message:) ->
      message <> " says own_facts_alone, and its reads name the picture"
    UnknownRouteWord(message:, key:, word:) ->
      message <> " has the unknown " <> key <> " " <> word
    UnknownRecord(field:, record:) ->
      field <> " names the record " <> record <> ", which the schema lacks"
    UnknownCountField(field:, counted_by:) ->
      field
      <> " is counted by "
      <> counted_by
      <> ", which is no array field before it"
    CountFieldNotUnsigned(field:, count_field:) ->
      field
      <> " takes its count from "
      <> count_field
      <> ", which is no unsigned value"
    CountFieldUsedTwice(count_field:) ->
      count_field <> " is the count of two arrays"
    DuplicateTag(union:, tag:) ->
      union
      <> " gives the kind "
      <> int.to_string(tag)
      <> " to two of its variants, never tags and open tags"
    TagBeyondRefused(union:, tag:) ->
      union
      <> " holds the kind "
      <> int.to_string(tag)
      <> ", which the client's reader refuses"
    OpenAndNamed(field:) ->
      field <> " has both named_by and open, but a field is traced or open"
    DuplicateVariantName(union:, name:) ->
      union <> " gives the name " <> name <> " to two variants"
    UnknownVariantRecord(union:, variant:, record:) ->
      union
      <> " has the variant "
      <> variant
      <> " of the record "
      <> record
      <> ", which the schema lacks"
    VariantKindDisagrees(union:, variant:) ->
      union
      <> " has the variant "
      <> variant
      <> ", whose record does not start with a constant of its kind in the union's width"
    ValuesOnOtherKind(field:) ->
      field <> " lists values and is not an unsigned value"
    DuplicateValue(field:, value:) ->
      field <> " lists the value " <> int.to_string(value) <> " twice"
    DuplicateValueName(field:, name:) ->
      field <> " gives the name " <> name <> " to two values"
    ValueNamedOther(field:) ->
      field <> " names a value other, which is its type's own fallback"
    WholeFramesInMessage(message:) ->
      message <> " has two whole frames, and a message carries one"
    WholeFrameInRecord(record:) ->
      record
      <> " is a record with a whole frame, which only a message's own field can be"
    ConflictingValues(type_name:) ->
      type_name <> " is the values type of fields with different values"
  }
}

/// The fields of the message or, failing that, the record of this name.
pub fn fields_of(
  schema schema: Schema,
  owner owner: String,
) -> Result(List(Field), Nil) {
  case list.find(schema.messages, fn(message) { message.name == owner }) {
    Ok(message) -> Ok(message.fields)
    Error(Nil) ->
      list.find(schema.records, fn(record) { record.name == owner })
      |> result.map(fn(record) { record.fields })
  }
}

/// The fields the generated type of a message or record holds: every field but
/// a constant, which the encoder writes and the decoder checks, and a count
/// field, which the encoder writes as the length of its array.
pub fn held(fields: List(Field)) -> List(Field) {
  list.filter(fields, fn(field) {
    case field.kind {
      Constant(..) -> False
      _ -> result.is_error(counted_array(fields:, name: field.name))
    }
  })
}

/// The Gleam type the generator writes for a message, record or union of this
/// name: the name in camel case, as `unit_create_player` is `UnitCreatePlayer`.
pub fn type_name(name: String) -> String {
  string.split(name, "_")
  |> list.map(string.capitalise)
  |> string.join("")
}
