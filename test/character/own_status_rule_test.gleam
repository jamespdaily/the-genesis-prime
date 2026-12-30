//// The player's own status through the character's rule: the client's 0x3A7, 0x3B7, 0x39B,
//// 0x3AC, 0x39E and 0xB8, the saves and the store's answers, what a map change and a camp keep,
//// what a play sends and the refusal of a friend request. Expected values come from these
//// places.
//// - `opcode.0x3a7`, `0x1405e1540`: the client sends its state in 3 bits and asks again every
////   800 ms while the server's differs; state 4 is one the client has not been told yet, and it
////   takes the server's then.
//// - `0x1405df560`, `0x1405dd5a0.start_state`: each play of the client starts with no reply
////   texts, fills the defaults in and sends both (0x3B7) before the first change of state.
//// - `0x1403e0b60.account_rules`: the bounds of the reply texts (rule 7), the display name
////   (rule 18) and the public note (rule 20).
//// - `0x1405df1b0`, `0x1405df280`: the client's own results for a note (33) and a name (33)
////   its rules refuse; `lua.FriendshipLib.FriendshipResult`: 26, 33, 37 and 39.
//// - `opcode.0x39c`, `opcode.0x3ad`, `opcode.0xfe`, `opcode.0x3a5`: the answers of a saved name,
////   note, block and stranger flag; `opcode.0x3a6`, `opcode.0xfe.start`: what a play sends.
//// - The states kept and the values saved are the game rule the step states: away is held for
////   the play only, busy and invisible are kept over a login (a marked guess).

import bots/bot_frames
import character/world_entry_support
import genesis_prime/character/character.{State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{Invited}
import genesis_prime/character/character_rule
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/friendship/own_status
import genesis_prime/character/guild/guild
import genesis_prime/character/message as character_message
import genesis_prime/data/message/account_presence
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/friendship_presence.{
  Available, Away, Busy, Invisible,
}
import genesis_prime/data/message/friendship_status.{FriendshipStatus}
import genesis_prime/data/message/guild_nameplate_change
import genesis_prime/data/message/guild_operation
import genesis_prime/data/message/guild_operation_request.{GuildOperationRequest}
import genesis_prime/data/message/guild_result
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{GuildId}
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/friendship/friend_tell
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import support/character_tables
import support/friend_invite_support as invites_support
import support/friendship_support
import support/guilds_rule_support as guilds
import support/message_support
import support/own_status_support as support
import tools/owned_test

pub fn a_state_is_echoed_as_asked_and_saved_only_when_it_lasts_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = friendship_support.a_player()
  let stored = fn(presence, busy_reply) {
    store.AccountSocial(..support.social(), presence:, busy_reply:)
  }
  let busy = stored(Busy, Some("Later"))
  // (what, held now, the row, the state asked, the state echoed, the row the save writes,
  // whether it is logged)
  [
    #("available again", Available, stored(Available, None), 0, 0, [], False),
    #("away", Available, stored(Available, None), 1, 1, [], False),
    #(
      "busy",
      Available,
      stored(Available, None),
      2,
      2,
      [#(Busy, Some("Later"))],
      False,
    ),
    #(
      "invisible",
      Available,
      stored(Available, None),
      3,
      3,
      [#(Invisible, None)],
      False,
    ),
    #("available over busy", Busy, busy, 0, 0, [#(Available, None)], False),
    #("busy again", Busy, busy, 2, 2, [], False),
    #("away over busy keeps the row", Busy, busy, 1, 1, [], False),
    #("not told yet", Busy, busy, 4, 2, [], False),
    #("five", Busy, busy, 5, 2, [], True),
    #("six", Away, busy, 6, 1, [], True),
    #("seven", Available, stored(Available, None), 7, 0, [], True),
  ]
  |> list.each(fn(row) {
    let #(what, now, held, number, echoed, saved, logged) = row
    let state = support.holding(state:, now:, stored: held)
    let #(after, outs) =
      support.asked(state:, rules:, asked: support.presence(number))
    let assert [
      character_out.ToLink(link_message.Settled(seq: 1, frames: [])),
      ..
    ] = outs
      as { what <> ": settled before any ask" }
    assert friendship_support.written(outs)
      == [support.presence_frame(rules, echoed)]
      as { what <> ": the state is echoed once" }
    assert support.kept(outs) == saved as { what <> ": what is saved" }
    assert { driver.warnings(outs:) != [] } == logged as { what <> ": the log" }
    assert account_presence.message_id == 0x3AA
    assert after.status.presence
      == case echoed {
        0 -> Available
        1 -> Away
        2 -> Busy
        _ -> Invisible
      }
      as { what <> ": the state held" }
  })
}

