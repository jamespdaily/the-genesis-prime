//// The character's home: a visit to another's, the way home, who may enter and the settling on
//// a plot.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Log, ToLink, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/chat/chat
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/decor
import genesis_prime/character/residence/decor_prop
import genesis_prime/character/residence/privacy
import genesis_prime/character/residence/residence_map
import genesis_prime/character/residence/skyplot_property
import genesis_prime/character/residence/visit
import genesis_prime/character/travel_step
import genesis_prime/character/world_entry
import genesis_prime/data/message/housing_visit_asked.{type HousingVisitAsked}
import genesis_prime/data/message/residence_privacy_level.{
  type ResidencePrivacyLevel,
}
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogError, LogInfo, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// The answer to an ask of this feature (`character_ask.HomeReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  reading reading: character_ask.HomeReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadHomeFound(by:, name:, seq:, facts:, answer:) ->
      home_found(state:, rules:, by:, name:, seq:, facts:, answer:)
    character_ask.ReadHomeRead(rows:, facts:, answer:) ->
      home_read(state:, rules:, rows:, facts:, answer:)
    character_ask.ReadPrivacySaved(level:, seq:, answer:) ->
      privacy_saved(state:, level:, seq:, answer:)
    character_ask.ReadHomesListed(seq:, answer:) ->
      homes_listed(state:, rules:, seq:, answer:)
    character_ask.ReadSettling(asker: character_ask.DevCommand, answer:) ->
      settle_answered(state:, answer:)
    character_ask.ReadSettling(asker: character_ask.HousingQuest, answer:) ->
      home_answered(state:, answer:)
  }
}

/// A press of a visit or of the way home (`visit.judge`): the store is asked whose home a name
/// or an identity is, or the player goes home, or is told why not.
pub fn visit_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  asked asked: HousingVisitAsked,
) -> #(State, List(Out)) {
  case visit.judge(asked:, visitor: visitor_of(state:, rules:, facts:)) {
    visit.Searches(by:, name:) ->
      character_step.asks_store(
        state:,
        request: store.Homes(store.FindHome(by:, reader: state.character_id)),
        kind: character_ask.FindingHome(by:, name:, seq:, facts:),
      )
    visit.Saves(level:) ->
      character_step.asks_store(
        state:,
        request: store.Residence(store.SetPrivacy(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          level:,
        )),
        kind: character_ask.SavingPrivacy(level:, seq:),
      )
    visit.Lists ->
      character_step.asks_store(
        state:,
        request: store.Homes(store.ListOpenHomes(
          asker: state.character_id,
          most: privacy.most_listed,
          points: privacy.sample_points,
        )),
        kind: character_ask.ListingHomes(seq:),
      )
    visit.Unsaved(why:) ->
      character_step.answered_intent(
        state:,
        seq:,
        logged: [Log(level: LogInfo, text: why)],
        frames: basics(state:),
      )
    visit.Refused(..) as judged
    | visit.GoesHome as judged
    | visit.Stays(..) as judged
    | visit.Joins(..) as judged ->
      home_judged(state:, rules:, seq:, facts:, judged:)
  }
}

/// The 0x010E of the character's home, none for a character with no home.
fn basics(state state: State) -> List(Frame) {
  case state.residence {
    Some(held) -> [
      world_entry.housing_basics_frame(held, level: state.privacy),
    ]
    None -> []
  }
}

/// The store's answer to the save of who may enter the player's home. The client changes
/// nothing until the 0x010E that follows the save (`opcode.0x10e`).
pub fn privacy_saved(
  state state: State,
  level level: ResidencePrivacyLevel,
  seq seq: Int,
  answer answer: store.ResidenceAnswer,
) -> #(State, List(Out)) {
  let unsaved = fn(log_level, text) {
    let logged = [Log(level: log_level, text:)]
    character_step.answered_intent(state:, seq:, logged:, frames: [])
  }
  case answer {
    store.PrivacySaved -> {
      let state = State(..state, privacy: level)
      character_step.answered_intent(
        state:,
        seq:,
        logged: [],
        frames: basics(state:),
      )
    }
    store.ResidenceNotHeld ->
      unsaved(
        LogWarning,
        "a later login holds the character, so no privacy level was saved",
      )
    store.ResidenceRefused(constraint:) ->
      unsaved(
        LogError,
        "a privacy level was refused by the constraint " <> constraint,
      )
    store.ResidenceSettled(..) | store.ResidenceAlreadySettled(..) ->
      panic as "a privacy save was answered as a settle"
  }
}

