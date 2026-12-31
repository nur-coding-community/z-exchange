import { sql } from 'drizzle-orm';
import { boolean, char, check, index, integer, jsonb, numeric, pgTable, unique, uniqueIndex, uuid, varchar } from 'drizzle-orm/pg-core';
import { createdAt, id, tstz, updatedAt } from './columns';
import { paymentStatus, subscriptionKind, subscriptionStatus } from './enums';
import { users } from './users';

export const listingPlans = pgTable('listing_plans', {
  id: id(),
  name: varchar('name', { length: 80 }).notNull().unique(),
  price: numeric('price', { precision: 12, scale: 2 }).notNull(),
  currency: char('currency', { length: 3 }).notNull().default('ETB'),
  durationDays: integer('duration_days').notNull(),
  listingAllowance: integer('listing_allowance').notNull(),
  isActive: boolean('is_active').notNull().default(true),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
}, (t) => [check('plans_values', sql`${t.price} >= 0 AND ${t.durationDays} > 0 AND ${t.listingAllowance} >= 0`)]);

export const subscriptions = pgTable('subscriptions', {
  id: id(),
  userId: uuid('user_id').notNull().references(() => users.id),
  planId: uuid('plan_id').references(() => listingPlans.id),
  kind: subscriptionKind('kind').notNull(),
  status: subscriptionStatus('status').notNull(),
  listingAllowance: integer('listing_allowance'), // copied at purchase; NULL = unlimited
  price: numeric('price', { precision: 12, scale: 2 }), // copied at purchase (paid only)
  currency: char('currency', { length: 3 }),
  listingsUsed: integer('listings_used').notNull().default(0),
  startsAt: tstz('starts_at'),
  expiresAt: tstz('expires_at'),
  createdAt: createdAt(),
}, (t) => [
  unique('subscriptions_id_user_uq').on(t.id, t.userId),
  uniqueIndex('subscriptions_one_trial_uq').on(t.userId).where(sql`${t.kind} = 'trial'`),
  index('subscriptions_user_idx').on(t.userId, t.status),
  check('subscriptions_plan', sql`(${t.kind} = 'paid') = (${t.planId} IS NOT NULL)`),
  check('subscriptions_price', sql`(${t.kind} = 'paid') = (${t.price} IS NOT NULL AND ${t.currency} IS NOT NULL)`),
  check('subscriptions_usage', sql`${t.listingsUsed} >= 0 AND (${t.listingAllowance} IS NULL OR ${t.listingsUsed} <= ${t.listingAllowance})`),
  check('subscriptions_dates', sql`${t.expiresAt} IS NULL OR ${t.startsAt} IS NULL OR ${t.expiresAt} > ${t.startsAt}`),
]);

export const paymentTransactions = pgTable('payment_transactions', {
  id: id(),
  subscriptionId: uuid('subscription_id').notNull().references(() => subscriptions.id),
  provider: varchar('provider', { length: 30 }).notNull().default('telebirr'),
  providerReference: varchar('provider_reference', { length: 120 }).notNull(),
  amount: numeric('amount', { precision: 12, scale: 2 }).notNull(),
  currency: char('currency', { length: 3 }).notNull().default('ETB'),
  status: paymentStatus('status').notNull().default('pending'),
  verificationDetails: jsonb('verification_details'),
  verifiedAt: tstz('verified_at'),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
}, (t) => [
  unique('payments_provider_reference_uq').on(t.provider, t.providerReference),
  uniqueIndex('payments_one_success_uq').on(t.subscriptionId).where(sql`${t.status} = 'succeeded'`),
  check('payments_amount', sql`${t.amount} > 0`),
  check('payments_verified', sql`${t.status} <> 'succeeded' OR ${t.verifiedAt} IS NOT NULL`),
]);
