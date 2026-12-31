/** Database rule tests. Needs TEST_DATABASE_URL: an EMPTY, migrated, throw-away database. */
import 'dotenv/config';
import assert from 'node:assert/strict';
import { createHash, randomUUID } from 'node:crypto';
import { after, before, test } from 'node:test';
import pg from 'pg';

const url = process.env.TEST_DATABASE_URL;
if (!url) throw new Error('Set TEST_DATABASE_URL');
if (!new URL(url).pathname.includes('test')) throw new Error('The test database name must contain "test"');

const pool = new pg.Pool({ connectionString: url });
const q = async (sql: string, values: unknown[] = []) => (await pool.query(sql, values)).rows;
const one = async (sql: string, values: unknown[] = []) => (await q(sql, values))[0];
const hash = () => createHash('sha256').update(randomUUID()).digest('hex');

type Expected = { code?: string; constraint?: string; message?: RegExp };
const RULE = '23514';
/** Run statements in a rolled-back transaction; they must fail for exactly the expected reason. */
async function blocked(expected: Expected, ...statements: [string, unknown[]?][]) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await assert.rejects(async () => {
      for (const [sql, values] of statements) await client.query(sql, values);
      await client.query('SET CONSTRAINTS ALL IMMEDIATE');
    }, (error: any) => {
      assert.equal(error.code, expected.code ?? RULE, error.message);
      if (expected.constraint) assert.equal(error.constraint, expected.constraint, error.message);
      if (expected.message) assert.match(error.message, expected.message);
      return true;
    });
  } finally {
    await client.query('ROLLBACK');
    client.release();
  }
}
async function tx(work: (run: (sql: string, values?: unknown[]) => Promise<any>) => Promise<void>) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await work(async (sql, values) => (await client.query(sql, values)).rows);
    await client.query('COMMIT');
  } catch (error) {
    await client.query('ROLLBACK');
    throw error;
  } finally {
    client.release();
  }
}

let category: string, admin: string, admin2: string, superRole: string;

async function user(type: 'user' | 'admin' = 'user') {
  return (await one(`INSERT INTO users (email,password_hash,display_name,account_type) VALUES ($1,'h','T',$2) RETURNING id`, [`${randomUUID()}@t.et`, type])).id as string;
}
async function trial(owner: string, allowance: number | null = 5, expires: string | null = null) {
  return (await one(`INSERT INTO subscriptions (user_id,kind,status,listing_allowance,expires_at) VALUES ($1,'trial','active',$2,$3) RETURNING id`, [owner, allowance, expires])).id as string;
}
async function draft(owner: string, title = 'Item') {
  return (await one(`INSERT INTO listings (owner_id,category_id,title,description,condition) VALUES ($1,$2,$3,'d','good') RETURNING id`, [owner, category, title])).id as string;
}
async function photo(listing: string, view: string, verdict: 'pass' | 'review' | 'fail' | 'queued' | 'crashed' = 'pass') {
  const { id } = await one(`INSERT INTO listing_images (listing_id,storage_key,mime_type,size_bytes,sha256,view) VALUES ($1,$2,'image/png',1,$3,$4) RETURNING id`, [listing, randomUUID(), hash(), view]);
  const done = verdict !== 'queued' && verdict !== 'crashed';
  await q(`INSERT INTO image_checks (image_id,check_type,provider,status,verdict) VALUES ($1,'prohibited_content','test',$2,$3)`,
    [id, done ? 'succeeded' : verdict === 'crashed' ? 'failed' : 'queued', done ? verdict : null]);
  return id as string;
}
const approve = (id: string) => q(`UPDATE listing_images SET moderation_status='approved' WHERE id=$1`, [id]);
const review = (id: string, decision = 'approved') => q(`INSERT INTO image_reviews (image_id,reviewer_id,decision,reason) VALUES ($1,$2,$3,'test')`, [id, admin, decision]);
const publishSql = `UPDATE listings SET status='available', subscription_id=$2, published_at=now() WHERE id=$1`;
async function photographed(owner: string) {
  const listing = await draft(owner);
  const front = await photo(listing, 'front'), back = await photo(listing, 'back');
  await approve(front); await approve(back);
  return { listing, front, back };
}
async function published(owner: string, sub: string) {
  const item = await photographed(owner);
  await q(publishSql, [item.listing, sub]);
  return item;
}
async function offer() {
  const a = await user(), b = await user();
  const mine = (await published(a, await trial(a))).listing, theirs = (await published(b, await trial(b))).listing;
  const id = randomUUID(), rev = randomUUID();
  await tx(async (run) => {
    await run(`INSERT INTO exchange_offers (id,initiator_id,counterpart_id,target_listing_id) VALUES ($1,$2,$3,$4)`, [id, a, b, theirs]);
    await run(`INSERT INTO offer_revisions (id,offer_id,revision_number,created_by) VALUES ($1,$2,1,$3)`, [rev, id, a]);
    await run(`INSERT INTO offer_items VALUES ($1,$2,$3,'initiator'),($1,$4,$5,'counterpart')`, [rev, mine, a, theirs, b]);
  });
  return { id, rev, a, b, mine, theirs };
}

