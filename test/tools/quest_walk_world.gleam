//// The quest walk on a world database: `scripts/workflow/with_env sh -c
//// 'GENESIS_TEST_NAME=quest_walk_world GENESIS_WORLD_DATA=<folder> gleam run -m
//// tools/quest_walk_world -- --all'` starts the server over the folder's spawn rows (the world
//// database's own TSV files) and, where `GENESIS_JABBITHOLE_DIR` names the retail record, the
//// rows the retail giver import writes over them, the client's tables and the real ground (`GENESIS_TERRAIN_DIR`,
//// or the terrain folder the setup extracts), walks the quests the arguments
//// name one at a time, and prints each quest's line (`bots/quest_walk/gate`) as soon as its walk
//// ends, then the count of each word. The arguments are `--all`, or `--quest ID` once for each
//// quest. It lives with the test support because the server it walks is the in-process one
//// (`support/quest_walk_support`) with a driven clock: a walk on a live server needs a real clock
//// and writes an account and a character for every quest into that server's database.
////
//// Run one at a time: a world database's server holds every creature of every world in memory.

import argv
import bots/quest_walk
import bots/quest_walk/gate
import data/world/terrain_support
import envoy
import gleam/dict
import gleam/int
import gleam/io
import gleam/list
import gleam/string
import support/client_tables
import support/quest_walk_support
import support/retail_giver_support

pub fn main() -> Nil {
  let request = case quest_walk.parse(arguments: argv.load().arguments) {
    Ok(request) -> request
    Error(failure) -> refuse(quest_walk.describe_failure(failure:))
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
  let world = case retail_giver_support.jabbithole_present() {
    True ->
      quest_walk_support.start_whole_with(
        folder:,
        add: retail_giver_support.write_the_real_record_on,
      )
    False -> {
      io.println_error(
        "quest_walk_world: no retail record, so no retail stand is walked",
      )
      quest_walk_support.start_whole(folder:)
    }
  }
  let chosen = case
    quest_walk.chosen(request:, from: quest_walk_support.expectations(world:))
  {
    Ok(chosen) -> chosen
    Error(failure) -> refuse(quest_walk.describe_failure(failure:))
  }
  let seat = quest_walk_support.seat(world:)
  let lines =
    list.map(chosen, fn(expectation) {
      let line =
        quest_walk.line_of(seat:, expectation:, prepare: quest_walk.by_chat)
      io.print(gate.render(lines: [line]))
      line
    })
  quest_walk_support.stop(world:)
  list.group(lines, fn(line) { line.word })
  |> dict.to_list
  |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
  |> list.each(fn(group) {
    io.println(
      "quest_walk " <> group.0 <> " " <> int.to_string(list.length(group.1)),
    )
  })
}

fn refuse(words: String) -> a {
  io.println_error("quest_walk_world: " <> words)
  halt(1)
}

@external(erlang, "erlang", "halt")
fn halt(status: Int) -> a
