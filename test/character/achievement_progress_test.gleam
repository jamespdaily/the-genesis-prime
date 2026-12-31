//// What a turn-in, a won event, a challenge, an emote, a bought decor, a first guild, group or
//// friend, a path mission and an open taxi node earn (`achievement_earn`, `character_rule`).
//// Expected values come from these places.
//// - Each row is a copy of the client's row of the id the test names, with its type, objectId,
////   objectIdAlt, value and prerequisite: `Achievement.type133.objectId` (contracts),
////   `.type130.objectId` (a contract's level), `.type131.objectId` (PvE or PvP),
////   `.type57.objectId` (an event and a medal), `.type106.objectId` (a guild, not a circle),
////   `.type62.path`, `.type63.objectId` (a mission type), `.type101.slots`, `.plain_counts`
////   (72, 107, 108 and 113), `.type72.repeats` and `AchievementChecklist.type104.objectIdAlt`.
//// - `opcode.0x37e.target`: has-target is 1 only for an emote aimed at another player or a
////   creature.
//// - `IsTaxiNodeOpen` (0x1404ad9b0): a node of these opens at its autoUnlockLevel, or once
////   unlocked. TaxiNode 80 opens at level 3, 7 at level 11 and 106 at level 39.
//// - That a challenge counts each time it completes, and that any win meets an event row of
////   objectIdAlt 0 or 1, are marked guesses of this server.

import character/event_pay_support
import character/quest/dorian_support
import character/world_entry_support
import genesis_prime/character/account_currency
import genesis_prime/character/achievement_earn
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/friendship/friendship
import genesis_prime/character/group/group
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/character/path_mission
import genesis_prime/character/path_reward
import genesis_prime/data/message/decor_entry.{type DecorEntry}
import genesis_prime/data/message/emote_request.{EmoteRequest}
import genesis_prime/data/message/group_remove_reason
import genesis_prime/data/message/housing_decor_asked
import genesis_prime/data/message/housing_decor_item_use.{HousingDecorItemUse}
import genesis_prime/data/message/housing_decor_update.{HousingDecorUpdate}
import genesis_prime/data/table/id
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_reward as path_reward_table
import genesis_prime/data/table/xp_per_level
import genesis_prime/data/world/event_medal.{Gold, Speed}
import genesis_prime/platform/address/map_id
import genesis_prime/platform/groups/finder_rule
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/store/store
import genesis_prime/platform/who_table.{LookedUp}
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/achievement_support.{type Listed, Listed}
import support/character_info_support
import support/character_rule_driver_support.{Player} as driver
import support/connection_rule_support
import support/decor_entry_support
import support/decor_rule_support
import support/facts_support
import support/fixture_tables
import support/friend_invite_support
import support/friendship_support
import support/groups_rule_support as groups
import support/guilds_rule_support
import support/item_builder
import support/path_change_support
import support/path_unlock_support
import support/planted_table.{Integer}
import support/player_state_support
import support/quest_walker_support
import support/who_support
import tools/owned_test

/// The Prerequisite of the Soldier path and of the Settler path (type 52).
const soldier_prerequisite = 2965

const settler_prerequisite = 2968

/// The Exile's prerequisite on row 4714.
const exile_prerequisite = 19

fn contract_rows() -> List(Listed) {
  [
    achievement_support.object_listing(
      id: 6063,
      type_id: 133,
      object: 13,
      value: 1,
    ),
    achievement_support.object_listing(
      id: 6073,
      type_id: 130,
      object: 1,
      value: 150,
    ),
    achievement_support.object_listing(
      id: 6074,
      type_id: 131,
      object: 2,
      value: 75,
    ),
    achievement_support.object_listing(
      id: 6075,
      type_id: 131,
      object: 1,
      value: 75,
    ),
  ]
}

/// A type 57 row of this event and medal.
fn event_row(id id: Int, event event: Int, medal medal: Int) -> Listed {
  Listed(
    ..achievement_support.object_listing(
      id:,
      type_id: 57,
      object: event,
      value: 1,
    ),
    object_id_alt: medal,
  )
}

/// A row of one of the types that name nothing (72, 107, 108 and 113), or of the guild type 106.
fn plain_row(
  id id: Int,
  type_id type_id: Int,
  object object: Int,
  value value: Int,
) -> Listed {
  achievement_support.object_listing(id:, type_id:, object:, value:)
}

/// The entries of the achievements `of` that the outs ask the store to save.
fn saves(
  outs outs: List(Out),
  of of: List(Int),
) -> List(List(store.HeldAchievement)) {
  driver.achievement_changes(outs:)
  |> list.filter_map(fn(changes) {
    case entries_of(achievements: changes, of:) {
      [] -> Error(Nil)
      found -> Ok(found)
    }
  })
}

/// The entries of the achievements `of` among these.
fn entries_of(
  achievements achievements: List(store.HeldAchievement),
  of of: List(Int),
) -> List(store.HeldAchievement) {
  list.filter(achievements, fn(entry) {
    list.contains(of, entry.achievement_id)
  })
}

/// What the end of the input after `messages` saves of the achievements `of`, and the state the
/// store's answer leaves.
fn then_saves(
  state state: State,
  rules rules: Rules,
  messages messages: List(character_message.Message),
  of of: List(Int),
) -> #(State, List(List(store.HeldAchievement))) {
  let #(state, _) = driver.steps(state:, rules:, messages:)
  let #(asking, outs) = achievement_support.end_of_input_taken(state:, rules:)
  let asked = driver.achievement_changes(outs:) != []
  let state = case asked {
    True -> achievement_support.saved(state: asking, rules:).0
    False -> asking
  }
  #(state, saves(outs:, of:))
}

