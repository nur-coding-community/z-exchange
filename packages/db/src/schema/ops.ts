import { sql } from 'drizzle-orm';
import { check, index, jsonb, pgTable, text, uuid, varchar } from 'drizzle-orm/pg-core';
import { createdAt, id, tstz } from './columns';
import { reportStatus } from './enums';
import { exchanges } from './exchanges';
import { listings } from './listings';
import { exchangeOffers } from './offers';
import { users } from './users';

export const notifications = pgTable('notifications', {
  id: id(),
  recipientId: uuid('recipient_id').notNull().references(() => users.id),
  type: varchar('type', { length: 60 }).notNull(),
  payload: jsonb('payload').notNull().default({}),
  offerId: uuid('offer_id').references(() => exchangeOffers.id),
  exchangeId: uuid('exchange_id').references(() => exchanges.id),
  listingId: uuid('listing_id').references(() => listings.id),
  readAt: tstz('read_at'),
  createdAt: createdAt(),
}, (t) => [
  index('notifications_recipient_idx').on(t.recipientId, t.createdAt),
  index('notifications_unread_idx').on(t.recipientId).where(sql`${t.readAt} IS NULL`),
]);

export const userReports = pgTable('user_reports', {
  id: id(),
  reporterId: uuid('reporter_id').notNull().references(() => users.id),
  listingId: uuid('listing_id').references(() => listings.id),
  reportedUserId: uuid('reported_user_id').references(() => users.id),
  exchangeId: uuid('exchange_id').references(() => exchanges.id),
  category: varchar('category', { length: 60 }).notNull(),
  description: text('description').notNull(),
  status: reportStatus('status').notNull().default('open'),
  resolution: text('resolution'),
  resolvedBy: uuid('resolved_by').references(() => users.id),
  resolvedAt: tstz('resolved_at'),
  createdAt: createdAt(),
}, (t) => [
  check('reports_target', sql`num_nonnulls(${t.listingId}, ${t.reportedUserId}, ${t.exchangeId}) = 1`),
  check('reports_resolution', sql`(${t.status} IN ('resolved', 'dismissed')) = (${t.resolvedBy} IS NOT NULL AND ${t.resolvedAt} IS NOT NULL)`),
  index('reports_status_idx').on(t.status, t.createdAt),
]);

export const auditLogs = pgTable('audit_logs', {
  id: id(),
  actorId: uuid('actor_id').references(() => users.id), // null = system
  action: varchar('action', { length: 80 }).notNull(),
  permissionKey: varchar('permission_key', { length: 60 }), // permission that allowed it
  targetType: varchar('target_type', { length: 40 }).notNull(),
  targetId: uuid('target_id'),
  reason: varchar('reason', { length: 500 }),
  context: jsonb('context'),
  createdAt: createdAt(),
}, (t) => [
  index('audit_actor_idx').on(t.actorId, t.createdAt),
  index('audit_target_idx').on(t.targetType, t.targetId),
]);
