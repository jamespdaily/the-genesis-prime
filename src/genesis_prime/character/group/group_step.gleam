//// The character's group: what the group feature reads of it, what its decisions become and the
//// move into a match's copy.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_out.{type Out, Grouped, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{
  AsCarried, AsFrame, AsLine, AsNothing,
}
import genesis_prime/character/chat/chat
import genesis_prime/character/group/finder
import genesis_prime/character/group/group
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/residence_map
import genesis_prime/data/message/group_character
import genesis_prime/data/message/group_place
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/platform/store/store
import genesis_prime/shared/group/group_tell
import genesis_prime/shared/unit/copy.{GroupChanged}
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{type Option, Some}

/// The card the group feature shows of this character, with the realm's name and the characters
/// of this realm it ignores. The member record's other values are sent as 0.
pub fn group_player(
  state state: State,
  rules rules: Rules,
  own_realm own_realm: Int,
) -> group.Player {
  group.Player(
    connection: rules.connection,
    card: groups_rule.Card(
      identity: groups_rule.Identity(
        realm_id: own_realm,
        character_id: store.character_id_number(id: state.character_id),
      ),
      details: group_character.GroupCharacter(
        name: state.loaded.name,
        faction_id: state.loaded.faction_id,
        race_id: state.loaded.race_id.value,
        class_id: state.loaded.class_id.value,
        sex: state.loaded.gender,
        level: state.loaded.level,
        effective_level: state.loaded.level,
        path: state.loaded.path,
        unnamed_bits: 0,
        member_id: 0,
        stat_1: group.no_stat,
        stat_2: group.no_stat,
        stat_3: group.no_stat,
        stat_4: group.no_stat,
        stat_5: group.no_stat,
        mentoring_realm_id: 0,
        mentoring_character_id: 0,
        unnamed_value_a: 0,
        word_1: 0,
        word_2: 0,
        word_3: 0,
        word_4: 0,
        word_5: 0,
        word_6: 0,
        word_7: 0,
        word_8: 0,
        word_9: 0,
        word_10: 0,
        word_11: 0,
        word_12: 0,
        place: group_place.GroupPlace(
          realm_id: own_realm,
          world_id: 0,
          map_id: 0,
          phase_id: 0,
        ),
        unnamed_flag: 0,
        unnamed_value_b: 0,
        unnamed_value_c: 0,
        entries: [],
      ),
    ),
    realm_name: rules.realm_name,
    ignored: character_step.ignored_characters(state:),
  )
}

/// The group feature's new state and what it decided, as outs in the order made.
pub fn group_decided(
  state state: State,
  decided decided: #(group.State, List(group.Effect)),
) -> #(State, List(Out)) {
  let #(group, effects) = decided
  // A group's copy is counted in the state, so it is made before the effects are sorted.
  let #(state, parts) =
    list.map_fold(effects, State(..state, group:), fn(state, effect) {
      case effect {
        group.Log(level:, text:) -> #(state, AsLine(level:, text:))
        group.Send(frame:) -> #(state, AsFrame(frame:))
        group.Shell(effect:) -> #(state, AsCarried(Grouped(effect:)))
        group.Chats(news:) -> #(
          state,
          AsFrame(frame: chat.party_frame(chat: state.chat, news:)),
        )
        group.MovesOut -> #(
          state,
          AsCarried(ToUnit(unit_message.MovedOut(from: state.address))),
        )
        group.Enters(..) -> #(state, AsNothing)
        group.CopiesToUnit(group_id:) -> {
          let #(state, out, _) =
            character_step.copy_sent(
              state:,
              change: GroupChanged(group_id:),
              before: [],
            )
          #(state, AsCarried(out))
        }
      }
    })
  let #(logs, frames, carried) =
    character_step.sorted(effects: parts, by: fn(part) { part })
  let #(state, written) = character_step.writing(state:, frames:)
  // A move into a match's copy asks the unit, so it is decided after the rest.
  list.fold(
    effects,
    #(state, list.flatten([logs, written, carried])),
    fn(done, effect) {
      case effect {
        group.Enters(copy:, entering:) -> {
          let #(state, outs) = entering_match(state: done.0, copy:, entering:)
          #(state, list.append(done.1, outs))
        }
        group.Log(..)
        | group.Send(..)
        | group.Shell(..)
        | group.Chats(..)
        | group.CopiesToUnit(..)
        | group.MovesOut -> done
      }
    },
  )
}

