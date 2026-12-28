//// A player's experience and level, and what a kill's credit does to them: the pure
//// rule, with its effects for the connection's shell to carry out
//// (genesis_prime/character/character_rule).
////
//// ```
//// map: a creature's death ─▶ KillCredit(unit, creature, faction, level, share) ─▶ the connection
////                            (genesis_prime/map/map, each player owed in full)   (in the world)
//// credited(progress, credit, tables, numbers):
////   gain = round(XpPerLevel.baseQuestXpPerLevel[creature level, at most the highest level]
////                × kill_experience_fraction
////                × Creature2Difficulty.clusterContributionValueDifficulty of the creature's Creature2 row
////                × the multiplier of (creature level − player level, from −4 to 4))
////   gain 0, or the player at the highest level ─▶ nothing changes, nothing is sent
////   else rest = the pool's share of it: min(pool, round(f × gain)), f = GameFormula 341 datafloat0
////        experience' = experience + gain + rest, at most the highest level's minXpForLevel
////        level'      = level.for_experience(experience')
////        pool'       = pool − rest, whatever level it makes
////        ─▶ GainSent(experience' − experience, rest, unit)   0x1ac {added, rest, 0, 2, unit}: the
////           amount added, rest part included, so the client's experience stays the server's at
////           the stop
////        ─▶ LevelRose(level')                0x938 {self, 10, level'}, and a Level news to each viewer
////           (only when level' is above level, once for a crossing of several levels)
//// ```
////
//// - **The amount is the server's choice.** The client has no kill formula: the
////   server sends the amount in 0x1ac (`0x14050cbf0`, `opcode.0x1ac`). The base is the
////   client's XpPerLevel `baseQuestXpPerLevel` at the creature's level, and the fraction and
////   the nine level-difference multipliers are game_number rows, each a server choice
////   (genesis_prime/data/world/game_number, migration 0022). The creature's difficulty
////   weight is the client's Creature2Difficulty `clusterContributionValueDifficulty`; no
////   client code shows that column feeds experience, so using it is a server choice too.
//// - **The 0x1ac values** are the gain in all (the base and the rest part), the rest part taken
////   from the pool, 0 for the third value (the Signature part, `opcode.0x1ac.fields`), kind 2
////   KillCreature (`CombatFloater.CodeEnumExpReason`) and the creature's unit id. The client
////   adds the first to its experience and takes the second from its pool, and prints its base
////   line as the first less the second and the third, so the base is the same with or without
////   a rest part.
//// - **The rested pool** is `Progress.rest_experience`, the word the client's GetRestXp reads
////   in 0x25E (`opcode.0x25e`). A kill takes f times its base from it, f the datafloat0 of
////   GameFormula 341, 0.5: the client's GetRestXpKillCreaturePool covers the pool times
////   (1 + 1/f) of kill experience (`0x14050cbf0`). The client does not send the part, so
////   that the part is f times the base is inferred from that function, and the rounding to
////   the nearest, half up, is the server's choice. The part is limited to the pool and to what
////   the stop at the highest level leaves beyond the base.
//// - **The pool grows while the character is away**, on `accrued`, by the server's guess
////   (the client holds no rule, `opcode.0x25e`): nothing for 15 minutes or less away, then the
////   whole time away earns 5% of the level's span an hour, the pool at most 1.5 spans. These
////   are bezgelor's designed numbers, taken as this project's marked guess; so are that the
////   highest level earns nothing (it has no span), that only kills spend the pool (a quest and
////   a development command do not). A level rise leaves the pool as it is: the client's pool
////   word changes only by 0x25E and 0x1ac, so a cut at the new level's cap would leave the
////   server and the client holding two pools until the next entry; the cap holds at an entry.
//// - **The level** is `genesis_prime/shared/player/level.for_experience`: the highest XpPerLevel id up
////   to GameFormula 145 (50) whose minXpForLevel is at most the experience
////   (`0x140029820`). At the highest level a credit gives nothing, and a gain that crosses
////   into it stops at its minXpForLevel, so a saved experience stays inside the table's
////   levels (rows above it hold 2147483647, `opcode.0x25e.safe_body`).
//// - **A quest's experience** is the same stop and level rise through `gained` with kind 3.
//// - **Not here:** kill objectives, who a kill is owed to
////   (genesis_prime/shared/combat/kill_share), the reward properties RestXpAccrual and
////   RestXpCap (the client names them, and what they scale is not read), and the stats and
////   points a level gives.

