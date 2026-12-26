-- The plug a residence's plot holds: one row for each plot with a house, its HousingPlugItem
-- id. A plot with no row holds what an empty plot holds, on the house plot (index 0) the
-- Construction Yard. A plug's facing, parts and build state are not stored: the server takes
-- them from the client's tables.
create table "character".residence_plug (
  residence_id bigint not null,
  plot_index integer not null,
  housing_plug_item_id integer not null,
  constraint residence_plug_pkey primary key (residence_id, plot_index),
  constraint residence_plug_residence_exists foreign key (residence_id)
    references "character".residence (residence_id) on delete cascade,
  constraint residence_plug_plot_index_in_range check (plot_index between 0 and 6),
  constraint residence_plug_item_positive check (housing_plug_item_id > 0)
);

comment on table "character".residence_plug is
  'The plug each plot of a residence holds, a HousingPlugItem id; a plot with no row holds none, the house plot the Construction Yard.';
comment on column "character".residence_plug.residence_id is 'The residence whose plot it is; the plug goes with it.';
comment on column "character".residence_plug.plot_index is 'The plot, by the client''s plot index: 0 is the house plot.';
comment on column "character".residence_plug.housing_plug_item_id is 'The HousingPlugItem row of the plug; 1 or more.';
