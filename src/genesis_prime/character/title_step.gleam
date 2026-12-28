//// The character's titles: the grant, the revocation and the title shown.

import genesis_prime/character/achievement_earn
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_frame
import genesis_prime/character/character_out.{type Out, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/chat/chat
import genesis_prime/character/title_grant
import genesis_prime/platform/step/step.{type Now, LogError, LogInfo, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/copy.{TitleChanged}
import gleam/int
import gleam/list

/// The answer to an ask of this feature (`character_ask.TitleReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  reading reading: character_ask.TitleReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadSavingTitle(
      title_id:,
      received_unix_seconds:,
      source:,
      answer:,
    ) ->
      titles_answered(
        state:,
        rules:,
        title_id:,
        received_unix_seconds:,
        source:,
        answer:,
      )
    character_ask.ReadRevokingTitle(title_id:, answer:) ->
      title_revoke_answered(state:, title_id:, answer:)
    character_ask.ReadSavingShownTitle(title_id:, answer:) ->
      title_show_answered(state:, title_id:, answer:)
  }
}

/// The warning for each title an earned achievement names that no CharacterTitle row holds.
pub fn missing_title_logs(titled titled: achievement_earn.Titled) -> List(Out) {
  list.map(titled.missing, fn(source) {
    Log(
      level: LogWarning,
      text: "the achievement "
        <> int.to_string(source.achievement_id)
        <> " names the title "
        <> int.to_string(source.title_id)
        <> ", which no CharacterTitle row holds; no title was granted",
    )
  })
}

/// A development command's `!title`: the grant of the CharacterTitle `title_id`
/// (`title_grant.decide`). A title that is granted is asked of the store, with the epoch of the
/// login as the fence, and is the character's only at the answer (`titles_answered`). A title
/// the character holds and one the table lacks change nothing, and are not asked
/// of the store, and are told on one system line.
pub fn title_chosen(
  state state: State,
  rules rules: Rules,
  now now: Now,
  title_id title_id: Int,
) -> #(State, List(Out)) {
  let info = Log(level: LogInfo, text: "dev command !title")
  let told = command_told(state:, info:, text: _)
  let named = "title " <> int.to_string(title_id)
  case
    title_grant.decide(tables: rules.tables, owned: state.titles, title_id:)
  {
    title_grant.Granted -> {
      let #(state, asked) =
        title_save_asked(
          state:,
          rules:,
          title_id:,
          received_unix_seconds: step.unix_seconds_of(now:),
          source: character_ask.ByDevCommand,
        )
      #(state, [info, ..asked])
    }
    title_grant.AlreadyOwned -> told(named <> " is already held")
    title_grant.NoSuchTitle -> told(named <> " is no title")
  }
}

/// A development command that changes nothing: its info log and the one system line that says why.
fn command_told(
  state state: State,
  info info: Out,
  text text: String,
) -> #(State, List(Out)) {
  let #(state, written) =
    character_step.writing(state:, frames: [chat.system_line_frame(text:)])
  #(state, [info, ..written])
}

/// The ask that saves the title `title_id` for the character, with the epoch of the login as the
/// fence: the title is the character's only at the answer.
fn title_save_asked(
  state state: State,
  rules rules: Rules,
  title_id title_id: Int,
  received_unix_seconds received_unix_seconds: Int,
  source source: character_ask.TitleSource,
) -> #(State, List(Out)) {
  character_step.asks_store(
    state:,
    request: store.Titles(store.SaveTitle(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      title_id:,
      received_unix_seconds:,
    )),
    kind: character_ask.SavingTitle(title_id:, received_unix_seconds:, source:),
  )
}

/// The ask for the first of the titles an earn owes that the character still does not own (the
/// others wait behind it, `ByAchievement`), or nothing when none is left: a title an earlier answer
/// saved, or one a table no longer holds, is skipped.
pub fn titles_asked(
  state state: State,
  rules rules: Rules,
  titles titles: List(Int),
  received_unix_seconds received_unix_seconds: Int,
) -> #(State, List(Out)) {
  case titles {
    [] -> #(state, [])
    [title_id, ..rest] ->
      case
        title_grant.decide(tables: rules.tables, owned: state.titles, title_id:)
      {
        title_grant.Granted ->
          title_save_asked(
            state:,
            rules:,
            title_id:,
            received_unix_seconds:,
            source: character_ask.ByAchievement(then: rest),
          )
        title_grant.AlreadyOwned | title_grant.NoSuchTitle ->
          titles_asked(state:, rules:, titles: rest, received_unix_seconds:)
      }
  }
}

