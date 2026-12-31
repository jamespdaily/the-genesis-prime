//// Writes the Gleam codec of every message, record and union in the schema:
//// one module for each under `src/genesis_prime/data/message/`, with its type, and
//// for a message `encode` and `decode`, for a record or a union `write` and
//// `read`; and the `client_message` and `server_message` modules, which decode
//// a message the client or the server sends by its number. For the messages
//// that name their feature it writes a union of each feature's (`trade_asked`) and
//// the `client_request` module, which gives a client's message as its feature's
//// and lists who takes each. A message or record
//// whose schema entry has a `gaps` list also gets `pub fn gaps() -> List(gap.Entry)`,
//// which the coverage measure's registry calls. The text is
//// already in `gleam format`'s layout, so a regenerated file equals the
//// committed one byte for byte, and `mismatches` names each file that does
//// not.

import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import simplifile
import tools/message_schema.{
  type Fact, type Field, type Gap, type Kind, type Message, type NamedValues,
  type Record, type Schema, type Union, type Variant,
}
import tools/table_rows

/// One generated file: its path from the repository root and its text.
pub type GeneratedFile {
  GeneratedFile(path: String, text: String)
}

/// How a committed file differs from the generated one.
pub type Mismatch {
  /// The committed text differs from what the schema generates.
  Edited(path: String)
  /// The schema generates a file that is not committed.
  Missing(path: String)
  /// A committed generated file is not in what the schema generates.
  Stale(path: String)
}

/// The start of the first line of every generated file, which marks a file as
/// generated and so as one that `mismatches` compares.
pub const generated_marker = "//// Generated from `schema.toml`"

/// The longest line `gleam format` leaves whole.
const width = 80

const directory = "src/genesis_prime/data/message"

/// The schema file the codec is generated from.
pub const schema_path = "src/genesis_prime/data/message/schema.toml"

/// Why the schema or the committed files could not be read.
pub type ReadFailure {
  /// A file could not be read.
  NotRead(path: String, error: simplifile.FileError)
  /// A folder could not be listed.
  NotListed(path: String, error: simplifile.FileError)
  /// The schema file is not a schema.
  NotASchema(path: String, error: message_schema.SchemaError)
}

/// The files the schema file generates.
pub fn generated_files() -> Result(List(GeneratedFile), ReadFailure) {
  use text <- result.try(
    simplifile.read(schema_path)
    |> result.map_error(NotRead(path: schema_path, error: _)),
  )
  use schema <- result.map(
    message_schema.parse(text)
    |> result.map_error(NotASchema(path: schema_path, error: _)),
  )
  generate(schema)
}

/// The `.gleam` files committed in the codec's folder.
pub fn committed_files() -> Result(List(GeneratedFile), ReadFailure) {
  use paths <- result.try(
    simplifile.get_files(directory)
    |> result.map_error(NotListed(path: directory, error: _)),
  )
  paths
  |> list.filter(string.ends_with(_, ".gleam"))
  |> list.try_map(fn(path) {
    simplifile.read(path)
    |> result.map(fn(text) { GeneratedFile(path:, text:) })
    |> result.map_error(NotRead(path:, error: _))
  })
}

/// A sentence that says which file or folder failed and why, for a person.
pub fn describe_failure(failure: ReadFailure) -> String {
  case failure {
    NotRead(path:, error:) ->
      "could not read " <> path <> ": " <> simplifile.describe_error(error)
    NotListed(path:, error:) ->
      "could not list " <> path <> ": " <> simplifile.describe_error(error)
    NotASchema(path:, error:) -> path <> ": " <> message_schema.describe(error)
  }
}

/// The files the schema generates: a module for each message, then each
/// record, then each union, then each type of named values, then the modules
/// that read the client's and the server's messages by number, then those that
/// give the client's messages to their features.
pub fn generate(schema: Schema) -> List(GeneratedFile) {
  list.flatten([
    list.map(schema.messages, fn(message) {
      GeneratedFile(
        path: directory <> "/" <> message.name <> ".gleam",
        text: message_module(message),
      )
    }),
    list.map(schema.records, fn(record) {
      GeneratedFile(
        path: directory <> "/" <> record.name <> ".gleam",
        text: record_module(record),
      )
    }),
    list.map(schema.unions, fn(union) {
      GeneratedFile(
        path: directory <> "/" <> union.name <> ".gleam",
        text: union_module(union),
      )
    }),
    list.map(values_types(schema), fn(named_values) {
      GeneratedFile(
        path: directory <> "/" <> values_module(named_values) <> ".gleam",
        text: values_module_text(named_values),
      )
    }),
    [
      GeneratedFile(
        path: directory <> "/client_message.gleam",
        text: dispatch_module(schema.messages, ClientSends),
      ),
      GeneratedFile(
        path: directory <> "/server_message.gleam",
        text: dispatch_module(schema.messages, ServerSends),
      ),
      GeneratedFile(
        path: directory <> "/client_request.gleam",
        text: client_request_module(schema.messages),
      ),
    ],
    list.map(features(schema.messages), fn(feature) {
      GeneratedFile(
        path: directory <> "/" <> asked_module_name(feature.0) <> ".gleam",
        text: asked_module(feature.0, feature.1),
      )
    }),
  ])
}

/// Each way the committed files differ from the generated ones. A committed
/// file counts only when it holds the generated marker, so the hand-written
/// bit stream module is never stale.
pub fn mismatches(
  generated generated: List(GeneratedFile),
  committed committed: List(GeneratedFile),
) -> List(Mismatch) {
  let missing_or_edited =
    list.filter_map(generated, fn(file) {
      case list.find(committed, fn(found) { found.path == file.path }) {
        Error(Nil) -> Ok(Missing(file.path))
        Ok(found) if found.text == file.text -> Error(Nil)
        Ok(_) -> Ok(Edited(file.path))
      }
    })
  let stale =
    list.filter_map(committed, fn(file) {
      let is_generated = string.starts_with(file.text, generated_marker)
      let is_known = list.any(generated, fn(known) { known.path == file.path })
      case is_generated && !is_known {
        True -> Ok(Stale(file.path))
        False -> Error(Nil)
      }
    })
  list.append(missing_or_edited, stale)
}

fn message_module(message: Message) -> String {
  let type_name = message_schema.type_name(message.name)
  let direction = case message.direction {
    message_schema.ClientToServer -> "client to server"
    message_schema.ServerToClient -> "server to client"
    message_schema.Both -> "either direction"
  }
  let head =
    wrap(
      "////",
      "Message "
        <> hex_id(message.id)
        <> " ("
        <> message.name
        <> "), "
        <> direction
        <> ": "
        <> message.summary
        <> ". Its fields are listed in `schema.toml` with the client's evidence, and the fact file's `"
        <> message.evidence
        <> "` names the message.",
    )
  let type_doc = case message_schema.held(message.fields) {
    [] ->
      wrap(
        "///",
        "The body of message " <> hex_id(message.id) <> ", which is empty.",
      )
    _ ->
      wrap(
        "///",
        "The body of message "
          <> hex_id(message.id)
          <> ", its fields in wire order. A field named `field_N` is the Nth of the body: its own doc names the fact that shows its value is safe, and one with no such doc has no use the client's code shows.",
      )
  }
  let unused = case message_schema.held(message.fields) {
    [] -> "_"
    _ -> ""
  }
  let encode_head =
    function_head(
      name: "encode",
      parameters: [unused <> "message: " <> type_name],
      returns: "Result(BitArray, EncodeError)",
    )
  let decode_head =
    function_head(
      name: "decode",
      parameters: ["body: BitArray"],
      returns: "Result(" <> type_name <> ", DecodeError)",
    )
  let encode_body = [
    "  bit_stream.new_writer()",
    ..list.flatten([
      list.flat_map(message.fields, write_step(_, "message", message.fields)),
      ["  |> bit_stream.finish"],
    ])
  ]
  lines_to_text(
    list.flatten([
      header(head),
      imports(fields: message.fields, gaps: message.gaps, types: [
        "DecodeError",
        "EncodeError",
      ]),
      [
        "/// The message's number.",
        "pub const message_id = " <> hex_id(message.id),
        "",
      ],
      type_doc,
      type_declaration(type_name, message.fields),
      [""],
      wrap(
        "///",
        "The message as the bytes of its body, or the first field that cannot be written.",
      ),
      encode_head,
      encode_body,
      ["}", ""],
      wrap(
        "///",
        "The message read from the bytes of a body, or why they are not one.",
      ),
      decode_head,
      decode_body(message.fields, type_name),
      ["}"],
      gaps_function(message.gaps, "message"),
    ]),
  )
}