before(async () => {
  assert.equal(Number((await one('SELECT count(*) FROM users')).count), 0, 'Use a fresh, empty test database');
  category = (await one(`INSERT INTO categories (name) VALUES ('Books') RETURNING id`)).id;
  superRole = (await one(`SELECT id FROM admin_roles WHERE is_system`)).id;
  admin = await user('admin'); admin2 = await user('admin');
  await q(`INSERT INTO admin_role_assignments (user_id,role_id) VALUES ($1,$2)`, [admin, superRole]);
});
after(() => pool.end());

test('last Super Admin: suspension, deletion and role removal are blocked', async () => {
  const message = /last Super Admin/;
  await blocked({ message }, [`UPDATE users SET status='suspended' WHERE id=$1`, [admin]]);
  await blocked({ message }, [`UPDATE users SET status='deleted' WHERE id=$1`, [admin]]);
  await blocked({ message }, [`DELETE FROM admin_role_assignments WHERE user_id=$1`, [admin]]);
  await blocked({ message: /system role/ }, [`DELETE FROM admin_roles WHERE is_system`]);
});

test('two concurrent suspensions cannot remove both Super Admins', async () => {
  await q(`INSERT INTO admin_role_assignments (user_id,role_id) VALUES ($1,$2)`, [admin2, superRole]);
  const first = await pool.connect(), second = await pool.connect();
  try {
    await first.query('BEGIN'); await second.query('BEGIN');
    await first.query(`UPDATE users SET status='suspended' WHERE id=$1`, [admin]);
    const waiting = second.query(`UPDATE users SET status='suspended' WHERE id=$1`, [admin2]);
    const result = assert.rejects(waiting, /last Super Admin/);
    await new Promise((r) => setTimeout(r, 200));
    await first.query('COMMIT');
    await result;
  } finally {
    await second.query('ROLLBACK'); first.release(); second.release();
  }
  await q(`UPDATE users SET status='active' WHERE id=$1`, [admin]); // other admins can still be managed
  await q(`DELETE FROM admin_role_assignments WHERE user_id=$1`, [admin2]);
});

test('admin roles: no self-assignment, no roles for users, changes are audited', async () => {
  await blocked({ constraint: 'assignments_not_self' }, [`INSERT INTO admin_role_assignments (user_id,role_id,assigned_by) VALUES ($1,$2,$1)`, [admin2, superRole]]);
  await blocked({ code: '23503', constraint: 'assignments_admin_user_fk' }, [`INSERT INTO admin_role_assignments (user_id,role_id) VALUES ($1,$2)`, [await user(), superRole]]);
  const logs = await q(`SELECT action FROM audit_logs WHERE target_id=$1 ORDER BY created_at`, [admin2]);
  assert.deepEqual(logs.map((l) => l.action), ['admin_role_assignments.insert', 'admin_role_assignments.delete']);
});

test('photos: unfinished checks block approval, even for an admin', async () => {
  const id = await photo(await draft(await user()), 'front', 'queued');
  await review(id);
  await blocked({ message: /not finished/ }, [`UPDATE listing_images SET moderation_status='approved' WHERE id=$1`, [id]]);
});

test('photos: failed checks never auto-approve; an admin can override', async () => {
  const listing = await draft(await user());
  for (const verdict of ['fail', 'review', 'crashed'] as const) {
    const id = await photo(listing, 'other', verdict);
    await blocked({ message: /not passed/ }, [`UPDATE listing_images SET moderation_status='approved' WHERE id=$1`, [id]]);
    await review(id);
    await approve(id);
  }
});

test('photos: files cannot be swapped and reviewers need permission', async () => {
  const id = await photo(await draft(await user()), 'front');
  await blocked({ message: /swapped/ }, [`UPDATE listing_images SET storage_key='x' WHERE id=$1`, [id]]);
  await blocked({ message: /images\.review/ }, [`INSERT INTO image_reviews (image_id,reviewer_id,decision,reason) VALUES ($1,$2,'approved','r')`, [id, admin2]]);
});

