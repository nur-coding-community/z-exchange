import { sql } from 'drizzle-orm';
import { check, foreignKey, index, pgTable, primaryKey, uniqueIndex, uuid, varchar } from 'drizzle-orm/pg-core';
import { createdAt, id, tstz, updatedAt } from './columns';
import { exchangeStatus, meetingStatus } from './enums';
import { listings } from './listings';
import { exchangeOffers, offerRevisions } from './offers';
import { users } from './users';

export const exchanges = pgTable('exchanges', {
  id: id(),
  offerId: uuid('offer_id').notNull().unique().references(() => exchangeOffers.id),
  acceptedRevisionId: uuid('accepted_revision_id').notNull().unique(),
  status: exchangeStatus('status').notNull().default('in_progress'),
  initiatorConfirmedAt: tstz('initiator_confirmed_at'),
  counterpartConfirmedAt: tstz('counterpart_confirmed_at'),
  completedAt: tstz('completed_at'),
  cancelledBy: uuid('cancelled_by').references(() => users.id),
  cancellationReason: varchar('cancellation_reason', { length: 500 }),
  cancelledAt: tstz('cancelled_at'),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
}, (t) => [
  foreignKey({ name: 'exchanges_revision_of_offer_fk', columns: [t.acceptedRevisionId, t.offerId], foreignColumns: [offerRevisions.id, offerRevisions.offerId] }),
  check('exchanges_completed', sql`${t.status} <> 'completed' OR (${t.initiatorConfirmedAt} IS NOT NULL AND ${t.counterpartConfirmedAt} IS NOT NULL AND ${t.completedAt} IS NOT NULL)`),
  check('exchanges_cancelled', sql`${t.status} <> 'cancelled' OR (${t.cancelledBy} IS NOT NULL AND ${t.cancellationReason} IS NOT NULL AND ${t.cancelledAt} IS NOT NULL)`),
]);

/** One unreleased row per listing: the database-level guard against double commitment. */
export const exchangeCommitments = pgTable('exchange_commitments', {
  exchangeId: uuid('exchange_id').notNull().references(() => exchanges.id),
  listingId: uuid('listing_id').notNull().references(() => listings.id),
  releasedAt: tstz('released_at'),
}, (t) => [
  primaryKey({ columns: [t.exchangeId, t.listingId] }),
  uniqueIndex('commitments_active_listing_uq').on(t.listingId).where(sql`${t.releasedAt} IS NULL`),
]);

export const meetingProposals = pgTable('meeting_proposals', {
  id: id(),
  exchangeId: uuid('exchange_id').notNull().references(() => exchanges.id),
  proposedBy: uuid('proposed_by').notNull().references(() => users.id),
  meetAt: tstz('meet_at').notNull(),
  location: varchar('location', { length: 200 }).notNull(),
  status: meetingStatus('status').notNull().default('proposed'),
  createdAt: createdAt(),
}, (t) => [index('meetings_exchange_idx').on(t.exchangeId)]);

export const exchangeStatusHistory = pgTable('exchange_status_history', {
  id: id(),
  exchangeId: uuid('exchange_id').notNull().references(() => exchanges.id),
  oldStatus: exchangeStatus('old_status'),
  newStatus: exchangeStatus('new_status').notNull(),
  actorId: uuid('actor_id').references(() => users.id),
  note: varchar('note', { length: 500 }),
  createdAt: createdAt(),
}, (t) => [index('exchange_history_idx').on(t.exchangeId, t.createdAt)]);
