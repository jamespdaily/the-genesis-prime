//// The Challenge log: the challenges of the player's zone, the one the player has started, its
//// counts and tiers and how it ends. Every decision is a pure function of the book and the
//// input; the character rule carries the frames to the client.
////
//// ```
//// zone reported ─▶ the zone's challenges (first scope) ─▶ 0xC7 (kind 13 first when the client held a list)
//// 0xC5 activate ─▶ listed, in its area, under its limit, nothing else active ─▶ 0xC7 + 0xC6 kind 1
//// a kill        ─▶ the target group holds the unit ─▶ 0xC7 (the count) + 0xC6 kind 9 for each tier
////                  reached, or 0xC7 + 0xC6 kind 8 + the reward track 0x7CD at the last tier
//// the time limit, abandon, leaving the area ─▶ 0xC7 with active 0, then 0xC6 kind 4, 3 or 5; the
////                  time limit and leaving the area after a tier add that tier's reward points
//// ```
////
//// - **The first scope** is a Combat row (challengeTypeEnum 0) with no flags whose tiers all
////   count above 0, that names a target group and has no trigger volume restriction. The other rows need a public event, a path, a trigger volume or an item, which
////   this rule does not read (`gaps`).
//// - **The record** the client reads (`opcode.0xc7`, `challenge.record`): a record replaces the
////   challenge's entry; the tier goals are the ChallengeTier counts; a Combat challenge whose
////   goal is above 1 is read in percent, the count over the last tier's goal.
//// - **A tier** is reached when the count reaches the tier's goal; the last tier completes the
////   challenge. The value of kinds 8 and 9 is the 0-based index of the tier, which the client
////   shows plus 1 (`opcode.0xc6`).
//// - **Marked guesses** (bezgelor's challenge.ex, a lead and no more): the time limit
////   (`time_limit_ms`), a kill of a unit in the row's target group counts 1, the reward points
////   (`reward_formula`) and a leave of the area that ends the challenge at once.

import genesis_prime/character/reward/contract_track
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/challenge_event.{ChallengeEvent}
import genesis_prime/data/message/challenge_record.{
  type ChallengeRecord, ChallengeRecord,
}
import genesis_prime/data/message/challenge_records.{ChallengeRecords}
import genesis_prime/data/table/challenge.{type Challenge}
import genesis_prime/data/table/challenge_tier
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{
  ChallengeId, ChallengeTierId, GameFormulaId, RewardTrackId, TargetGroupId,
}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/reward_track
import genesis_prime/data/table/target_group as target_group_table
import genesis_prime/data/world/target_group
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/player/top_zone
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The time the server gives a started challenge, in milliseconds. A guess: bezgelor's challenge
/// duration; the client holds the duration in the record and the row has none.
pub const time_limit_ms = 300_000

/// The GameFormula row whose first three integers are the points the first, second and third tier
/// add to the reward track. A guess: bezgelor's formula for challenge reward points and its
/// per-tier reading; the load requires the row.
pub const reward_formula = 1268

/// The choices of 0xC5 the client sends (`opcode.0xc5`).
const activate = 1

const abandon = 2

const accept_share = 14

const reject_share = 15

/// The kinds of 0xC6 the server sends (`opcode.0xc6`).
const kind_activated = 1

const kind_abandoned = 3

const kind_ended_by_time = 4

const kind_left_area = 5

const kind_completed = 8

const kind_tier_achieved = 9

const kind_clear_records = 13

/// Why a row is outside the first scope.
pub type Reason {
  /// The row's challengeTypeEnum is not 0 (Combat).
  OfType(challenge_type: Int)
  /// A Combat row whose challengeFlags are not 0.
  OfFlags
  /// A Combat row with flags 0 that holds no tier, or a tier that counts 0.
  ZeroTier
  /// A Combat row with flags 0 and counting tiers that names no target group.
  NoTarget
  /// A Combat row with flags 0 and counting tiers whose triggerVolume2IdRestriction is set.
  InTriggerVolume
}

