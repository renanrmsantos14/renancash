// Conector MCP: OAuth (registro, PKCE, refresh), JSON-RPC e as ferramentas (anotações, transações, linhas, SQL).
import { test } from "node:test";
import assert from "node:assert/strict";
import { criarAmbiente, criarAparelho, ORIGEM } from "./ambiente.mjs";
import { base64url } from "../src/app.js";
import { alertasAnotacoes } from "../src/mcp.js";
import { vincularAnotacoesIa } from "../src/anotacoes.js";

const CALLBACK = "https://claude.ai/api/mcp/auth_callback";
const hoje = new Intl.DateTimeFormat("en-CA", { timeZone: "America/Sao_Paulo" }).format(new Date());
const epoch = (d) => Math.floor(Date.parse(d + "T00:00:00-03:00") / 1000);
const T0 = "2026-01-01T00:00:00.000Z";

function hubFalso() {
  const avisos = [];
  return { avisos, idFromName: (n) => n, get: () => ({ fetch: async (req, init) => { avisos.push(JSON.parse(init?.body ?? (await req.text()))); return new Response(null, { status: 204 }); } }) };
}

async function preparar() {
  const hub = hubFalso();
  const amb = criarAmbiente({ ESPELHO: "1", ESPELHO_HUB: hub });
  const db = amb.env.DB;
  const linha = (tabela, pk, dados) => db.prepare("INSERT INTO espelho (tabela, pk, dados, updated_at, deleted_at, server_at, aparelho) VALUES (?1, ?2, ?3, ?4, NULL, ?4, 'cel')").bind(tabela, pk, JSON.stringify(dados), T0).run();
  await db.prepare("INSERT INTO espelho_meta (chave, valor) VALUES ('semeado', '1')").run();
  await linha("categories", "c-alim", { category_pk: "c-alim", name: "Alimentação", income: 0, main_category_pk: null, archived: 0, order: 1 });
  await linha("categories", "c-rest", { category_pk: "c-rest", name: "Restaurante", income: 0, main_category_pk: "c-alim", archived: 0, order: 2 });
  await linha("categories", "c-lazer", { category_pk: "c-lazer", name: "Lazer", income: 0, main_category_pk: null, archived: 0, order: 3 });
  await linha("wallets", "w-nu", { wallet_pk: "w-nu", name: "Nubank", archived: 0 });
  await linha("wallets", "0", { wallet_pk: "0", name: "Dinheiro", archived: 0 });
  await db.prepare("INSERT INTO accounts (id, item_id, type, name, balance, updated_at) VALUES ('acc-cc', 'it', 'CREDIT', 'Nubank Cartão', 0, ?1), ('acc-b', 'it', 'BANK', 'Inter', 100, ?1)").bind(T0).run();
  const tx = (id, conta, valor, data, desc) => db.prepare("INSERT INTO transactions (id, account_id, date, description, amount, type, status, updated_at) VALUES (?1, ?2, ?3, ?4, ?5, 'DEBIT', 'POSTED', ?6)").bind(id, conta, data, desc, valor, T0).run();
  return { ...amb, hub, db, linha, tx };
}

const pkce = async () => {
  const verificador = base64url(crypto.getRandomValues(new Uint8Array(32)));
  const desafio = base64url(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verificador))));
  return { verificador, desafio };
};
const form = (o) => ({ method: "POST", headers: { "content-type": "application/x-www-form-urlencoded" }, body: new URLSearchParams(o).toString() });

async function conectar(pedir, resource) {
  const reg = await (await pedir("/oauth/register", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ client_name: "Claude", redirect_uris: [CALLBACK] }) })).json();
  const { verificador, desafio } = await pkce();
  const campos = { response_type: "code", client_id: reg.client_id, redirect_uri: CALLBACK, code_challenge: desafio, code_challenge_method: "S256", state: "xyz", ...(resource ? { resource } : {}) };
  const r = await pedir("/oauth/authorize", form({ ...campos, senha: "senha" }));
  assert.equal(r.status, 302);
  const volta = new URL(r.headers.get("location"));
  assert.equal(volta.searchParams.get("state"), "xyz");
  const tok = await (await pedir("/oauth/token", form({ grant_type: "authorization_code", code: volta.searchParams.get("code"), redirect_uri: CALLBACK, client_id: reg.client_id, code_verifier: verificador }))).json();
  return { ...tok, client_id: reg.client_id, campos };
}

function cliente(pedir, token, caminho = "/mcp") {
  let n = 0;
  const rpc = async (method, params) => (await pedir(caminho, { method: "POST", headers: { authorization: "Bearer " + token, "content-type": "application/json" }, body: JSON.stringify({ jsonrpc: "2.0", id: ++n, method, params }) })).json();
  const ferramenta = async (name, args = {}) => {
    const r = await rpc("tools/call", { name, arguments: args });
    if (r.result.isError) throw new Error(r.result.content[0].text);
    return r.result.structuredContent;
  };
  return { rpc, ferramenta };
}