fn record_module(record: Record) -> String {
  let type_name = message_schema.type_name(record.name)
  let head =
    wrap(
      "////",
      "A record inside a message body: "
        <> record.summary
        <> ". Its fields are listed in `schema.toml` with the client's evidence, and the fact file's `"
        <> record.evidence
        <> "` names the record.",
    )
  lines_to_text(
    list.flatten([
      header(head),
      imports(fields: record.fields, gaps: record.gaps, types: [
        "DecodeError",
        "Reader",
        "Writer",
      ]),
      wrap(
        "///",
        "The record's fields in wire order. A field named `field_N` is the Nth of the record: its own doc names the fact that shows its value is safe, and one with no such doc has no use the client's code shows.",
      ),
      type_declaration(type_name, record.fields),
      [""],
      ["/// Writes the record's fields to the stream."],
      function_head(
        name: "write",
        parameters: ["writer writer: Writer", "record record: " <> type_name],
        returns: "Writer",
      ),
      [
        "  writer",
        ..list.flat_map(record.fields, write_step(_, "record", record.fields))
      ],
      ["}", ""],
      ["/// Reads the record from the stream, and the stream after it."],
      function_head(
        name: "read",
        parameters: ["reader: Reader"],
        returns: "Result(#(" <> type_name <> ", Reader), DecodeError)",
      ),
      read_steps(record.fields),
      construct_with_reader(record.fields, type_name),
      ["}"],
      gaps_function(record.gaps, "record"),
    ]),
  )
}

/// The module of a union: its type with a variant around the record of each
/// kind, `write`, which writes the variant's record, and `read`, which peeks the
/// kind and has the record of that kind read the item, kind included. A kind
/// no variant has is refused.
fn union_module(union: Union) -> String {
  let type_name = message_schema.type_name(union.name)
  let head =
    wrap(
      "////",
      "A union inside a message body: "
        <> union.summary
        <> ". Its variants are listed in `schema.toml` with the client's evidence, and the fact file's `"
        <> union.evidence
        <> "` names the union.",
    )
  let module_imports =
    union.variants
    |> list.map(fn(variant) { variant.record })
    |> list.unique
    |> list.map(fn(record) {
      #(
        record,
        type_import(module: record, type_name: message_schema.type_name(record)),
      )
    })
  lines_to_text(
    list.flatten([
      header(head),
      sorted_message_imports(
        bit_stream: bit_stream_import(["DecodeError", "Reader", "Writer"]),
        messages: module_imports,
      ),
      ["import gleam/pair", "import gleam/result", ""],
      wrap(
        "///",
        "One item of the union: its first "
          <> int.to_string(union.tag_bits)
          <> " bits are its kind, which picks the variant, and the variant's record reads them again as its first field. A kind no variant has is refused.",
      ),
      never_tags_doc(union.never_tags),
      open_tags_doc(union.open_tags),
      ["pub type " <> type_name <> " {"],
      list.flat_map(union.variants, fn(variant) {
        let named = case variant.named_by {
          Some(key) -> " The fact file's `" <> key <> "` names the kind."
          None -> ""
        }
        let named = case variant.open {
          Some(question) -> named <> " Open: " <> question
          None -> named
        }
        list.flatten([
          wrap(
            "  ///",
            "Kind "
              <> int.to_string(variant.tag)
              <> ", read by `"
              <> variant.record
              <> "`."
              <> named,
          ),
          [
            "  "
            <> message_schema.type_name(variant.name)
            <> "("
            <> message_schema.type_name(variant.record)
            <> ")",
          ],
        ])
      }),
      ["}", ""],
      ["/// Writes the variant's record to the stream."],
      function_head(
        name: "write",
        parameters: ["writer writer: Writer", "record record: " <> type_name],
        returns: "Writer",
      ),
      ["  case record {"],
      list.flat_map(union.variants, fn(variant) {
        case_arm(
          pattern: message_schema.type_name(variant.name) <> "(variant)",
          head: variant.record <> ".write",
          arguments: ["writer", "variant"],
        )
      }),
      ["  }", "}", ""],
      ["/// Reads the item from the stream, and the stream after it."],
      function_head(
        name: "read",
        parameters: ["reader: Reader"],
        returns: "Result(#(" <> type_name <> ", Reader), DecodeError)",
      ),
      [
        "  use kind <- result.try(bit_stream.peek_unsigned(reader, "
          <> int.to_string(union.tag_bits)
          <> "))",
        "  case kind {",
      ],
      list.flat_map(union.variants, read_arm),
      unexpected_kind_arm(union.name),
      ["  }", "}"],
    ]),
  )
}

/// The paragraph of a union's doc that names the kinds the client reads and the
/// server never sends, each with the fact that says why, or nothing.
fn never_tags_doc(never_tags: List(message_schema.NeverTag)) -> List(String) {
  case never_tags {
    [] -> []
    _ ->
      list.flatten([
        ["///"],
        wrap(
          "///",
          "The client reads these kinds and the server never sends them, so no variant holds them and a read refuses them: "
            <> string.join(
            list.map(never_tags, fn(never) {
              int.to_string(never.tag)
              <> " "
              <> never.name
              <> " (the fact file's `"
              <> never.named_by
              <> "`)"
            }),
            ", ",
          )
            <> ".",
        ),
      ])
  }
}

/// The paragraph of a union's doc that gives the question of each kind the
/// client reads and the schema leaves open, or nothing.
fn open_tags_doc(open_tags: List(message_schema.OpenTag)) -> List(String) {
  case open_tags {
    [] -> []
    _ ->
      list.flatten([
        ["///"],
        wrap(
          "///",
          "These kinds are open, so no variant holds them and a read refuses them: "
            <> string.join(
            list.map(open_tags, fn(open) {
              let layout = case open.named_by {
                Some(key) ->
                  " (layout so far in the fact file's `" <> key <> "`)"
                None -> ""
              }
              int.to_string(open.tag) <> " (" <> open.question <> ")" <> layout
            }),
            "; ",
          )
            <> ".",
        ),
      ])
  }
}

/// The last arm of a union's `read`, which refuses a kind no variant has, laid
/// out as `gleam format` lays it: on one line when it fits, else the error on
/// the next line, else with the value's fields one to a line.
fn unexpected_kind_arm(union_name: String) -> List(String) {
  let inner =
    "bit_stream.UnexpectedValue(field: \"" <> union_name <> "\", value: kind)"
  let one = "    _ -> Error(" <> inner <> ")"
  let next = "      Error(" <> inner <> ")"
  case string.length(one) <= width, string.length(next) <= width {
    True, _ -> [one]
    False, True -> ["    _ ->", next]
    False, False -> [
      "    _ ->",
      "      Error(bit_stream.UnexpectedValue(",
      "        field: \"" <> union_name <> "\",",
      "        value: kind,",
      "      ))",
    ]
  }
}

