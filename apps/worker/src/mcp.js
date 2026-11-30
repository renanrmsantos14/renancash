// Servidor MCP (Streamable HTTP, respostas JSON, sem sessão) para o claude.ai controlar o RenanCash.
// Escrita sempre pelo espelho (mesmo LWW e aviso em tempo real do app), como o aparelho "claude".
// Anotações: o Renan conta um gasto ao Claude antes de o banco lançar; quando a transação chega, o Claude mostra as candidatas
// e, com a confirmação, grava título, categoria e nota na transação `mb:<id>` como uma edição feita no app.
import { TABELAS_ESPELHO } from "@meu-banco/core";
import { gravar as gravarEspelho, editadaNoApp, ErroGravacao, linhasDe, espelhoPronto } from "./espelho.js";
import { agoraS, agoraTs, diaSP as DIA, hojeSP } from "./app.js";
import { desfazerIa, configIa } from "./iaAuto.js";
import { paraClassificar, paraRevisar, aplicarClaude, enviarResumo, MAX_ITENS, MAX_TITULO_RESUMO, MAX_TEXTO_RESUMO } from "./revisaoClaude.js";
import { lerSaude } from "./saude.js";
import { candidatas } from "./anotacoes.js";
import { somarDias } from "./ciclo.js";

const APARELHO = "claude";
const VERSOES = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"];
const MAX_LINHAS_SQL = 200;
export const TABELAS_SQL = ["transactions", "accounts", "espelho", "anotacoes", "snapshots", "sync_log", "notificacoes", "ia_aplicacoes", "ia_memoria", "saude_ia", "transacoes_removidas", "registros", "pluggy_items", "config"];
const SQL_PROIBIDO = /\b(insert|update|delete|drop|alter|create|attach|detach|pragma|vacuum|reindex|analyze|replace\s+into)\b/i;

const dataDe = (s) => (s == null ? null : DIA.format(new Date(Number(s) * 1000)));
const epochDe = (data) => Math.floor(Date.parse(data + "T00:00:00-03:00") / 1000); // meia-noite em Brasília, como o app grava
const DATA = /^\d{4}-\d{2}-\d{2}$/;
const chave = (s) => String(s ?? "").normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().trim();
const reais = (v) => Math.round(Number(v) * 100) / 100;
const limite = (v, padrao, max) => Math.min(Math.max(Number(v) || padrao, 1), max);
const deslocamento = (v) => (v == null ? 0 : Number.isInteger(v) && v >= 0 ? v : falhar("offset deve ser um inteiro >= 0"));
// Campos de paginação: `cortado` diz se há mais; `proximo_offset` é o offset da próxima chamada (null quando acabou).
const pagina = (offset, n, total) => {
  const prox = offset + n;
  return { total, cortado: prox < total, proximo_offset: prox < total ? prox : null };
};

class ErroFerramenta extends ErroGravacao {}
const gravar = (c, linhas) => gravarEspelho(c, linhas, APARELHO);
const falhar = (msg) => { throw new ErroFerramenta(msg); };

// ---------- Leitura do espelho ----------

async function linhaDe(db, tabela, pk) {
  const r = await db.prepare("SELECT dados, deleted_at FROM espelho WHERE tabela = ?1 AND pk = ?2").bind(tabela, pk).first();
  return r && { dados: r.dados == null ? null : JSON.parse(r.dados), deleted_at: r.deleted_at };
}

async function catalogo(db) {
  const [categorias, carteiras] = await Promise.all([linhasDe(db, "categories"), linhasDe(db, "wallets")]);
  return { categorias, carteiras, cat: new Map(categorias.map((c) => [c.pk, c])), cart: new Map(carteiras.map((w) => [w.pk, w])) };
}
const nomeCat = (cat, pk) => (pk ? cat.cat.get(pk)?.name ?? pk : null);
const viva = (l, msg) => (l && !l.deleted_at ? l : falhar(msg));

// Categoria por nome ou pk. Subcategoria sem categoria leva a categoria-mãe junto.
function resolverCategoria(cat, categoria, subcategoria) {
  const achar = (texto, filtro) => {
    const t = chave(texto);
    return cat.categorias.find((c) => !c.archived && filtro(c) && (c.pk === texto || chave(c.name) === t));
  };
  let principal = null;
  let sub;
  if (categoria) {
    principal = achar(categoria, (c) => !c.main_category_pk) || achar(categoria, () => true);
    if (!principal) falhar(`Categoria "${categoria}" não existe. Categorias: ${cat.categorias.filter((c) => !c.main_category_pk && !c.archived).map((c) => c.name).join(", ")}`);
    if (principal.main_category_pk) { sub = principal; principal = cat.cat.get(principal.main_category_pk); }
  }
  if (subcategoria) {
    sub = achar(subcategoria, (c) => c.main_category_pk && (!principal || c.main_category_pk === principal.pk));
    if (!sub) falhar(`Subcategoria "${subcategoria}" não existe${principal ? ` em ${principal.name}` : ""}. Opções: ${cat.categorias.filter((c) => c.main_category_pk && (!principal || c.main_category_pk === principal.pk)).map((c) => c.name).join(", ") || "nenhuma"}`);
    principal ??= cat.cat.get(sub.main_category_pk);
  }
  return { categoria: principal?.pk ?? null, subcategoria: sub ? sub.pk : principal ? null : undefined };
}

function resolverCarteira(cat, nome) {
  const t = chave(nome);
  const w = cat.carteiras.find((c) => c.pk === nome || chave(c.name) === t) || cat.carteiras.find((c) => chave(c.name).includes(t));
  return w || falhar(`Carteira "${nome}" não existe. Carteiras: ${cat.carteiras.map((c) => c.name).join(", ")}`);
}

function transacaoLegivel(pk, d, cat, banco) {
  return {
    pk, data: dataDe(d.date_created), titulo: d.name, valor: d.amount, receita: !!d.income,
    categoria: nomeCat(cat, d.category_fk), subcategoria: nomeCat(cat, d.sub_category_fk),
    carteira: cat.cart.get(d.wallet_fk)?.name ?? d.wallet_fk, nota: d.note || null, pago: d.paid == null ? null : !!d.paid,
    editada_no_app: editadaNoApp(d),
    ...(banco?.description ? { texto_do_banco: banco.description, estabelecimento: banco.merchant || banco.contraparte || null, conta_banco: banco.conta } : {}),
  };
}

// ---------- Anotações ----------

const anotacaoLegivel = (a, cat) => ({
  id: a.id, status: a.status, valor: a.valor, data: a.data, receita: !!a.receita, descricao: a.descricao, titulo: a.titulo,
  categoria: nomeCat(cat, a.categoria), subcategoria: nomeCat(cat, a.subcategoria),
  nota: a.nota, conta: a.conta, transacao_id: a.transacao_id, criada: a.criada,
});

