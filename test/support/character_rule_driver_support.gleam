//// A player in the world as the character's rule tests hold it, and the drivers they share:
//// the character and its unit from world entry, the rule run over a list of messages, the
//// chat speaker, and what a step's outs say. The rule tests (`character_rule_test`,
//// `character_rows_c1_test`) read their expected values from the client's rows and the opcodes
//// they name, never from these builders.

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{Answered, SavingAchievements}
import genesis_prime/character/character_rule.{
  type Out, type Rules, Ask, AskMap, Breaks, Ends, Log, ToLink, ToUnit,
}
import genesis_prime/character/chat/chat
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest_log
import genesis_prime/character/trade/trade
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/friendship_presence
import genesis_prime/data/message/send_chat_line.{SendChatLine}
import genesis_prime/data/message/send_whisper.{SendWhisper}
import genesis_prime/data/table/id.{Creature2Id, Faction2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type LogLevel, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/platform/trades/trades_rule
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_tell.{Speaker}
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/objective_advance.{Advance}
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/shared/unit/copy.{Revisions}
import genesis_prime/shared/unit/unit_carried
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/character_intent_support
import support/character_tables
import support/facts_support
import support/place_support
import support/quest_support
import unit/cast/cast_support

const medic = 4

/// The Faction2 id of the player these tests hold: 166, the Dominion (the id `quest.allowed_factions`
/// gives for a quest's `questPlayerFactionEnum` 1).
pub const player_faction = 166

/// A player in the world as the character's rule tests hold it: its character and its unit.
pub type Player {
  Player(character: character.State, unit: unit_state.State)
}

pub fn a_medic_at(level level: Int) -> #(Player, Rules) {
  a_character_of(class_id: medic, level:)
}

pub fn a_character_of(
  class_id class_id: Int,
  level level: Int,
) -> #(Player, Rules) {
  let #(_, character, unit) =
    world_entry_support.entering_played(class_id:, level:)
  #(
    Player(character:, unit:),
    world_entry_support.character_rules(
      character:,
      tables: character_tables.shared(),
    ),
  )
}

/// A player of level 3 who hunts for quest 5895 (kill the scientist, then his assistant),
/// whose kill objective 8866 is in the kill table: an accepted log and the rule's content.
pub fn a_hunter() -> #(Player, Rules) {
  let rows = [quest_support.accepted(quest_id: 5895, progress: [0, 0])]
  let #(entered, rules) = a_player_with(quests: rows)
  // The entry's own settle, with no kill table, counts a type 5 objective as a stand-in, so the
  // log is the saved rows as they are.
  let assert Ok(log) = quest_log.from_rows(rows:, tables: rules.tables)
    as "the saved row is a quest of the tables"
  let held =
    character.State(
      ..entered.character,
      quests: log,
      sent_quests: character.quests_copy(
        quests: log,
        buttons: entered.character.buttons,
      ),
    )
  #(
    Player(character: held, unit: entered.unit),
    character_rule.Rules(
      ..rules,
      quests: character_rule.QuestRules(
        ..rules.quests,
        script_rows: objective.ScriptRows(
          ..objective.no_rows(),
          kills: set.from_list([8866]),
        ),
      ),
    ),
  )
}

/// A player in the world with these quest rows, as the character holds it, the rule's
/// reading of the content, and the facts of its unit.
pub fn a_player_with(quests quests: List(store.QuestRow)) -> #(Player, Rules) {
  a_player_in(tables: character_tables.shared(), level: 3, quests:)
}

/// `a_player_with` when the loaded world holds spawns with these ids: a quest's used object
/// of a spawn the world does not hold is dropped at entry (`quest_log.without_lost_spawns`).
pub fn a_player_holding(
  spawns spawns: List(Int),
  quests quests: List(store.QuestRow),
) -> #(Player, Rules) {
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 1, faction: player_faction, level: 3)
  let #(_, _, played, unit) =
    world_entry_support.entry_with_spawns_played(
      tables:,
      character:,
      quests:,
      spawns: spawn_id.LoadedSpawns(
        ids: set.from_list(list.map(spawns, spawn_id.SpawnId)),
        beaconed: set.new(),
      ),
      unset: [],
    )
  #(
    Player(character: played, unit:),
    world_entry_support.character_rules(character: played, tables:),
  )
}

pub fn a_player_in(
  tables tables: table_store.Tables,
  level level: Int,
  quests quests: List(store.QuestRow),
) -> #(Player, Rules) {
  a_player_of_faction(tables:, faction: player_faction, level:, quests:)
}