/// Whether the server plays a row.
pub type Scope {
  First
  Outside(reason: Reason)
}

/// The counts of the tiers a row names, in tier order.
pub fn goals(
  tables tables: table_store.Tables,
  row row: Challenge,
) -> List(Int) {
  [row.challenge_tier_id00, row.challenge_tier_id01, row.challenge_tier_id02]
  |> list.filter(fn(tier_id) { tier_id != 0 })
  |> list.filter_map(fn(tier_id) {
    challenge_tier.get(tables:, id: ChallengeTierId(tier_id))
    |> result.map(fn(tier) { tier.count })
    |> result.replace_error(Nil)
  })
}

/// The scope of a row of the Challenge table.
pub fn scope(tables tables: table_store.Tables, row row: Challenge) -> Scope {
  use <- bool.guard(
    row.challenge_type_enum != 0,
    Outside(reason: OfType(challenge_type: row.challenge_type_enum)),
  )
  use <- bool.guard(row.challenge_flags != 0, Outside(reason: OfFlags))
  let goals = goals(tables:, row:)
  use <- bool.guard(
    goals == [] || list.any(goals, fn(goal) { goal <= 0 }),
    Outside(reason: ZeroTier),
  )
  use <- bool.guard(row.target == 0, Outside(reason: NoTarget))
  use <- bool.guard(
    row.trigger_volume2_id_restriction != 0,
    Outside(reason: InTriggerVolume),
  )
  First
}

/// The rows in the first scope whose worldZoneId is the zone or one of its parents, in id order.
pub fn listed_in(
  tables tables: table_store.Tables,
  world_zone_id world_zone_id: Int,
) -> List(Challenge) {
  let zones = top_zone.chain(tables:, world_zone_id:)
  challenge.all(tables)
  |> list.filter(fn(row) {
    list.contains(zones, row.world_zone_id) && scope(tables, row) == First
  })
  |> list.sort(fn(left, right) { int.compare(left.id, right.id) })
}

/// The columns of a Challenge row that must name a row, for the load.
pub fn requirements() -> List(table_store.Requirement) {
  let tier_exists = fn(tables, id) {
    result.is_ok(challenge_tier.get(tables:, id: ChallengeTierId(id)))
  }
  [
    named(
      column: "challengeTierId00",
      to: "ChallengeTier",
      exists: tier_exists,
      of: fn(row) { row.challenge_tier_id00 },
    ),
    named(
      column: "challengeTierId01",
      to: "ChallengeTier",
      exists: tier_exists,
      of: fn(row) { row.challenge_tier_id01 },
    ),
    named(
      column: "challengeTierId02",
      to: "ChallengeTier",
      exists: tier_exists,
      of: fn(row) { row.challenge_tier_id02 },
    ),
    named(
      column: "rewardTrackId",
      to: "RewardTrack",
      exists: fn(tables, id) {
        result.is_ok(reward_track.get(tables:, id: RewardTrackId(id)))
      },
      of: fn(row) { row.reward_track_id },
    ),
    named(
      column: "target",
      to: "TargetGroup",
      exists: fn(tables, id) {
        result.is_ok(target_group_table.get(tables:, id: TargetGroupId(id)))
      },
      of: fn(row) {
        // Only a type 0 row's target is a TargetGroup; the other types' targets name
        // other things (45 type 1 rows hold numbers no TargetGroup has).
        case row.challenge_type_enum {
          0 -> row.target
          _ -> 0
        }
      },
    ),
    formula_requirement.row_present(
      from_table: "the challenge's reward points",
      id: reward_formula,
    ),
  ]
}

/// The requirement that the rows a column names exist; a column that holds 0 names none.
fn named(
  column column: String,
  to to_table: String,
  exists exists: fn(table_store.Tables, Int) -> Bool,
  of id_of: fn(Challenge) -> Int,
) -> table_store.Requirement {
  table_store.Requirement(
    from_table: "Challenge",
    column:,
    to_table:,
    missing: fn(tables) {
      challenge.all(tables)
      |> list.map(id_of)
      |> list.filter(fn(id) { id != 0 && !exists(tables, id) })
    },
  )
}

