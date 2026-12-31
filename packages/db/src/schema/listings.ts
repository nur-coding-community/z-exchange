import { sql } from 'drizzle-orm';
import { boolean, check, foreignKey, index, integer, pgTable, text, unique, uniqueIndex, uuid, varchar } from 'drizzle-orm/pg-core';
import { subscriptions } from './billing';
import { createdAt, id, tstz, updatedAt } from './columns';
import { itemCondition, listingStatus } from './enums';
import { users } from './users';

export const categories = pgTable('categories', {
  id: id(),
  name: varchar('name', { length: 80 }).notNull(),
  isActive: boolean('is_active').notNull().default(true),
  createdAt: createdAt(),
}, (t) => [uniqueIndex('categories_name_lower_uq').on(sql`lower(${t.name})`)]);

export const listings = pgTable('listings', {
  id: id(),
  ownerId: uuid('owner_id').notNull().references(() => users.id),
  categoryId: uuid('category_id').notNull().references(() => categories.id),
  title: varchar('title', { length: 120 }).notNull(),
  description: text('description').notNull(),
  condition: itemCondition('condition').notNull(),
  locationArea: varchar('location_area', { length: 120 }),
  status: listingStatus('status').notNull().default('draft'),
  subscriptionId: uuid('subscription_id'), // entitlement used to publish
  publishedAt: tstz('published_at'),
  removedBy: uuid('removed_by').references(() => users.id),
  removalReason: varchar('removal_reason', { length: 300 }),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
}, (t) => [
  unique('listings_id_owner_uq').on(t.id, t.ownerId), // lets other tables prove ownership
  foreignKey({ name: 'listings_own_subscription_fk', columns: [t.subscriptionId, t.ownerId], foreignColumns: [subscriptions.id, subscriptions.userId] }),
  check('listings_text', sql`${t.title} ~ '\\S' AND ${t.description} ~ '\\S'`),
  check('listings_draft_unpublished', sql`${t.status} <> 'draft' OR ${t.publishedAt} IS NULL`),
  check('listings_published', sql`${t.status} NOT IN ('available', 'pending', 'exchanged') OR (${t.publishedAt} IS NOT NULL AND ${t.subscriptionId} IS NOT NULL)`),
  check('listings_removed', sql`${t.status} <> 'removed' OR ${t.removedBy} IS NOT NULL`),
  index('listings_owner_idx').on(t.ownerId, t.status),
  index('listings_browse_idx').on(t.status, t.categoryId, t.publishedAt),
  index('listings_search_idx').using('gin', sql`to_tsvector('simple', ${t.title} || ' ' || ${t.description})`),
]);

export const exchangePreferences = pgTable('exchange_preferences', {
  id: id(),
  listingId: uuid('listing_id').notNull().references(() => listings.id, { onDelete: 'cascade' }),
  categoryId: uuid('category_id').references(() => categories.id),
  itemType: varchar('item_type', { length: 80 }),
  priority: integer('priority').notNull(),
}, (t) => [
  check('preferences_one_target', sql`(${t.categoryId} IS NULL) <> (${t.itemType} IS NULL)`),
  check('preferences_item_type', sql`${t.itemType} IS NULL OR length(trim(${t.itemType})) > 0`),
  check('preferences_priority', sql`${t.priority} >= 1`),
  unique('preferences_priority_uq').on(t.listingId, t.priority),
  uniqueIndex('preferences_category_uq').on(t.listingId, t.categoryId).where(sql`${t.categoryId} IS NOT NULL`),
  uniqueIndex('preferences_item_type_uq').on(t.listingId, sql`lower(${t.itemType})`).where(sql`${t.itemType} IS NOT NULL`),
]);