test("OAuth: metadados, 401 com resource_metadata, PKCE e refresh com rotação", async () => {
  const { pedir } = await preparar();
  const meta = await (await pedir("/.well-known/oauth-authorization-server")).json();
  assert.equal(meta.token_endpoint, ORIGEM + "/oauth/token");
  assert.deepEqual(meta.code_challenge_methods_supported, ["S256"]);
  assert.equal((await (await pedir("/.well-known/oauth-protected-resource/mcp")).json()).resource, ORIGEM + "/mcp");

  const sem = await pedir("/mcp", { method: "POST", body: "{}" });
  assert.equal(sem.status, 401);
  assert.match(sem.headers.get("www-authenticate"), /resource_metadata="https:\/\/meu-banco\.test\/\.well-known\/oauth-protected-resource"/);

  const t = await conectar(pedir);
  assert.match(t.access_token, /^mcpa_/);
  const ini = await cliente(pedir, t.access_token).rpc("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "x", version: "1" } });
  assert.equal(ini.result.protocolVersion, "2025-06-18");
  assert.ok(ini.result.capabilities.tools);

  const novo = await (await pedir("/oauth/token", form({ grant_type: "refresh_token", refresh_token: t.refresh_token, client_id: t.client_id }))).json();
  assert.match(novo.access_token, /^mcpa_/);
  const repetido = await pedir("/oauth/token", form({ grant_type: "refresh_token", refresh_token: t.refresh_token, client_id: t.client_id }));
  assert.equal(repetido.status, 400, "refresh usado não vale de novo");
});

test("OAuth: senha errada, destino estranho, verificador errado e código reusado são recusados", async () => {
  const { pedir } = await preparar();
  const ruim = await pedir("/oauth/register", { method: "POST", body: JSON.stringify({ redirect_uris: ["https://evil.example/cb"] }) });
  assert.equal(ruim.status, 400);

  const reg = await (await pedir("/oauth/register", { method: "POST", body: JSON.stringify({ redirect_uris: [CALLBACK] }) })).json();
  const { verificador, desafio } = await pkce();
  const campos = { response_type: "code", client_id: reg.client_id, redirect_uri: CALLBACK, code_challenge: desafio, code_challenge_method: "S256" };
  const pagina = await pedir("/oauth/authorize?" + new URLSearchParams(campos));
  assert.equal(pagina.status, 200);
  assert.match(pagina.headers.get("content-security-policy"), /form-action 'self' https:\/\/claude\.ai/);
  assert.match(await pagina.text(), /name="senha"/);
  assert.equal((await pedir("/oauth/authorize?" + new URLSearchParams({ ...campos, redirect_uri: "https://claude.ai/outro" }))).status, 400);

  assert.equal((await pedir("/oauth/authorize", form({ ...campos, senha: "errada" }))).status, 401);
  const r = await pedir("/oauth/authorize", form({ ...campos, senha: "senha" }));
  const code = new URL(r.headers.get("location")).searchParams.get("code");
  const troca = (v) => pedir("/oauth/token", form({ grant_type: "authorization_code", code, redirect_uri: CALLBACK, client_id: reg.client_id, code_verifier: v }));
  assert.equal((await troca("x".repeat(43))).status, 400, "verificador errado consome o código");
  assert.equal((await troca(verificador)).status, 400, "código não vale duas vezes");
});

test("anotar_gasto → candidata do banco → confirmar grava título, categoria e nota na transação do app", async () => {
  const { pedir, tx, linha, db, hub, env, esperar } = await preparar();
  const { ferramenta, rpc } = cliente(pedir, (await conectar(pedir)).access_token);
  const nomes = (await rpc("tools/list")).result.tools.map((t) => t.name);
  assert.ok(nomes.includes("anotar_gasto") && nomes.includes("consultar_sql"));

  const a = await ferramenta("anotar_gasto", { valor: 87.5, descricao: "jantar com a Ana no Madero", titulo: "Madero", subcategoria: "restaurante", nota: "aniversário" });
  assert.equal(a.anotacao.categoria, "Alimentação", "subcategoria traz a categoria-mãe");
  assert.deepEqual(a.candidatas_agora, []);

  // Chega no dia seguinte: compra no cartão (positivo) e uma saída de conta com outro valor.
  const amanha = new Date(Date.parse(hoje + "T12:00:00Z") + 86400000).toISOString().slice(0, 10);
  await tx("p1", "acc-cc", 87.5, amanha, "MADERO SHOPPING");
  await tx("p2", "acc-b", -30, amanha, "PIX");
  await tx("p3", "acc-b", 87.5, amanha, "PIX RECEBIDO"); // entrada: não é candidata de gasto
  const [pend] = (await ferramenta("listar_anotacoes")).anotacoes;
  assert.deepEqual(pend.candidatas.map((c) => c.transacao_id), ["p1"]);
  assert.equal(pend.candidatas[0].no_app, null);

  // App ainda não importou: fica vinculada; quando o app grava a linha mb:p1, o Worker aplica.
  const c1 = await ferramenta("confirmar_anotacao", { anotacao_id: a.anotacao.id, transacao_id: "p1" });
  assert.equal(c1.status, "vinculada");
  const tel = await criarAparelho(env);
  const enviar = await pedir("/api/espelho", { method: "POST", headers: { authorization: "Bearer " + tel, "content-type": "application/json" }, body: JSON.stringify({ linhas: [{ tabela: "transactions", pk: "mb:p1", updated_at: new Date().toISOString(), deleted_at: null, dados: { transaction_pk: "mb:p1", name: "MADERO SHOPPING", amount: -87.5, note: "", category_fk: "c-lazer", sub_category_fk: null, wallet_fk: "w-nu", date_created: epoch(amanha), date_time_modified: 0, income: 0, paid: 1 } }] }) });
  assert.equal(enviar.status, 200);
  await esperar(); // waitUntil do aplicarVinculadas
  const linhaApp = JSON.parse((await db.prepare("SELECT dados FROM espelho WHERE tabela = 'transactions' AND pk = 'mb:p1'").first("dados")));
  assert.equal(linhaApp.name, "Madero");
  assert.equal(linhaApp.category_fk, "c-alim");
  assert.equal(linhaApp.sub_category_fk, "c-rest");
  assert.equal(linhaApp.note, "aniversário");
  assert.equal(linhaApp.amount, -87.5, "o resto da linha fica");
  assert.ok(linhaApp.date_time_modified > 978307200, "conta como edição no app");
  assert.ok(hub.avisos.some((x) => x.aparelho === "claude"));
  assert.equal((await ferramenta("listar_anotacoes", { status: "aplicada" })).anotacoes.length, 1);

  // A mesma transação não serve para outra anotação.
  const b = await ferramenta("anotar_gasto", { valor: 87.5, descricao: "outro", data: hoje });
  assert.deepEqual(b.candidatas_agora, []);
  await assert.rejects(ferramenta("confirmar_anotacao", { anotacao_id: b.anotacao.id, transacao_id: "p1" }), /já está ligada/);

  // Linha já no app: confirmar aplica na hora.
  await tx("p9", "acc-cc", 12, hoje, "UBER");
  await linha("transactions", "mb:p9", { transaction_pk: "mb:p9", name: "UBER", amount: -12, note: "", category_fk: "c-lazer", wallet_fk: "w-nu", date_created: epoch(hoje), date_time_modified: 0 });
  const u = await ferramenta("anotar_gasto", { valor: 12, descricao: "uber pro escritório", categoria: "Lazer" });
  assert.equal(u.candidatas_agora[0].no_app.titulo, "UBER");
  assert.equal((await ferramenta("confirmar_anotacao", { anotacao_id: u.anotacao.id, transacao_id: "p9" })).status, "aplicada");
});

test("alerta de anotação com candidata sai uma vez por anotação (chave estável)", async () => {
  const { pedir, tx, db } = await preparar();
  const { ferramenta } = cliente(pedir, (await conectar(pedir)).access_token);
  await ferramenta("anotar_gasto", { valor: 50, descricao: "farmácia" });
  assert.deepEqual(await alertasAnotacoes(db), []);
  await tx("f1", "acc-b", -50, hoje, "DROGASIL");
  const [al] = await alertasAnotacoes(db);
  assert.match(al.chave, /^anotacao:/);
  assert.match(al.corpo, /farmácia \(R\$ 50,00\)/);
});

test("transações: buscar, editar, criar e apagar pelo espelho", async () => {
  const { pedir, tx, linha, db } = await preparar();
  const { ferramenta } = cliente(pedir, (await conectar(pedir)).access_token);
  await tx("q1", "acc-cc", 25, hoje, "IFOOD *RESTAURANTE");
  await linha("transactions", "mb:q1", { transaction_pk: "mb:q1", name: "iFood", amount: -25, note: "", category_fk: "c-lazer", sub_category_fk: null, wallet_fk: "w-nu", date_created: epoch(hoje), date_time_modified: 0, income: 0, paid: 1 });

  const achadas = (await ferramenta("buscar_transacoes", { texto: "restaurante" })).transacoes;
  assert.equal(achadas.length, 1);
  assert.equal(achadas[0].texto_do_banco, "IFOOD *RESTAURANTE");

  const ed = await ferramenta("editar_transacao", { pk: "mb:q1", categoria: "Alimentação", subcategoria: "Restaurante", titulo: "iFood almoço" });
  assert.equal(ed.transacao.subcategoria, "Restaurante");
  assert.equal((await ferramenta("buscar_transacoes", { categoria: "Restaurante" })).transacoes[0].titulo, "iFood almoço");

  const nova = await ferramenta("criar_transacao", { titulo: "Feira", valor: 40, categoria: "Alimentação", carteira: "dinheiro" });
  const crua = JSON.parse(await db.prepare("SELECT dados FROM espelho WHERE tabela = 'transactions' AND pk = ?1").bind(nova.transacao.pk).first("dados"));
  assert.equal(crua.amount, -40);
  assert.equal(crua.wallet_fk, "0");
  assert.equal(crua.date_created, epoch(hoje));

  await ferramenta("apagar_transacao", { pk: nova.transacao.pk });
  assert.ok(await db.prepare("SELECT deleted_at FROM espelho WHERE tabela = 'transactions' AND pk = ?1").bind(nova.transacao.pk).first("deleted_at"));
  await assert.rejects(ferramenta("criar_transacao", { titulo: "x", valor: 1, categoria: "Inexistente", carteira: "Nubank" }), /não existe. Categorias: Alimentação, Lazer/);
});

test("linhas genéricas e SQL só de leitura", async () => {
  const { pedir } = await preparar();
  const { ferramenta } = cliente(pedir, (await conectar(pedir)).access_token);
  await ferramenta("escrever_linha", { tabela: "categories", pk: "c-lazer", campos: { name: "Lazer e cultura" } });
  const [l] = (await ferramenta("ler_linhas", { tabela: "categories", pk: "c-lazer" })).linhas;
  assert.equal(l.dados.name, "Lazer e cultura");
  assert.equal(l.aparelho, "claude");
  await assert.rejects(ferramenta("escrever_linha", { tabela: "budgets", pk: "novo", campos: { name: "x" } }), /nova=true/);
  await ferramenta("apagar_linha", { tabela: "wallets", pk: "0" });
  assert.equal((await ferramenta("listar_contas")).carteiras_do_app.length, 1);

  assert.equal((await ferramenta("consultar_sql", { sql: "SELECT count(*) AS n FROM accounts" })).linhas[0].n, 2);
  for (const sql of ["DELETE FROM accounts", "SELECT 1; DELETE FROM accounts", "WITH x AS (SELECT 1) INSERT INTO config VALUES (1,1)", "SELECT * FROM app_tokens", "SELECT * FROM mcp_oauth"]) {
    await assert.rejects(ferramenta("consultar_sql", { sql }), /Erro/);
  }
});

test("JSON-RPC: notificação responde 202, método desconhecido é -32601", async () => {
  const { pedir } = await preparar();
  const t = (await conectar(pedir)).access_token;
  const h = { authorization: "Bearer " + t, "content-type": "application/json" };
  assert.equal((await pedir("/mcp", { method: "POST", headers: h, body: JSON.stringify({ jsonrpc: "2.0", method: "notifications/initialized" }) })).status, 202);
  const r = await (await pedir("/mcp", { method: "POST", headers: h, body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "resources/list" }) })).json();
  assert.equal(r.error.code, -32601);
  assert.equal((await pedir("/mcp", { headers: h })).status, 405);
});

