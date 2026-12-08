-- The residence a character holds, one row at most for each character. The client takes a
-- character as the owner of a residence when the 64-bit residence id it keeps is not 0
-- (HousingLib.IsResidenceOwner, 0x140731aa0), so the database makes an id from 1 up and never 0.
--
-- `housing_property_info_id` is the HousingPropertyInfo row the residence stands on. The client's
-- tables have one Skyplot property (row 35, on map 1, in world 1229); the check refuses an id
-- below 1, which no row of that table has.
create table residence (
  residence_id bigint generated always as identity,
  character_id bigint not null,
  housing_property_info_id integer not null,
  constraint residence_pkey primary key (residence_id),
  constraint residence_one_per_character unique (character_id),
  constraint residence_character_exists
    foreign key (character_id) references character (character_id) on delete cascade,
  constraint residence_property_id_is_positive check (housing_property_info_id > 0)
);
comment on table residence is 'The residence a character holds, one row at most for each character.';
comment on column residence.residence_id is 'The residence''s id, from 1 up and never made twice; the client takes a character with an id that is not 0 as an owner.';
comment on column residence.character_id is 'The character that holds the residence; the residence goes with it when the character is deleted.';
comment on column residence.housing_property_info_id is 'The HousingPropertyInfo row the residence stands on; 1 or more.';
