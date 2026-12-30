//// A dungeon's run of the map's event rule (`genesis_prime/map/public_event`): inputs and a
//// time in, what each player is told out. The event is the client's PublicEvent 161 (Kel
//// Voreth, World 1336) as its rows give it. Expected values come from these places.
////
//// - Objective 445 (the Blood Pit) needs 3 kills. Its row's TargetGroup 3972 is any unit
////   of UnitRace 184 or 278, which Grond (Creature2 32534, race 278), Drokk (32536) and
////   Trogun (32531, 32533, race 184) are too, so the server counts bezgelor's four pit
////   creatures instead: Creature2 51068, 51069, 50991 and 50992, the gladiator and the
////   necromancer, normal and veteran, all of race 184. No boss's death counts there.
//// - Objectives 444 and 446 need one kill of Grond or of Drokk, and 449, a script objective,
////   the death of Trogun. Objective 3202 is "within 40 minutes": 2,400,000 ms.
//// - The order 445, 444, 446, 449 is retail guides' and bezgelor's: no row gives it.
//// - The Sanctuary of the Swordmaiden's event 166 and Stormtalon's Lair's 145: the client's
////   objective rows give each goal's creatures (480 Creature2 28721, 483 28727, 486 28733,
////   479 28600, 492 28735; 312 17160). That 480, 483 and 486 are one step, finished in any
////   order, is another server's (bezgelor), and the goals' texts agree. Which creature's
////   door opens on which step is this project's guess, on the client's creature names.
//// - A dungeon's challenge goals are the client's rows of category 3. Their creatures, spells,
////   times and points are those rows'; where and when each opens is bezgelor's or this
////   project's guess, as `content.dungeon_goal` marks each.
//// - Skullcano's event 148: 322 is a kill of Thunderfoot (Creature2 24475), 323 of Octog
////   (24486), 324 of Mordechai (24489), in another server's (bezgelor) order.

import genesis_prime/data/message/public_event_leave_reason.{LeftArea}
import genesis_prime/data/message/public_event_objective_status.{
  Active, Failed, Succeeded,
}
import genesis_prime/data/table/id.{
  Creature2Id, Faction2Id, PublicEventId, PublicEventObjectiveId, Spell4Id,
  UnitRaceId,
}
import genesis_prime/data/table/loader/store
import genesis_prime/data/world/dungeon_event.{DungeonEvent}
import genesis_prime/data/world/dungeon_rows.{Selected}
import genesis_prime/data/world/event_medal.{
  type Tier, Bronze, NoMedal, Reward, Script,
}
import genesis_prime/data/world/public_event
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/map/public_event.{
  type Input, type State, Camped, Dead, Due, Ended, Hit, Loaded, Moved, Removed,
  UsedUnit,
} as events
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/root/content/dungeon as content_dungeon
import genesis_prime/shared/creature/static_object.{
  type DoorStand, DoorClosed, DoorOpen,
}
import genesis_prime/shared/public_event/news.{
  type News, End, Ended as EventEnded, Joined, Left, ObjectiveChanged,
  PointsChanged, Standing,
}
import genesis_prime/shared/unit/player_faction.{Exile}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import map/map_support
import qcheck
import support/dungeon_content
import support/fixture_tables
import support/owned_key
import support/place_support
import support/public_event_support as news_of
import tools/owned_test

/// The time the first player is ready.
const start = 1000

/// Forty minutes.
const limit = 2_400_000

fn place(x: Float) -> Place {
  place_support.at(world_id: 1336, world_zone_id: 1660, x:, y: 0.0, z: 0.0)
}

/// A gladiator of the Blood Pit.
fn osun() -> target_group.Unit {
  news_of.kel_voreth_unit(51_068, race: 184)
}

fn grond() -> target_group.Unit {
  news_of.kel_voreth_unit(32_534, race: 278)
}

fn drokk() -> target_group.Unit {
  news_of.kel_voreth_unit(32_536, race: 184)
}

fn trogun() -> target_group.Unit {
  news_of.kel_voreth_unit(32_531, race: 184)
}

fn veteran_trogun() -> target_group.Unit {
  news_of.kel_voreth_unit(32_533, race: 184)
}

/// A slave of the pit, of a race the Blood Pit does not count.
fn slave() -> target_group.Unit {
  news_of.kel_voreth_unit(37_119, race: 78)
}

/// The dead after which only Trogun's step is left.
fn all_but_trogun() -> List(target_group.Unit) {
  [osun(), osun(), osun(), grond(), drokk()]
}

fn dungeon() -> State {
  events.new(
    tables: fixture_tables.shared(),
    events: [news_of.kel_voreth()],
    records: [],
    stored: news_of.stored([trogun(), slave(), ..all_but_trogun()]),
    found: set.new(),
  )
}

