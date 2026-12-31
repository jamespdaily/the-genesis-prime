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
////
//// The server is the in-process one with a driven clock, over the folder's spawn rows (the
//// world database's own TSV files) and, where `GENESIS_JABBITHOLE_DIR` names the retail
//// record, the rows the retail giver import writes over them, the client's tables and the real
//// ground. One run at a time: the server holds every creature of every world in memory.

import argv
import bots/route_bot.{type Leg}
import bots/route_bot/report
import data/world/terrain_support
import envoy
import genesis_prime/data/table/character_creation as creation_table
import genesis_prime/data/table/id.{CharacterCreationId}
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import support/client_tables
import support/fixed_seed
import support/quest_walk_support
import support/retail_giver_support
import support/route_bot_support
import tools/dev_exit

/// What a run may take beyond its minutes before it is stopped: the rule reads the minutes
/// between actions, and one action that does not return is ended by the wall limit.
const grace_ms = 120_000

type Asked {
  Asked(
    creation: Option(Int),
    leg: Option(Int),
    level: Option(Int),
    quests: Option(Int),
    minutes: Int,
    grant_fare: Bool,
  )
}

/// Why the arguments are refused.
type Refused {
  Refused(words: String)
}

pub fn main() -> Nil {
  let asked = case
    parsed(
      argv.load().arguments,
      Asked(
        creation: None,
        leg: None,
        level: None,
        quests: None,
        minutes: 30,
        grant_fare: False,
      ),
    )
  {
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
  let retail_stands = retail_giver_support.jabbithole_present()
  let world = case retail_stands {
    True ->
      quest_walk_support.start_whole_with(
        folder:,
        add: retail_giver_support.write_the_real_record_on,
      )
    False -> quest_walk_support.start_whole(folder:)
  }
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
          ),
          tell:,
          stood: fn(_) { Nil },
        )
      },
    )
  io.println("route_world: seed name " <> name)
  io.println(case retail_stands {
    True -> "route_world: the retail record's quest givers stand"
    False -> "route_world: no retail record, so no quest giver of it stands"
  })
  io.println(report.render(tables: world.tables, gathered:, ending:))
  dev_exit.halt(0)
}

fn parsed(arguments: List(String), asked: Asked) -> Result(Asked, Refused) {
  case arguments {
    [] ->
      case asked.creation, asked.leg, asked.level {
        None, _, _ ->
          Error(Refused("--creation <CharacterCreation id> is needed"))
        _, Some(_), None | _, None, Some(_) ->
          Error(Refused("--leg and --level go together"))
        _, _, _ -> Ok(asked)
      }
    ["--grant-fare", ..rest] -> parsed(rest, Asked(..asked, grant_fare: True))
    [flag, value, ..rest] -> {
      use number <- result.try(
        int.parse(value)
        |> result.replace_error(Refused(
          flag <> " takes a number, not " <> value,
        )),
      )
      use asked <- result.try(case flag {
        "--creation" -> Ok(Asked(..asked, creation: Some(number)))
        "--leg" -> Ok(Asked(..asked, leg: Some(number)))
        "--level" -> Ok(Asked(..asked, level: Some(number)))
        "--quests" -> Ok(Asked(..asked, quests: Some(number)))
        "--minutes" -> Ok(Asked(..asked, minutes: number))
        _ -> Error(Refused("no such argument: " <> flag))
      })
      parsed(rest, asked)
    }
    [flag] -> Error(Refused("no such argument, or one with no value: " <> flag))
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
