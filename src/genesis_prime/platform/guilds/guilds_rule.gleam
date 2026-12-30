//// The guilds service's rule: the one process that orders what is done to a guild and knows
//// which of its members are in the world. Guilds, ranks and members are in the database; the
//// service holds who is online, who is owed its standing, and whether the last settle failed.
//// Each connection's guild feature watches it (`step.Guilds`), tells it a `Message` and turns
//// each `Delivery` into the client's frames.
////
//// The server supervises it under a supervisor of its own, temporary, with three restarts in
//// 60 s (a choice). It makes one store ask at a time and takes no other input while it waits.
////
//// **Settle** is how the service learns the truth: one store transaction raises the guilds
//// service's writer epoch and reads each owed character's standing. A character is owed from
//// its `Enter` until a settle has answered for it, its camp or its connection's end. The first
//// `Enter` starts a timer of 0 ms, whose firing lies behind the entries already in the
//// mailbox, so one settle answers them all.
////
//// ```
//// enter:   conn ── Enter ──▶ guilds ── timer 0 ms ──▶ guilds
////          guilds ── SettleGuilds(owed) ──▶ store ── GuildsSettled ──▶ guilds ── Standing ──▶ each owed
////                 ── MemberChanged ──▶ the members online that were known before the settle
////                 ── Notice(MemberOnline) ──▶ the same, for a character that arrived
//// roster:  conn ── Roster ──▶ guilds ── ReadGuildRoster ──▶ store
////          guilds ── RosterPart ... RosterPart(done) ──▶ conn; Done(None) ──▶ conn
//// camp:    conn ── Absent ──▶ guilds ── MemberChanged, Notice(MemberOffline) ──▶ the others
//// change:  conn ── Change ──▶ guilds ── ChangeGuild(epoch) ──▶ store ── GuildChanged ──▶ guilds
////          join:    Standing, Done ──▶ joiner; MemberChanged, Notice ──▶ the members online
////          leave:   Standing(None), Done ──▶ leaver; MemberGone, Notice ──▶ the others
////          kick:    Notice, Standing(None) ──▶ target; MemberGone, Notice ──▶ the others
////          disband: Notice, Standing(None) ──▶ each member online
////          ranks:   Notice, RanksChanged ──▶ the members online
////          moves:   MemberChanged ..., Notice (none for a note) ──▶ the members online
////          texts:   MessageChanged or InfoChanged ──▶ the members online
////          each:    Done ──▶ actor
//// bank:    conn ── BankMoney, asked ──▶ guilds ── ChangeGuild(MoveMoney) ──▶ store
////          guilds ── BankAnswered ──▶ the asker; FundsChanged ──▶ the members online;
////                    BankUseChanged ──▶ the asker
//// item:    conn ── BankItem, asked ──▶ guilds ── ChangeGuild(MoveItem) ──▶ store
////          guilds ── BankAnswered ──▶ the asker; BankItemsChanged ──▶ the members online;
////                    BankUseChanged ──▶ the asker, after a withdrawal
//// content: conn ── BankTab ──▶ guilds ── ReadGuildBankTab ──▶ store
////          guilds ── TabRead ──▶ conn
//// repair:  conn ── BankRepair, asked ──▶ guilds ── ChangeGuild(PayRepair) ──▶ store
////          guilds ── BankAnswered, FundsChanged, BankUseChanged, as a bank move
//// flags:   the change SetFlags, as a change above: FlagsChanged ──▶ the members online
//// tax:     conn ── TaxPaid ──▶ guilds: the guild joins the next batch, whose answer holds the
////          money in its bank; FundsChanged ──▶ the members online. The loot's own transaction
////          wrote the money, so a lost notice loses no credit: the next change tells the sum.
//// banner:  the change SetBanner, as a change above: InfluenceChanged and BannerChanged ──▶ the
////          members online, each of whose units draws the new holomark.
//// log:     conn ── BankLog ──▶ guilds ── ReadGuildBankLog ──▶ store
////          guilds ── BankLogRead, Done ──▶ conn
//// kill:    conn ── Earned ──▶ guilds: summed by guild; the first after a batch starts 10 s
////          guilds ── AddGuildInfluence(epoch, every sum) ──▶ store ── GuildInfluenceAdded
////          guilds ── InfluenceChanged ──▶ the members online of each guild that gained
//// perk:    the changes BuyPerk and ActivatePerk, as a change above:
////          bought: InfluenceChanged, PerkUnlocked ──▶ the members online
////          activated: InfluenceChanged, PerkActive ──▶ the members online
////          the end: the timer of the earliest end ──▶ guilds ── PerkEnded ──▶ the members online
//// news:    conn ── News ──▶ guilds ── ReadGuildNews ──▶ store
////          guilds ── NewsRead ──▶ conn; a change that adds lines: NewsAdded ──▶ the members
////          online
//// tab:     the changes BuyTab and NameTab, as a change above:
////          bought: InfluenceChanged, TabBought, Notice ──▶ the members online
////          named:  TabNamesChanged ──▶ the members online
//// delete:  link ── CharacterGone ──▶ guilds ── CountGuildMembers ──▶ store
////          store ── GuildMembersCounted ──▶ guilds ── MemberGone ──▶ the members online
//// ```
////
//// What fails, and what a client sees. The times are guesses the server makes.
//// - **A settle gets no certain answer** (the store unavailable, not running, or no answer in
////   5 s): each owed character is sent `Unsettled` and stays owed. An `Enter` meanwhile joins
////   them, a roster request is refused with UnableToProcess, and only the retry timer (5 s)
////   asks again.
//// - **A change the store was not running for:** `Done(UnableToProcess)`, nobody owed.
//// - **A change that may or may not have committed:** the actor and the guild's members
////   online are sent `Unsettled` and settled in the same step. That settle sends each its
////   standing and then ends the actor's request; its failure ends it with UnableToProcess.
//// - **A bank move** is refused with UnableToProcess, with nothing written, when the store was
////   not running, when nothing is settled or when less than 1.5 s of the connection's wait is
////   left. One that may or may not have committed is answered `Unknown`, on which the
////   connection ends, and then the guild's members online are unsettled and settled.
//// - **An item move** fails as a bank move does.
//// - **A tab's content** is read in the service's turn, so a change of the tab is told either
////   before the content or after it. A read with no certain answer is `TabRead` with
////   UnableToProcess.
//// - **A batch of influence gets no certain answer:** it is dropped and never asked again, so
////   it is not added twice, and nobody is unsettled. One that was certainly not written, for
////   want of a store or under an old epoch, which a settle then renews, keeps its sums for
////   the next. While the last settle failed, none is asked and the sums wait. The sums of the
////   last 10 s are lost when the service stops. The taxed guilds of a batch go the same way:
////   only the notice of their bank's sum is lost.
//// - **The end of a perk** is held from each settle's standings and each activation. After a
////   restart or an unsettled guild the settle that follows sets it anew. A guild with no member
////   online has none to tell, and the store holds a perk past its end as not active.
//// - **A roster read gets no certain answer:** `Done(UnableToProcess)`. Nothing was written,
////   so nothing is owed.
//// - **A count after a delete gets no certain answer,** or the last settle failed: nobody is
////   told, and the clients' counts stay old until the next 0x4A3, 0x4A2 or 0x493 reaches
////   them.
//// - **A roster request or a change 5 s old** as the service takes it:
////   `Done(UnableToProcess)`, no ask.
//// - **A connection ends** `Crashed`: its character is offline to the others. `Stopped`: the
////   server is stopping, and nothing is sent.
//// - **A message from a connection that is not the character's present one** is dropped.
////   An `Enter` from a newer connection, one with a higher number, takes the place.
//// - **The service crashes:** its supervisor restarts it holding nothing. Each connection's
////   watch ends, so each enters again and is sent its standing. No such Enter is an arrival,
////   so nobody is told that a member came online.

import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/guild_standard.{type GuildStandard}
import genesis_prime/platform/guilds/guild_influence
import genesis_prime/platform/last_online
import genesis_prime/platform/step/step.{
  type ConnectionId, type Now, type ServiceInput, type ServiceStep, type TimerId,
  type WatchId, Ask, AskId, CancelServiceTimer, Connection, ConnectionId,
  Effects, EffectsThenAsk, Log, LogInfo, LogLine, LogWarning, OwnEffect, Rule,
  Send, StartServiceTimer, Stop, Stopping, TimerId, Unwatch, Watch, WatchId,
}
import genesis_prime/platform/store/store.{
  type CharacterId, type GuildId, type GuildMemberRow, type GuildStanding,
  GuildMemberRow, GuildStanding,
}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The service's name in its rule and its log lines.
const rule_name = "guilds"

/// The least time, in milliseconds, a connection must still wait for a bank move to be asked of
/// the store; with less, the move is refused and nothing is written. A guess the server makes.
const least_bank_ms = 1500

/// How long the service waits, in milliseconds: for the store's answer, before it settles
/// again, and at most between a connection sending a request and the service taking it.
/// `roster_part` is the most members one `RosterPart` carries; `batch_ms` how long the
/// experience of kills is summed before the store is asked to add it. All are guesses the
/// server makes. `influence` is the client's cap and daily bonus, which the server's start
/// takes from its tables.
pub type Settings {
  Settings(
    ask_ms: Int,
    retry_ms: Int,
    request_ms: Int,
    roster_part: Int,
    batch_ms: Int,
    influence: guild_influence.Limits,
  )
}

/// What the service is told.
pub type Message {
  /// The connection says what its character does.
  FromCharacter(
    connection: ConnectionId,
    character: CharacterId,
    command: Command,
  )
  /// Character select deleted a member of `guild`.
  CharacterGone(guild: GuildId, character: CharacterId)
}

