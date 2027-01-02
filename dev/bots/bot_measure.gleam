//// The bot measure's rules: the twelve class-and-faction rows, the checkpoints of the
//// tutorial script's route, how far a bot got along it, and the comparison of a run with the
//// committed baseline.
////
//// ```
//// CharacterCreation ─▶ rows ─▶ a bot per row ─▶ frames ─▶ reached ─▶ Measured ─▶ compare ◀─ baseline file
//// ```
////
//// - A run's progress is the number of leading checkpoints of the route the server's own
////   frames show (`reached`) and, once the checkpoints are equal, the quests told Completed
////   after the landing (`finished_after_landing`; Jim, 2026-12-02: the first was written for
////   the tutorial prefix, where a count of quests meant nothing). A quest whose every
////   required slot is a stand-in the server credits itself is counted apart (`stood_in`),
////   because the bot only waited on it.
//// - A run is held to its row's route: fewer checkpoints, or equal checkpoints and fewer
////   quests played after the landing, is a regression; more is a gain whose baseline line
////   the failure prints; and the same progress with another level, last quest, number of
////   quests stood in, set-aside list or way of ending is a change (`compare_row`).
//// - The quests a run set aside are baseline entries of quest, slot, kind and words, and the
////   kind is held to the baseline as the words are (`compare_row`). The kinds of the finished
////   rows are ranked by the rows each blocks (`blocked_by`, `blocked_table`), so what to fix
////   first shows beside the table; a row that ended in a stop is listed apart with its words.
//// - The rows are the enabled CharacterCreation rows of start 4 (PreTutorial), race 1, sex 1:
////   each class of `Class.enumName` once for each faction, 166 the Dominion and 167 the Exile
////   (`start_place`).

import bots/aside_kind
import bots/bot_frames
import bots/game_client
import bots/quest_plan
import bots/refusal_kind
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/quest_objective_progress
import genesis_prime/data/message/quest_state
import genesis_prime/data/table/character_creation.{type CharacterCreation}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string

/// One fact the server's frames can show about how far the script got.
pub type Checkpoint {
  /// The last 0x1BC that joins a channel ends the entry.
  Entered
  /// A 0x35C told this quest in this state.
  QuestTold(quest_id: Int, state: Int)
  /// A 0x361 credited this objective slot of the quest.
  ObjectiveCredited(quest_id: Int, objective_index: Int)
  /// The last 0xAD put the player in this world.
  Landed(world_id: Int)
}

/// The Exile's Faction2 id, as the CharacterCreation rows hold it.
pub const exile_faction = 167

/// The Dominion's Faction2 id.
pub const dominion_faction = 166

/// What the script plays for one faction: the name its baseline lines carry (a Dominion run is
/// not comparable with an Exile's), the quest its entry grants (`preq_quest` 0: Quest2 10513 the
/// Exile's, 10521 the Dominion's) and the checkpoints in the order it reaches them.
pub type Route {
  Route(name: String, first_quest: Int, checkpoints: List(Checkpoint))
}

/// The route of a faction: the Dominion's, or for any other faction the Exile's.
pub fn route_of(faction_id faction_id: Int) -> Route {
  use <- bool.guard(
    when: faction_id == dominion_faction,
    return: dominion_route_record(),
  )
  exile_route_record()
}

fn exile_route_record() -> Route {
  Route(
    name: "tutorial_script",
    first_quest: 10_513,
    checkpoints: exile_route(),
  )
}

fn dominion_route_record() -> Route {
  Route(
    name: "dominion_tutorial_script",
    first_quest: 10_521,
    checkpoints: dominion_route(),
  )
}

/// The name of the route the script plays for a faction.
pub fn route_name(faction_id faction_id: Int) -> String {
  route_of(faction_id:).name
}

/// The state a 0x35C tells of a quest the player holds and may work on.
const accepted = 1

/// The state of a quest whose objectives are all done and which is not yet handed in.
const achieved = 2

/// The state of a quest handed in.
const completed = 3

/// The route's checkpoints of a faction in the order the script reaches them: the Dominion's
/// (`dominion_route`) or, for any other faction, the Exile's. The Exile's are the entry, then
/// each quest of its training chain as it is accepted, each objective slot the script
/// credits (`Quest2.objective0` to `objective05`) and the quest handed in, up to the
/// Northern Wilds landing (WorldLocation2 42074, world 426). The chain is the one the
/// Exile's first quest 10513 opens by `preq_quest`; quest 10528 ends Achieved, since the
/// landing's own quest is the next.
pub fn route(faction_id faction_id: Int) -> List(Checkpoint) {
  route_of(faction_id:).checkpoints
}