/// `a_player_in` of the character's faction: 166 Dominion or 167 Exile.
pub fn a_player_of_faction(
  tables tables: table_store.Tables,
  faction faction: Int,
  level level: Int,
  quests quests: List(store.QuestRow),
) -> #(Player, Rules) {
  let character = world_entry_support.character(class: 1, faction:, level:)
  let #(_, played, unit) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: world_entry_support.novice_items(character:),
      quests:,
      now: world_entry_support.now(),
    )
  #(
    Player(character: world_entry_support.judged(state: played), unit:),
    world_entry_support.character_rules(character: played, tables:),
  )
}

/// A level 10 Dominion character holding these achievement entries, and the rules over the tables.
pub fn a_player_holding_achievements(
  tables tables: table_store.Tables,
  held held: List(store.HeldAchievement),
) -> #(Player, State, Rules) {
  let #(entered, rules) = a_player_in(tables:, level: 10, quests: [])
  #(entered, State(..entered.character, achievements: held), rules)
}

/// An answer of the store to the save of the achievements.
pub fn an_achievements_answer(
  answer answer: store.AchievementsAnswer,
) -> character_message.Message {
  character_message.Answered(
    outcome: Answered(answer: store.ForAchievements(answer:)),
  )
}

/// The ask the character makes for these changes.
pub fn achievement_ask_for(
  state state: State,
  rules rules: Rules,
  changes changes: List(store.HeldAchievement),
) -> Out {
  Ask(
    request: store.Achievements(store.SaveAchievements(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      changes:,
    )),
    kind: SavingAchievements(changes:),
  )
}

/// The ask of the end of an input after `state`, as the rule makes it for these changes, or no
/// ask when there are none.
pub fn achievement_saves_for(
  state state: State,
  rules rules: Rules,
  changes changes: List(store.HeldAchievement),
) -> List(Out) {
  case changes {
    [] -> []
    _ -> [achievement_ask_for(state:, rules:, changes:)]
  }
}

/// The asks of a step's outs that save achievements.
pub fn achievement_saves(outs outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(out) {
    case out {
      Ask(kind: SavingAchievements(..), ..) -> True
      _ -> False
    }
  })
}

/// The changes of each achievement save the outs ask of the store, whatever ask made it.
pub fn achievement_changes(
  outs outs: List(Out),
) -> List(List(store.HeldAchievement)) {
  list.filter_map(outs, fn(out) {
    case out {
      Ask(request: store.Achievements(store.SaveAchievements(changes:, ..)), ..) ->
        Ok(changes)
      _ -> Error(Nil)
    }
  })
}

/// Every way the store gives the character's ask no answer.
pub fn no_answers() -> List(#(String, character_ask.Outcome)) {
  [
    #(
      "the store unavailable",
      character_ask.Answered(answer: store.Unavailable),
    ),
    #("the store not running", character_ask.NotRunning),
    #("the store ended before it answered", character_ask.EndedBeforeAnswer),
    #("no answer in time", character_ask.NoAnswerInTime),
  ]
}

/// The outs that ask the map to take the player out, or hand a move back to the unit.
pub fn moves(outs outs: List(Out)) -> List(Out) {
  list.filter(outs, fn(out) {
    case out {
      AskMap(..) | ToUnit(unit_message.DepartureHeld(..)) -> True
      _ -> False
    }
  })
}

/// What the outs tell the trades service.
pub fn traded(outs outs: List(Out)) -> List(trades_rule.Command) {
  list.filter_map(outs, fn(out) {
    case out {
      character_rule.Traded(effect: trade.TellTrades(message:, ..)) ->
        Ok(message.command)
      _ -> Error(Nil)
    }
  })
}

/// Whether the outs end the connection.
pub fn ends(outs outs: List(Out)) -> Bool {
  list.any(outs, fn(out) {
    case out {
      Ends(..) -> True
      _ -> False
    }
  })
}

/// Whether the outs end the connection as a message the server never sends.
pub fn breaks(outs outs: List(Out)) -> Bool {
  list.any(outs, fn(out) {
    case out {
      Breaks(..) -> True
      _ -> False
    }
  })
}

/// Whether the outs ask or end the connection, which a unit's event may not do.
pub fn asks_or_ends(outs outs: List(Out)) -> Bool {
  list.any(outs, fn(out) {
    case out {
      Ask(..) | Ends(..) -> True
      _ -> False
    }
  })
}