/// What the book holds of the challenge the player has started.
pub type Active {
  Active(challenge_id: Int, count: Int, tiers: Int, ends_at_ms: Int)
}

/// What the server holds of the player's challenges in this stay.
pub type Book {
  Book(
    /// The zone the client's list was built for; none before the first.
    zone: Option(Int),
    /// The challenges the client's list holds, by id.
    listed: List(Int),
    active: Option(Active),
    /// The times a challenge was completed, by id.
    completions: Dict(Int, Int),
    /// The points of each reward track the completions added, by RewardTrack id.
    points: Dict(Int, Int),
  )
}

/// A book with nothing listed, started or completed.
pub fn new() -> Book {
  Book(
    zone: None,
    listed: [],
    active: None,
    completions: dict.new(),
    points: dict.new(),
  )
}

/// The character the reward row is chosen for.
pub type Owner =
  contract_track.TrackOwner

/// What one input changed: the book, the frames for the client in order, and what the server
/// could not send, for the log.
pub type Step {
  Step(book: Book, frames: List(Frame), unsent: List(String))
}

fn step(book book: Book, frames frames: List(Frame)) -> Step {
  Step(book:, frames:, unsent: [])
}

/// What a client choice did.
pub type Chosen {
  /// The choice is allowed by the client's own writer, but not by the state: no frame.
  Refused(why: String)
  /// The choice is one the client's own code never sends: the connection ends.
  Malformed(why: String)
  Taken(step: Step)
}

/// The moment the active challenge runs out, or none.
pub fn next_deadline(book book: Book) -> Option(Int) {
  option.map(book.active, fn(active) { active.ends_at_ms })
}

fn row_of(tables tables: table_store.Tables, challenge_id challenge_id: Int) {
  challenge.get(tables:, id: ChallengeId(challenge_id))
}

/// Whether a zone is the row's area: its restriction zone or a child of it, or for a row with no
/// restriction the zones the row is listed under.
fn in_area(
  tables tables: table_store.Tables,
  row row: Challenge,
  world_zone_id world_zone_id: Int,
) -> Bool {
  let zones = top_zone.chain(tables:, world_zone_id:)
  case row.world_zone_id_restriction {
    0 -> list.contains(zones, row.world_zone_id)
    restriction -> list.contains(zones, restriction)
  }
}

/// How a record shows its challenge.
type Shown {
  Idle(completions: Int)
  Counting(active: Active, now_ms: Int, completions: Int)
  Ended(count: Int, tiers: Int, completions: Int)
}

fn record_of(
  tables tables: table_store.Tables,
  row row: Challenge,
  shown shown: Shown,
) -> ChallengeRecord {
  let goals = goals(tables:, row:)
  let goal_at = fn(index) {
    list.drop(goals, index) |> list.first |> result.unwrap(0)
  }
  let last = list.last(goals) |> result.unwrap(0)
  let percent = fn(count) { int.min(100, count * 100 / int.max(1, last)) }
  let base =
    ChallengeRecord(
      challenge_id: row.id,
      challenge_type: row.challenge_type_enum,
      word_08: 0,
      word_0c: 0,
      word_10: 0,
      current_count: 0,
      tier_goal: goal_at(0),
      objective_percent: 0,
      tiers_achieved: 0,
      last_reward_tier: 0,
      completion_count: 0,
      unlocked: 1,
      active: 0,
      in_cooldown: 0,
      left_area: 0,
      active_remaining_ms: 0,
      active_duration_ms: time_limit_ms,
      cooldown_remaining_ms: 0,
      word_48: 0,
      left_area_remaining_ms: 0,
      word_50: 0,
      first_tier_goal: goal_at(0),
      second_tier_goal: goal_at(1),
      third_tier_goal: goal_at(2),
    )
  case shown {
    Idle(completions:) -> ChallengeRecord(..base, completion_count: completions)
    Counting(active:, now_ms:, completions:) ->
      ChallengeRecord(
        ..base,
        current_count: active.count,
        tier_goal: goal_at(int.min(active.tiers, list.length(goals) - 1)),
        objective_percent: percent(active.count),
        tiers_achieved: active.tiers,
        completion_count: completions,
        active: 1,
        active_remaining_ms: int.max(0, active.ends_at_ms - now_ms),
      )
    Ended(count:, tiers:, completions:) ->
      ChallengeRecord(
        ..base,
        current_count: count,
        tier_goal: goal_at(int.min(tiers, list.length(goals) - 1)),
        objective_percent: percent(count),
        tiers_achieved: tiers,
        last_reward_tier: int.max(0, tiers - 1),
        completion_count: completions,
      )
  }
}

