//// The character rule's answer to the client's 0x0597 (the Design): the lookup is one ask
//// of the store, the 0x0599 is written from the row the store found and from whether the
//// registry holds the character, and a request that names no character this realm holds is
//// answered not found with result 1. Expected values come from `opcode.0x597` and `opcode.0x599`
//// (the layouts the generated codecs hold) and from the choices each test names.

import character/quest/quest_turn_in_support
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{Answered, Informing}
import genesis_prime/character/character_name
import genesis_prime/character/character_out.{
  type Out, Ask, Draw, Ends, Online, StopsWaiting,
}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/character_info_full_answer.{
  CharacterInfoFullAnswer,
}
import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest,
}
import genesis_prime/data/world/start_place
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/registry
import genesis_prime/platform/step/step.{LogError}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import platform/socket/registry_support
import support/character_info_support as info_support
import support/character_rule_driver_support as driver
import support/event_wait
import support/facts_support
import tools/owned_test

/// The id of the character the tests look up.
const looked_up_id = 4242

/// The row the store answers for the looked-up character: a medic of the Dominion's faction 166
/// unless a test says another.
fn stored(name name: String, faction faction: Int) -> store.CharacterInfo {
  info_support.row(
    character_id: looked_up_id,
    name:,
    faction_id: faction,
    class_id: 4,
    path: 2,
    level: 9,
  )
}

/// Every kind the 4-bit field of the request can hold, 0 to 15.
fn all_kinds() -> List(Int) {
  int.range(from: 0, to: 16, with: [], run: fn(kinds, kind) { [kind, ..kinds] })
  |> list.reverse
}

/// The client's lookup of the stored character, of this kind, in this server's realm.
fn asked_of(kind kind: Int) -> CharacterInfoRequest {
  info_support.request(
    kind:,
    realm: info_support.realm(),
    character_id: looked_up_id,
  )
}

/// The ask the rule makes for a lookup in this realm: one read of the character's row, held as
/// the kind `Informing`.
fn the_ask(asked asked: CharacterInfoRequest) -> Out {
  Ask(
    request: store.Info(
      request: store.ReadInfo(character_id: store.character_id(
        number: asked.character_id,
      )),
    ),
    kind: Informing(asked:),
  )
}

/// The character after the rule took `asked` and asked the store, which the step must do
/// and nothing else.
fn asking(
  state state: State,
  rules rules: Rules,
  asked asked: CharacterInfoRequest,
) -> State {
  let #(asking, outs) =
    info_support.informed(
      state:,
      rules:,
      asked:,
      own_realm: info_support.realm(),
    )
  assert outs == [the_ask(asked:)]
    as "a lookup in this realm asks the store for the character's row, and nothing else"
  assert asking.asking == Some(Informing(asked:))
    as "the character holds the lookup as the ask in flight"
  asking
}

/// The 0x0599 the rule writes for a lookup of `row` once the store found it and the registry
/// said whether the character is `online`: the three steps in the order the shell takes them.
fn found_and_presented(
  state state: State,
  rules rules: Rules,
  asked asked: CharacterInfoRequest,
  row row: store.CharacterInfo,
  online online: Bool,
) -> #(State, List(Out)) {
  let held = asking(state:, rules:, asked:)
  let #(found, outs) =
    info_support.answered(state: held, rules:, answer: store.InfoFound(row))
  assert outs == [Online(row:, asked:)]
    as "a row found asks the shell whether the character is online, and writes nothing yet"
  assert found.asking == None as "the store's answer ends the ask"
  info_support.present(state: found, rules:, row:, asked:, online:)
}

// ---- 3. a found character that is online ----