/// The subject of the event won with no medal.
fn won(public_event_id: Int) -> achievement_earn.Subject {
  achievement_earn.EventWon(public_event_id:, medal: event_medal.NoMedal)
}

pub fn an_event_counts_toward_the_rows_that_name_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let listed =
    list.append(contract_rows(), [
      plain_row(id: 4390, type_id: 72, object: 0, value: 100),
      event_row(id: 4199, event: 254, medal: 1),
      // A medal row, and a dungeon row (event 145 is of publicEventTypeEnum 1) of a bronze
      // medal: a win with no medal meets neither.
      event_row(id: 4200, event: 254, medal: 2),
      event_row(id: 4201, event: 145, medal: 1),
      plain_row(id: 4999, type_id: 113, object: 0, value: 1),
      plain_row(id: 4883, type_id: 106, object: 1, value: 1),
      plain_row(id: 4884, type_id: 106, object: 2, value: 1),
      plain_row(id: 4885, type_id: 107, object: 0, value: 1),
      plain_row(id: 4886, type_id: 108, object: 0, value: 1),
      achievement_support.emote_listing(id: 5321, emote: 29, creatures: [
        73_464,
        37_927,
      ]),
    ])
  use tables <- achievement_support.with_listed(listed:)
  let ids = list.map(listed, fn(row) { row.id })
  let changed = fn(subject) {
    achievement_support.earn_by(
      tables:,
      held: [],
      subjects: [subject],
      asker: achievement_support.exile(level: 10),
    ).changes
    |> list.filter(fn(change) { list.contains(ids, change.achievement_id) })
    |> list.map(fn(change) { change.achievement_id })
  }
  list.each(
    [
      #(
        "a level 1 PvE contract",
        achievement_earn.ContractCompleted(quality: 1, contract_type: 2),
        [6063, 6073, 6074],
      ),
      #(
        "a level 2 PvP contract",
        achievement_earn.ContractCompleted(quality: 2, contract_type: 1),
        [6063, 6075],
      ),
      #("a challenge", achievement_earn.ChallengeCompleted, [4390]),
      #("an event won", won(254), [4199]),
      #("a dungeon", won(145), []),
      #("an event no row names", won(262), []),
      #("a bought decor", achievement_earn.DecorBought, [4999]),
      #("a guild", achievement_earn.GuildJoined(1), [4883]),
      #("a group", achievement_earn.GroupJoined, [4885]),
      #("a friend", achievement_earn.FriendAdded, [4886]),
      #(
        "the emote at the creature",
        achievement_earn.EmotedAt(emote_id: 29, creature_id: 73_464),
        [5321],
      ),
      #(
        "another emote",
        achievement_earn.EmotedAt(emote_id: 23, creature_id: 73_464),
        [],
      ),
      #(
        "another creature",
        achievement_earn.EmotedAt(emote_id: 29, creature_id: 73_492),
        [],
      ),
    ],
    fn(row) {
      let #(what, subject, expected) = row
      assert changed(subject) == expected as what
    },
  )
}

/// The Soldier path mission 1790 (kill creature 32807 once) and 1792 (kill group 3880, which
/// holds 32807, 9 times), of episode 253.
const soldier_kill = 1790

const soldier_group_kill = 1792

/// The ids of the added copies of 1790 (type 4) and of 1792 (type 7), of an episode the player
/// does not hold, so no kill advances them.
const copies_of_type_4 = [
  90_001, 90_002, 90_003, 90_004, 90_005, 90_006, 90_007, 90_008,
]

const copies_of_type_7 = [
  90_101, 90_102, 90_103, 90_104, 90_105, 90_106, 90_107, 90_108, 90_109, 90_110,
  90_111, 90_112, 90_113, 90_114, 90_115,
]

