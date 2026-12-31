//// The tests' account store: a pool and the store on a migrated database of the test's own
//// (`test/support/database_support.gleam`), and the asks the store tests and the connection tests that
//// use the real store share: an account, a created character, a login and the items it holds.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/data/table/id.{
  CharacterCustomizationLabelId, ClassId, Item2Id, RaceId,
}
import genesis_prime/data/world/start_place.{Facing}
import genesis_prime/platform/login/guid
import genesis_prime/platform/service/service.{ToWorker}
import genesis_prime/platform/step/deadline.{type Deadline}
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{
  type AccountId, AccountId, BuyFromVendor, ChangePath, CharacterCreated,
  CharacterLoaded, ClaimDailyLogin, CreateCharacter, Created, DeleteItem,
  ForMove, ForSelect, ForWorld, HeldTradeskill, LoadCharacter, LookEntry,
  MergeItems, Move, MoveFromSatchel, MoveItems, MoveToSatchel, NewCharacter,
  NewItem, SavePlace, Select, SellToVendor, SetAccountCurrency, SetCurrency,
  SpendItem, SplitItem, TurnInQuest, UnlockPath, World,
}
import genesis_prime/platform/store/worker
import gleam/crypto
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/otp/factory_supervisor
import gleam/otp/static_supervisor as supervisor
import gleam/result
import gleam/string
import gleam/time/timestamp
import platform/readiness_support
import pog
import root/ask_support
import support/character_support
import support/database_support
import support/event_wait
import support/login_support
import support/place_support
import tools/open_wait

/// A new character with the values of CharacterCreation row 466 (class 1,
/// race 1, sex 1, faction 167), the level 3 of a Veteran row's xp 1710, the
/// path 2, the start place of WorldLocation2 row 51596 and a look and bones.
pub fn a_new_character(name: String) -> store.NewCharacter {
  NewCharacter(
    name:,
    gender: 1,
    race_id: RaceId(1),
    class_id: ClassId(1),
    faction_id: 167,
    level: 3,
    experience: 1710,
    path: 2,
    place: place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x: 29.128599166870117,
      y: -853.87158203125,
      z: -560.18798828125,
    ),
    look: [
      LookEntry(label: CharacterCustomizationLabelId(2), value: 1),
      LookEntry(label: CharacterCustomizationLabelId(22), value: 4_000_000_000),
    ],
    // 0xBF800000 is -1.0 and has its top bit set; 0x3F800000 is 1.0.
    bones: [0xBF800000, 0x3F800000, 0],
    starting_items: [],
    starting_credits: 1000,
  )
}

/// A create of the character that starts with these items, first saved at the machine's clock.
pub fn create_holding(
  store store: Store,
  account account: AccountId,
  name name: String,
  slots slots: Int,
  items items: List(store.NewItem),
) -> store.CreateAnswer {
  create_saved_at(
    store:,
    account:,
    character: NewCharacter(..a_new_character(name), starting_items: items),
    slots:,
    saved_at_unix_ms: machine_unix_ms(),
  )
}

/// A create of `character` whose first saved time is `saved_at_unix_ms`.
pub fn create_saved_at(
  store store: Store,
  account account: AccountId,
  character character: store.NewCharacter,
  slots slots: Int,
  saved_at_unix_ms saved_at_unix_ms: Int,
) -> store.CreateAnswer {
  let assert ForSelect(Created(answer)) =
    ask(
      store:,
      request: Select(CreateCharacter(
        account_id: account,
        character:,
        character_slots: slots,
        saved_at_unix_ms:,
      )),
    )
    as "a create is answered with a create's answer"
  answer
}

/// An account holding two characters of the class: the first named Zed Qu, the second Abe Cd.
pub fn two_characters(
  store store: Store,
  class_id class_id: Int,
) -> #(AccountId, Int, Int) {
  let account = insert_account(store:, login_name: "login-1")
  let insert = fn(name) {
    character_support.insert(
      pool: store.pool,
      account:,
      name:,
      class_id:,
      path: 2,
    )
  }
  #(account, insert("Zed Qu"), insert("Abe Cd"))
}

pub fn insert_account(
  store store: Store,
  login_name login_name: String,
) -> AccountId {
  AccountId(login_support.insert_account(
    pool: store.pool,
    login_name:,
    salt: <<1>>,
    verifier: <<2>>,
    game_account_id: game_account_id_of(login_name),
  ))
}

