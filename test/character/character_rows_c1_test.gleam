//// Rows of the decisions that tests of the combined connection rule in
//// `game_connection_chat_test` and `game_connection_dev_command_test` made, each at the pure
//// rule that decides it: the routing table, the character's rule and the viewer's rule.
//// Expected values come from these places.
//// - The ids the client sends inside 0x038C with the player in the world (`opcode.0x1c3`,
////   `opcode.0x1d4`); no chat line makes the client ask for a name (`chat.name_lookup`), so
////   the chat rows leave 0x597 to its own row (`game_connection_info_test`), and a 0x597 on its
////   own is an unhandled message.
//// - The frames of an answer: 0x919 and 0xDD for a currency total (`opcode.0x919`,
////   `opcode.0xdd`), 0x111 for a new stack (`opcode.0x111`, with `time_left` its whole
////   lifetime), and one System line, 0x1C8 (ChatChannel row 2, `opcode.0x1c8`); the line each
////   command is answered with is the design's choice.
//// - A creature is shown by one 0x262 and removed by one 0x355 (`opcode.0x262`, `opcode.0x355`;
////   the client keeps one unit per id until its 0x355).
//// - Item2 37649 runs out 30 minutes after it is made (`Item2.expirationTimeMinutes` 30); the
////   tests' clock is 2025-04-24 20:26:40 UTC.

import character/quest/quest_turn_in_support
import character/world_entry_support
import genesis_prime/character/account_currency
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Ask, AskMap, Log}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules, Rules}
import genesis_prime/character/chat/chat
import genesis_prime/character/chat/dev_command
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest_log
import genesis_prime/data/message/account_currency_set.{AccountCurrencySet}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/friendship_presence
import genesis_prime/data/message/item_added
import genesis_prime/data/message/quest_state
import genesis_prime/data/message/send_chat_line
import genesis_prime/data/message/send_whisper
import genesis_prime/data/message/unit_create_creature
import genesis_prime/data/message/unit_destroyed.{UnitDestroyed}
import genesis_prime/data/message/whisper_failed
import genesis_prime/data/table/id.{Creature2Id, Faction2Id, Item2Id}
import genesis_prime/link/message as link_message
import genesis_prime/link/routing.{
  AtCharacterSelect, AtWorld, BeforeHelloReply, InsideWorldMessage, OnItsOwn,
}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/generation
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogError, LogInfo, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/root/server
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/combat/kill_credit.{Credit}
import genesis_prime/shared/creature/creature_unit
import genesis_prime/shared/creature/creature_unit_type.{NonPlayer}
import genesis_prime/shared/creature/spawn.{
  FailsTheChecks, NoCreatureLevelRow, NoCreatureRow, ServiceLink, WouldNotStart,
}
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/player/after_save
import genesis_prime/shared/unit/unit_news.{CreatureAppeared, PeerNews, Removed}
import genesis_prime/unit/exchange
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/out
import genesis_prime/unit/sight/unit_sent
import genesis_prime/unit/sight/viewers
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import shared/creature/spawn_support
import shared/item/item_expiry_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/fixture_tables
import support/game_connection_support
import support/kill_credit_support
import support/message_support
import support/place_support
import support/planted_table
import support/quest_support
import tools/owned_test
import unit/cast/cast_support

// ---- frames and lines of a step's outs ----

/// The frames a step's outs write to the client: those for the link, and those a copy for the
/// unit carries to write first.
fn written(outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      character_out.ToLink(link_message.Frames(frames:)) -> frames
      character_out.ToUnit(unit_message.Copy(before:, ..)) -> before
      _ -> []
    }
  })
}

/// The texts of the System lines among the frames.
fn lines(frames: List(Frame)) -> List(String) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == chat_line.message_id {
      False -> Error(Nil)
      True -> {
        let assert Ok(line) = chat_line.decode(frame.body) as "the line decodes"
        let assert Ok(text) = bit_stream.from_utf16(line.text)
          as "the line is UTF-16"
        Ok(text)
      }
    }
  })
}

fn logged(outs: List(Out), level: step.LogLevel) -> Int {
  list.count(outs, fn(out) {
    case out {
      Log(level: held, ..) -> held == level
      _ -> False
    }
  })
}

// ---- chat_rows_1: the routing table takes a chat message in the world only ----

