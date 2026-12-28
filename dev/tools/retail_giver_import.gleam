//// The quest giver import's run over a database (`tools/import_retail_giver` is its command):
//// reads the record's text, has the rule (`tools/retail_giver_spawn`) plan the stand of each
//// quest giver, receiver and target, and writes the stands into `spawn` as rows of source
//// `retail_record` in one transaction.
////
//// ```
//// text ─▶ pages with locations (tools/jabbithole_location)
//// spawn rows not written by an import ─▶ the stored rows
//// the content load (`Load`) ─▶ which creatures of the pages it starts, what its circles place
//// the client's tables and text ─▶ quests, needs, creatures, names, maps, looks
//// the worlds a map is tied to ─▶ their ground (the `grounds` callback)
//// all of it ─▶ rule ─▶ outcomes and stands ─▶ the report, and the places with no ground
//// stands ─▶ writer, one transaction: the page file still has the size the run read ─▶ compare
////           with the active rows an import wrote ─▶ refuse a much smaller read ─▶ record the
////           run ─▶ retire ─▶ insert
//// ```
////
//// - **It owns the rows its runs wrote, and deletes none.** A row the rule no longer produces or
////   has changed is retired: its `retired_by_import` is the run's id, and the content load reads
////   only rows no run has retired. A row is found by its creature, world and place (`is_same`
////   says what keeps it). A stand at the first of several locations its page lists holds that
////   count (`location_guess_of`), a server guess "location 1 of N". Rows of any other source, and
////   `retail_record` rows no run wrote, are never counted or touched.
//// - **It is idempotent:** a second run of the same input retires and writes nothing; it still
////   records itself in `retail_giver_import`. A dry run records nothing.
//// - **It refuses** a page file that changed size during the run or holds a line the reader
////   refuses, a database whose objective, faction or creature kind rows the load would refuse, a
////   table with no stored row, and a write of fewer rows than `read_size.smallest_read_percent`
////   of the active ones (`accept_smaller` lets it through). A refusal writes nothing.