/// What the rule does when the store's ask ends with `outcome`.
pub fn answered(
  state state: character.State,
  rules rules: Rules,
  outcome outcome: character_ask.Outcome,
) -> #(character.State, List(Out)) {
  steps(state:, rules:, messages: [character_message.Answered(outcome:)])
}

/// The store's answer `answer` to a request of the path missions.
pub fn path_missions_answer(
  answer answer: store.PathMissionsAnswer,
) -> character_ask.Outcome {
  Answered(answer: store.ForPathMissions(answer:))
}

/// The save of the rows with the character's totals `path_experience`, as the character asks
/// for it.
pub fn path_missions_save(
  state state: character.State,
  rules rules: Rules,
  missions missions: List(store.HeldPathMission),
  path_experience path_experience: store.PathExperience,
) -> store.Request {
  store.PathMissions(store.SavePathMissions(
    account_id: rules.account_id,
    character_id: state.character_id,
    session_epoch: state.saves.session_epoch,
    missions:,
    path_experience:,
  ))
}

/// What the rule did with the last of a run of messages: the state it ends in and the outs of
/// that last message.
pub fn steps(
  state state: character.State,
  rules rules: Rules,
  messages messages: List(character_message.Message),
) -> #(character.State, List(Out)) {
  list.fold(messages, #(state, []), fn(so_far, message) {
    character_rule.step(
      state: so_far.0,
      rules:,
      now: world_entry_support.now(),
      message:,
    )
  })
}

/// What the rule did with the last of a run of messages, all at the time `ms` after the entry
/// (`world_entry_support.after`): the state it ends in and the outs of that last message.
pub fn steps_at(
  state state: character.State,
  rules rules: Rules,
  ms ms: Int,
  messages messages: List(character_message.Message),
) -> #(character.State, List(Out)) {
  list.fold(messages, #(state, []), fn(so_far, message) {
    character_rule.step(
      state: so_far.0,
      rules:,
      now: world_entry_support.after(ms:),
      message:,
    )
  })
}

/// The rule's step on the unit's `Applied` of each copy `outs` send, in the order sent, each from
/// the state the one before left: the state after all the steps, and the outs of every step in
/// order (not `outs` themselves). An intent that changed a copy settles at its `Applied`
/// (`barrier`), so a test that reads what a step settles, or the frames it writes once the unit
/// applied what it was sent, reads these.
pub fn applied_each(
  state state: character.State,
  rules rules: Rules,
  outs outs: List(Out),
) -> #(character.State, List(Out)) {
  list.fold(outs, #(state, []), fn(so_far, out) {
    case out {
      ToUnit(unit_message.Copy(revision:, change:, ..)) -> {
        let #(state, written) = so_far
        let #(applied, then) =
          character_rule.step(
            state:,
            rules:,
            now: world_entry_support.now(),
            message: character_message.Applied(
              from: state.unit,
              kind: copy.kind_of(change:),
              revision:,
            ),
          )
        #(applied, list.append(written, then))
      }
      _ -> so_far
    }
  })
}

/// How long the corpse of a creature these tests kill lies, the respawn time of a kind in
/// milliseconds: the deadline of its drops on the tests' clock, which stands at 0.
pub const corpse_for_ms = 60_000

/// The unit id of the creature a kill of these tests names (`a_kill_told_with`).
pub const killed_unit_id = 7

/// A kill of the creature Creature2 `creature`, told by the unit `from`: the event the unit
/// tells the character when a blow of the player killed it. The unit has no faction.
pub fn a_kill_of(
  creature creature: Int,
  from from: unit_address.UnitAddress,
) -> character_message.Message {
  a_kill_of_a_unit_of(creature:, faction: 0, from:)
}

/// `a_kill_of` a unit of this Faction2.
pub fn a_kill_of_a_unit_of(
  creature creature: Int,
  faction faction: Int,
  from from: unit_address.UnitAddress,
) -> character_message.Message {
  a_kill_told_with(creature:, faction:, from:, facts: facts_support.none())
}

/// `a_kill_of_a_unit_of` with the facts `facts` the unit gave with the event.
pub fn a_kill_told_with(
  creature creature: Int,
  faction faction: Int,
  from from: unit_address.UnitAddress,
  facts facts: unit_facts.Facts,
) -> character_message.Message {
  character_message.Event(
    from:,
    facts:,
    event: character_message.Killed(credit: Credit(
      unit_id: killed_unit_id,
      creature_id: Creature2Id(creature),
      faction_id: Faction2Id(faction),
      level: 1,
      place: place_support.live_character_place(),
      corpse_for_ms:,
      share: kill_credit.Full,
      checklist_index: 0,
    )),
  )
}

