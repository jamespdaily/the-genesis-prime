-- Saves where a character stands: its world, zone, position and facing, the place
-- it left for a plot, and the
-- health, experience and level it has, its rested pool and its quest log, in one
-- statement, so they are saved together or not at all; the experience is $15 and
-- the level it makes $16. The rested pool is $21 (the experience a kill adds to
-- its own); the same write sets `last_saved_at` to $22, the time of the save in
-- Unix milliseconds that the caller gives (its recorded clock, never the
-- database's), which load_character.sql answers back to the millisecond. The
-- experience on the four paths is $23 (Soldier), $24 (Settler), $25 (Scientist) and
-- $26 (Explorer), bigint so that a value from -2^63 to 2^63 - 1 outside the column's check
-- is refused by the check, not wrapped by the driver as an integer would be (migration
-- 0076). A path's total is never lowered: the larger of the stored one and the
-- save's is kept, because the path mission save writes the totals too and a place
-- save made before it may arrive after it; a value below 0 is still written, so that
-- the check refuses it. The action set the character plays is $27. The place the
-- player left for a plot is $29 to $36 when $28 is true, and NULL (it has left for
-- none) when it is false: the world, zone, position and facing of one place, written
-- here so that the two places are one save's. The
-- time is added to the epoch as a text interval, so it is whole-number arithmetic
-- with no float. The instance of the dungeon copy the place lies in is $38 when $37 is
-- true, and NULL (the place lies in no copy) when it is false, written here so that a
-- saved place and its copy are one save's. The health is $13 when $14 is true, and NULL (nothing saved: the
-- next entry is alive at full health) when it is false, since
-- squirrel cannot type a parameter that may be NULL. A dead player saves 0,
-- which its next entry is dead at. It writes only
-- while the character is still held by the login that made the save, that is
-- while its `session_epoch` is still the one that login raised it to
-- (load_character.sql), and only when the save is newer than the last one stored
-- for that login: `save_sequence` ($12) is above the stored one. A login that
-- came after raised the epoch, so a save from an older login matches no row and
-- changes nothing; a save of this login that comes after a newer one of its own
-- matches none either. The account's id is in the statement, as for a load. No
-- row means the epoch moved on, a newer save was stored first, or the account
-- has no such character.
--
-- The quest log is $17, a JSON array with one object for each quest the character
-- has a record of, whose keys are the columns of `character_quest` (a completed
-- time in whole Unix seconds): it is unpacked here so that squirrel needs no array
-- of arrays. The log is the whole log, so a row the character no longer has is
-- deleted and a row that changed is written, both only through the row the fence
-- above matched, so a save the fence refuses writes no quest row either. A row
-- that did not change is not written, and not locked either: `on conflict do update`
-- locks the row it finds even when its `where` turns the update away, so the insert
-- reads only the rows that are new or differ from the held one (a left join against the
-- held rows, `is distinct from` so a column that goes to or from null counts as changed),
-- and an unchanged log writes no row lock and so no WAL record for it. The objects an
-- objective has counted are two
-- columns of the row (`used_objective` and `used_spawn`, of one length, one entry
-- for each object), written, left and deleted with it and by the same statements
-- (`gone` and `put`, both reading `saved`), so a stale save changes and deletes no
-- entry, and a quest row the log leaves out takes its entries with it; a row's
-- entries are the whole set, so a save with fewer replaces the stored ones. A row
-- that is not active has NULL in both, and an active row has two arrays, empty while it has
-- counted none (`character_quest_active_has_its_used_objects`). The statement runs after
-- lock_character_for_save.sql in one transaction: a statement takes its snapshot
-- before it waits for a row another save holds, so without the lock a save that
-- waited would delete or keep quest rows by the log the earlier save had not yet
-- written, and leave a quest the later log dropped.
--
-- The action slots are $18, a JSON array with one object for each slot of each
-- action set the character has saved, whose keys are the columns of
-- `character_action_slot`; an empty array writes nothing. A slot that changed is
-- written through the row the fence above matched, so a save the fence refuses
-- writes no slot either; one that did not change is not written or locked (the
-- same filter as the quest rows), and no slot is deleted (a saved set is never
-- un-saved). Two abilities swapped between two
-- slots in one save are two updates of one statement, which the table's unique
-- key accepts because it is checked at the statement's end.
--
-- The tiers are $19, a JSON array with one object for each ability held above tier 1
-- in each action set, whose keys are the columns of `character_ability_tier`. Like the
-- quest log it is the whole list: a tier row the list leaves out is deleted (a tier
-- returned to 1 has no row, and an empty array deletes every one), and a row whose tier
-- changed is written, both only through the row the fence above matched, so a save the
-- fence refuses writes and deletes no tier row either. A row that did not change is not
-- written or locked (the same filter as the quest rows). The rows deleted are not in the
-- list and the rows written are, so the two never touch one row. Two objects for one set and ability fail the statement with an
-- error no check names.
--
-- The AMPs are $20, a JSON array with one object for each AMP held in each action set,
-- whose keys are the columns of `character_action_amp`. It is the whole list as the tiers
-- are: an AMP row the list leaves out is deleted (an empty array deletes every one) and one
-- it names is written, both only through the row the fence above matched. A row has no
-- value but its key, so one already held is not written.
--
-- The wear is $39, a JSON array with one object for each item worn or in the bags that holds
-- durability, whose keys are `item_guid` and `durability_lost`. A row of `character_item` whose
-- loss differs is written, only through the row the fence above matched, so a save the fence
-- refuses writes no item either; a row that does not differ is not written or locked, and no
-- item at another location than 0 (worn) and 1 (the bags) is touched.
with saved as (
  update character
  set
    world_id = $4,
    world_zone_id = $5,
    position_x = $6,
    position_y = $7,
    position_z = $8,
    rotation_yaw = $9,
    rotation_pitch = $10,
    rotation_roll = $11,
    save_sequence = $12,
    health = case when $14 then $13::int end,
    experience = $15::int,
    level = $16::int,
    rest_experience = $21::int,
    soldier_experience = case when $23::bigint < 0 then $23::bigint
      else greatest(soldier_experience, $23::bigint) end,
    settler_experience = case when $24::bigint < 0 then $24::bigint
      else greatest(settler_experience, $24::bigint) end,
    scientist_experience = case when $25::bigint < 0 then $25::bigint
      else greatest(scientist_experience, $25::bigint) end,
    explorer_experience = case when $26::bigint < 0 then $26::bigint
      else greatest(explorer_experience, $26::bigint) end,
    active_action_set = $27::int,
    return_world_id = case when $28 then $29::int end,
    return_world_zone_id = case when $28 then $30::int end,
    return_position_x = case when $28 then $31::real end,
    return_position_y = case when $28 then $32::real end,
    return_position_z = case when $28 then $33::real end,
    return_rotation_yaw = case when $28 then $34::real end,
    return_rotation_pitch = case when $28 then $35::real end,
    return_rotation_roll = case when $28 then $36::real end,
    copy_instance = case when $37 then $38::bigint end,
    last_saved_at = 'epoch'::timestamptz + ($22::bigint::text || ' milliseconds')::interval
  where character_id = $1 and account_id = $2 and session_epoch = $3
    and save_sequence < $12
  returning character_id
),
incoming as (
  select *
  from jsonb_to_recordset($17::jsonb) as quest(
    quest_id integer,
    state smallint,
    completed_at bigint,
    placeholder_objective_id integer,
    tracked boolean,
    done_mask smallint,
    progress bigint[],
    quest_ms_left integer,
    objective_ms_left integer[],
    kill_mask smallint[],
    used_objective smallint[],
    used_spawn integer[]
  )
),
gone as (
  delete from character_quest as held
  using saved
  where held.character_id = saved.character_id
    and not exists (
      select 1 from incoming where incoming.quest_id = held.quest_id
    )
),
put as (
  insert into character_quest (
    character_id,
    quest_id,
    state,
    completed_at,
    placeholder_objective_id,
    tracked,
    done_mask,
    progress,
    quest_ms_left,
    objective_ms_left,
    kill_mask,
    used_objective,
    used_spawn
  )
  select
    saved.character_id,
    incoming.quest_id,
    incoming.state,
    to_timestamp(incoming.completed_at),
    incoming.placeholder_objective_id,
    incoming.tracked,
    incoming.done_mask,
    incoming.progress,
    incoming.quest_ms_left,
    incoming.objective_ms_left,
    incoming.kill_mask,
    incoming.used_objective,
    incoming.used_spawn
  from saved
  cross join incoming
  left join character_quest as held
    on held.character_id = saved.character_id
    and held.quest_id = incoming.quest_id
  where held.character_id is null
    or (
      held.state,
      held.completed_at,
      held.placeholder_objective_id,
      held.tracked,
      held.done_mask,
      held.progress,
      held.quest_ms_left,
      held.objective_ms_left,
      held.kill_mask,
      held.used_objective,
      held.used_spawn
    ) is distinct from (
      incoming.state,
      to_timestamp(incoming.completed_at),
      incoming.placeholder_objective_id,
      incoming.tracked,
      incoming.done_mask,
      incoming.progress,
      incoming.quest_ms_left,
      incoming.objective_ms_left,
      incoming.kill_mask,
      incoming.used_objective,
      incoming.used_spawn
    )
  on conflict (character_id, quest_id) do update
  set
    state = excluded.state,
    completed_at = excluded.completed_at,
    placeholder_objective_id = excluded.placeholder_objective_id,
    tracked = excluded.tracked,
    done_mask = excluded.done_mask,
    progress = excluded.progress,
    quest_ms_left = excluded.quest_ms_left,
    objective_ms_left = excluded.objective_ms_left,
    kill_mask = excluded.kill_mask,
    used_objective = excluded.used_objective,
    used_spawn = excluded.used_spawn
),
incoming_slots as (
  select *
  from jsonb_to_recordset($18::jsonb) as slot_row(
    action_set smallint,
    slot smallint,
    spell4_base_id integer
  )
),
put_slots as (
  insert into character_action_slot (
    character_id,
    action_set,
    slot,
    spell4_base_id
  )
  select
    saved.character_id,
    incoming_slots.action_set,
    incoming_slots.slot,
    incoming_slots.spell4_base_id
  from saved
  cross join incoming_slots
  left join character_action_slot as held
    on held.character_id = saved.character_id
    and held.action_set = incoming_slots.action_set
    and held.slot = incoming_slots.slot
  where held.character_id is null
    or held.spell4_base_id is distinct from incoming_slots.spell4_base_id
  on conflict (character_id, action_set, slot) do update
  set spell4_base_id = excluded.spell4_base_id
),
incoming_tiers as (
  select *
  from jsonb_to_recordset($19::jsonb) as tier_row(
    action_set smallint,
    spell4_base_id integer,
    tier smallint
  )
),
gone_tiers as (
  delete from character_ability_tier as held
  using saved
  where held.character_id = saved.character_id
    and not exists (
      select 1
      from incoming_tiers
      where incoming_tiers.action_set = held.action_set
        and incoming_tiers.spell4_base_id = held.spell4_base_id
    )
),
put_tiers as (
  insert into character_ability_tier (
    character_id,
    action_set,
    spell4_base_id,
    tier
  )
  select
    saved.character_id,
    incoming_tiers.action_set,
    incoming_tiers.spell4_base_id,
    incoming_tiers.tier
  from saved
  cross join incoming_tiers
  left join character_ability_tier as held
    on held.character_id = saved.character_id
    and held.action_set = incoming_tiers.action_set
    and held.spell4_base_id = incoming_tiers.spell4_base_id
  where held.character_id is null
    or held.tier is distinct from incoming_tiers.tier
  on conflict (character_id, action_set, spell4_base_id) do update
  set tier = excluded.tier
),
incoming_amps as (
  select *
  from jsonb_to_recordset($20::jsonb) as amp_row(
    action_set smallint,
    eldan_augmentation_id integer
  )
),
gone_amps as (
  delete from character_action_amp as held
  using saved
  where held.character_id = saved.character_id
    and not exists (
      select 1
      from incoming_amps
      where incoming_amps.action_set = held.action_set
        and incoming_amps.eldan_augmentation_id = held.eldan_augmentation_id
    )
),
put_amps as (
  insert into character_action_amp (
    character_id,
    action_set,
    eldan_augmentation_id
  )
  select
    saved.character_id,
    incoming_amps.action_set,
    incoming_amps.eldan_augmentation_id
  from saved
  cross join incoming_amps
  on conflict (character_id, action_set, eldan_augmentation_id) do nothing
),
incoming_wear as (
  select *
  from jsonb_to_recordset($39::jsonb) as wear_row(
    item_guid bigint,
    durability_lost smallint
  )
),
put_wear as (
  update character_item as held
  set durability_lost = incoming_wear.durability_lost
  from saved
  cross join incoming_wear
  where held.character_id = saved.character_id
    and held.item_guid = incoming_wear.item_guid
    and held.location in (0, 1)
    and held.durability_lost is distinct from incoming_wear.durability_lost
)
select character_id from saved;
