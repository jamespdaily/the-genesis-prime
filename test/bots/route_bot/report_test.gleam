//// The route report on planted frames and rows: the headline against the first stand-in,
//// experience by source and level, what set-aside and never offered quests are worth, whose
//// fault each stop is, the quests a prepared leg marks done, and a report from a bot that
//// crashed or ran past its limit.

import bots/aside_kind
import bots/fight_plan
import bots/quest_plan.{Aside, Declined, GiverHidden, GiverNotSpawned, Refusals}
import bots/route_bot
import bots/route_bot/bot_state
import bots/route_bot/doors
import bots/route_bot/report.{
  Bot, Heard, MarkedDone, NeverOffered, NotSettled, Server, SetAside, Stood,
  TypedLevel, Walked,
}
import bots/route_bot/stops
import bots/telegraph_step
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/data/message/experience_gained.{ExperienceGained}
import genesis_prime/data/table/id.{Quest2Id}
import genesis_prime/data/table/quest2
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/player/top_zone
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import support/already_there
import support/fixture_tables
import support/message_support
import support/quest_plan_support
import support/route_bot_support
import support/tutorial_bot_support
import tools/owned_test

/// The unit id of the player the entry creates.
const player = 1

/// The entry's frames, which create the player.
fn entry() -> List(Frame) {
  tutorial_bot_support.entry_with(quest_id: 3480, bag: [])
  |> list.filter(fn(frame) { frame.message_id == 0x0262 })
}

fn heard(frames: List(Frame)) -> report.Note {
  Heard(frames:, aside: [])
}

fn level(level: Int) -> Frame {
  quest_plan_support.level_told(unit: player, level:)
}

/// A 0x1ac of this much experience from a source of this kind.
fn gained(experience: Int, kind: Int) -> Frame {
  message_support.encoded_frame(
    experience_gained.message_id,
    experience_gained.encode(ExperienceGained(
      experience:,
      rest_experience_used: 0,
      bonus_experience: 0,
      source_kind: kind,
      source_unit_id: 0,
    )),
  )
}

fn gathered(notes: List(report.Note)) -> report.Gathered {
  list.fold(notes, report.new(), report.noted)
}

pub fn the_headline_is_the_level_held_when_the_first_stand_in_was_used_test() -> Nil {
  use <- owned_test.run(5000)
  let free = gathered([heard(entry()), heard([level(5)])])
  assert report.headline(free) == Some(5) as "no stand-in: the level reached"
  assert report.reached(free) == 5
  let walked =
    gathered([
      heard(entry()),
      heard([level(5)]),
      Stood(Walked(from_zone: 13, to_zone: 29, metres: 100.0)),
      heard([level(9)]),
      Stood(Walked(from_zone: 29, to_zone: 137, metres: 50.0)),
      heard([level(11)]),
    ])
  assert report.headline(walked) == Some(5)
    as "the level when the first stand-in was used"
  assert report.reached(walked) == 11 as "the level reached with stand-ins"
  let prepared =
    gathered([Stood(TypedLevel(14)), heard(entry()), heard([level(16)])])
  assert report.headline(prepared) == None
    as "a prepared leg has no level without stand-ins"
  assert report.reached(prepared) == 16
}

pub fn experience_is_summed_by_source_kind_with_the_kill_share_of_each_level_test() -> Nil {
  use <- owned_test.run(5000)
  // Source kinds of 0x1ac: 2 a kill, 3 a quest, 17 an event.
  let summed =
    gathered([
      heard(entry()),
      heard([gained(100, 2), gained(200, 3)]),
      heard([gained(100, 3), level(2), gained(50, 2), gained(150, 17)]),
    ])
  assert report.experience(summed)
    == [
      report.Earned(level: 1, kind: 2, experience: 100),
      report.Earned(level: 1, kind: 3, experience: 300),
      report.Earned(level: 2, kind: 2, experience: 50),
      report.Earned(level: 2, kind: 17, experience: 150),
    ]
  assert report.kill_share(summed, level: 1) == 25
  assert report.kill_share(summed, level: 2) == 25
  assert report.kill_share(summed, level: 3) == 0
    as "a level with no experience"
}

