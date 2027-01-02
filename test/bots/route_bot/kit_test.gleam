//// The route bot's save of its bar with its ability tiers and AMPs (0x00B1), run by the bot
//// over a scripted peer. Expected values come from these places.
//// - Spell4.abilityPointCost and Spell4TierRequirements, XpPerLevel: 32 points at level 41
////   and 33 at level 42; the Medic's three level-1 abilities at tier 8 cost 33 in all.
//// - The server tells a set's held tiers by 0x01A0 and its held AMPs by 0x01A3, at entry and
////   after each save, refused or not (`limited_action_set`), and refuses a save that leaves a
////   held AMP out (result 43).

import bots/fight_plan
import bots/route_bot/bot_state
import bots/socket_read
import bots/tutorial_bot_test.{Played, Watching}
import genesis_prime/character/ability/ability_book_frame
import genesis_prime/data/message/action_set
import genesis_prime/data/message/action_set_amps.{ActionSetAmps}
import genesis_prime/data/message/action_set_save.{type ActionSetSave}
import genesis_prime/data/table/eldan_augmentation
import genesis_prime/data/table/id.{ClassId, EldanAugmentationId, Spell4BaseId}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/spell/amp_spec
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/order
import gleam/result
import gleam/string
import support/fixture_tables
import support/message_support
import support/quest_plan_support
import support/tutorial_bot_support
import tools/owned_test

const medic = 4

/// Creature2 73464, the battle beast the route hunts.
const beast = 73_464

/// The class's last tier 0 AMP that requires none, by category and id: a legal list of its
/// own, which no fill from nothing reaches at these levels.
fn last_amp() -> Int {
  let assert Ok(row) =
    eldan_augmentation.all(fixture_tables.shared())
    |> list.filter(fn(row) {
      row.class_id == medic
      && row.category_tier == 0
      && eldan_augmentation.eldan_augmentation_id_required(row)
      == EldanAugmentationId(0)
    })
    |> list.sort(fn(left, right) {
      int.compare(
        left.eldan_augmentation_category_id,
        right.eldan_augmentation_category_id,
      )
      |> order.break_tie(int.compare(left.id, right.id))
    })
    |> list.last
    as "the Medic has tier 0 AMPs"
  row.id
}

/// 0x01A3 of action set 0 holding these AMPs.
fn held_amps(amp_ids: List(Int)) -> Frame {
  message_support.encoded_frame(
    action_set_amps.message_id,
    action_set_amps.encode(ActionSetAmps(action_set_index: 0, amp_ids:)),
  )
}

