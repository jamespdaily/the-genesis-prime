//// Plays one character as far as it can toward level 50 on a whole server, and prints the
//// route report:
////
//// ```
//// scripts/workflow/with_env sh -c 'GENESIS_WORLD_DATA=<folder> python3.13 -I \
////   scripts/workflow/test_place.py gleam run -m tools/route_world -- \
////   --creation <CharacterCreation id>'
//// ```
////
//// - `--leg <zone id> --level <n>` plays one leg alone with a character made ready at that
////   level; a zone that is no leg of the character's side, or a level outside the leg's, is
////   refused.
//// - `--quests <n>` and `--minutes <n>` (30 when not given) bound the run.
//// - `--grant-fare` grants a fare the character is short of, as a stand-in.
//// - `--result <file>` also writes the run to the file as one line (`report.result_line`).
//// - `--done <quest id>`, once for each quest, marks it done before the start, as a stand-in,
////   for a leg played with `--leg`.
//// - `--only <quest id,quest id>` takes up no other quest, as a stand-in.
////
//// The server is the in-process one with a driven clock, over the world a play server holds
//// (`route_bot_support.fill_world`: the migrations, the place files, the folder's spawn rows,
//// which are the world database's own TSV files, and, where `GENESIS_JABBITHOLE_DIR` names the
//// retail record, its quest givers, attacks, drop lists and vendors), the client's tables and
//// the real ground. One run at a time: the server holds every creature of every world in memory.

import argv
import bots/route_bot.{type Leg}
import bots/route_bot/report
import data/world/terrain_support
import envoy
import genesis_prime/data/table/character_creation as creation_table
import genesis_prime/data/table/id.{CharacterCreationId}
import genesis_prime/platform/step/runtime
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
import gleam/string
import simplifile
import support/client_tables
import support/fixed_seed
import support/route_bot_support
import tools/dev_exit

/// What a run may take beyond its minutes before it is stopped: the rule reads the minutes
/// between actions, and one action that does not return is ended by the wall limit.
const grace_ms = 120_000

pub type Asked {
  Asked(
    creation: Option(Int),
    leg: Option(Int),
    level: Option(Int),
    quests: Option(Int),
    minutes: Int,
    grant_fare: Bool,
    /// `--done`: quests marked done before the start.
    done: List(Int),
    /// `--only`: the quests the run takes up, none for every quest.
    only: Option(List(Int)),
    /// `--result`: the file the run's one result line is written to.
    result: Option(String),
  )
}

/// Why the arguments are refused.
pub type Refused {
  Refused(words: String)
}