fn records_frame(records records: List(ChallengeRecord)) -> Frame {
  Frame(
    message_id: challenge_records.message_id,
    body: bit_stream.must(ChallengeRecords(records:), challenge_records.encode),
  )
}

fn event_frame(
  challenge_id challenge_id: Int,
  kind kind: Int,
  value value: Int,
) -> Frame {
  Frame(
    message_id: challenge_event.message_id,
    body: bit_stream.must(
      ChallengeEvent(challenge_id:, kind:, value:),
      challenge_event.encode,
    ),
  )
}

/// The records of the zone's challenges as the client's list, each as the book shows it.
fn listing(
  tables tables: table_store.Tables,
  book book: Book,
  now_ms now_ms: Int,
  rows rows: List(Challenge),
) -> List(ChallengeRecord) {
  list.map(rows, fn(row) {
    let completions = completed(book:, challenge_id: row.id)
    case book.active {
      Some(active) if active.challenge_id == row.id ->
        record_of(
          tables:,
          row:,
          shown: Counting(active:, now_ms:, completions:),
        )
      _ -> record_of(tables:, row:, shown: Idle(completions:))
    }
  })
}

fn completed(book book: Book, challenge_id challenge_id: Int) -> Int {
  dict.get(book.completions, challenge_id) |> result.unwrap(0)
}

/// The book with one more completion of the challenge counted.
fn with_completion(book book: Book, challenge_id challenge_id: Int) -> Book {
  let completions = completed(book:, challenge_id:) + 1
  Book(
    ..book,
    completions: dict.insert(book.completions, challenge_id, completions),
  )
}

/// How many times a challenge of `after` completed that `before` did not count: a count that
/// fell, as a new stay's book starts, is none.
pub fn completed_since(before before: Book, after after: Book) -> Int {
  dict.fold(after.completions, 0, fn(sum, challenge_id, count) {
    sum + int.max(0, count - completed(book: before, challenge_id:))
  })
}

/// The player entered a zone (the client's report, or the entry): the client's list becomes the
/// zone's challenges. A list the client held is cleared first (kind 13 on id 0, a row the table
/// does not have), and the challenge the player had started ends with kind 5 when the zone is
/// outside its area (`ended`). A zone whose list is the one the client holds sends nothing.
pub fn entered_zone(
  tables tables: table_store.Tables,
  book book: Book,
  owner owner: Owner,
  now_ms now_ms: Int,
  world_zone_id world_zone_id: Int,
) -> Step {
  use <- bool.guard(book.zone == Some(world_zone_id), step(book:, frames: []))
  let rows = listed_in(tables:, world_zone_id:)
  let Step(book: book, frames: left, unsent: unsent) = case book.active {
    Some(active) ->
      case row_of(tables:, challenge_id: active.challenge_id) {
        Ok(row) ->
          case in_area(tables:, row:, world_zone_id:) {
            True -> step(book:, frames: [])
            False ->
              ended(tables:, book:, owner:, row:, active:, kind: kind_left_area)
          }
        Error(Nil) -> step(book: Book(..book, active: None), frames: [])
      }
    None -> step(book:, frames: [])
  }
  let clear = case book.listed {
    [] -> []
    _ -> [event_frame(challenge_id: 0, kind: kind_clear_records, value: 0)]
  }
  let listed = list.map(rows, fn(row) { row.id })
  let book = Book(..book, zone: Some(world_zone_id), listed:)
  let list_frames = case rows {
    [] -> []
    _ -> [records_frame(records: listing(tables:, book:, now_ms:, rows:))]
  }
  Step(book:, frames: list.flatten([left, clear, list_frames]), unsent:)
}