pub fn replies_are_saved_only_while_busy_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = friendship_support.a_player()
  let entered =
    support.holding(state:, now: Available, stored: support.social())
  let typed = support.replies(away: "Gone", busy: "Later")

  // While available the texts are held and nothing is written.
  let #(held, outs) = support.asked(state: entered, rules:, asked: typed)
  assert support.saves(outs) == [] && friendship_support.written(outs) == []
  assert held.status.away_reply == Some("Gone")
    && held.status.busy_reply == Some("Later")

  // Going busy writes the state and the text in one save.
  let #(busy, outs) =
    support.asked(state: held, rules:, asked: support.presence(2))
  assert support.kept(outs) == [#(Busy, Some("Later"))]
  let #(busy, _) =
    support.answered(state: busy, rules:, answer: store.OwnStatusSaved)

  // A changed busy text is written at once, the same text is not.
  let #(changed, outs) =
    support.asked(
      state: busy,
      rules:,
      asked: support.replies(away: "Gone", busy: "Back soon"),
    )
  assert support.kept(outs) == [#(Busy, Some("Back soon"))]
  assert friendship_support.written(outs) == []
  let #(changed, _) =
    support.answered(state: changed, rules:, answer: store.OwnStatusSaved)
  let #(_, outs) =
    support.asked(
      state: changed,
      rules:,
      asked: support.replies(away: "Elsewhere", busy: "Back soon"),
    )
  assert support.saves(outs) == []

  // Available ends the stored busy text.
  let #(_, outs) =
    support.asked(state: changed, rules:, asked: support.presence(0))
  assert support.kept(outs) == [#(Available, None)]

  // The client's own defaults before an idle away are not written.
  let #(idle, outs) =
    support.asked(
      state: entered,
      rules:,
      asked: support.replies(
        away: "Currently away from keyboard.",
        busy: "Do not disturb.",
      ),
    )
  assert support.saves(outs) == []
  let #(_, outs) =
    support.asked(state: idle, rules:, asked: support.presence(1))
  assert support.saves(outs) == []
}

pub fn each_text_follows_its_client_rule_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = friendship_support.a_player()
  let state =
    support.holding(
      state:,
      now: Available,
      stored: store.AccountSocial(..support.social(), public_note: "old"),
    )
  let units = fn(count) { string.repeat("a", count) }
  // A pair of surrogates, two units.
  let pair = "\u{1F600}"

  // The replies take 1 to 499 units each; a refused one changes nothing and is told 37 with
  // the text as sent.
  [
    #("none", "", False),
    #("one", units(1), True),
    #("499", units(499), True),
    #("500", units(500), False),
    #("499 units of pairs and a letter", string.repeat(pair, 249) <> "a", True),
    #("500 units of pairs", string.repeat(pair, 250), False),
    #("a line break", "a\nb", False),
  ]
  |> list.each(fn(row) {
    let #(what, text, fits) = row
    [
      support.replies(away: text, busy: "b"),
      support.replies(away: "a", busy: text),
    ]
    |> list.each(fn(asked) {
      let #(after, outs) = support.asked(state:, rules:, asked:)
      assert is_settled(outs) as what
      assert friendship_support.written(outs)
        == case fits {
          True -> []
          False -> [support.refusal_frame(text, 37)]
        }
        as what
      assert { after.status != state.status } == fits as what
    })
  })

  // A display name is 3 to 32 of the client's letters and digits; one refused is 33.
  [
    #("two", "ab", False),
    #("three", "abc", True),
    #("32", units(32), True),
    #("33", units(33), False),
    #("a space", "ab cd", False),
    #("an accent the client lists", "Émile", True),
    #("an accent it does not", "Abcå", False),
    #("digits", "a1234", True),
    #("an underscore", "ab_cd", False),
  ]
  |> list.each(fn(row) {
    let #(what, name, fits) = row
    let #(_, outs) =
      support.asked(state:, rules:, asked: support.nickname(name))
    assert is_settled(outs) as what
    case fits {
      True -> {
        let assert [store.SaveAccountSocial(social:, ..)] = support.saves(outs)
          as what
        assert social.display_name == Some(name) as what
      }
      False -> {
        assert support.saves(outs) == [] as what
        assert friendship_support.written(outs)
          == [support.refusal_frame(name, 33)]
          as what
      }
    }
  })

  // A note is 0 to 128 units with no line break; one refused is 33.
  [
    #("none", "", True),
    #("128", units(128), True),
    #("129", units(129), False),
    #("a line break", "a\nb", False),
  ]
  |> list.each(fn(row) {
    let #(what, note, fits) = row
    let #(_, outs) = support.asked(state:, rules:, asked: support.note(note))
    assert is_settled(outs) as what
    case fits {
      True -> {
        let assert [store.SaveAccountSocial(social:, ..)] = support.saves(outs)
          as what
        assert social.public_note == note as what
      }
      False -> {
        assert support.saves(outs) == [] as what
        assert friendship_support.written(outs)
          == [support.refusal_frame(note, 33)]
          as what
      }
    }
  })
}

fn is_settled(outs: List(character_out.Out)) -> Bool {
  case outs {
    [character_out.ToLink(link_message.Settled(seq: 1, frames: [])), ..] -> True
    _ -> False
  }
}

pub fn a_saved_value_is_told_and_a_refused_save_puts_the_old_one_back_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = friendship_support.a_player()
  let old =
    store.AccountSocial(
      display_name: Some("Old"),
      public_note: "old note",
      presence: Available,
      ignores_strangers: False,
      busy_reply: None,
    )
  let state = support.holding(state:, now: Available, stored: old)
  let refused = store.OwnStatusRefused("account_social_public_note_length")
  let answers = [
    #("saved", store.OwnStatusSaved),
    #("taken", store.DisplayNameTaken),
    #("not held", store.OwnStatusNotHeld),
    #("refused", refused),
  ]
  // (the value, the request, what the save of it is told when saved, what puts the old value
  // back)
  [
    #(
      "name",
      support.nickname("Newname"),
      [support.name_frame(rules, "Newname")],
      [],
    ),
    #("note", support.note("new"), [support.note_frame(rules, "new")], []),
    #("block", support.lock(1), [support.flags_frame(2)], [
      support.flags_frame(0),
    ]),
    #("strangers", support.strangers(1), [], [support.privacy_frame(0)]),
    #("state", support.presence(2), [], []),
  ]
  |> list.each(fn(value) {
    let #(what, asked, told, back) = value
    let #(asking, outs) = support.asked(state:, rules:, asked:)
    let assert [_] = support.saves(outs) as { what <> ": one save" }
    assert asking.status.stored == state.status.stored
      as { what <> ": nothing is held as stored before the answer" }
    list.each(answers, fn(answer) {
      let #(named, answer) = answer
      let case_ = what <> " " <> named
      let #(after, outs) = support.answered(state: asking, rules:, answer:)
      case answer {
        store.OwnStatusSaved -> {
          assert friendship_support.written(outs) == told as case_
          assert after.status.stored != state.status.stored as case_
        }
        store.DisplayNameTaken if what == "name" -> {
          assert friendship_support.written(outs)
            == [support.refusal_frame("Newname", 39)]
            as case_
          assert after.status.stored == state.status.stored as case_
        }
        _ -> {
          assert friendship_support.written(outs) == back as case_
          assert after.status.stored == state.status.stored as case_
          assert driver.warnings(outs:) != [] as case_
        }
      }
      // A refused save of the state leaves the state of this play as asked.
      assert after.status.presence == asking.status.presence as case_
    })
    // The store away: the connection ends.
    let #(_, outs) =
      support.answered(state: asking, rules:, answer: store.OwnStatusSaved)
    assert !driver.ends(outs) as what
    let #(_, outs) =
      character_rule.step(
        state: asking,
        rules:,
        now: world_entry_support.now(),
        message: character_message.Answered(outcome: character_ask.NotRunning),
      )
    assert driver.ends(outs) as { what <> ": store away" }
  })

  // A value as stored is answered at once, with no save.
  [
    #("name", support.nickname("Old"), [support.name_frame(rules, "Old")]),
    #("note", support.note("old note"), [support.note_frame(rules, "old note")]),
    #("block", support.lock(0), [support.flags_frame(0)]),
    #("strangers", support.strangers(0), []),
  ]
  |> list.each(fn(row) {
    let #(what, asked, told) = row
    let #(_, outs) = support.asked(state:, rules:, asked:)
    assert friendship_support.written(outs) == told as what
    assert support.saves(outs) == [] as what
  })

  // A name that is taken leaves the rest as held, and the next save carries the old name.
  let #(asking, _) =
    support.asked(state:, rules:, asked: support.nickname("Taken"))
  let #(after, _) =
    support.answered(state: asking, rules:, answer: store.DisplayNameTaken)
  assert after.status == state.status
  let #(_, outs) = support.asked(state: after, rules:, asked: support.note("x"))
  let assert [store.SaveAccountSocial(social:, ..)] = support.saves(outs)
  assert social == store.AccountSocial(..old, public_note: "x")
}