/// The experience a quest's row pays at the quest's own level, as the server works it out.
fn worth(quest_id: Int) -> Int {
  let tables = fixture_tables.shared()
  let assert Ok(row) = quest2.get(tables:, id: Quest2Id(quest_id))
    as { "the fixture holds quest " <> int.to_string(quest_id) }
  assert row.reward_xp_override == 0 as "the case's rows pay by level"
  let assert Ok(experience) =
    quest_turn_in.experience_of(
      con_level: row.con_level,
      difficulty_id: quest2.quest2_difficulty_id(row),
      level: row.con_level,
      tables:,
    )
    as "the fixture holds the level and difficulty rows"
  experience
}

fn total(quests: List(Int)) -> Int {
  list.fold(quests, 0, fn(sum, quest) { sum + worth(quest) })
}

pub fn each_quest_set_aside_is_listed_with_its_own_and_its_followers_experience_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest2 3671 and 3797 name 3486 as their prerequisite, 3668 names 3671, and 3963 names
  // 3487 (`table_rows -- Quest2 3668 3671 3797 3963`).
  let aside = [
    Aside(3486, None, aside_kind.NoUnitStands, "no unit stands"),
    Aside(3487, Some(0), aside_kind.NoSpawnRow, "no spawn row"),
  ]
  assert report.set_aside(tables: fixture_tables.shared(), aside:)
    == [
      SetAside(
        quest_id: 3486,
        tag: NotSettled,
        words: "no unit stands",
        own: worth(3486),
        behind: total([3668, 3671, 3797]),
      ),
      SetAside(
        quest_id: 3487,
        tag: Server,
        words: "no spawn row",
        own: worth(3487),
        behind: worth(3963),
      ),
    ]
}

