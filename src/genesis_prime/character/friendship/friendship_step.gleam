//// The character's friends: the friend, ignore and rival lists, the account's friends, the
//// neighbour links, the status rounds, the player's own status, and what its map is told of
//// duel requests.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, Ends, Invited, Log, LooksUpInvited, MovesDeadline, OfNeighbourInvite,
  Online, ReadFriends, StartsAccountRound, StartsFriendRound, ToLink,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{AsCarried, AsFrame, AsLine}
import genesis_prime/character/chat/chat
import genesis_prime/character/friendship/account_friends
import genesis_prime/character/friendship/account_status
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/friendship/friendship
import genesis_prime/character/friendship/own_status
import genesis_prime/character/group/group
import genesis_prime/character/info/info
import genesis_prime/character/info/info_step
import genesis_prime/character/residence/neighbour_invite
import genesis_prime/character/residence/neighbours
import genesis_prime/character/residence/visit
import genesis_prime/character/residence/visit_step
import genesis_prime/character/who_step
import genesis_prime/data/message/friend_window_asked.{type FriendWindowAsked}
import genesis_prime/data/message/neighbour_invite_request.{
  type NeighbourInviteRequest,
}
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/step/step.{type Now, LogError, LogWarning}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/platform/who_table.{type LookedUp}
import genesis_prime/shared/chat/who
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/friendship/friend_tell
import genesis_prime/shared/friendship/neighbour_tell
import gleam/bool
import gleam/dict
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The answer to an ask of this feature (`character_ask.FriendshipReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.FriendshipReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadNeighbourFound(by:, name:, answer:) ->
      neighbour_found(state:, by:, name:, answer:)
    character_ask.ReadNeighbouring(asked:, answer:) ->
      neighbouring_answered(state:, rules:, now:, asked:, answer:)
    character_ask.ReadFound(then:, answer:) ->
      friendship_found(state:, rules:, then:, answer:)
    character_ask.ReadListing(change:, answer:) ->
      friendship_listed(state:, change:, answer:)
    character_ask.ReadOwnStatusSaved(write:, answer:) ->
      own_status_saved(state:, rules:, write:, answer:)
    character_ask.ReadAccountFriends(answer:) ->
      account_friends_listed(state:, rules:, now:, answer:)
    character_ask.ReadAccountFriendsWritten(sent:, answer:) ->
      account_friends_written(state:, rules:, sent:, answer:)
    character_ask.ReadAccepting(invite:, answer:) ->
      friendship_accepted(state:, invite:, answer:)
    character_ask.AccountFriendsUnlisted(text:) -> #(
      State(
        ..state,
        account_friends: account_friends.unlisted(state: state.account_friends),
      ),
      [Log(level: LogWarning, text:)],
    )
  }
}

/// The ignored characters after a step that changed the held list, ahead of the who row that
/// hides from them.
pub fn ignored_changed(before before: State, state state: State) -> State {
  use <- bool.guard(
    when: state.friendships == before.friendships,
    return: state,
  )
  State(..state, ignored: friendship.ignored(held: state.friendships))
}

/// What decides whether another player may ask this one to a duel.
fn duel_terms(state state: State) -> map_message.DuelTerms {
  map_message.DuelTerms(
    ignores_all: state.status.ignores_duels,
    ignored: state.ignored,
    cross_faction_group: group.crosses_factions(group: state.group),
  )
}

/// The tell of the player's duel terms for a new unit, whose map takes its player to refuse
/// nobody until told: none when it refuses nobody.
pub fn duel_terms_entered(state state: State) -> List(Out) {
  let terms = duel_terms(state:)
  // Every field is named, so a term added to the record cannot be left out here.
  let map_message.DuelTerms(ignores_all:, ignored:, cross_faction_group:) =
    terms
  case ignores_all || !dict.is_empty(ignored) || cross_faction_group {
    True -> [duel_terms_told(state:, terms:)]
    False -> []
  }
}

/// The tell of the player's duel terms after a step that changed them.
pub fn duel_terms_changed(
  before before: State,
  state state: State,
) -> List(Out) {
  use <- bool.guard(
    when: state.status == before.status
      && state.ignored == before.ignored
      && state.group == before.group,
    return: [],
  )
  let terms = duel_terms(state:)
  use <- bool.guard(when: terms == duel_terms(state: before), return: [])
  [duel_terms_told(state:, terms:)]
}

fn duel_terms_told(
  state state: State,
  terms terms: map_message.DuelTerms,
) -> Out {
  character_step.tells_map(
    state:,
    told: map_message.DuelTermsSet(unit: state.unit, terms:),
  )
}

/// The friends' state after a step that changed the friend list or the neighbour list.
pub fn friends_changed(
  before before: State,
  state state: State,
) -> #(State, List(Out)) {
  use <- bool.guard(
    when: state.friendships == before.friendships
      && state.neighbouring.neighbours == before.neighbouring.neighbours,
    return: #(state, []),
  )
  friends_decided(
    state:,
    decided: friend_status.held_changed(
      state: state.friends,
      own: store.character_id_number(id: state.character_id),
      held: state.friendships,
      neighbours: state.neighbouring.neighbours,
    ),
  )
}

/// The friends' state after a step of it, and what the step decided, as the host carries it
/// out.
fn friends_decided(
  state state: State,
  decided decided: #(friend_status.State, List(friend_status.Effect)),
) -> #(State, List(Out)) {
  let #(friends, effects) = decided
  let #(logs, frames, carried) =
    character_step.sorted(effects:, by: fn(effect) {
      case effect {
        friend_status.Send(frame:) -> AsFrame(frame:)
        friend_status.Start(after_ms:) ->
          AsCarried(StartsFriendRound(after_ms:))
        friend_status.Read(character_ids:, reading:) ->
          AsCarried(ReadFriends(
            named: who_table.Characters(ids: character_ids),
            reading:,
          ))
      }
    })
  let #(state, written) =
    character_step.writing(state: State(..state, friends:), frames:)
  #(state, list.flatten([logs, written, carried]))
}

/// The account friends' status after a step of it, and what the step decided, as the host
/// carries it out.
fn account_status_decided(
  state state: State,
  decided decided: #(account_status.State, List(account_status.Effect)),
) -> #(State, List(Out)) {
  let #(held, effects) = decided
  account_status_carried(state: State(..state, account_status: held), effects:)
}

fn account_status_carried(
  state state: State,
  effects effects: List(account_status.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, carried) =
    character_step.sorted(effects:, by: fn(effect) {
      case effect {
        account_status.Send(frame:) -> AsFrame(frame:)
        account_status.Start(after_ms:) ->
          AsCarried(StartsAccountRound(after_ms:))
        account_status.Read(account_ids:) ->
          AsCarried(ReadFriends(
            named: who_table.Accounts(ids: account_ids),
            reading: friend_status.ForAccountRound,
          ))
      }
    })
  let #(state, written) = character_step.writing(state:, frames:)
  #(state, list.flatten([logs, written, carried]))
}

/// The character is in the world, or its stay goes on after a pause: the rounds of its friends',
/// neighbours' and account friends' status start.
pub fn friends_entered(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
) -> #(State, List(Out)) {
  let #(state, friends) =
    friends_decided(
      state:,
      decided: friend_status.entered(
        state: state.friends,
        own: store.character_id_number(id: state.character_id),
        held: state.friendships,
        neighbours: state.neighbouring.neighbours,
      ),
    )
  let #(state, accounts) =
    account_status_decided(
      state:,
      decided: account_status.entered(state: state.account_status),
    )
  #(state, list.append(friends, accounts))
}

/// The shell read the who table's rows for `reading`: a round's news, the answer to the 0x597 of
/// a friend or a neighbour, or the zones of a 0x3BF.
pub fn friends_read(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: friend_status.Reading,
  found found: Result(LookedUp(who.WhoPlayer), Nil),
) -> #(State, List(Out)) {
  let now_ms = step.unix_milliseconds(now:)
  case reading {
    friend_status.ForRound ->
      friends_decided(
        state:,
        decided: friend_status.round(
          state: state.friends,
          held: state.friendships,
          neighbours: state.neighbouring.neighbours,
          found:,
          now_ms:,
          realm_id: rules.realm_id,
        ),
      )
    friend_status.ForInfo(asked:) -> {
      let #(friends, answer) =
        friend_status.informed(state: state.friends, asked:, found:, now_ms:)
      let state = State(..state, friends:)
      case answer {
        friend_status.Answered(row:, online:) ->
          character_step.writing(state:, frames: [
            info.answer(row:, realm: asked.realm, online:, now_ms:),
          ])
        friend_status.Lookup(row:) -> #(state, [Online(row:, asked:)])
        friend_status.Unread -> info_step.info_stored(state:, asked:)
      }
    }
    friend_status.ForAccountRound ->
      account_status_decided(
        state:,
        decided: account_status.round(
          state: state.account_status,
          found:,
          now_ms:,
          realm_id: rules.realm_id,
        ),
      )
    friend_status.ForAccountLocations(asked:) ->
      account_status_carried(
        state:,
        effects: account_status.zones(asked:, found:, realm_id: rules.realm_id),
      )
    friend_status.ForLocations(asked:, accounts:) -> {
      let #(state, outs) =
        friends_decided(
          state:,
          decided: friend_status.locations(
            state: state.friends,
            asked:,
            found:,
            now_ms:,
          ),
        )
      // The account friends' rows are read once the character friends' are answered, as a
      // read of the who table ends the step.
      let read = case accounts {
        [] -> []
        [_, ..] -> [
          ReadFriends(
            named: who_table.Accounts(
              ids: list.map(accounts, fn(friend) { friend.1 }),
            ),
            reading: friend_status.ForAccountLocations(asked: accounts),
          ),
        ]
      }
      #(state, list.append(outs, read))
    }
  }
}

/// What the client asks of the friends window beyond the entries' adds and removals: the zones
/// of friends (0x3BF), read from the who table, a note set by name (0x3C8), the six requests of
/// the player's own status (`own_status`) and the four of the neighbour list. The unit forwards
/// each, and each is settled first, for an ask ends the step.
pub fn friend_window_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  asked asked: FriendWindowAsked,
) -> #(State, List(Out)) {
  let #(state, outs) = case asked {
    friend_window_asked.FriendshipLocationsRequest(message:) -> {
      let asked =
        friend_status.asked_friends(
          held: state.friendships,
          own_realm: rules.realm_id,
          identities: message.identities,
        )
      #(state, [
        ReadFriends(
          named: who_table.Characters(
            ids: list.map(asked, fn(friend) { friend.1 }),
          ),
          reading: friend_status.ForLocations(
            asked:,
            accounts: account_status.asked(
              state: state.account_status,
              friendship_ids: message.account_friendship_ids,
            ),
          ),
        ),
      ])
    }
    friend_window_asked.FriendshipSetNoteByName(message:) ->
      friendship_asked(
        state:,
        rules:,
        asked: friendship.SetsNoteByName(message:),
        own_realm: rules.realm_id,
      )
    friend_window_asked.AccountSetPresence(message:) ->
      own_status_asked(state:, rules:, asked: own_status.SetsPresence(message:))
    friend_window_asked.AccountSetAutoReplies(message:) ->
      own_status_asked(state:, rules:, asked: own_status.SetsReplies(message:))
    friend_window_asked.AccountSetDisplayName(message:) ->
      own_status_asked(
        state:,
        rules:,
        asked: own_status.SetsDisplayName(message:),
      )
    friend_window_asked.AccountSetPublicNote(message:) ->
      own_status_asked(
        state:,
        rules:,
        asked: own_status.SetsPublicNote(message:),
      )
    friend_window_asked.AccountSetIgnoreStrangers(message:) ->
      own_status_asked(
        state:,
        rules:,
        asked: own_status.SetsIgnoreStrangers(message:),
      )
    friend_window_asked.FriendshipSetLock(message:) ->
      own_status_asked(state:, rules:, asked: own_status.SetsLock(message:))
    friend_window_asked.HolomarkVisibility(message:) ->
      own_status_asked(state:, rules:, asked: own_status.SetsHolomark(message:))
    friend_window_asked.DuelIgnoreRequests(message:) ->
      own_status_asked(
        state:,
        rules:,
        asked: own_status.SetsIgnoreDuels(ignores: message.ignore == 1),
      )
    friend_window_asked.AccountFriendInviteByEmail(message:) ->
      account_friends_asked(
        state:,
        rules:,
        asked: account_friends.InvitesByEmail(message:),
      )
    friend_window_asked.AccountFriendInviteByFriend(message:) ->
      account_friends_asked(
        state:,
        rules:,
        asked: account_friends.InvitesFriend(message:),
      )
    friend_window_asked.AccountFriendInviteAnswer(message:) ->
      account_friends_asked(
        state:,
        rules:,
        asked: account_friends.Answers(message:),
      )
    friend_window_asked.AccountFriendInviteSeen(message:) ->
      account_friends_asked(
        state:,
        rules:,
        asked: account_friends.Sees(message:),
      )
    friend_window_asked.AccountFriendRemove(message:) ->
      account_friends_asked(
        state:,
        rules:,
        asked: account_friends.Removes(message:),
      )
    friend_window_asked.AccountFriendPrivateNoteSet(message:) ->
      account_friends_asked(
        state:,
        rules:,
        asked: account_friends.SetsNote(message:),
      )
    friend_window_asked.NeighbourInviteRequest(message:) ->
      neighbour_invite_asked(state:, rules:, message:)
    friend_window_asked.NeighbourInviteAnswer(message:) ->
      neighbour_invite_answered(state:, rules:, accept: message.accept)
    friend_window_asked.NeighbourEvictRequest(message:) ->
      neighbour_judged(
        state:,
        rules:,
        judged: neighbours.evict_asked(
          neighbours: state.neighbouring.neighbours,
          message:,
          own_realm: rules.realm_id,
        ),
      )
    friend_window_asked.NeighbourLevelRequest(message:) ->
      neighbour_judged(
        state:,
        rules:,
        judged: neighbours.level_asked(
          neighbours: state.neighbouring.neighbours,
          message:,
          own_realm: rules.realm_id,
        ),
      )
  }
  #(state, [ToLink(link_message.Settled(seq:, frames: [])), ..outs])
}

/// One of the client's requests about the player's own status: the rule's answer and what it
/// saves. The chat takes the state held, for the mark on the player's lines.
fn own_status_asked(
  state state: State,
  rules rules: Rules,
  asked asked: own_status.Asked,
) -> #(State, List(Out)) {
  let AccountId(account_id) = rules.account_id
  let #(status, effects) =
    own_status.asked(state: state.status, asked:, account_id:)
  let chat = chat.presence_set(chat: state.chat, presence: status.presence)
  own_status_decided(state: State(..state, status:, chat:), rules:, effects:)
}

/// The log lines, the frames and the save of the own status rule's effects, in that order.
fn own_status_decided(
  state state: State,
  rules rules: Rules,
  effects effects: List(own_status.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, writes) =
    character_step.sorted(effects:, by: fn(effect) {
      case effect {
        own_status.Log(level:, text:) -> AsLine(level:, text:)
        own_status.Send(frame:) -> AsFrame(frame:)
        own_status.Save(write:) -> AsCarried(write)
      }
    })
  let #(state, written) = character_step.writing(state:, frames:)
  let #(state, asked) = case writes {
    [] -> #(state, [])
    [write, ..] ->
      character_step.asks_store(
        state:,
        request: own_status.request(
          write:,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
        ),
        kind: character_ask.SavingOwnStatus(write:),
      )
  }
  #(state, list.flatten([logs, written, asked]))
}

/// The store's answer to the save of a value of the player's own status.
pub fn own_status_saved(
  state state: State,
  rules rules: Rules,
  write write: own_status.Write,
  answer answer: store.OwnStatusAnswer,
) -> #(State, List(Out)) {
  let AccountId(account_id) = rules.account_id
  let #(status, effects) =
    own_status.saved(state: state.status, write:, answer:, account_id:)
  let redrawn = status.stored.holomark != state.status.stored.holomark
  let #(state, outs) =
    own_status_decided(state: State(..state, status:), rules:, effects:)
  // A saved choice of the holomark's marks is drawn by the unit.
  case redrawn {
    False -> #(state, outs)
    True -> {
      let #(state, shown) = character_step.guild_reshown(state:)
      #(state, list.append(outs, shown))
    }
  }
}

/// The client asked to add a character to its friend, ignore or rival list by name or identity, to
/// remove one by identity or by name, or to set the note of an entry. The rule answers a request
/// it can judge at once (a refusal, or a type it does not handle) with no ask, and writes at once
/// a removal, an add by identity, a note or a retype whose entry the held list or the message
/// names; an add or a removal by name asks the store to find the name, and `friendship_found`
/// reads the answer.
pub fn friendship_asked(
  state state: State,
  rules rules: Rules,
  asked asked: friendship.Asked,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  case
    friendship.plan(
      asked:,
      own_realm:,
      realm_name: rules.realm_name,
      own: state.character_id,
      held: state.friendships,
    )
  {
    friendship.Settled(effects:) -> friendship_told(state:, effects:)
    friendship.Find(then:) ->
      character_step.asks_store(
        state:,
        request: friendship.find_request(request: friendship.requested(then:)),
        kind: character_ask.Finding(then:),
      )
    friendship.WriteAtOnce(change:) -> friendship_write(state:, rules:, change:)
    friendship.InvitesAccount(name:, note:) ->
      account_friends_asked(
        state:,
        rules:,
        asked: account_friends.InvitesByName(name:, note:),
      )
    friendship.Answers(message:) ->
      case
        friend_invite.answered(
          invites: state.invites,
          friendships: state.friendships,
          message:,
        )
      {
        friend_invite.Settled(invites:, effects:) ->
          invite_decided(state:, invites:, effects:)
        friend_invite.Accepting(invites:, held:, effects:) -> {
          let #(state, decided) = invite_decided(state:, invites:, effects:)
          let #(state, asked) =
            character_step.asks_store(
              state:,
              request: store.Friendships(request: store.AcceptFriendship(
                accepter: own_party(state:, rules:),
                inviter: store.AcceptParty(
                  account_id: held.sender.account_id,
                  character_id: store.character_id(
                    number: held.sender.character_id,
                  ),
                  session_epoch: held.sender.epoch,
                ),
                limit: friendship.list_limit,
              )),
              kind: character_ask.Accepting(invite: held),
            )
          #(state, list.append(decided, asked))
        }
      }
  }
}

/// The client's friendship type of an ignore entry, which a report that asks to ignore the
/// reported player adds.
pub const ignore_type = 1

/// The store's answer to the find of a name. The ask ends here: a refusal is told, and a character
/// found is written, which is the one more ask the request makes (no path asks a third time).
pub fn friendship_found(
  state state: State,
  rules rules: Rules,
  then then: friendship.Then,
  answer answer: store.FriendshipsAnswer,
) -> #(State, List(Out)) {
  case
    friendship.found(
      then:,
      own: state.character_id,
      held: state.friendships,
      answer:,
    )
  {
    Ok(friendship.Refused(effects:)) -> friendship_told(state:, effects:)
    Ok(friendship.Write(change:)) -> friendship_write(state:, rules:, change:)
    Ok(friendship.Invite(request:, other:)) -> {
      let #(invites, effects) =
        friend_invite.start(
          invites: state.invites,
          sender: friend_tell.Sender(
            realm_id: request.own_realm,
            character_id: store.character_id_number(id: state.character_id),
            name: state.loaded.name,
            class_id: state.loaded.class_id.value,
            path_id: state.loaded.path,
            level: state.loaded.level,
            account_id: rules.account_id,
            epoch: state.saves.session_epoch,
          ),
          from: rules.connection,
          name: request.name,
          note: request.note,
          other:,
        )
      invite_decided(state:, invites:, effects:)
    }
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "the find of a character by name was answered with none a find has",
      ),
    ])
  }
}

/// The store is asked to write `change` for the character, fenced by its login's epoch.
fn friendship_write(
  state state: State,
  rules rules: Rules,
  change change: friendship.Change,
) -> #(State, List(Out)) {
  character_step.asks_store(
    state:,
    request: friendship.write_request(
      change:,
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
    ),
    kind: character_ask.Listing(change:),
  )
}

/// The store's answer to the write of an entry. The ask ends here: the held list and the frames
/// are the rule's (`friendship.listed`).
pub fn friendship_listed(
  state state: State,
  change change: friendship.Change,
  answer answer: store.FriendshipsAnswer,
) -> #(State, List(Out)) {
  case friendship.listed(change:, held: state.friendships, answer:) {
    Ok(friendship.Listed(held:, effects:)) -> {
      let before = state.friendships
      let #(state, told) =
        friendship_told(state: State(..state, friendships: held), effects:)
      let #(invites, dropped) =
        friend_invite.entries_changed(
          invites: state.invites,
          before:,
          after: held,
        )
      let #(state, invited) = invite_decided(state:, invites:, effects: dropped)
      #(state, list.append(told, invited))
    }
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "the write of a friend, ignore or rival entry was answered with none a write has",
      ),
    ])
  }
}

/// The store's answer to the accept of the held invite `invite`. The ask ends here: the rows the
/// store wrote are listed and sent, a refusal is told to both sides (`friend_invite.accept_answered`).
pub fn friendship_accepted(
  state state: State,
  invite invite: friend_invite.Held,
  answer answer: store.FriendshipsAnswer,
) -> #(State, List(Out)) {
  case
    friend_invite.accept_answered(
      invites: state.invites,
      friendships: state.friendships,
      held: invite,
      answer:,
    )
  {
    Ok(friend_invite.Decided(invites:, friendships:, effects:)) ->
      invite_decided(state: State(..state, friendships:), invites:, effects:)
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "the accept of a friend invite was answered with none an accept has",
      ),
    ])
  }
}

/// The character as a write that fences it by its login names it.
fn own_party(state state: State, rules rules: Rules) -> store.AcceptParty {
  store.AcceptParty(
    account_id: rules.account_id,
    character_id: state.character_id,
    session_epoch: state.saves.session_epoch,
  )
}

/// One of the client's requests about the account's friends, or an invite by name the friendship
/// rule passed: the rule answers it, or asks the store to write it (`account_friends.asked`).
fn account_friends_asked(
  state state: State,
  rules rules: Rules,
  asked asked: account_friends.Asked,
) -> #(State, List(Out)) {
  case
    account_friends.asked(
      state: state.account_friends,
      asked:,
      actor: own_party(state:, rules:),
      own_realm: rules.realm_id,
      friendships: state.friendships,
      friend_name: friend_status.named(state: state.friends, character_id: _),
    )
  {
    account_friends.Settled(state: held, effects:) ->
      account_friends_decided(
        state: State(..state, account_friends: held),
        effects:,
      )
    account_friends.Writes(state: held, request:, sent:) ->
      character_step.asks_store(
        state: State(..state, account_friends: held),
        request: store.AccountFriends(request:),
        kind: character_ask.WritingAccountFriends(sent:),
      )
  }
}

/// The log lines and the frames of the account friends rule's effects, in that order.
fn account_friends_decided(
  state state: State,
  effects effects: List(account_friends.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, _) =
    character_step.sorted(effects:, by: fn(effect) {
      case effect {
        account_friends.Log(level:, text:) -> AsLine(level:, text:)
        account_friends.Send(frame:) -> AsFrame(frame:)
      }
    })
  let #(state, written) = character_step.writing(state:, frames:)
  #(state, list.append(logs, written))
}

/// The account's friends and invites asked of the store, to send the client what differs.
pub fn account_friends_read(
  state state: State,
  rules rules: Rules,
) -> #(State, List(Out)) {
  character_step.asks_store(
    state:,
    request: store.AccountFriends(request: store.LoadAccountFriends(
      account_id: rules.account_id,
    )),
    kind: character_ask.ListingAccountFriends,
  )
}

/// The store's answer to that read (`account_friends.listed`).
pub fn account_friends_listed(
  state state: State,
  rules rules: Rules,
  now now: Now,
  answer answer: store.AccountFriendsAnswer,
) -> #(State, List(Out)) {
  case
    account_friends.listed(
      state: state.account_friends,
      answer:,
      account_id: rules.account_id,
      now_ms: step.unix_milliseconds(now:),
    )
  {
    Ok(account_friends.Listed(state: held, effects:, friends:)) -> {
      let #(state, sent) =
        account_friends_decided(
          state: State(..state, account_friends: held),
          effects:,
        )
      let #(state, rounds) =
        account_status_decided(
          state:,
          decided: account_status.listed(state: state.account_status, friends:),
        )
      #(state, list.append(sent, rounds))
    }
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "the read of the account's friends was answered with none a read has",
      ),
    ])
  }
}

/// The store's answer to a write of the account's friends: the frames, the tells of the other
/// account's characters and then the read of the player's own list, which ends the step.
pub fn account_friends_written(
  state state: State,
  rules rules: Rules,
  sent sent: account_friends.Sent,
  answer answer: store.AccountFriendsAnswer,
) -> #(State, List(Out)) {
  case
    account_friends.written(
      state: state.account_friends,
      sent:,
      answer:,
      account_id: rules.account_id,
    )
  {
    Ok(account_friends.Done(state: held, effects:, tell:, reads:)) -> {
      // A friend the write removed is forgotten here, before the list is read again.
      let status =
        account_status.kept(
          state: state.account_status,
          friendship_ids: account_friends.held_friendships(held),
        )
      let #(state, decided) =
        account_friends_decided(
          state: State(..state, account_friends: held, account_status: status),
          effects:,
        )
      let told =
        list.flat_map(tell, character_step.name_told(
          name: _,
          tell: friend_tell.AccountFriendsChanged,
        ))
      let #(state, read) = case reads {
        True -> account_friends_read(state:, rules:)
        False -> #(state, [])
      }
      #(state, list.flatten([decided, told, read]))
    }
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "a write of the account's friends was answered with none it has",
      ),
    ])
  }
}

/// The invites a step left and what it decided: the lines first, as the other rules' effects
/// are, then the frames behind a pending level, then the watches, tells and timers in the order
/// made.
pub fn invite_decided(
  state state: State,
  invites invites: friend_invite.Invites,
  effects effects: List(friend_invite.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, carried) =
    character_step.sorted(effects:, by: fn(effect) {
      case effect {
        friend_invite.Log(level:, text:) -> AsLine(level:, text:)
        friend_invite.Send(frame:) -> AsFrame(frame:)
        friend_invite.Shell(effect:) -> AsCarried(Invited(effect:))
      }
    })
  let #(state, written) =
    character_step.writing(state: State(..state, invites:), frames:)
  #(state, list.flatten([logs, written, carried]))
}

/// What a friend tell from another connection leaves: an invite for this player, a reply to
/// an invite this player sent, or a tell of the neighbour links.
pub fn friend_told(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  tell tell: friend_tell.Tell,
) -> #(State, List(Out)) {
  let own = store.character_id_number(id: state.character_id)
  case tell {
    friend_tell.Invite(..) -> {
      let #(invites, effects) =
        friend_invite.invitee_told(
          invites: state.invites,
          friendships: state.friendships,
          blocked: state.status.stored.friend_requests_blocked,
          tell:,
        )
      invite_decided(state:, invites:, effects:)
    }
    friend_tell.Held(..) | friend_tell.Refused(..) | friend_tell.Accepted(..) -> {
      let friend_invite.Decided(invites:, friendships:, effects:) =
        friend_invite.sender_told(
          invites: state.invites,
          friendships: state.friendships,
          own:,
          tell:,
        )
      invite_decided(state: State(..state, friendships:), invites:, effects:)
    }
    // Dropped by a player that does not visit that home.
    friend_tell.HomeChanged(residence_id:) ->
      case visit.stood_on(visit: state.visiting, own: None) {
        Some(held) if held.residence_id == residence_id ->
          visit_step.visit_changed(state:, change: visit_step.nothing_placed)
        Some(_) | None -> #(state, [])
      }
    friend_tell.AccountFriendsChanged ->
      case account_friends.reads_on_tell(state: state.account_friends) {
        True -> account_friends_read(state:, rules:)
        False -> #(state, [])
      }
    friend_tell.Neighbour(tell:) -> {
      let neighbour_invite.Told(state: neighbouring, card:, effects:) =
        neighbour_invite.told(
          tell:,
          state: state.neighbouring,
          own: neighbour_sender(state:),
          realm_id: rules.realm_id,
        )
      neighbour_decided(
        state: neighbouring_now(state:, neighbouring:, card:),
        effects:,
      )
    }
  }
}

/// The character as the tells of the neighbour links name it.
fn neighbour_sender(state state: State) -> neighbour_tell.Sender {
  neighbour_tell.Sender(
    character_id: store.character_id_number(id: state.character_id),
    name: state.loaded.name,
  )
}

/// The character holding these neighbours and this invite; `card` is the row of a neighbour
/// that has just joined the list, which the status rounds hold.
fn neighbouring_now(
  state state: State,
  neighbouring neighbouring: neighbour_invite.State,
  card card: Option(store.CharacterInfo),
) -> State {
  State(..state, neighbouring:, friends: case card {
    Some(card) -> friend_status.carded(state: state.friends, card:)
    None -> state.friends
  })
}

/// What a neighbour rule decided, as outs: the lines first, then the frames, then the tells
/// and the invite's timer in the order made.
fn neighbour_decided(
  state state: State,
  effects effects: List(neighbours.Effect),
) -> #(State, List(Out)) {
  let timer = fn(move) {
    AsCarried([MovesDeadline(timer: OfNeighbourInvite, move:)])
  }
  let #(logs, frames, carried) =
    character_step.sorted(effects:, by: fn(effect) {
      case effect {
        neighbours.Log(level:, text:) -> AsLine(level:, text:)
        neighbours.Send(frame:) -> AsFrame(frame:)
        neighbours.Tell(name:, tell:) ->
          AsCarried(character_step.name_told(
            name:,
            tell: friend_tell.Neighbour(tell:),
          ))
        neighbours.StartsTimer ->
          timer(deadline_timer.StartDeadlineTimer(
            after_ms: neighbour_invite.timeout_ms,
          ))
        neighbours.CancelsTimer -> timer(deadline_timer.CancelDeadlineTimer)
      }
    })
  let #(state, written) = character_step.writing(state:, frames:)
  #(state, list.flatten([logs, written, list.flatten(carried)]))
}

/// The client's 0x512: a refusal, or the store is asked whose home it names.
fn neighbour_invite_asked(
  state state: State,
  rules rules: Rules,
  message message: NeighbourInviteRequest,
) -> #(State, List(Out)) {
  case
    neighbour_invite.asked(
      message:,
      own: neighbour_sender(state:),
      has_home: option.is_some(state.residence),
      own_realm: rules.realm_id,
    )
  {
    neighbour_invite.Refused(frame:) ->
      character_step.writing(state:, frames: [frame])
    neighbour_invite.Finds(by:, name:) ->
      character_step.asks_store(
        state:,
        request: store.Homes(store.FindHome(by:, reader: state.character_id)),
        kind: character_ask.FindingNeighbour(by:, name:),
      )
  }
}

/// The store's answer about the player an invite names.
pub fn neighbour_found(
  state state: State,
  by by: store.HomeBy,
  name name: String,
  answer answer: Option(store.HomeAnswer),
) -> #(State, List(Out)) {
  let found =
    neighbour_invite.found(
      answer:,
      by:,
      name:,
      neighbours: state.neighbouring.neighbours,
      ignored_ids: character_step.ignored_characters(state:),
    )
  let #(state, outs) = case found {
    neighbour_invite.Stops(frame:) ->
      character_step.writing(state:, frames: [frame])
    neighbour_invite.LooksUp(name:, target:) -> #(state, [
      LooksUpInvited(name:, target:),
    ])
  }
  #(state, list.append(character_step.unanswered_logged(answer:), outs))
}

/// The client's 0x513.
fn neighbour_invite_answered(
  state state: State,
  rules rules: Rules,
  accept accept: Int,
) -> #(State, List(Out)) {
  case
    neighbour_invite.answered(
      accept:,
      state: state.neighbouring,
      own: neighbour_sender(state:),
    )
  {
    neighbour_invite.Settled(state: neighbouring, effects:) ->
      neighbour_decided(state: State(..state, neighbouring:), effects:)
    neighbour_invite.Accepting(state: neighbouring, inviter:, effects:) -> {
      let #(state, decided) =
        neighbour_decided(state: State(..state, neighbouring:), effects:)
      let #(state, asked) =
        character_step.asks_store(
          state:,
          request: store.Neighbours(request: store.AcceptNeighbour(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            inviter: store.character_id(number: inviter.character_id),
            limit: neighbours.limit,
          )),
          kind: character_ask.Neighbouring(asked: character_ask.AcceptingInvite(
            inviter:,
          )),
        )
      #(state, list.append(decided, asked))
    }
  }
}

/// A refusal of an evict or a level, or the store is asked to write it.
fn neighbour_judged(
  state state: State,
  rules rules: Rules,
  judged judged: neighbours.Judged,
) -> #(State, List(Out)) {
  let asks = fn(request, asked) {
    character_step.asks_store(
      state:,
      request: store.Neighbours(request:),
      kind: character_ask.Neighbouring(asked:),
    )
  }
  case judged {
    neighbours.Refused(frame:) ->
      character_step.writing(state:, frames: [frame])
    neighbours.Evicts(neighbour:) ->
      asks(
        store.EvictNeighbour(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          neighbour: store.character_id(number: neighbour.character_id),
        ),
        character_ask.Evicting(neighbour:),
      )
    neighbours.Sets(neighbour:, level:) ->
      asks(
        store.SetNeighbourLevel(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          neighbour: store.character_id(number: neighbour.character_id),
          level:,
        ),
        character_ask.Leveling(neighbour:, level:),
      )
  }
}

/// The store's answer to the write of a change of the neighbour links.
pub fn neighbouring_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  asked asked: character_ask.NeighbourAsk,
  answer answer: store.NeighbourAnswer,
) -> #(State, List(Out)) {
  let listed = state.neighbouring.neighbours
  let realm_id = rules.realm_id
  let cardless = fn(changed: #(List(neighbours.Neighbour), _)) {
    #(changed.0, None, changed.1)
  }
  let changed = case asked {
    character_ask.AcceptingInvite(inviter:) -> {
      let player = who_step.who_row(state:, rules:)
      neighbour_invite.accept_answered(
        answer:,
        neighbours: listed,
        inviter:,
        card: store.CharacterInfo(
          character_id: state.character_id,
          name: player.name,
          faction_id: player.faction_id,
          class_id: state.loaded.class_id,
          path: player.path,
          level: player.level,
          last_saved_ms: step.unix_milliseconds(now:),
        ),
        realm_id:,
      )
    }
    character_ask.Evicting(neighbour:) ->
      neighbours.evicted(
        neighbours: listed,
        neighbour:,
        own: neighbour_sender(state:),
        answer:,
        realm_id:,
      )
      |> result.map(cardless)
    character_ask.Leveling(neighbour:, level:) ->
      neighbours.level_saved(
        neighbours: listed,
        neighbour:,
        level:,
        answer:,
        realm_id:,
      )
      |> result.map(cardless)
  }
  case changed {
    Ok(#(listed, card, effects)) ->
      neighbour_decided(
        state: neighbouring_now(
          state:,
          neighbouring: neighbour_invite.State(
            ..state.neighbouring,
            neighbours: listed,
          ),
          card:,
        ),
        effects:,
      )
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "the write of a neighbour link was answered with none it has",
      ),
    ])
  }
}

/// The invite held ends as the character camps or no map takes it, and the inviter is told.
pub fn neighbour_invite_left(state state: State) -> #(State, List(Out)) {
  let #(neighbouring, effects) =
    neighbour_invite.left(
      state: state.neighbouring,
      own: neighbour_sender(state:),
    )
  neighbour_decided(state: State(..state, neighbouring:), effects:)
}

/// The log lines and the frames of the friendship rule's effects, in order: the lines first, as
/// the other rules' effects are, then the frames behind a pending level.
fn friendship_told(
  state state: State,
  effects effects: List(friendship.Effect),
) -> #(State, List(Out)) {
  let #(logs, frames, _) =
    character_step.sorted(effects:, by: fn(effect) {
      case effect {
        friendship.Log(level:, text:) -> AsLine(level:, text:)
        friendship.Send(frame:) -> AsFrame(frame:)
      }
    })
  let #(state, written) = character_step.writing(state:, frames:)
  #(state, list.append(logs, written))
}

/// What the connection does with a friend tell when it holds no player in the world: an invite is
/// answered `Refused` (the invitee is not in the world), a reply is dropped.
pub fn friend_without_player(tell tell: friend_tell.Tell) -> List(Out) {
  friend_invite.offline(tell:)
  |> list.map(fn(effect) { Invited(effect:) })
}

/// The client asked something of its friends.
pub fn friendship_requested(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  asked asked: friendship.Asked,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  friendship_asked(state:, rules:, asked:, own_realm:)
}

/// Whether the player a neighbour invite names is online.
pub fn invited_presence_read(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  name name: String,
  target target: Int,
  online online: Bool,
) -> #(State, List(Out)) {
  neighbour_decided(
    state:,
    effects: neighbour_invite.looked_up(
      name:,
      target:,
      online:,
      own: neighbour_sender(state:),
    ),
  )
}

/// The timer of the friend invite `invite` ran out.
pub fn invite_timer_fired(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  invite invite: Int,
) -> #(State, List(Out)) {
  let #(invites, effects) = friend_invite.due(invites: state.invites, invite:)
  invite_decided(state:, invites:, effects:)
}

/// The timer of the neighbour invite ran out.
pub fn neighbour_invite_timer_fired(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
) -> #(State, List(Out)) {
  let #(neighbouring, effects) =
    neighbour_invite.due(
      state: state.neighbouring,
      own: neighbour_sender(state:),
    )
  neighbour_decided(state: State(..state, neighbouring:), effects:)
}

/// The next round of the account friends' status is due. A round of a connection that is ending
/// reads nothing and starts no other.
pub fn account_round_fired(
  state state: State,
  rules rules: Rules,
  now _now: Now,
) -> #(State, List(Out)) {
  case rules.ending_by_ms {
    Some(_) -> #(state, [])
    None ->
      account_status_decided(
        state:,
        decided: account_status.fired(state: state.account_status),
      )
  }
}

/// The next round of the friends' and neighbours' status is due. A round of a connection that is
/// ending reads nothing and starts no other.
pub fn friend_round_fired(
  state state: State,
  rules rules: Rules,
  now _now: Now,
) -> #(State, List(Out)) {
  case rules.ending_by_ms {
    Some(_) -> #(state, [])
    None ->
      friends_decided(
        state:,
        decided: friend_status.fired(
          state: state.friends,
          held: state.friendships,
          neighbours: state.neighbouring.neighbours,
        ),
      )
  }
}