/// The character's flags hold bit 1 for blocked friend requests (value 2), and for the holomark
/// 0x20 left hidden, 0x40 right hidden, 0x80 back hidden and 0x200 near (`0x1403cc480`).
pub fn character_holomark_choice_sets_only_its_four_flags_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = friendship_support.a_player()
  let blocked =
    character.State(
      ..state,
      status: own_status.State(
        ..state.status,
        stored: store.OwnStatus(
          ..state.status.stored,
          friend_requests_blocked: True,
        ),
      ),
    )
  let choice = fn(left_hidden, right_hidden, back_hidden, near) {
    store.HolomarkChoice(left_hidden:, right_hidden:, back_hidden:, near:)
  }
  [
    #("left", #(1, 0, 0, 0), choice(True, False, False, False), 2 + 0x20),
    #("right", #(0, 1, 0, 0), choice(False, True, False, False), 2 + 0x40),
    #("back", #(0, 0, 1, 0), choice(False, False, True, False), 2 + 0x80),
    #("near", #(0, 0, 0, 1), choice(False, False, False, True), 2 + 0x200),
    #("all four", #(1, 1, 1, 1), choice(True, True, True, True), 2 + 0x2E0),
  ]
  |> list.each(fn(row) {
    let #(what, flags, wanted, word) = row
    let #(asking, outs) =
      support.asked(state: blocked, rules:, asked: support.holomark(flags:))
    let assert [store.SaveHolomarkChoice(choice: saved, ..)] =
      support.saves(outs)
      as { what <> ": one save" }
    assert saved == wanted as what
    assert asking.status.stored == blocked.status.stored
      as { what <> ": nothing is held as stored before the answer" }

    let #(after, outs) =
      support.answered(state: asking, rules:, answer: store.OwnStatusSaved)
    assert friendship_support.written(outs) == [support.flags_frame(word)]
      as what
    assert after.status.stored
      == store.OwnStatus(..blocked.status.stored, holomark: wanted)
      as { what <> ": only the choice changes" }

    // Not saved: the client is told the stored flags.
    let #(refused, outs) =
      support.answered(state: asking, rules:, answer: store.OwnStatusNotHeld)
    assert friendship_support.written(outs) == [support.flags_frame(2)]
      as { what <> ": not saved" }
    assert refused.status.stored == blocked.status.stored as what
  })

  // The choice as stored is answered at once, with no save.
  let #(_, outs) =
    support.asked(
      state: blocked,
      rules:,
      asked: support.holomark(#(0, 0, 0, 0)),
    )
  assert friendship_support.written(outs) == [support.flags_frame(2)]
  assert support.saves(outs) == []

  // The block keeps the holomark's bits.
  let #(asking, _) =
    support.asked(
      state: blocked,
      rules:,
      asked: support.holomark(#(0, 0, 0, 1)),
    )
  let #(near, _) =
    support.answered(state: asking, rules:, answer: store.OwnStatusSaved)
  let #(asking, _) = support.asked(state: near, rules:, asked: support.lock(0))
  let #(_, outs) =
    support.answered(state: asking, rules:, answer: store.OwnStatusSaved)
  assert friendship_support.written(outs) == [support.flags_frame(0x200)]
}

pub fn the_status_survives_a_map_change_and_ends_at_a_camp_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let medic = world_entry_support.character(class: 5, faction: 166, level: 3)
  let busy =
    store.OwnStatus(
      social: store.AccountSocial(
        ..support.social(),
        presence: Busy,
        busy_reply: Some("Later"),
      ),
      friend_requests_blocked: False,
      holomark: store.no_holomark_choice,
      nameplate_guild: None,
    )
  let played =
    world_entry_support.entry_with_status(
      tables:,
      character: medic,
      status: busy,
    )

  // The first line of a play stored as busy carries the mark.
  assert line_mark(played.character, tables) == Busy

  // A map change keeps the state and the texts, and the next line carries the mark.
  let rules =
    world_entry_support.character_rules(character: played.character, tables:)
  let #(changed, _) =
    support.asked(
      state: played.character,
      rules:,
      asked: support.replies(away: "Gone", busy: "Back"),
    )
  let #(changed, _) =
    support.answered(state: changed, rules:, answer: store.OwnStatusSaved)
  let #(changed, _) =
    support.asked(state: changed, rules:, asked: support.presence(1))
  let #(rejoined, _, effects) =
    world_entry_support.rejoined(character: changed, entered: played.unit)
  assert rejoined.status == changed.status
  assert line_mark(rejoined, tables) == Away
  assert !list.any(world_entry_support.frames_of(effects:), is_status_frame)
    as "a map change sends no status"

  // A pause and its end keep them too, and send no status.
  let #(paused, pause_outs) =
    driver.steps(rejoined, rules, [character_message.Pause])
  let #(resumed, resume_outs) =
    driver.steps(paused, rules, [character_message.Resume])
  assert resumed.status == changed.status
  assert line_mark(resumed, tables) == Away
  assert !list.any(
    driver.all_frames(list.append(pause_outs, resume_outs)),
    is_status_frame,
  )
    as "a pause sends no status"

  // A camp drops the play: the next one holds what the store has, so no away state and no
  // away text.
  let again =
    world_entry_support.entry_with_status(
      tables:,
      character: medic,
      status: rejoined.status.stored,
    )
  assert again.character.status.presence == Busy
  assert again.character.status.away_reply == None
  assert again.character.status.busy_reply == Some("Back")
}