/// The client's 0xC5 choice for a challenge. The share answers 14 and 15 are the client's own
/// sends for any nonzero id (its Lua calls them), so they get no frame and the connection goes on,
/// row or not; the other choices need the Challenge row.
pub fn chosen(
  tables tables: table_store.Tables,
  book book: Book,
  owner owner: Owner,
  now_ms now_ms: Int,
  challenge_id challenge_id: Int,
  choice choice: Int,
) -> Chosen {
  use <- bool.guard(
    choice == accept_share || choice == reject_share,
    Refused(why: "an answer to a share the server never sent"),
  )
  case row_of(tables:, challenge_id:) {
    Error(Nil) -> Malformed(why: "the challenge has no Challenge row")
    Ok(row) ->
      case choice {
        _ if choice == activate -> activated(tables:, book:, now_ms:, row:)
        _ if choice == abandon -> abandoned(tables:, book:, owner:, row:)
        _ -> Malformed(why: "a choice the client's own code does not send")
      }
  }
}

fn activated(
  tables tables: table_store.Tables,
  book book: Book,
  now_ms now_ms: Int,
  row row: Challenge,
) -> Chosen {
  let within_limit =
    row.completion_count == -1
    || completed(book:, challenge_id: row.id) < row.completion_count
  let in_zone = case book.zone {
    Some(zone) -> in_area(tables:, row:, world_zone_id: zone)
    None -> False
  }
  case list.contains(book.listed, row.id), in_zone, within_limit, book.active {
    False, _, _, _ -> Refused(why: "the challenge is not in the zone's list")
    True, False, _, _ ->
      Refused(why: "the player is outside the challenge's area")
    True, True, False, _ ->
      Refused(why: "the challenge's completion limit is reached")
    True, True, True, Some(_) -> Refused(why: "another challenge is active")
    True, True, True, None -> {
      let active =
        Active(
          challenge_id: row.id,
          count: 0,
          tiers: 0,
          ends_at_ms: now_ms + time_limit_ms,
        )
      let book = Book(..book, active: Some(active))
      let completions = completed(book:, challenge_id: row.id)
      Taken(
        step: step(book:, frames: [
          records_frame(records: [
            record_of(
              tables:,
              row:,
              shown: Counting(active:, now_ms:, completions:),
            ),
          ]),
          event_frame(challenge_id: row.id, kind: kind_activated, value: 0),
        ]),
      )
    }
  }
}

fn abandoned(
  tables tables: table_store.Tables,
  book book: Book,
  owner owner: Owner,
  row row: Challenge,
) -> Chosen {
  case book.active {
    Some(active) if active.challenge_id == row.id ->
      Taken(step: ended(
        tables:,
        book:,
        owner:,
        row:,
        active:,
        kind: kind_abandoned,
      ))
    _ -> Refused(why: "the challenge is not active")
  }
}

/// The time limit: a firing at or after the active challenge's end ends it with kind 4 (`ended`);
/// a firing before it changes nothing.
pub fn timer_due(
  tables tables: table_store.Tables,
  book book: Book,
  owner owner: Owner,
  now_ms now_ms: Int,
) -> Step {
  case book.active {
    Some(active) if now_ms >= active.ends_at_ms ->
      case row_of(tables:, challenge_id: active.challenge_id) {
        Ok(row) ->
          ended(tables:, book:, owner:, row:, active:, kind: kind_ended_by_time)
        Error(Nil) -> step(book: Book(..book, active: None), frames: [])
      }
    _ -> step(book:, frames: [])
  }
}

