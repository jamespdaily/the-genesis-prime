//// What the who list shows of the player and whom it is hidden from.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_out.{type Out, Listed}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{AsCarried, AsFrame, AsLine}
import genesis_prime/character/chat/chat
import genesis_prime/character/guild/guild
import genesis_prime/character/who_list
import genesis_prime/data/message/friendship_presence
import genesis_prime/data/message/who_request.{type WhoRequest}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/platform/store/store.{AccountId}
import genesis_prime/platform/who_index
import genesis_prime/shared/chat/who
import gleam/list
import gleam/option

/// What the who list shows of the player now.
pub fn who_row(state state: State, rules rules: Rules) -> who.WhoPlayer {
  let AccountId(account_id) = rules.account_id
  who.WhoPlayer(
    character_id: store.character_id_number(id: state.character_id),
    name: state.loaded.name,
    realm_name: rules.realm_name,
    // The guild's name, never a circle's: the list's search field is a guild's name.
    guild_name: option.map(guild.the_guild(state.guild), fn(guild) {
      guild.name
    }),
    level: state.loaded.level,
    race_id: state.loaded.race_id.value,
    class_id: state.loaded.class_id.value,
    sex: state.loaded.gender,
    faction_id: state.loaded.faction_id,
    path: state.loaded.path,
    world_zone_id: chat.world_zone_id(state.chat),
    account_id:,
    nickname: option.unwrap(state.status.stored.social.display_name, ""),
    public_note: state.status.stored.social.public_note,
    presence: state.status.presence,
  )
}

/// The row the who index is told of the player: what the list shows, and whom it is kept from.
pub fn listed_row(
  state state: State,
  rules rules: Rules,
) -> who_index.WhoRow(who.WhoPlayer) {
  let player = who_row(state:, rules:)
  who_index.WhoRow(
    character_id: player.character_id,
    connection: rules.connection,
    player:,
    hides: hides(state:),
    account_id: player.account_id,
  )
}

/// Whom the player hides from.
pub fn hides(state state: State) -> who_index.Hides {
  who_index.Hides(
    invisible: state.status.presence == friendship_presence.Invisible,
    ignored: state.ignored,
  )
}

/// The who list's state after a step of it, and what the step decided, as the host carries it
/// out.
pub fn who_decided(
  state state: State,
  decided decided: #(who_list.State, List(who_list.Effect)),
) -> #(State, List(Out)) {
  let #(who, effects) = decided
  let #(logs, frames, carried) =
    character_step.sorted(effects:, by: fn(effect) {
      case effect {
        who_list.Log(level:, text:) -> AsLine(level:, text:)
        who_list.Send(frame:) -> AsFrame(frame:)
        who_list.Shell(effect:) -> AsCarried(Listed(effect:))
      }
    })
  let #(state, written) =
    character_step.writing(state: State(..state, who:), frames:)
  #(state, list.flatten([logs, written, carried]))
}

/// The player entered the world: its row is told to the who list.
pub fn who_entered(
  state state: State,
  rules rules: Rules,
  now _now: Now,
) -> #(State, List(Out)) {
  who_decided(
    state:,
    decided: who_list.entered(state: state.who, row: listed_row(state:, rules:)),
  )
}

/// The client's /who.
pub fn who_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  request request: WhoRequest,
) -> #(State, List(Out)) {
  who_decided(
    state:,
    decided: who_list.asked(
      state: state.who,
      tables: rules.tables,
      now_ms: now.monotonic_ms,
      asker: who_row(state:, rules:),
      request:,
    ),
  )
}

/// What the who table gave for a /who.
pub fn who_found(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  asker asker: who.WhoPlayer,
  request request: WhoRequest,
  found found: Result(List(who.WhoPlayer), Nil),
) -> #(State, List(Out)) {
  who_decided(
    state:,
    decided: who_list.found(
      state: state.who,
      tables: rules.tables,
      asker:,
      request:,
      found:,
    ),
  )
}

/// The wait to send the who list's row again ran out.
pub fn who_resend_fired(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
) -> #(State, List(Out)) {
  who_decided(state:, decided: who_list.resend(state: state.who))
}