fn is_status_frame(frame: Frame) -> Bool {
  frame.message_id == friendship_status.message_id || frame.message_id == 0xFE
}

/// The mark on a line the character says, as its map is told it.
fn line_mark(
  state: character.State,
  tables: table_store.Tables,
) -> friendship_presence.FriendshipPresence {
  let rules = world_entry_support.character_rules(character: state, tables:)
  let #(_, outs) =
    driver.steps(state, rules, [
      driver.said_by_the_player(chat_channel.Say, 0, "Hi"),
    ])
  let assert [said] = driver.seen(outs).said as "one line said to the map"
  said.speaker.presence
}

pub fn a_play_starts_with_the_stored_status_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let medic = world_entry_support.character(class: 5, faction: 166, level: 3)
  let status_of = fn(social, blocked) {
    let played =
      world_entry_support.entry_with_status(
        tables:,
        character: medic,
        status: store.OwnStatus(
          social:,
          friend_requests_blocked: blocked,
          holomark: store.no_holomark_choice,
          nameplate_guild: None,
        ),
      )
    #(
      list.filter(
        world_entry_support.frames_of(effects: played.effects),
        is_status_frame,
      ),
      played,
    )
  }
  let status = fn(public_note, display_name, presence, ignore_stranger_invites) {
    Frame(
      message_id: friendship_status.message_id,
      body: bit_stream.must(
        FriendshipStatus(
          public_note:,
          display_name:,
          presence:,
          ignore_stranger_invites:,
        ),
        friendship_status.encode,
      ),
    )
  }

  // No row: empty texts, available, the flag off, and no flags word.
  let #(frames, _) = status_of(support.social(), False)
  assert frames == [status("", "", Available, 0)]

  // All set, with friend requests blocked.
  let #(frames, played) =
    status_of(
      store.AccountSocial(
        display_name: Some("Nick"),
        public_note: "A note",
        presence: Invisible,
        ignores_strangers: True,
        busy_reply: None,
      ),
      True,
    )
  assert frames
    == [status("A note", "Nick", Invisible, 1), support.flags_frame(2)]

  // The pick of the nameplate is the guild feature's from the start.
  let picking =
    world_entry_support.entry_with_status(
      tables:,
      character: medic,
      status: store.OwnStatus(
        social: support.social(),
        friend_requests_blocked: False,
        holomark: store.no_holomark_choice,
        nameplate_guild: Some(GuildId(100)),
      ),
    )
  assert picking.character.guild.pick == Some(GuildId(100))

  // A join from inside the world sends none.
  let #(_, _, effects) =
    world_entry_support.rejoined(
      character: played.character,
      entered: played.unit,
    )
  assert !list.any(world_entry_support.frames_of(effects:), is_status_frame)
}