import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/communicator_call
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/quest
import genesis_prime/data/content/refusal.{type Refusal}
import genesis_prime/data/language_file
import genesis_prime/data/table/communicator_messages
import genesis_prime/data/table/creature2.{type Creature2}
import genesis_prime/data/table/id.{Creature2Id, Quest2Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/map_zone
import genesis_prime/data/table/map_zone_world_join
import genesis_prime/data/table/quest2
import genesis_prime/data/table/world
import genesis_prime/data/table/world_zone
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/data/world/terrain.{type Ground}
import genesis_prime/map/objective_spawn.{GoalCreatureStored}
import genesis_prime/platform/digest
import genesis_prime/root/content/creature_faction as content_creature_faction
import genesis_prime/root/content/creature_names
import genesis_prime/root/content/dungeon as content_dungeon
import genesis_prime/root/content/objective_set
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/shared/combat/rating
import genesis_prime/shared/creature/creature_faction.{type Factions}
import genesis_prime/shared/creature/creature_kind
import genesis_prime/shared/creature/creature_quest
import genesis_prime/shared/creature/spawn.{type Looks}
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/quest_row
import gleam/bit_array
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam/string
import pog
import simplifile
import tools/coverage/giver_class
import tools/dev_database
import tools/jabbithole_location.{type Page}
import tools/jabbithole_page
import tools/play_creature_kinds
import tools/read_size
import tools/retail_giver_import/sql
import tools/retail_giver_spawn.{
  type Inputs, type Namesakes, type Need, type Plan, type Quest, type Stand,
  type Stored, Inputs,
}

/// What the run does with the rows it counted.
pub type Mode {
  /// Writes, but refuses a read under `read_size.smallest_read_percent` of the active rows unless
  /// `accept_smaller` is true.
  Write(accept_smaller: Bool)
  /// Counts and writes nothing.
  DryRun
}

/// The (world, creature) pairs the content load's placement settles beside these stored spawn
/// rows (`settled_pairs`).
pub type Circles =
  fn(List(spawn.Row)) -> Result(Set(#(Int, Int)), Failure)

/// The creature ids of these spawn rows, one row of each creature with an id of its own, that
/// the content load starts or sends as static objects.
pub type Started =
  fn(List(spawn.Row)) -> Result(Set(Int), Failure)

/// What the content load makes of spawn rows over the play database.
pub type Load {
  Load(circles: Circles, started: Started)
}

/// What the run reads of the client's tables and the ground: the quests with a creature giver,
/// the receivers and targets of every quest, every Creature2 row with its name text, the looks
/// and chosen factions, the creatures that only call (`retail_giver_spawn.call_only`), the ground
/// of the worlds given (`grounds` is asked once, with the worlds a stand may be in), and the
/// content load over the play database (`load`).
pub type Context {
  Context(
    quests: List(Quest),
    needs: List(Need),
    creatures: Dict(Int, Creature2),
    names: Dict(Int, String),
    map_worlds: Dict(String, Set(Int)),
    looks: Looks,
    factions: Factions,
    call_only: Set(Int),
    grounds: fn(List(Int)) -> Dict(Int, Ground),
    load: fn(pog.Connection) -> Result(Load, Failure),
    built_worlds: List(Int),
  )
}

/// How the active rows of the import stood against the incoming ones.
pub type Counts {
  Counts(inserted: Int, changed: Int, retired: Int, unchanged: Int)
}

/// What a run did: the plan, the namesakes of its stands, how the rows stood and the run's id
/// (none for a dry run).
pub type Done {
  Done(plan: Plan, namesakes: Namesakes, counts: Counts, run: Option(Int))
}

/// Why a run did not finish; nothing was written.
pub type Failure {
  /// The file was refused.
  RecordRefused(refusal: jabbithole_page.Refusal)
  /// The page file had `read` bytes when the run read it and `now` when the write started.
  PageFileChanged(read: Int, now: Int)
  /// The page file's size could not be read when the write started.
  PageFileUnreadable(file: String, error: simplifile.FileError)
  /// The spawn table gave no row the import did not write, so every quest giver would look
  /// unserved and be written beside the one the world database stands.
  NoStoredSpawns
  /// The content load would refuse rows of this database, so what its circles place cannot be
  /// known.
  ContentRefused(refusals: List(Refusal))
  /// The import would write fewer rows than `read_size.smallest_read_percent` of the active rows.
  ReadTooSmall(writing: Int, active: Int)
  /// The database refused a row, naming the constraint (`dev_database.Refused`), or failed
  /// in another way.
  Database(failure: dev_database.Failure)
}

/// Why the context could not be read: the sentence of what could not be.
pub type ContextFailure {
  ContextFailure(reason: String)
}

/// The statements the transaction runs besides one insert per row: the read of the active
/// rows, the record of the run, the retire, and the transaction's own begin and commit. Each is
/// allowed pog's own query timeout.
const statements = 5

/// The source the import's rows state.
const source = "retail_record"

/// How near, in each of x and z, an active row's place must be to an incoming one for them to be
/// the same place: the table holds `real` (32-bit) values, a page's place is read as a double.
const same_place = 0.01

/// A row to write: the spawn row of a stand, with the page it was read from and the mark of a
/// stand at the first of several locations (`location_guess_of`: how many the page lists).
type Incoming {
  Incoming(
    row: spawn.Row,
    page_url: String,
    captured: String,
    location_guess_of: Option(Int),
  )
}

/// The context over the client's tables: the quests with a creature giver, the names the
/// client's text file `language_file` gives, and the ground each world's asset holds in the
/// terrain `folder`, or the failure that says what could not be read.
pub fn read_context(
  tables tables: store.Tables,
  language_file language_path: String,
  folder folder: String,
) -> Result(Context, ContextFailure) {
  // The tool runs no content load, and its placement reads the built dungeons, so they are put
  // under a key of this run's own.
  let tables = content_dungeon.beside(tables:)
  use is_folder <- result.try(
    simplifile.is_directory(folder)
    |> result.map_error(fn(error) {
      ContextFailure(
        "the terrain folder "
        <> folder
        <> " could not be read: "
        <> simplifile.describe_error(error),
      )
    }),
  )
  use <- bool.guard(
    !is_folder,
    Error(ContextFailure(
      "the terrain folder "
      <> folder
      <> " is not a folder: the client's ground files are not extracted there",
    )),
  )
  let creatures =
    list.map(creature2.all(tables), fn(creature) { #(creature.id, creature) })
    |> dict.from_list
  use names <- result.try(
    creature_names.names_in(
      file: language_path,
      ids: dict.map_values(creatures, fn(_, creature) {
        creature.localized_text_id_name
      }),
    )
    |> result.map(fn(found) { found.named })
    |> result.map_error(fn(failure) {
      ContextFailure(creature_names.describe(failure:))
    }),
  )
  use language <- result.try(
    language_file.read_file(file: language_path)
    |> result.map_error(fn(failure) {
      ContextFailure(language_file.describe_failure(failure:))
    }),
  )
  use zone_names <- result.try(texts_of(
    language:,
    text_ids: list.map(world_zone.all(tables), fn(zone) {
      #(zone.id, zone.localized_text_id_name)
    }),
  ))
  use map_names <- result.map(texts_of(
    language:,
    text_ids: list.map(map_zone.all(tables), fn(zone) {
      #(zone.id, zone.localized_text_id_name)
    }),
  ))
  Context(
    quests: retail_giver_spawn.quests_of(
      creatures:,
      zone_ids: dict.from_list(
        list.map(quest2.all(tables), fn(quest) {
          #(quest.id, quest.world_zone_id)
        }),
      ),
      zone_names:,
      chain_of: top_zone.chain(tables:, world_zone_id: _),
    ),
    needs: retail_giver_spawn.needs_of(tables:, creatures:, zone_names:),
    creatures:,
    names:,
    map_worlds: retail_giver_spawn.map_worlds_of(
      map_names:,
      joins: list.map(map_zone_world_join.all(tables), fn(row) {
        #(row.map_zone_id, row.world_id)
      }),
    ),
    looks: spawn.looks(tables:),
    // The load applies the table's chosen faction over a stored row's, so a stored row
    // holds its Creature2 row's own.
    factions: creature_faction.none(),
    call_only: retail_giver_spawn.call_only(
      creatures:,
      calls: calls_that_ring(tables:),
    ),
    grounds: grounds_of(tables:, folder:),
    load: load_of(tables:, names:),
    built_worlds: dungeon.worlds(tables),
  )
}

/// The (quest, creature) pairs of the communicator calls that start a quest: the ones the server
/// starts and rings somewhere (`communicator_call.server_started`), and the ones the client rings
/// itself, of a creature that gives the quest and a quest with the communicator flag, which the
/// client's `0x14043bf30` asks of both.
pub fn calls_that_ring(tables tables: store.Tables) -> Set(#(Int, Int)) {
  let silent =
    communicator_call.server_started(tables:)
    |> list.filter_map(fn(call) {
      case call.outcome {
        communicator_call.Silent(..) -> Ok(call.row_id)
        communicator_call.Rings(..) -> Error(Nil)
      }
    })
    |> set.from_list
  communicator_messages.all(tables)
  |> list.filter_map(fn(row) {
    use found <- result.try(quest2.get(
      tables:,
      id: Quest2Id(row.quest_id_delivered),
    ))
    use creature <- result.try(creature2.get(
      tables:,
      id: Creature2Id(row.creature_id),
    ))
    let rings =
      !set.contains(silent, row.id)
      && quest_row.has_flag(flags: found.flags, flag: quest.communicator_flag)
      && list.contains(creature_quest.given_quest_ids(creature), found.id)
    case rings {
      True -> Ok(#(found.id, creature.id))
      False -> Error(Nil)
    }
  })
  |> set.from_list
}

/// The content load over the play database: its objective tables, chosen factions and creature
/// kind rows are read once, and the kinds are selected over the rows asked about, as the load
/// selects them over the rows it places beside. `circles` is the load's placement
/// (`objective_spawn.place`), with no ground read, since a ground moves a unit's height, never
/// which units stand; `started` is its selection (`started_by_the_load`).
fn load_of(
  tables tables: store.Tables,
  names names: Dict(Int, String),
) -> fn(pog.Connection) -> Result(Load, Failure) {
  fn(db) {
    use objective_rows <- result.try(
      objective_set.rows(db) |> result.map_error(stopped),
    )
    let objectives = objective_set.check(rows: objective_rows, tables:)
    use _checked <- result.try(case objective_set.refusals(objectives) {
      [] -> Ok(Nil)
      refusals -> Error(ContentRefused(refusals))
    })
    use faction_rows <- result.try(
      content_creature_faction.rows(db) |> result.map_error(stopped),
    )
    use factions <- result.try(
      creature_faction.select(rows: faction_rows, tables:)
      |> result.map_error(ContentRefused),
    )
    use selected <- result.try(
      play_creature_kinds.rows(db) |> result.map_error(stopped),
    )
    use rows <- result.map(selected |> result.map_error(ContentRefused))
    let kills =
      objective_set.accepted(checked: objectives, table: kill_objective.table)
    let clicks =
      objective_set.accepted(checked: objectives, table: click_objective.table)
    let kinds_over = fn(spawn_rows) {
      let #(selected_kinds, _guessed) =
        play_creature_kinds.kinds_of_rows(
          tables:,
          kind_rows: rows.kind,
          special_rows: rows.special,
          auto_attack_rows: rows.auto_attack,
          retail_rows: rows.retail,
          boss_rows: rows.boss,
          spawn_rows:,
          kills:,
          clicks:,
          factions:,
          names:,
        )
      selected_kinds |> result.map_error(ContentRefused)
    }
    let circles = fn(stored) {
      use kinds <- result.map(kinds_over(stored))
      objective_spawn.place(
        tables:,
        stored:,
        factions:,
        kinds:,
        kills:,
        clicks:,
        grounds: dict.new(),
      )
      |> settled_pairs
    }
    let started = fn(asked: List(spawn.Row)) {
      use kinds <- result.map(kinds_over(asked))
      started_by_the_load(rows: asked, tables:, kills:, kinds:, factions:)
    }
    Load(circles:, started:)
  }
}

/// The (world, creature) pairs the placement leaves no retail row to write for: the ones a
/// circle stands, and the ones it leaves out because a stored creature counts for the same
/// dungeon goal (`GoalCreatureStored`), so a Veteran boss does not stand beside the Normal one.
/// The quests that count such a boss are a stated gap of its dungeon (`dungeon_event`).
pub fn settled_pairs(
  placed placed: objective_spawn.Placed,
) -> Set(#(Int, Int)) {
  let left_to_a_stored_one =
    list.filter_map(placed.skipped, fn(skipped) {
      case skipped.why {
        GoalCreatureStored(creature_id:, world_id:, ..) ->
          Ok(#(world_id, creature_id))
        _ -> Error(Nil)
      }
    })
  objective_spawn.rows_of(placed)
  |> list.map(fn(row) { #(row.world_id, row.creature_id) })
  |> list.append(left_to_a_stored_one)
  |> set.from_list
}

/// The creatures of these spawn rows that the content load starts or sends as static objects
/// (`spawn.select`, the load's own rule): the rows have ids of their own.
pub fn started_by_the_load(
  rows rows: List(spawn.Row),
  tables tables: store.Tables,
  kills kills: Set(Int),
  kinds kinds: creature_kind.Kinds,
  factions factions: Factions,
) -> Set(Int) {
  let selection =
    spawn.select(
      rows:,
      tables:,
      kills:,
      formulas: rating.formulas(tables:),
      kinds:,
      factions:,
      vendor_creatures: set.new(),
    )
  dict.values(selection.worlds)
  |> list.flat_map(fn(world) { dict.values(world.objects) })
  |> list.map(fn(object) { object.creature_id.value })
  |> set.from_list
  |> set.union(spawn.started_creatures(selection:))
}

/// The text each WorldZone id has in the language file: empty for a zone with none, which no
/// page's map matches. The pairs are a zone id and its name text id.
fn texts_of(
  language language: language_file.LanguageFile,
  text_ids text_ids: List(#(Int, Int)),
) -> Result(Dict(Int, String), ContextFailure) {
  list.try_fold(text_ids, dict.new(), fn(texts, entry) {
    use found <- result.map(
      language_file.text(file: language, text_id: entry.1)
      |> result.map_error(fn(refusal) {
        ContextFailure(language_file.describe(refusal:))
      }),
    )
    dict.insert(texts, entry.0, option.unwrap(found, ""))
  })
}

/// The ground of each world asked for, read from the terrain `folder`: every ground file of the
/// world's asset, once for each asset. A world whose asset cannot be read has no ground, so no
/// quest in it stands.
fn grounds_of(
  tables tables: store.Tables,
  folder folder: String,
) -> fn(List(Int)) -> Dict(Int, Ground) {
  let read = content_terrain.folder_reader(folder)
  fn(world_ids) {
    let worlds =
      list.filter(world.all(tables), fn(row) {
        list.contains(world_ids, row.id)
        && content_terrain.asset(world: row) != ""
      })
    let reads =
      list.fold(worlds, dict.new(), fn(reads, row) {
        let asset = content_terrain.asset(world: row)
        case dict.has_key(reads, asset) {
          True -> reads
          False -> dict.insert(reads, asset, read(asset, []))
        }
      })
    list.filter_map(worlds, fn(row) {
      case dict.get(reads, content_terrain.asset(world: row)) {
        Ok(Ok(ground)) -> Ok(#(row.id, ground))
        Ok(Error(_)) | Error(Nil) -> Error(Nil)
      }
    })
    |> dict.from_list
  }
}

/// The rule's plan over a context, the stored rows, the placement over them and the pages,
/// with the inputs it was made from: the ground is read of the worlds the rule says a stand may
/// be in, and the rule asks the placement about the stored rows with the rows it hands over
/// (`retail_giver_spawn.plan_with_standing_circles`).
pub fn planned(
  context context: Context,
  stored stored: List(spawn.Row),
  load load: Load,
  pages pages: List(Page),
) -> Result(#(Inputs, Plan), Failure) {
  let bare =
    Inputs(
      quests: context.quests,
      needs: context.needs,
      creatures: context.creatures,
      names: context.names,
      stored: list.map(stored, stored_of),
      map_worlds: context.map_worlds,
      pages:,
      grounds: dict.new(),
      looks: context.looks,
      factions: context.factions,
      call_only: context.call_only,
      unstarted: set.new(),
      circled: set.new(),
      built_worlds: context.built_worlds,
    )
  let grounds = context.grounds(retail_giver_spawn.worlds(inputs: bare))
  retail_giver_spawn.plan_with_standing_circles(
    inputs: Inputs(..bare, grounds:),
    placed: fn(rows) { load.circles(list.append(stored, rows)) },
    started: load.started,
  )
}

/// A stored spawn row as the rule reads it.
fn stored_of(row: spawn.Row) -> Stored {
  retail_giver_spawn.Stored(
    spawn_id: row.id,
    creature_id: row.creature_id,
    entity_type: row.entity_type,
    world_id: row.world_id,
    x: row.x,
    y: row.y,
    z: row.z,
  )
}

/// Runs the import of the text of the page `file` over the client's `context`. `file_size` gives
/// the file's size in bytes, or why it could not be read, when the write starts.
pub fn run(
  db db: pog.Connection,
  text text: String,
  file file: String,
  file_size file_size: fn(String) -> Result(Int, simplifile.FileError),
  context context: Context,
  mode mode: Mode,
) -> Result(Done, Failure) {
  use pages <- result.try(
    jabbithole_location.read(text:) |> result.map_error(RecordRefused),
  )
  use load <- result.try(context.load(db))
  use stored <- result.try(read_stored(db:))
  use #(inputs, plan) <- result.try(planned(context:, stored:, load:, pages:))
  let namesakes = retail_giver_spawn.namesakes(inputs:, plan:)
  let read = bit_array.byte_size(bit_array.from_string(text))
  use now <- result.try(
    file_size(file)
    |> result.map_error(fn(error) { PageFileUnreadable(file:, error:) }),
  )
  use <- bool.guard(now != read, Error(PageFileChanged(read:, now:)))
  use #(counts, run) <- result.map(write(
    db:,
    incoming: list.map(plan.stands, incoming_of),
    input_sha256: digest.sha256(bit_array.from_string(text)),
    mode:,
  ))
  Done(plan:, namesakes:, counts:, run:)
}

/// The size of the page file in bytes now, or why it cannot be read.
pub fn size_of(file file: String) -> Result(Int, simplifile.FileError) {
  simplifile.file_info(file)
  |> result.map(fn(info) { info.size })
}

/// The spawn rows the load reads that the import does not own, or `NoStoredSpawns`.
fn read_stored(db db: pog.Connection) -> Result(List(spawn.Row), Failure) {
  use rows <- result.try(
    content_spawn.rows(db)
    |> result.map_error(fn(failure) { stopped(failure.error) }),
  )
  use active <- result.try(sql.active_rows(db) |> result.map_error(stopped))
  let owned = set.from_list(list.map(active.rows, fn(row) { SpawnId(row.id) }))
  case list.filter(rows, fn(row) { !set.contains(owned, row.id) }) {
    [] -> Error(NoStoredSpawns)
    stored -> Ok(stored)
  }
}

fn incoming_of(stand: Stand) -> Incoming {
  Incoming(
    row: stand.row,
    page_url: stand.page.url,
    captured: stand.page.captured,
    location_guess_of: stand.mark,
  )
}

/// Whether the active row says what the incoming one would: the same creature, world, area,
/// unit type, look, factions, height, page, capture and location mark, and a facing that is a
/// guess. The place matches within the table's 32-bit precision (`compare` finds the row by it).
fn is_same(row row: sql.ActiveRowsRow, incoming incoming: Incoming) -> Bool {
  let wanted = incoming.row
  row.area_id == wanted.area_id
  && row.entity_type == wanted.entity_type
  && row.display_info_id == wanted.display_info_id
  && row.outfit_info_id == wanted.outfit_info_id
  && row.faction_id == wanted.faction_id
  && row.base_faction_id == wanted.base_faction_id
  && is_near(row.y, wanted.y)
  && row.page_url == incoming.page_url
  && row.captured == incoming.captured
  && row.location_guess_of == incoming.location_guess_of
  && row.facing_guess
}

/// Whether two coordinates are the same place, as the table's 32-bit values go.
fn is_near(one: Float, other: Float) -> Bool {
  float.absolute_value(one -. other) <. same_place
}

/// Compares the active rows with the incoming ones: the ids to retire, the incoming rows to
/// write and the counts. A row is found by its creature, world and place; one that is found and
/// is the same is kept, one that is found and differs is retired and written again, an active
/// row no incoming row names is retired, and an incoming row no active row holds is written.
fn compare(
  active active: List(sql.ActiveRowsRow),
  incoming incoming: List(Incoming),
) -> #(List(Int), List(Incoming), Counts) {
  let found = fn(row: sql.ActiveRowsRow, item: Incoming) {
    row.creature_id == item.row.creature_id
    && row.world_id == item.row.world_id
    && is_near(row.x, item.row.x)
    && is_near(row.z, item.row.z)
  }
  let #(kept, changed, new) =
    list.fold(incoming, #([], [], []), fn(state, item) {
      case list.find(active, found(_, item)) {
        Ok(row) ->
          case is_same(row:, incoming: item) {
            True -> #([row.id, ..state.0], state.1, state.2)
            False -> #(state.0, [#(row.id, item), ..state.1], state.2)
          }
        Error(Nil) -> #(state.0, state.1, [item, ..state.2])
      }
    })
  let named =
    set.from_list(list.append(kept, list.map(changed, fn(entry) { entry.0 })))
  let gone = list.filter(active, fn(row) { !set.contains(named, row.id) })
  let changed = list.reverse(changed)
  let new = list.reverse(new)
  #(
    list.append(
      list.map(gone, fn(row) { row.id }),
      list.map(changed, fn(entry) { entry.0 }),
    ),
    list.append(list.map(changed, fn(entry) { entry.1 }), new),
    Counts(
      inserted: list.length(new),
      changed: list.length(changed),
      retired: list.length(gone),
      unchanged: list.length(kept),
    ),
  )
}

/// Compares and writes in one transaction. Gives how the rows stood and the run's id
/// (none for a dry run).
fn write(
  db db: pog.Connection,
  incoming incoming: List(Incoming),
  input_sha256 input_sha256: String,
  mode mode: Mode,
) -> Result(#(Counts, Option(Int)), Failure) {
  dev_database.transaction(
    db:,
    deadline_ms: { statements + list.length(incoming) }
      * dev_database.default_timeout_ms,
    work: fn(tx) { in_transaction(tx:, incoming:, input_sha256:, mode:) },
  )
  |> result.map_error(dev_database.error_of(_, wrap: Database))
}

/// The transaction's work: compares, checks the size of the read and, unless it is a dry
/// run, records the run, retires the rows to retire and writes the rows to write.
fn in_transaction(
  tx tx: pog.Connection,
  incoming incoming: List(Incoming),
  input_sha256 input_sha256: String,
  mode mode: Mode,
) -> Result(#(Counts, Option(Int)), Failure) {
  use returned <- result.try(sql.active_rows(tx) |> result.map_error(stopped))
  let #(retire_ids, to_write, counts) =
    compare(active: returned.rows, incoming:)
  use _checked <- result.try(case mode {
    Write(accept_smaller: False) -> read_is_large_enough(counts:)
    Write(accept_smaller: True) | DryRun -> Ok(Nil)
  })
  case mode {
    DryRun -> Ok(#(counts, None))
    Write(..) -> {
      use run <- result.try(start_run(tx:, input_sha256:, counts:))
      use _retired <- result.try(
        sql.retire_rows(tx, run, retire_ids) |> result.map_error(stopped),
      )
      use _written <- result.map(
        list.try_each(to_write, fn(item) { insert(tx:, run:, item:) }),
      )
      #(counts, Some(run))
    }
  }
}

/// Records the run with its counts and gives its id.
fn start_run(
  tx tx: pog.Connection,
  input_sha256 input_sha256: String,
  counts counts: Counts,
) -> Result(Int, Failure) {
  use started <- result.try(
    sql.start_import(
      tx,
      input_sha256,
      counts.inserted + counts.changed,
      counts.retired + counts.changed,
      counts.unchanged,
    )
    |> result.map_error(stopped),
  )
  case started.rows {
    [sql.StartImportRow(id:)] -> Ok(id)
    _ ->
      Error(
        Database(dev_database.NotChanged("the insert of the run gave no id")),
      )
  }
}

/// Writes one row of the run: the stand's row with its page, the facing a guess and the mark
/// (0 for none, which the query stores as none).
fn insert(
  tx tx: pog.Connection,
  run run: Int,
  item item: Incoming,
) -> Result(Nil, Failure) {
  let row = item.row
  sql.insert_row(
    tx,
    source,
    run,
    row.entity_type,
    row.creature_id,
    row.world_id,
    row.area_id,
    row.x,
    row.y,
    row.z,
    row.rotation_x,
    row.rotation_y,
    row.rotation_z,
    row.display_info_id,
    row.outfit_info_id,
    row.faction_id,
    row.base_faction_id,
    row.world_object_id,
    row.world_socket_id,
    item.page_url,
    item.captured,
    True,
    option.unwrap(item.location_guess_of, 0),
  )
  |> result.map(fn(_) { Nil })
  |> result.map_error(stopped)
}

fn stopped(error: pog.QueryError) -> Failure {
  Database(dev_database.failure_of(error:))
}

/// Refuses a read that writes fewer rows than `read_size.smallest_read_percent` of the active
/// rows; a table with no active row passes.
fn read_is_large_enough(counts counts: Counts) -> Result(Nil, Failure) {
  read_size.check_comparison(
    inserted: counts.inserted,
    changed: counts.changed,
    retired: counts.retired,
    unchanged: counts.unchanged,
  )
  |> result.map_error(fn(sizes) {
    ReadTooSmall(writing: sizes.0, active: sizes.1)
  })
}

/// The sentence for a failure.
pub fn describe(failure failure: Failure) -> String {
  case failure {
    RecordRefused(refusal:) ->
      jabbithole_page.describe(refusal:) <> ": nothing was written"
    PageFileChanged(read:, now:) ->
      "the page file had "
      <> int.to_string(read)
      <> " bytes when the run read it and "
      <> int.to_string(now)
      <> " when the write started: it changed during the run, so nothing was written"
    PageFileUnreadable(file:, error:) ->
      "the page file "
      <> file
      <> " could not be read when the write started: "
      <> simplifile.describe_error(error)
      <> ": nothing was written"
    NoStoredSpawns ->
      "the spawn table holds no row the import did not write, so every quest giver would look unserved and be written beside the one the world database stands: run tools/import_world_data first; nothing was written"
    ContentRefused(refusals:) ->
      "the content load would refuse rows of this database, so what its circles place cannot be known: "
      <> string.join(list.map(refusals, refusal.describe), "; ")
      <> ": nothing was written"
    ReadTooSmall(writing:, active:) ->
      "the import would write "
      <> int.to_string(writing)
      <> " rows, under "
      <> int.to_string(read_size.smallest_read_percent)
      <> "% of the "
      <> int.to_string(active)
      <> " active rows of the quest giver import: nothing was written; pass --accept-smaller-read if the smaller read is right"
    Database(failure:) ->
      dev_database.describe(failure, "import the retail record's quest givers")
  }
}

/// The line of one outcome: the quest, the part (none for its giver) and what became of it.
fn outcome_line(
  stands stands: List(Stand),
  role role: Option(retail_giver_spawn.Role),
  outcome outcome: retail_giver_spawn.Outcome,
) -> String {
  let #(quest_id, became) = case outcome {
    retail_giver_spawn.Stands(quest_id:, creature_id:) -> {
      let label = case role {
        None ->
          giver_class.standing_label(mark: retail_giver_spawn.quest_mark(
            stands:,
            quest_id:,
          ))
        Some(role) ->
          giver_class.need_standing_label(mark: retail_giver_spawn.need_mark(
            stands:,
            quest_id:,
            role:,
          ))
      }
      #(quest_id, label <> creature_suffix(creature_id:))
    }
    retail_giver_spawn.AtItsCircle(quest_id:, creature_id:, ..) -> #(
      quest_id,
      giver_class.at_its_circle_label <> creature_suffix(creature_id:),
    )
    retail_giver_spawn.LeftOut(quest_id:, why:) -> {
      let creature = case why {
        retail_giver_spawn.NotStarted(creature_id:)
        | retail_giver_spawn.CallOnly(creature_id:) ->
          creature_suffix(creature_id:)
        retail_giver_spawn.NoZoneName
        | retail_giver_spawn.NoPageOnTheMap
        | retail_giver_spawn.TwoGiverCreatures
        | retail_giver_spawn.TwoPositions
        | retail_giver_spawn.MapNotTiedToOneWorld
        | retail_giver_spawn.NoGroundRead(..) -> ""
      }
      #(quest_id, "left out, " <> giver_class.reason_label(why:) <> creature)
    }
  }
  let part = case role {
    None -> ""
    Some(role) -> " " <> part_label(role:)
  }
  "quest " <> int.to_string(quest_id) <> part <> ": " <> became
}

fn creature_suffix(creature_id creature_id: Int) -> String {
  " (creature " <> int.to_string(creature_id) <> ")"
}

fn part_label(role role: retail_giver_spawn.Role) -> String {
  case role {
    retail_giver_spawn.Receiver -> "receiver"
    retail_giver_spawn.Kill(objective_id:) ->
      "kill objective " <> int.to_string(objective_id)
    retail_giver_spawn.Talk(objective_id:) ->
      "talk objective " <> int.to_string(objective_id)
    retail_giver_spawn.Use(objective_id:) ->
      "use objective " <> int.to_string(objective_id)
  }
}

/// What a run printed: the outcomes by reason, the stands, the rows' counts, the namesakes and,
/// with `list_all`, each quest's line.
pub fn report(
  done done: Done,
  list_all list_all: Bool,
  dry_run dry_run: Bool,
) -> String {
  let stands = done.plan.stands
  let counts = done.counts
  let rows = [
    giver_class.render(plan: done.plan),
    "",
    "Stands: "
      <> int.to_string(list.length(stands))
      <> " rows of "
      <> int.to_string(
      list.length(
        list.unique(list.map(stands, fn(stand) { stand.row.creature_id })),
      ),
    )
      <> " creatures, each at the first location its page lists",
    "Namesake heights: "
      <> int.to_string(
      list.count(stands, fn(stand) { stand.at_namesake_height }),
    )
      <> " stands take the height of a stored row of a creature of the same name within 5 units in x and z, the others the ground's",
    giver_class.render_namesakes(namesakes: done.namesakes, list_all:),
    case dry_run {
      True -> "A dry run: nothing was written. The rows would be:"
      False -> "The rows of the import:"
    }
      <> " "
      <> int.to_string(counts.inserted)
      <> " inserted, "
      <> int.to_string(counts.changed)
      <> " changed, "
      <> int.to_string(counts.retired)
      <> " retired, "
      <> int.to_string(counts.unchanged)
      <> " unchanged",
  ]
  let each = case list_all {
    False -> []
    True ->
      list.append(
        list.map(done.plan.outcomes, fn(outcome) {
          outcome_line(stands:, role: None, outcome:)
        }),
        list.map(done.plan.needs, fn(need) {
          outcome_line(stands:, role: Some(need.role), outcome: need.outcome)
        }),
      )
  }
  string.join(list.flatten([rows, each]), "\n")
}