/// The store's answer to the save of a granted title. A title the store saved, or one an earlier
/// save whose answer was not seen stored, is the character's now: the client is sent it in
/// 0x18A, and a development command's grant adds one system line. A character a later login
/// holds, or a value the database refused, changes nothing: it is logged (a command's grant also
/// tells the player), and play goes on. A title an earn owes goes on to the next one the earn
/// owes, except after a later login holds the character, which refuses every save that follows.
pub fn titles_answered(
  state state: State,
  rules rules: Rules,
  title_id title_id: Int,
  received_unix_seconds received_unix_seconds: Int,
  source source: character_ask.TitleSource,
  answer answer: store.TitlesAnswer,
) -> #(State, List(Out)) {
  let named = "title " <> int.to_string(title_id)
  let by_command = source == character_ask.ByDevCommand
  let next = fn(state: State, outs: List(Out)) {
    case source {
      character_ask.ByAchievement(then:) -> {
        let #(state, asked) =
          titles_asked(state:, rules:, titles: then, received_unix_seconds:)
        #(state, list.append(outs, asked))
      }
      character_ask.ByDevCommand -> #(state, outs)
    }
  }
  let not_saved = fn(log: Out) {
    case by_command {
      True -> {
        let #(state, written) =
          character_step.writing(state:, frames: [
            chat.system_line_frame(text: named <> " was not saved"),
          ])
        #(state, [log, ..written])
      }
      False -> #(state, [log])
    }
  }
  let granted = fn() {
    let #(state, written) =
      character_step.writing(
        state: State(
          ..state,
          titles: title_grant.with_title(
            owned: state.titles,
            title_id:,
            received_unix_seconds:,
          ),
        ),
        frames: list.append(
          [character_frame.owned_title_frame(title_id:)],
          case by_command {
            True -> [chat.system_line_frame(text: named <> " granted")]
            False -> []
          },
        ),
      )
    next(state, written)
  }
  let grant_named = "the grant of the " <> named
  case answer {
    store.TitleSaved | store.TitleAlreadyStored -> granted()
    store.TitleNotHeld ->
      not_saved(case by_command {
        True ->
          Log(
            level: LogWarning,
            text: "dev command !title saved nothing: a later login or a newer save holds the character",
          )
        False ->
          character_step.not_held_log(
            named: grant_named,
            holder: "a later login",
          )
      })
    store.TitleRefused(constraint:) -> {
      let #(state, outs) =
        not_saved(case by_command {
          True ->
            Log(
              level: LogError,
              text: "dev command !title was refused by the constraint "
                <> constraint
                <> "; nothing was saved",
            )
          False ->
            character_step.refused_log(
              named: grant_named,
              constraint:,
              undone: "saved",
            )
        })
      next(state, outs)
    }
    store.TitleNotOwned ->
      not_saved(Log(
        level: LogError,
        text: "the store answered the save of "
          <> named
          <> " as not owned, which it never answers here; nothing changes",
      ))
  }
}

/// A development command's `!title revoke` (`title_grant.revocation`): a title the character
/// owns and that is not revoked is asked of the store, with the epoch of the login as the fence,
/// and is revoked only at the answer (`title_revoke_answered`). A title the character does not
/// own, or has revoked already, is not asked of the store and is told on one system line.
pub fn title_revoked(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  title_id title_id: Int,
) -> #(State, List(Out)) {
  let info = Log(level: LogInfo, text: "dev command !title revoke")
  let named = "title " <> int.to_string(title_id)
  let told = command_told(state:, info:, text: _)
  case title_grant.revocation(owned: state.titles, title_id:) {
    title_grant.Revokes -> {
      let #(state, asked) =
        character_step.asks_store(
          state:,
          request: store.Titles(store.RevokeTitle(
            account_id: rules.account_id,
            character_id: state.character_id,
            session_epoch: state.saves.session_epoch,
            title_id:,
          )),
          kind: character_ask.RevokingTitle(title_id:),
        )
      #(state, [info, ..asked])
    }
    title_grant.NotOwned -> told(named <> " is not held")
    title_grant.AlreadyRevoked -> told(named <> " is already revoked")
  }
}