pub fn found_online_character_is_answered_in_a_0x599_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  let row = stored(name: "Zed Qu", faction: driver.player_faction)
  let #(_, outs) =
    found_and_presented(
      state: player.character,
      rules:,
      asked: asked_of(kind: 1),
      row:,
      online: True,
    )
  let assert [answer] = info_support.written_answers(outs:)
    as "one 0x0599 answers the lookup"
  // `opcode.0x599`: result 0 is found; the flag after the faction is the first-of-the-session
  // flag, 1 for every found character (this server's choice); the offline flag is 0 online.
  assert answer
    == CharacterInfoFullAnswer(
      result: 0,
      realm: info_support.realm(),
      character_id: looked_up_id,
      name: "Zed Qu",
      faction: driver.player_faction,
      online: 1,
      path: 2,
      class: 4,
      level: 9,
      offline_flag: 0,
      last_online_days: answer.last_online_days,
    )
    as "the answer carries the stored row and the online flags"
  // `opcode.0x599.last_online`: a float of 0 or more leaves the last-online time 0.
  assert info_support.days_of(answer:) >=. 0.0
    as "an online character's last-online float is 0 or more"
}

// ---- 4. a found character that is offline ----

pub fn found_offline_character_is_answered_with_a_negative_float_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  let row = stored(name: "Abe Cd", faction: driver.player_faction)
  let #(_, outs) =
    found_and_presented(
      state: player.character,
      rules:,
      asked: asked_of(kind: 1),
      row:,
      online: False,
    )
  let assert [answer] = info_support.written_answers(outs:)
    as "one 0x0599 answers the lookup"
  assert answer.result == 0 as "an offline character is found"
  assert answer.online == 1 as "the first flag is 1 for every found character"
  assert answer.offline_flag == 1
    as "an offline character carries the offline flag"
  // `opcode.0x599.last_online`: below 0 it is that many days ago, and a float of 0 or more
  // draws the character online, so an offline one needs a negative float. The value itself is
  // a marked guess, since the store keeps no logout time.
  assert info_support.days_of(answer:) <. 0.0
    as "an offline character's last-online float is below 0"
  assert answer.name == "Abe Cd" as "the stored name is sent"
}

// ---- 5. an unknown character, for every kind the wire allows ----

pub fn unknown_character_is_answered_not_found_for_every_kind_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  // `opcode.0x598`: the kind is 4 bits, 0 to 15; the server answers all of them, kinds 2 and 3
  // included, because the answer does not depend on the kind.
  list.each(all_kinds(), fn(kind) {
    let asked = asked_of(kind:)
    let held = asking(state: player.character, rules:, asked:)
    let #(done, outs) =
      info_support.answered(state: held, rules:, answer: store.InfoNotFound)
    let why = "kind " <> int.to_string(kind)
    let assert [answer] = info_support.written_answers(outs:)
      as { why <> ": one 0x0599 answers an unknown character" }
    assert answer.result == 1 as { why <> ": result 1 is not found" }
    assert answer.realm == info_support.realm()
      as { why <> ": the answer names the realm asked" }
    assert answer.character_id == looked_up_id
      as { why <> ": the answer names the character asked" }
    assert answer.name == "" as { why <> ": no name is sent" }
    assert !list.any(outs, fn(out) {
      case out {
        Online(..) -> True
        _ -> False
      }
    })
      as { why <> ": nothing is found, so the registry is not asked" }
    assert done.asking == None as { why <> ": the ask ended" }
  })
}

// ---- 7. a character of the other faction ----

pub fn other_faction_character_is_answered_like_any_other_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  // The asker is of faction 166; the client's readers carry the stored faction as it is, and no
  // rule the client holds hides a character of the other faction.
  let other = 167
  assert other != driver.player_faction as "the row is of the other faction"
  list.each([driver.player_faction, other], fn(faction) {
    let row = stored(name: "Zed Qu", faction:)
    let #(_, outs) =
      found_and_presented(
        state: player.character,
        rules:,
        asked: asked_of(kind: 1),
        row:,
        online: True,
      )
    let assert [answer] = info_support.written_answers(outs:)
      as "one 0x0599 answers the lookup"
    assert answer.result == 0
      as "the asker's faction does not make the character not found"
    assert answer.faction == faction as "the stored faction is sent as it is"
  })
}

// ---- 8. a request for another realm ----