pub fn a_blocked_player_refuses_a_friend_request_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = friendship_support.a_player()
  let own = friendship_support.own_number(state:)
  let blocked = fn(state: character.State) {
    character.State(
      ..state,
      status: own_status.State(
        ..state.status,
        stored: store.OwnStatus(
          ..state.status.stored,
          friend_requests_blocked: True,
        ),
      ),
    )
  }
  let sender = invites_support.sender(number: 777, name: "Zed Sender")
  let invite =
    invites_support.invite_tell(
      sender:,
      watch: invites_support.first_watch,
      invitee: own,
      note: "",
    )
  let refused_with = fn(state, result, what) {
    let #(after, outs) = invites_support.told(state:, rules:, tell: invite)
    let assert [
      Invited(effect: friend_invite.Tell(
        tell: friend_tell.Refused(result: told, ..),
        ..,
      )),
    ] = outs
      as what
    assert told == result as what
    assert after.invites == state.invites as what
  }

  refused_with(blocked(state), 26, "a blocked player")
  let ignores =
    friendship_support.holding(state:, entries: [
      friendship_support.entry(id: 1, other: 777, number: 1, note: ""),
    ])
  refused_with(blocked(ignores), 4, "ignored sender 4")
  let full =
    invites_support.holding(
      state:,
      invites: invites_support.invites(
        held: list.map(invites_support.counting(to: 100), fn(index) {
          invites_support.held_invite(
            id: index,
            sender: invites_support.sender(number: 1000 + index, name: "Other"),
            watch: invites_support.first_watch + index,
            invitee: own,
            note: "",
          )
        }),
        pending: [],
        next_id: 101,
      ),
    )
  refused_with(blocked(full), 26, "blocked, with a full list")

  // An invite held already stays when the player blocks.
  let #(holding, _) = invites_support.told(state:, rules:, tell: invite)
  let #(holding, _) =
    support.asked(state: holding, rules:, asked: support.lock(1))
  let #(holding, _) =
    support.answered(state: holding, rules:, answer: store.OwnStatusSaved)
  assert list.length(holding.invites.held) == 1
}

