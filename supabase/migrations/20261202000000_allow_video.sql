-- Phase 5: allow VIDEO files in the chat-images bucket (video messages and video status).
-- Run once in Supabase > SQL Editor. Without this, Supabase refuses every video upload.
update storage.buckets
   set file_size_limit = 52428800,  -- 50 MB (the maximum of the free plan)
       allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp', 'audio/mp4', 'audio/aac', 'audio/mpeg',
                                  'video/mp4', 'video/quicktime', 'video/3gpp', 'video/webm']
 where id = 'chat-images';
