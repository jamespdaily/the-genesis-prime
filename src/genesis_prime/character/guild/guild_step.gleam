//// The character's guild: its founding, what the guild feature decides, and the guild bank's
//// money and items.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, AsksGuildBank, AsksGuildItem, Ends, Guilded, Log, ToLink,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{
  type Sorted, AsCarried, AsFrame, AsLine, AsNothing,
}
import genesis_prime/character/friendship/own_status
import genesis_prime/character/group/group
import genesis_prime/character/guild/founding
import genesis_prime/character/guild/guild
import genesis_prime/character/guild/guild_bank
import genesis_prime/character/guild/guild_invite
import genesis_prime/character/guild/guild_items
import genesis_prime/character/interaction
import genesis_prime/character/item/currency
import genesis_prime/character/item/holding_step.{ItemsLeft}
import genesis_prime/character/item/inventory
import genesis_prime/character/mail/mail_step
import genesis_prime/character/trade/trade
import genesis_prime/data/message/guild_bank_money_request.{
  type GuildBankMoneyRequest,
}
import genesis_prime/data/message/guild_bank_tab_open.{type GuildBankTabOpen}
import genesis_prime/data/message/guild_bank_tab_request.{
  type GuildBankTabRequest,
}
import genesis_prime/data/message/guild_operation_request.{
  type GuildOperationRequest,
}
import genesis_prime/data/message/guild_perk_activate.{type GuildPerkActivate}
import genesis_prime/data/message/guild_register
import genesis_prime/data/message/guild_result
import genesis_prime/data/message/guild_standard_change.{
  type GuildStandardChange,
}
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogError, LogInfo, LogWarning}
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/guild/guild_tell
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/unit/unit_facts
import gleam/list
import gleam/option.{None, Some}

/// The answer to an ask of this feature (`character_ask.GuildReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.GuildReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadFoundingGuild(founding:, held:, seq:, answer:) ->
      guild_founded(state:, rules:, now:, founding:, held:, seq:, answer:)
    character_ask.ReadBank(guild:, seq:, answer:) ->
      bank_money_answered(state:, guild:, seq:, answer:)
    character_ask.ReadGuildItems(seq:, facts:, bag:) ->
      bank_items_answered(state:, rules:, now:, facts:, seq:, bag:)
  }
}

/// What the guild feature reads of this character.
pub fn guild_player(state state: State, rules rules: Rules) -> guild.Player {
  guild.Player(
    connection: rules.connection,
    character_id: state.character_id,
    name: state.loaded.name,
    account_id: rules.account_id,
    session_epoch: state.saves.session_epoch,
    level: state.loaded.level,
    path: state.loaded.path,
    tables: rules.tables,
  )
}

/// The client's 0x04A6, a new standard, which the unit forwards: settled first, as the guilds
/// service answers it on its own.
pub fn standard_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  message message: GuildStandardChange,
) -> #(State, List(Out)) {
  let #(state, outs) =
    guild_asked(state:, asked: fn() {
      guild.standard_asked(
        state: state.guild,
        player: guild_player(state:, rules:),
        registrar: interaction.unit_window_held(
          window: state.window,
          kind: interaction.registrar_kind,
          player: character_step.standing_of(state:, place: facts.place),
          facts:,
          tables: rules.tables,
        ),
        message:,
        realm_id: rules.realm_id,
        now_ms: now.monotonic_ms,
      )
    })
  #(state, [ToLink(link_message.Settled(seq:, frames: [])), ..outs])
}

/// What the guild feature decides of a client's request, which a leaving player's is dropped
/// without.
fn guild_asked(
  state state: State,
  asked asked: fn() -> #(guild.State, List(guild.Effect)),
) -> #(State, List(Out)) {
  case state.leaving {
    Some(_) ->
      character_step.dropped(
        state:,
        what: "a guild request of a leaving player",
      )
    None -> guild_decided(state:, decided: asked())
  }
}