/// A chat line and a whisper are taken inside 0x038C with the player in the world and at no
/// other stage or arrival, and 0x597 has no row outside 0x038C: each is then an unhandled
/// message of the link (`link_rule_test`, the rows of the unhandled log).
pub fn chat_rows_1_test() -> Nil {
  use <- owned_test.run(10_000)
  let stages = [BeforeHelloReply, AtCharacterSelect, AtWorld]
  list.each(
    [
      #("0x1c3", send_chat_line.message_id, 0x01C3),
      #("0x1d4", send_whisper.message_id, 0x01D4),
    ],
    fn(row) {
      let #(name, id, written) = row
      assert id == written as { name <> " is the id the client writes" }
      assert routing.route(AtWorld, InsideWorldMessage, id) == Ok(routing.Chat)
        as { name <> " is a chat row in the world" }
      assert routing.route(AtCharacterSelect, InsideWorldMessage, id)
        == Error(Nil)
        as { name <> " is not taken in character select" }
      assert routing.route(BeforeHelloReply, InsideWorldMessage, id)
        == Error(Nil)
        as { name <> " is not taken before the hello reply" }
      list.each(stages, fn(stage) {
        assert routing.route(stage, OnItsOwn, id) == Error(Nil)
          as { name <> " is not taken outside 0x038C" }
      })
    },
  )
  assert routing.placed(OnItsOwn, 0x0597) == Error(Nil)
    as "0x597 has no row outside 0x038C"
}

// ---- chat_rows_2: the character's ask of a summon and what it makes of the answers ----

/// A `!summon` line is answered with the 0x1C2 and asks the map to start the creature for the
/// player's unit, telling no viewer; the map's answer is one System line, or nothing for a
/// creature started, and the connection goes on in the world.
pub fn chat_rows_2_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, _) = driver.a_chatter()
  let rules = Rules(..rules, dev_commands: True)
  list.each(
    [
      #("!summon 73465", Creature2Id(73_465), None),
      #("!summon 75048 3", Creature2Id(75_048), Some(3)),
    ],
    fn(row) {
      let #(text, creature2_id, level) = row
      let #(asked, outs) =
        driver.steps(state:, rules:, messages: [
          driver.said_by_the_player(chat_channel.Say, 0, text),
        ])
      assert cast_support.ids(frames: written(outs)) == [0x01C2]
        as { text <> ": the line is answered before the ask" }
      assert list.all(outs, fn(out) {
        case out {
          character_out.ToUnit(unit_message.TellMap(
            told: map_message.Say(..),
            ..,
          )) -> False
          _ -> True
        }
      })
        as { text <> ": the line is told to no viewer" }
      assert list.last(outs)
        == Ok(AskMap(
          message: map_message.Summon(
            unit: state.unit,
            creature_id: creature2_id,
            level:,
          ),
          kind: character_ask.Summoning(creature2_id:, level:),
        ))
        as { text <> ": the map is asked to start it for the player's unit" }
      assert asked.asking
        == Some(character_ask.Summoning(creature2_id:, level:))
    },
  )
  let summon = driver.said_by_the_player(chat_channel.Say, 0, "!summon 73464")
  let refused = fn(reason) {
    character_ask.Mapped(answer: map_message.NotSummoned(reason:))
  }
  // The answer, the text of the one System line it is written as, none for a creature started.
  list.each(
    [
      #(
        "started",
        character_ask.Mapped(answer: map_message.Summoned(unit_id: 5)),
        [],
      ),
      #("the player is not in the map", refused(map_message.NoPlayerHere), [
        "not summoned: the player is not in the map",
      ]),
      #(
        "no Creature2 row",
        refused(
          map_message.CreatureRefused(
            FailsTheChecks(NoCreatureRow(Creature2Id(999_999))),
          ),
        ),
        ["not summoned: Creature2 999999 has no row"],
      ),
      #(
        "no CreatureLevel row",
        refused(map_message.CreatureRefused(NoCreatureLevelRow(level: 200))),
        ["not summoned: CreatureLevel 200 has no row"],
      ),
      // Creature2 3107 is a flight master the client's tables link to a taxi node and no
      // quest: the real summon of it answers this refusal.
      #(
        "a service link",
        refused(
          map_message.CreatureRefused(WouldNotStart(
            Creature2Id(3107),
            ServiceLink,
          )),
        ),
        [
          "not summoned: Creature2 3107 would not start as a spawn: a service link",
        ],
      ),
      #(
        "the creature did not start",
        refused(map_message.CreatureNotStarted(reason: "no supervisor")),
        ["not summoned: the creature did not start"],
      ),
      #("the map was not running", character_ask.NotRunning, [
        "not summoned: the map was not running",
      ]),
      #("the map ended before it answered", character_ask.EndedBeforeAnswer, [
        "not summoned: the map ended before it answered",
      ]),
      #("the map gave no answer in time", character_ask.NoAnswerInTime, [
        "not summoned: the map gave no answer in time",
      ]),
    ],
    fn(row) {
      let #(name, outcome, expected) = row
      let #(asked, _) = driver.steps(state:, rules:, messages: [summon])
      let #(answered, outs) =
        driver.steps(state: asked, rules:, messages: [
          character_message.Answered(outcome:),
        ])
      assert lines(written(outs)) == expected as name
      assert cast_support.ids(frames: written(outs))
        == list.map(expected, fn(_) { chat_line.message_id })
        as { name <> ": one frame for each line" }
      assert answered.asking == None
        as { name <> ": the character goes on in the world" }
      assert logged(outs, LogError) == 0 as { name <> ": no error line" }
      assert !list.any(outs, fn(out) {
        case out {
          character_out.Ends(..) | character_out.AskMap(..) -> True
          _ -> False
        }
      })
        as { name <> ": nothing ends and nothing more is asked" }
    },
  )
  // With the setting off a `!` line is a Say line as any other: the 0x1C2 and one line told to
  // the map, and no command is run or asked.
  let off = Rules(..rules, dev_commands: False)
  list.each(
    [
      "!summon 75048",
      "!level 4",
      "!xp 2859",
      "!item 90021 3",
      "!quest 5972 done",
      "!currency 1 5000",
      "!go 22 1189 1 2 3",
    ],
    fn(text) {
      let #(_, outs) =
        driver.steps(state:, rules: off, messages: [
          driver.said_by_the_player(chat_channel.Say, 0, text),
        ])
      assert cast_support.ids(frames: written(outs)) == [0x01C2]
        as { text <> ": opcode.0x1c2, the speaker's own line" }
      assert list.count(outs, fn(out) {
          case out {
            character_out.ToUnit(unit_message.TellMap(
              told: map_message.Say(..),
              ..,
            )) -> True
            _ -> False
          }
        })
        == 1
        as { text <> ": told to the map as a Say line" }
      assert !list.any(outs, fn(out) {
        case out {
          character_out.RunCommand(..) | AskMap(..) -> True
          _ -> False
        }
      })
        as { text <> ": nothing is run or asked" }
    },
  )
}