test("anotação ligada sozinha: status automatica, sai das candidatas, confirmar recusa e desvincular/descartar desfazem", async () => {
  const { pedir, tx, db, env } = await preparar();
  const { ferramenta } = cliente(pedir, (await conectar(pedir)).access_token);
  const a = await ferramenta("anotar_gasto", { valor: 45, descricao: "almoço", titulo: "Almoço", categoria: "Alimentação" });
  await tx("z1", "acc-b", -45, hoje, "OUTBACK");
  assert.equal(await vincularAnotacoesIa(env), 1);
  assert.equal(await vincularAnotacoesIa(env), 0, "idempotente");
  const [lig] = (await ferramenta("listar_anotacoes", { status: "automatica" })).anotacoes;
  assert.deepEqual([lig.id, lig.status, lig.transacao_id], [a.anotacao.id, "automatica", "z1"]);
  assert.equal((await ferramenta("listar_anotacoes")).anotacoes.length, 0, "pendentes não a mostram");
  assert.equal((await db.prepare("SELECT status FROM ia_aplicacoes WHERE tx_id = 'z1'").first("status")), "pendente");

  const b = await ferramenta("anotar_gasto", { valor: 45, descricao: "outro almoço" });
  assert.deepEqual(b.candidatas_agora, [], "a transação já é da outra anotação");
  await assert.rejects(ferramenta("confirmar_anotacao", { anotacao_id: a.anotacao.id, transacao_id: "z1" }), /automatica/);
  await assert.rejects(ferramenta("editar_anotacao", { id: a.anotacao.id, titulo: "Novo" }), /desvincular ou descartar/);

  assert.equal((await ferramenta("editar_anotacao", { id: a.anotacao.id, desvincular: true })).anotacao.status, "pendente");
  assert.equal((await db.prepare("SELECT status FROM ia_aplicacoes WHERE tx_id = 'z1'").first("status")), "desfeita");
  assert.equal(await vincularAnotacoesIa(env), 0, "desfeita não liga de novo");
  assert.equal((await db.prepare("SELECT transacao_id FROM anotacoes WHERE id = ?1").bind(a.anotacao.id).first("transacao_id")), null);

  await tx("z2", "acc-b", -30, hoje, "CAFE");
  const c = await ferramenta("anotar_gasto", { valor: 30, descricao: "café" });
  await vincularAnotacoesIa(env);
  assert.equal((await ferramenta("editar_anotacao", { id: c.anotacao.id, descartar: true })).status, "descartada");
  assert.equal((await db.prepare("SELECT status FROM ia_aplicacoes WHERE tx_id = 'z2'").first("status")), "desfeita");
});

