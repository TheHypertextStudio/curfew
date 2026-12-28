import { DatabaseSync, type SQLInputValue, type SQLOutputValue } from 'node:sqlite';
import { readFileSync, existsSync } from 'node:fs';

type SQLiteRow = Record<string, SQLOutputValue>;

export interface SQLiteAllResult {
  results: SQLiteRow[];
  success: boolean;
}

export interface SQLiteRunMeta {
  changes: number;
}

export interface SQLiteRunResult {
  success: boolean;
  meta: SQLiteRunMeta;
}

/** The D1 prepared-statement surface the license store uses, backed by node:sqlite. */
export interface SQLiteStatement {
  bind(...values: SQLInputValue[]): SQLiteStatement;
  first(): Promise<SQLiteRow | null>;
  all(): Promise<SQLiteAllResult>;
  run(): Promise<SQLiteRunResult>;
  execute(): SQLiteRow[];
}

export class SQLiteD1 {
  readonly sqlite = new DatabaseSync(':memory:');
  batches = 0;
  failNextBatch = false;
  failAfterStatements: number | null = null;
  beforeBatch: (() => void) | null = null;
  reads = 0;
  constructor() {
    const migration = new URL('../../migrations/0001_license_store.sql', import.meta.url);
    if (existsSync(migration)) {
      this.sqlite.exec(readFileSync(migration, 'utf8'));
      this.sqlite.exec('UPDATE curfew_license_meta SET ready=1');
    }
  }
  prepare(query: string): SQLiteStatement {
    const statement = (values: SQLInputValue[] = []): SQLiteStatement => ({
      bind: (...bound) => statement(bound),
      first: async () => {
        this.reads++;
        return this.sqlite.prepare(query).get(...values) ?? null;
      },
      all: async () => {
        this.reads++;
        return { results: this.sqlite.prepare(query).all(...values), success: true };
      },
      run: async () => {
        const result = this.sqlite.prepare(query).run(...values);
        return { success: true, meta: { changes: Number(result.changes) } };
      },
      execute: () => {
        if (values.length > 100) throw new Error('D1 statement parameter limit');
        return this.sqlite.prepare(query).all(...values);
      },
    });
    return statement();
  }
  async batch(statements: SQLiteStatement[]) {
    this.batches += 1;
    this.beforeBatch?.();
    this.sqlite.exec('BEGIN');
    try {
      if (this.failNextBatch) {
        this.failNextBatch = false;
        throw new Error('injected database failure');
      }
      const results = statements.map((statement, index) => {
        const result = { results: statement.execute(), success: true };
        if (this.failAfterStatements === index + 1) {
          this.failAfterStatements = null;
          throw new Error('injected mid-batch failure');
        }
        return result;
      });
      this.sqlite.exec('COMMIT');
      return results;
    } catch (error) {
      this.sqlite.exec('ROLLBACK');
      throw error;
    }
  }
  async exec(sql: string) {
    this.sqlite.exec(sql);
    return { count: 0, duration: 0 };
  }
}
