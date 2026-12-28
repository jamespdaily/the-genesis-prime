//// Party chat at the character's rule: what a grouped player's line (0x1c3, type 7) tells the
//// groups service, what the service's deliveries write, and the lines refused before it.
//// - `ChatChannel.party_line`: type 7 with channel id 0; the speaker's own line is shown by
////   0x1c2, another member's by 0x1c8, a refusal by 0x1d3.
//// - `lua.ChatSystemLib.ChatChannelResult`: 6 Throttled, 8 NotInGroup, 17 InvalidMessageText
////   (ChatLog.lua prints each).
//// - The limit of ten lines at once and then one a second is the server's guess.

import bots/bot_frames
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/chat/chat
import genesis_prime/character/group/group
import genesis_prime/character/message as character_message
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_channel_result.{
  type ChatChannelResult, InvalidMessageText, NoPermissions, NotInGroup,
  Throttled,
}
import genesis_prime/data/message/chat_format.{type ChatFormat}
import genesis_prime/data/message/chat_format_item_record.{ChatFormatItemRecord}
import genesis_prime/data/message/chat_format_kind_1.{ChatFormatKind1}
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/chat_line_accepted
import genesis_prime/data/message/chat_result
import genesis_prime/data/message/group_left
import genesis_prime/data/message/group_remove_reason
import genesis_prime/data/message/send_chat_line
import genesis_prime/platform/address/map_id.{MapId}
import genesis_prime/platform/groups/groups_rule.{
  type Delivery, type Spoken, Addressed, Spoken,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{WatchId}
import genesis_prime/shared/chat/chat_channel
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/chat_support
import support/group_feature_support as feature_support
import support/groups_rule_support as groups
import tools/owned_test
import unitest

/// The group of the tests' chatter (character 42).
const the_group = 3

/// The service watch the tests' chatter holds.
const service_watch = 77

const party = 7

const instance = 32

fn me() -> groups_rule.Identity {
  groups.id(42)
}

/// A character in the world in a group, with the groups service watched.
fn a_member() -> #(State, Rules) {
  let #(state, rules, _) = driver.a_chatter()
  let group =
    group.State(
      ..group.new(),
      service: group.Up(watch: WatchId(service_watch), me: me()),
    )
    |> feature_support.in_group(number: the_group, leader: me(), others: [])
  #(State(..state, group:), rules)
}

/// What the character does at `ms` with a line of `text` on the channel `type_id`, id 0, in
/// the client's slot `slot`.
fn says_at(
  state state: State,
  rules rules: Rules,
  ms ms: Int,
  type_id type_id: Int,
  text text: String,
  formats formats: List(ChatFormat),
  slot slot: Int,
) -> #(State, List(Out)) {
  let body =
    chat_support.body(
      type_id:,
      channel_id: 0,
      text:,
      formats:,
      message_id: slot,
    )
  let asked =
    character_intent_support.chat(message_id: send_chat_line.message_id, body:)
  driver.steps_at(state:, rules:, ms:, messages: [
    character_message.Chatted(asked:),
  ])
}

/// `says_at` for a party line of `text` at the start of the stay.
fn says(
  state state: State,
  rules rules: Rules,
  text text: String,
  slot slot: Int,
) -> #(State, List(Out)) {
  says_at(state:, rules:, ms: 0, type_id: party, text:, formats: [], slot:)
}

/// What the outs tell the groups service of party lines: the group, the request number and the
/// line.
fn told(outs: List(Out)) -> List(#(Int, Int, Spoken)) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.Grouped(group.TellGroups(
        watch: WatchId(number),
        message: groups_rule.Message(
          command: groups_rule.Said(from:, group:, request:, spoken:),
          ..,
        ),
      )) -> {
        assert number == service_watch && from == me()
          as "told through the service's watch, as the member it is"
        let groups_rule.GroupId(id) = group
        Ok(#(id, request, spoken))
      }
      _ -> Error(Nil)
    }
  })
}

/// The service's delivery to the chatter.
fn delivered(
  state state: State,
  rules rules: Rules,
  delivery delivery: Delivery,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.GroupDelivered(Addressed(to: me(), delivery:)),
  ])
}

fn answered(
  state state: State,
  rules rules: Rules,
  request request: Int,
  accepted accepted: Bool,
) -> #(State, List(Out)) {
  delivered(
    state:,
    rules:,
    delivery: groups_rule.SayAnswered(request:, accepted:),
  )
}

/// The slot, channel, id and result of each 0x1d3 among the frames, which are 0x1d3 only.
fn refusals(frames: List(Frame)) -> List(#(Int, Int, Int, ChatChannelResult)) {
  let results =
    bot_frames.decoded(frames, chat_result.message_id, chat_result.decode)
  assert list.length(results) == list.length(frames) as "0x1d3 only"
  list.map(results, fn(result) {
    #(
      result.chat_message_id,
      result.channel_type,
      result.channel_id,
      result.result,
    )
  })
}

