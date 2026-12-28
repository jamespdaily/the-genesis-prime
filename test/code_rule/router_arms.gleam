//// The router-arms rule: each arm of the character's routers is one call into a feature's step
//// module, so a change to how a feature treats a message it takes leaves the router alone.
////
//// ```
//// taken, event_taken, timer_fired, read_store, read_map: the function is one `case`, and each
////   of its arms is
////   feature_step.takes(state:, rules:, now:, field:)    one call
////   { use <- from_unit(state:, from:, what: "..")       after the unit check
////     feature_step.takes(state:, rules:, now:, field:) }
////   panic as "why"
//// ```
////
//// An argument of the call is a name or a field of one: a call, a record or a constructor in an
//// argument is the router deciding what the feature reads.

import code_rule/source.{type Breach, type SourceFile, Breach}
import code_rule/syntax
import glance.{type Expression}
import gleam/list
import gleam/option.{None, Some}
import gleam/result

/// The functions of the file that choose the feature of a message.
const routers = ["taken", "event_taken", "timer_fired", "read_store", "read_map"]

/// The functions of the router's own file an arm may call: the other routers, and those that
/// choose by the state which feature answers. Any other helper there is logic kept in the router.
const own_functions = [
  "answered", "drawn", "event_taken", "faced", "forwarded", "timer_fired",
]

/// The one `use` an arm may hold ahead of its call.
const unit_check = "from_unit"

/// A breach for each arm of a router of the file that holds more than one call, for a router
/// that holds more than its `case`, and for one the file lacks.
pub fn breaches(file file: SourceFile) -> List(Breach) {
  let module = syntax.parse(file)
  list.flat_map(routers, fn(name) {
    let found =
      list.find(module.functions, fn(definition) {
        definition.definition.name == name
      })
    case result.map(found, fn(definition) { definition.definition }) {
      Error(Nil) -> [
        breach(file, 0, "the router `" <> name <> "` is not in the file"),
      ]
      Ok(function) ->
        case function.body {
          [glance.Expression(glance.Case(clauses:, ..))] ->
            list.filter_map(clauses, fn(clause) {
              use fault <- result.map(fault(clause))
              breach(
                file,
                clause.body.location.start,
                "an arm of `"
                  <> name
                  <> "` "
                  <> fault
                  <> ": move it to the feature's step module",
              )
            })
          _ -> [
            breach(
              file,
              function.location.start,
              "the router `" <> name <> "` holds more than its `case`",
            ),
          ]
        }
    }
  })
}

fn breach(file: SourceFile, offset: Int, rule: String) -> Breach {
  Breach(path: file.path, line: syntax.line_of(file.text, offset), rule:)
}

/// What of the arm the router decides by itself.
fn fault(clause: glance.Clause) -> Result(String, Nil) {
  case clause.guard, clause.body {
    Some(_), _ -> Ok("has a guard")
    None, body ->
      case holds_one_call(body), body {
        True, _ -> Error(Nil)
        False, glance.Call(function:, arguments:, ..) ->
          case is_a_features(function), list.all(arguments, is_plain) {
            False, _ -> Ok("calls a helper of the router's own file")
            True, False -> Ok("chooses an argument")
            True, True -> Ok("holds more than one call")
          }
        False, _ -> Ok("holds more than one call")
      }
  }
}

/// A function of a module, or one of the few of this file an arm may call.
fn is_a_features(function: Expression) -> Bool {
  case function {
    glance.FieldAccess(container: glance.Variable(..), ..) -> True
    glance.Variable(name:, ..) -> list.contains(own_functions, name)
    _ -> False
  }
}

fn holds_one_call(body: Expression) -> Bool {
  case body {
    glance.Panic(message: Some(_), ..) -> True
    glance.Block(
      statements: [
        glance.Use(function: glance.Call(function: check, arguments:, ..), ..),
        glance.Expression(call),
      ],
      ..,
    ) ->
      check_is_the_units(check)
      && list.all(arguments, fn(argument) { is_value_or_text(argument) })
      && is_call_on_values(call)
    _ -> is_call_on_values(body)
  }
}

fn check_is_the_units(function: Expression) -> Bool {
  case function {
    glance.Variable(name:, ..) -> name == unit_check
    _ -> False
  }
}

fn is_call_on_values(expression: Expression) -> Bool {
  case expression {
    glance.Call(function:, arguments:, ..) ->
      is_a_features(function) && list.all(arguments, is_plain)
    _ -> False
  }
}

fn is_plain(argument: glance.Field(Expression)) -> Bool {
  case argument {
    glance.ShorthandField(..) -> True
    glance.LabelledField(item:, ..) | glance.UnlabelledField(item:) ->
      is_value(item)
  }
}

/// An argument of the unit check: a value, or the message's name for the log.
fn is_value_or_text(argument: glance.Field(Expression)) -> Bool {
  case argument {
    glance.ShorthandField(..) -> True
    glance.LabelledField(item:, ..) | glance.UnlabelledField(item:) ->
      case item {
        glance.String(..) -> True
        _ -> is_value(item)
      }
  }
}

/// A name or a field of one. A capital starts a constructor, which the router would be
/// choosing.
fn is_value(expression: Expression) -> Bool {
  case expression {
    glance.Variable(name:, ..) -> !syntax.is_constructor(name)
    glance.FieldAccess(container:, label:, ..) ->
      !syntax.is_constructor(label) && is_value(container)
    _ -> False
  }
}