/// What a character's connection tells. `sent_ms` is the sender's monotonic clock.
pub type Command {
  /// The character is in the world at `level` on the path `path`: at its entry, at a level or
  /// path change, at a founding and after a new watch. `arrived` is True only for a character
  /// that comes into the world. `enter_number` counts the Enters the connection has sent, this
  /// one included; the standing that answers it carries it.
  Enter(level: Int, path: Int, arrived: Bool, enter_number: Int)
  /// 0x4A8: the character moves credits between its purse and the bank of the guild. It is
  /// asked, not told, and the service answers each one exactly once with `BankAnswered`.
  /// `held` is what the connection's purse holds and `cap` the most it takes; `answer_by_ms` is
  /// the monotonic time at which the connection gives up.
  BankMoney(
    guild: GuildId,
    amount: Int,
    held: Int,
    cap: Int,
    account_id: store.AccountId,
    session_epoch: store.SessionEpoch,
    answer_by_ms: Int,
  )
  /// 0x473 or 0x471: an item moves into, out of or inside the bank of the guild. It is asked,
  /// not told, and answered once with `BankAnswered`, as `BankMoney` is.
  BankItem(
    guild: GuildId,
    move: store.BankItemMove,
    limits: store.BankItemLimits,
    account_id: store.AccountId,
    session_epoch: store.SessionEpoch,
    answer_by_ms: Int,
  )
  /// 0x14C with a guild: the bank of the guild pays `cost` for a repair of the items `worn`.
  /// It is asked and answered once with `BankAnswered`, as `BankMoney` is.
  BankRepair(
    guild: GuildId,
    worn: List(store.DurabilityChange),
    cost: Int,
    account_id: store.AccountId,
    session_epoch: store.SessionEpoch,
    answer_by_ms: Int,
  )
  /// A looted tax of the character went to the bank of `guild`.
  TaxPaid(guild: GuildId)
  /// 0x477: what the guild's bank tab `tab` holds.
  BankTab(guild: GuildId, tab: Int, sent_ms: Int)
  /// 0x4B1, operation 31: the log `log` of the character's guild (`guild_bank_log.log`).
  BankLog(guild: GuildId, log: Int, sent_ms: Int)
  /// 0x4B1, operation 32: the guild's news list.
  News(guild: GuildId, sent_ms: Int)
  /// The character left the world for character select.
  Absent
  /// 0x4B1, operation 11: the members of the character's guild.
  Roster(guild: GuildId, sent_ms: Int)
  /// The character was paid a kill in full, of `experience` before the stop at the highest
  /// level, in a group of the characters `group`, while its guild is `guild`.
  Earned(experience: Int, group: List(CharacterId), guild: GuildId)
  /// A change of a guild: an invite accepted, or an operation of 0x4B1. `guild_name` is the
  /// name the result shows; `account_id` and `session_epoch` are the login the store holds the
  /// write to.
  Change(
    change: store.GuildChange,
    guild_name: String,
    account_id: store.AccountId,
    session_epoch: store.SessionEpoch,
    sent_ms: Int,
  )
}

/// Which of the three requests a connection may have out a `Done` ends.
pub type Request {
  RosterRequest
  ChangeRequest
  LogRequest
}

/// What the service answers a `BankMoney` or a `BankItem`.
pub type BankAnswer {
  /// The credits moved, and the purse holds `purse`.
  Moved(purse: Int)
  /// The item moved: what the asker's bag became. The tabs' changes reach it as they reach
  /// every member, by `BankItemsChanged`.
  ItemMoved(bag: List(store.BagChange))
  /// The bank paid the repair.
  Repaired
  /// Nothing was written, and `result` says why.
  Refused(result: GuildResult)
  /// The store may or may not have committed the move.
  Unknown
}

/// What the service sends a connection: a `Delivery` for the character `to`.
pub type Addressed {
  Addressed(to: CharacterId, delivery: Delivery)
}

/// A member as a client is shown it. `last_online_days` is 0.0 for a member in the world and
/// below 0.0 for one who is not.
pub type Member {
  Member(row: GuildMemberRow, last_online_days: Float)
}

/// One guild of a character, with its members in the world.
pub type Counted {
  Counted(guild: GuildStanding, online_count: Int)
}

/// What one of a connection's characters is sent.
pub type Delivery {
  /// Every guild of the character as it is, in the order it joined them.
  Standing(guilds: List(Counted), enter_number: Int)
  /// The character is in this guild now, beside those it was in.
  GuildAdded(guild: Counted)
  /// The character is in this guild no more.
  GuildGone(guild: GuildId)
  /// The service cannot say what the character's guilds are now.
  Unsettled
  /// The answer to a `BankMoney` or a `BankItem`, to the asker alone.
  BankAnswered(answer: BankAnswer)
  /// 0x48D: the money in the guild's bank is now `money`.
  FundsChanged(guild: GuildId, money: Int)
  /// 0x48D: the guild's influence and what it has had of today's bonus.
  InfluenceChanged(guild: GuildId, influence: Int, bonus_used: Int)
  /// 0x478 and 0x4BD: the guild bought its bank tab `tab`.
  TabBought(guild: GuildId, tab: Int)
  /// 0x4BD: the guild has the perk now.
  PerkUnlocked(guild: GuildId, perk: Int)
  /// 0x4B6: the perk is active until `active_until_ms`, in Unix milliseconds. `own` for the
  /// member who activated it.
  PerkActive(guild: GuildId, perk: Int, active_until_ms: Int, own: Bool)
  /// 0x4BA: the perk's time is over.
  PerkEnded(guild: GuildId, perk: Int)
  /// 0x489 with its bank bit clear: the guild's news list, the newest first.
  NewsRead(guild: GuildId, read: Result(List(store.GuildNewsLine), GuildResult))
  /// 0x487: one line was added to the guild's news list.
  NewsAdded(guild: GuildId, line: store.GuildNewsLine)
  /// 0x479: the names of the guild's tabs, in their order.
  TabNamesChanged(guild: GuildId, names: List(String))
  /// 0x4A1: the character has taken `bank_use` from the bank today. The asker of a move is sent
  /// it here and not in the answer, which it reads before a `Standing` sent earlier.
  BankUseChanged(guild: GuildId, bank_use: store.BankUse)
  /// 0x489: the newest lines of the guild's bank log `log`, the newest first.
  BankLogRead(guild: GuildId, log: Int, entries: List(store.BankLogEntry))
  /// 0x47a: what the guild's bank tab `tab` holds, or why it cannot be read.
  TabRead(
    guild: GuildId,
    tab: Int,
    read: Result(List(store.HeldItem), GuildResult),
  )
  /// 0x470, 0x46f and 0x476: the tabs' items changed, in this order.
  BankItemsChanged(guild: GuildId, news: List(store.BankNews))
  /// What the bank of the guild the character disbanded held, its money and items, has gone
  /// to it by mail.
  BankMailed
  /// 0x4A3: a member's record.
  MemberChanged(
    guild: GuildId,
    member: Member,
    member_count: Int,
    online_count: Int,
  )
  /// 0x4A2: a member is gone.
  MemberGone(
    guild: GuildId,
    member: CharacterId,
    member_count: Int,
    online_count: Int,
  )
  /// 0x48B: the guild's flags word.
  FlagsChanged(guild: GuildId, flags: Int)
  /// 0x4D0: the guild's standard, and with it each member's holomark.
  BannerChanged(guild: GuildId, banner: GuildStandard)
  /// 0x4C5: the guild's ten ranks.
  RanksChanged(guild: GuildId, ranks: List(store.GuildRank))
  /// 0x4A5: the guild's message of the day.
  MessageChanged(guild: GuildId, text: String)
  /// 0x48F: the guild's info text.
  InfoChanged(guild: GuildId, text: String)
  /// 0x4C9: a result about the player `name`.
  Notice(guild: GuildId, result: GuildResult, name: String, rank_index: Int)
  /// 0x4A0: some of the members; `done` on the last.
  RosterPart(guild: GuildId, members: List(Member), done: Bool)
  /// A request the connection had out is over, with the result to show, if any, about
  /// `name` in the guild `guild`, which the connection's view may no longer hold, and about
  /// the rank slot the request names, 0 for one that names none.
  Done(
    ends: Request,
    guild: GuildId,
    name: String,
    result: Option(GuildResult),
    rank_index: Int,
  )
}

/// Where a character in the world is reached, its level and path, the number of its last
/// Enter, whether it came into the world since a settle last answered for it and, once one did,
/// its member record in each of its guilds and circles.
type Presence {
  Presence(
    connection: ConnectionId,
    watch: WatchId,
    level: Int,
    path: Int,
    enter_number: Int,
    arrived: Bool,
    /// The next settle is to send its records to the members known before: it came into the
    /// world, its level or path changed, or the service did not hold it.
    marked: Bool,
    members: Dict(GuildId, GuildMemberRow),
  )
}

/// What the one ask out is for.
type Asking {
  /// The settle of every owed character.
  Settling
  ReadingRoster(character: CharacterId, guild: GuildId)
  ReadingLog(character: CharacterId, guild: GuildId, log: Int)
  ReadingTab(character: CharacterId, guild: GuildId, tab: Int)
  ReadingNews(character: CharacterId, guild: GuildId)
  /// A move of money or of an item with the bank, whose `caller` waits for the answer.
  Banking(actor: CharacterId, caller: step.CallerId, guild: GuildId)
  /// The count of the members left after `character` was deleted.
  Counting(guild: GuildId, character: CharacterId)
  Changing(actor: CharacterId, change: store.GuildChange, guild_name: String)
  /// The batch of the guilds' influence, for these `sums`, and of the banks of the `taxed`
  /// guilds.
  AddingInfluence(sums: Dict(GuildId, Int), taxed: List(GuildId))
  /// The settle after a change nobody knows the end of, whose actor still has it out.
  SettlingAfter(actor: CharacterId, change: store.GuildChange, name: String)
}