pub fn a_party_line_is_accepted_once_the_service_has_taken_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_member()
  let #(state, sent) = says(state:, rules:, text: "Hello", slot: 9)
  assert driver.link_frames(sent) == []
    as "nothing is shown until the service has taken the line"
  let assert [#(id, request, spoken)] = told(sent) as "one line is told"
  let speaker = driver.speaker()
  assert id == the_group
  assert spoken
    == Spoken(
      name: speaker.name,
      faction_id: speaker.faction_id,
      unit_id: speaker.unit_id,
      map: speaker.map,
      incarnation: speaker.incarnation,
      text: bit_stream.utf16_units("Hello"),
      formats: [],
    )
  let #(state, taken) = answered(state:, rules:, request:, accepted: True)
  let assert [frame] = driver.link_frames(taken) as "one frame"
  assert frame.message_id == 0x01C2
  let assert Ok(accept) = chat_line_accepted.decode(frame.body)
    as "0x1c2 decodes"
  assert accept.chat_message_id == 9
    && accept.name == speaker.name
    && accept.unit_id == speaker.unit_id
  let #(_, again) = answered(state:, rules:, request:, accepted: True)
  assert driver.link_frames(again) == [] as "a line is answered once"
}

pub fn a_party_line_without_a_group_or_a_service_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_member()
  let refused = fn(slot) { [#(slot, party, 0, NotInGroup)] }
  let alone =
    State(..state, group: group.State(..state.group, membership: None))
  let #(_, none) = says(state: alone, rules:, text: "Hi", slot: 1)
  assert refusals(driver.link_frames(none)) == refused(1) && told(none) == []
    as "a player with no group is told so, and the service hears nothing"

  // The kick reaches the service first: the client is out of the group, then the line is
  // refused.
  let #(waiting, sent) = says(state:, rules:, text: "Hi", slot: 2)
  let assert [#(_, request, _)] = told(sent) as "told"
  let #(out, kicked) =
    delivered(
      state: waiting,
      rules:,
      delivery: groups_rule.Left(
        group: groups_rule.GroupId(the_group),
        reason: group_remove_reason.Kicked,
      ),
    )
  assert driver.written_ids(kicked) == [group_left.message_id]
  let #(_, crossed) = answered(state: out, rules:, request:, accepted: False)
  assert refusals(driver.link_frames(crossed)) == refused(2)

  let #(waiting, _) = says(state:, rules:, text: "Hi", slot: 3)
  let assert Ok(#(down, lost)) =
    character_rule.watch_ended(
      state: waiting,
      rules:,
      watch: WatchId(service_watch),
      end: step.Crashed,
    )
    as "the service's watch is the group feature's"
  assert driver.written_ids(lost)
    == [group_left.message_id, chat_result.message_id]
    as "out of the group, then the waiting line is refused"
  let assert [_, result] = driver.link_frames(lost) as "two frames"
  assert refusals([result]) == refused(3)
  let #(_, after) = says(state: down, rules:, text: "Hi", slot: 4)
  assert refusals(driver.link_frames(after)) == refused(4) && told(after) == []
}

/// The line "a" of the member Bo, who is in the chatter's map run.
fn bos_line() -> Spoken {
  let mine = driver.speaker()
  Spoken(
    name: "Bo",
    faction_id: mine.faction_id,
    unit_id: 9,
    map: mine.map,
    incarnation: mine.incarnation,
    text: bit_stream.utf16_units("a"),
    formats: [],
  )
}

pub fn a_member_writes_the_line_with_the_speakers_name_text_and_links_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_member()
  let link =
    chat_format.ItemRecord(ChatFormatItemRecord(
      start: 4,
      end: 11,
      item: chat_support.item_record(chat_support.held(
        guid: 77,
        item2_id: 14_838,
        random_stats: 0x0123456789ABCD,
      )),
    ))
  let spoken =
    Spoken(..bos_line(), text: bit_stream.utf16_units("see [Sword]"), formats: [
      link,
    ])
  let heard = fn(spoken) {
    let #(_, outs) =
      delivered(
        state:,
        rules:,
        delivery: groups_rule.Heard(
          group: groups_rule.GroupId(the_group),
          from: groups.id(2),
          spoken:,
        ),
      )
    let assert [frame] = driver.link_frames(outs) as "one frame"
    assert frame.message_id == 0x01C8
    let assert Ok(line) = chat_line.decode(frame.body) as "0x1c8 decodes"
    line
  }
  let line = heard(spoken)
  assert line.channel_type == party && line.channel_id == 0
  assert line.sender_name == "Bo"
    && line.sender_realm_id == groups.realm
    && line.sender_character_id == 2
  assert line.text == spoken.text && line.formats == [link]
  assert line.unit_id == 9 && line.cross_faction == 0
    as "a speaker of the same map run keeps its unit"
  let away = heard(Spoken(..spoken, map: MapId(world_id: 870, instance: 0)))
  assert away.unit_id == 0 && away.sender_name == "Bo"
    as "a reader in another map holds no unit of that id"
}

pub fn a_party_line_of_a_group_the_reader_does_not_hold_is_dropped_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_member()
  let rows = [
    #("its own group", Some(the_group), 1),
    #("another group", Some(the_group + 1), 0),
    #("no group", None, 0),
  ]
  list.each(rows, fn(row) {
    let #(what, held, written) = row
    let group = case held {
      Some(number) ->
        feature_support.in_group(
          state: state.group,
          number:,
          leader: me(),
          others: [],
        )
      None -> group.State(..state.group, membership: None)
    }
    let #(_, outs) =
      delivered(
        state: State(..state, group:),
        rules:,
        delivery: groups_rule.Heard(
          group: groups_rule.GroupId(the_group),
          from: groups.id(2),
          spoken: bos_line(),
        ),
      )
    assert list.length(driver.link_frames(outs)) == written as what
  })
}

pub fn a_party_line_passes_the_text_checks_of_say_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_member()
  let past_the_end =
    chat_format.Kind1(ChatFormatKind1(start: 3, end: 4, field_4: 0))
  let rows = [
    #("no text", "", []),
    #("502 units", string.repeat("a", 502), []),
    #("a unit ParseChatText drops", "a\u{0001}", []),
    #("a format past the text", "ab", [past_the_end]),
  ]
  list.each(rows, fn(row) {
    let #(what, text, formats) = row
    let #(_, outs) =
      says_at(state:, rules:, ms: 0, type_id: party, text:, formats:, slot: 5)
    assert refusals(driver.link_frames(outs))
      == [#(5, party, 0, InvalidMessageText)]
      && told(outs) == []
      as what
  })
  let #(_, longest) =
    says(state:, rules:, text: string.repeat("a", 501), slot: 6)
  assert list.length(told(longest)) == 1 as "501 units are a line"
}

pub fn a_player_who_floods_party_chat_is_held_back_before_the_service_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_member()
  // Each row: the time, how many lines are typed then and how many the service hears.
  let rows = [
    #("a burst of ten", 0, 10, 10),
    #("one more at once", 0, 1, 0),
    #("not yet a second", 999, 1, 0),
    #("a second later, one", 1000, 2, 1),
    #("a steady line a second", 2000, 1, 1),
    #("and the next", 3000, 1, 1),
    #("an hour later, ten again and no more", 3_600_000, 11, 10),
  ]
  list.fold(rows, state, fn(state, row) {
    let #(what, ms, typed, heard) = row
    let #(state, outs) =
      list.repeat(Nil, typed)
      |> list.fold(#(state, []), fn(so_far, _) {
        let #(state, outs) =
          says_at(
            state: so_far.0,
            rules:,
            ms:,
            type_id: party,
            text: "a",
            formats: [],
            slot: 8,
          )
        #(state, list.append(so_far.1, outs))
      })
    assert list.length(told(outs)) == heard as what
    assert refusals(driver.link_frames(outs))
      == list.repeat(#(8, party, 0, Throttled), typed - heard)
      as what
    // The service answers each line before the next row, so only the rate holds a line back.
    list.fold(told(outs), state, fn(state, line) {
      answered(state:, rules:, request: line.1, accepted: True).0
    })
  })
  Nil
}