/// The move into the copy `copy` of the player's match is to be made, as `entering` says. The
/// player is owed it until the unit's facts decide it (`match_moved`): the
/// answer of a unit that is leaving its map is dropped, and the next arrival or the end of a
/// pause makes the move then. The reset is not asked here, since an ask ends the step and an
/// arrival and a resume have more to do.
fn entering_match(
  state state: State,
  copy copy: MapId,
  entering entering: finder.Entering,
) -> #(State, List(Out)) {
  let state = match_move_owed(state:, copy:, owed: Some(entering))
  case character_step.between_maps(state) {
    True -> #(state, [])
    False ->
      character_step.fired(state:, trigger: character_message.MatchMove(copy:))
  }
}

pub fn match_move_owed(
  state state: State,
  copy copy: MapId,
  owed owed: Option(finder.Entering),
) -> State {
  State(..state, group: group.owes_move(state.group, copy:, owed:))
}

/// What a connection with no player answers a group tell: an invite or a join request is
/// `NotDelivered`, so its sender is told no player holds the name, and a reply is dropped.
pub fn group_without_player(tell tell: group_tell.Tell) -> List(Out) {
  case tell {
    group_tell.Invite(from:, watch:, inviter: sender, ..)
    | group_tell.JoinRequest(from:, watch:, requester: sender, ..) -> [
      Grouped(group.TellConnection(
        to: from,
        tell: group_tell.NotDelivered(watch:, sender: sender.identity),
      )),
    ]
    group_tell.NotDelivered(..) -> []
  }
}

/// The unit's values of the character, told to the groups service.
pub fn member_reported(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  values values: groups_rule.MemberValues,
) -> #(State, List(Out)) {
  group_decided(
    state:,
    decided: group.reported(
      group: state.group,
      connection: rules.connection,
      values:,
    ),
  )
}

/// The character's card as it is now, from its realm's number.
pub fn card_of(
  state state: State,
  rules rules: Rules,
) -> fn(Int) -> groups_rule.Card {
  fn(own_realm) { group_player(state:, rules:, own_realm:).card }
}

/// The player entered the map `map`.
pub fn group_entered(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  own_realm own_realm: Int,
  map map: MapId,
) -> #(State, List(Out)) {
  group_decided(
    state:,
    decided: group.entered(
      group: state.group,
      connection: rules.connection,
      card: group_player(state:, rules:, own_realm:).card,
      map:,
      stand: residence_map.stand(tables: rules.tables, map:),
    ),
  )
}

/// The client's request of its group.
pub fn group_asked(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  asked asked: group.Asked,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  group_decided(
    state:,
    decided: group.asked(
      group: state.group,
      player: group_player(state:, rules:, own_realm:),
      asked:,
    ),
  )
}

/// What another player's connection told this one of an invite or a join request.
pub fn group_told(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  tell tell: group_tell.Tell,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  group_decided(
    state:,
    decided: group.told(
      group: state.group,
      player: group_player(state:, rules:, own_realm:),
      tell:,
    ),
  )
}

/// The groups service's delivery.
pub fn group_delivered(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  addressed addressed: groups_rule.Addressed,
) -> #(State, List(Out)) {
  group_decided(
    state:,
    decided: group.delivered(
      group: state.group,
      connection: rules.connection,
      card: fn(own_realm) { group_player(state:, rules:, own_realm:).card },
      addressed:,
      may_play: finder.may_play(rules.tables, state.loaded.level, _),
      world_of: finder.world_of(rules.tables, _),
    ),
  )
}

/// The countdown numbered `number` ran out.
pub fn removal_fired(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  number number: Int,
) -> #(State, List(Out)) {
  group_decided(state:, decided: group.removal_due(group: state.group, number:))
}

/// The wait to watch the groups service again ran out.
pub fn group_retry_fired(
  state state: State,
  rules rules: Rules,
  now _now: Now,
) -> #(State, List(Out)) {
  group_decided(
    state:,
    decided: group.retry_due(
      group: state.group,
      connection: rules.connection,
      card: fn(own_realm) { group_player(state:, rules:, own_realm:).card },
    ),
  )
}
