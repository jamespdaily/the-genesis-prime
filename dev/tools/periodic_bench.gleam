//// What one talk to the busiest periodic giver costs check 16, before and after the change. Run as
//// `scripts/workflow/with_env gleam run -m tools/periodic_bench` (GENESIS_TABLE_DIR names the client's
//// tables). It reads the real tables, takes the creature whose Creature2 columns give the most periodic
//// quests, and times one talk: check 16 for each of those quests, at one reset time.
////
//// Each variant is its own module, `tools/periodic_variant_*`: the current code before the change,
//// the derived tree with the walk of every node, the derived tree with the path roll (the code now), and the
//// planted change (the path roll done twice, a known cost the harness must see). The variants answer
//// the same quests first. The rounds are paired: each round times every variant in turn on the same
//// reset time, with the order turned each round so no variant always runs first; the figure is the median
//// of the rounds, in microseconds for one talk.

import envoy
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Quest2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/root/table_loader/server_table
import genesis_prime/shared/creature/creature_quest
import gleam/int
import gleam/io
import gleam/list
import gleam/order
import gleam/result
import gleam/string
import tools/periodic_variant_current
import tools/periodic_variant_path
import tools/periodic_variant_planted
import tools/periodic_variant_tree

type Unit {
  Microsecond
}

@external(erlang, "erlang", "monotonic_time")
fn monotonic(unit: Unit) -> Int

/// A reset time of the periodic draw (a day's start, in seconds).
const reset_time_base = 1_745_488_800

const day = 86_400

type Variant {
  Variant(
    name: String,
    offered: fn(table_store.Tables, Quest2, Int) -> List(Int),
    repeats: Int,
  )
}

fn variants() -> List(Variant) {
  [
    Variant(
      "current (tree built on each call, walk of every node)",
      fn(tables, quest, reset_time) {
        periodic_variant_current.offered(tables:, quest:, reset_time:)
      },
      3,
    ),
    Variant(
      "derived tree, walk of every node",
      fn(tables, quest, reset_time) {
        periodic_variant_tree.offered(tables:, quest:, reset_time:)
      },
      30,
    ),
    Variant(
      "derived tree, path roll (the code now)",
      fn(tables, quest, reset_time) {
        periodic_variant_path.offered(tables:, quest:, reset_time:)
      },
      3000,
    ),
    Variant(
      "planted: path roll done twice",
      fn(tables, quest, reset_time) {
        periodic_variant_planted.offered(tables:, quest:, reset_time:)
      },
      3000,
    ),
  ]
}

pub fn main() -> Nil {
  case envoy.get("GENESIS_TABLE_DIR") {
    Ok(folder) -> run(folder:)
    Error(Nil) ->
      io.println_error("GENESIS_TABLE_DIR names the client's extracted tables")
  }
}

/// Whether check 16 reaches the roll for the quest: it repeats and has a weight.
fn is_periodic(quest: Quest2) -> Bool {
  quest.quest_repeat_period_enum != 0 && quest.periodic_quest_weight != 0
}

/// The periodic quests the creature gives, in column order.
fn periodic_given(
  tables tables: table_store.Tables,
  creature creature: creature2.Creature2,
) -> List(Quest2) {
  creature_quest.given_quest_ids(creature)
  |> list.filter(fn(id) { id != 0 })
  |> list.filter_map(fn(id) { quest2.get(tables:, id: Quest2Id(id)) })
  |> list.filter(is_periodic)
}

