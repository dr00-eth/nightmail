import { sql } from 'drizzle-orm';
import { mailAttachments, mailMessages as messages } from '../../db/mailbox.js';

export type AttachmentMetadata = Pick<typeof mailAttachments.$inferSelect, 'id' | 'filename' | 'contentType' | 'sizeBytes' | 'disposition' | 'contentId'>;
// Read only the selected, visible message's attachments, in its snapshot and existing ID order.
export const attachmentRows = (storage = sql``) => sql`coalesce((SELECT jsonb_agg(jsonb_build_object(
    'id', ${mailAttachments.id}, 'filename', ${mailAttachments.filename}, 'contentType', ${mailAttachments.contentType},
    'sizeBytes', ${mailAttachments.sizeBytes}, 'disposition', ${mailAttachments.disposition}, 'contentId', ${mailAttachments.contentId}${storage}
  ) ORDER BY ${mailAttachments.id}) FROM ${mailAttachments} WHERE ${mailAttachments.workspaceId}=${messages.workspaceId} AND ${mailAttachments.messageId}=${messages.id}), '[]'::jsonb)`;
export const attachmentView = (f: AttachmentMetadata) => ({id:f.id,filename:f.filename,contentType:f.contentType,size:f.sizeBytes,disposition:f.disposition,contentId:f.contentId});