fn with_path_rows(
  listed listed: List(Listed),
  body body: fn(table_store.Tables) -> Nil,
) -> Nil {
  let rows =
    list.fold(
      list.append(
        list.map(copies_of_type_4, fn(id) { #(id, soldier_kill) }),
        list.map(copies_of_type_7, fn(id) { #(id, soldier_group_kill) }),
      ),
      achievement_support.listed_rows(rows: fixture_tables.rows(), listed:),
      fn(rows, copy) {
        let assert Ok(rows) =
          fixture_tables.add(
            rows:,
            table: "PathMission",
            copy_of: copy.1,
            id: copy.0,
            with: [#("pathEpisodeId", Integer(8))],
          )
          as "the copied mission is added"
        rows
      },
    )
  fixture_tables.on_rows(rows:, reaching: [], body:)
}

pub fn a_path_total_counts_each_mission_once_and_only_for_its_path_test() -> Nil {
  use <- owned_test.run(60_000)
  let soldier_total =
    Listed(
      ..achievement_support.object_listing(
        id: 4618,
        type_id: 62,
        object: 0,
        value: 25,
      ),
      prerequisite_id: soldier_prerequisite,
    )
  let settler_total =
    Listed(
      ..achievement_support.object_listing(
        id: 4619,
        type_id: 62,
        object: 0,
        value: 25,
      ),
      prerequisite_id: settler_prerequisite,
    )
  let assassinations =
    achievement_support.object_listing(
      id: 4388,
      type_id: 63,
      object: 4,
      value: 10,
    )
  use tables <- with_path_rows(listed: [
    soldier_total,
    settler_total,
    assassinations,
  ])
  let #(player, rules) =
    driver.a_player_of_faction(tables:, faction: 166, level: 3, quests: [])
  // 23 completed Soldier missions, 8 of type 4 and 15 of type 7, three Scientist missions, and
  // 1792 two kills short of done. The saves of the last three totals were lost: the entry holds 20.
  let done =
    list.map(
      list.flatten([copies_of_type_4, copies_of_type_7, [322, 829, 876]]),
      fn(id) {
        achievement_support.mission_row(mission: id, completed: True, word: 1)
      },
    )
  let state =
    State(
      ..player.character,
      loaded: store.Character(..player.character.loaded, path: 0),
      achievements: [achievement_support.ticked(id: 4618, word_a: 20)],
      path_book: path_mission.Book(
        rows: [
          achievement_support.mission_row(
            mission: soldier_group_kill,
            completed: False,
            word: 7,
          ),
          ..done
        ],
        held: set.from_list([253]),
        current: None,
        owed: [],
      ),
      // Every reward is paid: a claim would go to the store before the saves this test answers.
      path_rewards: path_reward.starting(
        paid: list.map(path_reward_table.all(tables), fn(row) { row.id }),
      ),
    )
  let of = [4618, 4619, 4388]
  // A kill of 32807 completes 1790 and counts the ninth of 1792: the kill owes a save of the
  // missions, whose answer is where the total is read.
  let killed = fn(state) {
    let #(state, _) =
      driver.steps(state:, rules:, messages: [
        driver.a_kill_of(creature: 32_807, from: player.unit.address),
      ])
    let #(asking, _) =
      achievement_support.end_of_input_taken(
        state: State(..state, achievements_owed: []),
        rules:,
      )
    then_saves(
      state: asking,
      rules:,
      messages: [
        character_message.Answered(
          outcome: character_ask.Answered(store.ForPathMissions(
            store.PathMissionsSaved,
          )),
        ),
      ],
      of:,
    )
  }
  let #(state, first) = killed(state)
  assert first
    == [
      [
        achievement_support.held(id: 4388, word_a: 9, completed: 0),
        achievement_support.held(id: 4618, word_a: 24, completed: 0),
      ],
    ]
    as "4618 takes the 24 completed Soldier missions, not the 3 of the Scientist, and 4388 the 9 of type 4; 4619 is the Settler's"
  // The next kill counts nothing more of 1790, which is done, and is the ninth of 1792.
  let #(state, again) = killed(state)
  assert again
    == [
      [
        achievement_support.held(
          id: 4618,
          word_a: 25,
          completed: world_entry_support.filetime,
        ),
      ],
    ]
    as "the second kill completes 1792, the 25th, of another kind: 4388 stays at 9"
  let #(_, third) = killed(state)
  assert third == [] as "a mission done already is counted no second time"
  // An Explorer whose Soldier missions were never counted changes to the Soldier's path.
  let explorer =
    State(
      ..state,
      loaded: store.Character(..state.loaded, path: 3),
      unlocked_paths: 15,
      achievements: [],
      achievements_owed: [],
    )
  let #(changing, _) =
    path_change_support.requested(
      state: explorer,
      rules:,
      now: world_entry_support.now(),
      seq: 1,
      path: 0,
      pays: False,
      in_combat: False,
      place: path_change_support.zone_of_episodes(),
    )
  assert changing.asking != None as "the change asks the store"
  let #(_, changed) =
    then_saves(
      state: changing,
      rules:,
      messages: [
        character_message.Answered(
          outcome: character_ask.Answered(store.ForItems(store.ItemsSaved)),
        ),
      ],
      of:,
    )
  assert changed
    == [
      [
        achievement_support.held(id: 4388, word_a: 9, completed: 0),
        achievement_support.held(
          id: 4618,
          word_a: 25,
          completed: world_entry_support.filetime,
        ),
      ],
    ]
    as "a change of path counts the missions the new path has completed"
}

/// The achievement entries the ask of the store saves with the turn-in.
fn turn_in_entries(
  outs outs: List(Out),
  of of: List(Int),
) -> List(store.HeldAchievement) {
  let assert [
    character_out.Ask(
      request: store.Items(store.TurnInQuest(achievements:, ..)),
      ..,
    ),
  ] = outs
    as "the turn-in asks the store once"
  entries_of(achievements:, of:)
}

/// What is saved of the achievements `of` once the store saves the turn-in the outs ask.
fn turned_in(
  asking asking: State,
  outs outs: List(Out),
  rules rules: Rules,
  of of: List(Int),
) -> List(List(store.HeldAchievement)) {
  let assert [
    character_out.Ask(kind: character_ask.TurningIn(turn_in:, ..), ..),
  ] = outs
    as "the turn-in asks the store once"
  then_saves(
    state: asking,
    rules:,
    messages: [dorian_support.saved(turn_in:)],
    of:,
  ).1
}

pub fn a_contract_turn_in_saves_its_achievements_with_the_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: contract_rows())
  let of = list.map(contract_rows(), fn(row) { row.id })
  let #(entered, rules, facts) =
    dorian_support.at_the_dispenser(tables:, contracts: [9884], tracks: [])
  let #(asking, outs) =
    dorian_support.turn_in_of_asked(entered:, rules:, facts:, quest_id: 9884)
  assert turn_in_entries(outs:, of:)
    == [
      achievement_support.met(id: 6063),
      achievement_support.ticked(id: 6073, word_a: 1),
      achievement_support.ticked(id: 6075, word_a: 1),
    ]
    as "a PvP contract of level 1 counts toward the contracts, level 1 and PvP, in the turn-in's own save"
  let #(refused, _) =
    dorian_support.after(
      state: asking,
      rules:,
      message: dorian_support.answered_with(answer: store.ItemsNotSaved),
    )
  assert refused.achievements == [] && refused.achievements_owed == []
    as "a turn-in the store did not save earns nothing"
  let #(player, rules, facts) = dorian_support.a_player_at_dorian(tables:)
  let #(_, outs) = dorian_support.turn_in_asked(entered: player, rules:, facts:)
  assert turn_in_entries(outs:, of:) == []
    as "quest 10520 is no contract, so it counts toward none"
}

fn group_joined(state state: State) -> List(character_message.Message) {
  let me = identity_of(state)
  [
    group_entered(me),
    character_message.GroupDelivered(groups_rule.Addressed(
      to: me,
      delivery: groups_rule.Joined(roster: groups.roster_of_group_3()),
    )),
  ]
}

/// What the groups service sends the player of `state` while it and the players `others` queue
/// for the Ruins of Kel Voreth, wait out the short wait and all accept.
fn matched_by_the_finder(
  state state: State,
  others others: List(Int),
) -> List(character_message.Message) {
  let me = identity_of(state)
  let cards = [
    #(1, groups_rule.Card(..groups.card(1), identity: me)),
    ..list.map(others, fn(number) { #(number, groups.card(number)) })
  ]
  let told = fn(sent, command) {
    list.fold(cards, sent, fn(sent, player) {
      let #(connection, card) = player
      let #(service, steps) = sent
      let #(service, done) =
        groups.told(state: service, connection:, command: command(card))
      #(service, list.append(steps, [done]))
    })
  }
  let #(service, queued) =
    #(groups.empty(), [])
    |> told(groups.here)
    |> told(fn(card) {
      groups_rule.Finds(
        card:,
        ask: finder_rule.Queue(maps: [11], roles: 4, random: False),
      )
    })
  let assert [#(timer, _), ..] =
    list.flat_map(queued, connection_rule_support.service_timers_started)
    as "the first to queue starts the short wait"
  let #(service, found) = groups.fired(state: service, timer:)
  let #(_, steps) =
    told(#(service, list.append(queued, [found])), fn(card) {
      groups_rule.Finds(card:, ask: finder_rule.Answer(accept: True))
    })
  let delivered = list.flat_map(steps, groups.reaching(done: _, connection: 1))
  assert list.any(delivered, fn(sent) {
    case sent.1 {
      groups_rule.Finder(finder_rule.MatchStarted(..)) -> True
      _ -> False
    }
  })
    as "the match starts"
  [
    group_entered(me),
    ..list.map(delivered, fn(sent) {
      character_message.GroupDelivered(groups_rule.Addressed(
        to: sent.0,
        delivery: sent.1,
      ))
    })
  ]
}

fn group_left(state state: State) -> character_message.Message {
  character_message.GroupDelivered(groups_rule.Addressed(
    to: identity_of(state),
    delivery: groups_rule.Left(
      group: groups_rule.GroupId(group.held_id(group: state.group)),
      reason: group_remove_reason.Left,
    ),
  ))
}

fn identity_of(state: State) -> groups_rule.Identity {
  groups_rule.Identity(
    realm_id: friendship_support.realm(),
    character_id: store.character_id_number(id: state.loaded.character_id),
  )
}

fn group_entered(me: groups_rule.Identity) -> character_message.Message {
  character_message.GroupEntered(
    own_realm: me.realm_id,
    map: map_id.MapId(world_id: 870, instance: 0),
  )
}

fn standing_told(
  state state: State,
  enter_number enter_number: Int,
) -> character_message.Message {
  standings_told(state:, enter_number:, guilds: [
    guilds_rule_support.standing(1, guild: 7, rank: 0, members: 2),
  ])
}

fn standings_told(
  state state: State,
  enter_number enter_number: Int,
  guilds guilds: List(store.GuildStanding),
) -> character_message.Message {
  character_message.GuildDelivered(guilds_rule.Addressed(
    to: state.character_id,
    delivery: guilds_rule.Standing(
      guilds: list.map(guilds, guilds_rule.Counted(guild: _, online_count: 1)),
      enter_number:,
    ),
  ))
}

fn friendships_answered(
  answer answer: store.FriendshipsAnswer,
) -> character_message.Message {
  character_message.Answered(
    outcome: character_ask.Answered(store.ForFriendships(answer)),
  )
}

pub fn a_first_guild_group_or_friend_is_counted_once_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    plain_row(id: 4883, type_id: 106, object: 1, value: 1),
    plain_row(id: 4884, type_id: 106, object: 2, value: 1),
    plain_row(id: 4885, type_id: 107, object: 0, value: 1),
    plain_row(id: 4886, type_id: 108, object: 0, value: 1),
  ])
  let of = [4883, 4884, 4885, 4886]
  let #(player, rules) = driver.a_player_in(tables:, level: 3, quests: [])
  let start = player.character
  // The group.
  let #(grouped, first) =
    then_saves(state: start, rules:, messages: group_joined(start), of:)
  assert first == [[achievement_support.met(id: 4885)]] as "a first group"
  let #(_, again) =
    then_saves(state: grouped, rules:, messages: group_joined(grouped), of:)
  assert again == [] as "the group told again counts no second time"
  let #(moved, _, _) =
    world_entry_support.rejoined(character: grouped, entered: player.unit)
  let #(_, after_move) = then_saves(state: moved, rules:, messages: [], of:)
  assert after_move == [] as "nor does a change of map"
  // The group finder: a match of two is a group, and one alone is in none.
  let #(matched, by_finder) =
    then_saves(
      state: start,
      rules:,
      messages: matched_by_the_finder(state: start, others: [2]),
      of:,
    )
  assert group.held_id(group: matched.group) != 0
    as "the finder's match is a group"
  assert by_finder == [[achievement_support.met(id: 4885)]]
    as "a first group the finder forms"
  let #(_, matched_again) =
    then_saves(
      state: matched,
      rules:,
      messages: [
        group_left(matched),
        ..matched_by_the_finder(state: matched, others: [2])
      ],
      of:,
    )
  assert matched_again == [] as "the finder's next group counts no second time"
  let #(alone, by_itself) =
    then_saves(
      state: start,
      rules:,
      messages: matched_by_the_finder(state: start, others: []),
      of:,
    )
  assert group.held_id(group: alone.group) == 0 && by_itself == []
    as "a match of one is no group"
  // The guild: found, joined or told at a login, the service sends the standing.
  let guild_entered = [
    character_message.GuildEntered(own_realm: friendship_support.realm()),
  ]
  let #(watching, _) =
    driver.steps(state: start, rules:, messages: guild_entered)
  let #(joined, guilded) =
    then_saves(
      state: watching,
      rules:,
      messages: [standing_told(watching, watching.guild.enter_number)],
      of:,
    )
  assert guilded == [[achievement_support.met(id: 4883)]]
    as "a guild the service tells"
  let #(_, told_again) =
    then_saves(
      state: joined,
      rules:,
      messages: [standing_told(joined, joined.guild.enter_number)],
      of:,
    )
  assert told_again == [] as "the standing told again counts no second time"
  // The circle (`Achievement.type106.objectId`: 1 is a guild, 2 a circle), each kind apart.
  let ring = fn(id) {
    guilds_rule_support.circle(1, guild: id, rank: 0, members: 2)
  }
  let in_these = fn(state: State, guilds) {
    then_saves(
      state:,
      rules:,
      messages: [
        standings_told(state:, enter_number: state.guild.enter_number, guilds:),
      ],
      of:,
    )
  }
  let #(circled, first_circle) = in_these(watching, [ring(100)])
  assert first_circle == [[achievement_support.met(id: 4884)]]
    as "a first circle"
  let oak = guilds_rule_support.standing(1, guild: 7, rank: 0, members: 2)
  let #(both, then_guild) = in_these(circled, [ring(100), oak])
  assert then_guild == [[achievement_support.met(id: 4883)]]
    as "a guild joined after a circle"
  let #(_, second) = in_these(both, [ring(100), oak, ring(101)])
  assert second == [] as "a second circle counts nothing"
  // The friend.
  let accepting =
    State(
      ..start,
      asking: Some(
        character_ask.Accepting(invite: friend_invite_support.held_invite(
          id: 3,
          sender: friend_invite_support.sender(number: 777, name: "Zed Sender"),
          watch: 1_000_000_006,
          invitee: 1234,
          note: "",
        )),
      ),
    )
  let #(_, friended) =
    then_saves(
      state: accepting,
      rules:,
      messages: [
        friendships_answered(store.FriendshipsAccepted(
          accepter: friendship_support.entry(
            id: 11,
            other: 777,
            number: 0,
            note: "",
          ),
          inviter: friendship_support.entry(
            id: 12,
            other: 1234,
            number: 0,
            note: "",
          ),
        )),
      ],
      of:,
    )
  assert friended == [[achievement_support.met(id: 4886)]] as "a first friend"
  list.each(friendship_support.marks(), fn(mark) {
    let listing =
      State(
        ..start,
        asking: Some(
          character_ask.Listing(change: friendship.Add(
            request: friendship_support.request("Yan", mark, ""),
            other: store.character_id(number: 42),
          )),
        ),
      )
    let #(_, marked) =
      then_saves(
        state: listing,
        rules:,
        messages: [
          friendships_answered(store.FriendshipSaved(friendship_id: 9)),
        ],
        of:,
      )
    assert marked == [] as "an ignore or a rival is no friend"
  })
  // One who held a friend before achievements counted it: only the play judges that, so what
  // happens to the friend, and its news, owes nothing.
  let holding =
    State(..start, friendships: [
      friendship_support.entry(id: 11, other: 42, number: 0, note: ""),
    ])
  let ignored =
    friendship_support.request("Yan", friendship_support.row_of(1), "")
  list.each(
    [
      #(
        "a friend removed",
        friendship.Remove(
          request: friendship_support.request(
            "Yan",
            friendship_support.friend_row(),
            "",
          ),
          friendship_id: 11,
        ),
        [],
      ),
      #(
        "a friend ignored",
        friendship.Retype(request: ignored, friendship_id: 11),
        [friendship_support.entry(id: 11, other: 42, number: 1, note: "")],
      ),
    ],
    fn(row) {
      let #(name, change, held) = row
      let #(after, owed) =
        then_saves(
          state: State(..holding, asking: Some(character_ask.Listing(change:))),
          rules:,
          messages: [
            friendships_answered(store.FriendshipSaved(friendship_id: 11)),
          ],
          of:,
        )
      assert after.friendships == held as { name <> " changes the held list" }
      assert owed == [] as { name <> " owes nothing" }
    },
  )
  let told_offline =
    friend_status.presented(
      state: holding.friends,
      held: holding.friendships,
      neighbours: holding.neighbouring.neighbours,
      asked: character_info_support.request(
        kind: 2,
        realm: friendship_support.realm(),
        character_id: 42,
      ),
      row: character_info_support.row(
        character_id: 42,
        name: "Yan",
        faction_id: 166,
        class_id: 1,
        path: 0,
        level: 10,
      ),
      online: False,
    )
  let came =
    character_message.FriendsRead(
      reading: friend_status.ForRound,
      found: Ok(
        LookedUp(
          ..who_support.looked_up(players: [
            who_support.player(character: 42, name: "Yan"),
          ]),
          start: 1,
          age_ms: 200_000,
        ),
      ),
    )
  let watching = State(..holding, friends: told_offline)
  let #(_, outs) = driver.steps(state: watching, rules:, messages: [came])
  assert list.map(driver.link_frames(outs:), fn(frame) { frame.message_id })
    == [0x03CA]
    as "the round tells that the friend came online"
  let #(_, owed) = then_saves(state: watching, rules:, messages: [came], of:)
  assert owed == [] as "a friend's online news owes nothing"
}