pub fn each_quest_never_offered_is_counted_under_its_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client's codes of `CanAcceptQuest`: 3 the level, 8 a prerequisite quest, 12 a
  // Prerequisite row, 7 an item. 3671 and 3668 are behind 3486, 3963 is behind 3487.
  let refusals =
    Refusals(
      outside: [10_528],
      held: [3089],
      refused: [
        Declined(3487, 3),
        Declined(3671, 8),
        Declined(3668, 8),
        Declined(3963, 8),
        Declined(3479, 12),
        GiverNotSpawned(3741, []),
        GiverHidden(4826, [#(18_029, 7759)]),
        Declined(3783, 7),
      ],
      offered: [3480],
    )
  let aside = [Aside(3486, None, aside_kind.NoUnitStands, "no unit stands")]
  let tables = fixture_tables.shared()
  let of = fn(reason, quests) {
    NeverOffered(reason:, quests:, experience: total(quests))
  }
  let refused = [
    of("level too low", [3487]),
    of("prerequisite quest missing", [3963]),
    of("behind set-aside quest 3486", [3671, 3668]),
    of("Prerequisite row", [3479]),
    of("giver not spawned", [3741]),
    of("giver Creature2 18029 hidden by Prerequisite 7759", [4826]),
    of("refused with client code 7", [3783]),
  ]
  let at_the_end =
    report.never_offered(tables:, refusals:, aside:, moved_on: False)
  list.each(refused, fn(group) {
    assert list.contains(at_the_end, group)
      as { group.reason <> " in " <> string.inspect(at_the_end) }
  })
  assert list.length(at_the_end) == list.length(refused)
    as { "no group beside these: " <> string.inspect(at_the_end) }
  let moved = report.never_offered(tables:, refusals:, aside:, moved_on: True)
  assert list.contains(moved, of("not needed", [3480]))
    as { "an offered quest left behind: " <> string.inspect(moved) }
  assert list.length(moved) == list.length(refused) + 1
}

pub fn each_stop_is_tagged_bot_server_or_not_settled_test() -> Nil {
  use <- owned_test.run(5000)
  let rule = fn(reason) { report.RuleStopped(reason) }
  let bot = fn(stop) { report.BotStopped(stop) }
  let plan = fn(reason) { bot(stops.Unplayable(reason)) }
  let cases = [
    #(rule(route_bot.Reached), None),
    #(rule(route_bot.LegDone(14)), None),
    #(rule(route_bot.QuestBound(3)), Some(Bot)),
    #(rule(route_bot.MinuteBound(30)), Some(Bot)),
    #(rule(route_bot.FareShort(7810, 100, 12)), Some(Bot)),
    #(rule(route_bot.LevelShort(route_bot.NoPrey)), Some(NotSettled)),
    #(
      rule(route_bot.LevelShort(route_bot.HuntOver(bot_state.NoPreyStands))),
      Some(NotSettled),
    ),
    #(
      rule(route_bot.LevelShort(route_bot.HuntOver(bot_state.DiedTooOften))),
      Some(Bot),
    ),
    #(
      rule(
        route_bot.LevelShort(
          route_bot.HuntOver(bot_state.CouldNotFight("no reach")),
        ),
      ),
      Some(Bot),
    ),
    #(
      rule(route_bot.LevelShort(route_bot.KillBound(bound: 200, kills: 205))),
      Some(Bot),
    ),
    #(bot(stops.NoFightingAbility(fight_plan.NoKiller([]))), Some(Bot)),
    #(bot(stops.PressRefused(1, [5])), Some(Bot)),
    #(bot(stops.PressRefusedDead(1, [5], None)), Some(Bot)),
    #(bot(stops.NoChoiceOffered(0)), Some(Bot)),
    #(bot(stops.ChoiceRefused(1, 1, 0)), Some(Bot)),
    #(bot(stops.RepeatedDeath(Some(1), 3, None)), Some(Bot)),
    #(bot(stops.GroupCreature(1, 5)), Some(Bot)),
    #(bot(stops.TurretFlowNotOnARealClock(1)), Some(Bot)),
    #(plan(quest_plan.UnhandledObjective(1, 0, 11)), Some(Bot)),
    #(plan(quest_plan.NoToolUnit(1, 0)), Some(Bot)),
    #(plan(quest_plan.NoGiver(1)), Some(Server)),
    #(plan(quest_plan.NoReceiver(1)), Some(Server)),
    #(plan(quest_plan.NoTerminal(1)), Some(Server)),
    #(plan(quest_plan.UnknownQuest(1)), Some(Server)),
    #(bot(stops.MissingSpawn(1)), Some(Server)),
    #(bot(stops.QuestGranted(1)), Some(Server)),
    #(plan(quest_plan.HeldObjective(1, 0)), Some(NotSettled)),
    #(plan(quest_plan.NoNextQuest), Some(NotSettled)),
    #(bot(stops.NoUnitStands([1])), Some(NotSettled)),
    #(bot(stops.StuckAfterTheLanding("a", "b")), Some(NotSettled)),
    #(bot(stops.RideRefused(38, "no entry")), Some(NotSettled)),
    #(report.Stuck("enter the simulation: no 0x636"), Some(NotSettled)),
    #(report.Overdue(1000), Some(Bot)),
    #(report.BotCrashed("badmatch"), Some(Bot)),
    #(report.ServerFailed("the socket closed"), Some(Server)),
  ]
  list.each(cases, fn(row) {
    let #(ending, wanted) = row
    assert report.tag(ending:) == wanted as string.inspect(ending)
  })
}

pub fn a_kill_bound_stop_names_the_bound_and_the_kills_and_no_quest_marked_is_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let text =
    report.render(
      tables: fixture_tables.shared(),
      gathered: gathered([Stood(MarkedDone([])), heard(entry())]),
      ending: report.RuleStopped(
        route_bot.LevelShort(route_bot.KillBound(bound: 200, kills: 205)),
      ),
    )
  assert string.contains(text, "the bound of 200 kills, with 205 made") as text
  assert string.contains(text, "quests marked done: none") as text
  assert string.contains(text, "Inside a zone the bot moves in one frame")
    as text
}

