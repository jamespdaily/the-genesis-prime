-- The decor of a residence: one row for each decor the owner holds, in the crate or placed. The
-- decor id is the identity the client holds, made by the database from 2^40 up and never twice:
-- the client's house door reports a residence id as if it were a decor id (opcode.0x4e6.door),
-- and residence ids start at 1, so the two never meet.
--
-- `decor_type` is the client's own number (0 crate, 4 free, 6 landscape, 8 mannequin). The check
-- of the numbers refuses NaN too, since NaN sorts above every number. A crate decor has no
-- place. A decor's parent is a decor of the same residence.
create table "character".residence_decor (
  decor_id bigint generated always as identity (start with 1099511627776),
  residence_id bigint not null,
  housing_decor_info_id integer not null,
  color_shift_id integer not null default 0,
  decor_type smallint not null default 0,
  mannequin_word bigint not null default 0,
  plot_index integer not null default 2147483647,
  scale real not null default 0,
  position_x real not null default 0,
  position_y real not null default 0,
  position_z real not null default 0,
  rotation_x real not null default 0,
  rotation_y real not null default 0,
  rotation_z real not null default 0,
  rotation_w real not null default 1,
  parent_decor_id bigint,
  constraint residence_decor_pkey primary key (decor_id),
  constraint residence_decor_id_once_per_residence unique (residence_id, decor_id),
  constraint residence_decor_residence_exists
    foreign key (residence_id) references "character".residence (residence_id) on delete cascade,
  constraint residence_decor_parent_in_same_residence
    foreign key (residence_id, parent_decor_id)
    references "character".residence_decor (residence_id, decor_id)
    on delete set null (parent_decor_id),
  constraint residence_decor_info_is_positive check (housing_decor_info_id > 0),
  constraint residence_decor_color_fits_14_bits check (color_shift_id between 0 and 16383),
  constraint residence_decor_type_is_known check (decor_type in (0, 4, 6, 8)),
  constraint residence_decor_mannequin_word_fits_32_bits
    check (mannequin_word between 0 and 4294967295),
  constraint residence_decor_is_not_its_own_parent check (parent_decor_id <> decor_id),
  constraint residence_decor_numbers_are_finite check (
    scale between 0 and 100
    and position_x between -1024 and 1024
    and position_y between -300 and 100
    and position_z between -1024 and 1024
    and rotation_x between -1 and 1 and rotation_y between -1 and 1
    and rotation_z between -1 and 1 and rotation_w between -1 and 1),
  constraint residence_decor_in_the_crate_has_no_place check (
    decor_type <> 0
    or (plot_index = 2147483647 and scale = 0 and parent_decor_id is null
        and position_x = 0 and position_y = 0 and position_z = 0))
);
create index residence_decor_parent
  on "character".residence_decor (residence_id, parent_decor_id);
comment on table "character".residence_decor is 'The decor of a residence, one row for each decor in the crate or placed.';
comment on column "character".residence_decor.decor_id is 'The decor''s id, from 2^40 up and never made twice.';
comment on column "character".residence_decor.residence_id is 'The residence that holds the decor; the decor goes with it.';
comment on column "character".residence_decor.housing_decor_info_id is 'The HousingDecorInfo row of the decor; 1 or more.';
comment on column "character".residence_decor.color_shift_id is 'The ColorShift row the decor is coloured with, 0 for none.';
comment on column "character".residence_decor.decor_type is 'The client''s decor type: 0 in the crate, 4 free, 6 landscape, 8 mannequin.';
comment on column "character".residence_decor.mannequin_word is 'The client''s 32-bit mannequin word.';
comment on column "character".residence_decor.plot_index is 'The plot the decor stands on, 2147483647 for none.';
comment on column "character".residence_decor.scale is 'The decor''s scale, 0 in the crate.';
comment on column "character".residence_decor.position_x is 'Where the decor stands, x.';
comment on column "character".residence_decor.position_y is 'Where the decor stands, y.';
comment on column "character".residence_decor.position_z is 'Where the decor stands, z.';
comment on column "character".residence_decor.rotation_x is 'The rotation quaternion, x.';
comment on column "character".residence_decor.rotation_y is 'The rotation quaternion, y.';
comment on column "character".residence_decor.rotation_z is 'The rotation quaternion, z.';
comment on column "character".residence_decor.rotation_w is 'The rotation quaternion, w.';
comment on column "character".residence_decor.parent_decor_id is 'The decor of the same residence this one stands on, if any.';