import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_difficulty
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId, XpPerLevelId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/xp_per_level
import genesis_prime/data/world/game_number.{type GameNumbers}
import genesis_prime/shared/combat/kill_credit.{type Credit}
import genesis_prime/shared/player/level
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result

/// A player's experience, the level it makes and the rested experience pool beside it,
/// which a kill's rest part is taken from.
pub type Progress {
  Progress(experience: Int, level: Int, rest_experience: Int)
}

/// The source kind a kill's 0x1ac carries, KillCreature (`CombatFloater.CodeEnumExpReason`).
const kill_kind = 2

/// The source kind a quest's 0x1ac carries, Quest (`CombatFloater.CodeEnumExpReason`).
pub const quest_kind = 3

/// The source kind a won public event's 0x1ac carries, PublicEvent
/// (`CombatFloater.CodeEnumExpReason`).
pub const event_kind = 17

/// The source kind a development command's 0x1ac carries, Cheat
/// (`CombatFloater.CodeEnumExpReason`, `opcode.0x1ac.kind.1`).
const cheat_kind = 1

/// The GameFormula row whose datafloat0 is f: a kill's rest part is f times its base experience
/// (`0x14050cbf0`).
const rest_formula = 341

/// What the rested pool reads of the tables, built once when they load: f, the share of a
/// kill's base experience a rest part takes (GameFormula row 341's datafloat0), and the
/// experience each level takes to pass, by level.
type Rested {
  Rested(fraction: Float, spans: Dict(Int, Int))
}

const rested_key: table_store.DerivedKey(Rested) =
  table_store.DerivedKey("RestedExperience")

/// The rested pool's values as a value the tables' load builds once, under the tables' key
/// (genesis_prime/data/table/loader/store `derived`). A missing GameFormula row 341 or 145, or
/// a missing XpPerLevel row up to the highest level, fails the load.
pub fn derivation() -> table_store.Derivation {
  table_store.derivation(key: rested_key, build: fn(tables) {
    use formula <- result.try(
      game_formula.get(tables:, id: GameFormulaId(rest_formula))
      |> result.replace_error(
        "no GameFormula row 341, the share of a kill's experience a rest part takes",
      ),
    )
    use highest <- result.try(
      level.highest_level(tables)
      |> result.replace_error("no GameFormula row 145, the highest level"),
    )
    use rows <- result.map(
      list.try_map(
        int.range(from: highest, to: 0, with: [], run: list.prepend),
        fn(character_level) {
          xp_per_level.get(tables:, id: XpPerLevelId(character_level))
          |> result.replace_error(
            "no XpPerLevel row " <> int.to_string(character_level),
          )
        },
      ),
    )
    let passed =
      list.window_by_2(rows)
      |> list.index_map(fn(pair, index) {
        #(index + 1, pair.1.min_xp_for_level - pair.0.min_xp_for_level)
      })
    Rested(fraction: formula.datafloat0, spans: dict.from_list(passed))
  })
}

/// The seconds away that earn nothing, 15 minutes: a server guess, bezgelor's designed number,
/// since the client holds no accrual rule.
const grace_seconds = 900

/// The percent of a level's span the whole time away earns for each hour: a server guess,
/// bezgelor's designed number.
const earned_percent_per_hour = 5

/// The seconds in an hour, for `earned_percent_per_hour`.
const seconds_in_an_hour = 3600

/// The pool's cap as a share of the level's span, 3 over 2: a server guess, bezgelor's designed
/// number.
const cap_spans_numerator = 3

const cap_spans_denominator = 2

/// What a gain asks the connection to do.
pub type Effect {
  /// 0x1ac of the source `kind` for a gain above 0, naming the unit that gave it (a
  /// creature's for a kill, 0 for a quest): `gain` is the experience added in all, the rest
  /// part included, and `rest` is the part of it taken from the rested pool.
  GainSent(gain: Int, rest: Int, kind: Int, unit_id: Int)
  /// The player's level rose to `level`: 0x938 of stat 10 to its client and a `Level` news
  /// to each viewer, and every holder of the level changes with it.
  LevelRose(level: Int)
}

/// What a credit made of the progress: the new progress and the effects, in order.
pub type Credited {
  Credited(progress: Progress, effects: List(Effect))
}

/// The experience a character enters with: the saved experience, or the least
/// experience of its level when none was saved (`None`), which is what 0x25E sent before
/// experience was saved (`opcode.0x25e.safe_body`). `Error(Nil)` for a level with no
/// XpPerLevel row, which world entry refuses.
pub fn entering(
  tables tables: table_store.Tables,
  level level: Int,
  saved saved: Option(Int),
) -> Result(Int, Nil) {
  use row <- result.map(xp_per_level.get(tables:, id: XpPerLevelId(level)))
  case saved {
    Some(experience) -> experience
    None -> row.min_xp_for_level
  }
}