/// The store's answer to the ask of the random homes.
pub fn homes_listed(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  answer answer: Option(store.HomeAnswer),
) -> #(State, List(Out)) {
  let frames = case answer {
    Some(store.OpenHomes(homes:)) -> [
      privacy.list_frame(homes:, realm_id: rules.realm_id),
    ]
    None -> []
    Some(store.HomeFound(..))
    | Some(store.HomeRead(..))
    | Some(store.NoHome(..))
    | Some(store.NoOwner) ->
      panic as "the store answered the list of homes with another answer"
  }
  character_step.answered_intent(
    state:,
    seq:,
    logged: character_step.unanswered_logged(answer:),
    frames:,
  )
}

/// The player as a visit is judged for it, its unit's facts beside.
fn visitor_of(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
) -> visit.Visitor {
  visit.Visitor(
    visit: state.visiting,
    residence: state.residence,
    character_id: state.character_id,
    name: state.loaded.name,
    realm_id: rules.realm_id,
    on_a_plot: residence_map.on_a_plot(place: facts.place),
    dead: facts.life.dead,
  )
}

/// The store's answer to whose home was pressed for.
pub fn home_found(
  state state: State,
  rules rules: Rules,
  by by: store.HomeBy,
  name name: String,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  answer answer: Option(store.HomeAnswer),
) -> #(State, List(Out)) {
  let visitor = visitor_of(state:, rules:, facts:)
  let judged = case answer {
    Some(answer) -> visit.found(answer:, by:, name:, visitor:)
    None -> visit.unanswered(visitor:)
  }
  let #(state, outs) = home_judged(state:, rules:, seq:, facts:, judged:)
  #(state, list.append(character_step.unanswered_logged(answer:), outs))
}

/// What a press for a home comes to, the intent settled and the player moved.
fn home_judged(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  judged judged: visit.Judged,
) -> #(State, List(Out)) {
  let settled = fn(logged, frames) {
    character_step.answered_intent(state:, seq:, logged:, frames:)
  }
  let goes = fn(kind) {
    let #(state, told) = settled([], [])
    let #(state, moved) =
      travel_step.to_plots(
        state:,
        rules:,
        health: facts.life.saved_health,
        kind:,
      )
    #(state, list.append(told, moved))
  }
  case judged {
    visit.Refused(code:, name:) ->
      settled([], [decor.named_result_frame(code:, name:)])
    visit.Stays(why:) ->
      settled([Log(level: LogInfo, text: "a visit moved nobody: " <> why)], [])
    visit.GoesHome -> goes(character_message.ToHome)
    visit.Joins(home:) -> goes(character_message.ToVisit(home:))
    visit.Searches(..) | visit.Saves(..) | visit.Unsaved(..) | visit.Lists ->
      panic as "this judgement is acted on where the press is judged"
  }
}

/// The visit's timer fired: the store is asked for what the visit needs of the home. A player
/// on its way out is not judged, and what was to be read is kept.
pub fn visit_due(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  use <- bool.guard(
    when: character_step.between_maps(state) || character_step.stay_held(state:),
    return: #(state, []),
  )
  let #(visiting, due) = visit.due(visit: state.visiting)
  let state = State(..state, visiting:)
  case due {
    Some(#(residence_id, rows)) ->
      character_step.asks_store(
        state:,
        request: store.Homes(store.ReadHome(
          residence_id:,
          reader: state.character_id,
          rows:,
        )),
        kind: character_ask.ReadingHome(rows:, facts:),
      )
    None -> #(state, [])
  }
}

/// The store's answer to a read of the visited home (`visit.read`).
pub fn home_read(
  state state: State,
  rules rules: Rules,
  rows rows: store.HomeRows,
  facts facts: unit_facts.Facts,
  answer answer: Option(store.HomeAnswer),
) -> #(State, List(Out)) {
  let read =
    visit.read(
      tables: rules.tables,
      visit: state.visiting,
      visitor: visitor_of(state:, rules:, facts:),
      rows:,
      answer:,
    )
  let logged = character_step.unanswered_logged(answer:)
  case read {
    visit.Kept(visit: visiting) -> #(State(..state, visiting:), logged)
    // The player goes to its own home: a visitor always holds one, since a visit starts on a
    // plot and only a home's holder comes onto one.
    visit.Unshown(code:, name:) -> {
      let refused =
        ToLink(
          link_message.Frames(frames: [decor.named_result_frame(code:, name:)]),
        )
      let #(state, moved) =
        travel_step.to_plots(
          state:,
          rules:,
          health: facts.life.saved_health,
          kind: character_message.ToHome,
        )
      #(state, list.flatten([logged, [refused], moved]))
    }
    visit.Showing(visit: visiting, frames:, plug:, replaced:) -> {
      // A decor the read took away leaves the props held as standing, so a report of it placed
      // again stands it. A visitor takes no unit down, so the map is told of none.
      let held =
        decor_prop.saved(
          held: state.props,
          unit: state.unit,
          decor_after: visit.shown_decor(visit: visiting, own: state.decor),
        ).0
      // A house that is gone takes its doors with it, and a player inside is put out onto the
      // plot, a marked guess.
      let #(props, put_out) = case replaced {
        False -> #(held, [])
        True -> #(
          decor_prop.house_changed(held:, unit: state.unit).0,
          case decor.inside_at(tables: rules.tables, place: facts.place) {
            True -> [
              ToUnit(unit_message.Place(
                from: state.address,
                place: skyplot_property.skyplot(tables: rules.tables).entry,
              )),
            ]
            False -> []
          },
        )
      }
      let state = State(..state, visiting:, props:)
      let sent = case frames {
        [] -> []
        _ -> [ToLink(link_message.Frames(frames:))]
      }
      let stood = case plug {
        Some(plug) -> [
          character_step.tells_map(
            state:,
            told: map_message.StandPlugs(unit: state.unit, plugs: [plug]),
          ),
        ]
        None -> []
      }
      #(state, list.flatten([sent, stood, put_out]))
    }
  }
}

