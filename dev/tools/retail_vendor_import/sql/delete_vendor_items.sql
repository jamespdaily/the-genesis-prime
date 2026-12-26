-- Deletes every retail-record item of the vendors, so the rows the import writes next are the
-- whole record. An item of another source is never deleted.
delete from vendor_item
where source = 'retail_record';