/// A game account id for each login name, so two accounts differ.
fn game_account_id_of(login_name: String) -> guid.Guid {
  let assert Ok(game_account_id) = case login_name {
    "login-1" -> guid.from_text("01234567-89ab-cdef-0123-456789abcdef")
    _ -> guid.from_wire(crypto.hash(crypto.Md5, <<login_name:utf8>>))
  }
    as "the text or the hash of 16 bytes is a GUID"
  game_account_id
}

/// A running pool and store: the tree they run in, the pool as a connection
/// for queries and the store's name.
pub type Store {
  Store(
    tree: process.Pid,
    pool: pog.Connection,
    name: process.Name(factory_supervisor.Message(worker.Job, Nil)),
  )
}

/// A pool of `pool_size` connections to a migrated database of its own, and the
/// store on it, started once the pool has its connections.
pub fn start_store(pool_size pool_size: Int) -> Store {
  let shared = database_support.shared()
  start_store_in(
    database: database_support.new_database(on: shared),
    pool_size:,
  )
}

/// A pool of `pool_size` connections to `database`, a migrated database, and
/// the store on it, started once the pool has its connections.
pub fn start_store_in(
  database database: String,
  pool_size pool_size: Int,
) -> Store {
  let config =
    database_support.config(
      for: database_support.shared().settings,
      database:,
      pool_name: process.new_name("account_pool"),
      pool_size:,
    )
  let store = start_store_on(config)
  readiness_support.await(tree: store.tree, store: store.name)
  store
}

/// The pool `config` describes and the store on it, as children of a tree.
pub fn start_store_on(config: pog.Config) -> Store {
  let name = process.new_name("store")
  let pool = pog.named_connection(config.pool_name)
  let assert Ok(started) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(pog.supervised(config))
    |> supervisor.add(worker.supervised(name:, pool:))
    |> supervisor.start
    as "the pool and the store started"
  process.unlink(started.pid)
  ask_support.guard(started.pid)
  Store(tree: started.pid, pool:, name:)
}

pub fn stop(store: Store) -> Nil {
  let _reason = ask_support.stop_tree(store.tree)
  Nil
}

/// The time the tests give a store ask: the server's own deadline for an ask
/// (`genesis_prime.gleam` `ask_deadline_ms`).
pub const ask_deadline_ms = 5000

/// The deadline of an ask made now that has `ask_deadline_ms` to run, as the directory is
/// given it.
pub fn ask_deadline() -> Deadline {
  ends_in(within_ms: ask_deadline_ms)
}

/// The deadline `within_ms` from now on the node's monotonic clock.
pub fn ends_in(within_ms within_ms: Int) -> Deadline {
  deadline.ending_within(within_ms:, now_ms: ask_support.monotonic_ms())
}

/// Asks the store and waits for the answer.
pub fn ask(store store: Store, request request: store.Request) -> store.Answer {
  ask_within(store:, request:, within_ms: ask_deadline_ms)
}

/// The answer to a read or a list of homes.
pub fn homes(store: Store, request: store.HomeRequest) -> store.HomeAnswer {
  let assert store.ForHomes(answer) = ask(store:, request: store.Homes(request))
    as "a read of a home is answered for homes"
  answer
}

/// Asks the store with the asker's deadline `within_ms` from now, and waits for the answer,
/// however long it takes: the deadline is the time the store's worker is given, not a wait of
/// the test's.
pub fn ask_within(
  store store: Store,
  request request: store.Request,
  within_ms within_ms: Int,
) -> store.Answer {
  let #(sent, answer) =
    ask_support.ask_and_wait(send: fn(reply) {
      worker.ask(store.name, request, ends_in(within_ms:), reply)
    })
  let assert ToWorker(_) = sent as "the store started a worker"
  answer
}

/// Asks the store's probe, as the server's readiness ask does, and waits for what it found.
pub fn probed(store store: Store) -> worker.Probed {
  let #(sent, probed) =
    ask_support.ask_and_wait(send: fn(reply) {
      worker.probe(store: store.name, reply:)
    })
  let assert ToWorker(_) = sent as "the probe started a worker"
  probed
}

/// The items the store loads for the character, in the order it sends them.
pub fn held_by(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
) -> List(store.HeldItem) {
  let assert ForWorld(CharacterLoaded(items:, ..)) =
    ask(store:, request: World(LoadCharacter(account, character_id, 0)))
    as "the account's character loads"
  items
}

/// A login: the epoch it is told and the items it finds. Each load raises the
/// epoch, so a request is made under the epoch of the login just before it.
pub fn login(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
) -> #(Int, List(store.HeldItem)) {
  let assert CharacterLoaded(session_epoch:, items:, ..) =
    load_character(store:, account:, character_id:)
  #(store.session_epoch_number(session_epoch), items)
}