// ---- chat_rows_3: what a viewer writes of a creature's news and of the map's unseen ----

/// A creature's news is written as one 0x262 of the creature as its process sent it and removed
/// by one 0x355, whether its own `Removed` or the map's `UnitUnseen` ends it; a unit the client
/// shows is not created again and a unit it never showed is not removed.
pub fn chat_rows_3_test() -> Nil {
  use <- owned_test.run(10_000)
  let beast = spawn_support.battle_beast(number: 1, x: 0.0)
  let creature =
    creature_unit.create(
      spawn: beast,
      unit_id: 40,
      health: 52,
      shield: None,
      interrupt_armor: None,
      server_time_estimate_start: 0,
    )
  let appears =
    PeerNews(
      unit_id: 40,
      news: CreatureAppeared(
        spawn_id: beast.id,
        unit_type: NonPlayer,
        unit: creature,
        life: 4,
        place: beast.place,
        hit_radius: beast.combat.hit_radius,
        attackable: beast.combat.attackable,
        hostile_to: beast.combat.hostile_to,
        area_pickable: beast.combat.area_pickable,
      ),
    )
  let player = world_entry_support.entered_after(clock_origin_ms: 600)
  let unit_settings =
    server.unit_settings_of(settings: game_connection_support.settings())
  let now = step.Now(monotonic_ms: 0, filetime: 0)
  let takes = fn(entered, news) {
    let #(entered, outs) =
      viewers.viewer_takes(entered:, unit_settings:, now:, news:)
    #(entered, out.frames(outs:))
  }
  let unseen = fn(entered) {
    let #(entered, outs) =
      viewers.map_sent(
        entered:,
        unit_settings:,
        now:,
        notice: map_message.UnitUnseen(
          unit_id: 40,
          generation: generation.first(),
        ),
      )
    #(entered, out.frames(outs:))
  }
  let removed = fn(frames: List(Frame)) {
    let assert [removal] = frames as "one 0x355"
    assert removal.message_id == unit_destroyed.message_id
    assert unit_destroyed.decode(removal.body)
      == Ok(UnitDestroyed(unit_id: 40, chest_world_object_delay: 0))
  }
  let #(shown, created) = takes(player, appears)
  let assert [creation] = created as "a creature's 0x262 is written once"
  assert creation.message_id == unit_create_creature.message_id
  assert unit_create_creature.decode(creation.body) == Ok(creature)
    as "as the creature's process sent it"
  assert dict.has_key(shown.shown, 40)
  let #(shown_again, again) = takes(shown, appears)
  assert again == []
    as "a unit the client already shows is not created again, whoever owns it"
  assert shown_again.shown == shown.shown
  let #(by_news, removal) = takes(shown, PeerNews(unit_id: 40, news: Removed))
  removed(removal)
  assert !dict.has_key(by_news.shown, 40)
  let #(by_map, removal) = unseen(shown)
  removed(removal)
  assert !dict.has_key(by_map.shown, 40)
  let #(_, second) = unseen(by_map)
  assert second == []
    as "a second Unseen, for a creature the client no longer shows, writes nothing"
  let #(_, never) = unseen(player)
  assert never == []
    as "an Unseen for a creature the client never showed writes nothing"
  a_line_is_written_for_the_units_own_stay_only()
  a_camp_and_a_watch_that_ends_answer_each_pending_whisper()
}