/// The guild feature's new state and what it decided, as outs in the order made.
pub fn guild_decided(
  state state: State,
  decided decided: #(guild.State, List(guild.Effect)),
) -> #(State, List(Out)) {
  let #(state, parts) = guild_parts(state:, decided:)
  character_step.in_order(state:, parts:)
}

/// The guild feature's new state and what each thing it decided is to the character. A
/// nameplate's copy is counted in the state, so it is made here.
fn guild_parts(
  state state: State,
  decided decided: #(guild.State, List(guild.Effect)),
) -> #(State, List(Sorted(Out))) {
  let #(guild, effects) = decided
  list.map_fold(effects, State(..state, guild:), fn(state, effect) {
    case effect {
      guild.Log(level:, text:) -> #(state, AsLine(level:, text:))
      guild.Send(frame:) -> #(state, AsFrame(frame:))
      guild.Shell(effect:) -> #(state, AsCarried(Guilded(effect:)))
      // Read by the step that took the delivery, which asks the store.
      guild.Mailed -> #(state, AsNothing)
      // Kept in the character's own status, as the holomark's choice is.
      guild.Picks(account_id:, guild:) -> {
        let write = own_status.WritesNameplate(guild:)
        let #(state, ask) =
          character_step.store_ask(
            state:,
            request: own_status.request(
              write:,
              account_id:,
              character_id: state.character_id,
              session_epoch: state.saves.session_epoch,
            ),
            kind: character_ask.SavingOwnStatus(write:),
          )
        #(state, AsCarried(ask))
      }
      guild.Calls(creature_id:, lasts_ms:) -> #(
        state,
        AsCarried(character_step.tells_map(
          state:,
          told: map_message.CallCreature(
            unit: state.unit,
            creature_id:,
            lasts_ms:,
          ),
        )),
      )
      guild.Shows -> {
        let #(state, out) = character_step.guild_shown(state:)
        #(state, AsCarried(out))
      }
    }
  })
}

/// The client's 0x0481: a refusal is answered at once, an accepted founding asks the store, and
/// the intent stays unsettled until the answer.
pub fn guild_registered(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  register register: guild_register.GuildRegister,
) -> #(State, List(Out)) {
  let founder =
    founding.Founder(
      registrar: interaction.registrar_held(
        window: state.window,
        unit_id: register.unit_id,
        player: character_step.standing_of(state:, place: facts.place),
        facts:,
        tables: rules.tables,
      ),
      level: state.loaded.level,
      kinds: list.map(state.guild.guilds, fn(guild) { guild.kind }),
      credits: currency.credits(currencies: state.currencies),
    )
  case founding.checked(tables: rules.tables, request: register, founder:) {
    Error(result) -> founding_refused(state:, seq:, result:)
    Ok(founding) ->
      character_step.asks_store(
        state:,
        request: store.Guilds(store.FoundGuild(
          kind: founding.kind,
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          name: founding.name,
          ranks: founding.ranks,
          currency_type_id: currency.credits_type,
          held: founder.credits,
          cost: founding.cost,
          banner: founding.banner,
        )),
        kind: character_ask.FoundingGuild(
          founding:,
          held: founder.credits,
          seq:,
        ),
      )
  }
}

/// A founding refused with `result`, which is about no guild yet.
fn founding_refused(
  state state: State,
  seq seq: Int,
  result result: guild_result.GuildResult,
) -> #(State, List(Out)) {
  guild_refused(state:, seq:, guild_id: 0, result:)
}

/// A founding or a bank move refused with `result`, about the guild `guild_id` (0 for a
/// founding): the client is told, and the intent is settled.
fn guild_refused(
  state state: State,
  seq seq: Int,
  guild_id guild_id: Int,
  result result: guild_result.GuildResult,
) -> #(State, List(Out)) {
  guild_settled(state:, seq:, decided: #(
    state.guild,
    guild.refused(state: state.guild, guild_id:, result:),
  ))
}

