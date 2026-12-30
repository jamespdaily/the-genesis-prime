//// The numbers the server chooses for a fight, as the content load checks them:
//// the rows of the game_number table (genesis_prime/root/content/game_number), each a
//// name, a value and its unit, selected into one record the maps and creatures
//// read. The client holds none of them; each row is a server choice (migration 0010).
////
//// ```
//// game_number rows ─▶ select(rows, sight range)
////   a name missing or not known                              ─▶ Refusal
////   leash_range ≤ aggro_range                                ─▶ Refusal
////   aggro_range ≥ the sight range                            ─▶ Refusal
////   otherwise ─▶ GameNumbers, read by every map and creature of the run, and by
////                a player's connection for its health regeneration
//// ```
////
//// - **The aggro range** lies inside sight, so a creature whose ring a player enters
////   is Live, and a player in its ring is one of its viewers
////   (genesis_prime/shared/unit/sight).
//// - **The leash range** lies outside the aggro range, so a creature at home with a
////   player in its ring does not leash at once.
//// - **The aggro threat** is above 0 and **the chase stop fraction** lies strictly
////   between 0 and 1, each held by the table (`game_number_aggro_threat_is_positive`,
////   `game_number_chase_stop_fraction_is_between_0_and_1`, migration 0014): an
////   entry of 0 threat is not a foe the client shows hostile (`0x14045a950`), and a
////   target of none is no fight; at a fraction of 0 the creature stops at the edge
////   of its reach, where the target's first step leaves it, and at 1 it runs onto
////   the target's own place.
//// - **The health regeneration** is the server's choice (text 149418 says only
////   "slowly out of combat"). Its fraction lies strictly between 0 and 1, so a tick
////   adds part of the maximum and never all of it, and its tick is a whole number of
////   milliseconds of at least 1, since a tick of 0 would fire again at once, each
////   held by the table (`game_number_health_regen_fraction_is_between_0_and_1`,
////   `game_number_health_regen_tick_ms_is_a_whole_positive_ms`, migration 0015).
//// - **The refill time of Interrupt Armor** is a whole number of milliseconds above 0, held
////   by the table (`game_number_interrupt_armor_refill_ms_is_a_whole_positive_ms`,
////   migration 0016): the creature starts a timer of that many, and the client holds no
////   value for it, so it is a server choice.
//// - **A kill's experience** is the fraction of the creature's level's base quest
////   experience, above 0 and at most 1, times a level-difference multiplier of 0 or more
////   (`game_number_kill_experience_fraction_is_above_0_up_to_1`,
////   `game_number_kill_experience_multiplier_is_not_negative`, migration 0022). The
////   client holds no kill formula, so each is a server choice,
////   and the creature's Creature2Difficulty `clusterContributionValueDifficulty` that
////   weighs it is a client value no client code shows feeding experience.
//// - **The quest reset times** are the server's choice, since the client holds no
////   schedule: a daily quest resets at `daily_quest_reset_ms` after 00:00 UTC and a
////   weekly one at `weekly_quest_reset_ms` after Monday 00:00 UTC, each a whole
////   number of milliseconds inside its day or week, held by the table
////   (`game_number_daily_quest_reset_ms_is_a_whole_ms_inside_the_day`,
////   `game_number_weekly_quest_reset_ms_is_a_whole_ms_inside_the_week`, migration
////   0021). The load also refuses a time that is not a whole second, since the
////   reset time the client is sent is whole Unix seconds (opcode.0x362), and a
////   weekly time whose time of day is not the daily one's. The quest log reads them
////   (genesis_prime/character/quest/quest_log).
//// - **The starting credits** of a new character are the server's choice, since the
////   client holds no starting amount: a whole number of credits, 0 or more, held by
////   the table (`game_number_starting_credits_is_a_whole_number_of_credits`, migration
////   0024).
//// - **The release time of a used object** is a whole number of milliseconds above 0, held
////   by the table (`game_number_used_object_release_ms_is_a_whole_positive_ms`,
////   migration 0033): the client holds no value, so it is a server choice.
//// - **The loot counts** are the server's choice, since the client holds no loot table and the
////   retail record of drops gives no count: a whole number of 1 or more each, held by the table
////   (`game_number_loot_counts_are_whole_numbers_of_1_or_more`, migration 0057), in the unit
////   `count`. A kill that has a drop list drops `loot_items_per_kill` items, each a pick of the
////   list in a stack of `loot_stack_count` (genesis_prime/character/loot_step).
//// - **A kill's money** is `kill_money_factor`, above 0, times the creature's level squared and
////   its rank weight, rolled `kill_money_spread` each way, at least 0 and below 1, held by the
////   table (`game_number_kill_money_factor_is_above_0`,
////   `game_number_kill_money_spread_is_from_0_below_1`, migration 0166). The client holds no
////   amount; both are bezgelor's numbers, taken as this server's guess
////   (genesis_prime/shared/creature/kill_money).
//// - **The refund window** is a whole number of milliseconds above 0, held by the table
////   (`game_number_refund_window_ms_is_a_whole_positive_ms`, migration 0083): a stack bought from
////   a vendor sells back at the price paid until that long after the purchase. The client holds
////   no length (it counts the window each 0x111 sends, `0x140569d30.refund`), so 2 hours is a
////   server choice (genesis_prime/shared/item/item_refund).
//// - **The time a PvP flag turned off stays on** is a whole number of milliseconds above 0,
////   held by the table (`game_number_pvp_flag_off_ms_is_a_whole_positive_ms`, migration 0175):
////   the client counts down what 0x13e sends and holds no length, so 5 minutes is a marked
////   guess (genesis_prime/character/pvp_flag).
//// - **The unit of each name** is the table's: `game_number_name_has_its_unit`, a
////   foreign key to `game_number_name`, refuses a row whose unit is not its name's
////   and a name nobody listed (migration 0014).
//// - **Every refusal is collected**, as the other content tables' are
////   (genesis_prime/root/content/content); the ranges are checked once every name is there.