/// The active challenge ends by abandon (kind 3), by the time limit (kind 4) or by leaving the
/// area (kind 5). The client's 0xC7 handler empties the type's active slot only on a record
/// whose active word is 0 (the 0xC6 cases 3, 4 and 5 only remove the tracker), so the record goes
/// first. An abandon shows no tier. The other two show the tiers reached: the client's cases 4
/// and 5 play the fail sound for 0 and show the success for any other value
/// (`challenge.record`), and add the points of the tiers reached to the reward track.
fn ended(
  tables tables: table_store.Tables,
  book book: Book,
  owner owner: Owner,
  row row: Challenge,
  active active: Active,
  kind kind: Int,
) -> Step {
  let tiers = case kind == kind_abandoned {
    True -> 0
    False -> active.tiers
  }
  // An end by time or by leaving the area after a tier is a completion: the client shows it as
  // one (`0x14048e2b0`). That leaving is one too is a marked guess.
  let book = Book(..book, active: None)
  let book = case tiers > 0 {
    True -> with_completion(book:, challenge_id: row.id)
    False -> book
  }
  let completions = completed(book:, challenge_id: row.id)
  let shown = case kind == kind_abandoned {
    True -> Idle(completions:)
    False -> Ended(count: active.count, tiers:, completions:)
  }
  let #(book, reward, unsent) = rewarded(tables:, book:, owner:, row:, tiers:)
  Step(
    book:,
    frames: [
      records_frame(records: [record_of(tables:, row:, shown:)]),
      event_frame(challenge_id: row.id, kind:, value: 0),
      ..reward
    ],
    unsent:,
  )
}

/// A kill of a unit: it counts for the active challenge whose target group holds it.
pub fn killed(
  tables tables: table_store.Tables,
  book book: Book,
  owner owner: Owner,
  now_ms now_ms: Int,
  unit unit: target_group.Unit,
) -> Step {
  case book.active {
    None -> step(book:, frames: [])
    Some(active) ->
      case row_of(tables:, challenge_id: active.challenge_id) {
        Error(Nil) -> step(book:, frames: [])
        Ok(row) ->
          case
            row.target != 0
            && target_group.contains(tables:, group: row.target, unit:)
          {
            False -> step(book:, frames: [])
            True -> counted(tables:, book:, owner:, now_ms:, row:, active:)
          }
      }
  }
}

fn counted(
  tables tables: table_store.Tables,
  book book: Book,
  owner owner: Owner,
  now_ms now_ms: Int,
  row row: Challenge,
  active active: Active,
) -> Step {
  let goals = goals(tables:, row:)
  let count = active.count + 1
  let tiers = list.count(goals, fn(goal) { goal <= count })
  let total = list.length(goals)
  let completions = completed(book:, challenge_id: row.id)
  let reached =
    int.range(from: active.tiers, to: tiers, with: [], run: list.prepend)
    |> list.reverse
  case tiers >= total {
    False -> {
      let active = Active(..active, count:, tiers:)
      step(book: Book(..book, active: Some(active)), frames: [
        records_frame(records: [
          record_of(
            tables:,
            row:,
            shown: Counting(active:, now_ms:, completions:),
          ),
        ]),
        ..list.map(reached, fn(index) {
          event_frame(
            challenge_id: row.id,
            kind: kind_tier_achieved,
            value: index,
          )
        })
      ])
    }
    True -> {
      let book =
        with_completion(book: Book(..book, active: None), challenge_id: row.id)
      let completions = completed(book:, challenge_id: row.id)
      let #(book, reward, unsent) =
        rewarded(tables:, book:, owner:, row:, tiers:)
      Step(
        book:,
        frames: list.flatten([
          [
            records_frame(records: [
              record_of(
                tables:,
                row:,
                shown: Ended(count:, tiers:, completions:),
              ),
            ]),
          ],
          list.map(
            list.take(reached, int.max(0, list.length(reached) - 1)),
            fn(index) {
              event_frame(
                challenge_id: row.id,
                kind: kind_tier_achieved,
                value: index,
              )
            },
          ),
          [
            event_frame(
              challenge_id: row.id,
              kind: kind_completed,
              value: total - 1,
            ),
          ],
          reward,
        ]),
        unsent:,
      )
    }
  }
}

