import { and, eq, isNull, sql } from 'drizzle-orm';
import { char, check, index, integer, jsonb, numeric, pgTable, pgView, text, uuid, varchar } from 'drizzle-orm/pg-core';
import { createdAt, id, tstz } from './columns';
import { imageCheckStatus, imageCheckType, imageModerationStatus, imageVerdict, photoView, reviewDecision } from './enums';
import { listings } from './listings';
import { users } from './users';

export const listingImages = pgTable('listing_images', {
  id: id(),
  listingId: uuid('listing_id').notNull().references(() => listings.id),
  storageKey: text('storage_key').notNull().unique(),
  mimeType: varchar('mime_type', { length: 40 }).notNull(),
  sizeBytes: integer('size_bytes').notNull(),
  sha256: char('sha256', { length: 64 }).notNull(),
  displayOrder: integer('display_order').notNull().default(0),
  view: photoView('view').notNull().default('other'), // publishing needs a front and a back
  moderationStatus: imageModerationStatus('moderation_status').notNull().default('pending'),
  removedAt: tstz('removed_at'), // soft delete keeps the check history
  createdAt: createdAt(),
}, (t) => [
  check('images_size', sql`${t.sizeBytes} > 0`),
  check('images_mime', sql`${t.mimeType} IN ('image/jpeg', 'image/png', 'image/webp')`),
  index('images_listing_idx').on(t.listingId, t.displayOrder),
  index('images_hash_idx').on(t.sha256),
]);

export const imageChecks = pgTable('image_checks', {
  id: id(),
  imageId: uuid('image_id').notNull().references(() => listingImages.id),
  checkType: imageCheckType('check_type').notNull(),
  status: imageCheckStatus('status').notNull().default('queued'),
  verdict: imageVerdict('verdict'),
  confidence: numeric('confidence', { precision: 5, scale: 4 }),
  provider: varchar('provider', { length: 60 }).notNull(),
  modelVersion: varchar('model_version', { length: 60 }),
  details: jsonb('details'),
  errorMessage: text('error_message'),
  createdAt: createdAt(),
  completedAt: tstz('completed_at'),
}, (t) => [
  check('checks_verdict', sql`(${t.status} = 'succeeded') = (${t.verdict} IS NOT NULL)`),
  check('checks_confidence', sql`${t.confidence} IS NULL OR ${t.confidence} BETWEEN 0 AND 1`),
  index('checks_image_idx').on(t.imageId, t.createdAt),
  index('checks_queue_idx').on(t.createdAt).where(sql`${t.status} = 'queued'`),
]);

export const imageReviews = pgTable('image_reviews', {
  id: id(),
  imageId: uuid('image_id').notNull().references(() => listingImages.id),
  reviewerId: uuid('reviewer_id').notNull().references(() => users.id),
  decision: reviewDecision('decision').notNull(),
  reason: varchar('reason', { length: 300 }).notNull(),
  createdAt: createdAt(),
}, (t) => [index('reviews_image_idx').on(t.imageId)]);

/** Public pages must read images from here, never from listing_images. */
export const publicListingImages = pgView('public_listing_images').as((qb) =>
  qb.select({
    id: listingImages.id,
    listingId: listingImages.listingId,
    storageKey: listingImages.storageKey,
    displayOrder: listingImages.displayOrder,
  }).from(listingImages)
    .where(and(eq(listingImages.moderationStatus, 'approved'), isNull(listingImages.removedAt))),
);