import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowName}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/result

/// One row of the game_number table as the load reads it.
pub type Row {
  Row(name: String, value: Float, unit: String)
}

/// The numbers of a fight the server chose, each in its unit.
pub type GameNumbers {
  GameNumbers(
    /// How near a ready player comes to a hostile creature's spawn before the
    /// creature fights it, in units.
    aggro_range: Float,
    /// How far from its spawn a creature may run before it gives up the fight and
    /// walks home, in units.
    leash_range: Float,
    /// The threat a player adds by entering a hostile creature's ring.
    aggro_threat: Float,
    /// The share of its reach a creature stops short of its target by, so one step
    /// of the target keeps it in reach.
    chase_stop_fraction: Float,
    /// The share of its maximum health a player regenerates each health tick out
    /// of combat, before HealthRegenMultiplier.
    health_regen_fraction: Float,
    /// The time between a player's health ticks, in milliseconds.
    health_regen_tick_ms: Int,
    /// How long a creature's Interrupt Armor takes to return to its maximum after the
    /// last point destroyed, in whole milliseconds (migration 0016).
    interrupt_armor_refill_ms: Int,
    /// The share of the base quest experience of a creature's level that a kill
    /// gives before the creature's difficulty weight and the level difference's multiplier
    /// (migration 0022).
    kill_experience_fraction: Float,
    /// The multiplier of a kill's experience for the creature's level minus the
    /// player's, from 4 or more below to 4 or more above: nine numbers, the difference -4
    /// first and the difference 4 last (migration 0022).
    kill_experience_multipliers: List(Float),
    /// The time of day the daily quests reset at, in whole milliseconds after
    /// 00:00 UTC (migration 0021).
    daily_quest_reset_ms: Int,
    /// The time the weekly quests reset at, in whole milliseconds after Monday
    /// 00:00 UTC (migration 0021).
    weekly_quest_reset_ms: Int,
    /// The credits a new character starts with, a whole number of credits
    /// (migration 0024).
    starting_credits: Int,
    /// How long a used quest object and the creatures at its place stay out of
    /// every player's sight after a use credited it, in whole milliseconds
    /// (migration 0033).
    used_object_release_ms: Int,
    /// How many items a kill of a creature that has a drop list drops: one pick of the list
    /// each (migration 0057).
    loot_items_per_kill: Int,
    /// How many of an item one dropped stack holds (migration 0057).
    loot_stack_count: Int,
    /// What a kill's money is multiplied by: the copper of a share of a creature of weight 1
    /// at level 1, before the roll (migration 0166).
    kill_money_factor: Float,
    /// How far the roll of a kill's money goes each way of its share, as a part of it
    /// (migration 0166).
    kill_money_spread: Float,
    /// How long a stack bought from a vendor can be sold back at the price paid, in whole
    /// milliseconds (migration 0083).
    refund_window_ms: Int,
    /// How long a PvP flag turned off stays on, in whole milliseconds (migration 0175).
    pvp_flag_off_ms: Int,
    /// How near the edge of a hidden recipe's circle a craft's marker is told hot, in the
    /// grid's units.
    craft_hot_distance: Float,
    /// How near it is told warm, in the grid's units.
    craft_warm_distance: Float,
    /// The share of a worn item's most durability that a death takes, in percent
    /// (migration 0120).
    gear_death_loss_percent: Int,
  )
}