/// The client's intent `seq` settled with what the guild feature decided of it.
fn guild_settled(
  state state: State,
  seq seq: Int,
  decided decided: #(guild.State, List(guild.Effect)),
) -> #(State, List(Out)) {
  let #(state, parts) = guild_parts(state:, decided:)
  let #(logs, frames, carried) =
    character_step.sorted(effects: parts, by: fn(part) { part })
  character_step.intent_settled(
    state:,
    seq:,
    before: list.append(logs, carried),
    frames:,
    told: character_step.quiet,
    copied: [],
  )
}

/// The store's answer to a founding: the guild is taken as the character's, its credits are the
/// price less, or the client is told why nothing was founded.
pub fn guild_founded(
  state state: State,
  rules rules: Rules,
  now now: Now,
  founding founding: founding.Founding,
  held held: Int,
  seq seq: Int,
  answer answer: store.GuildsAnswer,
) -> #(State, List(Out)) {
  let named = "the founding of the guild " <> founding.name
  case answer {
    store.GuildFounded(guild_id:) -> {
      let now_unix_ms = step.unix_milliseconds(now:)
      // A founding with no price moves no credits, so the purse is left as it is and no
      // message of it goes.
      let #(state, purse) = case founding.cost > 0 {
        True -> {
          let total = held - founding.cost
          let currencies =
            currency.with_amount(
              currencies: state.currencies,
              currency_type_id: currency.credits_type,
              total:,
            )
          #(State(..state, currencies:), [
            currency.changed_frame(
              currency_type_id: currency.credits_type,
              total:,
            ),
          ])
        }
        False -> #(state, [])
      }
      let guild =
        store.GuildStanding(
          guild_id:,
          kind: founding.kind,
          name: founding.name,
          message_of_the_day: "",
          info_message: "",
          created_ms: now_unix_ms,
          ranks: founding.ranks,
          member_count: 1,
          bank_money: 0,
          bank_use: store.no_bank_use,
          influence: 0,
          bonus_used: 0,
          bank_tabs: [],
          flags: 0,
          perks: [],
          banner: founding.banner,
          member: store.GuildMemberRow(
            character_id: state.character_id,
            rank_index: 0,
            name: state.loaded.name,
            gender: state.loaded.gender,
            class_id: state.loaded.class_id,
            path: state.loaded.path,
            level: state.loaded.level,
            last_saved_ms: now_unix_ms,
            note: "",
          ),
        )
      let #(state, parts) =
        guild_parts(
          state:,
          decided: guild.founded(
            state: state.guild,
            player: guild_player(state:, rules:),
            guild:,
            now_unix_ms:,
          ),
        )
      let #(logs, frames, carried) =
        character_step.sorted(effects: parts, by: fn(part) { part })
      character_step.intent_settled(
        state:,
        seq:,
        before: list.append(logs, carried),
        frames: list.append(frames, purse),
        told: character_step.quiet,
        copied: [],
      )
    }
    store.FounderInGuild ->
      founding_refused(state:, seq:, result: founding.kind.full_at_founding)
    store.GuildNameHeld ->
      founding_refused(state:, seq:, result: guild_result.GuildNameUnavailable)
    store.RankNamesAlike ->
      founding_refused(state:, seq:, result: guild_result.DuplicateRankName)
    store.FounderNotHeld -> {
      let #(state, outs) =
        founding_refused(state:, seq:, result: guild_result.UnableToProcess)
      #(state, [
        Log(
          level: LogWarning,
          text: named
            <> " saved nothing: a later login or a newer save holds the character, or it holds other credits",
        ),
        ..outs
      ])
    }
    store.GuildRefused(constraint:) -> {
      let #(state, outs) =
        founding_refused(state:, seq:, result: guild_result.UnableToProcess)
      #(state, [
        Log(
          level: LogError,
          text: named <> " was refused by the constraint " <> constraint,
        ),
        ..outs
      ])
    }
    store.GuildsSettled(..)
    | store.GuildRosterRead(..)
    | store.GuildMembersCounted(..)
    | store.GuildChanged(..)
    | store.GuildNoted(..)
    | store.GuildNewsRead(..)
    | store.GuildChangeRefused(..)
    | store.GuildBankLogRead(..)
    | store.GuildBankTabRead(..)
    | store.GuildStackNotHeld
    | store.GuildInfluenceAdded(..)
    | store.GuildPurseNotHeld
    | store.StaleWriter -> #(state, [
      Ends(level: LogError, text: named <> " was answered as another ask"),
    ])
  }
}

