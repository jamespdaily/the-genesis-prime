-- The flight path nodes a character has unlocked, one row for each node. A character that
-- unlocked none has no row. A node that opens by the character's level or by its own flag is
-- not stored: the row is for a node the character unlocked by visiting its flight master.
--
-- The check names the one limit the table keeps: a node's id fits the 14 bits the client reads
-- (1 to 16383). Whether a node exists is not decided here.
create table "character".character_taxi_node (
  character_id bigint not null,
  taxi_node_id integer not null,
  constraint character_taxi_node_pkey primary key (character_id, taxi_node_id),
  constraint character_taxi_node_character_exists
    foreign key (character_id) references "character"."character" (character_id) on delete cascade,
  constraint character_taxi_node_id_fits_14_bits
    check (taxi_node_id between 1 and 16383)
);
comment on table "character".character_taxi_node is 'The flight path nodes a character has unlocked by visiting their flight masters, one row for each node.';
comment on column "character".character_taxi_node.taxi_node_id is 'The node, as the client''s flight path table numbers it, from 1 to 16383; whether a node exists is not decided here.';
