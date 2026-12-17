//// The item sweep on a whole server: a level 50 character on a server whose development chat
//// commands are on grants itself an item with `!item`, uses it (0x943), reads the cast frames
//// and the item frames the server answers with, and deletes what is left. What each item
//// should answer is the client's, read from its raw rows (`bots/item_sweep/expect`).

import bots/item_sweep
import bots/item_sweep/agree.{Differs, Gap}
import bots/item_sweep/answer.{Gave, NotGranted, Used}
import bots/item_sweep/gate
import bots/spell_sweep/answer as spell_answer
import genesis_prime/character/item/supply_satchel
import genesis_prime/data/table/id.{Item2Id}
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/string
import support/client_tables
import support/item_sweep_support as support
import tools/owned_test
import unitest

/// The slots of the character's bag the client's inventory gives it (the pack of 0x182's
/// moves): the bag never holds more than this at once.
const bag_slots = 16

/// Item 446 (Spell4 365, Targeted, no refusal in the client's rows), item 4268 (a quest
/// requirement the bot does not meet, Caster) and item 12631 (Item2 prerequisite 40040).
const some_items = [446, 4268, 12_631]

/// The sweep of the three items above, made once for the run.
fn some() -> support.Run {
  support.run_of_items(items: support.items_of(ids: some_items))
}

/// The row of the item in the sweep.
fn row_of(run run: support.Run, item item: Int) -> item_sweep.Row {
  let assert Ok(row) =
    list.find(run.sweep.rows, fn(row) { row.expected.item2_id == item })
    as "the sweep has a row for the item"
  row
}

// Whole server: a bot gives itself items with !item and uses them (0x943) on a real connection; no layer below holds the socket, the development command's grant, the server's reply frames and the bag the next grant needs
/// Item 446 is granted with `!item`, used with a 0x943 that names its place, and the server
/// answers: the row holds a use whose reply was read inside the window and the bag held the
/// item while it was used. The bot then deletes what the use left, so the bag is empty after.
pub fn the_bot_grants_one_item_uses_it_and_reads_the_reply_and_the_bag_is_empty_after_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("item_sweep")
  use <- unitest.guard(client_tables.present())
  let run = support.run_of_items(items: support.items_of(ids: [446]))
  let row = row_of(run:, item: 446)
  let assert Used(cast:, item: _) = row.answer
    as "the item was granted and a use was sent"
  assert cast != spell_answer.NoAnswer
    as "the server answered the use inside the reply window"
  assert answer.complete(answer: row.answer) as "the answer was read whole"
  assert row.held_peak >= 1 as "the bag held the granted item while it was used"
  assert row.held_after == 0 as "the bot deleted what the use left"
}

// Whole server: a bot gives itself items with !item and uses them (0x943) on a real connection; no layer below holds the socket, the development command's grant, the server's reply frames and the bag the next grant needs
/// No row of a run of every item holds more than the 16 slots of the bag at once, and the bag
/// is empty after each item, so the next grant finds a place. An item the grant did not put in
/// the bag is a crafting material, which the server's grant puts in the supply satchel.
pub fn the_bag_never_fills_over_the_whole_run_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("item_sweep")
  use <- unitest.guard(client_tables.present())
  let run = support.run_of_all()
  assert run.sweep.rows != [] as "the run listed items"
  list.each(run.sweep.rows, fn(row) {
    let id = int.to_string(row.expected.item2_id)
    assert row.held_peak <= bag_slots
      as { "item " <> id <> " filled the bag over its 16 slots" }
    assert row.held_after == 0
      as { "item " <> id <> " left something in the bag after its deletion" }
    case row.answer {
      NotGranted -> {
        assert supply_satchel.material_of(
            tables: client_tables.shared(),
            item2_id: Item2Id(row.expected.item2_id),
          )
          != Error(Nil)
          as {
            "item "
            <> id
            <> " was not granted, and it is no crafting material the supply satchel takes"
          }
        Nil
      }
      _ -> Nil
    }
  })
}