const lerAnotacao = (db, id) => db.prepare("SELECT * FROM anotacoes WHERE id = ?1").bind(id).first();

function patchDaAnotacao(a) {
  const d = { name: a.titulo || a.descricao, date_time_modified: agoraS() };
  if (a.categoria) { d.category_fk = a.categoria; d.sub_category_fk = a.subcategoria ?? null; }
  if (a.nota) d.note = a.nota;
  return d;
}

// Vinculada cuja transação já está no app vira edição da linha `mb:<id>`. Roda quando o app grava `mb:` no espelho,
// ao confirmar e ao listar anotações (rede de segurança se o gancho do espelho falhar).
export async function aplicarVinculadas(env, ctx) {
  const db = env.DB;
  const { results } = await db.prepare(
    "SELECT a.* FROM anotacoes a JOIN espelho e ON e.tabela = 'transactions' AND e.pk = 'mb:' || a.transacao_id AND e.deleted_at IS NULL WHERE a.status = 'vinculada'"
  ).all();
  if (!results.length) return 0;
  await gravar({ env, ctx }, results.map((a) => ({ tabela: "transactions", pk: "mb:" + a.transacao_id, dados: patchDaAnotacao(a) })));
  const ts = agoraTs();
  await db.batch(results.map((a) => db.prepare("UPDATE anotacoes SET status = 'aplicada', atualizada = ?1 WHERE id = ?2 AND status = 'vinculada'").bind(ts, a.id)));
  return results.length;
}

// Alerta (push) quando uma anotação pendente ganha transação compatível: o Renan confirma com o Claude.
export async function alertasAnotacoes(db) {
  const { results } = await db.prepare("SELECT * FROM anotacoes WHERE status = 'pendente' AND data >= ?1").bind(somarDias(hojeSP(), -30)).all();
  const alertas = [];
  for (const a of results) {
    const c = await candidatas(db, a);
    if (c.length) alertas.push({ chave: `anotacao:${a.id}`, titulo: "Gasto anotado chegou do banco", corpo: `${a.descricao} (R$ ${a.valor.toFixed(2).replace(".", ",")}): confirme com o Claude.` });
  }
  return alertas;
}

// ---------- Ferramentas ----------

const s = (type, description, extra = {}) => ({ type, description, ...extra });
const obj = (properties, required = []) => ({ type: "object", properties, required, additionalProperties: false });
// Os 4 hints sempre explícitos (o cliente não deve assumir o padrão da spec, que é destrutivo e não idempotente).
const dicas = (readOnlyHint, destructiveHint, idempotentHint, openWorldHint = false) => ({ readOnlyHint, destructiveHint, idempotentHint, openWorldHint });
const LEITURA = dicas(true, false, true);
const CRIA = dicas(false, false, false); // cada chamada cria algo novo
const EDITA = dicas(false, true, true); // sobrescreve campos; repetir com os mesmos valores dá o mesmo estado
const APAGA = dicas(false, true, true);

