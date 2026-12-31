/** Creates the first Super Admin. The password must already be hashed: npm run hash (in apps/api). */
import 'dotenv/config';
import { eq, sql } from 'drizzle-orm';
import { adminRoleAssignments, adminRoles, auditLogs, closeDb, db, users } from '../client';

try {
  const { ADMIN_EMAIL, ADMIN_NAME, ADMIN_PASSWORD_HASH } = process.env;
  if (!ADMIN_EMAIL || !ADMIN_NAME || !ADMIN_PASSWORD_HASH) throw new Error('Set ADMIN_EMAIL, ADMIN_NAME and ADMIN_PASSWORD_HASH');
  // scrypt "salt:hash", the format the API verifies
  if (!/^[a-f0-9]{32}:[a-f0-9]{128}$/.test(ADMIN_PASSWORD_HASH)) throw new Error('ADMIN_PASSWORD_HASH is not a valid hash. Never pass the plain password.');

  await db.transaction(async (tx) => {
    const [role] = await tx.select().from(adminRoles).where(eq(adminRoles.isSystem, true));
    if (!role) throw new Error('Run migrations first');
    const [taken] = await tx.select({ id: users.id }).from(users).where(sql`lower(${users.email}) = lower(${ADMIN_EMAIL})`);
    if (taken) throw new Error('An account with this email already exists');
    const [user] = await tx.insert(users).values({
      email: ADMIN_EMAIL, displayName: ADMIN_NAME, passwordHash: ADMIN_PASSWORD_HASH,
      accountType: 'admin', emailVerifiedAt: new Date(),
    }).returning({ id: users.id });
    await tx.insert(adminRoleAssignments).values({ userId: user!.id, roleId: role.id });
    await tx.insert(auditLogs).values({ action: 'admin.bootstrap', targetType: 'user', targetId: user!.id });
  });
  console.log('Super Admin created');
} catch (error) {
  console.error((error as Error).message);
  process.exitCode = 1;
} finally {
  await closeDb();
}