const taxi_row = 4714

fn taxi_listing() -> Listed {
  Listed(
    ..achievement_support.listing(id: taxi_row, quests: [80, 7, 106]),
    achievement_type_id: 101,
    prerequisite_id: exile_prerequisite,
  )
}

/// A player one point of experience short of the next level.
fn about_to_rise(
  state state: State,
  tables tables: table_store.Tables,
  level level: Int,
) -> State {
  let assert Ok(next) =
    xp_per_level.get(tables:, id: id.XpPerLevelId(level + 1))
    as "the fixture holds the row of the next level"
  State(
    ..state,
    loaded: store.Character(..state.loaded, level:),
    experience: next.min_xp_for_level - 1,
  )
}

pub fn a_taxi_slot_is_set_when_the_client_would_show_the_node_open_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [taxi_listing()])
  let of = [taxi_row]
  // Row 4714 is the Exiles' (faction 167).
  let #(player, rules) =
    driver.a_player_of_faction(tables:, faction: 167, level: 1, quests: [])
  let from = player.unit.address
  let kill = driver.a_kill_of(creature: 73_464, from:)
  let ticked = fn(word) {
    [[achievement_support.ticked(id: taxi_row, word_a: word)]]
  }
  let #(_, below) =
    then_saves(
      state: about_to_rise(state: player.character, tables:, level: 1),
      rules:,
      messages: [kill],
      of:,
    )
  assert below == [] as "level 2 is below every node"
  let #(_, risen) =
    then_saves(
      state: about_to_rise(state: player.character, tables:, level: 2),
      rules:,
      messages: [kill],
      of:,
    )
  assert risen == ticked(1) as "level 3 opens node 80, the slot at bit 0"
  let #(dorian_player, dorian_rules, facts) =
    dorian_support.a_player_at_dorian(tables:)
  let turning =
    Player(
      ..dorian_player,
      character: about_to_rise(
        state: dorian_player.character,
        tables:,
        level: 2,
      ),
    )
  let #(asking, outs) =
    dorian_support.turn_in_asked(entered: turning, rules: dorian_rules, facts:)
  let turned = turned_in(asking:, outs:, rules: dorian_rules, of:)
  assert turned == ticked(1) as "a turn-in that raises the level opens it too"
  // A node above the level, unlocked: its slot and the open ones below the level.
  let unlocking =
    State(
      ..player.character,
      loaded: store.Character(..player.character.loaded, level: 5),
      asking: Some(character_ask.SavingTaxiNode(node_id: 106, seq: 1)),
    )
  let #(_, unlocked) =
    then_saves(
      state: unlocking,
      rules:,
      messages: [
        character_message.Answered(
          outcome: character_ask.Answered(store.ForTaxiNodes(
            store.TaxiNodeSaved,
          )),
        ),
      ],
      of:,
    )
  assert unlocked == ticked(5) as "node 80 by level and node 106 by the unlock"
  let #(dominion, dominion_rules) =
    driver.a_player_of_faction(tables:, faction: 166, level: 2, quests: [])
  let #(_, other) =
    then_saves(
      state: about_to_rise(state: dominion.character, tables:, level: 2),
      rules: dominion_rules,
      messages: [
        driver.a_kill_of(creature: 73_464, from: dominion.unit.address),
      ],
      of:,
    )
  assert other == [] as "row 4714 is the Exiles'"
  let #(high, outs) =
    dorian_support.turn_in_asked(
      entered: Player(
        ..dorian_player,
        character: State(
          ..about_to_rise(state: dorian_player.character, tables:, level: 38),
          achievements: [achievement_support.ticked(id: taxi_row, word_a: 3)],
        ),
      ),
      rules: dorian_rules,
      facts:,
    )
  let completed = turned_in(asking: high, outs:, rules: dorian_rules, of:)
  assert completed
    == [
      [
        achievement_support.held(
          id: taxi_row,
          word_a: 7,
          completed: world_entry_support.filetime,
        ),
      ],
    ]
    as "level 39 opens node 106, the last slot"
}