pub opaque type State {
  State(
    settings: Settings,
    online: Dict(CharacterId, Presence),
    /// Characters in the world whose standing no settle has answered for.
    owed: List(CharacterId),
    /// The members of each guild a standing named, as last counted.
    member_counts: Dict(GuildId, Int),
    /// The writer epoch of the last settle, which every change names; `None` before one.
    epoch: Option(Int),
    asking: Option(#(step.AskId, Asking)),
    /// The timer of 0 ms that settles the owed characters runs.
    settle_due: Option(TimerId),
    /// The last settle failed, and the retry timer runs.
    retrying: Option(TimerId),
    /// The experience of each guild's kills that no batch has asked the store to add.
    sums: Dict(GuildId, Int),
    /// The guilds whose bank took a tax that no batch has asked the store to read.
    taxed: List(GuildId),
    /// The batch's timer runs.
    batch_due: Option(TimerId),
    /// When each active perk of the guilds that were settled ends, on the monotonic clock.
    ends: Dict(#(GuildId, Int), Int),
    /// The timer of the earliest of the ends, with that end.
    end_timer: Option(#(TimerId, Int)),
    /// The number of the next watch and the next ask.
    next_number: Int,
  )
}

/// The rule as its service shell runs it, with the client's cap and daily bonus `influence`.
pub fn rule(
  influence influence: guild_influence.Limits,
) -> step.ServiceRule(
  Settings,
  State,
  store.Request,
  Message,
  store.Answer,
  Addressed,
) {
  Rule(
    name: rule_name,
    settings: Settings(
      ask_ms: 5000,
      retry_ms: 5000,
      request_ms: 5000,
      roster_part: 100,
      batch_ms: 10_000,
      influence:,
    ),
    new:,
    step:,
  )
}

/// No character in the world.
pub fn new(settings: Settings) -> State {
  State(
    settings:,
    online: dict.new(),
    owed: [],
    member_counts: dict.new(),
    epoch: None,
    asking: None,
    settle_due: None,
    retrying: None,
    sums: dict.new(),
    taxed: [],
    batch_due: None,
    ends: dict.new(),
    end_timer: None,
    next_number: 1,
  )
}

type Out =
  step.Effect(step.ServiceEffect(Addressed))

/// The new state and the effects that bring the clients up to it.
type Done =
  #(State, List(Out))

/// One input in, the new state and what the shell must do out, and after it the timer moved
/// to the earliest end of a perk.
pub fn step(
  state state: State,
  input input: ServiceInput(Message, store.Answer),
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let #(state, taken) = taken(state:, input:)
  let #(state, moved) = end_timer_moved(state, input.now)
  let after = fn(effects) { list.append(effects, moved) }
  case taken {
    Effects(effects) -> #(state, Effects(after(effects)))
    EffectsThenAsk(effects:, ask:) -> #(
      state,
      EffectsThenAsk(effects: after(effects), ask:),
    )
  }
}

/// What the input itself brings.
fn taken(
  state state: State,
  input input: ServiceInput(Message, store.Answer),
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let now = input.now
  case input.event {
    Stopping(..) -> #(state, Effects([Stop]))
    step.OwnEvent(step.Started) -> done(#(state, []))
    step.OwnEvent(step.Told(message:)) -> told(state:, message:, now:)
    step.OwnEvent(step.ServiceTimerFired(timer:)) ->
      timer_fired(state:, timer:, now:)
    step.OwnEvent(step.ServiceAnswered(ask:, outcome:)) ->
      answered(state:, ask:, outcome:, now:)
    step.WatchEnded(watch:, end:) ->
      done(watch_ended(state:, watch:, end:, now:))
    step.OwnEvent(step.Asked(caller:, message:)) ->
      case message {
        FromCharacter(
          connection:,
          character:,
          command: BankMoney(
            guild:,
            amount:,
            held:,
            cap:,
            account_id:,
            session_epoch:,
            answer_by_ms:,
          ),
        ) ->
          banking_asked(
            state:,
            connection:,
            character:,
            caller:,
            change: store.MoveMoney(guild:, amount:, held:, cap:),
            account_id:,
            session_epoch:,
            answer_by_ms:,
            now:,
          )
        FromCharacter(
          connection:,
          character:,
          command: BankItem(
            guild:,
            move:,
            limits:,
            account_id:,
            session_epoch:,
            answer_by_ms:,
          ),
        ) ->
          banking_asked(
            state:,
            connection:,
            character:,
            caller:,
            change: store.MoveItem(guild:, move:, limits:),
            account_id:,
            session_epoch:,
            answer_by_ms:,
            now:,
          )
        FromCharacter(
          connection:,
          character:,
          command: BankRepair(
            guild:,
            worn:,
            cost:,
            account_id:,
            session_epoch:,
            answer_by_ms:,
          ),
        ) ->
          banking_asked(
            state:,
            connection:,
            character:,
            caller:,
            change: store.PayRepair(guild:, worn:, cost:),
            account_id:,
            session_epoch:,
            answer_by_ms:,
            now:,
          )
        FromCharacter(..) | CharacterGone(..) ->
          panic as "only a bank move is asked of the guilds service"
      }
    step.OwnEvent(step.CreatureNotStarted(..))
    | step.OwnEvent(step.UnitNotStarted(..))
    | step.OwnEvent(step.UnitStarted(..)) ->
      panic as "the guilds service starts no creature and no unit"
  }
}

/// Asks the store a move with the bank, due when the connection gives up, else answers why it
/// is refused.
fn banking_asked(
  state state: State,
  connection connection: ConnectionId,
  character character: CharacterId,
  caller caller: step.CallerId,
  change change: store.GuildChange,
  account_id account_id: store.AccountId,
  session_epoch session_epoch: store.SessionEpoch,
  answer_by_ms answer_by_ms: Int,
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let guild = change.guild
  let left_ms = answer_by_ms - now.monotonic_ms
  case bank_allowed(state, connection, character, guild, left_ms:) {
    Ok(epoch) ->
      ask_by(
        state:,
        effects: [],
        request: store.ChangeGuild(
          epoch:,
          account_id:,
          character_id: character,
          session_epoch:,
          change:,
        ),
        asking: Banking(actor: character, caller:, guild:),
        deadline_ms: answer_by_ms,
      )
    Error(refusal) ->
      done(#(state, [answer(caller, character, Refused(refusal))]))
  }
}

/// The writer epoch a bank move is asked under, else the result it is refused with: the
/// connection must be the character's present one, the service settled, the character a
/// member of the guild, and `left_ms`, what is left of the connection's wait, enough for the
/// store.
fn bank_allowed(
  state: State,
  connection: ConnectionId,
  character: CharacterId,
  guild: GuildId,
  left_ms left_ms: Int,
) -> Result(Int, GuildResult) {
  case dict.get(state.online, character) {
    Ok(presence) if presence.connection == connection -> {
      let view = own_guild(state, character, presence, guild)
      use epoch <- result.try(write_epoch(state, late: False, view:))
      use <- bool.guard(
        left_ms < least_bank_ms,
        Error(guild_result.UnableToProcess),
      )
      Ok(epoch)
    }
    Ok(_) | Error(Nil) -> Error(guild_result.UnableToProcess)
  }
}

/// The writer epoch a change is written under. None is written by a request that is `late`,
/// or while the service retries or has no epoch; otherwise the service's `view` of the asker
/// may refuse it.
fn write_epoch(
  state: State,
  late late: Bool,
  view view: Result(Nil, GuildResult),
) -> Result(Int, GuildResult) {
  case late || state.retrying != None, state.epoch {
    False, Some(epoch) -> result.replace(view, epoch)
    True, _ | False, None -> Error(guild_result.UnableToProcess)
  }
}

/// The reply to a `BankMoney` or a `BankItem`.
fn answer(caller: step.CallerId, to: CharacterId, answer: BankAnswer) -> Out {
  OwnEffect(step.Reply(
    caller:,
    answer: Addressed(to:, delivery: BankAnswered(answer:)),
  ))
}

/// A read the store could not make ends the character's request with that, and `what` it read
/// is logged.
fn unread(
  state: State,
  character: CharacterId,
  ended: Delivery,
  what: String,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  done(
    #(state, [
      warning("the guilds service could not read " <> what),
      ..send(state, character, ended)
    ]),
  )
}

fn done(done: Done) -> #(State, ServiceStep(store.Request, Addressed)) {
  #(done.0, Effects(done.1))
}

/// Ends the step in an ask of the store, numbered and due `ask_ms` from now.
fn ask(
  state state: State,
  effects effects: List(Out),
  request request: store.GuildsRequest,
  asking asking: Asking,
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let deadline_ms = now.monotonic_ms + state.settings.ask_ms
  ask_by(state:, effects:, request:, asking:, deadline_ms:)
}

/// `ask`, due at the monotonic time `deadline_ms`.
fn ask_by(
  state state: State,
  effects effects: List(Out),
  request request: store.GuildsRequest,
  asking asking: Asking,
  deadline_ms deadline_ms: Int,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let #(state, number) = numbered(state)
  let id = AskId(number)
  #(
    State(..state, asking: Some(#(id, asking))),
    EffectsThenAsk(
      effects:,
      ask: Ask(ask: id, request: store.Guilds(request), deadline_ms:),
    ),
  )
}

fn numbered(state: State) -> #(State, Int) {
  #(State(..state, next_number: state.next_number + 1), state.next_number)
}

/// A new timer of the service that ends `after_ms` from now, and the effect that starts it.
fn new_timer(state: State, after_ms after_ms: Int) -> #(State, TimerId, Out) {
  let #(state, number) = numbered(state)
  let timer = TimerId(number)
  #(state, timer, OwnEffect(StartServiceTimer(timer:, after_ms:)))
}