/// The arm of a union's `read` for one variant: the kind's record reads the
/// item and the variant wraps it, as a pipeline on the arm's line when it fits
/// and one step to a line when it does not (`gleam format` keeps a pipeline as
/// it is written, and breaks one only when its line is too long).
fn read_arm(variant: Variant) -> List(String) {
  let steps = [
    "reader",
    "|> " <> variant.record <> ".read",
    "|> result.map(pair.map_first(_, "
      <> message_schema.type_name(variant.name)
      <> "))",
  ]
  let pattern = "    " <> int.to_string(variant.tag) <> " ->"
  let one = pattern <> " " <> string.join(steps, " ")
  case string.length(one) <= width {
    True -> [one]
    False -> [pattern, ..list.map(steps, fn(step) { "      " <> step })]
  }
}

/// Each feature the schema's messages name, with its messages, both in the
/// schema's order.
fn features(messages: List(Message)) -> List(#(String, List(Message))) {
  let named =
    list.filter_map(messages, fn(message) {
      case message.route {
        Some(route) -> Ok(#(route.feature, message))
        None -> Error(Nil)
      }
    })
  list.map(named, fn(entry) { entry.0 })
  |> list.unique
  |> list.map(fn(feature) { #(feature, list.key_filter(named, feature)) })
}

fn asked_module_name(feature: String) -> String {
  feature <> "_asked"
}

/// The union of what the client asks of a feature: a variant for each of its
/// messages, so a feature's rule that lacks one does not compile.
fn asked_module(feature: String, messages: List(Message)) -> String {
  let type_name = message_schema.type_name(asked_module_name(feature))
  lines_to_text(
    list.flatten([
      header(wrap(
        "////",
        "What the client asks of the feature `"
          <> feature
          <> "`: one variant for each message whose entry in `schema.toml` names the feature.",
      )),
      sorted_message_imports(
        bit_stream: [],
        messages: list.map(messages, message_import),
      ),
      [""],
      ["/// A message the feature takes, with what it says."],
      ["pub type " <> type_name <> " {"],
      list.flat_map(messages, fn(message) {
        list.append(
          wrap("  ///", hex_id(message.id) <> ": " <> message.summary <> "."),
          [holding_variant(message)],
        )
      }),
      ["}"],
    ]),
  )
}

/// The module that gives a decoded message of the client as its feature's and
/// lists who takes each. Every message of a feature of the character comes in the
/// one variant `AfterUnit`, and every one of a feature of the unit in `ForUnit`,
/// so a message or feature that joins adds no arm to the server's lists of who
/// takes what; each message that names no feature has a variant of its own.
fn client_request_module(messages: List(Message)) -> String {
  let sent = sent_by(messages, ClientSends)
  let after_unit = features(of_process(sent, message_schema.CharacterProcess))
  let for_unit = features(of_process(sent, message_schema.UnitProcess))
  let bare = list.filter(sent, fn(message) { message.route == None })
  lines_to_text(
    list.flatten([
      header(wrap(
        "////",
        "A message of the client as the server takes it: `AfterUnit` for one whose entry in `schema.toml` names a feature of the character and `ForUnit` for one of a feature of the unit, each given as its feature's, and a variant of its own for each other. `routes` lists, for each message that names its feature, the process that takes it, the feature's module and the unit facts it reads.",
      )),
      sorted_message_imports(
        bit_stream: [],
        messages: list.flatten([
          [
            #(
              "client_message",
              type_import(module: "client_message", type_name: "ClientMessage"),
            ),
          ],
          list.map(features(sent), fn(feature) {
            let module = asked_module_name(feature.0)
            #(
              module,
              type_import(module:, type_name: message_schema.type_name(module)),
            )
          }),
          list.map(bare, message_import),
        ]),
      ),
      [""],
      ["/// A message of the client, as the server takes it."],
      ["pub type ClientRequest {"],
      request_variant("AfterUnit", after_unit),
      request_variant("ForUnit", for_unit),
      list.map(bare, holding_variant),
      ["}", ""],
      features_type(
        name: "AfterUnit",
        doc: "A message the character takes after its unit, as its feature's.",
        features: after_unit,
      ),
      case after_unit {
        [] -> []
        [_, ..] -> own_facts_function(after_unit)
      },
      features_type(
        name: "ForUnit",
        doc: "A message the player's unit takes, as its feature's.",
        features: for_unit,
      ),
      route_types(messages),
      ["/// The message as the server takes it."],
      ["pub fn of(message: ClientMessage) -> ClientRequest {"],
      ["  case message {"],
      feature_arms("AfterUnit", after_unit),
      feature_arms("ForUnit", for_unit),
      list.flat_map(bare, fn(message) {
        let name = message_schema.type_name(message.name)
        case_arm(
          pattern: "client_message." <> name <> "(message:)",
          head: name,
          arguments: ["message:"],
        )
      }),
      ["  }", "}"],
    ]),
  )
}

/// The messages that name a feature of this process.
fn of_process(
  messages: List(Message),
  process: message_schema.Process,
) -> List(Message) {
  list.filter(messages, fn(message) {
    case message.route {
      Some(route) -> route.process == process
      None -> False
    }
  })
}

/// The variant of the request that holds the features of one process, none when
/// the process has no feature.
fn request_variant(
  name: String,
  features: List(#(String, List(Message))),
) -> List(String) {
  case features {
    [] -> []
    [_, ..] -> ["  " <> name <> "(request: " <> name <> ")"]
  }
}

/// The type of the features of one process, a variant for each. None when the
/// process has no feature.
fn features_type(
  name name: String,
  doc doc: String,
  features features: List(#(String, List(Message))),
) -> List(String) {
  case features {
    [] -> []
    [_, ..] ->
      list.flatten([
        wrap("///", doc),
        ["pub type " <> name <> " {"],
        list.map(features, fn(feature) {
          "  "
          <> message_schema.type_name(feature.0)
          <> "(asked: "
          <> message_schema.type_name(asked_module_name(feature.0))
          <> ")"
        }),
        ["}", ""],
      ])
  }
}

/// The arms that give each message of one process's features inside `variant`.
fn feature_arms(
  variant: String,
  features: List(#(String, List(Message))),
) -> List(String) {
  list.flat_map(features, fn(feature) {
    list.flat_map(feature.1, fn(message) {
      let name = message_schema.type_name(message.name)
      case_arm(
        pattern: "client_message." <> name <> "(message:)",
        head: variant,
        arguments: [
          message_schema.type_name(feature.0)
          <> "("
          <> asked_module_name(feature.0)
          <> "."
          <> name
          <> "(message:))",
        ],
      )
    })
  })
}

/// The function that says which messages the unit sends with the player's own
/// facts alone, from their entries' `own_facts_alone`. Any other carries the
/// unit's picture, so an entry that says nothing costs work and hides no unit.
fn own_facts_function(
  features: List(#(String, List(Message))),
) -> List(String) {
  list.flatten([
    wrap(
      "///",
      "Whether the unit sends this message on with the player's own facts alone, with no unit of its picture: its entry says `own_facts_alone`.",
    ),
    ["pub fn own_facts_alone(request: AfterUnit) -> Bool {"],
    ["  case request {"],
    list.flat_map(features, fn(feature) {
      list.flat_map(feature.1, fn(message) {
        case message.route {
          Some(route) ->
            value_arm(
              pattern: message_schema.type_name(feature.0)
                <> "("
                <> asked_module_name(feature.0)
                <> "."
                <> message_schema.type_name(message.name)
                <> "(..))",
              value: case route.own_facts_alone {
                True -> "True"
                False -> "False"
              },
            )
          None -> []
        }
      })
    }),
    ["  }", "}", ""],
  ])
}

/// A case arm `pattern -> value` as `gleam format` lays it out: on one line when
/// it fits, else with the value alone on the next line.
fn value_arm(pattern pattern: String, value value: String) -> List(String) {
  let one = "    " <> pattern <> " -> " <> value
  case string.length(one) <= width {
    True -> [one]
    False -> ["    " <> pattern <> " ->", "      " <> value]
  }
}

fn fact_list(reads: List(Fact)) -> String {
  "[" <> string.join(list.map(reads, fact_name), ", ") <> "]"
}

/// The unit facts, the processes and, for each message that names its feature,
/// its number, the process that takes it, the feature's module and the facts it
/// reads.
fn route_types(messages: List(Message)) -> List(String) {
  list.flatten([
    ["/// A fact about the unit that a rule of the character reads."],
    ["pub type Fact {"],
    list.flat_map(facts, fn(fact) {
      list.append(wrap("  ///", fact.1), ["  " <> fact_name(fact.0)])
    }),
    ["}", ""],
    ["/// The process whose feature takes a message."],
    ["pub type Process {"],
    ["  /// The player's unit takes it."],
    ["  " <> process_name(message_schema.UnitProcess)],
    ["  /// The character takes it, after its unit."],
    ["  " <> process_name(message_schema.CharacterProcess)],
    ["}", ""],
    wrap(
      "///",
      "One message, the process that takes it, the path of its feature's module under `src/genesis_prime/` and the unit facts it reads.",
    ),
    [
      "pub type Route {",
      "  Route(message_id: Int, process: Process, module: String, reads: List(Fact))",
      "}",
      "",
    ],
    wrap(
      "///",
      "The messages that name their feature, which arrive inside 0x038C with the player in the world, in the schema's order.",
    ),
    ["pub const routes = ["],
    list.flat_map(messages, fn(message) {
      case message.route {
        Some(route) ->
          call(
            indent: 2,
            head: "Route",
            arguments: [
              hex_id(message.id),
              process_name(route.process),
              string_literal(route.module),
              fact_list(route.reads),
            ],
            tail: ",",
          )
        None -> []
      }
    }),
    ["]", ""],
  ])
}

/// The generated name of a process.
fn process_name(process: message_schema.Process) -> String {
  case process {
    message_schema.UnitProcess -> "UnitProcess"
    message_schema.CharacterProcess -> "CharacterProcess"
  }
}

/// The unit facts, each with what its variant says of it.
const facts = [
  #(message_schema.PictureFact, "The units the player has in view."),
  #(message_schema.LifeFact, "Whether the player is alive, and how."),
  #(message_schema.PlaceFact, "Where the player is."),
  #(
    message_schema.ControlFact,
    "What controls the player's own unit: whether the client moves it, and the crowd control states it is held in.",
  ),
]

/// The generated name of a unit fact.
fn fact_name(fact: Fact) -> String {
  case fact {
    message_schema.PictureFact -> "PictureFact"
    message_schema.LifeFact -> "LifeFact"
    message_schema.PlaceFact -> "PlaceFact"
    message_schema.ControlFact -> "ControlFact"
  }
}

/// The side whose messages a dispatch module reads by number.
type Side {
  /// What the client sends: the messages that travel client to server or
  /// either way, which the server's rules read.
  ClientSends
  /// What the server sends: the messages that travel server to client or
  /// either way, which the recording dump reads back.
  ServerSends
}

/// The words that differ between the two dispatch modules.
type SideText {
  SideText(
    type_name: String,
    sender: String,
    head: String,
    left_out: message_schema.Direction,
  )
}

fn side_text(side: Side) -> SideText {
  case side {
    ClientSends ->
      SideText(
        type_name: "ClientMessage",
        sender: "the client",
        head: "Every message the client sends, by its number: a variant for each message of the schema that travels client to server or either way, `decode` to read a body by its message's number, `encode` to write it back, `message_id` to give its number, `name` to give its name in the schema and `inner_frame` to give the whole frame it carries in its body, if any. A number no such message has is reported as unknown.",
        left_out: message_schema.ServerToClient,
      )
    ServerSends ->
      SideText(
        type_name: "ServerMessage",
        sender: "the server",
        head: "Every message the server sends, by its number, for reading back what a server wrote: a variant for each message of the schema that travels server to client or either way, `decode` to read a body by its message's number and `name` to give its name in the schema. A number several messages share is read by each in turn, the messages that fix a field of their own before those that fix none and each kind in the schema's order, and the first that reads the body is the message. A number no such message has is reported as unknown.",
        left_out: message_schema.ClientToServer,
      )
  }
}

/// The module that reads every message one side sends by its number: a variant
/// for each message that travels from that side or either way, in the schema's
/// order, the decoder that picks a body's decoder by its message's number, and
/// each message's name. The client's module also writes a message back and
/// gives its number, which the server's rules use.
fn dispatch_module(messages: List(Message), side: Side) -> String {
  let text = side_text(side)
  let sent = sent_by(messages, side)
  let by_number = numbered_groups(sent)
  let shares_a_number =
    list.any(by_number, fn(group) { list.length(group.1) > 1 })
  let result_import = case shares_a_number {
    True -> ["import gleam/result"]
    False -> []
  }
  let bit_stream_types = case side {
    ClientSends -> ["DecodeError", "EncodeError"]
    ServerSends -> ["DecodeError"]
  }
  let module_imports =
    sorted_message_imports(
      bit_stream: bit_stream_import(bit_stream_types),
      messages: list.map(sent, message_import),
    )
  let error_type = text.type_name <> "Error"
  let writing = case side {
    ClientSends ->
      list.append(
        client_writing(sent, text.type_name),
        client_frames(sent, text.type_name),
      )
    ServerSends -> []
  }
  let option_import = case side {
    ClientSends -> ["import gleam/option.{type Option, None, Some}"]
    ServerSends -> []
  }
  lines_to_text(
    list.flatten([
      header(wrap("////", text.head)),
      module_imports,
      option_import,
      result_import,
      [""],
      wrap(
        "///",
        "A message "
          <> text.sender
          <> " sends, decoded: one variant for each message.",
      ),
      ["pub type " <> text.type_name <> " {"],
      list.map(sent, holding_variant),
      ["}", ""],
      ["/// Why a body is not a message " <> text.sender <> " sends."],
      ["pub type " <> error_type <> " {"],
      ["  /// No message " <> text.sender <> " sends has this number."],
      ["  UnknownMessage(message_id: Int)"],
      ["  /// The body is not the message its number names."],
      ["  Malformed(message_id: Int, error: DecodeError)"],
      ["}", ""],
      wrap(
        "///",
        "The message a body holds, read by the decoder of the message its number names.",
      ),
      function_head(
        name: "decode",
        parameters: ["message_id message_id: Int", "body body: BitArray"],
        returns: "Result(" <> text.type_name <> ", " <> error_type <> ")",
      ),
      ["  case message_id {"],
      list.flat_map(by_number, decode_arm),
      ["    _ -> Error(UnknownMessage(message_id:))", "  }", "}", ""],
      writing,
      ["/// The name of a message in the schema."],
      ["pub fn name(message: " <> text.type_name <> ") -> String {"],
      ["  case message {"],
      list.map(sent, fn(message) {
        "    "
        <> message_schema.type_name(message.name)
        <> "(..) -> \""
        <> message.name
        <> "\""
      }),
      ["  }", "}", ""],
      [
        "fn decoded(",
        "  body: BitArray,",
        "  message_id: Int,",
        "  decode: fn(BitArray) -> Result(message, DecodeError),",
        "  variant: fn(message) -> " <> text.type_name <> ",",
        ") -> Result(" <> text.type_name <> ", " <> error_type <> ") {",
        "  case decode(body) {",
        "    Ok(message) -> Ok(variant(message))",
        "    Error(error) -> Error(Malformed(message_id:, error:))",
        "  }",
        "}",
      ],
    ]),
  )
}

/// The messages that travel from the side or either way, in the schema's order.
fn sent_by(messages: List(Message), side: Side) -> List(Message) {
  let left_out = side_text(side).left_out
  list.filter(messages, fn(message) { message.direction != left_out })
}

/// The import of a message's type, keyed by its module for
/// `sorted_message_imports`.
fn message_import(message: Message) -> #(String, List(String)) {
  #(
    message.name,
    type_import(
      module: message.name,
      type_name: message_schema.type_name(message.name),
    ),
  )
}

/// A variant named as the message it holds.
fn holding_variant(message: Message) -> String {
  let name = message_schema.type_name(message.name)
  "  " <> name <> "(message: " <> name <> ")"
}

/// The client's `encode` and `message_id`, which the server's rules use.
fn client_writing(sent: List(Message), type_name: String) -> List(String) {
  list.flatten([
    wrap(
      "///",
      "The bytes of a message's body, or the first field that cannot be written.",
    ),
    function_head(
      name: "encode",
      parameters: ["message: " <> type_name],
      returns: "Result(BitArray, EncodeError)",
    ),
    ["  case message {"],
    list.flat_map(sent, fn(message) {
      case_arm(
        pattern: message_schema.type_name(message.name) <> "(message:)",
        head: message.name <> ".encode",
        arguments: ["message"],
      )
    }),
    ["  }", "}", ""],
    ["/// The number of a message."],
    ["pub fn message_id(message: " <> type_name <> ") -> Int {"],
    ["  case message {"],
    list.map(sent, fn(message) {
      "    "
      <> message_schema.type_name(message.name)
      <> "(..) -> "
      <> message.name
      <> ".message_id"
    }),
    ["  }", "}", ""],
  ])
}

/// The message's field that holds a whole frame, when its schema entry has one.
fn frame_field(message: Message) -> Result(Field, Nil) {
  list.find(message.fields, message_schema.is_whole_frame)
}

/// The client's `inner_frame`, which the recording tool uses: an arm for each
/// message with a `whole_frame` field, which gives it, then one arm that names
/// every other message, so no catch-all answers for a new one.
fn client_frames(sent: List(Message), type_name: String) -> List(String) {
  let framed =
    list.flat_map(sent, fn(message) {
      case frame_field(message) {
        Ok(field) ->
          case_arm(
            pattern: message_schema.type_name(message.name) <> "(message:)",
            head: "Some",
            arguments: ["message." <> field.name],
          )
        Error(Nil) -> []
      }
    })
  let bare =
    list.filter_map(sent, fn(message) {
      case frame_field(message) {
        Ok(_) -> Error(Nil)
        Error(Nil) -> Ok(message_schema.type_name(message.name) <> "(..)")
      }
    })
  list.flatten([
    ["/// The whole frame a message carries in its body."],
    function_head(
      name: "inner_frame",
      parameters: ["message: " <> type_name],
      returns: "Option(BitArray)",
    ),
    ["  case message {"],
    framed,
    alternatives_arm(patterns: bare, body: "None"),
    ["  }", "}", ""],
  ])
}

/// A case arm over alternative patterns as `gleam format` lays it out: on one
/// line when it fits, else a pattern to a line. No patterns make no arm.
fn alternatives_arm(
  patterns patterns: List(String),
  body body: String,
) -> List(String) {
  let arm = fn(between) {
    "    " <> string.join(patterns, between) <> " -> " <> body
  }
  case patterns, string.length(arm(" | ")) <= width {
    [], _ -> []
    _, True -> [arm(" | ")]
    _, False -> [arm("\n    | ")]
  }
}

/// The messages by number, each number once, in the order the schema first
/// names it. A number's messages are in the order a reader tries them: those
/// that fix a field of their own first, since a message with no fixed field
/// reads any body its layout fits, then the others, each kind in the schema's
/// order.
fn numbered_groups(messages: List(Message)) -> List(#(Int, List(Message))) {
  list.fold(messages, [], fn(groups, message) {
    case list.key_find(groups, message.id) {
      Ok(found) ->
        list.key_set(groups, message.id, list.append(found, [message]))
      Error(Nil) -> list.append(groups, [#(message.id, [message])])
    }
  })
  |> list.map(fn(group) {
    let #(fixed, open) = list.partition(group.1, fixes_a_field)
    #(group.0, list.append(fixed, open))
  })
}

/// Whether the message has a field whose value the schema fixes, which its
/// decoder checks: a field the generated type does not hold.
fn fixes_a_field(message: Message) -> Bool {
  list.any(message.fields, fn(field) {
    case field.kind {
      message_schema.Constant(..) -> True
      _ -> False
    }
  })
}

/// The case arm that decodes a number's body: by its one message, or by each
/// of the messages that share it in turn, the first that reads it winning.
fn decode_arm(group: #(Int, List(Message))) -> List(String) {
  let arguments = fn(message: Message) {
    [
      "body",
      "message_id",
      message.name <> ".decode",
      message_schema.type_name(message.name),
    ]
  }
  case group.1 {
    [] -> []
    [only] ->
      case_arm(
        pattern: hex_id(group.0),
        head: "decoded",
        arguments: arguments(only),
      )
    [first, ..others] ->
      list.flatten([
        ["    " <> hex_id(group.0) <> " ->"],
        call(indent: 6, head: "decoded", arguments: arguments(first), tail: ""),
        list.flat_map(others, fn(other) {
          list.flatten([
            ["      |> result.lazy_or(fn() {"],
            call(
              indent: 8,
              head: "decoded",
              arguments: arguments(other),
              tail: "",
            ),
            ["      })"],
          ])
        }),
      ])
  }
}

/// A case arm `pattern -> call` as `gleam format` lays it out: on one line when
/// it fits, with the call alone on the next line, or with the call's arguments
/// one to a line.
fn case_arm(
  pattern pattern: String,
  head head: String,
  arguments arguments: List(String),
) -> List(String) {
  let inner = head <> "(" <> string.join(arguments, ", ") <> ")"
  let one = "    " <> pattern <> " -> " <> inner
  case string.length(one) <= width, string.length("      " <> inner) <= width {
    True, _ -> [one]
    False, True -> ["    " <> pattern <> " ->", "      " <> inner]
    False, False ->
      list.flatten([
        ["    " <> pattern <> " ->"],
        call(indent: 6, head:, arguments:, tail: ""),
      ])
  }
}

/// The types of named values the schema's fields use, each once, in the order
/// the fields first use them.
fn values_types(schema: Schema) -> List(NamedValues) {
  list.append(
    list.flat_map(schema.messages, fn(message) { message.fields }),
    list.flat_map(schema.records, fn(record) { record.fields }),
  )
  |> list.filter_map(fn(field) {
    option.to_result(message_schema.named_values(field:), Nil)
  })
  |> list.unique
}

/// The name of the module of a type of named values: the type's name in snake
/// case.
fn values_module(named_values: NamedValues) -> String {
  string.to_graphemes(named_values.type_name)
  |> list.index_map(fn(letter, index) {
    case letter != string.lowercase(letter) && index > 0 {
      True -> "_" <> string.lowercase(letter)
      False -> string.lowercase(letter)
    }
  })
  |> string.concat
}

/// The module of a type of named values: the type with a case for each value
/// and `Other` for any value the schema does not name, and the two functions
/// the codecs use to write and read it as a number.
fn values_module_text(named_values: NamedValues) -> String {
  let type_name = named_values.type_name
  let head =
    wrap(
      "////",
      "The values of "
        <> type_name
        <> " that `schema.toml` names, each with the evidence for its meaning, and `Other` for any value it does not name.",
    )
  lines_to_text(
    list.flatten([
      header(head),
      wrap("///", "The values of a field, as the client's code names them."),
      ["pub type " <> type_name <> " {"],
      list.flat_map(named_values.values, fn(value) {
        let evidence = case value.evidence {
          Some(key) -> ", the fact file's `" <> key <> "`"
          None -> ""
        }
        list.flatten([
          wrap(
            "  ///",
            "The value " <> int.to_string(value.value) <> evidence <> ".",
          ),
          ["  " <> message_schema.type_name(value.name)],
        ])
      }),
      ["  /// A value the schema does not name.", "  Other(Int)", "}", ""],
      ["/// The number the encoder writes for a value."],
      function_head(
        name: "to_value",
        parameters: ["value: " <> type_name],
        returns: "Int",
      ),
      ["  case value {"],
      list.map(named_values.values, fn(value) {
        "    "
        <> message_schema.type_name(value.name)
        <> " -> "
        <> int.to_string(value.value)
      }),
      ["    Other(number) -> number", "  }", "}", ""],
      ["/// The value for a number the decoder read."],
      function_head(
        name: "from_value",
        parameters: ["number: Int"],
        returns: type_name,
      ),
      ["  case number {"],
      list.map(named_values.values, fn(value) {
        "    "
        <> int.to_string(value.value)
        <> " -> "
        <> message_schema.type_name(value.name)
      }),
      ["    other -> Other(other)", "  }", "}"],
    ]),
  )
}

fn header(description: List(String)) -> List(String) {
  list.flatten([
    [
      generated_marker <> " by `tools/generate_messages`;",
      "//// never edited by hand.",
      "////",
    ],
    description,
    [""],
  ])
}

/// The import lines: the `gap` module when the `gaps` list is not empty, the bit stream module
/// with the types the code names, each record module an array field reads, and
/// `gleam/result`.
fn imports(
  fields fields: List(Field),
  gaps gaps: List(Gap),
  types types: List(String),
) -> List(String) {
  let uses_endpoint =
    list.any(fields, fn(field) { field.kind == message_schema.Endpoint })
  let named = case uses_endpoint {
    True -> ["Endpoint", ..types]
    False -> types
  }
  let modules =
    list.filter_map(fields, fn(field) {
      case field.kind, message_schema.named_values(field:) {
        message_schema.ArrayOfRecord(record:, ..), _
        | message_schema.ArrayOfRecordCountedBy(record:, ..), _
        | message_schema.ArrayOfRecordCountedByField(record:, ..), _
        | message_schema.OneRecord(record:), _
        -> Ok(#(record, message_schema.type_name(record)))
        _, Some(named_values) ->
          Ok(#(values_module(named_values), named_values.type_name))
        _, None -> Error(Nil)
      }
    })
    |> list.unique
    |> list.sort(fn(first, second) { string.compare(first.0, second.0) })
  let module_imports =
    list.map(modules, fn(module) {
      #(module.0, type_import(module: module.0, type_name: module.1))
    })
  let gap_import = case gaps {
    [] -> []
    [_, ..] -> ["import genesis_prime/data/gap"]
  }
  list.flatten([
    gap_import,
    sorted_message_imports(
      bit_stream: bit_stream_import(named),
      messages: module_imports,
    ),
    ["import gleam/result", ""],
  ])
}

/// The `gaps` function of a message or record: one `gap.Entry` for each `Gap`, in
/// the order the schema lists them, each on one line when it fits and else one
/// argument to a line, as `gleam format` lays it out. None when the list is
/// empty.
fn gaps_function(gaps: List(Gap), subject: String) -> List(String) {
  case gaps {
    [] -> []
    [_, ..] ->
      list.flatten([
        [
          "",
          "/// What this "
            <> subject
            <> "'s codec leaves unhandled, which the coverage measure prints.",
          "pub fn gaps() -> List(gap.Entry) {",
          "  [",
        ],
        list.flat_map(gaps, fn(gap) {
          call(
            indent: 4,
            head: "gap.Entry",
            arguments: [
              "area: " <> string_literal(gap.area),
              "missing: " <> string_literal(gap.missing),
            ],
            tail: ",",
          )
        }),
        ["  ]", "}"],
      ])
  }
}

/// A text as a Gleam string literal.
fn string_literal(text: String) -> String {
  "\"" <> string.replace(table_rows.escaped(text), "\"", "\\\"") <> "\""
}

/// The imports of the bit stream module and the message modules in the order
/// `gleam format` keeps them: by their modules' names.
fn sorted_message_imports(
  bit_stream bit_stream: List(String),
  messages messages: List(#(String, List(String))),
) -> List(String) {
  [#("bit_stream", bit_stream), ..messages]
  |> list.sort(fn(first, second) { string.compare(first.0, second.0) })
  |> list.flat_map(fn(entry) { entry.1 })
}

/// The import of the bit stream module with the types the code names, on one
/// line when it fits and else one type to a line.
fn bit_stream_import(types: List(String)) -> List(String) {
  let sorted = list.sort(types, string.compare)
  let items = string.join(list.map(sorted, fn(name) { "type " <> name }), ", ")
  let line = "import genesis_prime/data/message/bit_stream.{" <> items <> "}"
  // `gleam format` keeps the import whole when it fits without its last brace.
  case string.length(line) - 1 > width {
    True -> [
      "import genesis_prime/data/message/bit_stream.{",
      "  " <> items <> ",",
      "}",
    ]
    False -> [line]
  }
}

/// The import of one type from a message module, as `gleam format` lays it
/// out: on one line when it fits, else with the type on a line of its own.
fn type_import(
  module module: String,
  type_name type_name: String,
) -> List(String) {
  let path = "import genesis_prime/data/message/" <> module <> ".{"
  let item = "type " <> type_name
  // `gleam format` keeps the import whole when it fits without its last brace.
  case string.length(path <> item) <= width {
    True -> [path <> item <> "}"]
    False -> [path, "  " <> item <> ",", "}"]
  }
}

fn type_declaration(type_name: String, fields: List(Field)) -> List(String) {
  let declaration = case message_schema.held(fields) {
    [] -> ["  " <> type_name]
    held_fields ->
      case
        list.any(held_fields, fn(field) {
          option.is_some(field.safe_by) || option.is_some(field.open)
        })
      {
        True -> documented_fields(type_name, held_fields)
        False ->
          call(
            indent: 2,
            head: type_name,
            arguments: list.map(held_fields, fn(field) {
              field.name <> ": " <> field_type(field)
            }),
            tail: "",
          )
      }
  }
  list.flatten([["pub type " <> type_name <> " {"], declaration, ["}"]])
}

/// The variant with one field to a line, each field with an `open` carrying a
/// doc with its question and each field with a `safe_by` a doc that names the
/// fact that shows its value is safe.
fn documented_fields(type_name: String, fields: List(Field)) -> List(String) {
  list.flatten([
    ["  " <> type_name <> "("],
    list.flat_map(fields, fn(field) {
      list.flatten([
        open_doc(field),
        safe_by_doc(field),
        ["    " <> field.name <> ": " <> field_type(field) <> ","],
      ])
    }),
    ["  )"],
  ])
}

fn open_doc(field: Field) -> List(String) {
  case field.open {
    Some(question) -> wrap("    ///", "Open: " <> question)
    None -> []
  }
}

fn safe_by_doc(field: Field) -> List(String) {
  case field.safe_by {
    Some(fact) ->
      wrap(
        "    ///",
        "Safe by `"
          <> fact
          <> "`: the client's code gives this field no use the server needs, and that fact shows its value is safe.",
      )
    None -> []
  }
}

fn field_type(field: Field) -> String {
  case message_schema.named_values(field:) {
    Some(named_values) -> named_values.type_name
    None -> kind_type(field.kind)
  }
}

fn kind_type(kind: Kind) -> String {
  case kind {
    message_schema.Unsigned(..)
    | message_schema.UnsignedBelow(..)
    | message_schema.HalfFloatAtLeast(..)
    | message_schema.Float32 -> "Int"
    message_schema.WideText
    | message_schema.CountedWideText(..)
    | message_schema.CountedWideTextWithoutTerminator(..) -> "String"
    message_schema.WideUnits -> "List(Int)"
    message_schema.Guid
    | message_schema.RawBytes(..)
    | message_schema.WholeFrame -> "BitArray"
    message_schema.Endpoint -> "Endpoint"
    message_schema.ArrayOfWideText(..) -> "List(String)"
    message_schema.OneRecord(record:) -> message_schema.type_name(record)
    message_schema.ArrayOfRecord(record:, ..)
    | message_schema.ArrayOfRecordCountedBy(record:, ..)
    | message_schema.ArrayOfRecordCountedByField(record:, ..) ->
      "List(" <> message_schema.type_name(record) <> ")"
    message_schema.ArrayOfUnsigned(..)
    | message_schema.ArrayOfFloat32(..)
    | message_schema.UnsignedArrayCountedBy(..)
    | message_schema.UnsignedArrayCountedByField(..) -> "List(Int)"
    message_schema.Constant(..) -> "Int"
  }
}

/// The pipeline step that writes a field of the value held in `owner`.
fn write_step(
  field: Field,
  owner: String,
  fields: List(Field),
) -> List(String) {
  let name = "\"" <> field.name <> "\""
  let value = case message_schema.named_values(field:) {
    Some(named_values) ->
      values_module(named_values)
      <> ".to_value("
      <> owner
      <> "."
      <> field.name
      <> ")"
    None -> owner <> "." <> field.name
  }
  let #(function, arguments) = case field.kind {
    message_schema.Unsigned(bits:, ..) ->
      case message_schema.counted_array(fields:, name: field.name) {
        Ok(counted) -> #("write_length", [
          name,
          owner <> "." <> counted.name,
          int.to_string(bits),
        ])
        Error(Nil) -> #("write_unsigned", [name, value, int.to_string(bits)])
      }
    message_schema.UnsignedBelow(bits:, limit:) -> #("write_unsigned_below", [
      name,
      value,
      int.to_string(bits),
      int.to_string(limit),
    ])
    message_schema.HalfFloatAtLeast(minimum:) -> #("write_half_float_at_least", [
      name,
      value,
      float.to_string(minimum),
    ])
    message_schema.OneRecord(record:) -> #(record <> ".write", [value])
    message_schema.Float32 -> #("write_float32_bits", [name, value])
    message_schema.WideText -> #("write_wide_text", [name, value])
    message_schema.WideUnits -> #("write_wide_units", [name, value])
    message_schema.CountedWideText(max_units:) -> #("write_counted_wide_text", [
      name,
      value,
      int.to_string(max_units),
    ])
    message_schema.CountedWideTextWithoutTerminator(max_units:) -> #(
      "write_counted_wide_text_without_terminator",
      [name, value, int.to_string(max_units)],
    )
    message_schema.Guid -> #("write_guid", [name, value])
    message_schema.Endpoint -> #("write_endpoint", [name, value])
    message_schema.RawBytes(count:) -> #("write_raw_bytes", [
      name,
      value,
      int.to_string(count),
    ])
    message_schema.WholeFrame -> #("write_whole_frame", [name, value])
    message_schema.ArrayOfWideText(count_bits:) -> #("write_wide_texts", [
      name,
      value,
      int.to_string(count_bits),
    ])
    message_schema.ArrayOfRecord(count_bits:, record:) -> #("write_array", [
      name,
      value,
      int.to_string(count_bits),
      record <> ".write",
    ])
    message_schema.ArrayOfUnsigned(count_bits:, bits:) -> #(
      "write_unsigned_array",
      [name, value, int.to_string(count_bits), int.to_string(bits)],
    )
    message_schema.ArrayOfFloat32(count_bits:) -> #("write_float32_array", [
      name,
      value,
      int.to_string(count_bits),
    ])
    message_schema.UnsignedArrayCountedBy(counted_by:, bits:) -> #(
      "write_unsigned_array_like",
      [name, value, owner <> "." <> counted_by, int.to_string(bits)],
    )
    message_schema.ArrayOfRecordCountedBy(counted_by:, record:) -> #(
      "write_array_like",
      [name, value, owner <> "." <> counted_by, record <> ".write"],
    )
    message_schema.UnsignedArrayCountedByField(bits:, ..) -> #(
      "write_unsigned_array_like",
      [name, value, value, int.to_string(bits)],
    )
    message_schema.ArrayOfRecordCountedByField(record:, ..) -> #(
      "write_array_like",
      [name, value, value, record <> ".write"],
    )
    message_schema.Constant(bits:, value: constant) -> #("write_constant", [
      name,
      int.to_string(constant),
      int.to_string(bits),
    ])
  }
  let head = case field.kind {
    message_schema.OneRecord(..) -> "|> " <> function
    _ -> "|> bit_stream." <> function
  }
  call(indent: 2, head:, arguments:, tail: "")
}