/// A line another player said, relayed by the map to the unit it was sent to, is one 0x1C8 of
/// the speaker (`opcode.0x1c8`: the name, the unit, and cross faction 1 when the factions
/// differ), and one sent to an earlier unit of the player (before a camp or the Holocrypt)
/// changes nothing and writes nothing.
fn a_line_is_written_for_the_units_own_stay_only() -> Nil {
  let entered = world_entry_support.entered_after(clock_origin_ms: 600)
  let unit_settings = world_entry_support.unit_settings()
  let now = world_entry_support.now()
  let said =
    chat_tell.Said(
      speaker: chat_tell.Speaker(
        realm_id: 1,
        character_id: 7,
        name: "Zed Other",
        faction_id: entered.identity.faction_id + 1,
        unit_id: 9,
        map: entered.map,
        incarnation: entered.incarnation,
        presence: friendship_presence.Available,
      ),
      line: chat_tell.Line(
        channel_type: chat_channel.Say,
        channel_id: 0,
        text: [0x48, 0x69],
        formats: [],
      ),
    )
  let #(after, outs) =
    unit_sent.taken(
      entered:,
      unit_settings:,
      now:,
      address: entered.address,
      sent: exchange.SentByLine(said:),
    )
  assert after == entered
  let assert [frame] = out.frames(outs:) as "one 0x1C8"
  let assert Ok(line) = chat_line.decode(frame.body)
  assert line.sender_name == "Zed Other" && line.unit_id == 9
  assert line.cross_faction == 1
    as "chat.cross_faction: the speaker's faction is not the player's"
  let earlier =
    unit_address.issue(
      map: entered.map,
      incarnation: entered.incarnation,
      number: unit_address.number(address: entered.address) + 1,
      rank: unit_address.rank(address: entered.address),
    )
  assert unit_sent.taken(
      entered:,
      unit_settings:,
      now:,
      address: earlier,
      sent: exchange.SentByLine(said:),
    )
    == #(entered, [])
    as "a line queued for the unit of an earlier stay is dropped, though its speaker's map and run are the viewer's"
}

/// A whisper whose target's watch ends is answered 0x1D9 with the name as sent and forgotten,
/// so the watch's end is taken once (`opcode.0x1d9`); a camp leaves the name group and the zone
/// channel, then drops each pending whisper's watch and answers it 0x1D9, before the unit
/// leaves, the stay's timers end and the place is pulled to be saved.
fn a_camp_and_a_watch_that_ends_answer_each_pending_whisper() -> Nil {
  let #(state, rules, _) = driver.a_chatter()
  let #(one, _) =
    driver.steps(state:, rules:, messages: [
      driver.whispered_by_the_player("Cd Ef"),
    ])
  let #(two, _) =
    driver.steps(state: one, rules:, messages: [
      driver.whispered_by_the_player("Gh Ij"),
    ])
  let failed = fn(frame: Frame, target: String) {
    assert frame.message_id == whisper_failed.message_id
    assert whisper_failed.decode(frame.body)
      == Ok(whisper_failed.WhisperFailed(
        target_name: bit_stream.utf16_units(target),
        account: 0,
        chat_message_id: 3,
      ))
  }
  let assert Ok(#(ended, outs)) =
    character_rule.watch_ended(
      state: one,
      rules:,
      watch: step.WatchId(101),
      end: step.Crashed,
    )
    as "101 is the first whisper's watch"
  let assert [frame] = written(outs) as "one 0x1D9"
  failed(frame, "Cd Ef")
  assert character_rule.watch_ended(
      state: ended,
      rules:,
      watch: step.WatchId(101),
      end: step.Crashed,
    )
    == Error(Nil)
    as "the whisper is forgotten, so its watch's end is taken once"
  let #(_, camp) =
    driver.steps(state: two, rules:, messages: [
      character_message.Save(then: after_save.Camped),
    ])
  let assert [
    character_out.Chatted(chat.LeaveGroup(name)),
    character_out.Chatted(chat.LeaveGroup(zone)),
    character_out.Chatted(chat.LeaveGroup(realm)),
    character_out.Chatted(chat.Unwatch(first_watch)),
    character_out.ToLink(link_message.Frames([first])),
    character_out.Chatted(chat.Unwatch(second_watch)),
    character_out.ToLink(link_message.Frames([second])),
    character_out.ToUnit(unit_message.Leave(..)),
    ..after
  ] = camp
    as "the camp's chat comes first, one answer for each whisper, then the unit leaves"
  assert name == step.CharacterNamed("ab cd")
  assert zone
    == step.ZoneChannel(
      map: driver.speaker().map,
      incarnation: driver.speaker().incarnation,
      top_zone_id: driver.top_zone_4961,
    )
  assert realm == step.RealmChannel(33)
  assert first_watch == step.WatchId(101) && second_watch == step.WatchId(102)
  failed(first, "Cd Ef")
  failed(second, "Gh Ij")
  assert !list.any(after, fn(out) {
    case out {
      Ask(..) -> True
      _ -> False
    }
  })
    as "the place is saved after the unit's report, not in this step"
}

// ---- dev_command_rows_1: the store's answer to a `!currency` ----

/// The store's answer to a `!currency 1 5000` of a player holding 800 credits: the total set
/// writes the frames of the gain and one line and the next ask holds the new total; an answer
/// that saved nothing logs and writes one line, and the next ask holds the old total.
pub fn dev_command_rows_1_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = Rules(..rules, dev_commands: True)
  let state =
    State(
      ..entered.character,
      currencies: currency.with_amount(
        currencies: entered.character.currencies,
        currency_type_id: 1,
        total: 800,
      ),
    )
  let set = fn(amount) {
    character_message.CurrencySet(currency_type_id: 1, amount:)
  }
  list.each(
    [
      #(
        "CurrencySet: the total and the gain, then the line",
        store.CurrencySet(amount: 5000),
        [0x0919, 0x00DD, 0x01C8],
        ["credits 5000"],
        0,
        0,
        5000,
      ),
      #(
        "ItemsNotSaved: the warning and the not-set line, nothing changed",
        store.ItemsNotSaved,
        [0x01C8],
        ["!currency 1 was not set"],
        1,
        0,
        800,
      ),
      #(
        "SaveRefused: the error and the not-set line, nothing changed",
        store.SaveRefused(constraint: "character_currency_type_is_kept"),
        [0x01C8],
        ["!currency 1 was not set"],
        0,
        1,
        800,
      ),
    ],
    fn(row) {
      let #(why, answer, ids, expected_lines, warnings, errors, held_after) =
        row
      let #(asked, outs) = driver.steps(state:, rules:, messages: [set(5000)])
      assert list.last(outs)
        == Ok(Ask(
          request: store.Items(store.SetCurrency(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            currency_type_id: 1,
            held: 800,
            after: 5000,
          )),
          kind: character_ask.Granting(grant: dev_command.Grant(
            currency_type_id: 1,
            held: 800,
          )),
        ))
        as "the line asks the store to set 5000 while the player holds 800"
      assert written(outs) == [] as "nothing is written until the answer"
      let #(answered, outs) =
        driver.steps(state: asked, rules:, messages: [
          character_message.Answered(
            outcome: character_ask.Answered(answer: store.ForItems(answer:)),
          ),
        ])
      assert cast_support.ids(frames: written(outs)) == ids as why
      assert lines(written(outs)) == expected_lines as why
      assert logged(outs, LogWarning) == warnings as why
      assert logged(outs, LogError) == errors as why
      assert !list.any(outs, fn(out) {
        case out {
          character_out.Ends(..) | Ask(..) -> True
          _ -> False
        }
      })
        as "the connection goes on in the world"
      let #(_, next) = driver.steps(state: answered, rules:, messages: [set(1)])
      assert list.last(next)
        == Ok(Ask(
          request: store.Items(store.SetCurrency(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            currency_type_id: 1,
            held: held_after,
            after: 1,
          )),
          kind: character_ask.Granting(grant: dev_command.Grant(
            currency_type_id: 1,
            held: held_after,
          )),
        ))
        as { why <> ": the next ask holds the total the answer left" }
    },
  )
}

