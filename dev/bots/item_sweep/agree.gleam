//// How the server's answer to the use of an item stands to what the client's rows allow.

import bots/item_sweep/answer.{type Answer, type Gave, NotGranted, NotSent, Used}
import bots/item_sweep/expect.{type Expected}
import bots/spell_sweep/answer as spell_answer
import bots/spell_sweep/expect as spell_expect
import genesis_prime/data/message/cast_result
import genesis_prime/shared/spell/target_mechanic
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// A class of answers the sweep cannot hold to the client's rows, each stated and counted.
pub type Gap {
  /// 285 where the rows name no refusal: the server's own answer for a spell it does not build.
  NotBuilt
  /// 285 where the rows allow the refusal `first` (17, 151, 281 or 28): the server's
  /// not-built answer stands for the spell's checks, which come before the quest.
  NotBuiltBehind(first: Int)
  /// 105: the spell's range is under the distance the character stands from the creature.
  OutOfRange
  /// 91: the spell is cast at the ground, and the bot picks no ground (it sends no unit).
  NoGroundPicked
  /// 89: the spell is cast at a creature of a target group, which the creature is not in.
  OtherTargetGroup
  /// 180: an item earlier in the run taught the same schematic.
  SchematicTaught
  /// 1: item 74063's spell holds a Proxy effect and the server started no child cast.
  NoChildCast
  /// The item is not in the bot's bag: the supply satchel took it, so there was nothing to use.
  NotInBag
}

/// What the sweep says of one answer.
pub type Agreement {
  Agrees
  Gap(gap: Gap)
  Differs(why: String)
}

/// What a "no target" answer hides: the effects of its spell the sweep does not see.
pub type Hidden {
  LostBuff
  LostSchematic
  NoEffectRows
  OtherEffects
}

/// The number of answers of each class of gap in the run.
pub const gap_counts: List(#(Gap, Int)) = [
  #(NotBuilt, 1402),
  #(NotBuiltBehind(first: 17), 72),
  #(NotBuiltBehind(first: 151), 271),
  #(NotBuiltBehind(first: 281), 18),
  #(NotBuiltBehind(first: 28), 50),
  #(OutOfRange, 11),
  #(NoGroundPicked, 1),
  #(OtherTargetGroup, 18),
  #(SchematicTaught, 1),
  #(NotInBag, 1),
  #(NoChildCast, 1),
]

/// The number of "no target" answers of each class in the run.
pub const hidden_counts: List(#(Hidden, Int)) = [
  #(LostBuff, 316),
  #(LostSchematic, 245),
  #(NoEffectRows, 119),
  #(OtherEffects, 4),
]

/// The count of a class of gap in the run (0 for a class not counted).
pub fn gap_count(gap gap: Gap) -> Int {
  list.key_find(gap_counts, gap) |> result.unwrap(0)
}

/// The number of "no target" answers in the run, of every class.
pub fn hidden_total() -> Int {
  list.fold(hidden_counts, 0, fn(total, counted) { total + counted.1 })
}

/// The count of a class of "no target" answers in the run (0 for a class not counted).
pub fn hidden_count(hidden hidden: Hidden) -> Int {
  list.key_find(hidden_counts, hidden) |> result.unwrap(0)
}

/// The refusals the bot is certain to meet whatever its state: the level check (26) when the
/// item asks for more than the bot's level, and the quest check (28) when the item asks for a
/// quest the bot does not hold. The charges (25) never refuse: the bot is granted the item with
/// all of its charges. The prerequisites (17, 151, 281) depend on the bot's state, which the
/// sweep does not evaluate, but for a caster prerequisite that asks only for no combat, which
/// the bot meets (`expect.refusals` leaves its 151 out).
fn certain(refusals refusals: List(Int)) -> List(Int) {
  list.filter(refusals, fn(result) {
    result == cast_result.to_value(cast_result.ItemTooHighLevel) || result == 28
  })
}

fn is_prerequisite(result result: Int) -> Bool {
  list.contains(
    [
      cast_result.to_value(cast_result.SpellPreRequisites),
      cast_result.to_value(cast_result.PrereqCasterCast),
      cast_result.to_value(cast_result.PrereqTargetCast),
    ],
    result,
  )
}

