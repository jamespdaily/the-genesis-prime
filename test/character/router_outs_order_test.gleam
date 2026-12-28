//// The order of the outs of a message whose rule joins the outs of several steps
//// (`genesis_prime/character/character_rule`). The host carries each out in turn, so the order
//// is what the client reads and what the store is asked. Each row compares the whole list, by
//// the name of each out and the message ids of its frames, against what the rule made before
//// each of these messages went to its feature in one call.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_out.{type Out, ToLink, ToUnit}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules, Rules}
import genesis_prime/character/chat/custom_channels
import genesis_prime/character/mail/mail
import genesis_prime/character/message as character_message
import genesis_prime/character/seat.{Seat}
import genesis_prime/data/table/id.{Creature2Id, Faction2Id}
import genesis_prime/link/message as link_message
import genesis_prime/platform/address/map_id
import genesis_prime/platform/channels/channels_rule
import genesis_prime/platform/groups/finder_rule
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/socket/frame
import genesis_prime/platform/step/step.{Now}
import genesis_prime/platform/store/store
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/shared/player/after_save
import genesis_prime/shared/unit/unit_facts
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/message as unit_message
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import support/dungeon_scene_support
import support/facts_support
import support/friendship_support
import support/place_support
import support/quest_support
import tools/owned_test

/// The creature of quest 5474's pane, whose kill drops the quest's item and its list's.
const chompy = 23_428

/// The monotonic time a row's last message is taken at, its filetime the tests' entry.
fn at(ms ms: Int) -> step.Now {
  Now(monotonic_ms: ms, filetime: world_entry_support.now().filetime)
}

/// The outs of one message at monotonic `ms`.
fn taken(
  state state: State,
  rules rules: Rules,
  ms ms: Int,
  message message: character_message.Message,
) -> List(Out) {
  character_rule.step(state:, rules:, now: at(ms:), message:).1
}

/// The state after these messages at the tests' entry time.
fn after(
  state state: State,
  rules rules: Rules,
  messages messages: List(character_message.Message),
) -> State {
  driver.steps(state:, rules:, messages:).0
}

/// The constructor of a value, without its fields.
fn named(value: a) -> String {
  case string.split(string.inspect(value), "(") {
    [name, ..] -> name
    [] -> ""
  }
}

fn ids(frames: List(frame.Frame)) -> String {
  list.map(frames, fn(frame) { "0x" <> int.to_base16(frame.message_id) })
  |> string.join(" ")
}

/// An out as the table writes it: its name, what it carries where one name covers several, and
/// the message ids of its frames.
fn line(out: Out) -> String {
  case out {
    ToLink(link_message.Frames(frames:)) -> "Frames " <> ids(frames)
    ToLink(link_message.Settled(frames:, ..)) -> "Settled " <> ids(frames)
    ToLink(message) -> "ToLink " <> named(message)
    ToUnit(unit_message.Copy(change:, ..)) -> "Copy " <> named(change)
    ToUnit(message) -> "ToUnit " <> named(message)
    character_out.Ask(kind:, ..) -> "Ask " <> named(kind)
    character_out.Log(level:, ..) -> "Log " <> named(level)
    character_out.Grouped(effect:) -> "Grouped " <> named(effect)
    character_out.Channelled(effect:) -> "Channelled " <> named(effect)
    character_out.Listed(effect:) -> "Listed " <> named(effect)
    other -> named(other)
  }
}