/// The store's answer to a load of the account's character, whole.
pub fn load_character(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
) -> store.WorldAnswer {
  load_character_at(store:, account:, character_id:, now_unix_ms: 0)
}

/// `load_character` for a login at `now_unix_ms`.
pub fn load_character_at(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  now_unix_ms now_unix_ms: Int,
) -> store.WorldAnswer {
  let assert ForWorld(loaded) =
    ask(
      store:,
      request: World(LoadCharacter(account, character_id, now_unix_ms)),
    )
    as "the account's character loads"
  loaded
}

/// A save of the character at a fixed spot (world 3460, zone 6009) with no health, no quests
/// and no action sets, at level 1 and with no experience, under the login `epoch` and the save
/// number `sequence`, at `saved_at_unix_ms`, holding the rested pool `rest_experience` and the
/// experience on each path `path_experience`: the move's answer.
pub fn saved_at_a_spot(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  sequence sequence: Int,
  saved_at_unix_ms saved_at_unix_ms: Int,
  rest_experience rest_experience: Int,
  path_experience path_experience: store.PathExperience,
) -> store.MoveAnswer {
  let assert ForMove(answer) =
    ask(
      store:,
      request: save_at_a_spot(
        account:,
        character_id:,
        epoch:,
        sequence:,
        saved_at_unix_ms:,
        rest_experience:,
        path_experience:,
      ),
    )
    as "a save is answered with the answer of the move"
  answer
}

/// The request of `saved_at_a_spot`.
pub fn save_at_a_spot(
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: store.SessionEpoch,
  sequence sequence: Int,
  saved_at_unix_ms saved_at_unix_ms: Int,
  rest_experience rest_experience: Int,
  path_experience path_experience: store.PathExperience,
) -> store.Request {
  Move(
    SavePlace(
      account_id: account,
      character_id: store.character_id(character_id),
      session_epoch: epoch,
      save_sequence: sequence,
      saved_at_unix_ms:,
      place: place_support.at(
        world_id: 3460,
        world_zone_id: 6009,
        x: 10.0,
        y: 20.0,
        z: 30.0,
      ),
      health: None,
      experience: 0,
      rest_experience:,
      path_experience:,
      level: 1,
      quests: [],
      action_sets: limited_action_set.rows(saved: limited_action_set.none()),
      daily_login: store.no_daily_login,
      return_place: None,
      copy: None,
      wear: [],
    ),
  )
}

/// The session epoch of a login of the character, as a value a request takes.
pub fn login_epoch(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
) -> store.SessionEpoch {
  let #(number, _) = login(store:, account:, character_id:)
  let assert Ok(epoch) = store.session_epoch(number)
    as "a login's epoch is 1 or more"
  epoch
}