/// The Dominion's training chain, which its first quest 10521 opens by `preq_quest`, and the
/// landing at Levian Bay (WorldLocation2 42148, world 1387: the Veteran start of a Dominion
/// Cassian, a retail record in `start_place`, and the landing of Terminal 74773, which the bot
/// takes, `quest_plan`). The slots are the Exile route's rule over the nine Quest2 rows: each
/// slot the script credits, quest 10530 ending Achieved.
fn dominion_route() -> List(Checkpoint) {
  list.flatten([
    [Entered],
    chain_quest(10_521, objectives: [0, 1, 2, 3, 4], ends: completed),
    chain_quest(10_532, objectives: [0, 1, 2, 3, 4], ends: completed),
    chain_quest(10_524, objectives: [0, 1, 2, 3, 4, 5], ends: completed),
    chain_quest(10_533, objectives: [0], ends: completed),
    chain_quest(10_526, objectives: [0, 1, 2, 3, 4, 5], ends: completed),
    chain_quest(10_541, objectives: [1, 2], ends: completed),
    chain_quest(10_522, objectives: [0, 1, 2], ends: completed),
    chain_quest(10_523, objectives: [0, 1, 2, 3, 4], ends: completed),
    chain_quest(10_530, objectives: [0, 1, 2], ends: achieved),
    [Landed(1387)],
  ])
}

fn exile_route() -> List(Checkpoint) {
  list.flatten([
    [Entered],
    chain_quest(10_513, objectives: [0, 1, 2, 3, 4], ends: completed),
    chain_quest(10_527, objectives: [0, 1, 2, 3, 4], ends: completed),
    chain_quest(10_518, objectives: [0, 1, 2, 3, 4, 5], ends: completed),
    chain_quest(10_529, objectives: [0], ends: completed),
    chain_quest(10_525, objectives: [0, 1, 2, 3, 4, 5], ends: completed),
    chain_quest(10_540, objectives: [1, 2], ends: completed),
    chain_quest(10_519, objectives: [0, 1, 2], ends: completed),
    chain_quest(10_520, objectives: [0, 1, 2, 3, 4], ends: completed),
    chain_quest(10_528, objectives: [0, 1, 2], ends: achieved),
    [Landed(426)],
  ])
}

/// One quest of a route: told Accepted, each slot credited, then told in the state it ends in.
pub fn chain_quest(
  quest_id: Int,
  objectives objectives: List(Int),
  ends ends: Int,
) -> List(Checkpoint) {
  list.flatten([
    [QuestTold(quest_id:, state: accepted)],
    list.map(objectives, fn(objective_index) {
      ObjectiveCredited(quest_id:, objective_index:)
    }),
    [QuestTold(quest_id:, state: ends)],
  ])
}

/// Whether the frames show the checkpoint.
fn shows(
  frames frames: List(Frame),
  checkpoint checkpoint: Checkpoint,
) -> Bool {
  case checkpoint {
    Entered -> game_client.entry_ended(frames)
    QuestTold(quest_id:, state:) ->
      list.any(
        bot_frames.decoded(frames, quest_state.message_id, quest_state.decode),
        fn(told) { told.quest_id == quest_id && told.state == state },
      )
    ObjectiveCredited(quest_id:, objective_index:) ->
      list.any(
        bot_frames.decoded(
          frames,
          quest_objective_progress.message_id,
          quest_objective_progress.decode,
        ),
        fn(told) {
          told.quest_id == quest_id && told.objective_index == objective_index
        },
      )
    Landed(world_id:) ->
      case
        list.reverse(bot_frames.decoded(
          frames,
          enter_world.message_id,
          enter_world.decode,
        ))
      {
        [entered, ..] -> entered.world_id == world_id
        [] -> False
      }
  }
}

/// How many leading checkpoints of the route the frames show.
pub fn reached(faction_id faction_id: Int, frames frames: List(Frame)) -> Int {
  list.take_while(route(faction_id:), fn(checkpoint) {
    shows(frames:, checkpoint:)
  })
  |> list.length
}

/// How a run ended: at the route's last checkpoint, or stopped for a reason.
pub type Ended {
  Finished
  Stopped(reason: String)
}

/// A run that stopped nowhere and did not reach the route's last checkpoint.
pub type NotLanded {
  NotLanded(reached: Int, of: Int)
}

/// How a run ended: stopped for the reason the bot gave, or finished when it reached the
/// route's last checkpoint.
pub fn ended(
  faction_id faction_id: Int,
  reached reached: Int,
  stopped stopped: Option(String),
) -> Result(Ended, NotLanded) {
  case stopped {
    Some(reason) -> Ok(Stopped(reason:))
    None ->
      case reached == list.length(route(faction_id:)) {
        True -> Ok(Finished)
        False -> Error(NotLanded(reached:, of: list.length(route(faction_id:))))
      }
  }
}

