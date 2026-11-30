import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { COLUNAS, TABELAS, alteracoes } from "../scripts/migrar.mjs";

// Tabelas que já existiam no D1 antes do migrar.mjs: ganham colunas por COLUNAS, nunca por TABELAS.
const BASE_ORIGINAL = ["accounts", "transactions", "snapshots", "sync_log", "registros", "pluggy_items", "config", "push_inscricoes", "notificacoes", "app_tokens"];
const colunasDe = (db, t) => db.prepare(`SELECT name FROM pragma_table_info('${t}')`).all().map((c) => c.name);

test("migrar cria só as colunas que faltam e o schema novo já tem todas", () => {
  const db = new DatabaseSync(":memory:");
  db.exec("CREATE TABLE accounts (id TEXT PRIMARY KEY, closing_date TEXT); CREATE TABLE transactions (id TEXT PRIMARY KEY);");
  const sql = alteracoes({ accounts: colunasDe(db, "accounts"), transactions: colunasDe(db, "transactions"), pluggy_items: [] });
  assert.ok(!sql.some((s) => s.includes("closing_date")));
  assert.ok(!sql.some((s) => s.includes("pluggy_items"))); // tabela ausente fica de fora
  db.exec(sql.join(" "));
  assert.deepEqual(alteracoes({ accounts: colunasDe(db, "accounts"), transactions: colunasDe(db, "transactions") }), []);

  const novo = new DatabaseSync(":memory:");
  novo.exec(readFileSync(new URL("../schema.sql", import.meta.url), "utf8"));
  const existentes = Object.fromEntries(Object.keys(COLUNAS).map((t) => [t, colunasDe(novo, t)]));
  assert.deepEqual(alteracoes(existentes), []);
});

test("TABELAS cria toda tabela do schema.sql que não existia na base original", () => {
  const schema = readFileSync(new URL("../schema.sql", import.meta.url), "utf8");
  const novo = new DatabaseSync(":memory:");
  novo.exec(schema);
  const migrado = new DatabaseSync(":memory:");
  migrado.exec(TABELAS.join(" "));
  // Toda tabela (e índice) do schema.sql fora da base original precisa sair do TABELAS: o deploy só roda o migrar.mjs.
  const objetos = (db, tipo) => db.prepare("SELECT name, tbl_name FROM sqlite_master WHERE type = ?1 AND name NOT LIKE 'sqlite_%'").all(tipo);
  const novas = objetos(novo, "table").map((o) => o.name).filter((t) => !BASE_ORIGINAL.includes(t));
  assert.ok(novas.length > 0);
  for (const t of novas) assert.deepEqual(colunasDe(migrado, t), colunasDe(novo, t), t);
  const indicesMigrados = objetos(migrado, "index").map((o) => o.name);
  for (const i of objetos(novo, "index").filter((o) => !BASE_ORIGINAL.includes(o.tbl_name))) assert.ok(indicesMigrados.includes(i.name), i.name);
});