pub fn request_for_another_realm_is_not_found_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  // This server holds one realm; a character of another realm has no row here, so no ask is made.
  list.each([0, 4, 6, 16_383], fn(realm) {
    assert realm != info_support.realm() as "the request names another realm"
    let asked =
      info_support.request(kind: 1, realm:, character_id: looked_up_id)
    let #(after, outs) =
      info_support.informed(
        state: player.character,
        rules:,
        asked:,
        own_realm: info_support.realm(),
      )
    assert !list.any(outs, fn(out) {
      case out {
        Ask(..) -> True
        _ -> False
      }
    })
      as "a request for another realm asks the store nothing"
    let assert [answer] = info_support.written_answers(outs:)
      as "one 0x0599 answers the request"
    assert answer.result == 1 as "the character is not found"
    assert answer.realm == realm as "the answer names the realm asked"
    assert answer.character_id == looked_up_id
      as "the answer names the character asked"
    assert after.asking == None as "no ask is held"
  })
}

// ---- 9. a stored name the answer cannot hold ----

pub fn stored_name_over_32_units_is_not_sent_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  // The client reads a name of at most 32 units (`0x1400a2eb0`); the codec writes no more. A
  // stored name over it is not cut: the character is answered not found and the row is logged.
  let held = asking(state: player.character, rules:, asked: asked_of(kind: 1))
  let at_the_limit = stored(name: string.repeat("a", 32), faction: 166)
  let #(_, outs) =
    info_support.answered(
      state: held,
      rules:,
      answer: store.InfoFound(at_the_limit),
    )
  assert outs == [Online(row: at_the_limit, asked: asked_of(kind: 1))]
    as "a name of 32 units is sent: the registry is asked"
  let over = stored(name: string.repeat("a", 33), faction: 166)
  let #(_, outs) =
    info_support.answered(state: held, rules:, answer: store.InfoFound(over))
  let assert [answer] = info_support.written_answers(outs:)
    as "a name of 33 units is answered at once, with one 0x0599"
  assert answer.result == 1 as "the character is answered not found"
  assert answer.name == "" as "no name is sent"
  assert answer.character_id == looked_up_id
    as "the answer names the character asked"
  let assert [warning] = driver.warnings(outs:)
    as "the row that cannot be sent is logged once"
  assert string.contains(warning, "4242") as "the warning names the character"
  assert !list.any(outs, fn(out) {
    case out {
      Online(..) -> True
      _ -> False
    }
  })
    as "a character that is not sent is not looked up in the registry"
}

// ---- 10. the asker's own character ----

pub fn lookup_about_the_askers_own_character_is_online_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  let own = player.character
  let own_id = store.character_id_number(own.character_id)
  let name = own.loaded.name
  // The asker's own character is asked like any other: the store reads its row and the shell
  // looks the row's name up in the registry.
  let asked =
    info_support.request(
      kind: 1,
      realm: info_support.realm(),
      character_id: own_id,
    )
  let held = asking(state: own, rules:, asked:)
  let row =
    info_support.row(
      character_id: own_id,
      name:,
      faction_id: driver.player_faction,
      class_id: 4,
      path: 0,
      level: 3,
    )
  let #(_, outs) =
    info_support.answered(state: held, rules:, answer: store.InfoFound(row))
  assert outs == [Online(row:, asked:)]
    as "the own character's row goes to the registry like any other"
  // The registry holds a character that joined the group of its folded name, and the shell reads
  // it by `find_named`; the character leaves the group when its connection leaves the world.
  let scope = registry_support.started()
  let group = step.CharacterNamed(folded_name: character_name.fold(name:))
  assert registry.find_named(scope, character_name.fold(name:)) == Error(Nil)
    as "no connection holds the name before the character joins"
  registry.join_group(scope, group)
  let assert Ok(_) = registry.find_named(scope, character_name.fold(name:))
    as "a character in the world is found by its folded name"
  registry.leave_group(scope, group)
  event_wait.until("the registry dropped the leave", fn() {
    registry.find_named(scope, character_name.fold(name:)) == Error(Nil)
  })
}