/// The `use` line that reads a field and binds it with the reader after it.
fn read_step(field: Field) -> List(String) {
  let #(function, arguments) = case field.kind {
    message_schema.Unsigned(bits:, ..) -> #("read_unsigned", [
      "reader",
      int.to_string(bits),
    ])
    message_schema.UnsignedBelow(bits:, limit:) -> #("read_unsigned_below", [
      "reader",
      "\"" <> field.name <> "\"",
      int.to_string(bits),
      int.to_string(limit),
    ])
    message_schema.HalfFloatAtLeast(minimum:) -> #("read_half_float_at_least", [
      "reader",
      "\"" <> field.name <> "\"",
      float.to_string(minimum),
    ])
    message_schema.OneRecord(record:) -> #(record <> ".read", ["reader"])
    message_schema.Float32 -> #("read_float32_bits", ["reader"])
    message_schema.WideText -> #("read_wide_text", ["reader"])
    message_schema.WideUnits -> #("read_wide_units", ["reader"])
    message_schema.CountedWideText(max_units:) -> #("read_counted_wide_text", [
      "reader",
      int.to_string(max_units),
    ])
    message_schema.CountedWideTextWithoutTerminator(max_units:) -> #(
      "read_counted_wide_text_without_terminator",
      ["reader", int.to_string(max_units)],
    )
    message_schema.Guid -> #("read_guid", ["reader"])
    message_schema.Endpoint -> #("read_endpoint", ["reader"])
    message_schema.RawBytes(count:) -> #("read_raw_bytes", [
      "reader",
      int.to_string(count),
    ])
    message_schema.WholeFrame -> #("read_whole_frame", ["reader"])
    message_schema.ArrayOfWideText(count_bits:) -> #("read_wide_texts", [
      "reader",
      int.to_string(count_bits),
    ])
    message_schema.ArrayOfRecord(count_bits:, record:) -> #("read_array", [
      "reader",
      int.to_string(count_bits),
      record <> ".read",
    ])
    message_schema.ArrayOfUnsigned(count_bits:, bits:) -> #(
      "read_unsigned_array",
      ["reader", int.to_string(count_bits), int.to_string(bits)],
    )
    message_schema.ArrayOfFloat32(count_bits:) -> #("read_float32_array", [
      "reader",
      int.to_string(count_bits),
    ])
    message_schema.UnsignedArrayCountedBy(counted_by:, bits:) -> #(
      "read_unsigned_array_like",
      ["reader", counted_by, int.to_string(bits)],
    )
    message_schema.ArrayOfRecordCountedBy(counted_by:, record:) -> #(
      "read_array_like",
      ["reader", counted_by, record <> ".read"],
    )
    message_schema.UnsignedArrayCountedByField(count_field:, bits:) -> #(
      "read_unsigned_array_counted",
      ["reader", count_field, int.to_string(bits)],
    )
    message_schema.ArrayOfRecordCountedByField(count_field:, record:) -> #(
      "read_array_counted",
      ["reader", count_field, record <> ".read"],
    )
    message_schema.Constant(bits:, value:) -> #("read_constant", [
      "reader",
      "\"" <> field.name <> "\"",
      int.to_string(bits),
      int.to_string(value),
    ])
  }
  let pattern = case field.kind {
    message_schema.Constant(..) -> "reader"
    _ -> "#(" <> field.name <> ", reader)"
  }
  let read =
    use_line(
      pattern:,
      call_head: case field.kind {
        message_schema.OneRecord(..) -> function
        _ -> "bit_stream." <> function
      },
      arguments:,
    )
  case message_schema.named_values(field:) {
    Some(named_values) ->
      list.append(read, [
        "  let "
        <> field.name
        <> " = "
        <> values_module(named_values)
        <> ".from_value("
        <> field.name
        <> ")",
      ])
    None -> read
  }
}

