-- Existing subscriptions and direct routes keep their original delivery identity.
ALTER TABLE mailbox_webhooks ADD COLUMN per_recipient boolean NOT NULL DEFAULT false;
ALTER TABLE mailbox_webhooks ADD CONSTRAINT recipient_webhook_scope CHECK
 (NOT per_recipient OR (type='webhook' AND format='bane' AND event_types='[]' AND mailbox_ids IS NULL AND NOT (include ? 'raw'))) NOT VALID;

-- Include only referenced endpoints, in the same snapshot as the routes and rule destinations.
CREATE OR REPLACE FUNCTION mail_route_input_unfenced(w text,recipients jsonb,force_read boolean DEFAULT false) RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
BEGIN
 IF NOT force_read AND NOT EXISTS(SELECT FROM mail_routing_state WHERE workspace_id=w) THEN RETURN NULL; END IF;
 RETURN (
 WITH addresses AS MATERIALIZED (SELECT a FROM jsonb_array_elements_text(recipients) a UNION SELECT regexp_replace(a,'[+][^@]*@','@') FROM jsonb_array_elements_text(recipients) a),
 hosts AS MATERIALIZED (SELECT d.id,coalesce(receiving_host,name) AS host,d.catch_all,p.plan FROM mailbox_domains d LEFT JOIN mail_routing_plans p ON p.workspace_id=w AND p.scope=d.id
 WHERE d.workspace_id=w AND coalesce(receiving_host,name) IN (SELECT split_part(a,'@',2) FROM addresses) AND (d.status='active' OR (d.receiving_host IS NULL AND d.status IN ('waiting_for_mx','provisioning')))),
 exact AS MATERIALIZED (SELECT r.* FROM addresses JOIN mail_routes r ON r.workspace_id=w AND r.match=a JOIN hosts h ON h.id=r.domain_id WHERE enabled),
 owners AS MATERIALIZED (SELECT a.address,b.id,a.kind FROM addresses JOIN mailbox_addresses a ON a.workspace_id=w AND a.address=addresses.a JOIN mailboxes b ON b.workspace_id=w AND b.id=a.mailbox_id JOIN hosts h ON h.id=b.domain_id WHERE b.delete_after IS NULL OR b.delete_after>statement_timestamp()),
 programs AS MATERIALIZED (SELECT programs FROM mail_ritual_configs WHERE workspace_id=w),
 refs(id) AS MATERIALIZED (SELECT value FROM programs,jsonb_each_text(programs.programs->'refs') UNION SELECT id FROM owners UNION SELECT jsonb_array_elements_text(destinations) FROM exact WHERE jsonb_typeof(destinations)='array' UNION SELECT jsonb_array_elements_text(item->'to') FROM hosts,jsonb_array_elements(plan) item WHERE jsonb_typeof(item->'to')='array')
 SELECT jsonb_build_object('programs',(SELECT programs FROM programs),'version',coalesce(s.version,0),'legacy',coalesce(s.legacy_base,true),'hosts',(SELECT jsonb_object_agg(host,jsonb_build_object('default',catch_all,'patterns',coalesce(plan,'[]'))) FROM hosts),
 'exact',(SELECT jsonb_object_agg(match,jsonb_build_object('id',id,'match',match,'to',destinations,'subaddresses',subaddresses)) FROM exact),
 'owners',(SELECT jsonb_object_agg(address,jsonb_build_object('id',id,'public',kind='public')) FROM owners),
 'boxes',(SELECT jsonb_object_agg(b.id,jsonb_build_object('kept',b.retention_mode='forever','dmarc',b.require_dmarc,'created',b.created_at,'expires',b.expires_at,'deleteAfter',b.delete_after)) FROM refs JOIN mailboxes b ON b.workspace_id=w AND b.id=refs.id),
 'recipientHooks',(SELECT jsonb_agg(h.id) FROM refs JOIN mailbox_webhooks h ON h.workspace_id=w AND h.id=refs.id WHERE h.per_recipient),
 'hooks',(SELECT jsonb_object_agg(h.id,h.junk) FROM refs JOIN mailbox_webhooks h ON h.workspace_id=w AND h.id=refs.id)) FROM (SELECT 1) one LEFT JOIN mail_routing_state s ON s.workspace_id=w);
END $$;

-- The storage-time recheck of a recipient's destinations keeps a paused webhook too.
