// Contrato do servidor MCP: title e os 4 hints em toda ferramenta, coerência dos hints e negociação da versão do protocolo.
import { test } from "node:test";
import assert from "node:assert/strict";
import { criarAmbiente } from "./ambiente.mjs";
import { readFileSync } from "node:fs";
import { tratarMcp, TABELAS_SQL } from "../src/mcp.js";

const LEITURAS = ["listar_anotacoes", "resumo", "listar_contas", "listar_categorias", "buscar_transacoes", "ler_linhas", "consultar_sql", "fila_revisao", "saude"];
const EDITAM_OU_APAGAM = ["editar_transacao", "escrever_linha", "editar_anotacao", "confirmar_anotacao", "aplicar_ia", "apagar_transacao", "apagar_linha"];
const HINTS = ["readOnlyHint", "destructiveHint", "idempotentHint", "openWorldHint"];

async function rpc(method, params) {
  const { env, ctx } = criarAmbiente();
  const r = await tratarMcp(new Request("https://x.test/mcp", { method: "POST", body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }) }), env, ctx, {});
  return (await r.json()).result;
}

test("tools/list: title e os 4 hints em toda ferramenta, e hints coerentes", async () => {
  const { tools } = await rpc("tools/list");
  assert.ok(tools.length >= 20);
  for (const t of tools) {
    assert.ok(t.title?.trim(), `${t.name}: sem title`);
    for (const h of HINTS) assert.equal(typeof t.annotations?.[h], "boolean", `${t.name}: falta ${h}`);
    if (t.annotations.readOnlyHint) assert.equal(t.annotations.destructiveHint, false, `${t.name}: leitura não pode ser destrutiva`);
  }
  const porNome = Object.fromEntries(tools.map((t) => [t.name, t.annotations]));
  assert.deepEqual(tools.filter((t) => t.annotations.readOnlyHint).map((t) => t.name).sort(), [...LEITURAS].sort());
  for (const n of EDITAM_OU_APAGAM) assert.equal(porNome[n].destructiveHint, true, n + " deve ser destrutiva");
  for (const n of ["anotar_gasto", "criar_transacao"]) assert.deepEqual([porNome[n].destructiveHint, porNome[n].idempotentHint], [false, false], n);
  assert.deepEqual([porNome.enviar_resumo.destructiveHint, porNome.enviar_resumo.idempotentHint], [false, true]);
  assert.deepEqual([porNome.atualizar_banco.openWorldHint, porNome.atualizar_banco.idempotentHint], [true, true]);
  assert.equal(porNome.aplicar_ia.idempotentHint, false);
  for (const n of ["apagar_transacao", "apagar_linha"]) assert.equal(porNome[n].idempotentHint, true, n);
});

test("initialize: ecoa 2025-11-25 e cai na mais nova para versão desconhecida", async () => {
  assert.equal((await rpc("initialize", { protocolVersion: "2025-11-25" })).protocolVersion, "2025-11-25");
  assert.equal((await rpc("initialize", { protocolVersion: "2025-06-18" })).protocolVersion, "2025-06-18");
  assert.equal((await rpc("initialize", { protocolVersion: "1999-01-01" })).protocolVersion, "2025-11-25");
});

// Tabela nova no schema.sql precisa de decisão: entra na lista branca do consultar_sql ou fica de fora (credenciais e registro interno).
const FORA_DO_SQL = ["app_tokens", "push_inscricoes", "mcp_clientes", "mcp_oauth", "mcp_chamadas", "espelho_meta", "emprestimos_migracao"];
test("consultar_sql: toda tabela do schema.sql foi classificada", () => {
  const tabelas = [...readFileSync(new URL("../schema.sql", import.meta.url), "utf8").matchAll(/CREATE TABLE IF NOT EXISTS (\w+)/g)].map((m) => m[1]);
  assert.deepEqual(tabelas.filter((t) => !TABELAS_SQL.includes(t) && !FORA_DO_SQL.includes(t)), []);
});

test("lote JSON-RPC: cada tools/call além da primeira gasta o limite (o lote não fura as 120 por minuto)", async () => {
  const { env, ctx } = criarAmbiente();
  let gastos = 0;
  const lote = [1, 2, 3].map((id) => ({ jsonrpc: "2.0", id, method: "tools/call", params: { name: "constructor", arguments: {} } }));
  const r = await (await tratarMcp(new Request("https://x.test/mcp", { method: "POST", body: JSON.stringify(lote) }), env, ctx, { limitar: async () => ++gastos < 2 })).json();
  assert.equal(gastos, 2);
  assert.equal(r[0].error.code, -32602, "nome herdado do Object não é ferramenta");
  assert.equal(r[1].error.code, -32602);
  assert.equal(r[2].error.code, -32000);
});