pub fn a_prepared_leg_marks_done_only_the_prerequisites_outside_its_zones_test() -> Nil {
  use <- owned_test.run(60_000)
  // The leg's zones are those under WorldZone 35. Quest2 9112 of zone 35 asks 10528 or 6760,
  // of other zones, and theirs go back through 10518 to 10540; 3667 asks 3479 and 3480,
  // of zone 35 itself (`table_rows -- Quest2 9112 3667 10528`).
  let tables = fixture_tables.shared()
  let zones = top_zone.zones_under(tables:, world_zone_id: 35)
  let marked = route_bot.marked_done(tables:, zones:, side: route_bot.Exile)
  assert list.sort(marked, int.compare)
    == [6760, 8913, 10_518, 10_519, 10_520, 10_525, 10_528, 10_540]
}

/// A clock that stands still and a wait that takes `told` events and then says the limit has
/// passed.
fn limit_after(told told: Int) -> report.Hooks {
  let quota = process.new_subject()
  list.each(list.repeat(Nil, told), fn(_) { process.send(quota, Nil) })
  report.Hooks(now_ms: fn() { 0 }, receive: fn(selector, wait) {
    let left = case wait {
      None -> Ok(Nil)
      Some(_) ->
        already_there.look(
          from: quota,
          because: "this process sent the quota to itself",
        )
    }
    result.map(left, fn(_) { process.selector_receive_forever(selector) })
  })
}

pub fn a_crashed_or_overdue_bot_still_gives_a_report_test() -> Nil {
  use <- owned_test.run(20_000)
  let told = [heard(entry()), heard([level(3)])]
  let tell_all = fn(tell: fn(report.Note) -> Nil) { list.each(told, tell) }
  let #(kept, ending) =
    report.collected(
      hooks: report.real_hooks(),
      limit_ms: 10_000,
      work: fn(tell) {
        tell_all(tell)
        report.RuleStopped(route_bot.Reached)
      },
    )
  assert ending == report.RuleStopped(route_bot.Reached)
  assert report.reached(kept) == 3
  let #(kept, ending) =
    report.collected(
      hooks: report.real_hooks(),
      limit_ms: 10_000,
      work: fn(tell) {
        tell_all(tell)
        panic as "the bot's own bug"
      },
    )
  let assert report.BotCrashed(words:) = ending as string.inspect(ending)
  assert string.contains(words, "the bot's own bug")
  assert report.reached(kept) == 3 as "what was heard before the crash"
  let #(kept, ending) =
    report.collected(
      hooks: limit_after(told: 2),
      limit_ms: 600_000,
      work: fn(tell) {
        tell_all(tell)
        process.sleep_forever()
        report.RuleStopped(route_bot.Reached)
      },
    )
  assert ending == report.Overdue(600_000) as string.inspect(ending)
  assert report.reached(kept) == 3 as "what was heard before the limit"
}

pub fn a_needed_ride_is_tagged_server_and_a_wait_on_a_quest_not_settled_test() -> Nil {
  use <- owned_test.run(5000)
  let plan = fn(reason) { report.BotStopped(stops.Unplayable(reason)) }
  // A ride is a server step of its own; why a named quest is not offered is not settled.
  assert report.tag(ending: plan(quest_plan.NeedsRide(1, 0, False)))
    == Some(Server)
  // A goal with no marker: nothing says what would reach it.
  assert report.tag(ending: plan(quest_plan.NoZoneMarker(1, 0)))
    == Some(NotSettled)
  assert report.tag(ending: plan(quest_plan.WaitsOnQuest(1, 0, 2)))
    == Some(NotSettled)
}

pub fn a_quest_whose_call_has_not_rung_is_listed_as_never_offered_test() -> Nil {
  use <- owned_test.run(60_000)
  // Code 11 of `CanAcceptQuest`: a quest of flag 0x400 whose call never rang.
  let tables = fixture_tables.shared()
  let refusals =
    Refusals(outside: [], held: [], refused: [Declined(3487, 11)], offered: [])
  assert report.never_offered(tables:, refusals:, aside: [], moved_on: False)
    == [
      NeverOffered(
        reason: "its call has not rung",
        quests: [3487],
        experience: total([3487]),
      ),
    ]
}