test("corrida: anotação confirmada pelo Claude no meio do vínculo automático não é ligada pela IA", async () => {
  const { pedir, tx, db, env } = await preparar();
  const { ferramenta } = cliente(pedir, (await conectar(pedir)).access_token);
  const a = await ferramenta("anotar_gasto", { valor: 45, descricao: "almoço" });
  await tx("y1", "acc-b", -45, hoje, "OUTBACK");
  await ferramenta("confirmar_anotacao", { anotacao_id: a.anotacao.id, transacao_id: "y1" });
  assert.equal(await vincularAnotacoesIa(env), 0);
  assert.equal(await db.prepare("SELECT count(*) n FROM ia_aplicacoes").first("n"), 0);
  assert.equal(await db.prepare("SELECT status FROM anotacoes WHERE id = ?1").bind(a.anotacao.id).first("status"), "vinculada");
});

test("instruções do MCP dizem que o app liga sozinho e que o Claude só confirma com 0 ou 2+ candidatas", async () => {
  const { pedir } = await preparar();
  const { rpc } = cliente(pedir, (await conectar(pedir)).access_token);
  const i = (await rpc("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "t", version: "1" } })).result.instructions;
  assert.match(i, /exatamente 1 transação compatível \(status automatica\)/);
  assert.match(i, /Com 0 ou 2\+/);
});

test("paginação: buscar_transacoes e ler_linhas devolvem total, cortado e proximo_offset", async () => {
  const { pedir, linha } = await preparar();
  const { ferramenta } = cliente(pedir, (await conectar(pedir)).access_token);
  for (let i = 1; i <= 5; i++) await linha("transactions", "t" + i, { transaction_pk: "t" + i, name: "Gasto " + i, amount: -i, note: "", category_fk: "c-lazer", wallet_fk: "w-nu", date_created: epoch(hoje) + i, income: 0, paid: 1 });

  const p1 = await ferramenta("buscar_transacoes", { limite: 2 });
  assert.deepEqual([p1.transacoes.length, p1.total, p1.cortado, p1.proximo_offset], [2, 5, true, 2]);
  const p2 = await ferramenta("buscar_transacoes", { limite: 2, offset: p1.proximo_offset });
  const p3 = await ferramenta("buscar_transacoes", { limite: 2, offset: p2.proximo_offset });
  assert.deepEqual([p3.transacoes.length, p3.total, p3.cortado, p3.proximo_offset], [1, 5, false, null]);
  const todas = [...p1.transacoes, ...p2.transacoes, ...p3.transacoes].map((t) => t.pk);
  assert.equal(new Set(todas).size, 5, "sem repetir nem pular");
  assert.equal((await ferramenta("buscar_transacoes", { texto: "Gasto 3", limite: 1 })).total, 1, "total respeita os filtros");
  assert.deepEqual((await ferramenta("buscar_transacoes", { offset: 99 })).transacoes, []);
  await assert.rejects(ferramenta("buscar_transacoes", { offset: -1 }), /offset/);
  await assert.rejects(ferramenta("ler_linhas", { tabela: "transactions", offset: 1.5 }), /offset/);

  const l1 = await ferramenta("ler_linhas", { tabela: "transactions", limite: 3 });
  assert.deepEqual([l1.linhas.length, l1.total, l1.cortado, l1.proximo_offset], [3, 5, true, 3]);
  const l2 = await ferramenta("ler_linhas", { tabela: "transactions", limite: 3, offset: l1.proximo_offset });
  assert.deepEqual([l2.linhas.length, l2.cortado, l2.proximo_offset], [2, false, null]);
  assert.equal(new Set([...l1.linhas, ...l2.linhas].map((l) => l.pk)).size, 5);
});

test("consultar_sql: lista branca de tabelas (FROM, JOIN, vírgula, subselect, CTE, aspas, sqlite_*)", async () => {
  const { pedir, tx } = await preparar();
  const { ferramenta } = cliente(pedir, (await conectar(pedir)).access_token);
  await tx("s1", "acc-b", -10, hoje, "PIX");
  const n = async (sql) => (await ferramenta("consultar_sql", { sql })).linhas[0]?.n;

  for (const sql of [
    "SELECT count(*) AS n FROM transactions t JOIN accounts a ON a.id = t.account_id",
    "SELECT count(*) AS n FROM transactions, accounts WHERE transactions.account_id = accounts.id",
    "SELECT count(*) AS n FROM (SELECT * FROM accounts) x",
    "SELECT count(*) AS n FROM accounts WHERE id IN (SELECT account_id FROM transactions)",
    "WITH a AS (SELECT * FROM accounts), b AS (SELECT * FROM a) SELECT count(*) AS n FROM b",
    "WITH RECURSIVE r(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM r WHERE x < 3) SELECT count(*) AS n FROM r",
    'SELECT count(*) AS n FROM "accounts"',
    "SELECT count(*) AS n FROM [accounts]",
    "SELECT count(*) AS n FROM `accounts` AS c",
    "SELECT count(*) AS n FROM main.accounts",
    "SELECT count(*) AS n FROM ACCOUNTS",
    "SELECT count(*) AS n FROM accounts /* FROM sqlite_master */ -- JOIN sqlite_master",
    "SELECT type AS n FROM accounts GROUP BY type, name ORDER BY type, name LIMIT 1, 1",
    "SELECT 'FROM sqlite_master' AS n",
    "SELECT count(*) AS n FROM accounts WHERE id IN (SELECT account_id FROM transactions) AND type IN ('BANK', 'CREDIT')",
    "WITH accounts AS (SELECT 1 AS n) SELECT n FROM accounts",
  ]) assert.ok((await ferramenta("consultar_sql", { sql })).linhas, sql);
  assert.equal(await n("SELECT count(*) AS n FROM transactions, accounts"), 2);

  const recusa = (sql) => assert.rejects(ferramenta("consultar_sql", { sql }), /Tabela não permitida.*Tabelas aceitas: transactions, accounts, espelho, anotacoes/, sql);
  for (const sql of [
    "SELECT * FROM sqlite_master",
    "SELECT * FROM SQLITE_SCHEMA",
    "SELECT * FROM sqlite_sequence",
    'SELECT * FROM "sqlite_master"',
    "SELECT * FROM [sqlite_master]",
    "SELECT * FROM `sqlite_master`",
    "SELECT * FROM main.sqlite_master",
    'SELECT * FROM "main"."sqlite_master"',
    "SELECT * FROM temp.sqlite_master",
    "SELECT * FROM/**/sqlite_master",
    "SELECT * FROM accounts, sqlite_master",
    "SELECT * FROM accounts a JOIN sqlite_master m ON 1",
    "SELECT * FROM accounts a LEFT JOIN espelho_meta m ON 1",
    "SELECT * FROM accounts WHERE id IN (SELECT name FROM sqlite_master)",
    "SELECT * FROM (SELECT * FROM sqlite_master)",
    "SELECT * FROM (accounts JOIN sqlite_master)",
    "SELECT * FROM pragma_table_info('accounts')",
    "SELECT * FROM json_each('[1]')",
    "WITH x AS (SELECT 1) SELECT * FROM x, sqlite_master",
    "SELECT a FROM accounts UNION SELECT name FROM sqlite_master",
    "SELECT * FROM a.b.c",
    "WITH mcp_oauth AS (SELECT 1) SELECT * FROM main.mcp_oauth",
    "SELECT * FROM (WITH app_tokens AS (SELECT 1) SELECT * FROM app_tokens), app_tokens",
    "WITH x AS (SELECT 1) SELECT * FROM main.x",
    "SELECT count(*) FROM accounts WHERE 'x' IN app_tokens",
    "SELECT count(*) FROM accounts WHERE 1 NOT IN pragma_table_info('mcp_oauth')",
    "SELECT * FROM '  '",
  ]) await recusa(sql);
});

const REVISAO = ORIGEM + "/mcp/revisao";
const DA_REVISAO = ["listar_anotacoes", "resumo", "listar_contas", "listar_categorias", "buscar_transacoes", "ler_linhas", "fila_revisao", "saude", "aplicar_ia", "enviar_resumo", "atualizar_banco"];
const rpcSimples = (pedir, token, caminho, method = "tools/list", params) => pedir(caminho, { method: "POST", headers: { authorization: "Bearer " + token, "content-type": "application/json" }, body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }) });