const FERRAMENTAS = [
  {
    name: "anotar_gasto",
    title: "Anotar gasto",
    description: "Guarda um gasto (ou recebimento) que o Renan contou antes de o banco lançar. Quando a transação chegar (até ~24 h depois), ela aparece como candidata em listar_anotacoes e só é aplicada com confirmar_anotacao. Já devolve candidatas se o banco já lançou. Data padrão: hoje (America/Sao_Paulo).",
    inputSchema: obj({
      valor: s("number", "Valor em reais, positivo (ex.: 42.9)"),
      descricao: s("string", "O que foi, nas palavras do Renan (ex.: 'almoço com o time no Outback')"),
      data: s("string", "AAAA-MM-DD do gasto; padrão hoje"),
      titulo: s("string", "Título que a transação deve ter no app; padrão = descricao"),
      categoria: s("string", "Nome da categoria do app (use listar_categorias)"),
      subcategoria: s("string", "Nome da subcategoria"),
      nota: s("string", "Nota que vai na transação"),
      conta: s("string", "Cartão ou conta usada, se o Renan disse (só ajuda a escolher a candidata)"),
      receita: s("boolean", "true se for dinheiro recebido (padrão false = gasto)"),
    }, ["valor", "descricao"]),
    annotations: CRIA,
  },
  {
    name: "listar_anotacoes",
    title: "Listar anotações",
    description: "Lista anotações. As pendentes vêm com as transações do banco compatíveis (valor e data). Mostre as candidatas ao Renan e confirme antes de chamar confirmar_anotacao. 'automatica' = o app ligou sozinho (1 transação compatível) e aplica/aplicou; o Renan pode desfazer em Feito pela IA.",
    inputSchema: obj({ status: s("string", "pendente (padrão), vinculada, automatica, aplicada, descartada ou todas", { enum: ["pendente", "vinculada", "automatica", "aplicada", "descartada", "todas"] }), limite: s("integer", "Máximo (padrão 30)") }),
    // Leitura para o cliente: só termina vínculos que o Renan já confirmou (aplicarVinculadas), sem decisão nova.
    annotations: LEITURA,
  },
  {
    name: "confirmar_anotacao",
    title: "Confirmar anotação",
    description: "Liga a anotação a uma transação do banco (transacao_id de listar_anotacoes) e grava título, categoria e nota nela. Se o app ainda não importou a transação, fica 'vinculada' e é aplicada sozinha quando chegar. Só chame depois de o Renan confirmar.",
    inputSchema: obj({ anotacao_id: s("string", "Id da anotação"), transacao_id: s("string", "Id da transação do banco") }, ["anotacao_id", "transacao_id"]),
    annotations: EDITA,
  },
  {
    name: "editar_anotacao",
    title: "Editar ou descartar anotação",
    description: "Corrige campos de uma anotação pendente/vinculada, volta uma vinculada (ou ligada sozinha pelo app) para pendente (desvincular) ou descarta. Numa ligada sozinha, desvincular e descartar desfazem a aplicação.",
    inputSchema: obj({
      id: s("string", "Id da anotação"), valor: s("number", "Valor"), data: s("string", "AAAA-MM-DD"), descricao: s("string", "Descrição"),
      titulo: s("string", "Título"), categoria: s("string", "Categoria ('' remove)"), subcategoria: s("string", "Subcategoria"), nota: s("string", "Nota"),
      conta: s("string", "Conta"), receita: s("boolean", "Recebimento"), desvincular: s("boolean", "Volta para pendente"), descartar: s("boolean", "Descarta a anotação"),
    }, ["id"]),
    annotations: EDITA,
  },
  {
    name: "resumo",
    title: "Resumo do ciclo",
    description: "Resumo do ciclo atual (salário a salário): quanto já foi gasto, quanto sobra, limite diário e itens na fila Para revisar.",
    inputSchema: obj({}),
    annotations: LEITURA,
  },
  {
    name: "listar_contas",
    title: "Contas e saldos",
    description: "Contas e cartões do banco (saldo, limite, vencimento) e as carteiras do app.",
    inputSchema: obj({}),
    annotations: LEITURA,
  },
  {
    name: "listar_categorias",
    title: "Categorias",
    description: "Categorias do app com as subcategorias.",
    inputSchema: obj({}),
    annotations: LEITURA,
  },
  {
    name: "buscar_transacoes",
    title: "Buscar transações",
    description: "Transações do app (como aparecem nele), mais recentes primeiro. Valor negativo = saída. pk 'mb:<id>' = veio do banco. Devolve total, cortado e proximo_offset: se cortado, chame de novo com offset = proximo_offset.",
    inputSchema: obj({
      de: s("string", "AAAA-MM-DD inicial (padrão: 30 dias atrás)"), ate: s("string", "AAAA-MM-DD final (padrão: hoje)"),
      texto: s("string", "Busca no título, nota e texto do banco"), categoria: s("string", "Nome da categoria ou subcategoria"),
      carteira: s("string", "Nome da carteira"), valor_min: s("number", "Valor absoluto mínimo"), valor_max: s("number", "Valor absoluto máximo"),
      limite: s("integer", "Máximo (padrão 50, até 300)"), offset: s("integer", "Quantas transações pular (padrão 0); use o proximo_offset da resposta anterior", { minimum: 0 }),
    }),
    annotations: LEITURA,
  },
  {
    name: "editar_transacao",
    title: "Editar transação",
    description: "Muda título, categoria, subcategoria, nota, valor, data, carteira ou pago de uma transação do app (pk de buscar_transacoes). Aparece em todos os aparelhos na hora.",
    inputSchema: obj({
      pk: s("string", "pk da transação"), titulo: s("string", "Título"), categoria: s("string", "Categoria"), subcategoria: s("string", "Subcategoria ('' remove)"),
      nota: s("string", "Nota"), valor: s("number", "Valor com sinal (negativo = gasto)"), data: s("string", "AAAA-MM-DD"), carteira: s("string", "Carteira"), pago: s("boolean", "Pago"),
    }, ["pk"]),
    annotations: EDITA,
  },
  {
    name: "criar_transacao",
    title: "Criar lançamento manual",
    description: "Cria um lançamento manual no app (dinheiro em espécie, gasto fora dos bancos conectados). Gasto do banco não precisa: use anotar_gasto.",
    inputSchema: obj({
      titulo: s("string", "Título"), valor: s("number", "Valor positivo"), receita: s("boolean", "true = entrada (padrão gasto)"), data: s("string", "AAAA-MM-DD (padrão hoje)"),
      categoria: s("string", "Categoria"), subcategoria: s("string", "Subcategoria"), carteira: s("string", "Carteira"), nota: s("string", "Nota"), pago: s("boolean", "Pago (padrão true)"),
    }, ["titulo", "valor", "categoria", "carteira"]),
    annotations: CRIA,
  },
  {
    name: "apagar_transacao",
    title: "Apagar transação",
    description: "Apaga uma transação do app em todos os aparelhos (a do banco não volta). Confirme com o Renan antes.",
    inputSchema: obj({ pk: s("string", "pk da transação") }, ["pk"]),
    annotations: APAGA,
  },
  {
    name: "ler_linhas",
    title: "Ler tabela do app",
    description: `Linhas cruas do banco do app (JSON com os nomes de coluna do Drift). Tabelas: ${TABELAS_ESPELHO.join(", ")}. Use para orçamentos (budgets, category_budget_limits), metas (objectives), configurações (_config) e para ver o formato antes de escrever_linha. Devolve total, cortado e proximo_offset: se cortado, chame de novo com offset = proximo_offset.`,
    inputSchema: obj({ tabela: s("string", "Tabela", { enum: [...TABELAS_ESPELHO] }), pk: s("string", "pk de uma linha"), texto: s("string", "Filtro por texto no JSON"), limite: s("integer", "Máximo (padrão 50, até 500)"), offset: s("integer", "Quantas linhas pular (padrão 0); use o proximo_offset da resposta anterior", { minimum: 0 }), incluir_apagadas: s("boolean", "Inclui apagadas") }, ["tabela"]),
    annotations: LEITURA,
  },
  {
    name: "escrever_linha",
    title: "Escrever linha do app",
    description: "Altera campos de uma linha de qualquer tabela do app (merge: só os campos enviados mudam) ou cria uma linha nova com nova=true (mande todas as colunas, copiando o formato de uma linha existente). Datas são epoch em segundos.",
    inputSchema: obj({ tabela: s("string", "Tabela", { enum: [...TABELAS_ESPELHO] }), pk: s("string", "pk"), campos: s("object", "Colunas e valores"), nova: s("boolean", "Cria a linha se não existir") }, ["tabela", "pk", "campos"]),
    annotations: EDITA,
  },
  {
    name: "apagar_linha",
    title: "Apagar linha do app",
    description: "Apaga uma linha de qualquer tabela do app em todos os aparelhos. Confirme com o Renan antes.",
    inputSchema: obj({ tabela: s("string", "Tabela", { enum: [...TABELAS_ESPELHO] }), pk: s("string", "pk") }, ["tabela", "pk"]),
    annotations: APAGA,
  },
  {
    name: "consultar_sql",
    title: "Consulta SQL (leitura)",
    description: `SELECT no D1 (SQLite), só leitura, até 200 linhas. Só aceita as tabelas ${TABELAS_SQL.join(", ")} (e CTEs do próprio comando); qualquer outra, inclusive sqlite_*, é recusada. Tabelas úteis: transactions (do banco: id, account_id, date, description, amount, status, merchant, contraparte; em cartão gasto é positivo, em conta é negativo), accounts, espelho (tabela, pk, dados JSON, deleted_at: dados do app), anotacoes, snapshots, sync_log, notificacoes.`,
    inputSchema: obj({ sql: s("string", "Comando SELECT ou WITH") }, ["sql"]),
    annotations: LEITURA,
  },
  {
    name: "atualizar_banco",
    title: "Atualizar do banco",
    description: "Pede ao Pluggy os dados mais novos dos bancos e sincroniza (no máximo a cada 5 min).",
    inputSchema: obj({}),
    annotations: dicas(false, false, true, true), // fala com o Pluggy (mundo aberto); o limite de 5 min torna repetir inofensivo
  },
  {
    name: "fila_revisao",
    title: "Fila da revisão diária",
    description: "O que falta decidir: para_classificar (no app, sem categoria do Renan; com o palpite do Llama, se houver), para_revisar (Pix recebidos e as compras que podem devolver), outros_para_revisar (só para o resumo), anotacoes_pendentes (com candidatas) e se aplicar_ia está ligado.",
    inputSchema: obj({ dias: s("number", "Janela em dias (padrão 10, máximo 30)") }),
    annotations: LEITURA,
  },
  {
    name: "saude",
    title: "Saúde do RenanCash",
    description: "Resultado do último check diário (07h07): bancos (Pluggy), IA, espelho e cron, cada um com status ok/atencao/erro, causa e ação sugerida; batimento_em e atrasado dizem se o próprio check está em dia. Só leitura.",
    inputSchema: obj({}),
    annotations: LEITURA,
  },
  {
    name: "aplicar_ia",
    title: "Aplicar decisões da revisão diária",
    description: `Aplica só o que é certeza, como IA (aparece em "Feito pela IA" com Desfazer; nunca cria nem apaga; transação editada no app é recusada). Até ${MAX_ITENS} itens: classificar {tx_id, categoria, subcategoria?, titulo?}, anotacao {anotacao_id, tx_id} ou devolucao {tx_id do Pix recebido, reembolso_de = compra_id}. motivo obrigatório. Resultado item a item.`,
    inputSchema: obj({
      itens: {
        type: "array", maxItems: MAX_ITENS, description: "Decisões",
        items: obj({
          tipo: { type: "string", enum: ["classificar", "anotacao", "devolucao"] }, tx_id: s("string", "Id da transação do banco"),
          categoria: s("string", "Categoria do app (nome ou pk)"), subcategoria: s("string", "Subcategoria"), titulo: s("string", "Título curto no app"),
          anotacao_id: s("string", "Id da anotação"), reembolso_de: s("string", "compra_id que o Pix devolve"), motivo: s("string", "Por que é certeza (uma frase)"),
        }, ["tipo", "tx_id", "motivo"]),
      },
    }, ["itens"]),
    annotations: dicas(false, true, false), // muda dados existentes (com Desfazer); repetir aplica de novo
  },
  {
    name: "enviar_resumo",
    title: "Enviar resumo da revisão",
    description: `Push no celular do Renan (abre "Feito pela IA"). Uma vez por dia; das 22h às 7h sai às 7h. titulo até ${MAX_TITULO_RESUMO} e texto até ${MAX_TEXTO_RESUMO} caracteres.`,
    inputSchema: obj({ titulo: s("string", "Título"), texto: s("string", "O que foi feito e o que ficou para ele") }, ["titulo", "texto"]),
    annotations: dicas(false, false, true), // 1 por dia: o segundo envio é recusado
  },
];