/// A request to turn a quest in under a login's epoch and save sequence: the place saved at a
/// fixed spot with the quest log `quests`, the experience 300 at level 2, the path experience
/// `path_experience`, the credits `credits_held` set to `credits_after`, the items `placed`
/// grown and made, and the tradeskill entries `tradeskills` stored whole.
pub fn turn_in_request(
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  sequence sequence: Int,
  quests quests: List(store.QuestRow),
  action_sets action_sets: store.ActionSets,
  credits_held credits_held: Int,
  credits_after credits_after: Int,
  currencies currencies: List(store.CurrencyChange),
  placed placed: List(store.Placed),
  reputations reputations: List(store.HeldReputation),
  account_currencies account_currencies: List(store.AccountCurrencyChange),
  tradeskills tradeskills: List(store.HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
  path_experience path_experience: store.PathExperience,
) -> store.Request {
  store.Items(
    TurnInQuest(
      account_id: account,
      character_id:,
      session_epoch: character_support.epoch(epoch),
      save_sequence: sequence,
      saved_at_unix_ms: 0,
      place: start_place.turned(
        place_support.at(
          world_id: 3460,
          world_zone_id: 6009,
          x: 10.0,
          y: 20.0,
          z: 30.0,
        ),
        Facing(yaw: 0.0, pitch: 0.0, roll: 0.0),
      ),
      return_place: None,
      health: None,
      experience: 300,
      rest_experience: 0,
      path_experience:,
      level: 2,
      quests:,
      action_sets:,
      credits_held:,
      credits_after:,
      currencies:,
      placed:,
      reputations:,
      account_currencies:,
      tradeskills:,
      achievements:,
      track_points: None,
      copy: None,
      wear: [],
    ),
  )
}

/// A character the real store holds, with its account.
pub type Stored {
  Stored(store: Store, account: AccountId, character_id: store.CharacterId)
}

/// A stored character holding the `worn` items and these `items` in its bags, on a store of
/// its own.
pub fn stored_holding(
  worn worn: List(store.NewItem),
  items items: List(store.NewItem),
) -> Stored {
  stored_holding_credits(
    worn:,
    items:,
    starting_credits: a_new_character("Ab Cd").starting_credits,
  )
}

/// As `stored_holding`, for a character created with `starting_credits`: with 0 it has no
/// credits row (`create_character.sql` makes one only above 0).
pub fn stored_holding_credits(
  worn worn: List(store.NewItem),
  items items: List(store.NewItem),
  starting_credits starting_credits: Int,
) -> Stored {
  stored_on(store: start_store(pool_size: 2), worn:, items:, starting_credits:)
}

/// As `stored_holding`, on a pool of `pool_size` connections: a test that holds some of them
/// itself (a lock) needs more than the two the store and its reads use.
pub fn stored_holding_pooled(
  worn worn: List(store.NewItem),
  items items: List(store.NewItem),
  pool_size pool_size: Int,
) -> Stored {
  stored_on(
    store: start_store(pool_size:),
    worn:,
    items:,
    starting_credits: a_new_character("Ab Cd").starting_credits,
  )
}

fn stored_on(
  store store: Store,
  worn worn: List(store.NewItem),
  items items: List(store.NewItem),
  starting_credits starting_credits: Int,
) -> Stored {
  let account = insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    create_saved_at(
      store:,
      account:,
      character: NewCharacter(
        ..a_new_character("Ab Cd"),
        starting_items: list.append(worn, items),
        starting_credits:,
      ),
      slots: 1,
      saved_at_unix_ms: machine_unix_ms(),
    )
    as "a character holding the worn items and the bag items"
  Stored(store:, account:, character_id:)
}

/// The items the stored character holds now, as a login finds them, with the epoch the login
/// was told. A login raises the character's epoch, so a request is made under the epoch of
/// the login just before it.
pub fn loaded(stored stored: Stored) -> #(Int, List(store.HeldItem)) {
  login(
    store: stored.store,
    account: stored.account,
    character_id: stored.character_id,
  )
}

/// The stored character's account earns `amount` of the account currency, by the statement
/// a turn-in adds with (add_account_currency.sql), as the account's rows of a character that
/// turned in a quest hold it.
pub fn earn_account_currency(
  stored stored: Stored,
  account_currency_type_id account_currency_type_id: Int,
  amount amount: Int,
) -> Nil {
  let AccountId(account_id) = stored.account
  let assert Ok(_) =
    sql.add_account_currency(
      stored.store.pool,
      account_id,
      [account_currency_type_id],
      [amount],
    )
    as "the account earned the currency"
  Nil
}