fn read_steps(fields: List(Field)) -> List(String) {
  list.flat_map(fields, read_step)
}

fn decode_body(fields: List(Field), type_name: String) -> List(String) {
  case fields {
    [] -> [
      "  bit_stream.new_reader(body)",
      "  |> bit_stream.finish_reading",
      "  |> result.replace(" <> type_name <> ")",
    ]
    _ ->
      list.flatten([
        ["  let reader = bit_stream.new_reader(body)"],
        read_steps(fields),
        ["  use Nil <- result.try(bit_stream.finish_reading(reader))"],
        construct(fields, type_name),
      ])
  }
}

/// `Ok(Name(field:, ..))`, on one line when it fits. `gleam format` keeps a
/// line of this shape whole at 81 characters, one over the width.
fn construct(fields: List(Field), type_name: String) -> List(String) {
  let labels =
    list.map(message_schema.held(fields), fn(field) { field.name <> ":" })
  let one = "  Ok(" <> type_name <> "(" <> string.join(labels, ", ") <> "))"
  case string.length(one) <= width + 1 {
    True -> [one]
    False ->
      list.flatten([
        ["  Ok(" <> type_name <> "("],
        list.map(labels, fn(label) { "    " <> label <> "," }),
        ["  ))"],
      ])
  }
}