// Whole server: a bot gives itself items with !item and uses them (0x943) on a real connection; no layer below holds the socket, the development command's grant, the server's reply frames and the bag the next grant needs
/// An item the bot does not meet the requirements of (item 12631's Item2 prerequisite, item
/// 4268's quest) is answered with a refusal that names a result: the word is `refused N` with N
/// above 0, never a silent 0, and the item is kept.
pub fn a_refused_use_gives_a_refusal_result_and_never_a_silent_zero_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("item_sweep")
  use <- unitest.guard(client_tables.present())
  let run = some()
  list.each([12_631, 4268], fn(item) {
    let row = row_of(run:, item:)
    let word = answer.word(answer: row.answer)
    assert string.starts_with(word, "refused ")
      as { "item " <> int.to_string(item) <> " answered " <> word }
    assert word != "refused 0" as "a refusal with result 0 is a silent zero"
    let assert Used(cast: _, item: kept) = row.answer as "the use was sent"
    assert kept == answer.Kept as "a refused use leaves the item in the bag"
  })
  let whole = support.run_of_all()
  list.each(whole.sweep.rows, fn(row) {
    assert answer.word(answer: row.answer) != "refused 0"
      as "no item of the run is refused with result 0"
  })
}

// Whole server: a bot gives itself items with !item and uses them (0x943) on a real connection; no layer below holds the socket, the development command's grant, the server's reply frames and the bag the next grant needs
/// The first line of each answer word and what became of the item is the one the real client
/// checks by sight: exactly one sample line for each pair of the word and the item's fate the run
/// gave, and it is the first line of that pair.
pub fn the_sample_line_of_each_answer_kind_is_marked_for_the_real_client_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("item_sweep")
  use <- unitest.guard(client_tables.present())
  let lines = item_sweep.lines(rows: support.run_of_all().sweep.rows)
  let kinds =
    list.unique(
      list.map(lines, fn(line: gate.Line) { #(line.word, line.detail) }),
    )
  list.each(kinds, fn(kind) {
    let name = kind.0 <> " / " <> kind.1
    let of_kind =
      list.filter(lines, fn(line) { #(line.word, line.detail) == kind })
    let sampled = list.filter(of_kind, fn(line) { line.sample })
    assert list.length(sampled) == 1
      as { "exactly one sample line for " <> name }
    let assert [first, ..] = of_kind as "the kind has a line"
    assert first.sample as { "the sample of " <> name <> " is its first line" }
  })
}

// Whole server: a bot gives itself items with !item and uses them (0x943) on a real connection; no layer below holds the socket, the development command's grant, the server's reply frames and the bag the next grant needs
/// Each answer of the run is held to the client's rows: it agrees with the first refusal they
/// name (or with a cast where none is certain), or it is in a class of gap the gap text counts.
/// None differs; the count of each class of gap and of "no target" answers is the count the gap
/// text states, so a changed server moves a count and fails here.
pub fn every_answer_agrees_with_the_clients_rows_or_is_in_a_counted_gap_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("item_sweep")
  use <- unitest.guard(client_tables.present())
  let run = support.run_of_all()
  let judged =
    list.flat_map(run.sweep.rows, fn(row) {
      [
        #(
          row,
          agree.agreement(
            row: row.expected,
            answer: row.answer,
            level: support.level,
          ),
        ),
        #(
          row,
          agree.gave_agreement(
            row: row.expected,
            answer: row.answer,
            gave: row.gave,
          ),
        ),
      ]
    })
  let differing =
    list.filter_map(judged, fn(judged) {
      case judged.1 {
        Differs(why:) ->
          Ok(
            "item "
            <> int.to_string({ judged.0 }.expected.item2_id)
            <> ": "
            <> why,
          )
        _ -> Error(Nil)
      }
    })
  assert differing == []
    as {
      "answers the client's rows do not allow:\n"
      <> string.join(differing, "\n")
    }
  let gaps =
    list.filter_map(judged, fn(judged) {
      case judged.1 {
        Gap(gap:) -> Ok(gap)
        _ -> Error(Nil)
      }
    })
  list.each(agree.gap_counts, fn(counted) {
    assert list.count(gaps, fn(gap) { gap == counted.0 }) == counted.1
      as { "the count of " <> string.inspect(counted.0) }
  })
  assert list.length(gaps) == sum(list.map(agree.gap_counts, fn(c) { c.1 }))
    as {
      "every gap is of a counted class; the run holds "
      <> string.inspect(counts_of(gaps))
    }
  let hidden =
    list.filter_map(run.sweep.rows, fn(row) {
      case agree.hidden(row: row.expected, answer: row.answer) {
        Some(hidden) -> Ok(hidden)
        _ -> Error(Nil)
      }
    })
  list.each(agree.hidden_counts, fn(counted) {
    assert list.count(hidden, fn(found) { found == counted.0 }) == counted.1
      as { "the count of " <> string.inspect(counted.0) }
  })
  assert list.length(hidden)
    == sum(list.map(agree.hidden_counts, fn(c) { c.1 }))
    as {
      "every \"no target\" answer is of a counted class; the run holds "
      <> string.inspect(counts_of(hidden))
    }
}

