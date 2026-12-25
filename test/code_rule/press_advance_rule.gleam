//// The press-advance rule: a test that writes to a connection and then advances the driven
//// clock, with no read of that connection between, lets the server's answer race the clock:
//// on a loaded runner the answer arrives after the timer fires, and what the test reads
//// differs from run to run (`game_wire_support.read_settled` reads the connection until the
//// participants are quiet, so the answer is in before the clock moves).
////
//// ```
//// every function of `test` and `dev` ──► its steps: each call, in source order
////        │
////        ▼ summaries, each made after those of the functions it calls
//// seeds ──► `mug.send` of a connection's socket: writes it
////           `mug.receive`, `mug.receive_exact`, `v.env.reading(game, ..)`: read it
////           `driven_time.advance`, `v.env.advance(..)`: advance the clock
//// a function's summary: its last effect on each parameter (a write, a read, or none),
////                       and whether it advances the clock
////        │
////        ▼ each function of a test file, its steps in order
//// state: the connections written and not read since ──► at an advance, each is a breach
//// ```
////
//// - A connection is a variable (`first`), or a field of one (`pair.first`, `bot.game`); the
////   socket of a connection stands for the connection, so `mug.send(game.socket, ..)` writes
////   `game`. A shorthand label `game:` names the variable `game`.
//// - A call writes or reads the variables it is given for the parameters its function's
////   summary writes or reads, and the fields of them (`bot.game` for a `bot` given); the call
////   and the function are matched by label, or by place for an argument without one. A
////   function that writes and then reads a parameter reads it; one that reads and then writes
////   ends unread, so it is a writer.
//// - The bots' `Env` holds the clock and the read as functions: a call of the field `advance`
////   or `reading` of the field `env` of a variable is the seed of that name, and a call of a
////   parameter typed `Reading` is a read of the connection it is given first.
//// - A call of a function that advances the clock is an advance, except for the
////   connections it is given and their fields: its own body is judged on them.
//// - A connection written and not read since is a breach at each advance that follows,
////   whichever of the two is in a helper.
////
//// What the rule does not catch: steps are read in source order, so a branch and a closure
//// run later are read where they are written, and a capture `f(x, _)` is read where it is
//// written; a variable bound again to another connection keeps its name's state; a function
//// given as a value (`advance: bot.env.advance`) is no call, and nor is a read or an advance
//// inside a closure passed as an argument; a connection held in a list, or in a field of a
//// field (`bot.seat.game`, a tuple's element); a connection given by pipe (`game |> send`);
//// a call back into a function being summarised (a recursion) is read as no effect, and a
//// summary made inside a cycle is kept as made, so it can depend on the order the functions
//// are visited; and a helper that advances before it reads a connection it was given.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import code_rule/whole_server_rule
import glance
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string

/// The most sites the real tree may hold.
pub const most_rows = 0

/// A function as its module's name and its own.
type Key =
  #(String, String)

/// What a function does last to a connection.
type Effect {
  Writes
  Reads
}

/// What a seed function does to the connection it is given first.
const seeds = [
  #(#("mug", "send"), Writes),
  #(#("mug", "receive"), Reads),
  #(#("mug", "receive_exact"), Reads),
  #(env_reading, Reads),
]

/// The function that moves the driven clock.
const advance = #("support/driven_time", "advance")

/// The bot's `env.advance`, which the caller of the bot gives: the driven clock's `advance`.
const env_advance = #("env", "advance")

/// The bot's `env.reading`, which reads the connection it is given first.
const env_reading = #("env", "reading")

/// An argument of a call: the label it is given by and the connection it names.
type Argument {
  Argument(label: Option(String), connection: Option(String))
}

/// A call of a function the rule knows by name, and where it is written.
type Step {
  Step(offset: Int, callee: Key, arguments: List(Argument))
}