fn told(news: List(#(UnitAddress, News)), number: Int) -> List(News) {
  list.key_filter(news, map_support.address(number))
}

fn loaded(number: Int) -> Input {
  Loaded(
    player: map_support.address(number),
    place: place(0.0),
    faction: Exile,
    who: news_of.who(number),
  )
}

/// What a player who arrives once every step of Kel Voreth's event has succeeded is told.
fn finished_leave() -> News {
  Left(
    event_id: PublicEventId(161),
    reason: LeftArea,
    done: list.map([445, 444, 446, 449], PublicEventObjectiveId),
  )
}

/// A dungeon whose first player is ready.
fn started() -> State {
  news_of.run(dungeon(), [#(start, loaded(1))]).0
}

fn changed(
  id id: Int,
  status status: public_event_objective_status.PublicEventObjectiveStatus,
  count count: Int,
  elapsed_ms elapsed_ms: Int,
) -> News {
  ObjectiveChanged(news_of.kel_voreth_news(id:, status:, count:, elapsed_ms:))
}

/// What a player of Kel Voreth's event is told of its points (PublicEvent 161).
fn points(points: Int) -> News {
  PointsChanged(event_id: PublicEventId(161), points:)
}

/// The end of a run in which every step succeeded, with the points it made and their medal.
fn ended(
  elapsed_ms elapsed_ms: Int,
  timer timer: public_event_objective_status.PublicEventObjectiveStatus,
  points points: Int,
  medal medal: Tier,
) -> News {
  EventEnded(End(
    event_id: PublicEventId(161),
    won: True,
    elapsed_ms:,
    objectives: [
      #(PublicEventObjectiveId(445), Succeeded),
      #(PublicEventObjectiveId(444), Succeeded),
      #(PublicEventObjectiveId(446), Succeeded),
      #(PublicEventObjectiveId(449), Succeeded),
      #(PublicEventObjectiveId(3202), timer),
      // "The Sky Is Falling", won as Drokk dies with nobody hit.
      #(PublicEventObjectiveId(976), Succeeded),
    ],
    standing: Some(
      Standing(
        reward: Reward(kind: Script, tier: medal),
        own_points: points,
        participants: [],
      ),
    ),
  ))
}

pub fn a_dungeon_event_starts_at_the_first_ready_player_and_takes_in_everyone_test() -> Nil {
  use <- owned_test.run(10_000)
  // No radius: the first player stands far from the event's place.
  let #(state, news) =
    news_of.run(dungeon(), [
      #(
        start,
        Loaded(map_support.address(1), place(50_000.0), Exile, news_of.who(1)),
      ),
    ])
  assert told(news, 1) == news_of.fresh_kel_voreth_join(0)
  let #(state, news) = news_of.run(state, [#(6000, loaded(2))])
  assert told(news, 2) == news_of.fresh_kel_voreth_join(5000)
  assert told(news, 1) == []
  // Nobody leaves it by walking away.
  let #(_, news) =
    news_of.run(state, [
      #(7000, Moved(player: map_support.address(1), place: place(90_000.0))),
    ])
  assert news == []
}

pub fn a_dungeon_objective_opens_when_the_one_before_it_succeeds_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, news) = news_of.run(started(), [#(2000, Dead([osun()]))])
  assert told(news, 1) == [changed(445, Active, 1, 1000)]
  let #(state, news) =
    news_of.run(state, [#(4000, Dead([osun(), osun(), osun()]))])
  assert told(news, 1)
    == [changed(445, Succeeded, 3, 3000), changed(444, Active, 0, 0)]
  let #(state, news) =
    news_of.run(state, [#(5000, Dead([osun(), osun(), osun(), grond()]))])
  assert told(news, 1)
    == [
      changed(444, Succeeded, 1, 1000),
      changed(446, Active, 0, 0),
      points(500),
    ]
  let #(_, news) = news_of.run(state, [#(6000, Dead(all_but_trogun()))])
  assert told(news, 1)
    == [
      changed(446, Succeeded, 1, 1000),
      changed(449, Active, 0, 0),
      changed(976, Succeeded, 1, 0),
      points(1400),
    ]
}

pub fn a_kill_made_before_its_objective_opens_counts_when_it_opens_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(
    [
      #("Grond, then the pit", [
        #([grond()], []),
        #([grond(), osun()], [changed(445, Active, 1, 2000)]),
        #([grond(), osun(), osun()], [changed(445, Active, 2, 3000)]),
        #([grond(), osun(), osun(), osun()], [
          changed(445, Succeeded, 3, 4000),
          changed(444, Succeeded, 1, 0),
          changed(446, Active, 0, 0),
          points(500),
        ]),
      ]),
      #("the bosses in reverse order, then the pit", [
        #([trogun()], []),
        #([trogun(), drokk()], []),
        #([trogun(), drokk(), grond()], []),
        #([trogun(), drokk(), grond(), osun()], [changed(445, Active, 1, 4000)]),
        #([trogun(), drokk(), grond(), osun(), osun()], [
          changed(445, Active, 2, 5000),
        ]),
        #([trogun(), drokk(), grond(), osun(), osun(), osun()], [
          changed(445, Succeeded, 3, 6000),
          changed(444, Succeeded, 1, 0),
          changed(446, Succeeded, 1, 0),
          changed(449, Succeeded, 1, 0),
          changed(3202, Succeeded, 1, 6000),
          changed(976, Succeeded, 1, 0),
          points(4400),
          ended(6000, Succeeded, 4400, Bronze),
        ]),
        #([trogun(), drokk(), grond(), osun(), osun(), osun(), osun()], []),
      ]),
    ],
    fn(row) {
      let #(reason, kills) = row
      list.index_fold(kills, started(), fn(state, kill, index) {
        let #(dead, expected) = kill
        let #(state, news) =
          news_of.run(state, [#(start + { index + 1 } * 1000, Dead(dead))])
        assert told(news, 1) == expected as reason
        state
      })
    },
  )
}

pub fn only_the_pits_own_creatures_count_for_the_blood_pit_test() -> Nil {
  use <- owned_test.run(10_000)
  let counted = [changed(445, Active, 1, 1000)]
  list.each(
    [
      #("the gladiator", 51_068, counted),
      #("the veteran gladiator", 51_069, counted),
      #("the necromancer", 50_991, counted),
      #("the veteran necromancer", 50_992, counted),
      #("a gladiator elsewhere in the dungeon, of race 184", 51_453, []),
    ],
    fn(row) {
      let #(reason, creature_id, expected) = row
      let unit = news_of.kel_voreth_unit(creature_id, race: 184)
      let #(_, news) = news_of.run(started(), [#(2000, Dead([unit]))])
      assert told(news, 1) == expected as reason
    },
  )
}