// Whole server: a bot that uses an item whose spell is cast at no one prints what the use gave, judged by the 0x07ff child cast or the 0x085F on the bot's socket, which no layer below holds
/// A use answered "no target" shows what it gave. Item 12912's spell holds a Proxy effect and
/// its use gives the child casts (`buff:`), item 13025's a GiveSchematic effect and its use gives
/// the recipe (`schematic:`), item 665's no effect row and its use gives `-`; item 73584's
/// periodic Proxy lists its child 79521 once, however many ticks the reply window holds. Over every item of
/// the run the rows that gave a buff, a recipe or nothing are the counts the rows' effect types
/// and the gap give, and no use gave what its rows do not hold.
pub fn a_no_target_use_shows_what_it_gave_on_the_real_server_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("item_sweep")
  use <- unitest.guard(client_tables.present())
  let run = support.run_of_all()
  let lines = item_sweep.lines(rows: run.sweep.rows)
  let line_of = fn(item: Int) {
    let assert Ok(line) =
      list.find(lines, fn(line: gate.Line) { line.item2_id == item })
      as "the run has a line for the item"
    line
  }
  let buff = line_of(12_912)
  assert buff.word == "no target" && string.starts_with(buff.gave, "buff:")
    as { "item 12912 (Proxy) gave: " <> buff.word <> " " <> buff.gave }
  let periodic = line_of(73_584)
  assert periodic.word == "no target"
    && string.starts_with(periodic.gave, "buff:79521")
    as {
      "item 73584 (a periodic Proxy) gave: "
      <> periodic.word
      <> " "
      <> periodic.gave
    }
  let schematic = line_of(13_025)
  assert schematic.word == "no target"
    && string.starts_with(schematic.gave, "schematic:")
    as {
      "item 13025 (schematic) gave: " <> schematic.word <> " " <> schematic.gave
    }
  let bare = line_of(665)
  assert bare.word == "no target" && bare.gave == "-"
    as { "item 665 (no effect row) gave: " <> bare.word <> " " <> bare.gave }
  let no_target =
    list.filter(run.sweep.rows, fn(row) {
      answer.word(answer: row.answer) == "no target"
    })
  let count = fn(wanted: fn(answer.Gave) -> Bool) {
    list.count(no_target, fn(row) { wanted(row.gave) })
  }
  assert count(fn(gave) { gave.buffs != [] })
    == agree.hidden_count(hidden: agree.LostBuff)
    - agree.gap_count(gap: agree.NoChildCast)
    as "the rows that gave a buff are the Proxy rows less the one with no child cast"
  assert count(fn(gave) { gave.schematics != [] })
    == agree.hidden_count(hidden: agree.LostSchematic)
    as "the rows that gave a recipe are the GiveSchematic rows"
  assert count(fn(gave) { gave == Gave(buffs: [], schematics: []) })
    == agree.hidden_count(hidden: agree.NoEffectRows)
    + agree.hidden_count(hidden: agree.OtherEffects)
    + agree.gap_count(gap: agree.NoChildCast)
    as "the rows that gave nothing are those with no effect row or other effects, and the exception"
  assert list.length(no_target) == agree.hidden_total()
    as "the run's no target answers are the counted ones"
  let fate = fn(wanted: answer.Item) {
    list.count(no_target, fn(row) {
      case row.answer {
        answer.Used(item:, ..) -> item == wanted
        _ -> False
      }
    })
  }
  assert fate(answer.Removed) == agree.hidden_consumed
    && fate(answer.Kept) == agree.hidden_kept
    as "the no target answers consumed the item 676 times and kept it 8 times"
}

fn sum(numbers numbers: List(Int)) -> Int {
  list.fold(numbers, 0, int.add)
}

/// How many times each distinct value comes in the list, the first seen first.
fn counts_of(values values: List(a)) -> List(#(a, Int)) {
  list.unique(values)
  |> list.map(fn(value) { #(value, list.count(values, fn(v) { v == value })) })
}