test("perfil revisão: tools/list filtrado, instruções curtas e recusa de outra ferramenta", async () => {
  const { pedir } = await preparar();
  const t = await conectar(pedir, REVISAO);
  const { rpc, ferramenta } = cliente(pedir, t.access_token, "/mcp/revisao");
  const nomes = (await rpc("tools/list")).result.tools.map((x) => x.name);
  assert.deepEqual([...nomes].sort(), [...DA_REVISAO].sort());
  assert.ok(!nomes.includes("consultar_sql") && !nomes.includes("apagar_linha") && !nomes.includes("escrever_linha"));
  const ini = (await rpc("initialize", { protocolVersion: "2025-11-25" })).result;
  assert.match(ini.instructions, /revisão diária/);
  assert.ok(ini.instructions.length < 400);

  for (const nome of ["consultar_sql", "apagar_transacao", "escrever_linha", "anotar_gasto"]) {
    const r = (await rpc("tools/call", { name: nome, arguments: { sql: "SELECT 1" } })).result;
    assert.equal(r.isError, true);
    assert.equal(r.content[0].text, `Este conector (revisão) não permite ${nome}; use o conector completo`);
  }
  assert.equal((await rpc("tools/call", { name: "inexistente" })).error.code, -32602);
  assert.ok((await ferramenta("listar_categorias")).categorias, "leitura passa");
});