/// The rested pool a character of `level` enters with, holding `pool` when it left and having
/// been away `offline_seconds`: the same pool for no more than the grace; past it the whole time
/// away earns `earned_percent_per_hour` of the level's span an hour, in whole experience
/// rounded down, and the pool stops at the level's cap. A pool held is not lowered by a time
/// within the grace.
pub fn accrued(
  tables tables: table_store.Tables,
  level character_level: Int,
  pool pool: Int,
  offline_seconds offline_seconds: Int,
) -> Int {
  use <- bool.guard(when: offline_seconds <= grace_seconds, return: pool)
  let span = span(tables:, level: character_level)
  let earned =
    span
    * earned_percent_per_hour
    * offline_seconds
    / { 100 * seconds_in_an_hour }
  int.min(pool + earned, cap(span:))
}

/// The experience a level takes to pass: its next level's minXpForLevel less its own, 0 for the
/// highest level, which has no next level, and for a level above it.
fn span(tables tables: table_store.Tables, level character_level: Int) -> Int {
  table_store.derived(tables:, key: rested_key).spans
  |> dict.get(character_level)
  |> result.unwrap(or: 0)
}

/// The most a pool holds at an entry to a level of this `span`: 1.5 of its spans, 0 at the
/// highest level.
fn cap(span span: Int) -> Int {
  span * cap_spans_numerator / cap_spans_denominator
}

/// The part of a kill's `base` experience the pool gives: f times it, rounded to the nearest
/// (half up), and no more than the pool holds.
fn rest_part(
  base base: Int,
  pool pool: Int,
  tables tables: table_store.Tables,
) -> Int {
  let fraction = table_store.derived(tables:, key: rested_key).fraction
  int.min(pool, float.round(fraction *. int.to_float(base)))
}

/// The experience a kill of the creature gives a player of `player_level`, before the stop at
/// the highest level and without the rest part: the formula
/// in the module's head, rounded, 0 for a level difference that gives nothing and 0 for a creature
/// whose Creature2Difficulty row does not exist (Creature2Difficulty 0, which 17,990
/// Creature2 rows name, has none: kill experience works as the-eldan-experiment's
/// does, which gives 0 there). The creature was spawned from its Creature2 row, and
/// the level-difference multipliers are nine numbers (`game_number`).
pub fn kill_gain(
  credit credit: Credit,
  player_level player_level: Int,
  tables tables: table_store.Tables,
  numbers numbers: GameNumbers,
) -> Int {
  let assert Ok(highest) = level.highest_level(tables)
    as "the load requires GameFormula row 145"
  let assert Ok(row) =
    xp_per_level.get(
      tables:,
      id: XpPerLevelId(int.clamp(credit.level, min: 1, max: highest)),
    )
    as "the load requires an XpPerLevel row for every level from 1 to the highest"
  let assert Ok(creature) = creature2.get(tables:, id: credit.creature_id)
    as "a creature is spawned from a Creature2 row"
  let difficulty =
    creature2_difficulty.get(
      tables:,
      id: creature2.creature2_difficulty_id(creature),
    )
    |> result.map(fn(row) { row.cluster_contribution_value_difficulty })
    |> result.unwrap(or: 0.0)
  let gap = int.clamp(credit.level - player_level, min: -4, max: 4)
  let assert Ok(multiplier) =
    numbers.kill_experience_multipliers |> list.drop(gap + 4) |> list.first
    as "the nine level-gap multipliers are loaded"
  float.round(
    int.to_float(row.base_quest_xp_per_level)
    *. numbers.kill_experience_fraction
    *. difficulty
    *. multiplier,
  )
}

/// The progress after a credit, and what the connection sends for it: a gain that
/// adds nothing (a level difference that gives 0, or the highest level) changes and sends nothing,
/// the gain sent is what was added after the stop at the highest level's
/// minXpForLevel, and a level never falls.
pub fn credited(
  progress progress: Progress,
  credit credit: Credit,
  tables tables: table_store.Tables,
  numbers numbers: GameNumbers,
) -> Credited {
  let base = kill_gain(credit:, player_level: progress.level, tables:, numbers:)
  gained_with_rest(
    progress:,
    base:,
    rest: rest_part(base:, pool: progress.rest_experience, tables:),
    kind: kill_kind,
    unit_id: credit.unit_id,
    tables:,
  )
}

