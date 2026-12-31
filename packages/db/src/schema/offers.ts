import { sql } from 'drizzle-orm';
import { check, foreignKey, index, integer, pgTable, primaryKey, unique, uniqueIndex, uuid, varchar } from 'drizzle-orm/pg-core';
import { createdAt, id, tstz, updatedAt } from './columns';
import { failureReason, offerSide, offerStatus, revisionStatus } from './enums';
import { listings } from './listings';
import { users } from './users';

export const exchangeOffers = pgTable('exchange_offers', {
  id: id(),
  initiatorId: uuid('initiator_id').notNull().references(() => users.id),
  counterpartId: uuid('counterpart_id').notNull().references(() => users.id),
  targetListingId: uuid('target_listing_id').notNull(),
  status: offerStatus('status').notNull().default('awaiting_response'),
  // FK to offer_revisions(offer_id, revision_number) is DEFERRABLE: see the integrity migration
  latestRevisionNumber: integer('latest_revision_number').notNull().default(1),
  expiresAt: tstz('expires_at'),
  closedAt: tstz('closed_at'),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
}, (t) => [
  foreignKey({ name: 'offers_target_owned_by_counterpart_fk', columns: [t.targetListingId, t.counterpartId], foreignColumns: [listings.id, listings.ownerId] }),
  check('offers_no_self', sql`${t.initiatorId} <> ${t.counterpartId}`),
  uniqueIndex('offers_one_active_uq').on(t.initiatorId, t.counterpartId, t.targetListingId).where(sql`${t.status} = 'awaiting_response'`),
  index('offers_initiator_idx').on(t.initiatorId, t.status),
  index('offers_counterpart_idx').on(t.counterpartId, t.status),
]);

export const offerRevisions = pgTable('offer_revisions', {
  id: id(),
  offerId: uuid('offer_id').notNull().references(() => exchangeOffers.id),
  revisionNumber: integer('revision_number').notNull(),
  createdBy: uuid('created_by').notNull().references(() => users.id),
  message: varchar('message', { length: 1000 }),
  status: revisionStatus('status').notNull().default('awaiting_response'),
  createdAt: createdAt(),
}, (t) => [
  unique('revisions_offer_number_uq').on(t.offerId, t.revisionNumber), // also serves history reads
  unique('revisions_id_offer_uq').on(t.id, t.offerId),
  uniqueIndex('revisions_one_awaiting_uq').on(t.offerId).where(sql`${t.status} = 'awaiting_response'`),
  check('revisions_number', sql`${t.revisionNumber} >= 1`),
]);

export const offerItems = pgTable('offer_items', {
  revisionId: uuid('revision_id').notNull().references(() => offerRevisions.id),
  listingId: uuid('listing_id').notNull(),
  ownerId: uuid('owner_id').notNull(),
  side: offerSide('side').notNull(),
}, (t) => [
  primaryKey({ columns: [t.revisionId, t.listingId] }),
  foreignKey({ name: 'offer_items_listing_owner_fk', columns: [t.listingId, t.ownerId], foreignColumns: [listings.id, listings.ownerId] }),
  index('offer_items_listing_idx').on(t.listingId),
]);

export const offerAcceptanceFailures = pgTable('offer_acceptance_failures', {
  revisionId: uuid('revision_id').notNull(),
  listingId: uuid('listing_id').notNull(),
  reason: failureReason('reason').notNull(),
  createdAt: createdAt(),
}, (t) => [
  primaryKey({ columns: [t.revisionId, t.listingId] }),
  foreignKey({ name: 'failures_offer_item_fk', columns: [t.revisionId, t.listingId], foreignColumns: [offerItems.revisionId, offerItems.listingId] }),
]);

export const offerStatusHistory = pgTable('offer_status_history', {
  id: id(),
  offerId: uuid('offer_id').notNull().references(() => exchangeOffers.id),
  revisionId: uuid('revision_id'), // null = the offer itself changed
  oldStatus: revisionStatus('old_status'),
  newStatus: revisionStatus('new_status').notNull(),
  actorId: uuid('actor_id').references(() => users.id), // null = system
  createdAt: createdAt(),
}, (t) => [
  foreignKey({ name: 'offer_history_revision_fk', columns: [t.revisionId, t.offerId], foreignColumns: [offerRevisions.id, offerRevisions.offerId] }),
  check('offer_history_superseded', sql`${t.revisionId} IS NOT NULL OR (${t.newStatus} <> 'superseded' AND ${t.oldStatus} IS DISTINCT FROM 'superseded')`),
  index('offer_history_offer_idx').on(t.offerId, t.createdAt),
]);