fn told(
  state state: State,
  message message: Message,
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  case message {
    CharacterGone(guild:, character:) -> gone(state:, guild:, character:, now:)
    FromCharacter(
      connection:,
      character:,
      command: Enter(level:, path:, arrived:, enter_number:),
    ) ->
      done(enter(
        state:,
        connection:,
        character:,
        level:,
        path:,
        arrived:,
        enter_number:,
      ))
    // The bank changed whether or not the looter is still here.
    FromCharacter(command: TaxPaid(guild:), ..) -> done(tax_noted(state, guild))
    FromCharacter(connection:, character:, command:) ->
      case dict.get(state.online, character) {
        Ok(presence) if presence.connection == connection ->
          case command {
            Roster(guild:, sent_ms:) ->
              read_asked(
                state:,
                character:,
                presence:,
                guild:,
                sent_ms:,
                now:,
                refused: fn(code) {
                  request_done(RosterRequest, guild, Some(code))
                },
                request: store.ReadGuildRoster(guild),
                asking: ReadingRoster(character:, guild:),
              )
            Absent -> {
              let #(state, effects) = offline(state:, character:, now:)
              done(#(state, [Unwatch(presence.watch), ..effects]))
            }
            Change(change:, guild_name:, account_id:, session_epoch:, sent_ms:) ->
              change_asked(
                state:,
                actor: character,
                presence:,
                change:,
                guild_name:,
                account_id:,
                session_epoch:,
                sent_ms:,
                now:,
              )
            Enter(..) -> panic as "an entry is taken from any connection"
            BankTab(guild:, tab:, sent_ms:) ->
              read_asked(
                state:,
                character:,
                presence:,
                guild:,
                sent_ms:,
                now:,
                refused: fn(code) { TabRead(guild:, tab:, read: Error(code)) },
                request: store.ReadGuildBankTab(guild, tab),
                asking: ReadingTab(character:, guild:, tab:),
              )
            BankLog(guild:, log:, sent_ms:) ->
              read_asked(
                state:,
                character:,
                presence:,
                guild:,
                sent_ms:,
                now:,
                refused: fn(code) {
                  request_done(LogRequest, guild, Some(code))
                },
                request: store.ReadGuildBankLog(guild, log),
                asking: ReadingLog(character:, guild:, log:),
              )
            News(guild:, sent_ms:) ->
              read_asked(
                state:,
                character:,
                presence:,
                guild:,
                sent_ms:,
                now:,
                refused: fn(code) { NewsRead(guild:, read: Error(code)) },
                request: store.ReadGuildNews(guild),
                asking: ReadingNews(character:, guild:),
              )
            BankMoney(..) | BankItem(..) | BankRepair(..) ->
              panic as "a bank move is asked, never told"
            TaxPaid(..) -> panic as "a tax is taken from any connection"
            Earned(experience:, group:, guild:) ->
              done(earned(
                state,
                character,
                presence,
                guild,
                experience:,
                group:,
              ))
          }
        _ -> done(dropped(state))
      }
  }
}

/// A kill counts for the actor's guild, which the connection names, only while another
/// character of its group is a member of that guild in the world.
fn earned(
  state: State,
  actor: CharacterId,
  presence: Presence,
  guild: GuildId,
  experience experience: Int,
  group group: List(CharacterId),
) -> Done {
  let with_a_member =
    dict.has_key(presence.members, guild)
    && list.any(group, fn(other) {
      other != actor && known_member(state, other, guild)
    })
  case with_a_member {
    True -> summed(state, guild, experience)
    False -> #(state, [])
  }
}

fn summed(state: State, guild: GuildId, experience: Int) -> Done {
  let sums =
    dict.upsert(state.sums, guild, fn(sum) {
      option.unwrap(sum, 0) + experience
    })
  batched(State(..state, sums:))
}

/// The guild's bank is read by the next batch.
fn tax_noted(state: State, guild: GuildId) -> Done {
  let taxed = list.unique([guild, ..state.taxed])
  batched(State(..state, taxed:))
}

/// The batch's timer runs, started when none does.
fn batched(state: State) -> Done {
  case state.batch_due {
    Some(_) -> #(state, [])
    None -> batch_timer(state)
  }
}

fn batch_timer(state: State) -> Done {
  let #(state, timer, start) =
    new_timer(state, after_ms: state.settings.batch_ms)
  #(State(..state, batch_due: Some(timer)), [start])
}

/// One ask for every guild with a sum or a tax. While nothing is settled they wait for the
/// next timer.
fn batch(
  state: State,
  now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  use <- bool.guard(
    dict.is_empty(state.sums) && state.taxed == [],
    done(#(state, [])),
  )
  // While nothing may be written the sums stay, and the next timer tries again.
  write_epoch(state, late: False, view: Ok(Nil))
  |> result.map(fn(epoch) {
    ask(
      state: State(..state, sums: dict.new(), taxed: []),
      effects: [],
      request: store.AddGuildInfluence(
        epoch:,
        experience: dict.to_list(state.sums),
        taxed: state.taxed,
        limits: state.settings.influence,
      ),
      asking: AddingInfluence(sums: state.sums, taxed: state.taxed),
      now:,
    )
  })
  |> result.lazy_unwrap(fn() { done(batch_timer(state)) })
}

/// A batch was asked under an epoch a later settle has raised, so nothing of it was written: a
/// settle takes the epoch anew, and the sums wait for the next timer.
fn epoch_renewed(
  state: State,
  now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let #(state, timed) = batch_timer(state)
  ask(
    // The settle asked here answers for those the timer was to settle.
    state: State(..state, settle_due: None),
    effects: [
      warning(
        "the guilds service held an old writer epoch for its guilds' batch, and settles",
      ),
      ..timed
    ],
    request: store.SettleGuilds(state.owed),
    asking: Settling,
    now:,
  )
}

/// Each guild's members online are told its own influence, after one walk of everyone in the
/// world for the whole batch.
fn influence_told(state: State, guilds: List(store.GuildInfluence)) -> Done {
  use <- bool.guard(guilds == [], #(state, []))
  let online = online_of(state, list.map(guilds, fn(one) { one.guild_id }))
  let told =
    list.flat_map(guilds, fn(one) {
      to_each(state, members_of(online, one.guild_id), [
        InfluenceChanged(
          guild: one.guild_id,
          influence: one.influence,
          bonus_used: one.bonus_used,
        ),
      ])
    })
  #(state, told)
}

fn dropped(state: State) -> Done {
  #(state, [
    Log(LogLine(
      level: LogInfo,
      text: "the guilds service dropped a message from a connection that is not the character's",
      about: step.no_one,
    )),
  ])
}

/// The character entered, levelled or watched again: its connection is watched and it is owed
/// its standing. An older connection's entry, taken late, is dropped: connection numbers only
/// rise.
fn enter(
  state state: State,
  connection connection: ConnectionId,
  character character: CharacterId,
  level level: Int,
  path path: Int,
  arrived arrived: Bool,
  enter_number enter_number: Int,
) -> Done {
  let ConnectionId(number) = connection
  case dict.get(state.online, character) {
    Ok(Presence(connection: ConnectionId(present), ..)) if present > number ->
      dropped(state)
    held ->
      taken_in(
        state:,
        connection:,
        character:,
        level:,
        path:,
        arrived:,
        enter_number:,
        held:,
      )
  }
}

fn taken_in(
  state state: State,
  connection connection: ConnectionId,
  character character: CharacterId,
  level level: Int,
  path path: Int,
  arrived arrived: Bool,
  enter_number enter_number: Int,
  held held: Result(Presence, Nil),
) -> Done {
  let marked = case held {
    Ok(held) ->
      held.marked || arrived || level != held.level || path != held.path
    Error(Nil) -> True
  }
  let #(state, presence, effects) = case held {
    Ok(held) if held.connection == connection -> #(
      state,
      Presence(
        ..held,
        level:,
        path:,
        enter_number:,
        arrived: held.arrived || arrived,
        marked:,
      ),
      [],
    )
    held -> {
      let #(state, number) = numbered(state)
      let watch = WatchId(number)
      let #(members, arrived, unwatched) = case held {
        Ok(held) -> #(held.members, held.arrived || arrived, [
          Unwatch(held.watch),
        ])
        Error(Nil) -> #(dict.new(), arrived, [])
      }
      let presence =
        Presence(
          connection:,
          watch:,
          level:,
          path:,
          enter_number:,
          arrived:,
          marked:,
          members:,
        )
      #(state, presence, [
        Watch(watch:, target: Connection(connection)),
        ..unwatched
      ])
    }
  }
  let state =
    State(
      ..state,
      online: dict.insert(state.online, character, presence),
      owed: list.unique([character, ..state.owed]),
    )
  case state.retrying, state.settle_due {
    Some(_), _ -> #(
      state,
      list.append(effects, send(state, character, Unsettled)),
    )
    None, Some(_) -> #(state, effects)
    None, None -> {
      let #(state, timer, start) = new_timer(state, after_ms: 0)
      #(State(..state, settle_due: Some(timer)), list.append(effects, [start]))
    }
  }
}