/// A function of a file: its parameters as label and name, and its steps in source order.
type Prepared {
  Prepared(
    file: SourceFile,
    key: Key,
    parameters: List(#(Option(String), String)),
    steps: List(Step),
  )
}

/// What a function does: its parameters as label and name, its last effect on each name it
/// touches, whether it advances the clock, and the sites in its own body.
type Summary {
  Summary(
    parameters: List(#(Option(String), String)),
    effects: Dict(String, Effect),
    advances: Bool,
    sites: List(Site),
  )
}

/// An advance with a connection written and unread: the advance's offset, the connection
/// and where it was written.
type Site {
  Site(advance: Int, connection: String, written: Int)
}

/// The scan of one function: the connections written and unread, with where, the last effect
/// on each, whether it advances, and the sites found.
type Scan {
  Scan(
    unread: Dict(String, Int),
    last: Dict(String, Effect),
    advances: Bool,
    sites: List(Site),
  )
}

/// Every place a function advances the clock while a connection it wrote to is unread, in
/// file and line order. The files are the repository's `test` and `dev`, and every function
/// of them is judged: the bots' functions run in the tests' driven time.
pub fn breaches(files files: List(SourceFile)) -> List(Breach) {
  let functions = list.flat_map(files, prepare)
  let summaries = summarise(functions:)
  functions
  |> list.flat_map(fn(function) {
    case dict.get(summaries, function.key) {
      Ok(summary) -> list.map(summary.sites, breach(function.file, _))
      Error(Nil) -> []
    }
  })
  |> list.sort(fn(a, b) {
    string.compare(a.path, b.path)
    |> order.break_tie(int.compare(a.line, b.line))
  })
}

fn breach(file: SourceFile, site: Site) -> Breach {
  Breach(
    path: file.path,
    line: syntax.line_of(file.text, site.advance),
    rule: "`"
      <> site.connection
      <> "` was written to at line "
      <> int.to_string(syntax.line_of(file.text, site.written))
      <> " and the clock advances here with no read of it between: read it first (for example with `game_wire_support.read_settled`)",
  )
}

/// Each function of the file with its steps: the calls whose function is a named one, in
/// the order written.
fn prepare(file: SourceFile) -> List(Prepared) {
  let name = whole_server_rule.module_of(file.path)
  let module = syntax.parse(file)
  list.map(module.functions, fn(definition) {
    let function = definition.definition
    let scope =
      whole_server_rule.scope_of(module_name: name, module:, function:)
    let readers = reading_parameters(function)
    let steps =
      syntax.calls(scope.alone)
      |> list.filter_map(fn(call) {
        use callee <- result.try(callee_of(call:, scope:, readers:))
        Ok(Step(
          offset: call.function.start,
          callee:,
          arguments: list.map(call.arguments, argument),
        ))
      })
      |> list.sort(fn(a, b) { int.compare(a.offset, b.offset) })
    Prepared(
      file:,
      key: #(name, function.name),
      parameters: list.map(function.parameters, fn(parameter) {
        #(parameter.label, case parameter.name {
          glance.Named(name) -> name
          glance.Discarded(name) -> name
        })
      }),
      steps:,
    )
  })
}

/// The names of the parameters typed `Reading` (the bots' `quest_bot.Reading`): a function
/// the caller gives to read the connection.
fn reading_parameters(function: glance.Function) -> List(String) {
  list.filter_map(function.parameters, fn(parameter) {
    case parameter.name, parameter.type_ {
      glance.Named(name), Some(glance.NamedType(name: "Reading", ..)) ->
        Ok(name)
      _, _ -> Error(Nil)
    }
  })
}

/// The function a call names: the module's own, an imported one, the bot's `env.advance` and
/// `env.reading`, or a parameter typed `Reading`, which reads as `env.reading` does.
fn callee_of(
  call call: syntax.Call,
  scope scope: whole_server_rule.Scope,
  readers readers: List(String),
) -> Result(Key, Nil) {
  case call.called {
    syntax.CalledThroughField(field: "env", label: "advance", ..) ->
      Ok(env_advance)
    syntax.CalledThroughField(field: "env", label: "reading", ..) ->
      Ok(env_reading)
    syntax.CalledByName(name:) ->
      case list.contains(readers, name) {
        True -> Ok(env_reading)
        False -> whole_server_rule.called_key(called: call.called, scope:)
      }
    called -> whole_server_rule.called_key(called:, scope:)
  }
}

/// An argument as its label and the connection it names: a variable, a field of one, or
/// the shorthand label's own name.
fn argument(field: glance.Field(glance.Expression)) -> Argument {
  case field {
    glance.ShorthandField(label:, ..) ->
      Argument(label: Some(label), connection: Some(label))
    glance.LabelledField(label:, item:, ..) ->
      Argument(label: Some(label), connection: connection_of(item))
    glance.UnlabelledField(item:) ->
      Argument(label: None, connection: connection_of(item))
  }
}

/// The connection an expression names: a variable, its socket (the connection itself), a
/// field of a variable written `variable.field`, or a record update of one (`Bot(..bot, at:)`
/// names the connection of `bot`: an update of the connection's own field is not seen).
fn connection_of(expression: glance.Expression) -> Option(String) {
  case expression {
    glance.RecordUpdate(record:, ..) -> connection_of(record)
    glance.Variable(name:, ..) -> Some(name)
    glance.FieldAccess(
      container: glance.Variable(name:, ..),
      label: "socket",
      ..,
    ) -> Some(name)
    glance.FieldAccess(container: glance.Variable(name:, ..), label:, ..) ->
      Some(name <> "." <> label)
    _ -> None
  }
}

