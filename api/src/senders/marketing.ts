import { sql } from 'drizzle-orm';
import { ApiError } from '../core/errors.js';
import type { Actor, DbExecutor } from '../core/types.js';

/** One sender per request. Check every marketing item before rendering, including a missing
 * topic. Consent, suppression and the dispatch recheck stay with the ordinary topic path. */
export async function senderMarketingAddress(db: DbExecutor, a: Pick<Actor, 'workspaceId' | 'senderId'>,
  mails: readonly { kind: string; topicId?: string }[], batch = false) {
  if (!mails.some(m => m.kind === 'marketing')) return null;
  const named = [...new Set(mails.flatMap(m => m.kind === 'marketing' && m.topicId ? [m.topicId] : []))];
  if (!a.senderId && !named.length) return null;
  const { rows } = await db.execute<{ sender_id: string; topic_id: string; postal_address: string }>(sql`
    SELECT sender_id, topic_id, postal_address FROM sender_marketing
    WHERE workspace_id = ${a.workspaceId} AND (sender_id = ${a.senderId ?? null} OR topic_id = ANY(${sql.param(named)}::text[]))`);
  if (!rows.length) return null;
  const own = rows.find(r => r.sender_id === a.senderId);
  const bound = new Set(rows.map(r => r.topic_id));
  const wrong = mails.findIndex(m => m.kind === 'marketing' && (own ? m.topicId !== own.topic_id : !!m.topicId && bound.has(m.topicId)));
  if (wrong >= 0) throw new ApiError(422, 'SENDER_TOPIC_MISMATCH', 'Use the marketing topic assigned to this sender.', batch ? `emails.${wrong}.topicId` : 'topicId');
  return own?.postal_address ?? null;
}