/// One row's run: its key, the route it played, the checkpoints it reached and how it ended.
pub type Measured {
  Measured(
    key: String,
    route: String,
    reached: Int,
    ended: Ended,
    /// The level the bot's own unit was last told (0x938 stat 10).
    level: Int,
    /// The last quest told Completed, 0 for none.
    last_quest: Int,
    /// The quests the bot played that were told Completed after the landing.
    after_landing: Int,
    /// The quests told Completed after the landing whose every required slot is a stand-in
    /// the server credits itself (`quest_plan.stood_in`): the bot only waited on them.
    stood_in: Int,
    /// The quests the bot set aside, in the order it set them aside.
    set_aside: List(quest_plan.Aside),
  )
}

/// The frames after the landing's 0xAD; none for a run that never departed.
fn after_the_landing(frames frames: List(Frame)) -> List(Frame) {
  bot_frames.at_enter_world(frames, nth: 2).1
}

/// The unit id of the player the first 0x262 of the frames creates, if the frames hold one.
fn player_unit_in(frames frames: List(Frame)) -> Result(Int, Nil) {
  game_client.player_created_in(frames:)
  |> result.map(fn(player) { player.unit_id })
}

/// The level the bot's own unit was last told (0x938 stat 10, `game_client.LevelIs`): the
/// unit the entry's 0x262 creates, or the one the landing's creates; 0 when none was told.
pub fn level_reached(frames frames: List(Frame)) -> Int {
  let own =
    [
      player_unit_in(frames:),
      player_unit_in(frames: after_the_landing(frames:)),
    ]
    |> list.filter_map(fn(unit) { unit })
  game_client.levels_in(frames:, units: own)
  |> list.last
  |> result.unwrap(or: 0)
}

/// The quests told Completed (0x35C state 3) in the frames, in the order told.
fn completed_in(frames frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(frames, quest_state.message_id, quest_state.decode)
  |> list.filter(fn(told) { told.state == completed })
  |> list.map(fn(told) { told.quest_id })
}

/// The last quest told Completed (0x35C state 3), 0 for none.
pub fn last_quest(frames frames: List(Frame)) -> Int {
  list.last(completed_in(frames:)) |> result.unwrap(or: 0)
}

/// The quests told Completed after the landing, each once: those the bot played, and those
/// whose every required slot is a stand-in the server credits itself.
pub type Finishes {
  Finishes(played: Int, stood_in: Int)
}

/// How many quests were told Completed after the landing, each once, split by whether
/// `stood_in` says the quest was only waited on.
pub fn finished_after_landing(
  frames frames: List(Frame),
  stood_in stood_in: fn(Int) -> Bool,
) -> Finishes {
  let #(waited_on, played) =
    completed_in(frames: after_the_landing(frames:))
    |> list.unique
    |> list.partition(stood_in)
  Finishes(played: list.length(played), stood_in: list.length(waited_on))
}

/// One class-and-faction row of the measure and the CharacterCreation row it creates.
pub type Row {
  Row(key: String, creation_id: Int, class_id: Int, faction_id: Int)
}

/// The class names of `Class.enumName`, by class id.
fn class_name(class_id: Int) -> Result(String, Nil) {
  case class_id {
    1 -> Ok("Warrior")
    2 -> Ok("Engineer")
    3 -> Ok("ESPer")
    4 -> Ok("Medic")
    5 -> Ok("Stalker")
    7 -> Ok("Spellslinger")
    _ -> Error(Nil)
  }
}

/// The faction names by Faction2 id: 166 the Dominion, 167 the Exile (`start_place`).
fn faction_name(faction_id: Int) -> Result(String, Nil) {
  case faction_id {
    166 -> Ok("Dominion")
    167 -> Ok("Exile")
    _ -> Error(Nil)
  }
}

/// The twelve rows, in the order of their creation ids: the enabled CharacterCreation rows
/// of start 4, race 1, sex 1.
pub fn rows(creations creations: List(CharacterCreation)) -> List(Row) {
  creations
  |> list.filter(fn(creation) {
    creation.enabled
    && creation.character_creation_start_enum == 4
    && creation.race_id == 1
    && creation.sex == 1
  })
  |> list.filter_map(fn(creation) {
    use class <- result.try(class_name(creation.class_id))
    use faction <- result.try(faction_name(creation.faction_id))
    Ok(Row(
      key: class <> " " <> faction,
      creation_id: creation.id,
      class_id: creation.class_id,
      faction_id: creation.faction_id,
    ))
  })
  |> list.sort(fn(left, right) {
    int.compare(left.creation_id, right.creation_id)
  })
}

/// The rows of one faction, in the order of `rows`: a half of the measure, which a test of its
/// own runs on a server of its own.
pub fn half(rows rows: List(Row), faction_id faction_id: Int) -> List(Row) {
  list.filter(rows, fn(row) { row.faction_id == faction_id })
}