/// The batch of influence, the settle of the entries or the retry of a failed one. With
/// nobody owed any more, no settle is asked.
fn timer_fired(
  state state: State,
  timer timer: TimerId,
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let ending = case state.end_timer {
    Some(#(running, _)) -> running == timer
    None -> False
  }
  case state.batch_due == Some(timer), ending {
    True, _ -> batch(State(..state, batch_due: None), now)
    False, True -> done(perks_ended(State(..state, end_timer: None), now))
    False, False -> settle_timer_fired(state, timer, now)
  }
}

/// The perks whose time is over, told to the members online of their guilds.
fn perks_ended(state: State, now: Now) -> Done {
  let due =
    dict.filter(state.ends, fn(_, end_ms) { end_ms <= now.monotonic_ms })
  let state = State(..state, ends: dict.drop(state.ends, dict.keys(due)))
  let told =
    dict.keys(due)
    |> list.sort(fn(first, second) { int.compare(first.1, second.1) })
    |> list.flat_map(fn(perk) {
      let #(guild, perk) = perk
      to_each(state, online_members(state, guild), [PerkEnded(guild:, perk:)])
    })
  #(state, told)
}

/// The one timer, set to the earliest end held: cancelled when that end moves or none is
/// left, and started for the new one (`shared/deadline_timer` does the same for the rules
/// that may import it).
fn end_timer_moved(state: State, now: Now) -> Done {
  let earliest =
    dict.fold(state.ends, None, fn(least, _, end_ms) {
      Some(option.map(least, int.min(_, end_ms)) |> option.unwrap(end_ms))
    })
  let set_for = option.map(state.end_timer, fn(running) { running.1 })
  use <- bool.guard(when: set_for == earliest, return: #(state, []))
  let cancelled = case state.end_timer {
    Some(#(timer, _)) -> [OwnEffect(CancelServiceTimer(timer:))]
    None -> []
  }
  case earliest {
    None -> #(State(..state, end_timer: None), cancelled)
    Some(end_ms) -> {
      let #(state, timer, started) =
        new_timer(state, after_ms: int.max(0, end_ms - now.monotonic_ms))
      #(
        State(..state, end_timer: Some(#(timer, end_ms))),
        list.append(cancelled, [started]),
      )
    }
  }
}

/// The ends of the standings' guilds as the standings hold them, in place of what was held of
/// those guilds.
fn ends_read(
  state: State,
  standings: List(store.GuildStanding),
  now: Now,
) -> State {
  // Each guild once, however many of its members the standings are of.
  let read =
    list.map(standings, fn(standing) { #(standing.guild_id, standing) })
    |> dict.from_list
  let kept =
    dict.filter(state.ends, fn(perk, _) { !dict.has_key(read, perk.0) })
  let ends =
    dict.fold(read, kept, fn(ends, guild, standing) {
      list.fold(standing.perks, ends, fn(ends, perk) {
        case perk.active_until_ms {
          Some(until_ms) ->
            dict.insert(
              ends,
              #(guild, perk.perk_id),
              monotonic_of(until_ms, now),
            )
          None -> ends
        }
      })
    })
  State(..state, ends:)
}

/// The monotonic time of a moment the store gives in Unix milliseconds.
fn monotonic_of(unix_ms: Int, now: Now) -> Int {
  now.monotonic_ms + { unix_ms - step.unix_milliseconds(now:) }
}

fn settle_timer_fired(
  state: State,
  timer: TimerId,
  now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let settles = state.settle_due == Some(timer)
  let retries = state.retrying == Some(timer)
  let state = case settles, retries {
    True, _ -> State(..state, settle_due: None)
    False, True if state.owed == [] -> State(..state, retrying: None)
    False, _ -> state
  }
  case settles || retries, state.owed {
    True, [_, ..] ->
      ask(
        state:,
        effects: [],
        request: store.SettleGuilds(state.owed),
        asking: Settling,
        now:,
      )
    _, _ -> done(#(state, []))
  }
}

fn answered(
  state state: State,
  ask ask: step.AskId,
  outcome outcome: step.Outcome(store.Answer),
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let #(out, asking) = case state.asking {
    Some(asking) -> asking
    None -> panic as "an outcome comes only for the ask out"
  }
  assert out == ask as "the service makes one ask at a time"
  let state = State(..state, asking: None)
  case asking, outcome {
    Settling, _ -> done(settle_answered(state, outcome, now))
    SettlingAfter(actor:, change:, name:), _ -> {
      let #(state, effects) = settle_answered(state, outcome, now)
      // Only a settle that succeeded leaves no retry to come.
      let result = case state.retrying {
        None -> None
        Some(_) -> Some(guild_result.UnableToProcess)
      }
      done(ending(#(state, effects), actor, change, name, result))
    }
    Changing(actor:, change:, guild_name:), _ ->
      change_answered(state:, actor:, change:, guild_name:, outcome:, now:)
    Banking(actor:, caller:, guild:), _ ->
      bank_answered(state:, actor:, caller:, guild:, outcome:, now:)
    AddingInfluence(..),
      step.Answer(store.ForGuilds(store.GuildInfluenceAdded(guilds:, banks:)))
    -> {
      let #(state, influence) = influence_told(state, guilds)
      let funds =
        list.flat_map(banks, fn(bank) { funds_told(state, bank.0, bank.1) })
      done(#(state, list.append(influence, funds)))
    }
    // The server is stopping, and nothing more is sent.
    AddingInfluence(..), step.StoppedWaiting -> done(#(state, []))
    AddingInfluence(sums:, taxed:), step.NotRunning -> {
      let #(state, effects) = batch_timer(State(..state, sums:, taxed:))
      done(
        #(state, [
          warning(
            "the guilds service found no store for its guilds' batch, and asks again",
          ),
          ..effects
        ]),
      )
    }
    AddingInfluence(sums:, taxed:),
      step.Answer(store.ForGuilds(store.StaleWriter))
    -> epoch_renewed(State(..state, sums:, taxed:), now)
    AddingInfluence(..), _ ->
      done(
        #(state, [
          warning(
            "the guilds service could not add its guilds' influence and read their banks",
          ),
        ]),
      )
    ReadingLog(character:, guild:, log:),
      step.Answer(store.ForGuilds(store.GuildBankLogRead(entries:)))
    ->
      done(#(
        state,
        list.append(
          send(state, character, BankLogRead(guild:, log:, entries:)),
          send(state, character, request_done(LogRequest, guild, None)),
        ),
      ))
    ReadingLog(character:, guild:, ..), _ ->
      unread(
        state,
        character,
        request_done(LogRequest, guild, Some(guild_result.UnableToProcess)),
        "a bank's log",
      )
    ReadingTab(character:, guild:, tab:),
      step.Answer(store.ForGuilds(store.GuildBankTabRead(items:)))
    -> {
      let read = TabRead(guild:, tab:, read: Ok(items))
      done(#(state, send(state, character, read)))
    }
    ReadingTab(character:, guild:, tab:), _ -> {
      let read =
        TabRead(guild:, tab:, read: Error(guild_result.UnableToProcess))
      unread(state, character, read, "a bank's tab")
    }
    ReadingNews(character:, guild:),
      step.Answer(store.ForGuilds(store.GuildNewsRead(lines:)))
    -> {
      let read = NewsRead(guild:, read: Ok(lines))
      done(#(state, send(state, character, read)))
    }
    ReadingNews(character:, guild:), _ -> {
      let read = NewsRead(guild:, read: Error(guild_result.UnableToProcess))
      unread(state, character, read, "a guild's news")
    }
    ReadingRoster(character:, guild:),
      step.Answer(store.ForGuilds(store.GuildRosterRead(members:)))
    -> done(#(state, roster_read(state:, character:, guild:, members:, now:)))
    ReadingRoster(character:, guild:), _ ->
      unread(
        state,
        character,
        request_done(RosterRequest, guild, Some(guild_result.UnableToProcess)),
        "a roster",
      )
    Counting(guild:, character:),
      step.Answer(store.ForGuilds(store.GuildMembersCounted(member_count:)))
    -> done(removed(state:, guild:, character:, member_count:))
    Counting(..), _ ->
      done(
        #(state, [
          warning("the guilds service could not count a guild's members"),
        ]),
      )
  }
}

fn settle_answered(
  state: State,
  outcome: step.Outcome(store.Answer),
  now: Now,
) -> Done {
  case outcome {
    step.Answer(store.ForGuilds(store.GuildsSettled(epoch:, standings:))) -> {
      let read = list.flat_map(standings, fn(one) { one.guilds })
      let state = ends_read(State(..state, epoch: Some(epoch)), read, now)
      settled(state:, standings:)
    }
    step.Answer(_)
    | step.NotRunning
    | step.EndedBeforeAnswer
    | step.NoAnswerInTime
    | step.StoppedWaiting -> settle_failed(state)
  }
}

/// The name a change's end shows: the member or the rank name the change gives, else the
/// guild's.
fn shown(change: store.GuildChange, guild_name: String) -> String {
  case change {
    store.Kick(name:, ..)
    | store.Promote(name:, ..)
    | store.Demote(name:, ..)
    | store.MakeLeader(name:, ..)
    | store.AddRank(name:, ..)
    | store.RenameRank(name:, ..) -> name
    store.Join(..)
    | store.Leave(..)
    | store.Disband(..)
    | store.RemoveRank(..)
    | store.ModifyRank(..)
    | store.SetMessageOfTheDay(..)
    | store.SetInfo(..)
    | store.SetNote(..)
    | store.MoveMoney(..)
    | store.SetRankBank(..)
    | store.BuyTab(..)
    | store.NameTab(..)
    | store.MoveItem(..)
    | store.PayRepair(..)
    | store.SetFlags(..)
    | store.BuyPerk(..)
    | store.ActivatePerk(..)
    | store.SetBanner(..) -> guild_name
  }
}

fn change_done(
  guild: GuildId,
  name: String,
  result: Option(GuildResult),
  rank_index rank_index: Int,
) -> Delivery {
  Done(ends: ChangeRequest, guild:, name:, result:, rank_index:)
}

/// The end of the change `change`, about the rank slot it names, 0 for none.
fn done_of(
  change: store.GuildChange,
  name: String,
  result: Option(GuildResult),
) -> Delivery {
  let rank_index = case announced(change) {
    Some(#(_, rank_index)) -> rank_index
    None -> 0
  }
  change_done(change.guild, name, result, rank_index:)
}

/// `done`, and after it the end of the actor's change.
fn ending(
  done: Done,
  actor: CharacterId,
  change: store.GuildChange,
  name: String,
  result: Option(GuildResult),
) -> Done {
  let #(state, effects) = done
  let ended = send(state, actor, done_of(change, name, result))
  #(state, list.append(effects, ended))
}

/// Asks the store the change under the epoch of the last settle. A join is refused here only
/// when it is late or nothing is settled: the store reads whether the joiner has a guild.
fn change_asked(
  state state: State,
  actor actor: CharacterId,
  presence presence: Presence,
  change change: store.GuildChange,
  guild_name guild_name: String,
  account_id account_id: store.AccountId,
  session_epoch session_epoch: store.SessionEpoch,
  sent_ms sent_ms: Int,
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let late = now.monotonic_ms - sent_ms > state.settings.request_ms
  let view = case change {
    store.Join(..) -> Ok(Nil)
    store.Leave(..)
    | store.Kick(..)
    | store.Disband(..)
    | store.AddRank(..)
    | store.RemoveRank(..)
    | store.ModifyRank(..)
    | store.RenameRank(..)
    | store.Promote(..)
    | store.Demote(..)
    | store.MakeLeader(..)
    | store.SetMessageOfTheDay(..)
    | store.SetInfo(..)
    | store.SetNote(..)
    | store.MoveMoney(..)
    | store.SetRankBank(..)
    | store.BuyTab(..)
    | store.NameTab(..)
    | store.MoveItem(..)
    | store.PayRepair(..)
    | store.SetFlags(..)
    | store.BuyPerk(..)
    | store.ActivatePerk(..)
    | store.SetBanner(..) -> own_guild(state, actor, presence, change.guild)
  }
  case write_epoch(state, late:, view:) {
    Ok(epoch) ->
      ask(
        state:,
        effects: [],
        request: store.ChangeGuild(
          epoch:,
          account_id:,
          character_id: actor,
          session_epoch:,
          change:,
        ),
        asking: Changing(actor:, change:, guild_name:),
        now:,
      )
    Error(refusal) -> {
      let ended = done_of(change, shown(change, guild_name), Some(refusal))
      done(#(state, send(state, actor, ended)))
    }
  }
}

/// Whether the service's view holds the character as a member of the guild, else the result
/// its request is refused with. One that is owed its standing may be in a guild the service
/// has not read yet, a circle it founded a moment ago.
fn own_guild(
  state: State,
  character: CharacterId,
  presence: Presence,
  guild: GuildId,
) -> Result(Nil, GuildResult) {
  case
    dict.has_key(presence.members, guild),
    list.contains(state.owed, character)
  {
    True, _ -> Ok(Nil)
    False, True -> Error(guild_result.UnableToProcess)
    False, False -> Error(guild_result.NotInThatGuild)
  }
}

/// What the members are told of a change the store wrote, and the actor its end.
fn written_told(
  state: State,
  actor: CharacterId,
  change: store.GuildChange,
  name: String,
  guild_name: String,
  written: store.GuildChangeDone,
  now: Now,
) -> Done {
  case written {
    store.MemberJoined(standing:) -> joined(state, actor, standing)
    store.MemberLeft(member:, member_count:) ->
      left(state, change.guild, name, member, member_count)
    store.MemberKicked(member:, member_count:) ->
      kicked(state, change.guild, guild_name, member, member_count)
      |> ending(actor, change, name, None)
    store.Disbanded(mailed:) -> {
      let #(state, effects) =
        disbanded(state, change.guild, guild_name)
        |> ending(actor, change, name, None)
      // Last, as the connection asks the store for its mail when it reads this.
      let mail = case mailed {
        True -> send(state, actor, BankMailed)
        False -> []
      }
      #(state, list.append(effects, mail))
    }
    store.RanksChanged(ranks:) ->
      ranks_changed(state, change, name, ranks)
      |> ending(actor, change, name, None)
    store.MembersChanged(named:, others:) -> {
      let now_ms = step.unix_milliseconds(now:)
      members_changed(state, change, named, others, now_ms)
      |> ending(actor, change, name, None)
    }
    store.MoneyMoved(..) | store.ItemsMoved(..) | store.RepairPaid(..) ->
      panic as "a bank move is asked, not a change"
    store.BannerWritten(banner:, influence:, bonus_used:) -> {
      let guild = change.guild
      influence_spent(state, guild, influence:, bonus_used:, on: [
        BannerChanged(guild:, banner:),
      ])
      |> ending(actor, change, name, None)
    }
    store.FlagsWritten(flags:) ->
      text_written(
        state,
        change.guild,
        FlagsChanged(guild: change.guild, flags:),
      )
      |> ending(actor, change, name, None)
    store.TabBought(tab:, influence:, bonus_used:) ->
      tab_bought(state, actor, change.guild, tab:, influence:, bonus_used:)
      |> ending(actor, change, name, None)
    store.PerkUnlocked(perk:, influence:, bonus_used:) -> {
      let guild = change.guild
      influence_spent(state, guild, influence:, bonus_used:, on: [
        PerkUnlocked(guild:, perk:),
      ])
      |> ending(actor, change, name, None)
    }
    store.PerkActivated(perk:, active_until_ms:, influence:, bonus_used:) -> {
      let guild = change.guild
      let state =
        State(
          ..state,
          ends: dict.insert(
            state.ends,
            #(guild, perk),
            monotonic_of(active_until_ms, now),
          ),
        )
      let told =
        list.flat_map(online_members(state, guild), fn(member) {
          to_each(state, [member], [
            InfluenceChanged(guild:, influence:, bonus_used:),
            PerkActive(guild:, perk:, active_until_ms:, own: member == actor),
          ])
        })
      #(state, told) |> ending(actor, change, name, None)
    }
    store.TabNamed(names:) ->
      text_written(
        state,
        change.guild,
        TabNamesChanged(guild: change.guild, names:),
      )
      |> ending(actor, change, name, None)
    store.MessageWritten(text:) ->
      text_written(
        state,
        change.guild,
        MessageChanged(guild: change.guild, text:),
      )
      |> ending(actor, change, name, None)
    store.InfoWritten(text:) ->
      text_written(state, change.guild, InfoChanged(guild: change.guild, text:))
      |> ending(actor, change, name, None)
  }
}

fn change_answered(
  state state: State,
  actor actor: CharacterId,
  change change: store.GuildChange,
  guild_name guild_name: String,
  outcome outcome: step.Outcome(store.Answer),
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let name = shown(change, guild_name)
  let refused = fn(result) {
    send(state, actor, done_of(change, name, Some(result)))
  }
  case outcome {
    step.Answer(store.ForGuilds(store.GuildChanged(done: written))) ->
      done(written_told(state, actor, change, name, guild_name, written, now))
    step.Answer(store.ForGuilds(store.GuildNoted(done: written, lines:))) -> {
      let #(state, effects) =
        written_told(state, actor, change, name, guild_name, written, now)
      let added = list.map(lines, NewsAdded(guild: change.guild, line: _))
      let news = to_each(state, online_members(state, change.guild), added)
      done(#(state, list.append(effects, news)))
    }
    step.Answer(store.ForGuilds(store.GuildChangeRefused(result:))) ->
      done(#(state, refused(result)))
    step.NotRunning ->
      done(
        #(state, [
          warning("the guilds service found no store for a change"),
          ..refused(guild_result.UnableToProcess)
        ]),
      )
    // The server is stopping, and nothing more is sent.
    step.StoppedWaiting -> done(#(state, []))
    step.Answer(_) | step.EndedBeforeAnswer | step.NoAnswerInTime ->
      doubt(
        state:,
        actor:,
        guild: change.guild,
        first: [],
        asking: SettlingAfter(actor:, change:, name:),
        now:,
      )
  }
}

/// The store's answer to a move with the bank: the asker is answered first, then each member
/// online is told the bank's money or its items, and the asker what it has taken today. With
/// no certain answer the asker is told `Unknown` before anything is settled, and the settle
/// sends it no second answer.
fn bank_answered(
  state state: State,
  actor actor: CharacterId,
  caller caller: step.CallerId,
  guild guild: GuildId,
  outcome outcome: step.Outcome(store.Answer),
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let reply = fn(bank_answer) { answer(caller, actor, bank_answer) }
  let unable = reply(Refused(guild_result.UnableToProcess))
  case outcome {
    step.Answer(store.ForGuilds(store.GuildChanged(done: store.MoneyMoved(
      purse:,
      bank_money:,
      own_use:,
    )))) ->
      done(
        #(state, [
          reply(Moved(purse:)),
          ..money_told(state, actor, guild, bank_money, own_use)
        ]),
      )
    step.Answer(store.ForGuilds(store.GuildChanged(done: store.RepairPaid(
      bank_money:,
      own_use:,
    )))) ->
      done(
        #(state, [
          reply(Repaired),
          ..money_told(state, actor, guild, bank_money, own_use)
        ]),
      )
    step.Answer(store.ForGuilds(store.GuildChanged(done: store.ItemsMoved(
      bag:,
      bank:,
      own_use:,
    )))) -> {
      let news = BankItemsChanged(guild:, news: bank)
      let used = case own_use {
        Some(bank_use) -> send(state, actor, BankUseChanged(guild:, bank_use:))
        None -> []
      }
      done(
        #(state, [
          reply(ItemMoved(bag:)),
          ..list.append(
            to_each(state, online_members(state, guild), [news]),
            used,
          )
        ]),
      )
    }
    step.Answer(store.ForGuilds(store.GuildChangeRefused(result:))) ->
      done(#(state, [reply(Refused(result))]))
    step.Answer(store.ForGuilds(store.GuildStackNotHeld)) ->
      done(
        #(state, [
          warning("the store found another item than the one a bank move names"),
          reply(Refused(guild_result.BankItemMoved)),
        ]),
      )
    step.Answer(store.ForGuilds(store.GuildPurseNotHeld)) ->
      done(
        #(state, [
          warning(
            "the store found another sum in a purse than its connection holds",
          ),
          unable,
        ]),
      )
    step.NotRunning ->
      done(
        #(state, [
          warning("the guilds service found no store for a bank move"),
          unable,
        ]),
      )
    // The server is stopping, and nothing more is sent.
    step.StoppedWaiting -> done(#(state, []))
    step.Answer(_) | step.EndedBeforeAnswer | step.NoAnswerInTime ->
      doubt(
        state:,
        actor:,
        guild:,
        first: [reply(Unknown)],
        asking: Settling,
        now:,
      )
  }
}