test('publishing needs approved front and back photos', async () => {
  const owner = await user(), sub = await trial(owner), listing = await draft(owner);
  const message = /front photo/;
  await blocked({ message }, [publishSql, [listing, sub]]);
  await approve(await photo(listing, 'front'));
  await blocked({ message }, [publishSql, [listing, sub]]);
  await approve(await photo(listing, 'back'));
  await q(publishSql, [listing, sub]);
  assert.equal((await one(`SELECT listings_used FROM subscriptions WHERE id=$1`, [sub])).listings_used, 1);
  await blocked({ message: /keep its front and back/ }, [`UPDATE listing_images SET removed_at=now() WHERE listing_id=$1 AND view='back'`, [listing]]);
});

test('publishing needs a valid subscription of the owner', async () => {
  const owner = await user(), { listing } = await photographed(owner);
  const expired = await trial(owner, 5, '2000-01-01');
  await blocked({ message: /no active subscription/ }, [publishSql, [listing, expired]]);
  const other = await user();
  await blocked({ message: /no active subscription/ }, [publishSql, [listing, await trial(other)]]);
});

test('unlimited allowance publishes', async () => {
  const owner = await user();
  await published(owner, await trial(owner, null));
});

test('concurrent publishing cannot exceed the allowance', async () => {
  const owner = await user(), sub = await trial(owner, 1);
  const a = await photographed(owner), b = await photographed(owner);
  const results = await Promise.allSettled([q(publishSql, [a.listing, sub]), q(publishSql, [b.listing, sub])]);
  assert.equal(results.filter((r) => r.status === 'fulfilled').length, 1);
  const failed = results.find((r) => r.status === 'rejected') as PromiseRejectedResult;
  assert.match(failed.reason.message, /no active subscription with listings left/);
  assert.equal((await one(`SELECT listings_used FROM subscriptions WHERE id=$1`, [sub])).listings_used, 1);
});

test('payments must match the price at purchase; activation needs success', async () => {
  const owner = await user();
  const plan = (await one(`INSERT INTO listing_plans (name,price,duration_days,listing_allowance) VALUES ('P',500,30,10) RETURNING id`)).id;
  const sub = (await one(`INSERT INTO subscriptions (user_id,plan_id,kind,status) VALUES ($1,$2,'paid','pending_payment') RETURNING id`, [owner, plan])).id;
  const pay = `INSERT INTO payment_transactions (subscription_id,provider_reference,amount,currency) VALUES ($1,$2,$3,$4)`;
  const activate = `UPDATE subscriptions SET status='active' WHERE id=$1`;
  await q(`UPDATE listing_plans SET price=900 WHERE id=$1`, [plan]);
  await blocked({ message: /must match/ }, [pay, [sub, 'a', 900, 'ETB']]);
  await blocked({ message: /must match/ }, [pay, [sub, 'b', 500, 'USD']]);
  await blocked({ message: /verified payment/ }, [activate, [sub]]);
  await q(pay, [sub, 'ok', 500, 'ETB']);
  await blocked({ message: /verified payment/ }, [activate, [sub]]);
  await q(`UPDATE payment_transactions SET status='succeeded', verified_at=now() WHERE provider_reference='ok'`);
  await q(activate, [sub]);
  await blocked({ message: /final/ }, [`UPDATE payment_transactions SET status='failed' WHERE provider_reference='ok'`]);
  await blocked({ message: /purchase terms/ }, [`UPDATE subscriptions SET listing_allowance=999 WHERE id=$1`, [sub]]);
});

test('listings: blank text, inactive category, illegal status change', async () => {
  const owner = await user(), listing = await draft(owner);
  await blocked({ constraint: 'listings_text' }, [`UPDATE listings SET title='   ' WHERE id=$1`, [listing]]);
  await blocked({ message: /inactive/ }, [`UPDATE categories SET is_active=false`], [`INSERT INTO listings (owner_id,category_id,title,description,condition) VALUES ($1,$2,'t','d','good')`, [owner, category]]);
  await blocked({ message: /cannot go from/ }, [`UPDATE listings SET status='exchanged', published_at=now(), subscription_id=$2 WHERE id=$1`, [listing, await trial(owner)]]);
});

test('offer: creator cannot counter', async () => {
  const o = await offer();
  await blocked({ message: /current recipient/ }, [`UPDATE offer_revisions SET status='superseded' WHERE offer_id=$1`, [o.id]],
    [`INSERT INTO offer_revisions (offer_id,revision_number,created_by) VALUES ($1,2,$2)`, [o.id, o.a]]);
});