/// `Ok(#(Name(field:, ..), reader))`, on one line when it fits. `gleam format`
/// keeps a line of this shape whole at 81 characters, one over the width.
fn construct_with_reader(
  fields: List(Field),
  type_name: String,
) -> List(String) {
  let labels =
    list.map(message_schema.held(fields), fn(field) { field.name <> ":" })
  let one =
    "  Ok(#(" <> type_name <> "(" <> string.join(labels, ", ") <> "), reader))"
  case string.length(one) <= width + 1 {
    True -> [one]
    False ->
      list.flatten([
        ["  Ok(#("],
        call(indent: 4, head: type_name, arguments: labels, tail: ","),
        ["    reader,", "  ))"],
      ])
  }
}

/// A call on one line when it fits, else one argument to a line.
fn call(
  indent indent: Int,
  head head: String,
  arguments arguments: List(String),
  tail tail: String,
) -> List(String) {
  let margin = string.repeat(" ", indent)
  let one = margin <> head <> "(" <> string.join(arguments, ", ") <> ")" <> tail
  case string.length(one) <= width {
    True -> [one]
    False ->
      list.flatten([
        [margin <> head <> "("],
        list.map(arguments, fn(argument) { margin <> "  " <> argument <> "," }),
        [margin <> ")" <> tail],
      ])
  }
}

