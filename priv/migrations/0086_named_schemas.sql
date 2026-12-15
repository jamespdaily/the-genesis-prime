-- Moves every table out of public into the schema of its group, and sets the database's
-- search_path so no statement names a schema.
--
-- account: the accounts and what an account holds. character: a character and what it holds.
-- content: the game's data, written by the import tools and the migrations and only read by the
-- server. migration: the record of which files ran. A foreign key crosses between groups only
-- from character to account.
--
-- The tables move with their identity sequences, indexes and constraints, rows untouched. The
-- search_path names public first and public holds nothing, so a table made with no schema name
-- lands there and the layout test finds it. A database made from this one with CREATE DATABASE ...
-- TEMPLATE does not take the setting: scripts/data/database_settings.sh reads it for the copy.
--
-- The last statement lets the script's insert of this file's own record find the record's table
-- in its new schema, in the transaction that runs this file.
create schema account;
create schema "character";
create schema content;
create schema migration;

alter table public.account set schema account;
alter table public.account_currency set schema account;
alter table public.account_daily_login set schema account;
alter table public.account_daily_login_held set schema account;
alter table public.account_generic_unlock set schema account;
alter table public."character" set schema "character";
alter table public.character_ability_tier set schema "character";
alter table public.character_achievement set schema "character";
alter table public.character_action_amp set schema "character";
alter table public.character_action_slot set schema "character";
alter table public.character_currency set schema "character";
alter table public.character_friendship set schema "character";
alter table public.character_item set schema "character";
alter table public.character_quest set schema "character";
alter table public.character_reputation set schema "character";
alter table public.character_reward_track set schema "character";
alter table public.character_schematic set schema "character";
alter table public.character_supply_satchel set schema "character";
alter table public.character_title set schema "character";
alter table public.character_tradeskill set schema "character";
alter table public.residence set schema "character";
alter table public.arrival_objective set schema content;
alter table public.class_resource set schema content;
alter table public.class_resource_name set schema content;
alter table public.click_objective set schema content;
alter table public.content_import set schema content;
alter table public.content_source set schema content;
alter table public.creature_auto_attack set schema content;
alter table public.creature_drop set schema content;
alter table public.creature_drop_list set schema content;
alter table public.creature_faction set schema content;
alter table public.creature_kind set schema content;
alter table public.creature_set set schema content;
alter table public.creature_special set schema content;
alter table public.game_number set schema content;
alter table public.game_number_name set schema content;
alter table public.held_objective set schema content;
alter table public.kill_objective set schema content;
alter table public.projector_landing set schema content;
alter table public.retail_drop_import set schema content;
alter table public.retail_giver_import set schema content;
alter table public.retail_record_import set schema content;
alter table public.server_proxy set schema content;
alter table public.spawn set schema content;
alter table public.spawn_route set schema content;
alter table public.spawn_stat set schema content;
alter table public.tool_objective set schema content;
alter table public.tutorial_quest set schema content;
alter table public.vendor set schema content;
alter table public.vendor_item set schema content;
alter table public.zone_welcome set schema content;
alter table public.schema_migration set schema migration;

do $$
begin
  execute format('alter database %I set search_path = public, account, "character", content, migration', current_database());
end
$$;

set local search_path = public, account, "character", content, migration;