/// The names of the nine level-difference multipliers, the creature 4 or more levels below
/// the player first and 4 or more above last.
const kill_experience_multiplier_names = [
  "kill_experience_multiplier_below_4",
  "kill_experience_multiplier_below_3",
  "kill_experience_multiplier_below_2",
  "kill_experience_multiplier_below_1",
  "kill_experience_multiplier_same",
  "kill_experience_multiplier_above_1",
  "kill_experience_multiplier_above_2",
  "kill_experience_multiplier_above_3",
  "kill_experience_multiplier_above_4",
]

/// Each number the server reads, by name.
fn expected() -> List(String) {
  list.append(
    [
      "aggro_range",
      "leash_range",
      "aggro_threat",
      "chase_stop_fraction",
      "health_regen_fraction",
      "health_regen_tick_ms",
      "interrupt_armor_refill_ms",
      "kill_experience_fraction",
      "daily_quest_reset_ms",
      "weekly_quest_reset_ms",
      "starting_credits",
      "used_object_release_ms",
      "loot_items_per_kill",
      "loot_stack_count",
      "kill_money_factor",
      "kill_money_spread",
      "refund_window_ms",
      "pvp_flag_off_ms",
      "craft_hot_distance",
      "craft_warm_distance",
      "gear_death_loss_percent",
    ],
    kill_experience_multiplier_names,
  )
}