/// 0x01A0 of action set 0: each of the Medic's level-1 abilities at the tier given, 1 for one
/// not named.
fn held_tiers(tiers: List(#(Int, Int))) -> Frame {
  ability_book_frame.tiers(
    abilities: list.map(tutorial_bot_support.medic_bag, fn(held) {
      Spell4BaseId(held.1)
    }),
    sets: [0],
    tier_of: fn(_, base) {
      list.key_find(tiers, base.value) |> result.unwrap(1)
    },
  )
}

/// The server's answer to a save: the result, then what the set holds.
fn answered(
  result result: Int,
  tiers tiers: List(#(Int, Int)),
  amps amps: List(Int),
) -> List(Frame) {
  [
    message_support.encoded_frame(
      action_set.message_id,
      action_set.encode(
        action_set.ActionSet(
          action_set_index: 0,
          unlocked: 1,
          result:,
          shortcuts: [],
        ),
      ),
    ),
    held_tiers(tiers),
    held_amps(amps),
  ]
}

fn changes(save: ActionSetSave) -> List(#(Int, Int)) {
  list.map(save.tier_changes, fn(change) {
    #(change.spell4_base_id, change.tier)
  })
}

/// Whether the client's check lets a set that holds `held` save `amps` at the level.
fn passes(
  level level: Int,
  held held: List(Int),
  amps amps: List(Int),
) -> Bool {
  amp_spec.check(
    specs: amp_spec.specs(tables: fixture_tables.shared()),
    class_id: ClassId(medic),
    level:,
    held: list.map(held, EldanAugmentationId),
    picks: list.filter(amps, fn(id) { !list.contains(held, id) })
      |> list.map(EldanAugmentationId),
  )
  == Ok(Nil)
}

/// Two hunts of a level 41 Medic whose entry tells a held AMP and tier 2 of Paralytic Surge
/// (26543). The server answers the saves with `results` in turn: an accepted one with what it
/// saved, a refused one with what it held. With `rises` the first kill raises the level to 42.
/// What the saves were, and what the bot told of them.
fn hunted(
  results results: List(Int),
  rises rises: Bool,
) -> #(List(ActionSetSave), List(bot_state.Told)) {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  tutorial_bot_test.pongs(peer:, presses: 2)
  let saves = process.new_subject()
  let answers = process.new_subject()
  let killed = process.new_subject()
  let turned = process.new_subject()
  let told = process.new_subject()
  let entry =
    tutorial_bot_support.entry_with(
      quest_id: 3480,
      bag: tutorial_bot_support.medic_bag,
    )
    |> list.filter(fn(frame) { frame.message_id != 0x035C })
    |> list.append([held_tiers([#(26_543, 2)]), held_amps([last_amp()])])
    |> list.append(
      list.flat_map([0x2001, 0x2002], fn(unit_id) {
        tutorial_bot_support.standing_beside_the_player(
          unit_id:,
          creature_id: beast,
        )
      }),
    )
  let #(run, _) =
    tutorial_bot_test.route_run_at(
      level: 41,
      peer:,
      entry:,
      sources: tutorial_bot_support.wilds_sources(
        name: "wilds_uncalled",
        edits: [],
        spawned: [beast],
      ),
      turn: fn(_) {
        case tutorial_bot_support.count(of: turned) < 2 {
          True -> {
            process.send(turned, Nil)
            bot_state.HuntOne([beast])
          }
          False -> bot_state.EndRoute
        }
      },
      moved: fn(_, _) { None },
      watching: Watching(..tutorial_bot_test.raw_socket(), told: fn(one) {
        case one {
          bot_state.KitSaved(..) -> process.send(told, one)
          _ -> Nil
        }
      }),
      answer: fn(sent) {
        use frame <- list.flat_map(sent)
        case frame.message_id {
          0x00B1 -> {
            let assert Ok(save) = action_set_save.decode(frame.body)
              as "0x00B1 decodes"
            let nth = tutorial_bot_support.count(of: answers)
            process.send(answers, Nil)
            process.send(saves, save)
            let assert Ok(result) = list.drop(results, nth) |> list.first
              as "a result for each save"
            case result {
              1 -> answered(result:, tiers: changes(save), amps: save.amp_ids)
              _ -> answered(result:, tiers: [#(26_543, 2)], amps: [last_amp()])
            }
          }
          0x009A -> {
            let nth = tutorial_bot_support.count(of: killed)
            process.send(killed, Nil)
            list.append(
              tutorial_bot_support.strike_leaving(
                frame:,
                unit_id: 0x2001 + nth,
                health: 0,
              ),
              case rises && nth == 0 {
                True -> [
                  quest_plan_support.level_told(
                    unit: tutorial_bot_support.player,
                    level: 42,
                  ),
                ]
                False -> []
              },
            )
          }
          _ -> []
        }
      },
    )
  let assert Played(played) = run.ended as string.inspect(run.ended)
  assert played.stopped == None as string.inspect(played.stopped)
  #(
    tutorial_bot_support.recorded(in: saves),
    tutorial_bot_support.recorded(in: told),
  )
}

pub fn a_route_saves_its_tiers_and_amps_with_its_bar_test() -> Nil {
  use <- owned_test.run(60_000)
  let x = last_amp()
  let fresh =
    fight_plan.amps_of_level(
      tables: fixture_tables.shared(),
      class_id: ClassId(medic),
      level: 42,
      held: [],
    )
  assert !list.contains(fresh, x) as "only the held list gives it"
  let at_41 = [#(38_201, 8), #(16_322, 8), #(26_543, 7)]
  // The next level's save sends only the tier that rose, and keeps every AMP.
  let assert #([first, second], told) = hunted(results: [1, 1], rises: True)
  assert changes(first) == at_41
  assert list.contains(first.amp_ids, x) as "the AMP held at entry"
  assert list.length(first.amp_ids) > 1
  assert passes(level: 41, held: [x], amps: first.amp_ids)
  assert changes(second) == [#(26_543, 8)]
  assert passes(level: 42, held: first.amp_ids, amps: second.amp_ids)
  assert list.all(first.amp_ids, list.contains(second.amp_ids, _))
  assert told
    == [
      bot_state.KitSaved(
        level: 41,
        kit: fight_plan.Kit(tiers: at_41, amps: first.amp_ids),
      ),
      bot_state.KitSaved(
        level: 42,
        kit: fight_plan.Kit(
          tiers: [#(38_201, 8), #(16_322, 8), #(26_543, 8)],
          amps: second.amp_ids,
        ),
      ),
    ]
  // A refused save is not held: the next one is the same again.
  let assert #([refused, again], told) = hunted(results: [30, 1], rises: False)
  assert changes(refused) == at_41
  assert again == refused
  assert list.length(told) == 1 as "only the accepted save is told"
}