/// The state of a player whose account holds `total` of AccountCurrencyType 9 (a total a turn-in
/// saved or a login loaded; 0 is a row that is not there).
fn holding_account_total(state state: State, total total: Int) -> State {
  State(
    ..state,
    account_currencies: account_currency.saved(
      account_currencies: state.account_currencies,
      totals: [
        store.HeldAccountCurrency(account_currency_type_id: 9, amount: total),
      ],
    ),
  )
}

/// The store's ask for a `!currency account 9 <after>` of a player at `state`, holding `held`.
fn account_currency_ask(
  state state: State,
  rules rules: Rules,
  held held: Int,
  after after: Int,
) -> Out {
  Ask(
    request: store.Items(store.SetAccountCurrency(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      account_currency_type_id: 9,
      held:,
      after:,
    )),
    kind: character_ask.Granting(grant: dev_command.AccountGrant(
      account_currency_type_id: 9,
      held:,
    )),
  )
}

type AccountRow {
  AccountRow(
    why: String,
    held: Int,
    after: Int,
    answer: store.ItemsAnswer,
    ids: List(Int),
    lines: List(String),
    warnings: Int,
    errors: Int,
    held_after: Int,
  )
}

/// The store's answer to a `!currency account 9 <total>`: the total set writes the 0x0967 and one
/// line, whatever the total held (higher, lower, equal, 0); an answer that saved nothing logs
/// and writes one line; and the next ask holds the total the answer left. Expected values come
/// from these places.
/// - `opcode.0x967`: the message holds the id, the total and two bonus words; the client
///   raises its own gain event when the total rises, so no 0xDD (`opcode.0xdd.account_currency`)
///   and no 0x919 (the character's wallet) goes with it.
/// - The line is the design's choice: it names the number (the language file is not in the rules).
pub fn an_account_currency_line_asks_for_the_total_the_connection_holds_and_the_answer_sets_or_refuses_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = Rules(..rules, dev_commands: True)
  let set = fn(total) {
    character_message.AccountCurrencySet(account_currency_type_id: 9, total:)
  }
  list.each(
    [
      AccountRow(
        why: "no total held: the ask holds 0 and the answer sets 60",
        held: 0,
        after: 60,
        answer: store.CurrencySet(amount: 60),
        ids: [0x0967, 0x01C8],
        lines: ["account currency 9 is now 60"],
        warnings: 0,
        errors: 0,
        held_after: 60,
      ),
      AccountRow(
        why: "15 held after a turn-in's answer: the ask holds 15",
        held: 15,
        after: 60,
        answer: store.CurrencySet(amount: 60),
        ids: [0x0967, 0x01C8],
        lines: ["account currency 9 is now 60"],
        warnings: 0,
        errors: 0,
        held_after: 60,
      ),
      AccountRow(
        why: "a lower total is sent: the client keeps what the 0x0967 says",
        held: 60,
        after: 5,
        answer: store.CurrencySet(amount: 5),
        ids: [0x0967, 0x01C8],
        lines: ["account currency 9 is now 5"],
        warnings: 0,
        errors: 0,
        held_after: 5,
      ),
      AccountRow(
        why: "an equal total is sent like any other: one path",
        held: 60,
        after: 60,
        answer: store.CurrencySet(amount: 60),
        ids: [0x0967, 0x01C8],
        lines: ["account currency 9 is now 60"],
        warnings: 0,
        errors: 0,
        held_after: 60,
      ),
      AccountRow(
        why: "a total of 0",
        held: 60,
        after: 0,
        answer: store.CurrencySet(amount: 0),
        ids: [0x0967, 0x01C8],
        lines: ["account currency 9 is now 0"],
        warnings: 0,
        errors: 0,
        held_after: 0,
      ),
      AccountRow(
        why: "ItemsNotSaved: the warning and the not-set line, the snapshot kept (a second sitting held an older total)",
        held: 15,
        after: 60,
        answer: store.ItemsNotSaved,
        ids: [0x01C8],
        lines: ["!currency account 9 was not set"],
        warnings: 1,
        errors: 0,
        held_after: 15,
      ),
      AccountRow(
        why: "SaveRefused: the error and the not-set line, the snapshot kept",
        held: 15,
        after: 60,
        answer: store.SaveRefused(
          constraint: "account_currency_amount_is_not_negative",
        ),
        ids: [0x01C8],
        lines: ["!currency account 9 was not set"],
        warnings: 0,
        errors: 1,
        held_after: 15,
      ),
    ],
    fn(row) {
      let state =
        holding_account_total(state: entered.character, total: row.held)
      let #(asked, outs) =
        driver.steps(state:, rules:, messages: [set(row.after)])
      assert list.last(outs)
        == Ok(account_currency_ask(
          state:,
          rules:,
          held: row.held,
          after: row.after,
        ))
        as {
          row.why
          <> ": the line asks the store with the total the snapshot holds"
        }
      assert written(outs) == [] as "nothing is written until the answer"
      let #(answered, outs) =
        driver.steps(state: asked, rules:, messages: [
          character_message.Answered(
            outcome: character_ask.Answered(answer: store.ForItems(
              answer: row.answer,
            )),
          ),
        ])
      assert cast_support.ids(frames: written(outs)) == row.ids as row.why
      assert lines(written(outs)) == row.lines as row.why
      assert logged(outs, LogWarning) == row.warnings as row.why
      assert logged(outs, LogError) == row.errors as row.why
      assert !list.any(outs, fn(out) {
        case out {
          character_out.Ends(..) | Ask(..) -> True
          _ -> False
        }
      })
        as "the connection goes on in the world"
      case row.answer {
        store.CurrencySet(amount:) -> {
          let assert [frame] =
            list.filter(written(outs), fn(frame) {
              frame.message_id == account_currency_set.message_id
            })
            as "one 0x0967"
          assert account_currency_set.decode(frame.body)
            == Ok(AccountCurrencySet(
              account_currency_type_id: 9,
              total: amount,
              signature_bonus: 0,
              field_4: 0,
            ))
            as "the id, the total the store answered and both bonus words 0 (the client reads 0 as none)"
        }
        _ -> Nil
      }
      let #(_, next) = driver.steps(state: answered, rules:, messages: [set(1)])
      assert list.last(next)
        == Ok(account_currency_ask(
          state:,
          rules:,
          held: row.held_after,
          after: 1,
        ))
        as { row.why <> ": the next ask holds the total the answer left" }
    },
  )
}