pub fn a_party_line_is_refused_while_ten_wait_for_the_service_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_member()
  // One line every two seconds, which the rate allows for good.
  let say = fn(state, number) {
    says_at(
      state:,
      rules:,
      ms: number * 2000,
      type_id: party,
      text: "a",
      formats: [],
      slot: number,
    )
  }
  let #(state, requests) =
    list.fold(groups.numbers(10), #(state, []), fn(so_far, number) {
      let #(state, outs) = say(so_far.0, number)
      let assert [#(_, request, _)] = told(outs)
        as "a line is told while fewer than ten wait"
      #(state, [request, ..so_far.1])
    })
  let #(state, eleventh) = say(state, 11)
  assert told(eleventh) == []
    && refusals(driver.link_frames(eleventh)) == [#(11, party, 0, Throttled)]
    as "the service, which answers none, is told no more"
  let assert [request, ..] = requests as "ten were told"
  let state = answered(state:, rules:, request:, accepted: True).0
  let #(_, after) = say(state, 12)
  assert list.length(told(after)) == 1 as "an answer makes room for one"
}

pub fn an_instance_chat_line_stays_unhandled_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tags(["gaps"])
  let #(state, rules) = a_member()
  let text = "a"
  let #(state, outs) =
    says_at(
      state:,
      rules:,
      ms: 0,
      type_id: instance,
      text:,
      formats: [],
      slot: 2,
    )
  assert refusals(driver.link_frames(outs))
    == [#(2, instance, 0, NoPermissions)]
    && told(outs) == []
  assert driver.seen(outs).chatted
    == [chat.Unhandled(channel_type: chat_channel.Instance)]
  let #(_, on_party) =
    says_at(state:, rules:, ms: 0, type_id: party, text:, formats: [], slot: 3)
  assert list.length(told(on_party)) == 1
    as "the same group takes a party line: only Instance is not built"
  assert list.any(chat_channel.gaps(), fn(entry) {
    string.contains(entry.missing, "Instance")
  })
    as "its gap is still stated"
}