/// The challenge of the tests, Challenge 220: its tiers count 4, 9 and 16 kills of Creature2
/// 22499, and it is played in zone 141.
const challenge = 220

const challenge_zone = 141

pub fn a_challenge_counts_each_time_it_completes_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    plain_row(id: 4390, type_id: 72, object: 0, value: 100),
  ])
  let of = [4390]
  let #(player, rules) = driver.a_player_in(tables:, level: 3, quests: [])
  let from = player.unit.address
  let kills = fn(count) {
    list.repeat(driver.a_kill_of(creature: 22_499, from:), count)
  }
  let activate =
    character_message.ChallengeChosen(challenge_id: challenge, choice: 1)
  let abandon =
    character_message.ChallengeChosen(challenge_id: challenge, choice: 2)
  let timer = character_message.Timer(timer: character_message.ChallengeTimer)
  let #(listed, _) =
    driver.steps(state: player.character, rules:, messages: [
      driver.a_zone_changed(world_zone_id: challenge_zone, from:),
    ])
  let count = fn(word) {
    [[achievement_support.held(id: 4390, word_a: word, completed: 0)]]
  }
  // A start, the kills, then what ends it, at `ms` after the start.
  let played = fn(state, killed, ending, ms) {
    let #(state, _) =
      driver.steps(state:, rules:, messages: [activate, ..kills(killed)])
    let #(state, _) = driver.steps_at(state:, rules:, ms:, messages: ending)
    then_saves(state:, rules:, messages: [], of:)
  }
  let #(state, last) = played(listed, 16, [], 0)
  assert last == count(1) as "the last tier completes it"
  let #(state, repeated) = played(state, 16, [], 0)
  assert repeated == count(2) as "the same challenge again counts again"
  let #(state, timed) = played(state, 4, [timer], 300_000)
  assert timed == count(3) as "time out after a tier completes it"
  let #(state, without) = played(state, 2, [timer], 300_000)
  assert without == [] as "time out before the first tier does not"
  let #(state, abandoned) = played(state, 4, [abandon], 0)
  assert abandoned == [] as "an abandon completes nothing"
  // A change of map starts the log again, with no completions: a fall owes nothing.
  let #(moved, _, _) =
    world_entry_support.rejoined(character: state, entered: player.unit)
  let #(_, after_move) = then_saves(state: moved, rules:, messages: [], of:)
  assert after_move == [] as "a count that falls owes nothing"
}