// Lista branca do consultar_sql: toda fonte depois de FROM/JOIN (inclusive "a, b") tem de ser uma tabela permitida ou um CTE
// definido no próprio comando. Pega subselect, JOIN, aspas/colchetes/crases e o prefixo main.; `sqlite_*` e funções de tabela
// (pragma_*, json_each) caem por não estarem na lista. Quem manda é a lista, não uma lista de proibidos.
const ID = '"(?:[^"]|"")*"|`(?:[^`]|``)*`|\\[[^\\]]*\\]|[A-Za-z_][\\w$]*|\\d[\\w$]*';
const NOME = `(?:${ID})(?:\\s*\\.\\s*(?:${ID}))*`;
const TOKENS = new RegExp(`--[^\\n]*|/\\*[\\s\\S]*?(?:\\*/|$)|'(?:[^']|'')*'?|${NOME}|[(),]|\\S`, "g");
const CTE = new RegExp(`(?:\\bwith\\s+(?:recursive\\s+)?|,\\s*)(${NOME})\\s*(?:\\([^()]*\\))?\\s*as\\s*(?:not\\s+)?(?:materialized\\s*)?\\(`, "gi");
const FIM_DE_FONTES = new Set(["SELECT", "WHERE", "GROUP", "ORDER", "HAVING", "LIMIT", "OFFSET", "UNION", "INTERSECT", "EXCEPT", "WINDOW"]);
const semAspas = (id) => (/^["`\[]/.test(id) ? id.slice(1, -1).replace(/""/g, '"').replace(/``/g, "`") : id);
// { nome, qualificado }: `main.x` vira x com qualificado=true (CTE nunca tem esquema, então main.x é sempre a tabela real).
const nomeDaTabela = (token) => {
  const partes = (token.match(new RegExp(ID, "g")) || [token]).map(semAspas);
  if (partes.length === 2 && partes[0].toLowerCase() === "main") return { nome: partes[1].toLowerCase(), qualificado: true };
  return { nome: (partes.length === 1 ? partes[0] : token).toLowerCase(), qualificado: partes.length > 1 };
};

// existentes: nomes (minúsculos) das tabelas e views do banco. Um CTE com o nome de uma tabela real fora da lista é recusado: senão ele
// "liberaria" esse nome fora do próprio escopo (subselect irmão) ou pelo prefixo main.
function conferirTabelas(sql, existentes) {
  const tokens = [...sql.matchAll(TOKENS)].map((m) => m[0]).filter((x) => !/^(--|\/\*)/.test(x));
  const plano = tokens.map((x) => (x[0] === "'" ? "''" : x)).join(" ");
  const ctes = new Set([...plano.matchAll(CTE)].map((m) => nomeDaTabela(m[1]).nome));
  const recusar = (nome) => falhar(`Tabela não permitida no consultar_sql: ${nome}. Tabelas aceitas: ${TABELAS_SQL.join(", ")}${ctes.size ? " e os CTEs do comando" : ""}`);
  for (const nome of ctes) if (nome.startsWith("sqlite_") || (existentes.has(nome) && !TABELAS_SQL.includes(nome))) recusar(nome);
  const emFontes = [false]; // por nível de parêntese: estamos numa lista de fontes (FROM a, b JOIN c)?
  let espera = false;
  tokens.forEach((tk, i) => {
    const kw = /^[A-Za-z]+$/.test(tk) ? tk.toUpperCase() : null;
    const d = emFontes.length - 1;
    if (espera) {
      espera = false;
      if (tk === "(") {
        if (!["SELECT", "WITH", "VALUES"].includes(tokens[i + 1]?.toUpperCase())) recusar("(…) depois de FROM/JOIN");
      } else {
        const { nome, qualificado } = nomeDaTabela(tk);
        if (nome.startsWith("sqlite_") || !(TABELAS_SQL.includes(nome) || (!qualificado && ctes.has(nome)))) recusar(tk);
        return;
      }
    }
    if (tk === "(") emFontes.push(false);
    else if (tk === ")") { if (emFontes.length > 1) emFontes.pop(); }
    else if (kw === "FROM" && tokens[i - 1]?.toUpperCase() !== "DISTINCT") { emFontes[d] = true; espera = true; }
    else if (kw === "JOIN") { emFontes[d] = true; espera = true; }
    else if (kw === "IN" && tokens[i + 1] !== "(") espera = true; // `x IN tabela` e `x IN funcao_de_tabela(...)` leem uma fonte sem FROM
    else if (tk === "," && emFontes[d]) espera = true;
    else if (kw && FIM_DE_FONTES.has(kw)) emFontes[d] = false;
  });
}

const texto = (v) => (typeof v === "string" && v.trim() ? v.trim() : null);
function exigirData(d, padrao) {
  const v = d ?? padrao;
  if (!DATA.test(v || "") || new Date(v + "T12:00:00Z").toISOString().slice(0, 10) !== v) falhar("Data inválida (use AAAA-MM-DD): " + d);
  return v;
}
function exigirValor(v) {
  const n = Number(v);
  if (!Number.isFinite(n) || n <= 0) falhar("Valor deve ser um número positivo");
  return reais(n);
}

const EXECUTAR = {
  async anotar_gasto(a, c) {
    const db = c.env.DB;
    const cat = await catalogo(db);
    const r = resolverCategoria(cat, texto(a.categoria), texto(a.subcategoria));
    const ts = agoraTs();
    const an = {
      id: crypto.randomUUID(), valor: exigirValor(a.valor), data: exigirData(a.data, hojeSP()), receita: a.receita ? 1 : 0,
      descricao: texto(a.descricao) || falhar("descricao obrigatória"), titulo: texto(a.titulo), categoria: r.categoria, subcategoria: r.subcategoria ?? null,
      nota: texto(a.nota), conta: texto(a.conta),
    };
    await db.prepare("INSERT INTO anotacoes (id, valor, data, receita, descricao, titulo, categoria, subcategoria, nota, conta, status, criada, atualizada) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, 'pendente', ?11, ?11)")
      .bind(an.id, an.valor, an.data, an.receita, an.descricao, an.titulo, an.categoria, an.subcategoria, an.nota, an.conta, ts).run();
    return { anotacao: anotacaoLegivel({ ...an, status: "pendente", criada: ts }, cat), candidatas_agora: await candidatas(db, an) };
  },

  async listar_anotacoes(a, c) {
    const db = c.env.DB;
    const status = a.status || "pendente";
    const lim = limite(a.limite, 30, 200);
    // Falha ao aplicar não pode esconder a lista: as vinculadas ficam para a próxima tentativa.
    await aplicarVinculadas(c.env, c.ctx).catch((e) => console.error("Anotações vinculadas", e?.stack || e));
    const [{ results }, cat] = await Promise.all([
      db.prepare(`SELECT * FROM anotacoes ${status === "todas" ? "" : "WHERE status = ?2"} ORDER BY data DESC, criada DESC LIMIT ?1`).bind(...(status === "todas" ? [lim] : [lim, status])).all(),
      catalogo(db),
    ]);
    return { anotacoes: await Promise.all(results.map(async (x) => ({ ...anotacaoLegivel(x, cat), ...(x.status === "pendente" ? { candidatas: await candidatas(db, x) } : {}) }))) };
  },

  async confirmar_anotacao(a, c) {
    const db = c.env.DB;
    const an = (await lerAnotacao(db, a.anotacao_id)) || falhar("Anotação não encontrada");
    if (!["pendente", "vinculada"].includes(an.status)) falhar(`Anotação está ${an.status}`);
    const tx = (await db.prepare("SELECT id FROM transactions WHERE id = ?1").bind(a.transacao_id).first()) || falhar("Transação do banco não encontrada");
    const outra = await db.prepare("SELECT id FROM anotacoes WHERE transacao_id = ?1 AND status IN ('vinculada', 'aplicada', 'automatica') AND id != ?2").bind(tx.id, an.id).first();
    if (outra) falhar(`Essa transação já está ligada à anotação ${outra.id}`);
    const ligou = await db.prepare("UPDATE anotacoes SET status = 'vinculada', transacao_id = ?1, atualizada = ?2 WHERE id = ?3 AND status IN ('pendente', 'vinculada') RETURNING id").bind(tx.id, agoraTs(), an.id).all();
    if (!ligou.results.length) falhar("A anotação mudou de status agora: liste de novo.");
    const aplicadas = await aplicarVinculadas(c.env, c.ctx);
    const fim = await lerAnotacao(db, an.id);
    return { status: fim.status, mensagem: fim.status === "aplicada" ? "Aplicada: a transação já aparece com o novo título e categoria." : "Vinculada: será aplicada assim que o app importar a transação.", aplicadas };
  },

  async editar_anotacao(a, c) {
    const db = c.env.DB;
    let an = (await lerAnotacao(db, a.id)) || falhar("Anotação não encontrada");
    if (an.status === "aplicada") falhar("Anotação já aplicada: edite a transação com editar_transacao");
    if (an.status === "automatica") {
      if (!a.descartar && !a.desvincular) falhar("Anotação ligada sozinha pelo app: use desvincular ou descartar (desfaz a aplicação)");
      const r = await desfazerIa(c.env, c.ctx, { tx_id: an.transacao_id });
      if (r.status !== 200 && r.status !== 409) falhar(r.corpo.erro);
      an = await lerAnotacao(db, an.id);
    }
    const ts = agoraTs();
    if (a.descartar) {
      await db.prepare("UPDATE anotacoes SET status = 'descartada', atualizada = ?1 WHERE id = ?2").bind(ts, an.id).run();
      return { status: "descartada" };
    }
    const novo = { ...an };
    let cat;
    if (a.valor != null) novo.valor = exigirValor(a.valor);
    if (a.data != null) novo.data = exigirData(a.data);
    for (const k of ["descricao", "titulo", "nota", "conta"]) if (a[k] != null) novo[k] = texto(a[k]);
    if (!novo.descricao) falhar("descricao não pode ficar vazia");
    if (a.receita != null) novo.receita = a.receita ? 1 : 0;
    if (a.categoria === "") { novo.categoria = null; novo.subcategoria = null; }
    else if (a.categoria != null || a.subcategoria != null) {
      const r = resolverCategoria(cat ??= await catalogo(db), texto(a.categoria) ?? (a.subcategoria ? null : an.categoria), texto(a.subcategoria));
      novo.categoria = r.categoria;
      novo.subcategoria = r.subcategoria ?? null;
    }
    if (a.desvincular) { novo.status = "pendente"; novo.transacao_id = null; }
    await db.prepare("UPDATE anotacoes SET valor = ?1, data = ?2, receita = ?3, descricao = ?4, titulo = ?5, categoria = ?6, subcategoria = ?7, nota = ?8, conta = ?9, status = ?10, transacao_id = ?11, atualizada = ?12 WHERE id = ?13")
      .bind(novo.valor, novo.data, novo.receita, novo.descricao, novo.titulo, novo.categoria, novo.subcategoria, novo.nota, novo.conta, novo.status, novo.transacao_id, ts, an.id).run();
    return { anotacao: anotacaoLegivel(novo, cat ?? (await catalogo(db))), ...(novo.status === "pendente" ? { candidatas: await candidatas(db, novo) } : {}) };
  },

  async resumo(_a, c) {
    const b = await c.deps.baseCiclo();
    return { hoje: b.hoje, ciclo: { ...b.resumo, salario: b.config.salario ?? null }, para_revisar: b.revisar?.length ?? 0 };
  },

  async listar_contas(_a, c) {
    const db = c.env.DB;
    const { results } = await db.prepare("SELECT id, type, subtype, name, bank, balance, credit_limit, available_limit, due_date, closing_date FROM accounts ORDER BY type, name").all();
    const carteiras = (await linhasDe(db, "wallets")).filter((w) => !w.archived).map((w) => ({ pk: w.pk, nome: w.name }));
    return { contas_do_banco: results, carteiras_do_app: carteiras };
  },

  async listar_categorias(_a, c) {
    const cat = await catalogo(c.env.DB);
    const ativas = cat.categorias.filter((x) => !x.archived);
    return {
      categorias: ativas.filter((x) => !x.main_category_pk).sort((x, y) => (x.order ?? 0) - (y.order ?? 0)).map((x) => ({
        pk: x.pk, nome: x.name, receita: !!x.income, subcategorias: ativas.filter((y) => y.main_category_pk === x.pk).map((y) => ({ pk: y.pk, nome: y.name })),
      })),
    };
  },

  async buscar_transacoes(a, c) {
    const db = c.env.DB;
    const cat = await catalogo(db);
    const ate = exigirData(a.ate, hojeSP());
    const de = exigirData(a.de, somarDias(ate, -30));
    const lim = limite(a.limite, 50, 300);
    const offset = deslocamento(a.offset);
    let catPk = null;
    if (texto(a.categoria)) {
      const r = resolverCategoria(cat, a.categoria);
      catPk = r.subcategoria ?? r.categoria;
    }
    const carteira = texto(a.carteira) ? resolverCarteira(cat, a.carteira).pk : null;
    const busca = texto(a.texto) ? `%${a.texto.trim()}%` : null;
    const filtros = [epochDe(de), epochDe(somarDias(ate, 1)), busca, catPk, carteira, a.valor_min ?? null, a.valor_max ?? null];
    const fonte = `FROM espelho e LEFT JOIN transactions t ON e.pk = 'mb:' || t.id LEFT JOIN accounts ac ON ac.id = t.account_id
       WHERE e.tabela = 'transactions' AND e.deleted_at IS NULL
         AND json_extract(e.dados, '$.date_created') >= ?1 AND json_extract(e.dados, '$.date_created') < ?2
         AND (?3 IS NULL OR json_extract(e.dados, '$.name') LIKE ?3 OR json_extract(e.dados, '$.note') LIKE ?3 OR t.description LIKE ?3 OR t.merchant LIKE ?3 OR t.contraparte LIKE ?3)
         AND (?4 IS NULL OR json_extract(e.dados, '$.category_fk') = ?4 OR json_extract(e.dados, '$.sub_category_fk') = ?4)
         AND (?5 IS NULL OR json_extract(e.dados, '$.wallet_fk') = ?5)
         AND (?6 IS NULL OR abs(json_extract(e.dados, '$.amount')) >= ?6) AND (?7 IS NULL OR abs(json_extract(e.dados, '$.amount')) <= ?7)`;
    const [{ results }, total] = await Promise.all([
      db.prepare(`SELECT e.pk, e.dados, t.description, t.merchant, t.contraparte, ac.name AS conta ${fonte}
       ORDER BY json_extract(e.dados, '$.date_created') DESC, e.pk LIMIT ?8 OFFSET ?9`).bind(...filtros, lim, offset).all(),
      db.prepare(`SELECT count(*) AS n ${fonte}`).bind(...filtros).first("n"),
    ]);
    return { de, ate, transacoes: results.map((r) => transacaoLegivel(r.pk, JSON.parse(r.dados), cat, r)), ...pagina(offset, results.length, total) };
  },

  async editar_transacao(a, c) {
    const db = c.env.DB;
    const [atual, cat] = await Promise.all([linhaDe(db, "transactions", a.pk).then((l) => viva(l, "Transação não encontrada")), catalogo(db)]);
    const d = { date_time_modified: agoraS() };
    if (a.titulo != null) d.name = texto(a.titulo) || falhar("titulo vazio");
    if (a.nota != null) d.note = a.nota;
    if (a.valor != null) { const v = Number(a.valor); if (!Number.isFinite(v)) falhar("valor inválido"); d.amount = reais(v); }
    if (a.data != null) { d.date_created = epochDe(exigirData(a.data)); d.original_date_due = d.date_created; }
    if (a.carteira != null) d.wallet_fk = resolverCarteira(cat, a.carteira).pk;
    if (a.pago != null) d.paid = a.pago ? 1 : 0;
    if (a.categoria != null || a.subcategoria != null) {
      if (a.subcategoria === "" && a.categoria == null) d.sub_category_fk = null;
      else {
        const r = resolverCategoria(cat, texto(a.categoria) ?? (texto(a.subcategoria) ? null : atual.dados.category_fk), texto(a.subcategoria));
        if (r.categoria) d.category_fk = r.categoria;
        d.sub_category_fk = r.subcategoria ?? null;
      }
    }
    await gravar(c, [{ tabela: "transactions", pk: a.pk, dados: d }]);
    return { transacao: transacaoLegivel(a.pk, { ...atual.dados, ...d }, cat) };
  },

  async criar_transacao(a, c) {
    const db = c.env.DB;
    const cat = await catalogo(db);
    const r = resolverCategoria(cat, texto(a.categoria), texto(a.subcategoria));
    if (!r.categoria) falhar("categoria obrigatória");
    const pk = crypto.randomUUID();
    const quando = epochDe(exigirData(a.data, hojeSP()));
    const valor = exigirValor(a.valor);
    const dados = {
      transaction_pk: pk, paired_transaction_fk: null, name: texto(a.titulo) || falhar("titulo obrigatório"), amount: a.receita ? valor : -valor,
      note: a.nota ?? "", category_fk: r.categoria, sub_category_fk: r.subcategoria ?? null, wallet_fk: resolverCarteira(cat, a.carteira).pk,
      date_created: quando, date_time_modified: agoraS(), original_date_due: quando, income: a.receita ? 1 : 0, period_length: null, reoccurrence: null,
      end_date: null, upcoming_transaction_notification: 1, type: null, paid: a.pago === false ? 0 : 1, created_another_future_transaction: 0, skip_paid: 0,
      objective_fk: null, objective_loan_fk: null, budget_fks_exclude: null,
    };
    await gravar(c, [{ tabela: "transactions", pk, dados }]);
    return { transacao: transacaoLegivel(pk, dados, cat) };
  },

  async apagar_transacao(a, c) {
    const atual = viva(await linhaDe(c.env.DB, "transactions", a.pk), "Transação não encontrada");
    await gravar(c, [{ tabela: "transactions", pk: a.pk, dados: null, deleted_at: agoraTs() }]);
    return { apagada: a.pk, era: transacaoLegivel(a.pk, atual.dados, await catalogo(c.env.DB)) };
  },

  async ler_linhas(a, c) {
    if (!TABELAS_ESPELHO.includes(a.tabela)) falhar("Tabela desconhecida");
    const lim = limite(a.limite, 50, 500);
    const offset = deslocamento(a.offset);
    const filtro = `FROM espelho WHERE tabela = ?1 AND (?2 IS NULL OR pk = ?2) AND (?3 IS NULL OR dados LIKE ?3) ${a.incluir_apagadas ? "" : "AND deleted_at IS NULL"}`;
    const args = [a.tabela, a.pk ?? null, texto(a.texto) ? `%${a.texto.trim()}%` : null];
    const [{ results }, total] = await Promise.all([
      c.env.DB.prepare(`SELECT pk, dados, updated_at, deleted_at, aparelho ${filtro} ORDER BY server_at DESC, pk LIMIT ?4 OFFSET ?5`).bind(...args, lim, offset).all(),
      c.env.DB.prepare(`SELECT count(*) AS n ${filtro}`).bind(...args).first("n"),
    ]);
    return { linhas: results.map((r) => ({ ...r, dados: r.dados == null ? null : JSON.parse(r.dados) })), ...pagina(offset, results.length, total) };
  },

  async escrever_linha(a, c) {
    if (!TABELAS_ESPELHO.includes(a.tabela)) falhar("Tabela desconhecida");
    if (!a.campos || typeof a.campos !== "object" || Array.isArray(a.campos)) falhar("campos deve ser um objeto");
    const atual = await linhaDe(c.env.DB, a.tabela, a.pk);
    const existe = atual && !atual.deleted_at;
    if (!existe && !a.nova) falhar("Linha não existe: mande nova=true com todas as colunas para criar");
    const dados = { ...a.campos };
    if (a.tabela !== "_config" && existe && "date_time_modified" in atual.dados && !("date_time_modified" in dados)) dados.date_time_modified = agoraS();
    await gravar(c, [{ tabela: a.tabela, pk: a.pk, dados }]);
    return { linha: { tabela: a.tabela, pk: a.pk, dados: existe ? { ...atual.dados, ...dados } : dados } };
  },

  async apagar_linha(a, c) {
    if (!TABELAS_ESPELHO.includes(a.tabela)) falhar("Tabela desconhecida");
    const atual = viva(await linhaDe(c.env.DB, a.tabela, a.pk), "Linha não encontrada");
    await gravar(c, [{ tabela: a.tabela, pk: a.pk, dados: null, deleted_at: agoraTs() }]);
    return { apagada: { tabela: a.tabela, pk: a.pk }, era: atual.dados };
  },

  async consultar_sql(a, c) {
    const sql = String(a.sql ?? "").trim().replace(/;\s*$/, "");
    if (!/^(select|with)\b/i.test(sql)) falhar("Só SELECT ou WITH");
    if (sql.includes(";")) falhar("Um comando só");
    if (SQL_PROIBIDO.test(sql)) falhar("Só leitura: o comando tem palavra de escrita");
    const { results: tabelas } = await c.env.DB.prepare("SELECT lower(name) AS n FROM sqlite_master WHERE type IN ('table', 'view')").all();
    conferirTabelas(sql, new Set(tabelas.map((t) => t.n)));
    const { results } = await c.env.DB.prepare(`SELECT * FROM (${sql}\n) LIMIT ${MAX_LINHAS_SQL + 1}`).all();
    return { linhas: results.slice(0, MAX_LINHAS_SQL), cortado: results.length > MAX_LINHAS_SQL };
  },

  async atualizar_banco(_a, c) {
    return c.deps.atualizar();
  },

  async saude(_a, c) {
    return lerSaude(c.env);
  },

  async fila_revisao(a, c) {
    const db = c.env.DB;
    const dias = limite(a.dias, 10, 30);
    const [classificar, b, cat, cfg, pronto, { results: anots }] = await Promise.all([
      paraClassificar(c.env, dias), c.deps.baseCiclo(), catalogo(db), configIa(c.env), espelhoPronto(c.env),
      db.prepare("SELECT * FROM anotacoes WHERE status = 'pendente' AND data >= ?1 ORDER BY data DESC LIMIT 30").bind(somarDias(hojeSP(), -30)).all(),
    ]);
    const [para_revisar, anotacoes_pendentes] = await Promise.all([
      paraRevisar(c.env, b.revisar),
      Promise.all(anots.map(async (x) => ({ ...anotacaoLegivel(x, cat), candidatas: await candidatas(db, x) }))),
    ]);
    return {
      hoje: b.hoje, aplicar_ia_ligado: pronto && cfg.auto && cfg.claude,
      para_classificar: classificar,
      para_revisar,
      outros_para_revisar: (b.revisar ?? []).filter((i) => i.tipo !== "pix_recebido").map((i) => ({ tipo: i.tipo, data: i.data ?? null, descricao: i.descricao ?? null, valor: i.valor ?? null })),
      anotacoes_pendentes,
    };
  },

  async aplicar_ia(a, c) {
    if (!Array.isArray(a.itens) || !a.itens.length) falhar("itens obrigatório");
    if (a.itens.length > MAX_ITENS) falhar(`No máximo ${MAX_ITENS} itens por chamada`);
    const cat = await catalogo(c.env.DB);
    const itens = a.itens.map((x) => {
      const it = { tipo: x?.tipo, tx_id: texto(x?.tx_id), titulo: texto(x?.titulo), anotacao_id: texto(x?.anotacao_id), reembolso_de: texto(x?.reembolso_de), motivo: texto(x?.motivo)?.slice(0, 300) };
      if (!it.tx_id) return { ...it, erro: "tx_id obrigatório" };
      if (!it.motivo) return { ...it, erro: "motivo obrigatório" };
      if (it.tipo !== "classificar") return it;
      try {
        const r = resolverCategoria(cat, texto(x.categoria), texto(x.subcategoria));
        return { ...it, titulo: it.titulo?.slice(0, 60) ?? null, category_fk: r.categoria, sub_category_fk: r.subcategoria ?? null };
      } catch (e) {
        return { ...it, erro: e.message };
      }
    });
    const r = await aplicarClaude(c.env, c.ctx, itens);
    if (r.recusado) falhar(r.recusado);
    return r;
  },

  async enviar_resumo(a, c) {
    const r = await enviarResumo(c.env, { titulo: texto(a.titulo), texto: texto(a.texto) }, c.deps.enviarPendentes);
    if (r.erro) falhar(r.erro);
    return r;
  },
};

// ---------- JSON-RPC ----------

const INSTRUCOES = `RenanCash: finanças pessoais do Renan (BRL, fuso America/Sao_Paulo).
Quando o Renan contar um gasto ("gastei 45 no almoço"), chame anotar_gasto com valor, descrição e, se der para inferir, título curto e categoria do app (veja listar_categorias). O banco lança a transação até ~24 h depois.
O app liga sozinho a anotação quando há exatamente 1 transação compatível (status automatica). Com 0 ou 2+, chame listar_anotacoes, mostre as candidatas e só chame confirmar_anotacao depois do ok dele. Nunca confirme sozinho.
Antes de apagar qualquer coisa, confirme com ele.
fila_revisao, aplicar_ia e enviar_resumo são da revisão diária agendada (prompt em docs/ia-revisao-diaria.md). Numa conversa, só chame aplicar_ia ou enviar_resumo com o ok do Renan.`;

// Conector de revisão (/mcp/revisao): a rotina das 21h só lê, aplica a revisão, manda o resumo e atualiza o banco. Sem SQL livre nem escrita genérica.
const PERMITIDAS_REVISAO = new Set(["aplicar_ia", "enviar_resumo", "atualizar_banco"]);
const INSTRUCOES_REVISAO = `RenanCash, conector da revisão diária (BRL, America/Sao_Paulo). Siga o roteiro da rotina: fila_revisao, aplicar_ia só com certeza, enviar_resumo uma vez e atualizar_banco quando precisar. Só leitura e essas três ações; qualquer outra mudança é no conector completo.`;

const resultado = (id, result) => ({ jsonrpc: "2.0", id, result });
const erroRpc = (id, code, message) => ({ jsonrpc: "2.0", id: id ?? null, error: { code, message } });

const RETENCAO_CHAMADAS_DIAS = 90;
const NA_REVISAO = FERRAMENTAS.filter((f) => (f.annotations.readOnlyHint && f.name !== "consultar_sql") || PERMITIDAS_REVISAO.has(f.name));
const NOMES_REVISAO = new Set(NA_REVISAO.map((f) => f.name));

// Uma linha por tools/call, em segundo plano e sem os argumentos. Falha ao gravar nunca derruba a resposta.
function registrarChamada(c, ferramenta, ok, ms, erro) {
  const grava = c.env.DB.prepare("INSERT INTO mcp_chamadas (em, cliente, perfil, ferramenta, ok, ms, erro) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)")
    .bind(new Date().toISOString(), c.cliente, c.perfil, String(ferramenta ?? "?").slice(0, 80), ok ? 1 : 0, ms, erro ? String(erro).slice(0, 200) : null)
    .run().catch((e) => console.error("MCP: registro da chamada falhou", e?.message || e));
  c.ctx.waitUntil(grava);
}

// Faxina do registro (tick do backup): apaga o que passou de 90 dias.
export const limparChamadas = (db, agora = new Date()) =>
  db.prepare("DELETE FROM mcp_chamadas WHERE em < ?1").bind(new Date(agora.getTime() - RETENCAO_CHAMADAS_DIAS * 86400000).toISOString()).run();

async function chamar(msg, c) {
  const { id, method, params } = msg;
  if (method === "initialize") {
    const pedida = params?.protocolVersion;
    return resultado(id, {
      protocolVersion: VERSOES.includes(pedida) ? pedida : VERSOES[0],
      capabilities: { tools: { listChanged: false } },
      serverInfo: { name: "renancash", title: "RenanCash", version: "1.0.0" },
      instructions: c.perfil === "revisao" ? INSTRUCOES_REVISAO : INSTRUCOES,
    });
  }
  if (method === "ping") return resultado(id, {});
  if (method === "tools/list") return resultado(id, { tools: c.perfil === "revisao" ? NA_REVISAO : FERRAMENTAS });
  if (method === "tools/call") {
    const nome = params?.name;
    const inicio = Date.now();
    let erro = null;
    try {
      const f = Object.hasOwn(EXECUTAR, nome) ? EXECUTAR[nome] : null; // sem herdar constructor/toString do Object
      if (!f) {
        erro = "Ferramenta desconhecida";
        return erroRpc(id, -32602, "Ferramenta desconhecida: " + nome);
      }
      if (c.perfil === "revisao" && !NOMES_REVISAO.has(nome)) {
        erro = `Este conector (revisão) não permite ${nome}; use o conector completo`;
        return resultado(id, { content: [{ type: "text", text: erro }], isError: true });
      }
      const r = await f(params.arguments ?? {}, c);
      return resultado(id, { content: [{ type: "text", text: JSON.stringify(r) }], structuredContent: r });
    } catch (e) {
      if (!(e instanceof ErroGravacao)) console.error("MCP", nome, e?.stack || e);
      const msg = e?.message || String(e);
      erro = nome === "consultar_sql" ? "Erro no consultar_sql" : msg; // a mensagem do D1 pode repetir o comando, e o registro não guarda argumentos
      return resultado(id, { content: [{ type: "text", text: "Erro: " + msg }], isError: true });
    } finally {
      registrarChamada(c, nome, !erro, Date.now() - inicio, erro);
    }
  }
  return erroRpc(id, -32601, "Método não suportado: " + method);
}

// deps: { baseCiclo(), atualizar(), enviarPendentes(), limitar()? } vindos do index.js (evita import circular).
// perfil: "completo" (/mcp) ou "revisao" (/mcp/revisao); cliente: id do cliente OAuth (para o registro de chamadas).
export async function tratarMcp(request, env, ctx, deps, perfil = "completo", cliente = null) {
  if (request.method !== "POST") return new Response(null, { status: 405, headers: { allow: "POST" } });
  let corpo;
  try { corpo = await request.json(); } catch { return Response.json(erroRpc(null, -32700, "JSON inválido"), { status: 400 }); }
  const c = { env, ctx, deps, perfil, cliente };
  const lote = Array.isArray(corpo) ? corpo : [corpo];
  const respostas = [];
  let chamadas = 0;
  for (const msg of lote) {
    if (msg?.jsonrpc !== "2.0" || typeof msg.method !== "string") { if (msg?.id != null) respostas.push(erroRpc(msg.id, -32600, "Pedido inválido")); continue; }
    if (msg.id == null) continue; // notificação (notifications/initialized etc.)
    // O pedido HTTP já gastou 1 do limite; num lote, cada tools/call a mais gasta outro (senão um lote furaria as 120 por minuto).
    if (msg.method === "tools/call" && chamadas++ > 0 && deps.limitar && !(await deps.limitar())) {
      respostas.push(erroRpc(msg.id, -32000, "Muitas chamadas ao conector. Espere 1 minuto."));
      continue;
    }
    respostas.push(await chamar(msg, c));
  }
  if (!respostas.length) return new Response(null, { status: 202 });
  return Response.json(Array.isArray(corpo) ? respostas : respostas[0]);
}