/// The numbers of the rows, or every refusal: a name missing or not known, a
/// leash range not above the aggro range and an aggro range not below
/// `sight_range`.
pub fn select(
  rows rows: List(Row),
  sight_range sight_range: Float,
) -> Result(GameNumbers, List(Refusal)) {
  let unknown =
    list.filter_map(rows, fn(row) {
      case list.contains(expected(), row.name) {
        False ->
          Ok(refused(name: row.name, rule: "the server knows no such number"))
        True -> Error(Nil)
      }
    })
  let values =
    list.map(rows, fn(row) { #(row.name, row.value) }) |> dict.from_list
  let missing =
    list.filter_map(expected(), fn(name) {
      case dict.has_key(values, name) {
        True -> Error(Nil)
        False ->
          Ok(refused(
            name:,
            rule: "the table has no such row, which the server reads",
          ))
      }
    })
  case list.append(unknown, missing) {
    [_, ..] as refusals -> Error(refusals)
    [] -> ranges_checked(values:, sight_range:)
  }
}

fn ranges_checked(
  values values: dict.Dict(String, Float),
  sight_range sight_range: Float,
) -> Result(GameNumbers, List(Refusal)) {
  let value = fn(name) { dict.get(values, name) |> result.unwrap(0.0) }
  let numbers =
    GameNumbers(
      aggro_range: value("aggro_range"),
      leash_range: value("leash_range"),
      aggro_threat: value("aggro_threat"),
      chase_stop_fraction: value("chase_stop_fraction"),
      health_regen_fraction: value("health_regen_fraction"),
      health_regen_tick_ms: float.round(value("health_regen_tick_ms")),
      interrupt_armor_refill_ms: float.round(value("interrupt_armor_refill_ms")),
      kill_experience_fraction: value("kill_experience_fraction"),
      kill_experience_multipliers: list.map(
        kill_experience_multiplier_names,
        value,
      ),
      daily_quest_reset_ms: float.round(value("daily_quest_reset_ms")),
      weekly_quest_reset_ms: float.round(value("weekly_quest_reset_ms")),
      starting_credits: float.round(value("starting_credits")),
      used_object_release_ms: float.round(value("used_object_release_ms")),
      loot_items_per_kill: float.round(value("loot_items_per_kill")),
      loot_stack_count: float.round(value("loot_stack_count")),
      kill_money_factor: value("kill_money_factor"),
      kill_money_spread: value("kill_money_spread"),
      refund_window_ms: float.round(value("refund_window_ms")),
      pvp_flag_off_ms: float.round(value("pvp_flag_off_ms")),
      craft_hot_distance: value("craft_hot_distance"),
      craft_warm_distance: value("craft_warm_distance"),
      gear_death_loss_percent: float.round(value("gear_death_loss_percent")),
    )
  let checks = [
    #(
      numbers.leash_range <=. numbers.aggro_range,
      "leash_range",
      "a leash range of "
        <> float.to_string(numbers.leash_range)
        <> " is not above the aggro range of "
        <> float.to_string(numbers.aggro_range),
    ),
    #(
      numbers.aggro_range >=. sight_range,
      "aggro_range",
      "an aggro range of "
        <> float.to_string(numbers.aggro_range)
        <> " is not below the sight range of "
        <> float.to_string(sight_range),
    ),
    #(
      numbers.craft_warm_distance <=. numbers.craft_hot_distance,
      "craft_warm_distance",
      "a warm distance of "
        <> float.to_string(numbers.craft_warm_distance)
        <> " is not above the hot distance of "
        <> float.to_string(numbers.craft_hot_distance),
    ),
    #(
      !whole_seconds(milliseconds: value("daily_quest_reset_ms")),
      "daily_quest_reset_ms",
      "a daily quest reset of "
        <> float.to_string(value("daily_quest_reset_ms"))
        <> " ms is not a whole second, and the reset time the client is sent is whole Unix seconds",
    ),
    #(
      !whole_seconds(milliseconds: value("weekly_quest_reset_ms")),
      "weekly_quest_reset_ms",
      "a weekly quest reset of "
        <> float.to_string(value("weekly_quest_reset_ms"))
        <> " ms is not a whole second, and the reset time the client is sent is whole Unix seconds",
    ),
    #(
      numbers.weekly_quest_reset_ms % day_ms != numbers.daily_quest_reset_ms,
      "weekly_quest_reset_ms",
      "a weekly quest reset at "
        <> int.to_string(numbers.weekly_quest_reset_ms % day_ms)
        <> " ms into its day is not at the time of day of the daily reset, "
        <> int.to_string(numbers.daily_quest_reset_ms)
        <> " ms",
    ),
  ]
  case
    list.filter_map(checks, fn(check) {
      case check.0 {
        True -> Ok(refused(name: check.1, rule: check.2))
        False -> Error(Nil)
      }
    })
  {
    [] -> Ok(numbers)
    refusals -> Error(refusals)
  }
}

/// The milliseconds of a day.
const day_ms = 86_400_000

/// Whether a time in milliseconds is a whole number of seconds.
fn whole_seconds(milliseconds milliseconds: Float) -> Bool {
  let seconds = milliseconds /. 1000.0
  seconds == int.to_float(float.round(seconds))
}

fn refused(name name: String, rule rule: String) -> Refusal {
  Refusal(table: "game_number", row: RowName(name), rule:)
}