/// The connection's items request made the stored character's own: its account and id, and
/// the epoch of a login just before it.
pub fn own_request(
  stored stored: Stored,
  request request: store.ItemsRequest,
) -> store.ItemsRequest {
  let #(epoch, _) = loaded(stored:)
  let assert Ok(session_epoch) = store.session_epoch(epoch)
    as "a login's epoch is 1 or more"
  let account_id = stored.account
  let character_id = stored.character_id
  case request {
    // Its two sides name their own characters.
    store.SwapTrade(..) -> request
    store.EndRentals(..) ->
      store.EndRentals(..request, account_id:, character_id:, session_epoch:)
    MoveItems(..) ->
      MoveItems(..request, account_id:, character_id:, session_epoch:)
    SplitItem(..) ->
      SplitItem(..request, account_id:, character_id:, session_epoch:)
    MergeItems(..) ->
      MergeItems(..request, account_id:, character_id:, session_epoch:)
    DeleteItem(..) ->
      DeleteItem(..request, account_id:, character_id:, session_epoch:)
    SpendItem(..) ->
      SpendItem(..request, account_id:, character_id:, session_epoch:)
    BuyFromVendor(..) ->
      BuyFromVendor(..request, account_id:, character_id:, session_epoch:)
    MoveToSatchel(..) ->
      MoveToSatchel(..request, account_id:, character_id:, session_epoch:)
    MoveFromSatchel(..) ->
      MoveFromSatchel(..request, account_id:, character_id:, session_epoch:)
    SellToVendor(..) ->
      SellToVendor(..request, account_id:, character_id:, session_epoch:)
    SetCurrency(..) ->
      SetCurrency(..request, account_id:, character_id:, session_epoch:)
    store.TakeTaxedCredits(..) ->
      store.TakeTaxedCredits(
        ..request,
        account_id:,
        character_id:,
        session_epoch:,
      )
    SetAccountCurrency(..) ->
      SetAccountCurrency(..request, account_id:, character_id:, session_epoch:)
    TurnInQuest(..) ->
      TurnInQuest(..request, account_id:, character_id:, session_epoch:)
    UnlockPath(..) ->
      UnlockPath(..request, account_id:, character_id:, session_epoch:)
    ChangePath(..) ->
      ChangePath(..request, account_id:, character_id:, session_epoch:)
    ClaimDailyLogin(..) ->
      ClaimDailyLogin(..request, account_id:, character_id:, session_epoch:)
    store.ClaimRewardTrack(..) ->
      store.ClaimRewardTrack(
        ..request,
        account_id:,
        character_id:,
        session_epoch:,
      )
    store.OpenBag(..) ->
      store.OpenBag(..request, account_id:, character_id:, session_epoch:)
    store.RepairItems(..) ->
      store.RepairItems(..request, account_id:, character_id:, session_epoch:)
    store.ChangeItemRunes(..) ->
      store.ChangeItemRunes(
        ..request,
        account_id:,
        character_id:,
        session_epoch:,
      )
    store.CraftItem(..) ->
      store.CraftItem(..request, account_id:, character_id:, session_epoch:)
    store.ConvertResource(..) ->
      store.ConvertResource(
        ..request,
        account_id:,
        character_id:,
        session_epoch:,
      )
    store.ResetAmps(place_save:, ..) ->
      store.ResetAmps(
        ..request,
        place_save: store.SavePlace(
          ..place_save,
          account_id:,
          character_id:,
          session_epoch:,
        ),
      )
  }
}

/// The rows `run` reads, read again while the pool answers with the error a connection that a test
/// ended gives (a QueryTimeout, a ConnectionUnavailable or a 57P01 error until the pool has
/// replaced it, after its one-second reconnect backoff). Any other error ends the test.
pub fn read_after_termination(
  run run: fn() -> Result(pog.Returned(row), pog.QueryError),
) -> List(row) {
  let outcomes = process.new_subject()
  event_wait.until("the pool to replace the connection the test ended", fn() {
    case run() {
      Error(pog.ConnectionUnavailable)
      | Error(pog.QueryTimeout)
      | Error(pog.PostgresqlError(code: "57P01", ..)) -> False
      outcome -> {
        process.send(outcomes, outcome)
        True
      }
    }
  })
  case open_wait.received(from: outcomes, what: "the read's outcome") {
    Ok(returned) -> returned.rows
    Error(error) -> panic as { "the read failed: " <> string.inspect(error) }
  }
}