// ---- 12. how each ending of the ask goes on ----

pub fn informing_ask_outcomes_table_test() -> Nil {
  use <- owned_test.run(10_000)
  let asked = asked_of(kind: 1)
  let kind = Informing(asked:)
  // The store's own answers are read, found or not.
  let row = stored(name: "Zed Qu", faction: 166)
  list.each([store.InfoFound(row), store.InfoNotFound], fn(answer) {
    assert character_ask.next(
        kind:,
        outcome: Answered(answer: store.ForInfo(answer:)),
      )
      // The table carries the request with the answer, so the rule that reads it never matches
      // the kind again.
      == character_ask.ReadStore(
        reading: character_ask.ForInfo(character_ask.ReadInfo(asked:, answer:)),
      )
      as "the store's answer of the info is read"
  })
  // The client never asks again (`opcode.0x597.no_answer`), so an ask that ends with no answer
  // ends the connection with reason 8, and the end saves the place: nothing is written.
  let lost = [
    #("no answer in time", character_ask.NoAnswerInTime, "no answer in time"),
    #("the store not running", character_ask.NotRunning, "not running"),
    #(
      "the store ended before it answered",
      character_ask.EndedBeforeAnswer,
      "ended before it answered",
    ),
    #(
      "the store unavailable",
      Answered(answer: store.Unavailable),
      "unavailable",
    ),
  ]
  list.each(lost, fn(row) {
    let #(name, outcome, cause) = row
    let assert character_ask.Ended(character_ask.Lost(text:)) =
      character_ask.next(kind:, outcome:)
      as { name <> " is lost" }
    assert string.contains(text, cause)
      as { name <> ": the line says what went wrong" }
  })
  // An answer of another group, or from another process, is a bug of the server, not a lost
  // answer: the connection ends the same way and the line says so.
  let not_asked = [
    #(
      "an answer of the binds",
      Answered(answer: store.ForBind(store.BindSaved)),
    ),
    #(
      "an answer of the items",
      Answered(answer: store.ForItems(store.ItemsSaved)),
    ),
    #("an answer of the map", character_ask.Mapped(answer: map_message.Left)),
    #("an answer of another process", character_ask.Misdirected),
  ]
  list.each(not_asked, fn(row) {
    let #(name, outcome) = row
    let assert character_ask.Ended(character_ask.NotAsked(..)) =
      character_ask.next(kind:, outcome:)
      as { name <> " is none the lookup asked for" }
  })
  // The server stopping ends the wait with no end of the connection by the ask.
  assert character_ask.next(kind:, outcome: character_ask.StoppedWaiting)
    == character_ask.Ended(character_ask.Stopped)
    as "a stop ends the wait"
  assert character_ask.end_saves(kind:)
    as "the end of the connection saves the place while the lookup is out"
  // The rule's outs for each row: the connection ends, a stop stops waiting, nothing is written.
  let #(player, rules) = driver.a_medic_at(level: 3)
  let ends = [
    character_ask.NoAnswerInTime,
    character_ask.NotRunning,
    character_ask.EndedBeforeAnswer,
    Answered(answer: store.Unavailable),
    Answered(answer: store.ForBind(store.BindSaved)),
    character_ask.Misdirected,
  ]
  list.each(ends, fn(outcome) {
    let held = asking(state: player.character, rules:, asked:)
    let #(_, outs) =
      character_rule.step(
        state: held,
        rules:,
        now: world_entry_support.now(),
        message: character_message.Answered(outcome:),
      )
    let assert [Ends(level: LogError, text:)] = outs
      as "a lookup that ends with no answer to read ends the connection with an error"
    assert text != "" as "the end says why"
  })
  let held = asking(state: player.character, rules:, asked:)
  let #(_, outs) =
    character_rule.step(
      state: held,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Answered(outcome: character_ask.StoppedWaiting),
    )
  assert outs == [StopsWaiting] as "a stop during a lookup stops the wait"
}