/// The progress after `gain` experience of the source `kind`, from the unit `unit_id`: the
/// same stop and level rise for every source. A gain that adds nothing (0, or the highest
/// level) changes and sends nothing, and the gain sent is what was added after the stop
/// at the highest level's minXpForLevel. It takes nothing from the pool.
pub fn gained(
  progress progress: Progress,
  gain gain: Int,
  kind kind: Int,
  unit_id unit_id: Int,
  tables tables: table_store.Tables,
) -> Credited {
  gained_with_rest(progress:, base: gain, rest: 0, kind:, unit_id:, tables:)
}

/// `gained` for `base` experience with a `rest` part on top, taken from the pool: the two are
/// added together, and what the stop at the highest level leaves beyond the base is all the rest
/// part there is.
fn gained_with_rest(
  progress progress: Progress,
  base base: Int,
  rest rest: Int,
  kind kind: Int,
  unit_id unit_id: Int,
  tables tables: table_store.Tables,
) -> Credited {
  let unchanged = Credited(progress:, effects: [])
  let assert Ok(highest) = level.highest_level(tables)
    as "the load requires GameFormula row 145"
  case progress.level >= highest {
    True -> unchanged
    False -> {
      let assert Ok(top) = xp_per_level.get(tables:, id: XpPerLevelId(highest))
        as "the load requires the XpPerLevel row of the highest level"
      let experience =
        int.min(progress.experience + base + rest, top.min_xp_for_level)
      case experience > progress.experience {
        False -> unchanged
        True ->
          added_to(
            progress:,
            experience:,
            rest: int.min(
              rest,
              int.max(experience - progress.experience - base, 0),
            ),
            kind:,
            unit_id:,
            tables:,
          )
      }
    }
  }
}

/// The progress once `experience` is more than it was: the gain sent is the difference, of which
/// `rest` came from the pool, and the level rises when the experience reaches a higher one; the
/// pool is lowered by the rest part and by nothing else, at the new level too.
fn added_to(
  progress progress: Progress,
  experience experience: Int,
  rest rest: Int,
  kind kind: Int,
  unit_id unit_id: Int,
  tables tables: table_store.Tables,
) -> Credited {
  let assert Ok(made) = level.for_experience(tables:, experience:)
    as "an experience up to the highest level's minimum has a level"
  let reached = int.max(made, progress.level)
  let rested = progress.rest_experience - rest
  let rise = case reached > progress.level {
    True -> [LevelRose(level: reached)]
    False -> []
  }
  Credited(
    progress: Progress(experience:, level: reached, rest_experience: rested),
    effects: [
      GainSent(gain: experience - progress.experience, rest:, kind:, unit_id:),
      ..rise
    ],
  )
}

/// What `raised` is asked to reach.
pub type Target {
  /// The least experience of this level (XpPerLevel minXpForLevel).
  ToLevel(level: Int)
  /// This total of experience.
  ToExperience(experience: Int)
}

/// Why a target is no raise: the client's experience only grows, by 0x1ac adding
/// to it (`opcode.0x1ac`).
pub type NotRaised {
  /// The target is the level held (whatever experience inside it) or the
  /// experience held.
  Already
  /// The target is below the level or the experience held.
  Lowering
}

/// The progress after raising it to the target, with the gain of source kind
/// `cheat_kind` that reaches it, or why it is no raise. A target level above the
/// held one gains the difference to that level's least experience; a target
/// experience above the held gains the difference. The target must name a level
/// the tables have a row for (`dev_command.checked`).
pub fn raised(
  progress progress: Progress,
  target target: Target,
  tables tables: table_store.Tables,
) -> Result(Credited, NotRaised) {
  let reached = case target {
    ToLevel(level:) ->
      case int.compare(level, progress.level) {
        order.Lt -> Error(Lowering)
        order.Eq -> Error(Already)
        order.Gt -> {
          let assert Ok(row) =
            xp_per_level.get(tables:, id: XpPerLevelId(level))
            as "the target level has an XpPerLevel row"
          Ok(row.min_xp_for_level)
        }
      }
    ToExperience(experience:) ->
      case int.compare(experience, progress.experience) {
        order.Lt -> Error(Lowering)
        order.Eq -> Error(Already)
        order.Gt -> Ok(experience)
      }
  }
  use experience <- result.map(reached)
  gained(
    progress:,
    gain: experience - progress.experience,
    kind: cheat_kind,
    unit_id: 0,
    tables:,
  )
}
