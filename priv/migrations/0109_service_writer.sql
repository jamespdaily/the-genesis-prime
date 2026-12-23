-- One writer epoch for each service that fences its late writes, in place of the guilds'
-- own table (genesis_prime/platform/store/service_writer).
create table "character".service_writer (
  service text not null,
  epoch bigint not null,
  constraint service_writer_pkey primary key (service)
);

insert into "character".service_writer (service, epoch)
select 'guilds', epoch from "character".guild_writer;

drop table "character".guild_writer;

comment on table "character".service_writer is
  'For each service that fences its late writes, the epoch its next write must name.';
comment on column "character".service_writer.service is 'The service.';
comment on column "character".service_writer.epoch is
  'How many times the service has settled.';