/// Bit 1 of the flags word (value 2) is the friend block (`opcode.0xfe`) and bit 3 (value 8) the
/// wish to ignore duel requests (`opcode.0x170`): the word sent for one switch keeps the other's.
pub fn the_friend_block_and_the_duel_wish_share_one_word_test() -> Nil {
  use <- owned_test.run(10_000)
  // (blocked, ignoring duel requests, the word)
  [
    #(False, False, 0),
    #(True, False, 2),
    #(False, True, 8),
    #(True, True, 10),
  ]
  |> list.each(fn(row) {
    let #(blocked, ignores, word) = row
    let sent = [
      own_status.Send(frame: Frame(
        message_id: 0x00FE,
        body: message_support.packed([#(32, word)]),
      )),
    ]
    let held =
      own_status.loaded(
        stored: store.OwnStatus(
          ..store.no_own_status,
          friend_requests_blocked: blocked,
        ),
      )
    let #(_, effects) =
      own_status.asked(
        state: held,
        asked: own_status.SetsIgnoreDuels(ignores:),
        account_id: 7,
      )
    assert effects == sent as "the duel switch keeps the block's bit"
    let #(wishing, _) =
      own_status.asked(
        state: own_status.loaded(stored: store.no_own_status),
        asked: own_status.SetsIgnoreDuels(ignores:),
        account_id: 7,
      )
    let #(_, effects) =
      own_status.saved(
        state: wishing,
        write: own_status.WritesBlock(blocked:),
        answer: store.OwnStatusSaved,
        account_id: 7,
      )
    assert effects == sent as "a saved block keeps the duel wish's bit"
  })
}

/// `opcode.0x4b1` operation 16 is the pick of the nameplate (`lua.Character.guild_tag`); 53 is
/// GuildResult NotInThatGuild (`lua.GuildLib.GuildResult`).
pub fn a_pick_of_a_guild_the_player_is_not_in_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, _) = driver.a_chatter()
  let view =
    guild.State(
      ..guilds.view(standing: guilds.standing(42, guild: 7, rank: 9, members: 2)),
      listed: True,
    )
  let view =
    guild.State(
      ..view,
      guilds: list.append(view.guilds, [
        guilds.circle(42, guild: 100, rank: 9, members: 2),
      ]),
    )
  let picks = fn(view, realm_id, guild_id) {
    driver.steps(state: State(..state, guild: view), rules:, messages: [
      character_message.GuildAsked(
        request: GuildOperationRequest(
          realm_id:,
          guild_id:,
          rank: 0,
          data: 0,
          name: "",
          operation: guild_operation.SetNameplate,
        ),
        own_realm: 1,
      ),
    ])
  }
  list.each(
    [
      #("a guild not held", view, 1, 999),
      #("another realm", view, 2, 100),
      #("in none", guild.State(..view, guilds: []), 1, 100),
    ],
    fn(row) {
      let #(name, view, realm_id, guild_id) = row
      let #(_, outs) = picks(view, realm_id, guild_id)
      assert guilds.results(driver.link_frames(outs:))
        == [guild_result.NotInThatGuild]
        as name
      assert support.saves(outs) == [] as name
    },
  )

  // A pick of a circle held is saved, and shown once the store has kept it.
  let #(asked, outs) = picks(view, 1, 100)
  assert support.saves(outs)
    == [
      store.SaveNameplateGuild(
        account_id: rules.account_id,
        character_id: asked.character_id,
        session_epoch: asked.saves.session_epoch,
        guild: GuildId(100),
      ),
    ]
  assert driver.link_frames(outs:) == [] as "nothing is shown before the save"
  let shown = fn(outs) {
    bot_frames.decoded(
      driver.link_frames(outs:),
      guild_nameplate_change.message_id,
      guild_nameplate_change.decode,
    )
    |> list.map(fn(message) { message.guild_id })
  }
  let #(_, outs) =
    support.answered(state: asked, rules:, answer: store.OwnStatusSaved)
  assert shown(outs) == [100]
  let #(_, outs) =
    support.answered(state: asked, rules:, answer: store.OwnStatusNotHeld)
  assert shown(outs) == [] as "a save that fails leaves the nameplate"
}