test("offer: a counter cannot change the other side (all listings available)", async () => {
  const o = await offer(), rev = randomUUID();
  const extra = (await published(o.a, (await one(`SELECT id FROM subscriptions WHERE user_id=$1`, [o.a])).id)).listing;
  await blocked({ message: /other participant/ }, [`UPDATE offer_revisions SET status='superseded' WHERE offer_id=$1`, [o.id]],
    [`INSERT INTO offer_revisions (id,offer_id,revision_number,created_by) VALUES ($1,$2,2,$3)`, [rev, o.id, o.b]],
    [`INSERT INTO offer_items VALUES ($1,$2,$3,'initiator'),($1,$4,$5,'counterpart')`, [rev, extra, o.a, o.theirs, o.b]],
    [`UPDATE exchange_offers SET latest_revision_number=2 WHERE id=$1`, [o.id]]);
});

test('offer: immutable items, one active offer, expiry, history values', async () => {
  const o = await offer();
  await blocked({ message: /cannot be changed or deleted/ }, [`DELETE FROM offer_items WHERE revision_id=$1`, [o.rev]]);
  await blocked({ code: '23505', constraint: 'offers_one_active_uq' }, [`INSERT INTO exchange_offers (initiator_id,counterpart_id,target_listing_id) VALUES ($1,$2,$3)`, [o.a, o.b, o.theirs]]);
  await blocked({ message: /expired/ }, [`UPDATE exchange_offers SET expires_at=now() - interval '1 day' WHERE id=$1`, [o.id]], [`UPDATE exchange_offers SET status='accepted' WHERE id=$1`, [o.id]]);
  await blocked({ constraint: 'offer_history_superseded' }, [`INSERT INTO offer_status_history (offer_id,new_status) VALUES ($1,'superseded')`, [o.id]]);
});

test('exchange: fixed source, no double commitment, closed offers stay closed', async () => {
  const o = await offer(), exchange = randomUUID();
  const create = `INSERT INTO exchanges (id,offer_id,accepted_revision_id) VALUES ($1,$2,$3)`;
  await blocked({ message: /accepted offer/ }, [create, [exchange, o.id, o.rev]]);
  await tx(async (run) => {
    await run(`UPDATE offer_revisions SET status='accepted' WHERE id=$1`, [o.rev]);
    await run(`UPDATE exchange_offers SET status='accepted' WHERE id=$1`, [o.id]);
    await run(create, [exchange, o.id, o.rev]);
    await run(`INSERT INTO exchange_commitments VALUES ($1,$2)`, [exchange, o.mine]);
  });
  assert.ok((await one(`SELECT closed_at FROM exchange_offers WHERE id=$1`, [o.id])).closed_at);
  await blocked({ message: /cannot be moved/ }, [`UPDATE exchanges SET accepted_revision_id=$2 WHERE id=$1`, [exchange, randomUUID()]]);
  await blocked({ message: /closed offers/ }, [`UPDATE exchange_offers SET status='awaiting_response' WHERE id=$1`, [o.id]]);
  const p = await offer();
  await blocked({ code: '23505', constraint: 'commitments_active_listing_uq' },
    [`UPDATE offer_revisions SET status='accepted' WHERE id=$1`, [p.rev]], [`UPDATE exchange_offers SET status='accepted' WHERE id=$1`, [p.id]],
    [create, [randomUUID(), p.id, p.rev]], [`INSERT INTO exchange_commitments SELECT id,$1 FROM exchanges WHERE offer_id=$2`, [o.mine, p.id]]);
});

test('reports: exactly one target, consistent resolution, permitted resolver', async () => {
  const reporter = await user(), listing = await draft(reporter);
  const sql = `INSERT INTO user_reports (reporter_id,listing_id,reported_user_id,category,description,status,resolved_by,resolved_at) VALUES ($1,$2,$3,'c','d',$4,$5,$6)`;
  await blocked({ constraint: 'reports_target' }, [sql, [reporter, listing, admin, 'open', null, null]]);
  await blocked({ constraint: 'reports_target' }, [sql, [reporter, null, null, 'open', null, null]]);
  await blocked({ constraint: 'reports_resolution' }, [sql, [reporter, listing, null, 'resolved', null, null]]);
  await blocked({ message: /reports\.resolve/ }, [sql, [reporter, listing, null, 'resolved', reporter, new Date()]]);
  await q(sql, [reporter, listing, null, 'resolved', admin, new Date()]);
});

test('audit log is append-only and updated_at follows direct SQL', async () => {
  await blocked({ message: /cannot be changed or deleted/ }, [`DELETE FROM audit_logs`]);
  const id = await user();
  const before = (await one(`SELECT updated_at FROM users WHERE id=$1`, [id])).updated_at;
  await new Promise((r) => setTimeout(r, 20));
  await q(`UPDATE users SET bio='x' WHERE id=$1`, [id]);
  assert.ok((await one(`SELECT updated_at FROM users WHERE id=$1`, [id])).updated_at > before);
});