/// The summary of every function, each made once the summaries of the functions it calls are
/// made: a call back into a function being summarised (a recursion, a cycle) is read as no
/// effect.
fn summarise(functions functions: List(Prepared)) -> Dict(Key, Summary) {
  let by_key =
    list.map(functions, fn(function) { #(function.key, function) })
    |> dict.from_list
  list.fold(functions, dict.new(), fn(summaries, function) {
    summary_of(by_key:, summaries:, visiting: [], key: function.key)
  })
}

fn summary_of(
  by_key by_key: Dict(Key, Prepared),
  summaries summaries: Dict(Key, Summary),
  visiting visiting: List(Key),
  key key: Key,
) -> Dict(Key, Summary) {
  use <- bool.guard(
    dict.has_key(summaries, key) || list.contains(visiting, key),
    summaries,
  )
  case dict.get(by_key, key) {
    Error(Nil) -> summaries
    Ok(function) -> {
      let summaries =
        list.fold(function.steps, summaries, fn(summaries, step) {
          summary_of(
            by_key:,
            summaries:,
            visiting: [key, ..visiting],
            key: step.callee,
          )
        })
      let found = scan(function:, summaries:)
      dict.insert(
        summaries,
        key,
        Summary(
          parameters: function.parameters,
          effects: found.last,
          advances: found.advances,
          sites: found.sites,
        ),
      )
    }
  }
}

/// A function's steps in order against the summaries.
fn scan(
  function function: Prepared,
  summaries summaries: Dict(Key, Summary),
) -> Scan {
  list.fold(
    function.steps,
    Scan(unread: dict.new(), last: dict.new(), advances: False, sites: []),
    fn(scan, step) {
      let advancing =
        step.callee == advance
        || step.callee == env_advance
        || case dict.get(summaries, step.callee) {
          Ok(summary) -> summary.advances
          Error(Nil) -> False
        }
      let scan = case advancing {
        True -> advanced(scan:, step:)
        False -> scan
      }
      list.fold(effects_of(step:, summaries:), scan, fn(scan, effect) {
        let #(connection, effect) = effect
        case effect {
          Writes ->
            Scan(
              ..scan,
              unread: dict.insert(scan.unread, connection, step.offset),
              last: dict.insert(scan.last, connection, Writes),
            )
          Reads ->
            Scan(
              ..scan,
              unread: dict.delete(scan.unread, connection),
              last: dict.insert(scan.last, connection, Reads),
            )
        }
      })
    },
  )
}

/// The scan at an advance: each connection unread that the call was not given, itself or as a
/// field of a given one, is a site.
fn advanced(scan scan: Scan, step step: Step) -> Scan {
  let given =
    list.filter_map(step.arguments, fn(argument) {
      option.to_result(argument.connection, Nil)
    })
  let found =
    dict.to_list(scan.unread)
    |> list.filter(fn(entry) {
      !list.any(given, fn(connection) { is_part_of(entry.0, connection) })
    })
    |> list.sort(fn(a, b) { int.compare(a.1, b.1) })
    |> list.map(fn(entry) {
      Site(advance: step.offset, connection: entry.0, written: entry.1)
    })
  Scan(..scan, advances: True, sites: list.append(scan.sites, found))
}

/// What a call does to the connections it is given: a seed to the first, a function with a
/// summary to the ones it is given for the parameters the summary has an effect on.
fn effects_of(
  step step: Step,
  summaries summaries: Dict(Key, Summary),
) -> List(#(String, Effect)) {
  case list.key_find(seeds, step.callee), step.arguments {
    Ok(effect), [Argument(connection: Some(connection), ..), ..] -> [
      #(connection, effect),
    ]
    Ok(_), _ -> []
    Error(Nil), _ -> []
  }
  |> list.append(case dict.get(summaries, step.callee) {
    Ok(summary) -> through_parameters(step:, summary:)
    Error(Nil) -> []
  })
}

/// The effects a summary has on the connections a call gives for its parameters, and on their
/// fields: each argument with a label goes to the parameter of that label, and the others go
/// in order to the parameters no label was given for.
fn through_parameters(
  step step: Step,
  summary summary: Summary,
) -> List(#(String, Effect)) {
  let labels =
    list.filter_map(step.arguments, fn(argument) {
      option.to_result(argument.label, Nil)
    })
  let open =
    list.filter(summary.parameters, fn(parameter) {
      case parameter.0 {
        Some(label) -> !list.contains(labels, label)
        None -> True
      }
    })
  let by_label =
    list.filter_map(step.arguments, fn(argument) {
      use label <- result.try(option.to_result(argument.label, Nil))
      list.find(summary.parameters, fn(parameter) { parameter.0 == Some(label) })
      |> result.map(fn(parameter) { #(argument.connection, parameter.1) })
    })
  let by_place =
    list.filter(step.arguments, fn(argument) { argument.label == None })
    |> list.map(fn(argument) { argument.connection })
    |> list.zip(list.map(open, fn(parameter) { parameter.1 }))
  list.append(by_label, by_place)
  |> list.flat_map(fn(pair) {
    let #(given, parameter) = pair
    case given {
      Some(connection) ->
        dict.to_list(summary.effects)
        |> list.filter(fn(effect) { is_part_of(effect.0, parameter) })
        |> list.map(fn(effect) {
          #(
            connection <> string.drop_start(effect.0, string.length(parameter)),
            effect.1,
          )
        })
      None -> []
    }
  })
}

/// Whether a connection is the whole or a field of it: `bot.game` is part of `bot`.
fn is_part_of(connection: String, whole: String) -> Bool {
  connection == whole || string.starts_with(connection, whole <> ".")
}