pub fn each_wait_for_a_respawn_is_listed_with_its_creatures_and_length_test() -> Nil {
  use <- owned_test.run(60_000)
  let text =
    report.render(
      tables: fixture_tables.shared(),
      gathered: gathered([heard(entry()), report.Waited([17_215], 60_000)]),
      ending: report.Overdue(1000),
    )
  assert string.contains(text, "60000 ms for Creature2 17215") as text
}

pub fn a_hand_in_refused_for_full_bags_is_the_bots_fault_in_the_report_test() -> Nil {
  use <- owned_test.run(60_000)
  // 0x106 code 27 is Item_InventoryFull (opcode.0x106): the bot left its bags full. Any other
  // code names no fault.
  let rows = [
    #(
      27,
      Bot,
      "stuck at 3480: turn in: refused with code 27: the bags are full",
    ),
    #(23, NotSettled, "stuck at 3480: turn in: refused with code 23"),
  ]
  list.each(rows, fn(row) {
    let #(code, tag, words) = row
    let stop = stops.ServerRefused(step: "3480: turn in", code:)
    let assert Some(kind) = stops.sets_quest_aside(stop:)
      as "a refused step sets its quest aside"
    let aside = [
      Aside(quest_id: 3480, slot: None, kind:, reason: stops.describe(stop:)),
    ]
    let assert [set] = report.set_aside(tables: fixture_tables.shared(), aside:)
      as "one quest is set aside"
    assert set.tag == tag as set.words
    assert set.words == words
    assert report.tag(report.BotStopped(stop:)) == Some(tag) as words
  })
}

pub fn a_quest_done_after_it_was_set_aside_is_not_listed_test() -> Nil {
  use <- owned_test.run(60_000)
  // 0x35C state 3 completes a quest. 3486 stays set aside; 3487 was set aside, returned and
  // completed.
  let aside = [
    Aside(3486, None, aside_kind.RepeatedDeath, "lost at level 3"),
    Aside(3487, Some(2), aside_kind.RepeatedDeath, "lost at level 3"),
  ]
  let text =
    report.render(
      tables: fixture_tables.shared(),
      gathered: gathered([
        heard(entry()),
        report.Heard(frames: [], aside:),
        heard([quest_plan_support.told(quest: 3487, state: 3)]),
      ]),
      ending: report.Overdue(1000),
    )
  assert string.contains(text, "quest 3486 [") as text
  assert !string.contains(text, "quest 3487 [") as text
}

pub fn a_death_names_its_quest_and_its_strikers_and_a_creature_left_out_is_named_test() -> Nil {
  use <- owned_test.run(5000)
  let told =
    gathered([
      heard(entry()),
      report.Fell(
        died: bot_state.OnStep(quest_id: Some(9410)),
        level: 48,
        strikers: [58_791, 58_792],
      ),
      report.Fell(died: bot_state.Hunting(level: 48), level: 48, strikers: [
        62_207,
      ]),
      report.LeftAlone(creature_id: 58_265, why: fight_plan.NotTargetable),
    ])
  let words =
    report.render(
      tables: fixture_tables.shared(),
      gathered: told,
      ending: report.RuleStopped(route_bot.Reached),
    )
  assert string.contains(
    words,
    "Deaths:\n  on quest 9410 at level 48, struck by Creature2 58791, 58792\n  hunting at level 48, struck by Creature2 62207",
  )
    as words
  assert string.contains(
    words,
    "Creatures left out:\n  Creature2 58265: no player can target it",
  )
    as words
}

pub fn the_report_names_a_creature_left_out_because_it_killed_the_bot_test() -> Nil {
  use <- owned_test.run(5000)
  let words =
    report.render(
      tables: fixture_tables.shared(),
      gathered: gathered([
        heard(entry()),
        route_bot_support.note(bot_state.LeftAlone(
          creature_id: 33_951,
          why: fight_plan.KilledTheBot,
        )),
      ]),
      ending: report.RuleStopped(route_bot.Reached),
    )
  assert string.contains(
    words,
    "Creatures left out:\n  Creature2 33951: the bot was killed by it",
  )
    as words
}