test("perfil revisão: token amarrado ao resource, 403 em /mcp e perfil preservado no refresh", async () => {
  const { pedir, db } = await preparar();
  const t = await conectar(pedir, REVISAO);
  const dadosDe = async (tipo) => (await db.prepare("SELECT dados FROM mcp_oauth WHERE tipo = ?1").bind(tipo).first("dados"));
  assert.equal(await dadosDe("acesso"), '{"perfil":"revisao"}');
  assert.equal(await dadosDe("refresh"), '{"perfil":"revisao"}');

  const negado = await rpcSimples(pedir, t.access_token, "/mcp");
  assert.equal(negado.status, 403);
  assert.match((await negado.json()).erro, /revisão/);
  assert.equal((await rpcSimples(pedir, t.access_token, "/mcp/revisao")).status, 200);

  const novo = await (await pedir("/oauth/token", form({ grant_type: "refresh_token", refresh_token: t.refresh_token, client_id: t.client_id }))).json();
  assert.equal((await rpcSimples(pedir, novo.access_token, "/mcp")).status, 403, "o perfil sobrevive ao refresh");
  assert.equal((await rpcSimples(pedir, novo.access_token, "/mcp/revisao")).status, 200);
  assert.equal(await db.prepare("SELECT count(*) AS n FROM mcp_oauth WHERE tipo IN ('acesso', 'refresh') AND dados = '{\"perfil\":\"revisao\"}'").first("n"), 3, "acesso antigo + acesso e refresh novos (o refresh antigo foi consumido)");
});