/// The runs whose key is the key of one of `rows`, in the order of `runs`: the baseline of a
/// half.
pub fn restrict(
  runs runs: List(Measured),
  to rows: List(Row),
) -> List(Measured) {
  let keys = list.map(rows, fn(row) { row.key })
  list.filter(runs, fn(run) { list.contains(keys, run.key) })
}

/// The checkpoints of the route of this name; none for a name no faction's route has.
fn route_named(name name: String) -> List(Checkpoint) {
  [exile_route_record(), dominion_route_record()]
  |> list.find(fn(route) { route.name == name })
  |> result.map(fn(route) { route.checkpoints })
  |> result.unwrap([])
}

/// The baseline line of a run: its key, route, checkpoints reached, way of ending, level, last
/// quest, quests played to the end after the landing, quests stood in and quests set aside,
/// each after a tab; or why the run cannot be written.
pub fn baseline_line(
  measured measured: Measured,
) -> Result(String, WriteError) {
  use ending <- result.try(describe_ending(measured.ended))
  use set_aside <- result.map(describe_aside(measured.set_aside))
  string.join(
    [
      measured.key,
      measured.route,
      int.to_string(measured.reached),
      ending,
      int.to_string(measured.level),
      int.to_string(measured.last_quest),
      int.to_string(measured.after_landing),
      int.to_string(measured.stood_in),
      set_aside,
    ],
    "\t",
  )
}

/// Why a run cannot be written as a baseline line or a table row.
pub type WriteError {
  /// The words of a quest set aside hold ` | `, a tab or a newline, which the line's format
  /// parts its entries and fields by.
  UnwritableWords(quest_id: Int, words: String)
  /// The words of the stop a run ended in hold a tab or a newline, which the line's format
  /// parts its fields and lines by.
  UnwritableEnding(words: String)
}

/// The words of a write error, for a failure text.
pub fn describe_write_error(error error: WriteError) -> String {
  case error {
    UnwritableWords(quest_id:, words:) ->
      "the words of quest "
      <> int.to_string(quest_id)
      <> " hold a separator, a tab or a newline: "
      <> shown(words)
    UnwritableEnding(words:) ->
      "the words of the stop the run ended in hold a tab or a newline: "
      <> shown(words)
  }
}

/// Words with their tabs and newlines spelled out, to be read in one line of a failure text.
fn shown(words: String) -> String {
  words
  |> string.replace(each: "\t", with: "\\t")
  |> string.replace(each: "\n", with: "\\n")
}

/// The words the quests set aside are printed in: `none` for no quest, else each as
/// `quest:slot:kind:words` (a dash for a quest set aside at no slot, the kind's name from
/// `aside_kind.name`), in the order set aside, joined by ` | `; or the first entry whose words
/// hold what parts the line.
fn describe_aside(
  set_aside: List(quest_plan.Aside),
) -> Result(String, WriteError) {
  case set_aside {
    [] -> Ok("none")
    _ ->
      list.try_map(set_aside, describe_entry)
      |> result.map(string.join(_, aside_separator))
  }
}

fn describe_entry(aside: quest_plan.Aside) -> Result(String, WriteError) {
  use <- bool.guard(
    when: holds_a_separator(aside.reason),
    return: Error(UnwritableWords(quest_id: aside.quest_id, words: aside.reason)),
  )
  let slot = case aside.slot {
    Some(slot) -> int.to_string(slot)
    None -> "-"
  }
  Ok(string.join(
    [
      int.to_string(aside.quest_id),
      slot,
      aside_kind.name(kind: aside.kind),
      aside.reason,
    ],
    ":",
  ))
}

const aside_separator = " | "

/// Whether words hold what the baseline's format parts its entries, fields and lines by: the
/// entry separator, or a tab or a newline. Words ending in the separator's bar are refused too:
/// the next entry's separator would follow them, and the split would take the bar for that
/// entry's start.
fn holds_a_separator(words: String) -> Bool {
  string.contains(words, aside_separator)
  || string.ends_with(words, string.trim_end(aside_separator))
  || holds_a_field_break(words)
}

/// Whether words hold a tab, which parts a line's fields, or a newline, which parts its lines.
fn holds_a_field_break(words: String) -> Bool {
  string.contains(words, "\t") || string.contains(words, "\n")
}

/// The quests set aside as `describe_aside` prints them, or none for words it did not print. The
/// words are what follows the third colon, so they may hold colons.
fn parse_aside(text: String) -> Result(List(quest_plan.Aside), Nil) {
  case text {
    "none" -> Ok([])
    _ -> string.split(text, aside_separator) |> list.try_map(parse_entry)
  }
}