/// What is told after credits left or entered the bank by the actor's move: the members
/// online the bank's money, and the actor its count of the day.
fn money_told(
  state: State,
  actor: CharacterId,
  guild: GuildId,
  bank_money: Int,
  own_use: store.BankUse,
) -> List(Out) {
  list.append(
    funds_told(state, guild, bank_money),
    send(state, actor, BankUseChanged(guild:, bank_use: own_use)),
  )
}

fn funds_told(state: State, guild: GuildId, money: Int) -> List(Out) {
  to_each(state, online_members(state, guild), [FundsChanged(guild:, money:)])
}

/// Nobody knows whether the store committed the change: the actor and the guild's members
/// online are told so and settled at once. Each is held as not in that guild until then, and
/// stays in its others; the settle sends each its standing and no record of one member to
/// another.
fn doubt(
  state state: State,
  actor actor: CharacterId,
  guild guild: GuildId,
  first first: List(Out),
  asking asking: Asking,
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let doubted = list.unique([actor, ..online_members(state, guild)])
  let state =
    list.fold(doubted, state, fn(state, character) {
      without_guild(state, character, guild)
    })
  let state =
    State(
      ..state,
      owed: list.unique(list.append(doubted, state.owed)),
      // The settle asked here answers for those the timer was to settle.
      settle_due: None,
    )
  ask(
    state:,
    effects: list.append(first, [
      warning("the guilds service does not know whether a change committed"),
      ..list.flat_map(doubted, send(state, _, Unsettled))
    ]),
    request: store.SettleGuilds(state.owed),
    asking:,
    now:,
  )
}

/// The state with the member records of the character, when in the world, as `change` makes
/// them.
fn held_as(
  state: State,
  character: CharacterId,
  change: fn(Dict(GuildId, GuildMemberRow)) -> Dict(GuildId, GuildMemberRow),
) -> State {
  case dict.get(state.online, character) {
    Ok(presence) ->
      State(
        ..state,
        online: dict.insert(
          state.online,
          character,
          Presence(..presence, members: change(presence.members)),
        ),
      )
    Error(Nil) -> state
  }
}