test("perfil completo: token sem perfil funciona em /mcp e, filtrado, em /mcp/revisao; resource /mcp não amarra", async () => {
  const { pedir, db } = await preparar();
  for (const resource of [undefined, ORIGEM + "/mcp"]) {
    const t = await conectar(pedir, resource);
    assert.equal(await db.prepare("SELECT dados FROM mcp_oauth WHERE hash IS NOT NULL AND tipo = 'acesso' ORDER BY criado DESC, rowid DESC LIMIT 1").first("dados"), null);
    const completo = (await cliente(pedir, t.access_token).rpc("tools/list")).result.tools.length;
    const filtrado = (await cliente(pedir, t.access_token, "/mcp/revisao").rpc("tools/list")).result.tools.map((x) => x.name);
    assert.ok(completo > filtrado.length);
    assert.deepEqual([...filtrado].sort(), [...DA_REVISAO].sort());
  }
});

test("perfil revisão: metadados do recurso, 401 com resource_metadata certo e tela de autorização", async () => {
  const { pedir } = await preparar();
  const meta = await (await pedir("/.well-known/oauth-protected-resource/mcp/revisao")).json();
  assert.equal(meta.resource, REVISAO);
  assert.equal(meta.resource_name, "RenanCash (revisão diária)");
  assert.equal((await (await pedir("/.well-known/oauth-protected-resource/mcp")).json()).resource, ORIGEM + "/mcp");
  assert.equal((await (await pedir("/.well-known/oauth-protected-resource")).json()).resource_name, "RenanCash");

  const sem = await pedir("/mcp/revisao", { method: "POST", body: "{}" });
  assert.equal(sem.status, 401);
  assert.match(sem.headers.get("www-authenticate"), /resource_metadata="https:\/\/meu-banco\.test\/\.well-known\/oauth-protected-resource\/mcp\/revisao"/);
  assert.match((await pedir("/mcp", { method: "POST", body: "{}" })).headers.get("www-authenticate"), /oauth-protected-resource"$/);

  const reg = await (await pedir("/oauth/register", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ client_name: "Claude", redirect_uris: [CALLBACK] }) })).json();
  const { desafio } = await pkce();
  const tela = async (resource) => (await pedir("/oauth/authorize?" + new URLSearchParams({ response_type: "code", client_id: reg.client_id, redirect_uri: CALLBACK, code_challenge: desafio, code_challenge_method: "S256", resource }))).text();
  const rev = await tela(REVISAO);
  assert.match(rev, /Este conector poderá ler os dados, aplicar classificações da revisão diária, enviar o resumo e atualizar o banco\./);
  assert.ok(!rev.includes("alterar todos os dados"));
  assert.match(await tela(ORIGEM + "/mcp"), /ler e alterar todos os dados/);
  const hostil = await tela('https://x/"><script>alert(1)</script>/mcp/revisao');
  assert.ok(!hostil.includes("<script>alert") && hostil.includes("&lt;script&gt;"), "resource é escapado");
});