fn parse_entry(entry: String) -> Result(quest_plan.Aside, Nil) {
  use #(quest, rest) <- result.try(string.split_once(entry, ":"))
  use #(slot, rest) <- result.try(string.split_once(rest, ":"))
  use #(kind, reason) <- result.try(string.split_once(rest, ":"))
  use quest_id <- result.try(int.parse(quest))
  use slot <- result.try(case slot {
    "-" -> Ok(None)
    _ -> result.map(int.parse(slot), Some)
  })
  use kind <- result.map(aside_kind.named(name: kind))
  quest_plan.Aside(quest_id:, slot:, kind:, reason:)
}

/// The words a run's ending is printed in, or the stop's words when they hold a tab or a
/// newline.
fn describe_ending(ended: Ended) -> Result(String, WriteError) {
  case ended {
    Finished -> Ok(described_ending(ended))
    Stopped(reason:) -> {
      use <- bool.guard(
        when: holds_a_field_break(reason),
        return: Error(UnwritableEnding(words: reason)),
      )
      Ok(described_ending(ended))
    }
  }
}

/// The ending in words for a failure text, whether or not it can be written: a stop's tabs and
/// newlines are spelled out.
fn described_ending(ended: Ended) -> String {
  case ended {
    Finished -> "finished"
    Stopped(reason:) -> "stopped: " <> shown(reason)
  }
}

/// Why a baseline file does not parse.
pub type BaselineError {
  /// A line has not the nine tab-separated fields of a baseline line, or its last field is
  /// neither `none` nor quests set aside as `quest:slot:kind:words`, with a kind of
  /// `aside_kind`.
  BadLine(line: String)
  /// A number of this row (checkpoints, level, last quest, quests played after the landing or
  /// quests stood in) is no number.
  NotANumber(key: String)
  /// The ending of this row is neither `finished` nor `stopped: REASON`.
  UnknownEnding(key: String)
}

/// The baseline file's runs, one line each, or why a line does not parse.
pub fn parse_baseline(
  text text: String,
) -> Result(List(Measured), BaselineError) {
  string.split(text, "\n")
  |> list.filter(fn(line) { string.trim(line) != "" })
  |> list.try_map(parse_line)
}

fn parse_line(line: String) -> Result(Measured, BaselineError) {
  case string.split(line, "\t") {
    [
      key,
      route,
      reached,
      ended,
      level,
      last_quest,
      after_landing,
      stood_in,
      set_aside,
    ] -> {
      let number = fn(text) {
        int.parse(text) |> result.replace_error(NotANumber(key:))
      }
      use reached <- result.try(number(reached))
      use level <- result.try(number(level))
      use last_quest <- result.try(number(last_quest))
      use after_landing <- result.try(number(after_landing))
      use stood_in <- result.try(number(stood_in))
      use ended <- result.try(case ended {
        "finished" -> Ok(Finished)
        "stopped: " <> reason -> Ok(Stopped(reason:))
        _ -> Error(UnknownEnding(key:))
      })
      use set_aside <- result.try(
        parse_aside(set_aside) |> result.replace_error(BadLine(line:)),
      )
      Ok(Measured(
        key:,
        route:,
        reached:,
        ended:,
        level:,
        last_quest:,
        after_landing:,
        stood_in:,
        set_aside:,
      ))
    }
    _ -> Error(BadLine(line:))
  }
}

/// The table printed for a set of runs: a line for each, with the checkpoints of the route and
/// the columns past the landing.
pub fn table(measured measured: List(Measured)) -> Result(String, WriteError) {
  let header =
    "row\troute\treached\tof\tending\tlevel\tlast quest\tquests played after the landing\tquests stood in\tquests set aside"
  use lines <- result.map(
    list.try_map(measured, fn(run) {
      use ending <- result.try(describe_ending(run.ended))
      use set_aside <- result.map(describe_aside(run.set_aside))
      string.join(
        [
          run.key,
          run.route,
          int.to_string(run.reached),
          int.to_string(list.length(route_named(run.route))),
          ending,
          int.to_string(run.level),
          int.to_string(run.last_quest),
          int.to_string(run.after_landing),
          int.to_string(run.stood_in),
          set_aside,
        ],
        "\t",
      )
    }),
  )
  string.join([header, ..lines], "\n")
}

/// How a run differs from its baseline row.
pub type Mismatch {
  /// The runs played routes of other names, so their checkpoints do not compare.
  NotComparable(baseline: Measured, measured: Measured)
  /// The run reached fewer checkpoints, or as many and finished fewer quests after the landing.
  Regression(baseline: Measured, measured: Measured)
  /// The run reached more checkpoints, or as many and finished more quests after the landing:
  /// the baseline is to be raised in the same change.
  Gain(baseline: Measured, measured: Measured)
  /// The run went as far and ended another way, or at another level or last quest, or stood
  /// in another number of quests, or set other quests aside, or the same quests under other kinds
  /// or in other words.
  Changed(baseline: Measured, measured: Measured)
}

