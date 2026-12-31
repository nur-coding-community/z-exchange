import { sql } from 'drizzle-orm';
import { boolean, check, foreignKey, index, pgTable, primaryKey, uniqueIndex, uuid, varchar } from 'drizzle-orm/pg-core';
import { createdAt, id, updatedAt } from './columns';
import { accountType } from './enums';
import { users } from './users';

export const adminRoles = pgTable('admin_roles', {
  id: id(),
  name: varchar('name', { length: 60 }).notNull(),
  description: varchar('description', { length: 300 }),
  isSystem: boolean('is_system').notNull().default(false), // protected role (Super Admin)
  isActive: boolean('is_active').notNull().default(true),
  createdBy: uuid('created_by').references(() => users.id),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
}, (t) => [uniqueIndex('admin_roles_name_lower_uq').on(sql`lower(${t.name})`)]);

/** Fixed catalogue owned by the code: each key is checked by a backend guard. */
export const permissions = pgTable('permissions', {
  key: varchar('key', { length: 60 }).primaryKey(),
  description: varchar('description', { length: 200 }).notNull(),
});

export const adminRolePermissions = pgTable('admin_role_permissions', {
  roleId: uuid('role_id').notNull().references(() => adminRoles.id, { onDelete: 'cascade' }),
  permissionKey: varchar('permission_key', { length: 60 }).notNull().references(() => permissions.key),
}, (t) => [primaryKey({ columns: [t.roleId, t.permissionKey] })]);

export const adminRoleAssignments = pgTable('admin_role_assignments', {
  userId: uuid('user_id').notNull(),
  accountType: accountType('account_type').notNull().default('admin'),
  roleId: uuid('role_id').notNull().references(() => adminRoles.id),
  assignedBy: uuid('assigned_by').references(() => users.id),
  assignedAt: createdAt(),
}, (t) => [
  primaryKey({ columns: [t.userId, t.roleId] }),
  foreignKey({ name: 'assignments_admin_user_fk', columns: [t.userId, t.accountType], foreignColumns: [users.id, users.accountType] }),
  check('assignments_not_self', sql`${t.assignedBy} IS DISTINCT FROM ${t.userId}`),
  check('assignments_admin_only', sql`${t.accountType} = 'admin'`),
  index('assignments_role_idx').on(t.roleId),
]);