/// What the connection does with a guild tell when it holds no player in the world: an invite
/// is refused, a reply is dropped.
pub fn guild_without_player(tell tell: guild_tell.Tell) -> List(Out) {
  guild_invite.without_player(tell:)
  |> list.map(fn(effect) { Guilded(effect: guild.Inviting(effect:)) })
}

/// Carries out `at` with the guild a client's request at its banker names, refused unless it is
/// the character's own of this realm, in a view that holds, and the banker's window is held.
fn at_the_guild_banker(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  at at: fn(store.GuildId) -> #(State, List(Out)),
) -> #(State, List(Out)) {
  let refused = fn(result) { guild_refused(state:, seq:, guild_id:, result:) }
  let at_the_banker = fn() {
    interaction.unit_window_held(
      window: state.window,
      kind: interaction.guild_bank_kind,
      player: character_step.standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
    )
  }
  case guild.bank_asked(state: state.guild, realm_id:, guild_id:) {
    Error(result) -> refused(result)
    Ok(guild) ->
      case at_the_banker() {
        False -> refused(guild_result.BankerOutOfRange)
        True -> at(guild)
      }
  }
}

/// The client opened a tab of its guild's bank that it has not loaded (0x0477).
pub fn bank_tab_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  message message: GuildBankTabOpen,
) -> #(State, List(Out)) {
  use _ <- at_the_guild_banker(
    state:,
    rules:,
    seq:,
    facts:,
    realm_id: message.realm_id,
    guild_id: message.guild_id,
  )
  guild_settled(
    state:,
    seq:,
    decided: guild.tab_opened(
      state: state.guild,
      player: guild_player(state:, rules:),
      location: message.location,
      now_ms: now.monotonic_ms,
    ),
  )
}

/// The client's item move with its guild's bank (0x0473, 0x0471): one `judged` refuses is
/// answered at once, and one that passes asks the guilds service, with the intent unsettled
/// until its answer.
pub fn bank_item_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  judged judged: fn(guild_items.Holds) ->
    Result(guild_items.Asked, guild_result.GuildResult),
) -> #(State, List(Out)) {
  use guild <- at_the_guild_banker(
    state:,
    rules:,
    seq:,
    facts:,
    realm_id:,
    guild_id:,
  )
  let holds =
    guild_items.Holds(
      tables: rules.tables,
      items: state.items,
      loaded: state.guild.loaded,
      tabs: guild.tab_count(state: state.guild),
      allowed: character_step.allowances_of(state:, rules:),
      offered: trade.offered(trade: state.trade, items: state.items),
      now_unix_ms: step.unix_milliseconds(now:),
    )
  case judged(holds) {
    Error(result) -> guild_refused(state:, seq:, guild_id:, result:)
    Ok(guild_items.Asked(move:, limits:, notes:)) -> {
      let asks =
        AsksGuildItem(
          connection: rules.connection,
          guild:,
          move:,
          limits:,
          account_id: rules.account_id,
          session_epoch: state.saves.session_epoch,
        )
      let asking =
        Some(character_ask.BankingGuild(guild:, seq:, facts:, paying: None))
      #(
        State(..state, asking:),
        list.append(list.map(notes, Log(level: LogInfo, text: _)), [asks]),
      )
    }
  }
}