/// A character currency and an account currency of one number are two currencies: AccountCurrencyType
/// 9 and CurrencyType 9 are both rows of their client tables, each with its own total.
pub fn a_character_currency_and_an_account_currency_of_one_number_ask_for_different_totals_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = Rules(..rules, dev_commands: True)
  let state =
    holding_account_total(
      state: State(
        ..entered.character,
        currencies: currency.with_amount(
          currencies: entered.character.currencies,
          currency_type_id: 9,
          total: 30,
        ),
      ),
      total: 15,
    )
  let answered = fn(state, answer) {
    driver.steps(state:, rules:, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(answer: store.ForItems(answer:)),
      ),
    ]).0
  }
  let totals = fn(state: State) {
    #(
      currency.held(currencies: state.currencies, currency_type_id: 9),
      account_currency.held(
        account_currencies: state.account_currencies,
        account_currency_type_id: 9,
      ),
    )
  }
  assert totals(state) == #(30, 15)
    as "the player holds 30 and 15 of the number 9"
  let #(asked, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.CurrencySet(currency_type_id: 9, amount: 60),
    ])
  assert list.last(outs)
    == Ok(Ask(
      request: store.Items(store.SetCurrency(
        account_id: rules.account_id,
        character_id: state.character_id,
        session_epoch: state.saves.session_epoch,
        currency_type_id: 9,
        held: 30,
        after: 60,
      )),
      kind: character_ask.Granting(grant: dev_command.Grant(
        currency_type_id: 9,
        held: 30,
      )),
    ))
    as "!currency 9 60 asks the character's currency, with the character's total as held"
  assert totals(answered(asked, store.CurrencySet(amount: 60))) == #(60, 15)
    as "and changes the character's total only"
  let #(asked, outs) =
    driver.steps(state:, rules:, messages: [
      character_message.AccountCurrencySet(
        account_currency_type_id: 9,
        total: 60,
      ),
    ])
  assert list.last(outs)
    == Ok(account_currency_ask(state:, rules:, held: 15, after: 60))
    as "!currency account 9 60 asks the account's currency, with the account's total as held"
  assert totals(answered(asked, store.CurrencySet(amount: 60))) == #(30, 60)
    as "and changes the account's total only"
}

