-- Deletes every vendor the import owns, those of source retail_record or client. A vendor of
-- another source is never deleted; one that still holds an item of another source makes the
-- delete refuse by the items' foreign key.
delete from vendor
where source in ('retail_record', 'client');
