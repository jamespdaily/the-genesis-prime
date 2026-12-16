-- Deletes every retail-record row of the loot bags' contents, so the rows the import writes
-- next are the whole record. A row of another source is never deleted.
delete from loot_bag_content
where source = 'retail_record';