/// The store's answer to the revoke of a title. A flag the store set, or one an earlier revoke
/// whose answer was not seen had set, marks the entry revoked: the client is sent 0x18A with the
/// revoked bit, then one system line. A character a later login holds, a title the store has no
/// row for, or a value the database refused changes nothing: it is logged and told on one line.
pub fn title_revoke_answered(
  state state: State,
  title_id title_id: Int,
  answer answer: store.TitlesAnswer,
) -> #(State, List(Out)) {
  let named = "title " <> int.to_string(title_id)
  let revoke_named = "the revoke of the " <> named
  let not_revoked = fn(log: Out) {
    let #(state, written) =
      character_step.writing(state:, frames: [
        chat.system_line_frame(text: named <> " was not revoked"),
      ])
    #(state, [log, ..written])
  }
  case answer {
    store.TitleSaved | store.TitleAlreadyStored ->
      character_step.writing(
        state: State(
          ..state,
          titles: title_grant.with_revoked(owned: state.titles, title_id:),
        ),
        frames: [
          character_frame.revoked_title_frame(title_id:),
          chat.system_line_frame(text: named <> " revoked"),
        ],
      )
    store.TitleNotHeld ->
      not_revoked(character_step.not_held_log(
        named: revoke_named,
        holder: "a later login",
      ))
    store.TitleNotOwned ->
      not_revoked(Log(
        level: LogWarning,
        text: revoke_named
          <> " changed nothing: the store holds no row of the title, which the character owns",
      ))
    store.TitleRefused(constraint:) ->
      not_revoked(character_step.refused_log(
        named: revoke_named,
        constraint:,
        undone: "revoked",
      ))
  }
}

/// The player picked the title `title_id` in the character window (0x078E): a title the character
/// may show and does not show already is asked of the store, with the epoch of the login as the
/// fence, and is shown only at the answer (`title_show_answered`).
pub fn title_show_requested(
  state state: State,
  rules rules: Rules,
  now now: Now,
  title_id title_id: Int,
) -> #(State, List(Out)) {
  let named = "title " <> int.to_string(title_id)
  case
    title_grant.can_show(
      tables: rules.tables,
      owned: state.titles,
      title_id:,
      now_unix_seconds: step.unix_seconds_of(now:),
    )
  {
    False -> #(state, [
      Log(
        level: LogWarning,
        text: "the client chose the shown "
          <> named
          <> ", which the character may not show; nothing is saved",
      ),
    ])
    // Marked guess: the title shown already is not saved again and no copy goes.
    True if title_id == state.loaded.shown_title_id -> #(state, [])
    True ->
      character_step.asks_store(
        state:,
        request: store.Titles(store.SaveShownTitle(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          title_id:,
        )),
        kind: character_ask.SavingShownTitle(title_id:),
      )
  }
}

/// The store's answer to the save of a title the player picked: the title is the character's
/// shown title and the unit is copied it, or nothing changes and the answer is logged. The
/// character sends no frame: the unit writes 0x189 when it applies the copy.
pub fn title_show_answered(
  state state: State,
  title_id title_id: Int,
  answer answer: store.TitlesAnswer,
) -> #(State, List(Out)) {
  let named = "the shown title " <> int.to_string(title_id)
  let nothing = fn(level, text) { #(state, [Log(level:, text:)]) }
  case answer {
    store.TitleSaved -> {
      let #(state, out, _) =
        character_step.copy_sent(
          state: State(
            ..state,
            loaded: store.Character(..state.loaded, shown_title_id: title_id),
          ),
          change: TitleChanged(title_id:),
          before: [],
        )
      #(state, [out])
    }
    store.TitleNotHeld ->
      nothing(
        LogWarning,
        "the save of "
          <> named
          <> " saved nothing: a later login or a newer save holds the character",
      )
    store.TitleRefused(constraint:) ->
      nothing(
        LogError,
        "the save of "
          <> named
          <> " was refused by the constraint "
          <> constraint
          <> "; nothing was saved",
      )
    store.TitleAlreadyStored ->
      nothing(
        LogError,
        "the store answered the save of "
          <> named
          <> " as stored already, which it never answers here; nothing changes",
      )
    store.TitleNotOwned ->
      nothing(
        LogError,
        "the store answered the save of "
          <> named
          <> " as not owned, which it never answers here; nothing changes",
      )
  }
}
