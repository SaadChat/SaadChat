-- Phase 6: documents of ANY type (PDF, ZIP, Word ...). Run once in Supabase > SQL Editor.
-- "allowed_mime_types = null" means every type is accepted; the size limit stays 50 MB (free plan maximum).
update storage.buckets
   set file_size_limit = 52428800,
       allowed_mime_types = null
 where id = 'chat-images';