pub fn the_named_creatures_death_completes_a_scripted_objective_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = news_of.run(started(), [#(2000, Dead(all_but_trogun()))])
  let completed = [
    changed(449, Succeeded, 1, 1000),
    changed(3202, Succeeded, 1, 2000),
    points(4400),
    ended(2000, Succeeded, 4400, Bronze),
  ]
  list.each(
    [
      #("Trogun", trogun(), completed),
      #("the veteran Trogun", veteran_trogun(), completed),
      #("another creature", osun(), []),
    ],
    fn(row) {
      let #(reason, unit, expected) = row
      let #(_, news) =
        news_of.run(state, [#(3000, Dead([unit, ..all_but_trogun()]))])
      assert told(news, 1) == expected as reason
    },
  )
}

pub fn a_dungeon_event_ends_once_when_its_last_step_succeeds_test() -> Nil {
  use <- owned_test.run(10_000)
  let everyone = [trogun(), ..all_but_trogun()]
  let #(state, _) =
    news_of.run(started(), [#(1500, loaded(2)), #(2000, Dead(all_but_trogun()))])
  let #(state, news) = news_of.run(state, [#(3000, Dead(everyone))])
  // 1695, whose count is -1, is not among the objectives that had to succeed.
  let end = [
    changed(449, Succeeded, 1, 1000),
    changed(3202, Succeeded, 1, 2000),
    points(4400),
    ended(2000, Succeeded, 4400, Bronze),
  ]
  assert told(news, 1) == end
  assert told(news, 2) == end
  assert events.next_deadline(state) == None as "nothing is due after the end"
  list.each(
    [
      #("a kill after the end", Dead([osun(), ..everyone])),
      #("a due timer long after", Due([])),
    ],
    fn(row) {
      let #(reason, input) = row
      let #(_, news) = news_of.run(state, [#(limit * 2, input)])
      assert news == [] as reason
    },
  )
}

pub fn a_dungeon_event_with_no_timer_ends_with_its_last_step_and_never_by_time_test() -> Nil {
  use <- owned_test.run(10_000)
  let records = dungeon_content.records()
  let key = owned_key.new_fixture_key()
  content_dungeon.put(
    key:,
    selected: Selected(
      ..records,
      events: list.map(records.events, fn(record) {
        DungeonEvent(..record, timer: None)
      }),
    ),
  )
  let state =
    events.new(
      tables: store.with_content(tables: fixture_tables.shared(), key:),
      events: [news_of.kel_voreth()],
      records: [],
      stored: news_of.stored([trogun(), slave(), ..all_but_trogun()]),
      found: set.new(),
    )
  let #(state, _) =
    news_of.run(state, [#(start, loaded(1)), #(2000, Dead(all_but_trogun()))])
  assert events.next_deadline(state) == None as "no time ends it"
  let #(_, news) =
    news_of.run(state, [
      #(start + limit, Due([])),
      #(start + limit + 1000, Dead([trogun(), ..all_but_trogun()])),
    ])
  let assert [_, _, EventEnded(End(won: True, objectives:, ..))] = told(news, 1)
    as "its last step wins it"
  assert list.map(objectives, fn(objective) { objective.0.value })
    == [445, 444, 446, 449, 976]
}

pub fn the_timer_bonus_is_settled_before_the_end_is_told_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) = news_of.run(started(), [#(2000, Dead(all_but_trogun()))])
  assert events.next_deadline(state) == Some(start + limit)
  let due = start + limit
  let failed = changed(3202, Failed, 0, limit)
  list.each(
    [
      #("1 ms before the limit", due - 1, [
        changed(449, Succeeded, 1, limit - 1001),
        changed(3202, Succeeded, 1, limit - 1),
        points(4400),
        ended(limit - 1, Succeeded, 4400, Bronze),
      ]),
      #("at the limit", due, [
        failed,
        changed(449, Succeeded, 1, limit - 1000),
        points(1900),
        ended(limit, Failed, 1900, NoMedal),
      ]),
      #("1 ms after it", due + 1, [
        failed,
        changed(449, Succeeded, 1, limit - 999),
        points(1900),
        ended(limit + 1, Failed, 1900, NoMedal),
      ]),
    ],
    fn(row) {
      let #(reason, at_ms, expected) = row
      let #(_, news) =
        news_of.run(state, [#(at_ms, Dead([trogun(), ..all_but_trogun()]))])
      assert told(news, 1) == expected as reason
    },
  )
}

pub fn a_dungeon_run_with_nobody_inside_goes_on_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(camped, news) =
    news_of.run(started(), [
      #(1500, Removed(player: map_support.address(1), why: Camped)),
    ])
  assert told(news, 1) == [news_of.kel_voreth_leave()]
    as "a player who goes elsewhere"
  let #(state, news) =
    news_of.run(started(), [
      #(1500, Removed(player: map_support.address(1), why: Ended)),
    ])
  assert news == [] as "a player whose client is gone"
  assert events.next_deadline(state) == events.next_deadline(camped)
  // Past the 180 s after which an open-world run is dropped.
  let #(state, news) =
    news_of.run(state, [#(200_000, Due([])), #(200_001, Dead([osun()]))])
  assert news == []
  let #(back, news) = news_of.run(state, [#(201_000, loaded(1))])
  assert told(news, 1)
    == news_of.kel_voreth_join(200_000, [
      news_of.kel_voreth_news(445, Active, 1, 200_000),
      news_of.kel_voreth_news(3202, Active, 0, 200_000),
    ])
  // The last boss dies with nobody inside: the run ends and nobody is told.
  let #(state, news) =
    news_of.run(back, [
      #(202_000, Removed(player: map_support.address(1), why: Ended)),
      #(203_000, Dead([trogun(), ..all_but_trogun()])),
    ])
  assert news == []
  let #(_, news) = news_of.run(state, [#(204_000, loaded(1))])
  assert told(news, 1) == [finished_leave()]
}

pub fn a_finished_dungeon_event_is_not_told_to_a_later_join_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) =
    news_of.run(started(), [#(2000, Dead([trogun(), ..all_but_trogun()]))])
  let #(state, news) = news_of.run(state, [#(3000, loaded(2))])
  assert news == [#(map_support.address(2), finished_leave())]
    as "it is told to drop the event, and the goals that are done"
  // Long after: an open-world event would rest and then start again.
  let #(_, news) = news_of.run(state, [#(limit * 2, loaded(3))])
  assert news == [#(map_support.address(3), finished_leave())]
}

/// A creature of Stormtalon's Lair or the Sanctuary, which its goals count by its
/// Creature2 id.
fn boss(creature_id: Int) -> target_group.Unit {
  target_group.Unit(
    creature_id: Creature2Id(creature_id),
    faction_id: Faction2Id(978),
    unit_race_id: UnitRaceId(0),
    set_id: 0,
  )
}

/// The event of the dungeon world with these creatures stored, its first player ready.
fn begun(world_id: Int, stored: List(target_group.Unit)) -> State {
  let state =
    events.new(
      tables: fixture_tables.shared(),
      events: public_event.of_world(tables: fixture_tables.shared(), world_id:),
      records: [],
      stored: news_of.stored(stored),
      found: set.new(),
    )
  news_of.run(state, [#(start, loaded(1))]).0
}

fn sanctuary() -> State {
  begun(1271, list.map([28_600, 28_721, 28_727, 28_733, 28_735], boss))
}

/// Each objective the news changed, with how it then stood.
fn statuses(
  news: List(#(UnitAddress, News)),
) -> List(#(Int, public_event_objective_status.PublicEventObjectiveStatus)) {
  list.filter_map(told(news, 1), fn(one) {
    case one {
      ObjectiveChanged(objective) -> Ok(#(objective.id.value, objective.status))
      _ -> Error(Nil)
    }
  })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}

/// The three wings' goals, each with its boss, in every order.
fn wing_orders() -> List(List(#(Int, Int))) {
  list.permutations([#(480, 28_721), #(483, 28_727), #(486, 28_733)])
}

pub fn goals_of_one_step_finish_in_any_order_and_the_next_waits_for_all_test() -> Nil {
  use <- owned_test.run(30_000)
  use order <- list.each(wing_orders())
  let dead = [boss(28_600)]
  let #(state, news) = news_of.run(sanctuary(), [#(2000, Dead(dead))])
  // 2385, "Splatter Skipper", opens with Ondu's goal (480).
  assert statuses(news)
    == [
      #(479, Succeeded),
      #(480, Active),
      #(483, Active),
      #(486, Active),
      #(2385, Active),
    ]
    as "the three wings open at once"
  let assert [
    #(first, first_boss),
    #(second, second_boss),
    #(third, third_boss),
  ] = order
  // Ondu's death wins 2385 with its wing.
  let done = fn(wing, more) {
    let won = case wing {
      480 -> [#(480, Succeeded), #(2385, Succeeded)]
      _ -> [#(wing, Succeeded)]
    }
    list.append(won, more)
    |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
  }
  let dead = [boss(first_boss), ..dead]
  let #(state, news) = news_of.run(state, [#(3000, Dead(dead))])
  assert statuses(news) == done(first, []) as "one wing done"
  let dead = [boss(second_boss), ..dead]
  let #(state, news) = news_of.run(state, [#(4000, Dead(dead))])
  assert statuses(news) == done(second, []) as "two wings done"
  let dead = [boss(third_boss), ..dead]
  let #(_, news) = news_of.run(state, [#(5000, Dead(dead))])
  assert statuses(news) == done(third, [#(492, Active)])
    as "the last wing opens Selene's step"
}

/// How the door of the creature stands.
fn door(state: State, creature: Int) -> Result(DoorStand, Nil) {
  events.door_stand(
    doors: events.doors(state:),
    creature: Creature2Id(creature),
    prop: 0,
  )
}

pub fn a_door_opens_when_every_goal_of_its_step_is_done_test() -> Nil {
  use <- owned_test.run(30_000)
  // The temple's south door (29894) waits for the three wings, whatever their order.
  list.each(wing_orders(), fn(order) {
    let state = sanctuary()
    assert door(state, 29_894) == Ok(DoorClosed)
    let #(_, stands) =
      list.map_fold(order, #([boss(28_600)], state), fn(done, wing) {
        let #(dead, state) = done
        let dead = [boss(wing.1), ..dead]
        let state = news_of.run(state, [#(2000, Dead(dead))]).0
        #(#(dead, state), door(state, 29_894))
      })
    assert stands == [Ok(DoorClosed), Ok(DoorClosed), Ok(DoorOpen)]
  })
  // A boss wall of one goal (35180, after 312), and the walls that stand open from the start.
  let lair = begun(382, list.map([17_160, 17_166, 17_163], boss))
  assert list.map([35_180, 36_078, 40_735, 36_079], door(lair, _))
    == [Ok(DoorClosed), Ok(DoorClosed), Ok(DoorOpen), Ok(DoorOpen)]
  let lair = news_of.run(lair, [#(2000, Dead([boss(17_160)]))]).0
  assert list.map([35_180, 36_078], door(lair, _))
    == [Ok(DoorOpen), Ok(DoorClosed)]

  // Skullcano's branch doors (32942) open on Thunderfoot's step and the iris door before
  // Mordechai (32943) on Octog's; Octog's wall (44332) stands open.
  let skullcano = begun(1263, list.map([24_475, 24_486, 24_489], boss))
  let doors = fn(state) { list.map([32_942, 32_943, 44_332], door(state, _)) }
  assert doors(skullcano) == [Ok(DoorClosed), Ok(DoorClosed), Ok(DoorOpen)]
  let dead = [boss(24_475)]
  let skullcano = news_of.run(skullcano, [#(2000, Dead(dead))]).0
  assert doors(skullcano) == [Ok(DoorOpen), Ok(DoorClosed), Ok(DoorOpen)]
  let dead = [boss(24_486), ..dead]
  let skullcano = news_of.run(skullcano, [#(3000, Dead(dead))]).0
  assert doors(skullcano) == [Ok(DoorOpen), Ok(DoorOpen), Ok(DoorOpen)]

  // Infestation's three doors are one creature (22494), each at its own prop: the airlock
  // opens on 228, the hallway on 1007 and the Medical Bay's at the use of the panel 22662.
  let airlock = 1_070_889
  let hallway = 2_209_465
  let medical_bay = 1_070_904
  let stands = fn(state) {
    list.map([airlock, hallway, medical_bay], fn(prop) {
      events.door_stand(
        doors: events.doors(state:),
        creature: Creature2Id(22_494),
        prop:,
      )
    })
  }
  let at = fn(x, z) { place_support.in_infestation(x:, z:) }
  let vent = boss(22_493)
  let breach = boss(36_844)
  let panel = boss(22_662)
  let use_of = fn(spawn, unit, index) {
    #(2000, events.UsedUnit(spawn: SpawnId(spawn), unit:, index:))
  }
  let stored =
    list.flatten([
      list.repeat(vent, 3),
      list.repeat(breach, 6),
      [panel, boss(22_489), boss(22_669), boss(26_833)],
    ])
  let state = begun(1232, stored)
  assert stands(state) == [Ok(DoorClosed), Ok(DoorClosed), Ok(DoorClosed)]
  let #(opened, _) = news_of.run(state, [use_of(31, panel, 0)])
  assert stands(opened) == [Ok(DoorClosed), Ok(DoorClosed), Ok(DoorOpen)]
    as "the panel's use opens its door, whatever step the run is on"

  let arrive = #(
    2000,
    Moved(player: map_support.address(1), place: at(-0.2, 87.6)),
  )
  let vents = list.map([0, 1, 2], fn(i) { use_of(1 + i, vent, i) })
  let #(state, _) = news_of.run(state, [arrive, ..vents])
  assert stands(state) == [Ok(DoorOpen), Ok(DoorClosed), Ok(DoorClosed)]
  let breaches =
    list.map([0, 1, 2, 3, 4, 5], fn(i) { use_of(11 + i, breach, i) })
  let #(state, _) = news_of.run(state, breaches)
  assert stands(state) == [Ok(DoorOpen), Ok(DoorOpen), Ok(DoorClosed)]
}

/// Darkwitch Gurka, Creature2 33049, Kel Voreth's optional boss, whom goal 453 names.
fn gurka() -> target_group.Unit {
  news_of.kel_voreth_unit(33_049, race: 0)
}

/// The points each points message told player 1, in order.
fn points_told(news: List(#(UnitAddress, News))) -> List(Int) {
  list.filter_map(told(news, 1), fn(one) {
    case one {
      PointsChanged(points:, ..) -> Ok(points)
      _ -> Error(Nil)
    }
  })
}

/// Goal 453 opens when Grond's goal (444) has succeeded, as a community tester of the original
/// game reports it, and no step waits for it (its row's flags hold the optional bit 0x04).
pub fn an_optional_goal_opens_at_its_opening_and_delays_no_step_test() -> Nil {
  use <- owned_test.run(10_000)
  let state =
    events.new(
      tables: fixture_tables.shared(),
      events: [news_of.kel_voreth()],
      records: [],
      stored: news_of.stored([gurka(), trogun(), slave(), ..all_but_trogun()]),
      found: set.new(),
    )
  let #(state, news) = news_of.run(state, [#(start, loaded(1))])
  assert told(news, 1) == news_of.fresh_kel_voreth_join(0)
  let #(state, news) =
    news_of.run(state, [#(2000, Dead([osun(), osun(), osun()]))])
  assert statuses(news) == [#(444, Active), #(445, Succeeded)]
    as "not before Grond is dead"
  let #(state, news) =
    news_of.run(state, [#(3000, Dead([osun(), osun(), osun(), grond()]))])
  assert statuses(news) == [#(444, Succeeded), #(446, Active), #(453, Active)]
  let #(state, _) = news_of.run(state, [#(4000, Dead(all_but_trogun()))])
  let #(_, news) =
    news_of.run(state, [#(5000, Dead([trogun(), ..all_but_trogun()]))])
  let assert [EventEnded(End(won: True, objectives:, ..))] =
    list.filter(told(news, 1), fn(one) {
      case one {
        EventEnded(..) -> True
        _ -> False
      }
    })
    as "Trogun's death ends the event"
  assert list.key_find(objectives, PublicEventObjectiveId(453)) == Ok(Active)
    as "with Gurka's goal open"
}

/// Goal 502, "Moldwood Skurge and Crawlers", counts the deaths of Creature2 28878, 28929 and
/// 41203 up to its row's 6 (another server's creatures: its TargetGroup 3380 is of sets,
/// which the server matches no unit against).
pub fn a_set_goal_counts_the_creatures_named_for_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let state =
    begun(
      1271,
      list.map(
        [
          28_600, 28_721, 28_727, 28_733, 28_735, 28_878, 28_878, 28_878, 28_929,
          28_929, 41_203, 29_248,
        ],
        boss,
      ),
    )
  let counts = fn(news) {
    news_of.told_of(news, number: 1, id: 502)
    |> list.map(fn(one) { #(one.count, one.needed) })
  }
  let #(state, news) = news_of.run(state, [#(2000, Dead([boss(28_878)]))])
  assert counts(news) == [#(1, 6)]
  let dead = [boss(28_878), boss(28_929)]
  let #(state, news) = news_of.run(state, [#(3000, Dead(dead))])
  assert counts(news) == [#(2, 6)]
  let dead = [boss(41_203), ..dead]
  let #(state, news) = news_of.run(state, [#(4000, Dead(dead))])
  assert counts(news) == [#(3, 6)]
  let dead = [boss(29_248), ..dead]
  let #(_, news) = news_of.run(state, [#(5000, Dead(dead))])
  assert counts(news) == [] as "a fourth creature counts for nothing"
}

/// Goal 495 needs 8 of TargetGroup 3372, whose group 3373 lists Creature2 28580, and pays its
/// row's medalPointValue, 300.
pub fn a_goals_points_are_told_when_it_succeeds_and_not_before_test() -> Nil {
  use <- owned_test.run(10_000)
  let state =
    begun(
      1271,
      list.map([28_600, 28_721, 28_727, 28_733, 28_735], boss)
        |> list.append(list.repeat(boss(28_580), 8)),
    )
  let #(state, news) =
    news_of.run(state, [#(2000, Dead(list.repeat(boss(28_580), 7)))])
  assert news_of.told_of(news, number: 1, id: 495)
    |> list.map(fn(one) { #(one.status, one.count) })
    == [#(Active, 7)]
  assert points_told(news) == []
  let #(_, news) =
    news_of.run(state, [#(3000, Dead(list.repeat(boss(28_580), 8)))])
  assert told(news, 1)
    |> list.filter(fn(one) {
      one == PointsChanged(event_id: PublicEventId(166), points: 300)
    })
    |> list.length
    == 1
  assert points_told(news) == [300]
}

/// The client's bars read the points of an event the player takes part in (`0x14068bd60`),
/// which the end's message ends, so the last points are told before it.
pub fn the_last_points_are_told_before_the_end_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, news) = news_of.run(started(), [#(2000, Dead(all_but_trogun()))])
  assert points_told(news) == [1400]
    as "Grond's 500, Drokk's 500 and The Sky Is Falling's 400"
  let #(_, news) =
    news_of.run(state, [#(3000, Dead([trogun(), ..all_but_trogun()]))])
  assert told(news, 1)
    == [
      changed(449, Succeeded, 1, 1000),
      changed(3202, Succeeded, 1, 2000),
      // Trogun's 500 and the time bonus's 2500.
      points(4400),
      ended(2000, Succeeded, 4400, Bronze),
    ]
}

/// A join clears the client's own stats (`0x1405f2ae0`), so a player with no points to see is
/// told none.
pub fn a_late_player_is_told_the_points_so_far_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, news) = news_of.run(started(), [#(2000, loaded(2))])
  assert told(news, 2) == news_of.fresh_kel_voreth_join(1000)
    as "with no point, nothing more than the join"
  let #(state, _) =
    news_of.run(started(), [#(2000, Dead([osun(), osun(), osun(), grond()]))])
  let #(_, news) = news_of.run(state, [#(3000, loaded(2))])
  let assert [_left, _joined, last] = told(news, 2)
    as "the points follow the join"
  assert last == points(500)
}

/// A unit of a Kel Voreth goal's creature: a Slave (32621), War Supplies (33334), Data Storage
/// (33155) or a Forge (33302).
fn goal_unit(creature_id: Int) -> target_group.Unit {
  news_of.kel_voreth_unit(creature_id, race: 0)
}

/// Kel Voreth with as many units stored as the four goals that use or kill them count: 18
/// Slaves, 10 War Supplies, 6 Data Storages and 6 Forges.
fn kel_voreth_with_goal_units() -> State {
  begun(
    1336,
    list.flatten([
      [trogun(), ..all_but_trogun()],
      list.repeat(goal_unit(32_621), 18),
      list.repeat(goal_unit(33_334), 10),
      list.repeat(goal_unit(33_155), 6),
      list.repeat(goal_unit(33_302), 6),
    ]),
  )
}

/// A finished use of the stored unit of the creature whose checklist index is `index`.
fn use_of_index(creature_id: Int, index: Int) -> Input {
  UsedUnit(
    spawn: SpawnId(1000 * creature_id + index),
    unit: goal_unit(creature_id),
    index:,
  )
}

/// Goal 461 is of type 4, whose tracker reads a mask of the used units' checklist indexes
/// (`0x14007b2d0`): each forge sets its bit once.
pub fn a_goal_of_uses_counts_each_unit_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _) =
    news_of.run(kel_voreth_with_goal_units(), [
      #(2000, Dead(all_but_trogun())),
    ])
  let forge = fn(state, at_ms, index) {
    let #(state, news) =
      news_of.run(state, [#(at_ms, use_of_index(33_302, index))])
    #(
      state,
      news_of.told_of(news, number: 1, id: 461)
        |> list.map(fn(one) {
          #(one.status, one.count, one.counted, one.needed)
        }),
    )
  }
  let #(state, told) = forge(state, 3000, 0)
  assert told == [#(Active, 1, 1, 6)]
  let #(state, told) = forge(state, 3100, 0)
  assert told == [] as "a forge used twice counts once"
  let #(state, told) = forge(state, 3200, 1)
  assert told == [#(Active, 3, 2, 6)]
  let #(state, told) = forge(state, 3300, 2)
  assert told == [#(Active, 7, 3, 6)]
  let #(state, told) = forge(state, 3400, 3)
  assert told == [#(Active, 15, 4, 6)]
  let #(state, told) = forge(state, 3500, 4)
  assert told == [#(Active, 31, 5, 6)]
  let #(_, told) = forge(state, 3600, 5)
  assert told == [#(Succeeded, 63, 6, 6)]
}

/// As a community tester of the original game reports it, 450 and 456 open once Grond is dead
/// (444) and 451 and 461 once Drokk is (446). A Slave killed before its goal opens counts when
/// it opens; a supply used before counts nothing and can be used again.
pub fn the_forges_and_the_data_storage_wait_for_their_boss_test() -> Nil {
  use <- owned_test.run(10_000)
  let opened = fn(news) {
    list.filter(statuses(news), fn(one) {
      list.contains([450, 451, 456, 461], one.0)
    })
  }
  let #(state, news) =
    news_of.run(kel_voreth_with_goal_units(), [
      #(2000, use_of_index(33_334, 3)),
      #(2100, Dead([goal_unit(32_621)])),
    ])
  assert opened(news) == []
  let #(state, news) =
    news_of.run(state, [
      #(3000, Dead([goal_unit(32_621), osun(), osun(), osun(), grond()])),
    ])
  assert opened(news) == [#(450, Active), #(456, Active)]
  assert news_of.told_of(news, number: 1, id: 450)
    |> list.map(fn(one) { one.count })
    == [1]
    as "the Slave killed before Grond counts"
  let #(state, news) =
    news_of.run(state, [
      #(4000, Dead([goal_unit(32_621), ..all_but_trogun()])),
    ])
  assert opened(news) == [#(451, Active), #(461, Active)]
  assert news_of.told_of(news, number: 1, id: 451)
    |> list.map(fn(one) { one.counted })
    == [0]
    as "the supply used before Drokk's death counts nothing"
  let #(_, news) = news_of.run(state, [#(5000, use_of_index(33_334, 3))])
  assert news_of.told_of(news, number: 1, id: 451)
    |> list.map(fn(one) { one.counted })
    == [1]
}

/// Goal 338 opens when Thunderfoot's step (322) has succeeded, this project's guess that the
/// Molten Cavern's door opens then. A lava node broken before counts when it opens.
pub fn the_lava_cores_goal_opens_after_thunderfoot_test() -> Nil {
  use <- owned_test.run(10_000)
  let thunderfoot = boss(24_475)
  let lava = boss(24_680)
  let state =
    begun(
      1263,
      [thunderfoot, boss(24_486), boss(24_489)]
        |> list.append(list.repeat(lava, 21)),
    )
  let #(state, news) = news_of.run(state, [#(2000, Dead([lava]))])
  assert news_of.told_of(news, number: 1, id: 338) == []
  let #(_, news) = news_of.run(state, [#(3000, Dead([lava, thunderfoot]))])
  assert news_of.told_of(news, number: 1, id: 338)
    |> list.map(fn(one) { #(one.status, one.count, one.needed) })
    == [#(Active, 1, 10)]
}

/// Goals 504, 629 and 639 count a set of creatures the server matches no unit against, so each
/// names its creature (another server's).
pub fn a_named_creature_finishes_its_goal_test() -> Nil {
  use <- owned_test.run(30_000)
  // The goal and the Creature2 whose death finishes it.
  use #(goal, creature) <- list.each([
    #(504, 29_254),
    #(629, 28_774),
    #(639, 29_198),
  ])
  let state =
    begun(
      1271,
      list.map(
        [28_600, 28_721, 28_727, 28_733, 28_735, 29_254, 28_774, 29_198],
        boss,
      ),
    )
  let #(_, news) = news_of.run(state, [#(2000, Dead([boss(creature)]))])
  assert news_of.told_of(news, number: 1, id: goal)
    |> list.map(fn(one) { #(one.status, one.count, one.needed) })
    == [#(Succeeded, 1, 1)]
}

/// Where Kel Voreth's goal 846 opens: within 20 of this ground place (another server's,
/// bezgelor's, circle).
const pit_x = 457.15

const pit_z = 815.21

/// WorldLocation2 32477 of the Sanctuary (World 1271), where goal 1504 opens: within 125 of
/// its ground place, the row's position0 and position2. The walls of Skash's arena stand 69, 93
/// and 123 from it (props 2695989, 2695987 and 2696034).
const prisoner_x = 3583.98

const prisoner_z = -3458.69

/// Player `number` moves to the ground place of Kel Voreth.
fn reaches(number: Int, x: Float, z: Float) -> Input {
  Moved(
    player: map_support.address(number),
    place: place_support.at(world_id: 1336, world_zone_id: 1660, x:, y: 0.0, z:),
  )
}

/// Each time the news told player 1 of the goal: its status, its count and what it needs.
fn goal_told(
  news: List(#(UnitAddress, News)),
  id: Int,
) -> List(#(public_event_objective_status.PublicEventObjectiveStatus, Int, Int)) {
  news_of.told_of(news, number: 1, id:)
  |> list.map(fn(one) { #(one.status, one.count, one.needed) })
}

/// The goal as the join of player `number` holds it, `Error` when the join holds none of it.
fn joined(
  news: List(#(UnitAddress, News)),
  number: Int,
  id: Int,
) -> Result(
  #(public_event_objective_status.PublicEventObjectiveStatus, Int, Int),
  Nil,
) {
  let assert Ok(snapshot) =
    list.find_map(told(news, number), fn(one) {
      case one {
        Joined(snapshot:) -> Ok(snapshot)
        _ -> Error(Nil)
      }
    })
    as "the player was told the event it joined"
  list.find(snapshot.objectives, fn(one) { one.id.value == id })
  |> result.map(fn(one) { #(one.status, one.count, one.elapsed_ms) })
}

/// The first `count` of the Blood Pit's gladiators, as the dead of a copy.
fn gladiators(count: Int) -> List(target_group.Unit) {
  list.repeat(osun(), count)
}

/// Kel Voreth with the 20 units goal 846 can count, its bosses, and its first player ready
/// far from the goal's place.
fn pit() -> State {
  begun(1336, list.append(gladiators(20), [trogun(), grond(), drokk()]))
}

/// The 27 units of goal 843's TargetGroup 11121 that Stormtalon's Lair needs dead.
fn pell(count: Int) -> List(target_group.Unit) {
  list.repeat(boss(24_474), count)
}

/// Skullcano's goal 841 opens after Octog (323) and Kel Voreth's 846 at its place: each
/// counts only what dies since.
pub fn a_timed_goal_counts_only_deaths_since_it_opened_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, news) = news_of.run(pit(), [#(2000, Dead(gladiators(3)))])
  assert goal_told(news, 846) == []
  let #(state, news) = news_of.run(state, [#(3000, reaches(1, pit_x, pit_z))])
  assert goal_told(news, 846) == [#(Active, 0, 15)]
    as "the three dead before it opened count nothing"
  let #(state, news) = news_of.run(state, [#(4000, Dead(gladiators(4)))])
  assert goal_told(news, 846) == [#(Active, 1, 15)]
  let #(state, news) = news_of.run(state, [#(5000, Dead(gladiators(17)))])
  assert goal_told(news, 846) == [#(Active, 14, 15)]
  let #(_, news) = news_of.run(state, [#(6000, Dead(gladiators(18)))])
  assert goal_told(news, 846) == [#(Succeeded, 15, 15)]

  let mordechai = boss(24_489)
  let thunderfoot = boss(24_475)
  let octog = boss(24_486)
  let skullcano = begun(1263, [thunderfoot, octog, mordechai])
  let #(skullcano, news) =
    news_of.run(skullcano, [#(2000, Dead([mordechai, thunderfoot]))])
  assert goal_told(news, 841) == []
  let #(_, news) =
    news_of.run(skullcano, [#(3000, Dead([mordechai, thunderfoot, octog]))])
  assert goal_told(news, 841) == [#(Active, 0, 1)]
    as "Mordechai died before the time ran"
}

/// Stormtalon's Lair with its three bosses and the 27 Pell goal 843 counts, its first
/// player ready.
fn lair() -> State {
  begun(382, list.append(pell(27), list.map([17_160, 17_166, 17_163], boss)))
}

/// Goal 843 opens with the Lair's event and has its row's failureTimeMs, 900,000 ms.
pub fn a_timed_goal_fails_at_its_time_and_stays_failed_test() -> Nil {
  use <- owned_test.run(30_000)
  let deadline = start + 900_000
  let state = lair()
  assert events.next_deadline(state) == Some(deadline)
  let #(almost, _) = news_of.run(state, [#(2000, Dead(pell(26)))])
  let #(_, news) = news_of.run(almost, [#(deadline - 1, Dead(pell(27)))])
  assert goal_told(news, 843) == [#(Succeeded, 27, 27)]
    as "one millisecond before its time it can be won"
  let #(lost, news) = news_of.run(almost, [#(deadline, Due([]))])
  assert goal_told(news, 843) == [#(Failed, 26, 27)]
  assert points_told(news) == []
  assert events.next_deadline(lost) == Some(start + limit)
    as "only the event's own timer is left"
  let #(_, news) = news_of.run(lost, [#(deadline + 1, Dead(pell(27)))])
  assert goal_told(news, 843) == []
}

/// A wipe is, to the event's run, every player leaving for a Holocrypt and loading again.
/// That it neither stops nor restarts a running time is this project's guess.
pub fn a_wipe_does_not_stop_a_running_time_test() -> Nil {
  use <- owned_test.run(30_000)
  let deadline = start + 900_000
  let #(state, _) =
    news_of.run(lair(), [
      #(2000, loaded(2)),
      #(3000, Dead(pell(20))),
      #(start + 300_000, Removed(map_support.address(1), Camped)),
      #(start + 300_000, Removed(map_support.address(2), Camped)),
      #(start + 320_000, loaded(1)),
      #(start + 320_000, loaded(2)),
    ])
  assert events.next_deadline(state) == Some(deadline)
  let #(_, news) = news_of.run(state, [#(start + 500_000, Dead(pell(27)))])
  assert goal_told(news, 843) == [#(Succeeded, 27, 27)]
    as "the deaths before the wipe count"
  let #(_, news) = news_of.run(state, [#(deadline, Due([]))])
  assert goal_told(news, 843) == [#(Failed, 20, 27)]
    as "at the first time limit"
}

pub fn a_late_joiner_is_told_a_goals_time_and_its_loss_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, _) = news_of.run(pit(), [#(10_000, reaches(1, pit_x, pit_z))])
  let #(state, news) = news_of.run(state, [#(210_000, loaded(2))])
  assert joined(news, 2, 846) == Ok(#(Active, 0, 200_000))
  assert joined(news, 2, 976) == Error(Nil) as "not before Drokk is dead"
  let #(_, news) = news_of.run(state, [#(700_000, loaded(3))])
  let assert Ok(#(Failed, 0, _)) = joined(news, 3, 846)
  assert joined(news, 3, 976) == Error(Nil)
}

/// Goal 846 opens by a ground place of its own and 1504 by a WorldLocation2's. The circle
/// has no height. Kel Voreth's force field (prop 4709293 of World 1336) stands at (474.48,
/// 836.79), 27.7 from 846's place, so a player held by it is outside the circle.
pub fn a_goal_opens_when_a_player_reaches_its_place_test() -> Nil {
  use <- owned_test.run(30_000)
  let #(state, news) =
    news_of.run(pit(), [#(2000, reaches(1, pit_x +. 20.1, pit_z))])
  assert goal_told(news, 846) == []
  let #(state, news) =
    news_of.run(state, [#(3000, reaches(1, pit_x +. 19.9, pit_z))])
  assert goal_told(news, 846) == [#(Active, 0, 15)]
  let #(state, news) =
    news_of.run(state, [
      #(4000, reaches(1, 0.0, 0.0)),
      #(5000, reaches(1, pit_x, pit_z)),
    ])
  assert goal_told(news, 846) == []
  assert events.next_deadline(state) == Some(3000 + 600_000)
    as "the time runs from the first time it opened"

  let #(_, news) = news_of.run(pit(), [#(2000, reaches(1, 474.48, 836.79))])
  assert goal_told(news, 846) == [] as "at the shut field"
  let #(_, news) = news_of.run(pit(), [#(2000, reaches(1, 480.0, 844.0))])
  assert goal_told(news, 846) == [] as "beyond it"

  let inside =
    place_support.at(
      world_id: 1336,
      world_zone_id: 1660,
      x: pit_x,
      y: 0.0,
      z: pit_z,
    )
  let #(_, news) =
    news_of.run(pit(), [
      #(2000, Loaded(map_support.address(2), inside, Exile, news_of.who(2))),
    ])
  assert goal_told(news, 846) == [#(Active, 0, 15)]
    as "a player who loads in the circle opens it"
  assert list.map(news_of.told_of(news, number: 2, id: 846), fn(one) {
      one.status
    })
    == [Active]
    as "and is told it too"

  let stands = fn(x, z) {
    Moved(
      map_support.address(1),
      place_support.at(world_id: 1271, world_zone_id: 2180, x:, y: 0.0, z:),
    )
  }
  let #(state, news) =
    news_of.run(sanctuary(), [
      #(2000, stands(prisoner_x -. 125.1, prisoner_z)),
    ])
  assert goal_told(news, 1504) == []
  let #(_, news) =
    news_of.run(state, [#(3000, stands(prisoner_x -. 124.9, prisoner_z))])
  assert goal_told(news, 1504) == [#(Active, 0, 1)]
  // A floor of the arena behind Skash, who stands at (3607.26, -3484.01).
  let #(state, news) = news_of.run(state, [#(3000, stands(3630.0, -3563.0))])
  assert goal_told(news, 1504) == [#(Active, 0, 1)]
    as "a player at Skash's far side has opened the goal"
  let #(_, news) = news_of.run(state, [#(60_000, Dead([boss(28_727)]))])
  assert goal_told(news, 1504) == [#(Succeeded, 1, 1)]
    as "so his death there wins it"
}

pub fn a_boss_beaten_with_nobody_hit_wins_the_challenge_test() -> Nil {
  use <- owned_test.run(30_000)
  // The world, the deaths before the boss's, the boss's own death with them, the goal, its
  // watched spell and its row's medalPointValue.
  use #(world, before, after, goal, spell, points) <- list.each([
    #(382, [17_160, 17_166], [17_160, 17_166, 17_163], 2382, 39_596, 400),
    #(1271, [28_600], [28_600, 28_721], 2385, 43_316, 300),
    #(1263, [], [24_475], 942, 36_437, 300),
  ])
  let stored = case world {
    382 -> [17_160, 17_166, 17_163]
    1271 -> [28_600, 28_721, 28_727, 28_733, 28_735]
    _ -> [24_475, 24_486, 24_489]
  }
  let state = begun(world, list.map(stored, boss))
  let #(state, _) = news_of.run(state, [#(2000, Dead(list.map(before, boss)))])
  let #(_, news) = news_of.run(state, [#(2500, loaded(2))])
  let assert Ok(#(Active, 0, _)) = joined(news, 2, goal)
    as "it is open while the boss stands"
  let #(_, news) = news_of.run(state, [#(3000, Dead(list.map(after, boss)))])
  assert goal_told(news, goal) == [#(Succeeded, 1, 1)]
  let #(hit, _) = news_of.run(state, [#(2600, Hit(Spell4Id(spell), 0))])
  let #(_, lost) = news_of.run(hit, [#(3000, Dead(list.map(after, boss)))])
  let assert Ok(won_total) = list.last(points_told(news))
  let assert Ok(lost_total) = list.last(points_told(lost))
  assert won_total - lost_total == points
}

/// The spells the challenges watch, by their client names: "Lightning Strike" (Spell4
/// 39596), "Plague Splatter" (43316) and "Seismic Tremor" (36437). Plague Splatter is a field
/// that pulses, and only its first pulse counts, as goal 2385's text says.
pub fn a_hit_of_the_named_spell_fails_the_challenge_and_another_spell_does_not_test() -> Nil {
  use <- owned_test.run(30_000)
  // The world, the deaths that open the goal, the boss's death with them, the goal, its
  // spell and another spell of the same boss.
  use #(world, before, after, goal, spell, other) <- list.each([
    #(382, [17_160, 17_166], [17_160, 17_166, 17_163], 2382, 39_596, 39_579),
    #(1271, [28_600], [28_600, 28_721], 2385, 43_316, 34_235),
    #(1263, [], [24_475], 942, 36_437, 5649),
  ])
  let stored = case world {
    382 -> [17_160, 17_166, 17_163]
    1271 -> [28_600, 28_721, 28_727, 28_733, 28_735]
    _ -> [24_475, 24_486, 24_489]
  }
  let state = begun(world, list.map(stored, boss))
  assert events.watches(state:, spell4_id: Spell4Id(spell))
  assert !events.watches(state:, spell4_id: Spell4Id(other))
  let dead = fn(ids) { Dead(list.map(ids, boss)) }
  let #(open, _) = news_of.run(state, [#(2000, dead(before))])
  let #(open, news) = news_of.run(open, [#(2100, Hit(Spell4Id(other), 0))])
  assert goal_told(news, goal) == []
  let #(lost, news) = news_of.run(open, [#(2200, Hit(Spell4Id(spell), 0))])
  assert goal_told(news, goal) == [#(Failed, 0, 1)]
  let #(_, news) = news_of.run(lost, [#(3000, dead(after))])
  assert goal_told(news, goal) == []
    as "the boss's death does not bring it back"
  // A hit counts from the run's start, so one before the goal opens fails it at its
  // opening. Goal 942 is open from the start, its boss being the first step.
  let #(early, at_the_hit) =
    news_of.run(state, [#(1500, Hit(Spell4Id(spell), 0))])
  let #(_, news) = news_of.run(early, [#(2000, dead(after))])
  assert list.map(goal_told(list.append(at_the_hit, news), goal), fn(one) {
      one.0
    })
    == [Failed]
  // A later pulse of the field.
  let #(_, news) = news_of.run(open, [#(2200, Hit(Spell4Id(spell), 1))])
  assert goal_told(news, goal)
    == case spell {
      43_316 -> []
      _ -> [#(Failed, 0, 1)]
    }
}

/// Goal 976 has no opening the client shows: it is judged when Drokk (446) dies, on every
/// "Homing Barrage" (Spell4 39342) of the run.
pub fn the_sky_is_falling_is_judged_when_drokk_dies_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, news) = news_of.run(started(), [#(2000, Dead([osun()]))])
  assert goal_told(news, 976) == []
  let #(hit, news) = news_of.run(started(), [#(2000, Hit(Spell4Id(39_342), 0))])
  assert goal_told(news, 976) == []
  let #(_, news) = news_of.run(hit, [#(3000, Dead(all_but_trogun()))])
  assert goal_told(news, 976) == [#(Failed, 0, 1)]
  let #(_, news) = news_of.run(started(), [#(3000, Dead(all_but_trogun()))])
  assert goal_told(news, 976) == [#(Succeeded, 1, 1)]
}

/// Kel Voreth under any order of kills, hits, walks into goal 846's place and waits.
pub fn a_challenge_once_judged_stays_so_and_delays_no_step_test() -> Nil {
  use <- owned_test.run(60_000)
  let fresh = pit()
  use actions <- qcheck.given(qcheck.generic_list(
    qcheck.bounded_int(from: 0, to: 8),
    qcheck.bounded_int(from: 0, to: 24),
  ))
  let #(_, seen) =
    list.fold(actions, #(fresh, Seen(..seen(), at_ms: 2000)), fn(taken, action) {
      let #(state, seen) = taken
      let seen = acted(seen, action)
      let #(state, news) =
        news_of.run(state, [#(seen.at_ms, input(seen, action))])
      #(state, noted(seen, news))
    })
  // Every goal's status, from the first it was told: once judged it never changes.
  list.each([846, 976, 445, 444, 446, 449], fn(goal) {
    let statuses =
      list.filter_map(seen.told, fn(one) {
        case one.0 == goal {
          True -> Ok(one.1)
          False -> Error(Nil)
        }
      })
    let from_judged = list.drop_while(statuses, fn(status) { status == Active })
    assert list.length(list.unique(from_judged)) <= 1
  })
  // The steps stand as the dead alone say: each waits for the one before it.
  let blood_pit = seen.gladiators >= 3
  let grond_done = blood_pit && seen.grond
  let drokk_done = grond_done && seen.drokk
  let succeeded = fn(goal) { list.contains(seen.told, #(goal, Succeeded)) }
  assert succeeded(445) == blood_pit
  assert succeeded(444) == grond_done
  assert succeeded(446) == drokk_done
  assert succeeded(449) == { drokk_done && seen.trogun }
  // The Sky Is Falling is lost to a hit before Drokk's step and won by none.
  assert list.contains(seen.told, #(976, Failed))
    == { drokk_done && seen.hit_in_time }
  assert succeeded(976) == { drokk_done && !seen.hit_in_time }
}

/// What the property has done and been told.
type Seen {
  Seen(
    at_ms: Int,
    gladiators: Int,
    grond: Bool,
    drokk: Bool,
    trogun: Bool,
    /// A "Homing Barrage" landed while Drokk's step was not done.
    hit_in_time: Bool,
    told: List(#(Int, public_event_objective_status.PublicEventObjectiveStatus)),
  )
}

fn seen() -> Seen {
  Seen(
    at_ms: 0,
    gladiators: 0,
    grond: False,
    drokk: False,
    trogun: False,
    hit_in_time: False,
    told: [],
  )
}

/// 0 to 3 kill a unit, 4 and 5 hit, 6 waits 250 s, 7 and 8 walk.
fn acted(seen: Seen, action: Int) -> Seen {
  let done = seen.gladiators >= 3 && seen.grond && seen.drokk
  let seen = case action {
    6 -> Seen(..seen, at_ms: seen.at_ms + 250_000)
    _ -> Seen(..seen, at_ms: seen.at_ms + 1000)
  }
  case action {
    0 -> Seen(..seen, gladiators: int.min(seen.gladiators + 1, 20))
    1 -> Seen(..seen, grond: True)
    2 -> Seen(..seen, drokk: True)
    3 -> Seen(..seen, trogun: True)
    4 -> Seen(..seen, hit_in_time: seen.hit_in_time || !done)
    _ -> seen
  }
}

fn input(seen: Seen, action: Int) -> Input {
  case action {
    4 -> Hit(Spell4Id(39_342), 0)
    5 -> Hit(Spell4Id(39_183), 0)
    6 -> Due([])
    7 -> reaches(1, pit_x, pit_z)
    8 -> reaches(1, 0.0, 0.0)
    _ ->
      Dead(
        list.flatten([
          gladiators(seen.gladiators),
          case seen.grond {
            True -> [grond()]
            False -> []
          },
          case seen.drokk {
            True -> [drokk()]
            False -> []
          },
          case seen.trogun {
            True -> [trogun()]
            False -> []
          },
        ]),
      )
  }
}

fn noted(seen: Seen, news: List(#(UnitAddress, News))) -> Seen {
  let told =
    news_of.goals_told(news, number: 1, without: 0)
    |> list.map(fn(one) { #(one.id, one.status) })
  Seen(..seen, told: list.append(seen.told, told))
}