pub fn a_won_event_saves_its_achievement_with_its_pay_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    event_row(id: 4199, event: 262, medal: 1),
    event_row(id: 4200, event: 254, medal: 0),
  ])
  let of = [4199, 4200]
  let #(player, rules) = driver.a_player_in(tables:, level: 10, quests: [])
  let #(_, request) =
    event_pay_support.paid(
      state: player.character,
      rules:,
      unit: player.unit,
      kind: Speed,
      tier: Gold,
    )
  let assert store.TurnInQuest(achievements:, ..) = request
    as "the pay is saved as a turn-in's rewards are"
  assert entries_of(achievements:, of:) == [achievement_support.met(id: 4199)]
    as "the won event 262 is saved with its pay, and no row of another event"
  let #(_, lost) =
    then_saves(
      state: player.character,
      rules:,
      messages: [
        event_pay_support.ended(
          unit: player.unit,
          won: False,
          kind: Speed,
          tier: Gold,
        ),
      ],
      of:,
    )
  assert lost == [] as "a lost event earns nothing"
  let #(silent, silent_rules) =
    driver.a_player_in(tables: fixture_tables.shared(), level: 10, quests: [])
  let #(_, request) =
    event_pay_support.paid(
      state: silent.character,
      rules: silent_rules,
      unit: silent.unit,
      kind: Speed,
      tier: Gold,
    )
  let assert store.TurnInQuest(achievements: none, ..) = request
    as "the pay is saved as a turn-in's rewards are"
  assert none == [] as "an event no row names pays and earns nothing"
}