/// The player's use of the creature Creature2 `creature` (`quest_support.a_use_event`), told by the unit
/// `from` as a count (`Counted`).
pub fn a_use_of(
  creature creature: Int,
  spawn spawn: Int,
  by_item by_item: Bool,
  from from: unit_address.UnitAddress,
) -> character_message.Message {
  character_message.Event(
    from:,
    facts: facts_support.none(),
    event: character_message.Counted(event: quest_support.a_use_event(
      creature:,
      spawn:,
      by_item:,
    )),
  )
}

/// The advance of the first objective of quest 1 by one that carries the player's use of the
/// creature `creature` (the event `Advanced` holds as `with`), told by the unit `from`.
pub fn an_advance_with_a_use(
  creature creature: Int,
  spawn spawn: Int,
  from from: unit_address.UnitAddress,
) -> character_message.Message {
  character_message.Event(
    from:,
    facts: facts_support.none(),
    event: character_message.Advanced(
      advances: [Advance(quest_id: 1, objective_index: 0, amount: 1)],
      with: Some(quest_support.a_use_event(creature:, spawn:, by_item: False)),
    ),
  )
}

/// The zone the client's 0x63a reported, as the unit `from` tells it to the character.
pub fn a_zone_changed(
  world_zone_id world_zone_id: Int,
  from from: unit_address.UnitAddress,
) -> character_message.Message {
  character_message.Event(
    from:,
    facts: facts_support.none(),
    event: character_message.ZoneChanged(world_zone_id:),
  )
}

/// The zone the client's 0xf2 reported, as the unit `from` tells it to the character.
pub fn a_terrain_ready(
  world_zone_id world_zone_id: Int,
  from from: unit_address.UnitAddress,
) -> character_message.Message {
  character_message.Event(
    from:,
    facts: facts_support.none(),
    event: character_message.TerrainReady(world_zone_id:),
  )
}

/// The frames the outs write to the link, in order.
pub fn link_frames(outs outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      ToLink(link_message.Frames(frames:)) -> frames
      _ -> []
    }
  })
}

/// The frames the outs hand the link with an intent's settling, in order: what a settled client
/// intent writes after the unit's burst.
pub fn settled_frames(outs outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      ToLink(link_message.Settled(frames:, ..)) -> frames
      _ -> []
    }
  })
}

/// Every frame the outs write to the link: those sent at once, then those that settle an intent.
pub fn all_frames(outs outs: List(Out)) -> List(Frame) {
  list.append(link_frames(outs:), settled_frames(outs:))
}

/// The ids of the frames the outs write to the link, in order.
pub fn written_ids(outs outs: List(Out)) -> List(Int) {
  cast_support.ids(frames: link_frames(outs:))
}

/// The lines the outs log, each with its level, in order.
pub fn logs(outs outs: List(Out)) -> List(#(LogLevel, String)) {
  list.filter_map(outs, fn(out) {
    case out {
      Log(level:, text:) -> Ok(#(level, text))
      _ -> Error(Nil)
    }
  })
}

/// The lines the outs log at the warning level, in order.
pub fn warnings(outs outs: List(Out)) -> List(String) {
  list.filter_map(logs(outs:), fn(line) {
    case line {
      #(LogWarning, text) -> Ok(text)
      _ -> Error(Nil)
    }
  })
}

/// The text of each System line the outs write to the link, in order (`chat.system_line_frame`).
pub fn system_lines(outs outs: List(Out)) -> List(String) {
  link_frames(outs:)
  |> list.filter_map(fn(frame) {
    case frame.message_id == chat_line.message_id {
      False -> Error(Nil)
      True -> {
        let assert Ok(line) = chat_line.decode(frame.body) as "the line decodes"
        assert line.channel_type == 2 && line.channel_id == 0
          as "chat.system_line: channel type 2"
        let assert Ok(text) = bit_stream.from_utf16(line.text)
          as "the line is UTF-16"
        Ok(text)
      }
    }
  })
}

/// The player's speaker: the run of a map the chat tests use (opcode.0x1c8 names the speaker
/// by realm, character, name, faction, unit, map and run).
pub fn speaker() -> chat_tell.Speaker {
  Speaker(
    realm_id: 1,
    character_id: 42,
    name: "Ab Cd",
    faction_id: player_faction,
    unit_id: 5,
    map: MapId(world_id: 3460, instance: 0),
    incarnation: 77,
    presence: friendship_presence.Available,
  )
}

/// WorldZone 6009 rolls up to the top zone 4961 (the chat tests' zone with a row).
pub const top_zone_4961 = 4961

/// A character in the world that has entered the zone 6009 of the run, at level 3.
pub fn a_chatter() -> #(State, Rules, copy.Revisions) {
  let #(entered, rules) = a_medic_at(level: 3)
  let chat =
    chat.entered_world(
      chat: chat.new(speaker: speaker(), next_whisper: 1),
      world_zone_id: 6009,
      top_zones: top_zone.top_zones(character_tables.shared()),
    ).0
  #(
    State(..entered.character, chat:),
    rules,
    Revisions(
      bars: 0,
      level: 0,
      quests: 0,
      items: 0,
      gear: 0,
      path: 0,
      title: 0,
      guild: 0,
      tradeskills: 0,
      group: 0,
    ),
  )
}