pub fn main() -> Nil {
  let asked = case asked(argv.load().arguments) {
    Ok(asked) -> asked
    Error(Refused(words:)) -> refuse(words)
  }
  let folder = case envoy.get("GENESIS_WORLD_DATA") {
    Ok(folder) -> folder
    Error(Nil) -> refuse("GENESIS_WORLD_DATA names the world database folder")
  }
  case client_tables.present() {
    True -> Nil
    False -> refuse("the client's tables are not extracted")
  }
  case terrain_support.real_folder_present() {
    True -> Nil
    False -> refuse("the real ground is not extracted")
  }
  let assert Some(creation_id) = asked.creation
    as "the arguments were checked to name a creation"
  let creation =
    creation_table.get(
      tables: client_tables.shared(),
      id: CharacterCreationId(creation_id),
    )
    |> result.lazy_unwrap(fn() {
      refuse("no CharacterCreation row " <> int.to_string(creation_id))
    })
  let prepared = case prepared(asked, creation.faction_id) {
    Ok(prepared) -> prepared
    Error(Refused(words:)) -> refuse(words)
  }
  // The seeds of the server's connections are made from this name.
  let name =
    "route_world_"
    <> int.to_string(creation_id)
    <> case prepared {
      Some(#(leg, level)) ->
        "_" <> int.to_string(leg.zone) <> "_" <> int.to_string(level)
      None -> ""
    }
  envoy.set(fixed_seed.test_variable, name)
  let started_ms = runtime.monotonic_ms()
  let #(world, held) =
    route_bot_support.start_world(
      folder:,
      record: envoy.get("GENESIS_JABBITHOLE_DIR"),
    )
  let built_ms = runtime.monotonic_ms() - started_ms
  let played_from = runtime.monotonic_ms()
  let #(gathered, ending) =
    report.collected(
      hooks: report.real_hooks(),
      limit_ms: asked.minutes * 60_000 + grace_ms,
      work: fn(tell) {
        route_bot_support.play(
          world:,
          play: route_bot_support.Play(
            creation_id:,
            name: "Zed Qu",
            prepared:,
            onward: route_bot.onward,
            limits: route_bot.Limits(
              quests: asked.quests,
              minutes: asked.minutes,
              one_leg: prepared != None,
              grant_fare: asked.grant_fare,
            ),
            done: asked.done,
            only: option.map(asked.only, set.from_list),
          ),
          tell:,
          stood: fn(_) { Nil },
        )
      },
    )
  io.println("route_world: seed name " <> name)
  list.each(list.append(held, stand_ins(asked)), fn(line) {
    io.println("route_world: " <> line)
  })
  io.println(
    "route_world: the server started in " <> int.to_string(built_ms) <> " ms",
  )
  io.println(report.render(tables: world.tables, gathered:, ending:))
  case asked.result {
    None -> Nil
    Some(file) -> {
      let line =
        report.result_line(
          tables: world.tables,
          gathered:,
          ending:,
          ms: runtime.monotonic_ms() - played_from,
        )
        |> result.lazy_unwrap(fn() {
          refuse("a level of the run has no XpPerLevel row")
        })
      case simplifile.write(file, line <> "\n") {
        Ok(Nil) -> Nil
        Error(error) ->
          refuse(
            "the result file was not written: "
            <> simplifile.describe_error(error),
          )
      }
    }
  }
  dev_exit.halt(0)
}

/// What the arguments ask for.
pub fn asked(arguments: List(String)) -> Result(Asked, Refused) {
  parsed(
    arguments,
    Asked(
      creation: None,
      leg: None,
      level: None,
      quests: None,
      minutes: 30,
      grant_fare: False,
      done: [],
      only: None,
      result: None,
    ),
  )
}

/// The report's lines for what the run was given in place of play.
pub fn stand_ins(asked asked: Asked) -> List(String) {
  let done =
    list.map(asked.done, fn(quest_id) {
      "stand-in: quest "
      <> int.to_string(quest_id)
      <> " marked done before the start"
    })
  case asked.only {
    None -> done
    Some(quests) ->
      list.append(done, [
        "stand-in: only quests "
        <> string.join(list.map(quests, int.to_string), ", ")
        <> " are taken up",
      ])
  }
}

fn parsed(arguments: List(String), asked: Asked) -> Result(Asked, Refused) {
  case arguments {
    [] ->
      case asked.creation, asked.leg, asked.level {
        None, _, _ ->
          Error(Refused("--creation <CharacterCreation id> is needed"))
        _, Some(_), None | _, None, Some(_) ->
          Error(Refused("--leg and --level go together"))
        _, None, _ if asked.done != [] ->
          Error(Refused("--done goes with --leg"))
        _, _, _ -> Ok(asked)
      }
    ["--grant-fare", ..rest] -> parsed(rest, Asked(..asked, grant_fare: True))
    [flag, value, ..rest] -> {
      use asked <- result.try(flagged(asked, flag:, value:))
      parsed(rest, asked)
    }
    [flag] -> Error(Refused("no such argument, or one with no value: " <> flag))
  }
}

/// What was asked, with one flag and its value.
fn flagged(
  asked: Asked,
  flag flag: String,
  value value: String,
) -> Result(Asked, Refused) {
  let number = fn(text) {
    int.parse(text)
    |> result.replace_error(Refused(flag <> " takes a number, not " <> text))
  }
  case flag {
    "--result" -> Ok(Asked(..asked, result: Some(value)))
    "--only" -> {
      use quests <- result.map(list.try_map(string.split(value, ","), number))
      Asked(..asked, only: Some(quests))
    }
    _ -> {
      use number <- result.try(number(value))
      case flag {
        "--creation" -> Ok(Asked(..asked, creation: Some(number)))
        "--leg" -> Ok(Asked(..asked, leg: Some(number)))
        "--level" -> Ok(Asked(..asked, level: Some(number)))
        "--quests" -> Ok(Asked(..asked, quests: Some(number)))
        "--minutes" -> Ok(Asked(..asked, minutes: number))
        "--done" -> Ok(Asked(..asked, done: list.append(asked.done, [number])))
        _ -> Error(Refused("no such argument: " <> flag))
      }
    }
  }
}

/// The leg and level asked for, checked against the side's legs; none for a run from
/// creation.
fn prepared(
  asked: Asked,
  faction_id: Int,
) -> Result(Option(#(Leg, Int)), Refused) {
  case asked.leg, asked.level {
    Some(zone), Some(level) -> {
      let side = route_bot.side_of(faction_id:)
      let legs =
        list.flatten([
          route_bot.start_legs(side:),
          route_bot.legs(side:),
          route_bot.lone_legs(side:),
        ])
      use leg <- result.try(
        list.find(legs, fn(leg) { leg.zone == zone })
        |> result.replace_error(Refused(
          "zone " <> int.to_string(zone) <> " is no leg of the side",
        )),
      )
      let below =
        route_bot.onward(leg)
        |> option.map(fn(next) { next.level })
        |> option.unwrap(route_bot.top_level)
      case level >= leg.level && level < below {
        True -> Ok(Some(#(leg, level)))
        False ->
          Error(Refused(
            leg.name
            <> " is played at level "
            <> int.to_string(leg.level)
            <> " to "
            <> int.to_string(below - 1),
          ))
      }
    }
    _, _ -> Ok(None)
  }
}

fn refuse(words: String) -> a {
  io.println_error("route_world: " <> words)
  dev_exit.halt(1)
  panic as "the node has halted"
}