fn run(folder folder: String) -> Nil {
  case server_table.read(from: folder) {
    Error(error) ->
      io.println_error("the tables do not load: " <> string.inspect(error))
    Ok(tables) ->
      case busiest(tables) {
        Error(Nil) -> io.println_error("the tables have no creature")
        Ok(#(creature, quests)) -> measure(tables:, creature:, quests:)
      }
  }
}

fn measure(
  tables tables: table_store.Tables,
  creature creature: creature2.Creature2,
  quests quests: List(Quest2),
) -> Nil {
  io.println(
    "giver Creature2 "
    <> int.to_string(creature2.id(creature).value)
    <> " gives "
    <> int.to_string(list.length(quests))
    <> " periodic quests",
  )
  agree(tables:, quests:)
  let rounds = [1, 2, 3, 4, 5, 6, 7, 8, 9]
  let timed =
    list.map(rounds, fn(round) {
      let reset_time = reset_time_base + round * day
      turned(variants(), round)
      |> list.map(fn(variant) {
        #(
          variant.name,
          talk_microseconds(tables:, quests:, reset_time:, variant:),
        )
      })
    })
  list.each(variants(), fn(variant) {
    let figures =
      list.filter_map(timed, fn(round) { list.key_find(round, variant.name) })
    io.println(
      string.pad_end(variant.name, 56, " ")
      <> "median "
      <> int.to_string(median(figures))
      <> " us a talk, rounds "
      <> string.join(list.map(figures, int.to_string), " "),
    )
  })
  let path = figure_of(timed, "derived tree, path roll (the code now)")
  let planted = figure_of(timed, "planted: path roll done twice")
  io.println(
    "planted over path: "
    <> int.to_string(planted * 100 / int.max(path, 1))
    <> " % (about 200 % when the harness sees the planted change)",
  )
}

fn figure_of(timed: List(List(#(String, Int))), name: String) -> Int {
  list.filter_map(timed, fn(round) { list.key_find(round, name) }) |> median
}

/// The variants with the order turned by the round.
fn turned(variants: List(Variant), round: Int) -> List(Variant) {
  let size = list.length(variants)
  let #(front, back) = list.split(variants, round % size)
  list.append(back, front)
}

fn median(figures: List(Int)) -> Int {
  let sorted = list.sort(figures, int.compare)
  sorted
  |> list.drop(list.length(sorted) / 2)
  |> list.first
  |> result.unwrap(0)
}

/// The creature that gives the most periodic quests, with those quests.
fn busiest(
  tables: table_store.Tables,
) -> Result(#(creature2.Creature2, List(Quest2)), Nil) {
  creature2.all(tables)
  |> list.map(fn(creature) { #(creature, periodic_given(tables:, creature:)) })
  |> list.sort(fn(a, b) {
    int.compare(list.length(b.1), list.length(a.1))
    |> order.break_tie(int.compare(
      creature2.id(a.0).value,
      creature2.id(b.0).value,
    ))
  })
  |> list.first
}

/// Stops the run when two variants answer different quests for any quest of the giver at any reset time.
fn agree(
  tables tables: table_store.Tables,
  quests quests: List(Quest2),
) -> Nil {
  let times =
    list.map([0, 1, 2, 3, 4, 5, 6, 7, 8, 9], fn(n) { reset_time_base + n * day })
  let answers =
    list.map(variants(), fn(variant) {
      #(
        variant.name,
        list.flat_map(times, fn(reset_time) {
          list.map(quests, fn(quest) {
            variant.offered(tables, quest, reset_time)
          })
        }),
      )
    })
  case list.unique(list.map(answers, fn(answer) { answer.1 })) {
    [_one] ->
      io.println(
        "every variant answers the same quests for each of "
        <> int.to_string(list.length(quests))
        <> " quests at "
        <> int.to_string(list.length(times))
        <> " reset times",
      )
    _ -> panic as "the variants answer differently"
  }
}

/// The microseconds one talk takes: check 16 for each quest of the giver, the mean of the repeats.
fn talk_microseconds(
  tables tables: table_store.Tables,
  quests quests: List(Quest2),
  reset_time reset_time: Int,
  variant variant: Variant,
) -> Int {
  let started = monotonic(Microsecond)
  repeat(variant.repeats, fn() {
    list.each(quests, fn(quest) {
      let _offered = variant.offered(tables, quest, reset_time)
      Nil
    })
  })
  { monotonic(Microsecond) - started } / variant.repeats
}

fn repeat(times: Int, work: fn() -> Nil) -> Nil {
  case times {
    0 -> Nil
    _ -> {
      work()
      repeat(times - 1, work)
    }
  }
}