pub fn said_by_the_player(
  channel_type: chat_channel.ChannelType,
  channel_id: Int,
  text: String,
) -> character_message.Message {
  let assert Ok(body) =
    send_chat_line.encode(SendChatLine(
      channel_type: chat_channel.id(channel_type),
      channel_id:,
      text: bit_stream.utf16_units(text),
      formats: [],
      chat_message_id: 1,
    ))
    as "the line fits its fields"
  character_message.Chatted(asked: character_intent_support.chat(
    message_id: send_chat_line.message_id,
    body:,
  ))
}

pub fn whispered_by_the_player(target: String) -> character_message.Message {
  let assert Ok(body) =
    send_whisper.encode(SendWhisper(
      target_name: bit_stream.utf16_units(target),
      target_realm_name: [],
      text: bit_stream.utf16_units("Hi"),
      formats: [],
      chat_message_id: 3,
      account: 0,
    ))
    as "the whisper fits its fields"
  character_message.Chatted(asked: character_intent_support.chat(
    message_id: send_whisper.message_id,
    body:,
  ))
}

/// What a step's outs say, by who carries each out: the frame ids the link writes, the lines
/// the unit tells its map, the chat's other effects the host carries out, and whether a
/// command is to be run.
pub type Seen {
  Seen(
    frames: List(Int),
    said: List(chat_tell.Said),
    chatted: List(chat.Effect),
    command: Bool,
  )
}

pub fn seen(outs: List(Out)) -> Seen {
  Seen(
    frames: list.flat_map(outs, fn(out) {
      case out {
        ToLink(link_message.Frames(frames:)) -> cast_support.ids(frames:)
        _ -> []
      }
    }),
    said: list.filter_map(outs, fn(out) {
      case out {
        ToUnit(unit_message.TellMap(told: map_message.Say(said:, ..), ..)) ->
          Ok(said)
        _ -> Error(Nil)
      }
    }),
    chatted: list.filter_map(outs, fn(out) {
      case out {
        character_rule.Chatted(effect:) -> Ok(effect)
        _ -> Error(Nil)
      }
    }),
    command: list.any(outs, fn(out) {
      case out {
        character_rule.RunCommand(..) -> True
        _ -> False
      }
    }),
  )
}

pub fn nothing_seen() -> Seen {
  Seen(frames: [], said: [], chatted: [], command: False)
}

/// The unit's end with no counters of interest and no report of its own.
pub fn unit_ended(from: unit_address.UnitAddress) -> character_message.Message {
  character_message.UnitEnded(
    from:,
    carried: unit_carried.Carried(
      move_seq: 0,
      report_seq: 0,
      unrelayed_logged: set.new(),
      sprint_setting: sprint_rule.sprint_setting,
      charges: ability_charges.new(),
      camping: False,
      moving: False,
    ),
    report: None,
  )
}

/// The settle a character asks of the store: its own account, character and login's epoch, on
/// the property.
pub fn settle_request(
  rules rules: Rules,
  state state: State,
  property property: Int,
) -> store.Request {
  store.Residence(store.SettleCharacter(
    account_id: rules.account_id,
    character_id: state.character_id,
    session_epoch: state.saves.session_epoch,
    housing_property_info_id: property,
  ))
}

/// The request of the account's items among the outs, which hold one ask and it of that group.
pub fn account_items_asked(outs outs: List(Out)) -> store.AccountItemsRequest {
  let assert [Ask(request: store.AccountItems(request:), ..)] =
    list.filter(outs, fn(out) {
      case out {
        Ask(..) -> True
        _ -> False
      }
    })
    as "the account's items are asked of the store once"
  request
}