// ---- dev_command_rows_2: the store's answer to an `!item` ----

/// The store's answer to a given timed item: the 0x111 with the item's whole lifetime and one
/// line, no credit frame because the credits did not change, the item expiry timer started for
/// the lifetime, and the next given item goes to the next free slot.
pub fn dev_command_rows_2_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = driver.a_player_with(quests: [])
  let rules = Rules(..rules, dev_commands: True)
  let expires = Some(item_expiry_support.unix_at(after_ms: 30 * 60_000))
  let give =
    character_message.ItemsGiven(
      facts: facts_support.none(),
      item2_id: Item2Id(37_649),
      count: 1,
      logged_as: "dev command !item 37649",
    )
  let #(asked, outs) =
    driver.steps(state: entered.character, rules:, messages: [give])
  let assert Ok(Ask(
    request: store.Items(store.BuyFromVendor(make:, cost:, item2_id:, ..)),
    ..,
  )) = list.last(outs)
    as "the command asks the store to make the stack"
  assert make
    == [
      store.NewStack(
        location: 1,
        bag_index: 0,
        stack_count: 1,
        words: store.ItemWords(
          ..store.plain_words,
          charges: 1,
          expires_at_unix_ms: expires,
        ),
      ),
    ]
    as "Item2 37649 runs out 30 minutes after it is made (expirationTimeMinutes 30)"
  assert cost == 0 && item2_id == Item2Id(37_649)
  let made =
    item_expiry_support.held(
      guid: 900,
      item2: 37_649,
      location: 1,
      bag_index: 0,
      count: 1,
      expires_at_unix_ms: expires,
    )
  let #(answered, outs) =
    driver.steps(state: asked, rules:, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(
          answer: store.ForItems(store.Bought(amount: 0, made: [made])),
        ),
      ),
    ])
  assert cast_support.ids(frames: written(outs)) == [0x0111, 0x01C8]
    as "the stack's 0x111 and one line, and no 0x919: the credits did not change"
  assert lines(written(outs)) == ["gave 1 x Item2 37649"]
  let assert [added] =
    list.filter(written(outs), fn(frame) {
      frame.message_id == item_added.message_id
    })
  let assert Ok(added) = item_added.decode(added.body)
  assert #(added.held_item.item.item_guid, added.held_item.item.time_left_ms)
    == #(900, 1_800_000)
    as "opcode.0x111.time_left: the new item is sent with its whole lifetime"
  assert list.contains(
    outs,
    character_out.MovesDeadline(
      timer: character_out.OfItems,
      move: deadline_timer.StartDeadlineTimer(after_ms: 1_800_000),
    ),
  )
    as "the timed item starts the item expiry timer for its lifetime"
  assert list.contains(answered.items, made)
    as "the character holds the new stack"
  let #(_, next) = driver.steps(state: answered, rules:, messages: [give])
  let assert Ok(Ask(
    request: store.Items(store.BuyFromVendor(make: [second], ..)),
    ..,
  )) = list.last(next)
    as "the next item is asked for"
  assert second.bag_index == 1
    as "the character holds the new stack in slot 0, so the next one goes to slot 1"
  assert logged(outs, LogInfo) == 0
  a_quest_done_by_command_is_completed_in_the_log_and_told_as_state_3()
  the_last_other_required_objective_completes_the_hidden_one_then_achieves_the_quest()
}