pub fn the_report_names_each_item_put_on_and_each_refused_with_its_code_test() -> Nil {
  use <- owned_test.run(5000)
  let words = fn(notes) {
    report.render(
      tables: fixture_tables.shared(),
      gathered: gathered(notes),
      ending: report.RuleStopped(route_bot.Reached),
    )
  }
  // Each as a play of a route passes on what the bot told.
  let told =
    words(list.map(
      [
        bot_state.Equipped(item2_id: 30_459, refused: None),
        bot_state.Equipped(item2_id: 13_523, refused: Some(42)),
      ],
      route_bot_support.note,
    ))
  assert string.contains(
    told,
    "Gear:\n  Item2 30459 put on\n  Item2 13523 refused with code 42",
  )
    as told
  assert !string.contains(words([]), "Gear:")
    as "no section for a run with none"
}

pub fn the_report_counts_the_strikes_left_hit_and_without_time_test() -> Nil {
  use <- owned_test.run(60_000)
  let came = fn(spell4_id, came) { report.Telegraph(spell4_id:, came:) }
  let told =
    gathered([
      heard(entry()),
      came(46_006, telegraph_step.LeftIt),
      came(46_006, telegraph_step.HitIt),
      came(51_993, telegraph_step.LeftIt),
      came(46_006, telegraph_step.LeftIt),
      came(46_006, telegraph_step.NoTimeFor),
      came(46_006, telegraph_step.HitIt),
      came(46_006, telegraph_step.LeftIt),
      came(5, telegraph_step.NotRead),
      report.Fought(ms: 40_000, dealt: 1000, taken: 1500),
      report.Fought(ms: 20_000, dealt: 2000, taken: 0),
    ])
  let words =
    report.render(
      tables: fixture_tables.shared(),
      gathered: told,
      ending: report.RuleStopped(route_bot.Reached),
    )
  assert string.contains(
    words,
    "Telegraphs by spell:\n  Spell4 5: not read, 1 cast\n  Spell4 46006: left 3, hit 2, no time 1\n  Spell4 51993: left 1, hit 0, no time 0\n  all spells: left 4, hit 2, no time 1",
  )
    as words
  assert string.contains(
    words,
    "Fights:\n  time in the turns of fights: 60000 ms\n  damage dealt: 3000, 3000 a fight minute\n  damage taken: 1500, 1500 a fight minute",
  )
    as words
}

pub fn a_walk_ordered_behind_a_door_is_told_on_the_ground_alone_test() -> Nil {
  use <- owned_test.run(5000)
  // The route orders a walk to the next leg's node wherever the bot stands. Behind a door the
  // bot takes the way back first, and the order comes again on the ground.
  let walk = fn(away) {
    route_bot_support.walk_note(
      away:,
      from_zone: 13,
      to_zone: 29,
      from: #(0.0, 0.0, 0.0),
      to: #(3.0, 0.0, 4.0),
    )
  }
  assert walk(None)
    == Some(Stood(Walked(from_zone: 13, to_zone: 29, metres: 5.0)))
  // Between a place of World 1833 and one of the leg's world no distance lies.
  assert walk(Some(1833)) == None
}

/// The result line's fields: level with no stand-in, level, done, XP short of 50, quests,
/// deaths, share of XP from kills, minutes and the stop.
fn result_fields(
  gathered: report.Gathered,
  ending: report.Ending,
) -> List(String) {
  let assert Ok(line) =
    report.result_line(
      tables: fixture_tables.shared(),
      gathered:,
      ending:,
      ms: 150_000,
    )
    as "the fixture holds the XpPerLevel rows"
  string.split(line, "\t")
}