// ---- 18. a map change or the unit's death behind a lookup ----

pub fn map_change_or_unit_death_behind_a_lookup_is_handled_after_the_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = driver.a_medic_at(level: 3)
  let unit = player.unit.address
  let there =
    start_place.moved(
      place: player.unit.entered_at,
      x: 500.0,
      y: start_place.y(player.unit.entered_at),
      z: start_place.z(player.unit.entered_at),
    )
  let rows = [
    #(
      "a map change",
      character_message.MapChange(
        from: unit,
        move: character_message.Move(
          place: there,
          health: None,
          told: Some("moved"),
          kind: character_message.Ordered,
        ),
      ),
    ),
    #("the unit's death", driver.unit_ended(unit)),
  ]
  list.each(rows, fn(row) {
    let #(name, message) = row
    // What the input does with no lookup before it.
    let #(_, plain) =
      driver.steps(state: player.character, rules:, messages: [message])
    assert plain != [] as { name <> " does something with no lookup before it" }
    // The shell takes nothing while a lookup is out, so the input is taken after the answer and
    // the 0x0599, and the lookup leaves no mark on the state it meets.
    let #(after, _) =
      found_and_presented(
        state: player.character,
        rules:,
        asked: asked_of(kind: 1),
        row: stored(name: "Zed Qu", faction: 166),
        online: True,
      )
    assert after.asking == None
      as { name <> ": no ask is held after the lookup" }
    let #(_, outs) = driver.steps(state: after, rules:, messages: [message])
    assert outs == plain
      as { name <> " behind a lookup is handled as it is with none" }
  })
}

// ---- 22. a quest completing around a lookup ----

pub fn lookup_while_a_quest_is_completing_leaves_it_alone_test() -> Nil {
  use <- owned_test.run(10_000)
  use tables <- quest_turn_in_support.with_changes(changes: [
    quest_turn_in_support.unreceived_5859(),
  ])
  let #(player, rules) =
    driver.a_player_in(tables:, level: 4, quests: [
      quest_turn_in_support.achieved(quest_id: 5859),
    ])
  let facts = facts_support.none()
  // The character owes the completion of quest 5859 (`completing`), which the end of an input
  // takes only when no ask is out.
  let owing = character.State(..player.character, completing: [5859])
  let held = asking(state: owing, rules:, asked: asked_of(kind: 1))
  assert held.completing == [5859]
    as "the lookup leaves the owed quest on the list"
  let #(waiting, outs) =
    driver.steps(state: held, rules:, messages: [
      character_message.Completing(facts:),
    ])
  assert outs == []
    as "the end of the lookup's input takes no quest: an ask is out"
  assert waiting.completing == [5859] as "the quest waits for the lookup"
  let row = stored(name: "Zed Qu", faction: 166)
  let #(found, outs) =
    info_support.answered(state: waiting, rules:, answer: store.InfoFound(row))
  assert outs == [Online(row:, asked: asked_of(kind: 1))]
    as "the answer goes on to the registry"
  let #(presented, outs) =
    info_support.present(
      state: found,
      rules:,
      row:,
      asked: asked_of(kind: 1),
      online: True,
    )
  assert list.length(info_support.written_answers(outs:)) == 1
    as "the 0x0599 is written"
  assert presented.completing == [5859]
    as "the lookup's answer does not take the quest either"
  // The next end of an input completes the quest, as it does with no lookup.
  let #(completing, outs) =
    driver.steps(state: presented, rules:, messages: [
      character_message.Completing(facts:),
    ])
  let #(completing, outs) = case outs {
    [Draw(count:)] ->
      driver.steps(state: completing, rules:, messages: [
        character_message.Drawn(entropy: <<0:size(count * 8)>>),
      ])
    _ -> #(completing, outs)
  }
  let assert [Ask(kind: character_ask.TurningIn(seq: None, ..), ..)] = outs
    as "the quest owed before the lookup asks the store after it"
  assert completing.completing == []
    as "the quest is taken off the list when its ask is made"
}