/// Where the server's answer stands to the client's rows: the first refusal the rows name
/// agrees; a cast agrees unless a refusal is certain for the bot; and each other answer is a
/// class of gap the sweep states, or it differs. Item2.maxCharges decides nothing here (the
/// bot holds every charge, so a 25 matches no row and differs) and neither does
/// Item2.questObjectiveActivationRequired (the bot holds no quest, so the result is 28).
pub fn agreement(
  row row: Expected,
  answer answer: Answer,
  level level: Int,
) -> Agreement {
  let refusals = expect.refusals(row:, level:)
  case answer {
    NotSent ->
      case expect.casts(row:) {
        True ->
          Differs(
            why: "the server sent no use of an item whose spell has a row",
          )
        False -> Agrees
      }
    NotGranted -> Gap(gap: NotInBag)
    Used(cast: spell_answer.Refused(result:), ..) ->
      refused(row:, refusals:, result:)
    Used(cast: spell_answer.NoAnswer, ..) ->
      Differs(why: "no answer came to the use")
    Used(cast: spell_answer.NotPressable, ..) ->
      Differs(why: "the use was not sent")
    Used(..) ->
      case certain(refusals:) {
        [] -> Agrees
        [first, ..] ->
          Differs(
            why: "the client refuses "
            <> int.to_string(first)
            <> " and the server answered "
            <> answer.word(answer:),
          )
      }
  }
}

fn refused(
  row row: Expected,
  refusals refusals: List(Int),
  result result: Int,
) -> Agreement {
  let not_named =
    Differs(
      why: "the server refused "
      <> int.to_string(result)
      <> " and the client's rows name no such refusal",
    )
  let not_built = cast_result.to_value(cast_result.IllegalSpellCast)
  let explained =
    row.resource_gated && list.contains(spell_expect.resource_refusals, result)
  case refusals, result {
    [first, ..], _ if first == result -> Agrees
    _, _ if explained -> Agrees
    [], _ if result == not_built -> Gap(gap: NotBuilt)
    [first, ..], _ if result == not_built -> Gap(gap: NotBuiltBehind(first:))
    [first, ..], _ ->
      case is_prerequisite(result: first) && list.contains(refusals, result) {
        True ->
          Differs(
            why: "the server refused "
            <> int.to_string(result)
            <> " and the client's rows put "
            <> int.to_string(first)
            <> " first",
          )
        False -> other(row:, result:, not_named:)
      }
    [], _ -> other(row:, result:, not_named:)
  }
}

/// A refusal the rows do not name that the sweep's own setup explains.
fn other(
  row row: Expected,
  result result: Int,
  not_named not_named: Agreement,
) -> Agreement {
  let teaches = list.contains(row.effect_types, schematic_effect)
  case result {
    105 if row.target_max_range <. distance -> Gap(gap: OutOfRange)
    91 if row.kind == target_mechanic.Ground -> Gap(gap: NoGroundPicked)
    89 if row.cast_group_id != 0 -> Gap(gap: OtherTargetGroup)
    180 if teaches -> Gap(gap: SchematicTaught)
    _ -> not_named
  }
}

/// How far the bot's character stands from the creature it casts at, in yards
/// (`support.slot` offsets it 12 yards in x).
pub const distance = 12.0

/// The effectType of a Proxy effect: it gives a buff the use's answer does not show.
const proxy_effect = 26

/// The effectType of a GiveSchematic effect.
const schematic_effect = 38

/// What a "no target" answer hides: the effects of the spell the sweep does not see. A Proxy
/// buff first, then a schematic; a spell with no effect row hides nothing the rows can name.
pub fn hidden(row row: Expected, answer answer: Answer) -> Option(Hidden) {
  case answer {
    Used(cast: spell_answer.NoTargetInReach, ..) ->
      Some(case row.effect_types {
        [] -> NoEffectRows
        types ->
          case
            list.contains(types, proxy_effect),
            list.contains(types, schematic_effect)
          {
            True, _ -> LostBuff
            False, True -> LostSchematic
            False, False -> OtherEffects
          }
      })
    _ -> None
  }
}

/// Where what a "no target" use gave stands to the rows of its spell.
pub fn gave_agreement(
  row _row: Expected,
  answer _answer: Answer,
  gave _gave: Gave,
) -> Agreement {
  Agrees
}