fn emote(
  emote_id emote_id: Int,
  target target: Int,
  has_target has_target: Int,
) -> character_message.Message {
  character_message.Emoted(request: EmoteRequest(
    emote_id:,
    seed: 0,
    target_unit_id: target,
    has_target:,
    silent: 0,
  ))
}

/// The probes the outs ask of the unit.
fn probes(outs outs: List(Out)) -> List(Int) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.Probe(probe:, ..)) -> Ok(probe)
      _ -> Error(Nil)
    }
  })
}

pub fn an_emote_asks_the_unit_only_when_a_slot_names_it_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.emote_listing(id: 5321, emote: 29, creatures: [73_464]),
  ])
  let of = [5321]
  let #(player, rules) = driver.a_player_in(tables:, level: 3, quests: [])
  let state = player.character
  // The picture holds a creature as unit 40 and another player as unit 9.
  let facts_of = fn(creature_id) {
    facts_support.at(
      picture: dict.insert(
        quest_walker_support.creature(
          creature_id:,
          gap: 1.0,
          alive: True,
          hostile: False,
        ),
        9,
        shown.ShownPlayer(state: player_state_support.a_player()),
      ),
      now_ms: 0,
    )
  }
  let faced = fn(state: State, outs, facts) {
    let assert [probe] = probes(outs:) as "the unit is asked once"
    then_saves(
      state:,
      rules:,
      messages: [
        character_message.Faced(from: state.unit, probe:, facts:),
      ],
      of:,
    ).1
  }
  let emoted = fn(message) { driver.steps(state:, rules:, messages: [message]) }
  let at_it = emote(emote_id: 29, target: 40, has_target: 1)
  let #(asking, outs) = emoted(at_it)
  assert faced(asking, outs, facts_of(73_464))
    == [[achievement_support.met(id: 5321)]]
    as "emote 29 at Creature2 73464 ticks the row"
  let #(asking, outs) = emoted(at_it)
  assert faced(asking, outs, facts_of(73_492)) == []
    as "another creature ticks nothing"
  let #(asking, outs) = emoted(emote(emote_id: 29, target: 9, has_target: 1))
  assert faced(asking, outs, facts_of(73_464)) == [] as "a player ticks nothing"
  let #(_, outs) = emoted(emote(emote_id: 29, target: 40, has_target: 0))
  assert probes(outs:) == [] as "an emote with no target asks nothing"
  let #(_, outs) = emoted(emote(emote_id: 23, target: 40, has_target: 1))
  assert probes(outs:) == [] as "an emote no slot names asks nothing"
  let #(asking, outs) = emoted(emote(emote_id: 29, target: 40, has_target: 1))
  assert probes(outs:) != [] as "the unit is asked"
  let #(_, unanswered) = then_saves(state: asking, rules:, messages: [], of:)
  assert unanswered == [] as "a probe with no answer ticks nothing"
}