/// A character made ready at 46 that gained 8,486,734 XP and was told level 49.
fn at_49_from_46() -> report.Gathered {
  gathered([
    Stood(TypedLevel(46)),
    heard(entry()),
    heard([gained(8_486_734, 2), level(49)]),
  ])
}

pub fn a_result_line_gives_the_level_with_its_part_and_the_experience_short_of_50_test() -> Nil {
  use <- owned_test.run(5000)
  // XpPerLevel `minXpForLevel`: row 46 17,487,670, row 49 23,862,010, row 50 26,360,090, so
  // 25,974,404 is 0.85 of the way from 49 to 50 and 385,686 short of 50.
  let assert [unaided, reached, done, short, quests, deaths, share, minutes, _] =
    result_fields(at_49_from_46(), report.RuleStopped(route_bot.Reached))
  assert [unaided, reached, done, short] == ["-", "49.85", "yes", "385686"]
  assert [quests, deaths, share, minutes] == ["0", "0", "100", "3"]
  let assert [unaided, reached, _, short, ..] =
    result_fields(
      gathered([heard(entry())]),
      report.RuleStopped(route_bot.Reached),
    )
  assert [unaided, reached, short] == ["1.00", "1.00", "26360090"]
    as "a new character with no experience"
}

pub fn a_result_line_is_done_only_at_the_stretchs_end_or_level_50_test() -> Nil {
  use <- owned_test.run(5000)
  let cases = [
    #(report.RuleStopped(route_bot.Reached), "yes"),
    #(report.RuleStopped(route_bot.LegDone(next_level: 14)), "yes"),
    #(report.RuleStopped(route_bot.QuestBound(quests: 4)), "no"),
    #(report.RuleStopped(route_bot.MinuteBound(minutes: 300)), "no"),
    #(
      report.RuleStopped(route_bot.FareShort(fare: 10, credits: 1, kills: 2)),
      "no",
    ),
    #(report.RuleStopped(route_bot.LevelShort(why: route_bot.NoPrey)), "no"),
    #(report.BotStopped(stops.BarRefused(result: 1)), "no"),
    #(report.Stuck(words: "the landing"), "no"),
    #(report.Overdue(limit_ms: 1000), "no"),
    #(report.ServerFailed(words: "closed"), "no"),
    #(report.BotCrashed(words: "a panic\non two\tlines"), "no"),
  ]
  list.each(cases, fn(one) {
    let #(ending, done) = one
    let fields = result_fields(at_49_from_46(), ending)
    assert list.length(fields) == 9
      as { "one line of nine fields: " <> string.inspect(fields) }
    let assert [_, _, told, ..] = fields
    assert #(ending, told) == #(ending, done)
  })
}

pub fn a_result_line_of_a_new_character_keeps_its_level_with_no_stand_in_test() -> Nil {
  use <- owned_test.run(5000)
  // XpPerLevel `minXpForLevel`: row 6 6,280, row 7 8,920, row 8 12,510, so 6,544 XP is a
  // tenth of the way from 6 to 7.
  let walked =
    gathered([
      heard(entry()),
      heard([gained(6544, 3), level(6)]),
      Stood(Walked(from_zone: 13, to_zone: 29, metres: 100.0)),
      heard([gained(5966, 3), level(8)]),
    ])
  let assert [unaided, reached, ..] =
    result_fields(walked, report.RuleStopped(route_bot.Reached))
  assert [unaided, reached] == ["6.10", "8.00"]
}

pub fn a_quest_no_door_leads_to_is_never_offered_by_its_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let refusals =
    Refusals(..quest_plan.no_refusals, refused: [
      quest_plan.NoDoor(8870, doors.Area(22, Some(doors.Chamber))),
    ])
  let listed = [
    NeverOffered(
      reason: "no door leads to the Enigma Chamber under World 22",
      quests: [8870],
      experience: total([8870]),
    ),
  ]
  list.each([False, True], fn(moved_on) {
    assert report.never_offered(
        tables: fixture_tables.shared(),
        refusals:,
        aside: [],
        moved_on:,
      )
      == listed
      as "listed by its place, and never as not needed"
  })
}