/// A quest of one minute, run out.
fn a_quest_that_runs_out() -> List(Out) {
  use tables <- quest_support.with_time_limits(limits: [#(1872, 60_000)])
  let #(player, rules) =
    driver.a_player_in(tables:, level: 1, quests: [
      quest_support.timed(1872, progress: [], quest_ms_left: 0),
    ])
  taken(
    state: player.character,
    rules:,
    ms: 61_000,
    message: character_message.Timer(
      timer: character_message.QuestDeadlineTimer,
    ),
  )
}

/// The quest reset of Saturday 10:00 UTC.
fn the_daily_reset() -> List(Out) {
  let done = store.CompletedRow(quest_id: 1857, at: 1_745_526_000)
  let #(player, rules) = driver.a_player_with(quests: [done])
  let #(other, _) = driver.a_player_with(quests: [])
  // The unit's copy of the quests is behind the log, so the reset sends one.
  let behind =
    State(..player.character, sent_quests: other.character.sent_quests)
  character_rule.step(
    state: behind,
    rules:,
    now: Now(
      monotonic_ms: 0,
      filetime: world_entry_support.now().filetime
        + { 1_745_661_600 - 1_745_526_400 }
        * 10_000_000,
    ),
    message: character_message.Timer(timer: character_message.QuestResetTimer),
  ).1
}

/// A seated medic of level 10, who wears the class's starting items, dies.
fn a_seated_player_dies() -> List(Out) {
  let #(player, rules) = driver.a_medic_at(level: 10)
  let seated =
    State(
      ..player.character,
      seat: Some(Seat(unit_id: 4001, chair_unit_id: 9001)),
    )
  let dead =
    unit_facts.Facts(
      ..facts_support.none(),
      life: unit_facts.OwnLife(dead: True, in_combat: False, saved_health: 0),
    )
  taken(
    state: seated,
    rules:,
    ms: 0,
    message: character_message.Event(
      from: player.unit.address,
      facts: dead,
      event: character_message.Died,
    ),
  )
}

/// A paused stay goes on: the player is in the who list, has a friend and a finder's match
/// that started during the pause.
fn a_stay_resumes() -> List(Out) {
  let field = map_id.MapId(world_id: 870, instance: 0)
  let scene =
    dungeon_scene_support.arrives(dungeon_scene_support.new_scene(), field)
  let friend = friendship_support.entry(id: 101, other: 7, number: 0, note: "")
  let state = friendship_support.holding(state: scene.state, entries: [friend])
  let paused =
    after(state:, rules: scene.rules, messages: [
      character_message.FriendsEntered,
      character_message.WhoEntered,
      character_message.Pause,
      dungeon_scene_support.delivery(
        scene,
        groups_rule.Finder(notice: finder_rule.MatchStarted(
          11,
          reset_since: None,
        )),
      ),
    ])
  taken(
    state: paused,
    rules: scene.rules,
    ms: 0,
    message: character_message.Resume,
  )
}

/// The unit's first terrain report of a stay with its custom channels read.
fn the_terrain_loads() -> List(Out) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  let entered =
    after(state: player.character, rules:, messages: [
      character_message.ChannelsEntered,
    ])
  let held =
    channels_rule.Channel(channel_id: 77, name: "Prime", number: 3, flags: 1)
  let entered =
    State(
      ..entered,
      channels: custom_channels.State(..entered.channels, held: [held]),
    )
  taken(
    state: entered,
    rules:,
    ms: 0,
    message: driver.a_terrain_ready(
      world_zone_id: 6009,
      from: player.unit.address,
    ),
  )
}

/// The guilds service says it mailed the character an item of the bank.
fn a_guild_delivery_mails_an_item() -> List(Out) {
  let #(state, rules) = friendship_support.a_player()
  let realm = friendship_support.realm()
  let state =
    after(state:, rules:, messages: [
      character_message.GuildEntered(own_realm: realm),
    ])
  let state = State(..state, mail: mail.Listed(own_realm: realm, mails: []))
  taken(
    state:,
    rules:,
    ms: 0,
    message: character_message.GuildDelivered(addressed: guilds_rule.Addressed(
      to: state.character_id,
      delivery: guilds_rule.BankMailed,
    )),
  )
}

/// The first of two corpses' drops runs out while the second still lies.
fn a_corpses_drops_run_out() -> List(Out) {
  let #(player, rules) = driver.a_player_with(quests: [loot.collecting()])
  let rules =
    Rules(
      ..rules,
      drops: loot.lists_for(creature: chompy, items: [#(14_838, 3)]),
    )
  let kill = fn(unit_id) {
    character_message.Event(
      from: player.unit.address,
      facts: facts_support.none(),
      event: character_message.Killed(credit: Credit(
        unit_id:,
        creature_id: Creature2Id(chompy),
        faction_id: Faction2Id(0),
        level: 1,
        place: place_support.live_character_place(),
        corpse_for_ms: 60_000,
        share: kill_credit.Full,
        checklist_index: 0,
      )),
    )
  }
  let held =
    list.fold([#(7, 1000), #(8, 5000)], player.character, fn(state, row) {
      let #(unit_id, ms) = row
      list.fold(
        [kill(unit_id), loot.end_of_input(), loot.drawn(<<0:32>>)],
        state,
        fn(state, message) {
          character_rule.step(state:, rules:, now: at(ms:), message:).0
        },
      )
    })
  taken(
    state: held,
    rules:,
    ms: 61_000,
    message: character_message.Timer(timer: character_message.LootHolderTimer),
  )
}

/// The unit fails while the pull of an end is out.
fn a_unit_fails_while_an_end_waits_for_it() -> List(Out) {
  let #(player, rules) = driver.a_player_with(quests: [])
  let pulling =
    after(state: player.character, rules:, messages: [
      character_message.Save(then: after_save.Leaving(notice: None)),
    ])
  taken(
    state: pulling,
    rules:,
    ms: 0,
    message: character_message.UnitFailed(
      from: player.unit.address,
      text: "the unit failed",
      notice: None,
      report: unit_report.Report(
        revision: 1,
        place: player.unit.entered_at,
        health: Some(100),
      ),
    ),
  )
}

pub fn the_outs_of_an_arm_keep_their_order_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("a quest that runs out", a_quest_that_runs_out(), [
        "Frames 0x35C",
        "Copy QuestsChanged",
        "StartsReportDeadline",
        "ToUnit ReportNow",
      ]),
      #("the daily reset", the_daily_reset(), [
        "Frames 0x362 0x252",
        "StartsQuestResetTimer",
        "Copy QuestsChanged",
      ]),
      #("a seated player dies", a_seated_player_dies(), [
        "ToUnit TellMap",
        "Frames 0x8CF",
        "Log LogInfo",
        "Copy ItemsChanged",
      ]),
      #("a stay resumes", a_stay_resumes(), [
        "Listed StartResend",
        "ToUnit Probe",
        "StartsFriendRound",
      ]),
      #("the terrain loads", the_terrain_loads(), [
        "Chatted",
        "Frames 0x1DA",
        "Frames 0x1BC",
        "Frames 0x1BC",
        "Frames 0x1BC",
        "Frames 0x1BC",
        "Frames 0x1BC",
      ]),
      #("a guild delivery mails an item", a_guild_delivery_mails_an_item(), [
        "Ask ListingMail",
      ]),
      #("a corpse's drops run out", a_corpses_drops_run_out(), [
        "Frames 0x8A1 0x355 0x355",
        "MovesDeadline",
      ]),
      #(
        "a unit fails while an end waits for it",
        a_unit_fails_while_an_end_waits_for_it(),
        ["CancelsReportDeadline", "Log LogError", "Ask SavingPlace"],
      ),
    ],
    fn(row) {
      let #(name, outs, expected) = row
      assert #(name, list.map(outs, line)) == #(name, expected)
    },
  )
}