const realm = 1

const residence_id = 9

fn decor_entry(info info: Int) -> DecorEntry {
  decor_entry_support.crate_entry(
    realm:,
    residence_id:,
    decor_id: 0,
    info:,
    colour: 0,
  )
}

/// The player owning a residence with `credits` credits.
fn owning(state state: State, credits credits: Int) -> State {
  State(
    ..state,
    residence: Some(store.HeldResidence(
      residence_id:,
      housing_property_info_id: 35,
    )),
    decor: [],
    currencies: currency.from_held(held: [
      store.HeldCurrency(currency_type_id: 1, amount: credits),
    ]),
    account_currencies: account_currency.from_held(held: []),
  )
}

fn bought(
  state state: State,
  rules rules: Rules,
  entries entries: Int,
) -> #(State, List(Out)) {
  decor_rule_support.asks(
    state:,
    rules:,
    asked: housing_decor_asked.HousingDecorUpdate(HousingDecorUpdate(
      operation: 0,
      entries: list.repeat(decor_entry(27), entries),
      pay_with_tokens: list.repeat(0, entries),
    )),
    place: world_entry_support.skyplot_place(),
  )
}

fn decor_saved(count count: Int) -> character_message.Message {
  character_message.Answered(
    outcome: character_ask.Answered(
      store.ForDecor(
        store.DecorSaved(added: list.repeat(
          store.HeldDecor(
            decor_id: 1,
            housing_decor_info_id: id.HousingDecorInfoId(27),
            color_shift_id: 0,
            placed: None,
          ),
          count,
        )),
      ),
    ),
  )
}

pub fn bought_decor_counts_each_piece_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    plain_row(id: 4999, type_id: 113, object: 0, value: 1),
    plain_row(id: 5000, type_id: 113, object: 0, value: 25),
  ])
  let of = [4999, 5000]
  let #(player, rules) = driver.a_player_in(tables:, level: 3, quests: [])
  let #(asking, _) =
    bought(
      state: owning(state: player.character, credits: 100_000),
      rules:,
      entries: 2,
    )
  let #(_, two) =
    then_saves(state: asking, rules:, messages: [decor_saved(count: 2)], of:)
  assert two
    == [
      [
        achievement_support.met(id: 4999),
        achievement_support.held(id: 5000, word_a: 2, completed: 0),
      ],
    ]
    as "two decor bought in one message count two"
  // The decor item Item2 15082 makes a decor of HousingDecorInfo 27 that was not bought.
  let item =
    store.HeldItem(
      ..item_builder.held_item(),
      item_guid: 500,
      item2_id: id.Item2Id(15_082),
      bag_index: 30,
      stack_count: 2,
    )
  let holding = owning(state: player.character, credits: 100_000)
  let #(using, _) =
    decor_rule_support.asks(
      state: State(..holding, items: [item, ..holding.items]),
      rules:,
      asked: housing_decor_asked.HousingDecorItemUse(HousingDecorItemUse(
        item_guid: item.item_guid,
      )),
      place: world_entry_support.join_place(),
    )
  assert using.asking != None as "the use asks the store"
  let #(_, used) =
    then_saves(state: using, rules:, messages: [decor_saved(count: 1)], of:)
  assert used == [] as "a decor made from an item is not a purchase"
  // HousingDecorInfo 27 costs 5,000 credits: the second entry is refused.
  let #(asking, outs) =
    bought(
      state: owning(state: player.character, credits: 6000),
      rules:,
      entries: 2,
    )
  assert list.filter_map(path_unlock_support.asked(outs:), fn(request) {
      case request {
        store.Decor(store.SaveDecor(added:, ..)) -> Ok(list.length(added))
        _ -> Error(Nil)
      }
    })
    == [1]
    as "the save asks for the one the purse pays for"
  let #(_, one) =
    then_saves(state: asking, rules:, messages: [decor_saved(count: 1)], of:)
  assert one
    == [
      [
        achievement_support.met(id: 4999),
        achievement_support.held(id: 5000, word_a: 1, completed: 0),
      ],
    ]
    as "an entry refused is not counted"
}