/// The failure text of a mismatch; all but a regression end with the baseline line to
/// record.
pub fn describe_mismatch(mismatch mismatch: Mismatch) -> String {
  let record = fn(measured: Measured) {
    case baseline_line(measured) {
      Ok(line) -> "; record it in the baseline: " <> line
      Error(error) ->
        "; it cannot be recorded: " <> describe_write_error(error:)
    }
  }
  case mismatch {
    NotComparable(baseline:, measured:) ->
      measured.key
      <> ": the route "
      <> measured.route
      <> " is not comparable with the baseline's "
      <> baseline.route
      <> record(measured)
    Regression(baseline:, measured:) ->
      measured.key
      <> ": a regression, "
      <> progress_of(measured)
      <> " where the baseline holds "
      <> progress_of(baseline)
    Gain(baseline:, measured:) ->
      measured.key
      <> ": a gain, "
      <> progress_of(measured)
      <> " where the baseline holds "
      <> progress_of(baseline)
      <> record(measured)
    Changed(baseline:, measured:) ->
      measured.key
      <> ": at the same checkpoints and quests after the landing it ended "
      <> described_ending(measured.ended)
      <> " at level "
      <> int.to_string(measured.level)
      <> " with last quest "
      <> int.to_string(measured.last_quest)
      <> " where the baseline holds "
      <> described_ending(baseline.ended)
      <> " at level "
      <> int.to_string(baseline.level)
      <> " with last quest "
      <> int.to_string(baseline.last_quest)
      <> "; it stood in "
      <> int.to_string(measured.stood_in)
      <> " quests where the baseline holds "
      <> int.to_string(baseline.stood_in)
      <> "; it set aside "
      <> described_aside(measured.set_aside)
      <> " where the baseline holds "
      <> described_aside(baseline.set_aside)
      <> record(measured)
  }
}

/// The set-aside quests in words for a failure text, whether or not they can be written.
fn described_aside(set_aside: List(quest_plan.Aside)) -> String {
  result.unwrap(
    describe_aside(set_aside),
    or: string.join(
      list.map(set_aside, fn(aside) { int.to_string(aside.quest_id) }),
      ", ",
    ),
  )
}

fn progress_of(run: Measured) -> String {
  int.to_string(run.reached)
  <> " checkpoints of the route and "
  <> int.to_string(run.after_landing)
  <> " quests finished after the landing"
}

/// Whether a run of a row holds what its baseline row holds, or how it differs.
pub fn compare_row(
  baseline baseline: Measured,
  measured measured: Measured,
) -> Result(Nil, Mismatch) {
  use <- bool.guard(
    when: baseline.route != measured.route,
    return: Error(NotComparable(baseline:, measured:)),
  )
  let by_checkpoints = int.compare(measured.reached, baseline.reached)
  let by_quests = int.compare(measured.after_landing, baseline.after_landing)
  let level_ok = level_held(baseline:, measured:)
  case order.break_tie(by_checkpoints, by_quests) {
    order.Lt -> Error(Regression(baseline:, measured:))
    order.Gt -> Error(Gain(baseline:, measured:))
    order.Eq
      if baseline.ended == measured.ended
      && level_ok
      && baseline.last_quest == measured.last_quest
      && baseline.stood_in == measured.stood_in
      && baseline.set_aside == measured.set_aside
    -> Ok(Nil)
    order.Eq -> Error(Changed(baseline:, measured:))
  }
}

/// The level whose next level, 5, needs 4320 XP (`XpPerLevel`) that the Exile route's quests
/// leave a few XP short of.
const exile_edge_level = 4

/// Whether a run's level is the baseline's. On the Exile route it may also be the other side
/// of level 5's XP: all six rows play the same 17 quests for 3619 XP and 33 kills, and end at
/// 4305 XP with 686 kill XP (level 4) or, with a few more kills, above 4320 (the Medic's 4330,
/// level 5), so a kill more or less decides between 4 and 5. This is a marked guess pending
/// Jim's yes: it weakens the level column of the baseline, by one rule for every row of the
/// route. Any other row's level, and any other gap, is held exactly.
fn level_held(
  baseline baseline: Measured,
  measured measured: Measured,
) -> Bool {
  let on_the_edge =
    int.min(baseline.level, measured.level) == exile_edge_level
    && int.max(baseline.level, measured.level) == exile_edge_level + 1
  baseline.level == measured.level
  || { baseline.route == route_name(faction_id: exile_faction) && on_the_edge }
}