/// The recipes (TradeskillSchematic2 ids) the character's rows hold, in id order.
pub fn recipes_of(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> List(Int) {
  let assert Ok(returned) = recipes_read(pool:, character_id:)
    as "the recipe rows were read"
  returned.rows
}

/// The taxi nodes the character's rows hold, in id order, read straight from the database.
pub fn taxi_nodes_of(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> List(Int) {
  let assert Ok(returned) =
    pog.query(
      "select taxi_node_id from character_taxi_node where character_id = $1 order by 1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use id <- decode.field(0, decode.int)
      decode.success(id)
    })
    |> pog.execute(pool)
    as "the taxi node rows were read"
  returned.rows
}

/// The tradeskill rows the character holds, in tradeskill id order, read straight from the
/// database.
pub fn tradeskills_of(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> List(store.HeldTradeskill) {
  let assert Ok(returned) =
    pog.query(
      "select tradeskill_id, experience, active from character_tradeskill where character_id = $1 order by 1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use tradeskill_id <- decode.field(0, decode.int)
      use experience <- decode.field(1, decode.int)
      use active <- decode.field(2, decode.bool)
      decode.success(HeldTradeskill(tradeskill_id:, experience:, active:))
    })
    |> pog.execute(pool)
    as "the tradeskill rows were read"
  returned.rows
}

/// The talent rows the character holds, by tradeskill id and tier index, read straight from the
/// database.
pub fn talents_of(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> List(store.HeldTalent) {
  let assert Ok(returned) =
    pog.query(
      "select tradeskill_id, tier_index, bonus_id from character_tradeskill_talent where character_id = $1 order by 1, 2",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use tradeskill_id <- decode.field(0, decode.int)
      use tier_index <- decode.field(1, decode.int)
      use bonus_id <- decode.field(2, decode.int)
      decode.success(store.HeldTalent(tradeskill_id:, tier_index:, bonus_id:))
    })
    |> pog.execute(pool)
    as "the talent rows were read"
  returned.rows
}

/// Cooking at no experience, the entry a load stores for a character that lacks it.
pub const cooking = HeldTradeskill(tradeskill_id: 2, experience: 0, active: True)

/// The achievement rows the character holds, in achievement id order, read straight from the
/// database.
pub fn achievements_of(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> List(store.HeldAchievement) {
  let assert Ok(returned) =
    pog.query(
      "select achievement_id, word_a, word_b, completed_filetime from character_achievement where character_id = $1 order by 1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use achievement_id <- decode.field(0, decode.int)
      use word_a <- decode.field(1, decode.int)
      use word_b <- decode.field(2, decode.int)
      use completed_filetime <- decode.field(3, decode.int)
      decode.success(store.HeldAchievement(
        achievement_id:,
        word_a:,
        word_b:,
        completed_filetime:,
      ))
    })
    |> pog.execute(pool)
    as "the achievement rows were read"
  returned.rows
}

/// The title rows the character holds, in title id order, read straight from the database.
pub fn titles_of(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> List(store.HeldTitle) {
  let assert Ok(returned) =
    pog.query(
      "select title_id, revoked, received_unix_seconds from character_title where character_id = $1 order by 1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use title_id <- decode.field(0, decode.int)
      use revoked <- decode.field(1, decode.bool)
      use received_unix_seconds <- decode.field(2, decode.int)
      decode.success(store.HeldTitle(
        title_id:,
        revoked:,
        received_unix_seconds:,
      ))
    })
    |> pog.execute(pool)
    as "the title rows were read"
  returned.rows
}

/// Writes a title row for the character with the revoked bit as given (no step of the server sets
/// the bit), straight into the database.
pub fn insert_title(
  pool pool: pog.Connection,
  character_id character_id: Int,
  title_id title_id: Int,
  revoked revoked: Bool,
) -> Nil {
  let assert Ok(_) =
    pog.query(
      "insert into character_title (character_id, title_id, revoked) values ($1, $2, $3)",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(title_id))
    |> pog.parameter(pog.bool(revoked))
    |> pog.execute(pool)
    as "the title row was written"
  Nil
}

/// The ignore and rival entries the character holds, in friendship id order, read straight from
/// the database.
pub fn friendships_of(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> List(store.HeldFriendship) {
  let assert Ok(returned) =
    pog.query(
      "select friendship_id, other_character_id, friendship_type, note from character_friendship where character_id = $1 order by 1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use friendship_id <- decode.field(0, decode.int)
      use other_character_id <- decode.field(1, decode.int)
      use friendship_type <- decode.field(2, decode.int)
      use note <- decode.field(3, decode.string)
      decode.success(store.HeldFriendship(
        friendship_id:,
        other_character_id:,
        friendship_type:,
        note:,
      ))
    })
    |> pog.execute(pool)
    as "the friendship rows were read"
  returned.rows
}

/// `recipes_of` for a pool that holds a connection a test ended (`read_after_termination`).
pub fn recipes_after_termination(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> List(Int) {
  read_after_termination(fn() { recipes_read(pool:, character_id:) })
}

fn recipes_read(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> Result(pog.Returned(Int), pog.QueryError) {
  pog.query(
    "select tradeskill_schematic2_id from character_schematic where character_id = $1 order by 1",
  )
  |> pog.parameter(pog.int(character_id))
  |> pog.returning(decode.at([0], decode.int))
  |> pog.execute(pool)
}

/// The bind point and the save sequence the character's row holds, as a pair, read straight from
/// the database.
pub fn bind_point_and_sequence_of(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> #(Int, Int) {
  let assert Ok(returned) =
    pog.query(
      "select bind_point_id, save_sequence from character where character_id = $1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use bind_point_id <- decode.field(0, decode.int)
      use save_sequence <- decode.field(1, decode.int)
      decode.success(#(bind_point_id, save_sequence))
    })
    |> pog.execute(pool)
    as "the bind point row was read"
  let assert [row] = returned.rows as "the character exists"
  row
}

/// The machine's clock now, in Unix milliseconds: the clock a test compares a time the database
/// answers with, when the test can state it only to within the seconds a slow machine takes.
pub fn machine_unix_ms() -> Int {
  let #(seconds, nanoseconds) =
    timestamp.to_unix_seconds_and_nanoseconds(timestamp.system_time())
  seconds * 1000 + nanoseconds / 1_000_000
}

/// A load's answer with the time of its last save set to 0, after checking that time is within
/// `limit` seconds of the machine's clock: the row of a test is made a moment before its load, with
/// the machine's clock at that moment as its time (`create_saved_at`), a time no test can state
/// exactly, so a whole-answer equality compares the rest and the bound checks this one. Any other
/// answer is returned as it is.
pub fn with_saved_time_near_now(
  answer answer: store.Answer,
  limit limit: Int,
) -> store.Answer {
  case answer {
    ForWorld(CharacterLoaded(saved_at_unix_ms:, ..) as loaded) -> {
      assert int.absolute_value(machine_unix_ms() - saved_at_unix_ms)
        < limit * 1000
        as "the character was made a moment before its load, so its last save is a few seconds from the machine's clock"
      ForWorld(CharacterLoaded(..loaded, saved_at_unix_ms: 0))
    }
    other -> other
  }
}

/// Sets the character's last save back, `seconds` before the database's own clock: the time a
/// character that has been away has, without waiting for it.
pub fn set_saved_back(
  pool pool: pog.Connection,
  character_id character_id: Int,
  seconds seconds: Int,
) -> Nil {
  let assert Ok(_) =
    pog.query(
      "update character set last_saved_at = now() - $2::int * interval '1 second' where character_id = $1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(seconds))
    |> pog.execute(pool)
    as "the last save was set back"
  Nil
}

/// The default the database gives the column of the character table, and whether it may be
/// null (`NO` or `YES`), as a pair, read from the information schema: what a row made before
/// the column took.
pub fn column_default_of(
  pool pool: pog.Connection,
  column column: String,
) -> #(String, String) {
  let assert Ok(returned) =
    pog.query(
      "select column_default, is_nullable from information_schema.columns where table_schema = 'character' and table_name = 'character' and column_name = $1",
    )
    |> pog.parameter(pog.text(column))
    |> pog.returning({
      use column_default <- decode.field(0, decode.string)
      use is_nullable <- decode.field(1, decode.string)
      decode.success(#(column_default, is_nullable))
    })
    |> pog.execute(pool)
    as "the column's default was read"
  let assert [row] = returned.rows as "the character table has the column"
  row
}

/// The integer the named column of the character's row holds.
pub fn character_int(
  store store: Store,
  column column: String,
  character_id character_id: Int,
) -> Int {
  let assert Ok(returned) =
    pog.query("select " <> column <> " from character where character_id = $1")
    |> pog.parameter(pog.int(character_id))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as { "the " <> column <> " was read" }
  let assert [value] = returned.rows as "the character exists"
  value
}

/// The time the character's row holds as its last save, in milliseconds.
pub fn saved_ms(store store: Store, character_id character_id: Int) -> Int {
  character_int(
    store:,
    column: "(extract(epoch from last_saved_at) * 1000)::bigint",
    character_id:,
  )
}

/// A friendship row planted in the table: the id the database gave it, or the error it gave.
pub fn plant_friendship(
  pool pool: pog.Connection,
  character_id character_id: Int,
  other_character_id other_character_id: Int,
  friendship_type friendship_type: Int,
  note note: String,
) -> Result(Int, pog.QueryError) {
  pog.query(
    "insert into character_friendship (character_id, other_character_id, friendship_type, note) values ($1, $2, $3, $4) returning friendship_id",
  )
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(other_character_id))
  |> pog.parameter(pog.int(friendship_type))
  |> pog.parameter(pog.text(note))
  |> pog.returning(decode.at([0], decode.int))
  |> pog.execute(pool)
  |> result.map(fn(returned) {
    let assert [friendship_id] = returned.rows
      as "an insert returns its row's id"
    friendship_id
  })
}

/// The named column of the character's row set to `value`, as a test seeds a state the
/// server reaches by a longer way. The table's checks still apply.
pub fn set_character_int(
  pool pool: pog.Connection,
  column column: String,
  character_id character_id: Int,
  value value: Int,
) -> Nil {
  let assert Ok(_) =
    pog.query(
      "update character set " <> column <> " = $2 where character_id = $1",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(value))
    |> pog.execute(pool)
    as { "the " <> column <> " was set" }
  Nil
}

/// Item2 1039 of the client's tables, which stacks to 20.
pub const stackable_item2 = 1039

/// A character holding the Novice set and these stacks of Item2 1039, each
/// `#(bag index, count)`, in the inventory: its account, its id and the stacks as
/// the store holds them, in the order given.
pub fn holding_stacks(
  store store: Store,
  stacks stacks: List(#(Int, Int)),
) -> #(AccountId, store.CharacterId, List(store.HeldItem)) {
  let account = insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: list.append(
        character_support.row_466_items(),
        list.map(stacks, fn(stack) {
          NewItem(
            item2_id: Item2Id(stackable_item2),
            location: 1,
            bag_index: stack.0,
            stack_count: stack.1,
            charges: 0,
          )
        }),
      ),
    )
    as "a character holding the Novice set and the stacks"
  let held = held_by(store:, account:, character_id:)
  #(
    account,
    character_id,
    list.map(stacks, fn(stack) { item_in_bag(items: held, index: stack.0) }),
  )
}

/// The item the load finds in the inventory slot.
pub fn item_in_bag(
  items items: List(store.HeldItem),
  index index: Int,
) -> store.HeldItem {
  let assert Ok(item) =
    list.find(items, fn(item) { item.location == 1 && item.bag_index == index })
    as "the load finds an item in the slot"
  item
}

/// The credits and the items a login finds: a purchase's whole effect.
pub fn bought_state(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
) -> #(Int, List(store.HeldItem)) {
  let assert ForWorld(CharacterLoaded(currencies:, items:, ..)) =
    ask(store:, request: World(LoadCharacter(account, character_id, 0)))
    as "the account's character loads"
  let assert [store.HeldCurrency(currency_type_id: 1, amount:)] = currencies
    as "the character holds credits only"
  #(amount, items)
}