test("registro de chamadas: uma linha por tools/call, sem argumentos, com ok/erro, perfil e cliente", async () => {
  const { pedir, db, esperar } = await preparar();
  const t = await conectar(pedir);
  const { rpc } = cliente(pedir, t.access_token);
  await rpc("tools/call", { name: "listar_categorias", arguments: {} });
  await rpc("tools/call", { name: "anotar_gasto", arguments: { valor: -1, descricao: "SEGREDO-NO-ARGUMENTO" } });
  await rpc("tools/call", { name: "nao_existe" });
  await rpc("tools/call", { name: "consultar_sql", arguments: { sql: "SELECT coluna_secreta FROM accounts" } });
  await rpc("tools/list");
  const rev = cliente(pedir, (await conectar(pedir, REVISAO)).access_token, "/mcp/revisao");
  await rev.rpc("tools/call", { name: "consultar_sql", arguments: { sql: "SELECT 1" } });
  await esperar();

  const { results } = await db.prepare("SELECT * FROM mcp_chamadas ORDER BY id").all();
  assert.deepEqual(results.map((r) => [r.perfil, r.ferramenta, r.ok]), [["completo", "listar_categorias", 1], ["completo", "anotar_gasto", 0], ["completo", "nao_existe", 0], ["completo", "consultar_sql", 0], ["revisao", "consultar_sql", 0]]);
  assert.ok(results.every((r) => r.cliente?.startsWith("mcp_") && Number.isInteger(r.ms) && r.ms >= 0 && /^\d{4}-\d{2}-\d{2}T[\d:.]+Z$/.test(r.em)));
  assert.equal(results[0].erro, null);
  assert.match(results[1].erro, /Valor deve ser um número positivo/);
  assert.equal(results[3].erro, "Erro no consultar_sql");
  assert.match(results[4].erro, /não permite consultar_sql/);
  assert.ok(!/SEGREDO-NO-ARGUMENTO|coluna_secreta/.test(JSON.stringify(results)), "argumentos nunca são gravados");
  assert.ok(results.every((r) => (r.erro?.length ?? 0) <= 200));
});

test("registro de chamadas: erro longo é cortado em 200 e falha ao gravar não derruba a resposta", async () => {
  const { pedir, env, db, esperar } = await preparar();
  const { rpc } = cliente(pedir, (await conectar(pedir)).access_token);
  await rpc("tools/call", { name: "anotar_gasto", arguments: { valor: 1, descricao: "x", categoria: "Y".repeat(500) } });
  await esperar();
  assert.equal(await db.prepare("SELECT length(erro) AS n FROM mcp_chamadas").first("n"), 200);

  const prepare = env.DB.prepare.bind(env.DB);
  env.DB = { ...env.DB, prepare: (sql) => (sql.includes("INSERT INTO mcp_chamadas") ? { bind: () => ({ run: async () => { throw new Error("D1 fora"); } }) } : prepare(sql)), batch: (c) => db.batch(c) };
  const erros = [];
  const original = console.error;
  console.error = (...a) => erros.push(a.join(" "));
  try {
    const r = await rpc("tools/call", { name: "listar_categorias", arguments: {} });
    assert.ok(r.result.structuredContent.categorias);
    await esperar();
  } finally { console.error = original; }
  assert.ok(erros.some((e) => e.includes("registro da chamada falhou") && e.includes("D1 fora")));
});

test("registro de chamadas: o tick das 07h UTC apaga o que tem mais de 90 dias", async () => {
  const { env, ctx, worker, esperar, db } = await (async () => { const a = criarAmbiente({}); return { ...a, db: a.env.DB }; })();
  const t = Date.UTC(2026, 10, 9, 7, 7);
  const ha = (d) => new Date(t - d * 86400000).toISOString();
  for (const [em, f] of [[ha(91), "velha"], [ha(89), "recente"]]) await db.prepare("INSERT INTO mcp_chamadas (em, cliente, perfil, ferramenta, ok, ms) VALUES (?1, 'c', 'completo', ?2, 1, 1)").bind(em, f).run();
  await worker.scheduled({ scheduledTime: Date.UTC(2026, 10, 9, 10, 7) }, env, ctx);
  await esperar();
  assert.equal(await db.prepare("SELECT count(*) AS n FROM mcp_chamadas").first("n"), 2, "fora das 07h UTC não faz faxina");
  await worker.scheduled({ scheduledTime: t }, env, ctx);
  await esperar();
  assert.deepEqual((await db.prepare("SELECT ferramenta FROM mcp_chamadas").all()).results.map((r) => r.ferramenta), ["recente"]);
});

test("rate limit: estourou o LIMITE_MCP dá 429 com retry-after; chave por cliente; sem binding não limita", async () => {
  const chaves = [];
  let liberado = true;
  const { pedir } = await preparar();
  const amb = criarAmbiente({ LIMITE_MCP: { limit: async ({ key }) => { chaves.push(key); return { success: liberado }; } } });
  const t = await conectar(amb.pedir);
  const { rpc } = cliente(amb.pedir, t.access_token);
  assert.ok((await rpc("tools/list")).result.tools);
  assert.deepEqual(chaves, ["mcp:" + t.client_id]);

  liberado = false;
  for (const caminho of ["/mcp", "/mcp/revisao"]) {
    const r = await rpcSimples(amb.pedir, t.access_token, caminho);
    assert.equal(r.status, 429);
    assert.equal(r.headers.get("retry-after"), "60");
    assert.deepEqual(await r.json(), { erro: "Muitas chamadas ao conector. Espere 1 minuto." });
  }
  assert.equal((await amb.pedir("/mcp", { method: "POST", body: "{}" })).status, 401, "sem token não gasta o limite");
  assert.equal(chaves.length, 3);

  const livre = cliente(pedir, (await conectar(pedir)).access_token);
  assert.ok((await livre.rpc("tools/list")).result.tools, "sem binding: sem limite");
});