/// An item moved: the client is told what its bags became. The tabs' changes reach it as
/// they reach every member, by the service's news and in the service's order; the client
/// keeps a bank's items with the guild and apart from its bags (`0x14057d190`,
/// `0x14057d370`), so the two need no order between them.
pub fn bank_items_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  seq seq: Int,
  bag bag: List(store.BagChange),
) -> #(State, List(Out)) {
  let now_unix_ms = step.unix_milliseconds(now:)
  let #(items, frames) =
    list.map_fold(bag, state.items, fn(items, change) {
      bag_changed(rules, now_unix_ms, items, change)
    })
  let held_before = state.items
  holding_step.items_left(
    state:,
    rules:,
    now:,
    facts:,
    seq: Some(seq),
    left: ItemsLeft(
      logs: [],
      frames:,
      items:,
      currencies: state.currencies,
      buyback: state.buyback,
      spend_answered: None,
      timer: fn(after) {
        holding_step.items_timer(before: held_before, after:, now:)
      },
    ),
  )
}

/// What one change of the bags leaves of the held items, and the frame that tells it.
fn bag_changed(
  rules: Rules,
  now_unix_ms: Int,
  items: List(HeldItem),
  change: store.BagChange,
) -> #(List(HeldItem), Frame) {
  let reason = item_frame.guild_bank
  case change {
    store.BagGone(item_guid:) -> #(
      inventory.without(items:, guid: item_guid),
      item_frame.item_removed_frame(guid: item_guid, reason:),
    )
    store.BagCounted(item_guid:, count:) -> #(
      inventory.restacked(items:, guid: item_guid, count:),
      item_frame.count_changed_frame(guid: item_guid, count:, reason:),
    )
    store.BagGot(item:) -> #(
      list.append(items, [item]),
      item_frame.held_item_frame(
        tables: rules.tables,
        item:,
        now_unix_ms:,
        reason:,
      ),
    )
  }
}

/// The client's money move with its guild's bank (0x04A8): a refusal is answered at once, and
/// a move made at the held banker's window asks the guilds service, with the intent unsettled
/// until its answer.
pub fn bank_money_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  message message: GuildBankMoneyRequest,
) -> #(State, List(Out)) {
  use guild <- at_the_guild_banker(
    state:,
    rules:,
    seq:,
    facts:,
    realm_id: message.realm_id,
    guild_id: message.guild_id,
  )
  #(
    State(
      ..state,
      asking: Some(character_ask.BankingGuild(
        guild:,
        seq:,
        facts:,
        paying: None,
      )),
    ),
    [
      AsksGuildBank(
        connection: rules.connection,
        guild:,
        amount: guild_bank.amount(written: message.amount),
        held: currency.credits(currencies: state.currencies),
        cap: currency.credits_cap(tables: rules.tables),
        account_id: rules.account_id,
        session_epoch: state.saves.session_epoch,
      ),
    ],
  )
}

/// The guilds service's answer to a money move: the purse as the store holds it (0x0919), or
/// why nothing moved. The bank's money (0x048D) and what the character has taken today
/// (0x04A1) follow as the service's deliveries.
pub fn bank_money_answered(
  state state: State,
  guild guild: store.GuildId,
  seq seq: Int,
  answer answer: Result(Int, guild_result.GuildResult),
) -> #(State, List(Out)) {
  case answer {
    Error(result) -> {
      let store.GuildId(guild_id) = guild
      guild_refused(state:, seq:, guild_id:, result:)
    }
    Ok(total) -> {
      let currencies =
        currency.with_amount(
          currencies: state.currencies,
          currency_type_id: currency.credits_type,
          total:,
        )
      character_step.intent_settled(
        state: State(..state, currencies:),
        seq:,
        before: [],
        frames: [
          currency.changed_frame(
            currency_type_id: currency.credits_type,
            total:,
          ),
        ],
        told: character_step.quiet,
        copied: [],
      )
    }
  }
}