/// The failures of a whole run against the baseline: none when each row of `rows` is held
/// once on each side and every pair compares.
pub fn compare(
  baseline baseline: List(Measured),
  measured measured: List(Measured),
  rows rows: List(Row),
) -> List(String) {
  let known = list.map(rows, fn(row) { row.key })
  let unknown =
    list.filter(list.append(baseline, measured), fn(run) {
      !list.contains(known, run.key)
    })
    |> list.map(fn(run) { run.key })
    |> list.unique
    |> list.map(fn(key) { key <> ": a row that is none of the twelve" })
  let each_row =
    list.flat_map(known, fn(key) {
      case
        list.filter(baseline, fn(run) { run.key == key }),
        list.filter(measured, fn(run) { run.key == key })
      {
        [held], [run] ->
          case compare_row(baseline: held, measured: run) {
            Ok(Nil) -> []
            Error(mismatch) -> [describe_mismatch(mismatch)]
          }
        [], [run] -> [
          key
          <> ": the baseline has no row; "
          <> case baseline_line(run) {
            Ok(line) -> "record it: " <> line
            Error(error) ->
              "it cannot be recorded: " <> describe_write_error(error:)
          },
        ]
        _, [] -> [key <> ": the run measured no row"]
        [_, _, ..], _ -> [key <> ": the baseline holds the row more than once"]
        _, [_, _, ..] -> [key <> ": the run measured the row more than once"]
      }
    })
  list.append(unknown, each_row)
}

/// The quests the finished rows set aside, by kind, and the rows that ended in a stop, listed
/// apart: the stop is what blocked such a row, so its quests are in no kind. The rows measured
/// are all of them, stopped rows too, so a kind's rows are of the whole set.
pub type Blocked {
  Blocked(
    rows_measured: Int,
    kinds: List(KindBlocked),
    stopped: List(StoppedRow),
  )
}

/// The rows a kind blocked and the quests it set aside in them.
pub type KindBlocked {
  KindBlocked(kind: aside_kind.Kind, rows: List(String), quests: List(Int))
}

/// A row that ended in a stop, with the stop's words.
pub type StoppedRow {
  StoppedRow(key: String, words: String)
}

/// The kinds of the quests the finished rows set aside, in the order the kinds are declared,
/// each with the rows that set one aside, in the order measured, and the quests set aside of it
/// in them, lowest first; and the rows that ended in a stop.
pub fn blocked_by(measured measured: List(Measured)) -> Blocked {
  let finished = list.filter(measured, fn(run) { run.ended == Finished })
  let kinds =
    list.filter_map(aside_kind.all(), fn(kind) {
      let setting_aside =
        list.filter(finished, fn(run) { !list.is_empty(asides_of(run, kind:)) })
      case setting_aside {
        [] -> Error(Nil)
        _ ->
          Ok(KindBlocked(
            kind:,
            rows: list.map(setting_aside, fn(run) { run.key }),
            quests: setting_aside
              |> list.flat_map(asides_of(_, kind:))
              |> list.map(fn(aside) { aside.quest_id })
              |> list.unique
              |> list.sort(int.compare),
          ))
      }
    })
  let stopped =
    list.filter_map(measured, fn(run) {
      case run.ended {
        Stopped(reason:) -> Ok(StoppedRow(key: run.key, words: reason))
        Finished -> Error(Nil)
      }
    })
  Blocked(rows_measured: list.length(measured), kinds:, stopped:)
}

/// The quests a run set aside under a kind.
fn asides_of(
  run: Measured,
  kind kind: aside_kind.Kind,
) -> List(quest_plan.Aside) {
  list.filter(run.set_aside, fn(aside) { aside.kind == kind })
}

/// The lines that print what blocks the bots: a line for each kind, most rows blocked first, then
/// most quests, then the kind's name, as the kind's name, `rows N of M`, `quests Q: ids` and the
/// rows, each after a tab; then a line for each row that ended in a stop, as `stopped`, the row
/// and the stop's words.
pub fn blocked_table(blocked blocked: Blocked) -> List(String) {
  let kind_lines =
    ranked_lines(
      rows_measured: blocked.rows_measured,
      kinds: list.map(blocked.kinds, fn(kind_blocked) {
        #(
          aside_kind.name(kind: kind_blocked.kind),
          kind_blocked.rows,
          kind_blocked.quests,
        )
      }),
    )
  let stopped_lines =
    list.map(blocked.stopped, fn(row) {
      string.join(["stopped", row.key, row.words], "\t")
    })
  list.append(kind_lines, stopped_lines)
}

