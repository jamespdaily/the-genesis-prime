-- Content table `zone_exit`: the objects at the end of a start zone that ask the player yes
-- or no to depart, and where the yes takes it, loaded once at start
-- (genesis_prime/root/content/zone_exit) and never queried during play. A row is the exit's
-- Creature2, the WorldLocation2 row it lands at and the QuestObjective its yes counts, or
-- none. The load checks each row against the client's tables
-- (genesis_prime/shared/player/zone_exit).
--
-- The client's rows name the question and no place the yes leads to. The landings of
-- Northern Wilds (27196) and Everstar Grove (32269) are the receiver circles of quests 3963
-- and 6844 (`client`). Those of Crimson Isle (39962) and Levian Bay (46980) are guesses of
-- the server: the places of the client's "Teleport to Deradune from Skymap" (Spell4 39106)
-- and "Teleport to Ellevar from Skymap" (Spell4 39105).

create table content.zone_exit (
  creature_id integer not null,
  world_location2_id integer not null,
  objective_id integer,
  source text not null,
  constraint zone_exit_pkey primary key (creature_id),
  constraint zone_exit_ids_are_positive
    check (creature_id > 0 and world_location2_id > 0 and objective_id > 0),
  constraint zone_exit_source_is_a_content_source
    foreign key (source) references content.content_source (name)
);

insert into content.zone_exit (creature_id, world_location2_id, objective_id, source)
values
  (27196, 12354, 5201, 'client'),
  (32269, 23560, null, 'client'),
  (39962, 20092, 8366, 'server_choice'),
  (46980, 24957, 8999, 'server_choice');

-- The steps of the departure quests that are scripted objectives (type 5) no creature links,
-- which with no row are done when the quest is accepted. 5201 (quest 3963, "Activate the
-- $(creature=27196)") and 8366 (quest 5594, "Launch the Transport Ship") are the use of
-- the exit itself. 8249 (quest 5594, "Sabotage the $(creature=31856) and Kill
-- $(creature=31792)") is the kill of Creature2 31792, which opens the exit's gate; the
-- sabotage is not asked.

insert into content.click_objective (objective_id, source)
values (5201, 'server_choice'), (8366, 'server_choice');

insert into content.kill_objective (objective_id, source)
values (8249, 'server_choice');
