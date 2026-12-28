//// The client's bug reports, suggestions and reports about players.

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Ends, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/friendship/friendship
import genesis_prime/character/friendship/friendship_step
import genesis_prime/character/support/report
import genesis_prime/data/message/friendship_add_by_identity.{
  FriendshipAddByIdentity,
}
import genesis_prime/platform/step/step.{type Now, LogError}
import genesis_prime/platform/store/store
import gleam/list
import gleam/option.{type Option, None, Some}

/// The answer to an ask of this feature (`character_ask.ReportReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  reading reading: character_ask.ReportReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadReportSaved(answer:) ->
      report_told(state:, effects: report.saved(answer:))
    character_ask.ReadReportedPlayerFound(facts:, own_realm:, answer:) ->
      case report.found_player(facts:, own: state.character_id, answer:) {
        Ok(plan) -> report_planned(state:, plan:, own_realm:)
        Error(Nil) -> #(state, [
          Ends(
            level: LogError,
            text: "the find of the character a report names was answered with none a find has",
          ),
        ])
      }
    character_ask.ReadPlayerReportSaved(ignore:, own_realm:, answer:) ->
      player_report_saved(state:, rules:, ignore:, own_realm:, answer:)
  }
}

/// The client sent a bug report or a suggestion. The rule logs a refusal at once with no ask; a
/// report that passes asks the store to save it, and the client expects no answer to either.
pub fn report_asked(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  asked asked: report.Asked,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  report_planned(
    state:,
    plan: report.plan(
      asked:,
      own: state.character_id,
      own_realm:,
      invites: state.invites.held,
      tables: rules.tables,
    ),
    own_realm:,
  )
}

/// What the report rule's plan leads to: a log at once, the find of the character a typed name
/// names, or the save of the report.
pub fn report_planned(
  state state: State,
  plan plan: report.Plan,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  case plan {
    report.Settled(effects:) -> report_told(state:, effects:)
    report.FindPlayer(name:, facts:) ->
      character_step.asks_store(
        state:,
        request: friendship.find_request(request: friendship.Request(
          name:,
          mark: friendship.Ignore,
          note: "",
          own_realm:,
        )),
        kind: character_ask.FindingReportedPlayer(facts:, own_realm:),
      )
    report.SavePlayer(draft:) ->
      character_step.asks_store(
        state:,
        request: report.save_player_request(
          draft:,
          character_id: state.character_id,
        ),
        kind: character_ask.SavingPlayerReport(
          ignore: case draft.facts.ignore_permanently {
            True ->
              Some(
                friendship.AddsByIdentity(message: FriendshipAddByIdentity(
                  realm_id: own_realm,
                  character_id: store.character_id_number(
                    draft.reported_character_id,
                  ),
                  friendship_type: friendship_step.ignore_type,
                  note: "",
                )),
              )
            False -> None
          },
          own_realm:,
        ),
      )
    report.Save(draft:) ->
      character_step.asks_store(
        state:,
        request: report.save_request(draft:, character_id: state.character_id),
        kind: character_ask.SavingReport,
      )
  }
}

/// The store's answer to the save of a report about a player: its log line, and, when the row is
/// saved and the report asked to ignore the player, the ignore entry the friendship rule adds as
/// it does for the client's own add (the entry's refusals and its entry frame are the client's
/// usual ones).
pub fn player_report_saved(
  state state: State,
  rules rules: Rules,
  ignore ignore: Option(friendship.Asked),
  own_realm own_realm: Int,
  answer answer: store.SupportAnswer,
) -> #(State, List(Out)) {
  let report.Told(effects:, saved:) = report.player_saved(answer:)
  let #(state, logged) = report_told(state:, effects:)
  case saved, ignore {
    True, Some(asked) -> {
      let #(state, outs) =
        friendship_step.friendship_asked(state:, rules:, asked:, own_realm:)
      #(state, list.append(logged, outs))
    }
    _, _ -> #(state, logged)
  }
}

/// The log lines of the report rule's effects, in order.
pub fn report_told(
  state state: State,
  effects effects: List(report.Effect),
) -> #(State, List(Out)) {
  #(
    state,
    list.map(effects, fn(effect) {
      let report.Log(level:, text:) = effect
      Log(level:, text:)
    }),
  )
}