/// Quest 6296 (Nature's Uprising) holds objectives 9658 (made a kill of the Beast, Creature2
/// 73464, count 1), 9659 (done) and 16132 (type 5, flags 8, data 0: hidden, completed by the
/// server once the others are). The kill that completes the last other required objective is
/// written as 0x361 for its objective, 0x361 for the hidden one at 1 of 1, then 0x35C state 2
/// (`opcode.0x361`, `opcode.0x35c`; `objective_hidden_test` for the rule).
fn the_last_other_required_objective_completes_the_hidden_one_then_achieves_the_quest() -> Nil {
  use tables <- fixture_tables.changed(table: "QuestObjective", id: 9658, with: [
    #("type", planted_table.Integer(2)),
    #("data", planted_table.Integer(73_464)),
    #("count", planted_table.Integer(1)),
  ])
  let #(entered, rules) =
    driver.a_player_in(tables:, level: 1, quests: [
      quest_support.active(
        quest_id: 6296,
        state: 1,
        placeholder: 0,
        tracked: False,
        done_mask: 2,
        progress: [0, 4, 0],
      ),
    ])
  let #(_, outs) =
    driver.steps(state: entered.character, rules:, messages: [
      character_message.Event(
        from: entered.unit.address,
        facts: facts_support.none(),
        event: character_message.Killed(credit: Credit(
          unit_id: 7,
          creature_id: Creature2Id(73_464),
          faction_id: Faction2Id(0),
          level: 1,
          place: place_support.live_character_place(),
          corpse_for_ms: 60_000,
          share: kill_credit_support.paid_in_full(),
          checklist_index: 0,
        )),
      ),
    ])
  assert list.filter(written(outs), fn(frame) {
      frame.message_id == 0x0361 || frame.message_id == 0x035C
    })
    |> list.map(fn(frame) { #(frame.message_id, frame.body) })
    == [
      message_support.quest_progress_frame(quest: 6296, index: 0, progress: 1),
      message_support.quest_progress_frame(quest: 6296, index: 2, progress: 1),
      message_support.quest_state_frame(quest: 6296, state: 2),
    ]
    as "opcode.0x361 for the kill's objective, then 0x361 for the hidden objective at 1 of 1, then 0x35c state 2"
}

/// `!quest N done` completes the quest in the character's own log at the tests' clock
/// (2025-04-24 20:26:40 UTC, the FILETIME 133,900,000,000,000,000), tells the client state 3
/// (`opcode.0x35c.complete_unheld`: the client takes it for a quest with no log entry) before
/// one System line, and moves the quest deadline timer with the log: Quest2 2910 holds a limit
/// of 30000 ms, so its running timer is cancelled.
fn a_quest_done_by_command_is_completed_in_the_log_and_told_as_state_3() -> Nil {
  let now_ms = 1_745_526_400_000
  list.each(
    [
      #(
        [],
        5972,
        False,
        "a quest with no entry: the client takes state 3 for it",
      ),
      #(
        [quest_support.timed(2910, progress: [0], quest_ms_left: 0)],
        2910,
        True,
        "Quest2 2910's limit is 30000 ms: the entry's running deadline timer is cancelled with the quest completed",
      ),
      #(
        [quest_turn_in_support.achieved(quest_id: 10_520)],
        10_520,
        False,
        "an Achieved quest a creature receives is completed in the log as well",
      ),
    ],
    fn(row) {
      let #(held, quest_id, cancels_timer, why) = row
      let #(entered, rules) =
        driver.a_player_in(
          tables: character_tables.shared(),
          level: 1,
          quests: held,
        )
      let rules = Rules(..rules, dev_commands: True)
      let #(after, outs) =
        driver.steps(state: entered.character, rules:, messages: [
          character_message.QuestDone(facts: facts_support.none(), quest_id:),
        ])
      assert cast_support.ids(frames: written(outs)) == [0x035C, 0x01C8] as why
      let assert [quest_state_frame, _] = written(outs)
      assert quest_state.decode(quest_state_frame.body)
        == Ok(quest_state.QuestState(quest_id:, state: 3, objective_id: 0))
        as why
      assert lines(written(outs))
        == ["quest " <> int.to_string(quest_id) <> " completed"]
        as why
      assert list.filter(outs, fn(out) {
          case out {
            character_out.MovesDeadline(timer: character_out.OfQuests, ..) ->
              True
            _ -> False
          }
        })
        == case cancels_timer {
          True -> [
            character_out.MovesDeadline(
              timer: character_out.OfQuests,
              move: deadline_timer.CancelDeadlineTimer,
            ),
          ]
          False -> []
        }
        as why
      assert quest_log.rows(log: after.quests, now_ms:)
        == [quest_support.completed(quest_id, at: now_ms / 1000)]
        as "the log holds the quest Completed at now, and nothing else"
    },
  )
}
