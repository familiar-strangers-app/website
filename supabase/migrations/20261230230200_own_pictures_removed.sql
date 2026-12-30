-- Review-fixes 69: a profile picture that is removed or replaced is really gone.
-- Storage takes a file away only for someone who may both remove it and see its row in storage.objects. This is the
-- "see" half, for signed-in people, in the bucket `media`:
--   a member sees the files in their own folder, u/<their id>/
--   an admin whose kind has `photos`, with the code, sees anyone's u/ folder
--   nobody sees anything in b/, e/ or s/ (business, event and series pictures)
-- Who that is comes from the same two functions the rule on removing asks (private.can_write_media and
-- private.may_remove_photos), so there is nothing to keep in step. The one thing added is the folder: a list
-- of b/, e/ or s/ names the business, event or series each file belongs to, private events too, and one file there can be
-- used by more than one row. This is for profile pictures only.
-- Nobody signed out sees any. A picture's public address opens as before: the bucket is public and asks no rule.
-- Safe to run twice.
drop policy if exists "members see their own pictures" on storage.objects;
create policy "members see their own pictures" on storage.objects for select to authenticated
  using (bucket_id = 'media'::text and (storage.foldername(name))[1] = 'u'::text
    and (private.can_write_media(name) or (select private.may_remove_photos())));
