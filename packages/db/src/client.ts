import 'dotenv/config';
import { drizzle } from 'drizzle-orm/node-postgres';
import { Pool } from 'pg';
import * as schema from './schema/index';

const connectionString = process.env.DATABASE_URL;
if (!connectionString) throw new Error('DATABASE_URL is missing. Copy .env.example to .env and set it.');

export const pool = new Pool({ connectionString, max: 10, connectionTimeoutMillis: 5000 });
pool.on('error', (error) => console.error('Idle database connection failed', error));
export const closeDb = () => pool.end();
export const db = drizzle(pool, { schema });
export * from './schema/index';