/// The state with the character held as not in the guild.
fn without_guild(
  state: State,
  character: CharacterId,
  guild: GuildId,
) -> State {
  held_as(state, character, dict.delete(_, guild))
}

/// The state with the guild's member count as the store gave it.
fn counted(state: State, guild: GuildId, member_count: Int) -> State {
  State(
    ..state,
    member_counts: dict.insert(state.member_counts, guild, member_count),
  )
}

fn joined(
  state: State,
  actor: CharacterId,
  standing: store.GuildStanding,
) -> Done {
  let guild = standing.guild_id
  let state =
    state
    |> held_as(actor, dict.insert(_, guild, standing.member))
    |> counted(guild, standing.member_count)
  let members = online_members(state, guild)
  let others = list.filter(members, fn(member) { member != actor })
  let online_count = list.length(members)
  let own =
    list.append(
      send(
        state,
        actor,
        GuildAdded(Counted(guild: at_level(state, standing), online_count:)),
      ),
      send(
        state,
        actor,
        change_done(
          guild,
          standing.name,
          Some(guild_result.YouJoined),
          rank_index: 0,
        ),
      ),
    )
  let told =
    to_each(state, others, [
      member_changed(
        state,
        guild,
        in_world(state, standing.member),
        online_count:,
      ),
      notice(guild, guild_result.InviteAccepted, standing.member),
    ])
  #(state, list.append(own, told))
}

/// The members online are told that `member` is gone, and why.
fn gone_told(
  state: State,
  guild: GuildId,
  member: GuildMemberRow,
  member_count: Int,
  result: GuildResult,
) -> List(Out) {
  let members = online_members(state, guild)
  to_each(state, members, [
    MemberGone(
      guild:,
      member: member.character_id,
      member_count:,
      online_count: list.length(members),
    ),
    notice(guild, result, member),
  ])
}

fn left(
  state: State,
  guild: GuildId,
  guild_name: String,
  member: GuildMemberRow,
  member_count: Int,
) -> Done {
  let leaver = member.character_id
  let state =
    state |> without_guild(leaver, guild) |> counted(guild, member_count)
  let ended =
    change_done(guild, guild_name, Some(guild_result.YouQuit), rank_index: 0)
  #(
    state,
    list.flatten([
      send(state, leaver, GuildGone(guild:)),
      send(state, leaver, ended),
      gone_told(state, guild, member, member_count, guild_result.MemberQuit),
    ]),
  )
}

fn kicked(
  state: State,
  guild: GuildId,
  guild_name: String,
  member: GuildMemberRow,
  member_count: Int,
) -> Done {
  let target = member.character_id
  let state =
    state |> without_guild(target, guild) |> counted(guild, member_count)
  #(
    state,
    list.flatten([
      send(state, target, guild_said(guild, guild_result.KickedYou, guild_name)),
      send(state, target, GuildGone(guild:)),
      gone_told(state, guild, member, member_count, guild_result.KickedMember),
    ]),
  )
}

fn disbanded(state: State, guild: GuildId, guild_name: String) -> Done {
  let members = online_members(state, guild)
  let state =
    list.fold(members, state, fn(state, member) {
      without_guild(state, member, guild)
    })
  let state =
    State(
      ..state,
      member_counts: dict.delete(state.member_counts, guild),
      sums: dict.delete(state.sums, guild),
      taxed: list.filter(state.taxed, fn(other) { other != guild }),
      ends: dict.filter(state.ends, fn(perk, _) { perk.0 != guild }),
    )
  let notice = guild_said(guild, guild_result.GuildDisbanded, guild_name)
  let told =
    list.flat_map(members, fn(member) {
      list.append(
        send(state, member, notice),
        send(state, member, GuildGone(guild:)),
      )
    })
  #(state, told)
}

/// The members online are told the influence left, the new tab and who bought it.
fn tab_bought(
  state: State,
  actor: CharacterId,
  guild: GuildId,
  tab tab: Int,
  influence influence: Int,
  bonus_used bonus_used: Int,
) -> Done {
  let held =
    dict.get(state.online, actor)
    |> result.try(fn(presence) { dict.get(presence.members, guild) })
  let row = case held {
    Ok(row) -> row
    Error(Nil) ->
      panic as "the member that asked a purchase is known in the world"
  }
  influence_spent(state, guild, influence:, bonus_used:, on: [
    TabBought(guild:, tab:),
    guild_said(guild, guild_result.BankTabBought, row.name),
  ])
}

/// The members online are told the influence left, then what it was spent on.
fn influence_spent(
  state: State,
  guild: GuildId,
  influence influence: Int,
  bonus_used bonus_used: Int,
  on on: List(Delivery),
) -> Done {
  let deliveries = [InfluenceChanged(guild:, influence:, bonus_used:), ..on]
  #(state, to_each(state, online_members(state, guild), deliveries))
}