/// A kill paid in full tells the guild the experience it gives before the stop at the highest
/// level, with the characters of the group.
pub fn guild_earned(
  state state: State,
  rules rules: Rules,
  experience experience: Int,
) -> #(State, List(Out)) {
  guild_decided(
    state:,
    decided: guild.earned(
      state: state.guild,
      player: guild_player(state:, rules:),
      experience:,
      group: list.map(group.members(group: state.group), fn(member) {
        store.character_id(member.character_id)
      }),
    ),
  )
}

/// The player entered the world of the realm `own_realm`.
pub fn guild_entered(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  guild_decided(
    state:,
    decided: guild.entered(
      state: state.guild,
      player: guild_player(state:, rules:),
      realm_id: own_realm,
    ),
  )
}

/// The client's guild operation.
pub fn guild_operation_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  request request: GuildOperationRequest,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  guild_asked(state:, asked: fn() {
    guild.operated(
      state: state.guild,
      player: guild_player(state:, rules:),
      request:,
      realm_id: own_realm,
      now_ms: now.monotonic_ms,
    )
  })
}

/// The client's activation of a guild perk.
pub fn guild_perk_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  request request: GuildPerkActivate,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  guild_asked(state:, asked: fn() {
    guild.activation_asked(
      state: state.guild,
      player: guild_player(state:, rules:),
      request:,
      realm_id: own_realm,
      now_ms: now.monotonic_ms,
    )
  })
}

/// The client's text for a bank tab.
pub fn guild_tab_asked(
  state state: State,
  rules rules: Rules,
  now now: Now,
  request request: GuildBankTabRequest,
  own_realm own_realm: Int,
) -> #(State, List(Out)) {
  guild_asked(state:, asked: fn() {
    guild.tab_asked(
      state: state.guild,
      player: guild_player(state:, rules:),
      request:,
      realm_id: own_realm,
      now_ms: now.monotonic_ms,
    )
  })
}

/// The guilds service's delivery. Mail it sent the character is asked for after what the
/// delivery itself does.
pub fn guild_delivered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  addressed addressed: guilds_rule.Addressed,
) -> #(State, List(Out)) {
  let #(guild, effects) =
    guild.delivered(
      state: state.guild,
      player: guild_player(state:, rules:),
      addressed:,
      now_unix_ms: step.unix_milliseconds(now:),
    )
  let #(state, outs) = guild_decided(state:, decided: #(guild, effects))
  let #(state, listed) = case list.contains(effects, guild.Mailed) {
    True -> mail_step.mail_waiting(state:, rules:)
    False -> #(state, [])
  }
  #(state, list.append(outs, listed))
}

/// What another player's connection told this one of a guild invite.
pub fn guild_told(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  tell tell: guild_tell.Tell,
) -> #(State, List(Out)) {
  guild_decided(
    state:,
    decided: guild.told(
      state: state.guild,
      player: guild_player(state:, rules:),
      tell:,
      ignores: character_step.ignored_characters(state:),
    ),
  )
}

/// The client's answer to the guild invite it was shown. It is taken from a leaving player too:
/// it needs no unit, and the client has closed its window.
pub fn guild_invite_answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  accepted accepted: Bool,
) -> #(State, List(Out)) {
  guild_decided(
    state:,
    decided: guild.invite_answered(
      state: state.guild,
      player: guild_player(state:, rules:),
      accepted:,
      now_ms: now.monotonic_ms,
    ),
  )
}

/// The wait to watch the guilds service again ran out.
pub fn guild_retry_fired(
  state state: State,
  rules rules: Rules,
  now _now: Now,
) -> #(State, List(Out)) {
  guild_decided(
    state:,
    decided: guild.retry_due(
      state: state.guild,
      player: guild_player(state:, rules:),
    ),
  )
}

/// The timer of the held invite numbered `invite` ran out.
pub fn guild_invite_fired(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  invite invite: Int,
) -> #(State, List(Out)) {
  guild_decided(
    state:,
    decided: guild.invite_due(state: state.guild, number: invite),
  )
}