/// A placement that grows no stack and makes one stack of one `item2` at the bag slot.
pub fn one_new_stack(
  item2 item2: Int,
  bag_index bag_index: Int,
) -> store.Placed {
  store.Placed(item2_id: Item2Id(item2), grow: [], make: [
    store.NewStack(
      location: 1,
      bag_index:,
      stack_count: 1,
      words: store.plain_words,
    ),
  ])
}

/// A row planted in the reward track table, or the error the database gave.
pub fn plant_reward_track(
  store store: Store,
  character_id character_id: Int,
  reward_track_id reward_track_id: Int,
  points points: Int,
  claimed_mask claimed_mask: Int,
) -> Result(Nil, pog.QueryError) {
  pog.query(
    "insert into character_reward_track (character_id, reward_track_id, points, claimed_mask) values ($1, $2, $3, $4)",
  )
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.int(reward_track_id))
  |> pog.parameter(pog.int(points))
  |> pog.parameter(pog.int(claimed_mask))
  |> pog.execute(store.pool)
  |> result.replace(Nil)
}

/// The row the character holds for a track, read straight from the table, or `Error(Nil)`.
pub fn reward_track_row(
  store store: Store,
  character_id character_id: Int,
  track track: Int,
) -> Result(store.HeldRewardTrack, Nil) {
  let assert Ok(returned) =
    pog.query(
      "select points, claimed_mask from character_reward_track where character_id = $1 and reward_track_id = $2",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(track))
    |> pog.returning({
      use points <- decode.field(0, decode.int)
      use claimed_mask <- decode.field(1, decode.int)
      decode.success(store.HeldRewardTrack(
        reward_track_id: track,
        points:,
        claimed_mask:,
      ))
    })
    |> pog.execute(store.pool)
    as "the track row was read"
  list.first(returned.rows)
}

/// The count of each stack of an Item2 the character holds, in guid order.
pub fn stack_counts_of(
  store store: Store,
  character_id character_id: Int,
  item2 item2: Int,
) -> List(Int) {
  let assert Ok(returned) =
    pog.query(
      "select stack_count from character_item where character_id = $1 and item2_id = $2 order by item_guid",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(item2))
    |> pog.returning({
      use stack_count <- decode.field(0, decode.int)
      decode.success(stack_count)
    })
    |> pog.execute(store.pool)
    as "the item rows were read"
  returned.rows
}

/// The entries of the account's inventory, in entry id order, read straight from the table.
pub fn account_items_of(
  store store: Store,
  account account: AccountId,
) -> List(store.HeldAccountItem) {
  let AccountId(account_id) = account
  let assert Ok(returned) =
    pog.query(
      "select account_item_row_id, account_item_id from account_item where account_id = $1 order by 1",
    )
    |> pog.parameter(pog.int(account_id))
    |> pog.returning({
      use entry_id <- decode.field(0, decode.int)
      use account_item_id <- decode.field(1, decode.int)
      decode.success(store.HeldAccountItem(entry_id:, account_item_id:))
    })
    |> pog.execute(store.pool)
    as "the account item rows were read"
  returned.rows
}