/// A `use pattern <- result.try(call(arguments))` as `gleam format` lays it
/// out: on one line when the line without its last parenthesis fits, with the
/// call alone on the next line, or with the call's arguments one to a line.
fn use_line(
  pattern pattern: String,
  call_head call_head: String,
  arguments arguments: List(String),
) -> List(String) {
  let inner = call_head <> "(" <> string.join(arguments, ", ") <> ")"
  let one = "  use " <> pattern <> " <- result.try(" <> inner <> ")"
  let hugging = "  use " <> pattern <> " <- result.try(" <> call_head <> "("
  case string.length(one) <= width + 1, string.length(hugging) <= width {
    True, _ -> [one]
    False, True ->
      list.flatten([
        [hugging],
        list.map(arguments, fn(argument) { "    " <> argument <> "," }),
        ["  ))"],
      ])
    False, False -> [
      "  use " <> pattern <> " <- result.try(",
      "    " <> inner <> ",",
      "  )",
    ]
  }
}

/// A public function's first line, its parameters one to a line when they do
/// not fit.
fn function_head(
  name name: String,
  parameters parameters: List(String),
  returns returns: String,
) -> List(String) {
  let one =
    "pub fn "
    <> name
    <> "("
    <> string.join(parameters, ", ")
    <> ") -> "
    <> returns
    <> " {"
  case string.length(one) <= width {
    True -> [one]
    False ->
      list.flatten([
        ["pub fn " <> name <> "("],
        list.map(parameters, fn(parameter) { "  " <> parameter <> "," }),
        [") -> " <> returns <> " {"],
      ])
  }
}

/// Fills lines up to the width, each starting with the prefix.
fn wrap(prefix: String, text: String) -> List(String) {
  let words = string.split(text, " ")
  let #(lines, last) =
    list.fold(words, #([], prefix), fn(state, word) {
      let #(lines, current) = state
      let next = current <> " " <> word
      case string.length(next) > width && current != prefix {
        True -> #([current, ..lines], prefix <> " " <> word)
        False -> #(lines, next)
      }
    })
  list.reverse([last, ..lines])
}

fn lines_to_text(lines: List(String)) -> String {
  string.join(lines, "\n") <> "\n"
}

fn hex_id(id: Int) -> String {
  "0x" <> string.pad_start(int.to_base16(id), 4, "0")
}