/// The result the members online are told of a change to a rank or to a member's rank, with
/// the rank slot the change names, 0 for none. Every other change is told by what it wrote.
fn announced(change: store.GuildChange) -> Option(#(GuildResult, Int)) {
  case change {
    store.AddRank(rank_index:, ..) ->
      Some(#(guild_result.RankCreated, rank_index))
    store.ModifyRank(rank_index:, ..) ->
      Some(#(guild_result.RankModified, rank_index))
    store.RenameRank(rank_index:, ..) ->
      Some(#(guild_result.RankRenamed, rank_index))
    store.RemoveRank(rank_index:, ..) ->
      Some(#(guild_result.RankDeleted, rank_index))
    store.Promote(..) -> Some(#(guild_result.PromotedMember, 0))
    store.Demote(..) -> Some(#(guild_result.DemotedMember, 0))
    store.MakeLeader(..) -> Some(#(guild_result.PromotedToGuildMaster, 0))
    store.Join(..)
    | store.Leave(..)
    | store.Kick(..)
    | store.Disband(..)
    | store.SetMessageOfTheDay(..)
    | store.SetInfo(..)
    | store.SetNote(..)
    | store.MoveMoney(..)
    | store.SetRankBank(..)
    | store.BuyTab(..)
    | store.NameTab(..)
    | store.MoveItem(..)
    | store.PayRepair(..)
    | store.SetFlags(..)
    | store.BuyPerk(..)
    | store.ActivatePerk(..)
    | store.SetBanner(..) -> None
  }
}

/// The members online are told what was done to a rank and then the guild's ranks. The notice
/// goes first: the client words it with the ranks it still holds (GuildAlerts.lua).
fn ranks_changed(
  state: State,
  change: store.GuildChange,
  name: String,
  ranks: List(store.GuildRank),
) -> Done {
  let guild = change.guild
  let notices = case announced(change) {
    Some(#(result, rank_index)) -> [Notice(guild:, result:, name:, rank_index:)]
    None -> []
  }
  let deliveries = list.append(notices, [RanksChanged(guild:, ranks:)])
  #(state, to_each(state, online_members(state, guild), deliveries))
}

/// Holds the changed records, and tells the members online each of them, the one the change
/// names first, and then what was done to that one.
fn members_changed(
  state: State,
  change: store.GuildChange,
  named: GuildMemberRow,
  others: List(GuildMemberRow),
  now_ms: Int,
) -> Done {
  let guild = change.guild
  let rows = [named, ..others]
  let state =
    list.fold(rows, state, fn(state, row) {
      case known_member(state, row.character_id, guild) {
        True -> held_as(state, row.character_id, dict.insert(_, guild, row))
        False -> state
      }
    })
  let members = online_members(state, guild)
  let online_count = list.length(members)
  let records =
    list.map(rows, fn(row) {
      let member = recorded(state, row, now_ms)
      member_changed(state, guild, member, online_count:)
    })
  let notices = case announced(change) {
    Some(#(result, _)) -> [notice(guild, result, named)]
    None -> []
  }
  #(state, to_each(state, members, list.append(records, notices)))
}

/// The members online are sent the text a change wrote.
fn text_written(state: State, guild: GuildId, delivery: Delivery) -> Done {
  #(state, to_each(state, online_members(state, guild), [delivery]))
}

/// A result about the guild itself.
fn guild_said(guild: GuildId, result: GuildResult, name: String) -> Delivery {
  Notice(guild:, result:, name:, rank_index: 0)
}

/// Nothing certain is known: each owed character is told so and stays owed, and the retry
/// timer asks again.
fn settle_failed(state: State) -> Done {
  let #(state, timer, start) =
    new_timer(state, after_ms: state.settings.retry_ms)
  let told = list.flat_map(state.owed, send(state, _, Unsettled))
  #(
    State(..state, retrying: Some(timer)),
    list.flatten([
      [
        warning("the guilds service could not settle its members"),
        start,
      ],
      told,
    ]),
  )
}

/// Takes what the settle read, tells each character it was read for its standing, and then,
/// of each that is marked, the members online of each of its guilds who are told of it.
fn settled(
  state before: State,
  standings standings: List(store.CharacterStanding),
) -> Done {
  // Each character's guilds, with its presence as it was before this settle.
  let present =
    list.filter_map(standings, fn(standing) {
      use presence <- result.map(dict.get(before.online, standing.character_id))
      #(standing.character_id, standing.guilds, presence)
    })
  let state =
    list.fold(
      present,
      State(..before, owed: [], retrying: None),
      fn(state, one) {
        let #(character_id, guilds, presence) = one
        let members =
          list.map(guilds, fn(guild) { #(guild.guild_id, guild.member) })
          |> dict.from_list
        let member_counts =
          list.fold(guilds, state.member_counts, fn(counts, guild) {
            dict.insert(counts, guild.guild_id, guild.member_count)
          })
        State(
          ..state,
          online: dict.insert(
            state.online,
            character_id,
            Presence(..presence, arrived: False, marked: False, members:),
          ),
          member_counts:,
        )
      },
    )
  // One walk of everyone in the world for the whole settle.
  let online =
    online_of(
      state,
      list.flat_map(present, fn(one) {
        list.map(one.1, fn(guild) { guild.guild_id })
      }),
    )
  let online_counts =
    dict.map_values(online, fn(_, members) { list.length(members) })
  let online_count = fn(guild) {
    dict.get(online_counts, guild) |> result.unwrap(0)
  }
  let standing_effects =
    list.flat_map(present, fn(one) {
      let #(character_id, guilds, presence) = one
      let counted =
        list.map(guilds, fn(guild) {
          Counted(
            guild: at_level(state, guild),
            online_count: online_count(guild.guild_id),
          )
        })
      send(
        state,
        character_id,
        Standing(guilds: counted, enter_number: presence.enter_number),
      )
    })
  let marked = list.filter(present, fn(one) { { one.2 }.marked })
  use <- bool.guard(marked == [], #(state, standing_effects))
  // Records and notices go to the members the service knew as members before this settle. One
  // first answered here needs none: its standing carries the counts, and the 0x497 or 0x493 it
  // causes marks the client's roster as not received.
  let told =
    dict.map_values(online, fn(guild, members) {
      list.filter(members, known_member(before, _, guild))
    })
  let record_effects =
    list.flat_map(marked, fn(one) {
      let #(_, guilds, presence) = one
      list.flat_map(guilds, fn(standing) {
        let guild = standing.guild_id
        let changed =
          member_changed(
            state,
            guild,
            in_world(state, standing.member),
            online_count: online_count(guild),
          )
        let arrived = presence.arrived && !dict.has_key(presence.members, guild)
        let notice = case arrived {
          True -> [notice(guild, guild_result.MemberOnline, standing.member)]
          False -> []
        }
        to_each(state, members_of(told, guild), [changed, ..notice])
      })
    })
  #(state, list.append(standing_effects, record_effects))
}

/// Whether the service knows the character, in the world, as a member of the guild.
fn known_member(state: State, character: CharacterId, guild: GuildId) -> Bool {
  case dict.get(state.online, character) {
    Ok(presence) -> dict.has_key(presence.members, guild)
    Error(Nil) -> False
  }
}

/// The standing with the character's level and path as its connection told them, which a save
/// may not hold yet.
fn at_level(
  state: State,
  standing: store.GuildStanding,
) -> store.GuildStanding {
  GuildStanding(..standing, member: in_world(state, standing.member).row)
}

/// The record of a member in the world, at the level and path its connection told.
fn in_world(state: State, row: GuildMemberRow) -> Member {
  let row = case dict.get(state.online, row.character_id) {
    Ok(presence) ->
      GuildMemberRow(..row, level: presence.level, path: presence.path)
    Error(Nil) -> row
  }
  Member(row:, last_online_days: 0.0)
}

/// A read of the guild for the member who asks it, the roster, a bank log or a tab's content,
/// asked of the store in the service's turn, so no line, record or item whose news went out
/// before is missed. A refused one is sent what `refused` makes of the result.
fn read_asked(
  state state: State,
  character character: CharacterId,
  presence presence: Presence,
  guild guild: GuildId,
  sent_ms sent_ms: Int,
  now now: Now,
  refused refused: fn(GuildResult) -> Delivery,
  request request: store.GuildsRequest,
  asking asking: Asking,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let refuse = fn(code) {
    done(#(state, send(state, character, refused(code))))
  }
  let late = now.monotonic_ms - sent_ms > state.settings.request_ms
  case
    late || state.retrying != None,
    own_guild(state, character, presence, guild)
  {
    True, _ -> refuse(guild_result.UnableToProcess)
    False, Error(refusal) -> refuse(refusal)
    False, Ok(Nil) -> ask(state:, effects: [], request:, asking:, now:)
  }
}

/// A member's record now: in the world, or the days since it left it.
fn recorded(state: State, row: GuildMemberRow, now_ms: Int) -> Member {
  case dict.has_key(state.online, row.character_id) {
    True -> in_world(state, row)
    False ->
      Member(
        row:,
        last_online_days: last_online.offline_days(
          last_saved_ms: row.last_saved_ms,
          now_ms:,
        ),
      )
  }
}

fn roster_read(
  state state: State,
  character character: CharacterId,
  guild guild: GuildId,
  members members: List(GuildMemberRow),
  now now: Now,
) -> List(Out) {
  let now_ms = step.unix_milliseconds(now:)
  let records = list.map(members, recorded(state, _, now_ms))
  let parts = list.sized_chunk(records, state.settings.roster_part)
  let last = list.length(parts) - 1
  list.index_map(parts, fn(part, index) {
    send(
      state,
      character,
      RosterPart(guild:, members: part, done: index == last),
    )
  })
  |> list.flatten
  |> list.append(send(
    state,
    character,
    request_done(RosterRequest, guild, None),
  ))
}

/// The end of a roster or a bank log request, refused with `result` when there is one.
fn request_done(
  ends: Request,
  guild: GuildId,
  result: Option(GuildResult),
) -> Delivery {
  Done(ends:, guild:, name: "", result:, rank_index: 0)
}

/// A connection that crashed leaves its character offline to the others; a stopping server
/// sends nothing.
fn watch_ended(
  state state: State,
  watch watch: WatchId,
  end end: step.EndKind,
  now now: Now,
) -> Done {
  let watched =
    state.online
    |> dict.to_list
    |> list.find(fn(entry) { { entry.1 }.watch == watch })
  case watched, end {
    Error(Nil), _ -> #(state, [])
    Ok(#(character, _)), step.Stopped -> #(forget(state, character), [])
    Ok(#(character, _)), step.Crashed -> offline(state:, character:, now:)
  }
}

fn forget(state: State, character: CharacterId) -> State {
  State(
    ..state,
    online: dict.delete(state.online, character),
    owed: list.filter(state.owed, fn(owed) { owed != character }),
  )
}

/// The character left the world: the other members of each of its guilds take its record and
/// hear it.
fn offline(
  state state: State,
  character character: CharacterId,
  now now: Now,
) -> Done {
  let held = dict.get(state.online, character)
  let state = forget(state, character)
  case held {
    Ok(Presence(level:, path:, members:, ..)) -> {
      let now_ms = step.unix_milliseconds(now:)
      let online = online_of(state, dict.keys(members))
      let told =
        list.flat_map(dict.to_list(members), fn(member) {
          let #(guild, row) = member
          let record =
            Member(
              row: GuildMemberRow(..row, level:, path:),
              last_online_days: last_online.offline_days(
                last_saved_ms: now_ms,
                now_ms:,
              ),
            )
          let others = members_of(online, guild)
          to_each(state, others, [
            member_changed(
              state,
              guild,
              record,
              online_count: list.length(others),
            ),
            notice(guild, guild_result.MemberOffline, row),
          ])
        })
      #(state, told)
    }
    Error(Nil) -> #(state, [])
  }
}

/// Character select deleted a member: the members online are to drop its record, with the
/// count the store has now, since two deletes may tell of themselves in the wrong order.
fn gone(
  state state: State,
  guild guild: GuildId,
  character character: CharacterId,
  now now: Now,
) -> #(State, ServiceStep(store.Request, Addressed)) {
  let unwatched = case dict.get(state.online, character) {
    Ok(presence) -> [Unwatch(presence.watch)]
    Error(Nil) -> []
  }
  let state = forget(state, character)
  case state.retrying, online_members(state, guild) {
    None, [_, ..] ->
      ask(
        state:,
        effects: unwatched,
        request: store.CountGuildMembers(guild),
        asking: Counting(guild:, character:),
        now:,
      )
    _, _ -> done(#(state, unwatched))
  }
}

fn removed(
  state state: State,
  guild guild: GuildId,
  character character: CharacterId,
  member_count member_count: Int,
) -> Done {
  let state = counted(state, guild, member_count)
  let members = online_members(state, guild)
  let gone =
    MemberGone(
      guild:,
      member: character,
      member_count:,
      online_count: list.length(members),
    )
  #(state, to_each(state, members, [gone]))
}

/// The characters in the world that the service knows as members of each of these guilds, in
/// one walk of everyone in the world.
fn online_of(
  state: State,
  guilds: List(GuildId),
) -> Dict(GuildId, List(CharacterId)) {
  let none = list.map(guilds, fn(guild) { #(guild, []) }) |> dict.from_list
  dict.fold(state.online, none, fn(online, character, presence) {
    dict.fold(presence.members, online, fn(online, guild, _) {
      case dict.get(online, guild) {
        Ok(members) -> dict.insert(online, guild, [character, ..members])
        Error(Nil) -> online
      }
    })
  })
}

/// The guild's members of `guilds`, none for a guild it does not hold.
fn members_of(
  guilds: Dict(GuildId, List(CharacterId)),
  guild: GuildId,
) -> List(CharacterId) {
  dict.get(guilds, guild) |> result.unwrap([])
}

/// The characters in the world that the service knows as members of the guild.
fn online_members(state: State, guild: GuildId) -> List(CharacterId) {
  dict.fold(state.online, [], fn(members, character, presence) {
    case dict.has_key(presence.members, guild) {
      True -> [character, ..members]
      False -> members
    }
  })
}

fn member_changed(
  state: State,
  guild: GuildId,
  member: Member,
  online_count online_count: Int,
) -> Delivery {
  let member_count = case dict.get(state.member_counts, guild) {
    Ok(member_count) -> member_count
    Error(Nil) ->
      panic as "a standing counted the guild before a record of it is sent"
  }
  MemberChanged(guild:, member:, member_count:, online_count:)
}

fn notice(
  guild: GuildId,
  result: GuildResult,
  row: GuildMemberRow,
) -> Delivery {
  Notice(guild:, result:, name: row.name, rank_index: row.rank_index)
}

/// The deliveries to each of the members, in order.
fn to_each(
  state: State,
  members: List(CharacterId),
  deliveries: List(Delivery),
) -> List(Out) {
  list.flat_map(members, fn(member) {
    list.flat_map(deliveries, send(state, member, _))
  })
}

/// The send of one delivery to the character's connection, none for a character not in the
/// world.
fn send(state: State, to: CharacterId, delivery: Delivery) -> List(Out) {
  case dict.get(state.online, to) {
    Ok(presence) -> [
      OwnEffect(Send(
        to: Connection(presence.connection),
        message: Addressed(to:, delivery:),
      )),
    ]
    Error(Nil) -> []
  }
}

fn warning(text: String) -> Out {
  Log(LogLine(level: LogWarning, text:, about: step.no_one))
}