/// The points the tiers reached add to the challenge's reward track (the first `tiers` integers
/// of GameFormula 1268) and the 0x7CD that shows the track; no tier or a row with no reward track
/// adds none, and a track whose rewards the tables cannot give a player is not sent, with the
/// reason for the log.
fn rewarded(
  tables tables: table_store.Tables,
  book book: Book,
  owner owner: Owner,
  row row: Challenge,
  tiers tiers: Int,
) -> #(Book, List(Frame), List(String)) {
  use <- bool.guard(row.reward_track_id == 0 || tiers <= 0, #(book, [], []))
  // The load requires the row (`requirements`), so a missing one is a table swapped after it.
  case game_formula.get(tables:, id: GameFormulaId(reward_formula)) {
    Error(Nil) -> #(book, [], [
      "GameFormula " <> int.to_string(reward_formula) <> " has no row",
    ])
    Ok(formula) -> {
      let gained =
        [formula.dataint0, formula.dataint01, formula.dataint02]
        |> list.take(tiers)
        |> int.sum
      let held =
        { dict.get(book.points, row.reward_track_id) |> result.unwrap(0) }
        + gained
      let book =
        Book(
          ..book,
          points: dict.insert(book.points, row.reward_track_id, held),
        )
      case
        contract_track.challenge_entry(
          tables:,
          owner:,
          reward_track_id: row.reward_track_id,
          points: held,
        )
      {
        Ok(entry) -> #(book, [contract_track.entry_frame(entry:)], [])
        Error(unproven) -> #(book, [], [contract_track.unproven_text(unproven)])
      }
    }
  }
}

/// What the server does not do of the Challenge log.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Challenge log",
      missing: "the server plays only the Combat rows with no flags whose tiers all count above 0, that name a target group and have no trigger volume restriction, 111 of the 643 Challenge rows; the others are never listed: 47 rows of type 1, 214 rows of type 2, 5 rows of type 4, 75 rows of type 5 and 16 rows of type 7 are of a type whose start and count rule the client's tables do not give, 153 rows of type 0 with flags set hold a flag whose meaning is not read, and 20 rows of type 0 with a tier that counts 0 hold a tier no count can reach; 2 rows of type 0 with no flags and tiers above 0 are left out: a row with no target (row 750) has no kill that counts, and a row with a trigger volume restriction (row 248) needs a position the rule does not read",
    ),
    gap.Entry(
      area: "Challenge log",
      missing: "a started challenge has no cooldown, no start location and no shared start: a challenge is started at any place of its area, the share choices (0xC5 14 and 15) get no frame and keep the connection, and the shares 0xA9 and 0xAA are never sent; the server's guesses are the 300000 ms time limit, a kill of a unit in the row's target group counting 1, a leave of the area that ends the challenge at once with no grace time, and an end by the time limit or by leaving the area after a tier that shows the success the client's case reads and adds the points of the tiers reached",
    ),
    gap.Entry(
      area: "Challenge log",
      missing: "completions and reward points are kept only for the stay: a completion limit counts the completions of the stay, the points of each tier reached (the first, second and third integer of GameFormula 1268 for the first, second and third tier, a guess) are shown by one 0x7CD and are lost when the character leaves the map, and the reward track holds no claim of a milestone",
    ),
    gap.Entry(
      area: "Challenge log",
      missing: "31 rows of the first scope name a reward track with no reward row (tracks 29, 31, 32, 34): a completion adds their points and sends no 0x7CD, and whether the client accepts an entry with no reward ids is not settled",
    ),
  ]
}