/// The store is asked to settle the character on the Skyplot property, with the epoch of its
/// login as the fence. The residence is the character's only at the answer.
pub fn settle_asked(
  state state: State,
  rules rules: Rules,
  asker asker: character_ask.SettleAsker,
) -> #(State, List(Out)) {
  character_step.asks_store(
    state:,
    request: store.Residence(store.SettleCharacter(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      housing_property_info_id: skyplot_property.skyplot(tables: rules.tables).property_id,
    )),
    kind: character_ask.Settling(asker:),
  )
}

/// A development command's `!settle`: the info line, then the settle is asked
/// (`settle_answered` reads its answer).
pub fn settle_chosen(
  state state: State,
  rules rules: Rules,
  now _now: Now,
) -> #(State, List(Out)) {
  let #(state, asked) =
    settle_asked(state:, rules:, asker: character_ask.DevCommand)
  #(state, [Log(level: LogInfo, text: "dev command !settle"), ..asked])
}

/// The store's answer to the settle a housing quest asked. The residence is the character's and
/// the client is sent its housing basics (0x010E), which make it take the player as a
/// homeowner. A character a later login holds, or a property the database refused, changes
/// nothing: it is logged, and play goes on; the next login asks again.
pub fn home_answered(
  state state: State,
  answer answer: store.ResidenceAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.ResidenceSettled(residence:)
    | store.ResidenceAlreadySettled(residence:) ->
      character_step.writing(
        state: State(..state, residence: Some(residence)),
        frames: [
          world_entry.housing_basics_frame(residence, level: state.privacy),
        ],
      )
    store.PrivacySaved -> panic as "a settle was answered as a privacy save"
    store.ResidenceNotHeld -> #(state, [
      Log(
        level: LogWarning,
        text: "the home of a housing quest was not saved: a later login or a newer save holds the character",
      ),
    ])
    store.ResidenceRefused(constraint:) -> #(state, [
      Log(
        level: LogError,
        text: "the home of a housing quest was refused by the constraint "
          <> constraint
          <> "; nothing was saved",
      ),
    ])
  }
}

/// The store's answer to a `!settle`. A residence the store made, or the one the character
/// already held, is the character's now and told on one system line; the client is sent its
/// housing basics at the next join (`world_entry`). A character a later login holds, or a
/// property the database refused, changes nothing: it is logged and told on one system line,
/// and play goes on.
pub fn settle_answered(
  state state: State,
  answer answer: store.ResidenceAnswer,
) -> #(State, List(Out)) {
  let held_line = fn(residence: store.HeldResidence, ending: String) {
    "residence "
    <> int.to_string(residence.residence_id)
    <> " on property "
    <> int.to_string(residence.housing_property_info_id)
    <> " "
    <> ending
  }
  let not_saved = fn(log: Out) {
    let #(state, written) =
      character_step.writing(state:, frames: [
        chat.system_line_frame(text: "!settle saved nothing"),
      ])
    #(state, [log, ..written])
  }
  case answer {
    store.ResidenceSettled(residence:) ->
      character_step.writing(
        state: State(..state, residence: Some(residence)),
        frames: [
          chat.system_line_frame(text: held_line(residence, "settled")),
        ],
      )
    store.ResidenceAlreadySettled(residence:) ->
      character_step.writing(
        state: State(..state, residence: Some(residence)),
        frames: [
          chat.system_line_frame(text: held_line(
            residence,
            "was already settled",
          )),
        ],
      )
    store.PrivacySaved -> panic as "a settle was answered as a privacy save"
    store.ResidenceNotHeld ->
      not_saved(Log(
        level: LogWarning,
        text: "dev command !settle saved nothing: a later login or a newer save holds the character",
      ))
    store.ResidenceRefused(constraint:) ->
      not_saved(Log(
        level: LogError,
        text: "dev command !settle was refused by the constraint "
          <> constraint
          <> "; nothing was saved",
      ))
  }
}