/// The line of each kind of a ranking, as the kind's name, `rows N of M`, `quests Q: ids` and
/// the rows, each after a tab: the kinds given as their name, rows and quests, most rows first,
/// then most quests, then the kind's name (this project's tie order, so the print is the same on
/// every run).
fn ranked_lines(
  rows_measured rows_measured: Int,
  kinds kinds: List(#(String, List(String), List(Int))),
) -> List(String) {
  kinds
  |> list.sort(fn(left, right) {
    int.compare(list.length(right.1), list.length(left.1))
    |> order.break_tie(int.compare(list.length(right.2), list.length(left.2)))
    |> order.break_tie(string.compare(left.0, right.0))
  })
  |> list.map(fn(kind) {
    let #(name, rows, quests) = kind
    string.join(
      [
        name,
        "rows "
          <> int.to_string(list.length(rows))
          <> " of "
          <> int.to_string(rows_measured),
        "quests "
          <> int.to_string(list.length(quests))
          <> ": "
          <> string.join(list.map(quests, int.to_string), ", "),
        string.join(rows, ", "),
      ],
      "\t",
    )
  })
}

/// The quests the zone's check refuses the runs' final logs, by kind, and the number of quests
/// outside the starting zone's family for each run, which no kind ranks (none for a run that has
/// no account of its quests).
pub type Refused {
  Refused(
    rows_measured: Int,
    outside: List(#(String, Int)),
    kinds: List(KindRefused),
  )
}

/// The rows whose final log a kind refused a quest in, and the quests it refused.
pub type KindRefused {
  KindRefused(kind: refusal_kind.Kind, rows: List(String), quests: List(Int))
}

/// A refusal that no kind ranks: a code the client does not give, a quest outside the family
/// (counted apart) or a check that could not be made (a stop of the run).
pub type NoKind {
  NoKind(refusal: quest_plan.Refusal)
}

/// The refusals of the runs' final logs by kind, each run with its row's key: the kinds in the
/// order they are declared, each with the rows that refused a quest for it, in the order given,
/// and the quests refused for it in them, lowest first. A refusal that names no kind is the
/// error, with the refusal.
pub fn refused_by(
  runs runs: List(#(String, quest_plan.Refusals)),
) -> Result(Refused, NoKind) {
  use each_run <- result.map(
    list.try_map(runs, fn(run) {
      list.try_map(run.1.refused, kind_of_refusal)
      |> result.map(fn(kinds) { #(run.0, kinds) })
    }),
  )
  let kinds =
    list.filter_map(refusal_kind.all(), fn(kind) {
      let refusing =
        list.filter_map(each_run, fn(run) {
          case list.filter(run.1, fn(refused) { refused.0 == kind }) {
            [] -> Error(Nil)
            refused -> Ok(#(run.0, list.map(refused, fn(pair) { pair.1 })))
          }
        })
      case refusing {
        [] -> Error(Nil)
        _ ->
          Ok(KindRefused(
            kind:,
            rows: list.map(refusing, fn(run) { run.0 }),
            quests: refusing
              |> list.flat_map(fn(run) { run.1 })
              |> list.unique
              |> list.sort(int.compare),
          ))
      }
    })
  Refused(
    rows_measured: list.length(runs),
    outside: list.map(runs, fn(run) { #(run.0, list.length(run.1.outside)) }),
    kinds:,
  )
}

/// The kind a refusal of the zone's check is, with its quest. A code the client does not give,
/// and a refusal the groups of `Refusals` keep apart (a quest outside the family, a check that
/// could not be made), have no kind: none is chosen for them.
fn kind_of_refusal(
  refusal refusal: quest_plan.Refusal,
) -> Result(#(refusal_kind.Kind, Int), NoKind) {
  case refusal {
    quest_plan.Declined(quest_id:, code:) ->
      refusal_kind.of_code(code:)
      |> result.map(fn(kind) { #(kind, quest_id) })
      |> result.replace_error(NoKind(refusal:))
    quest_plan.NotRead(quest_id:, ..) ->
      Ok(#(refusal_kind.CheckNotRead, quest_id))
    quest_plan.GiverNotSpawned(quest_id:, ..)
    | quest_plan.GiverHidden(quest_id:, ..) ->
      Ok(#(refusal_kind.NoGiverSpawn, quest_id))
    quest_plan.NoDoor(quest_id:, ..) -> Ok(#(refusal_kind.NoWayThere, quest_id))
    quest_plan.OutsideFamily(..) | quest_plan.ChecksUnreadable(..) ->
      Error(NoKind(refusal:))
  }
}

/// The lines that print why the zone's other quests are not offered: a line for each kind, most
/// rows first, then most quests, then the kind's name, as the kind's name, `rows N of M`,
/// `quests Q: ids` and the rows, each after a tab; then a line for each row, as `outside`, the
/// row and the number of its quests outside the family.
pub fn refused_table(refused refused: Refused) -> List(String) {
  let kind_lines =
    ranked_lines(
      rows_measured: refused.rows_measured,
      kinds: list.map(refused.kinds, fn(kind_refused) {
        #(
          refusal_kind.name(kind: kind_refused.kind),
          kind_refused.rows,
          kind_refused.quests,
        )
      }),
    )
  let outside_lines =
    list.map(refused.outside, fn(row) {
      string.join(["outside", row.0, int.to_string(row.1)], "\t")
    })
  list.append(kind_lines, outside_lines)
}
