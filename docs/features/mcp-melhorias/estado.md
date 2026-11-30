# MCP mais seguro e completo

- Nível: 2 (schema D1 novo, OAuth e segurança do conector)
- Etapa: 7 de 7 Entregar e retro
- Próximo passo: revisar o PR e dar o ok do merge (o merge publica o Worker) · com você
- Branch e PR: t3/mcp-melhorias · https://github.com/renanrmsantos14/renancash/pull/131
- Protótipo: sem protótipo (sem UI no app; só a tela de autorização muda o texto)
- Go: 29/11/2026 15:24 por Renan (card)
- PROD: ainda não
- Atualizado: 29/11/2026 23:14

## Decisões
| Data | Decisão | Por quê | Quem decidiu |
|---|---|---|---|
| 29/11/2026 | Implementar as melhorias 1 a 6 da auditoria; 7 e 8 ficam de fora | 7 e 8 dependem de suporte não confirmado | Renan |
| 29/11/2026 | Rate limit de 120 chamadas/min por cliente | Rajadas da rotina | Renan |
| 29/11/2026 | Registro das chamadas guardado 90 dias | Auditoria e relatório | Renan |
| 29/11/2026 | O perfil da rotina inclui `atualizar_banco` | A rotina pode puxar o banco antes de revisar | Renan |
| 29/11/2026 | Token sem `resource` sai completo; `listar_anotacoes` segue como leitura; o limite conta todo POST | A rota filtra o perfil mesmo com token completo; o vínculo só termina o que o Renan confirmou; documentado no README | Claude (técnica) |
| 29/11/2026 | Perfil por URL (`/mcp/revisao`) e token amarrado pelo `resource` | Defesa em profundidade sem escopo novo no OAuth | Claude (técnica) |

## Tarefas e provas
| # | Tarefa | Depende de | Cenário (ação → resultado) | Prova | Nível | Resultado |
|---|---|---|---|---|---|---|
| 1 | Annotations, `2025-11-25` e teste de contrato | — | 1, 2 | `node --test` | 4 | passou (local): `test/mcp-contrato.test.mjs`, 2 testes |
| 2 | Paginação em `buscar_transacoes` e `ler_linhas` | — | 5 | `node --test` | 4 | passou (local): teste de paginação em `test/mcp.test.mjs` |
| 3 | Lista branca do `consultar_sql` | — | 9 | `node --test` e `wrangler dev` | 4 | passou (local): aceitas e recusadas em `test/mcp.test.mjs` (inclui CTE com nome real, `main.x` e `IN tabela`); ao vivo, CTE + `main.mcp_oauth` recusado |
| 4 | Perfil `/mcp/revisao` e token amarrado | 1 | 6, 7, 8 | `node --test` e o `wrangler dev` local com curl | 4 | passou (local): testes + fluxo OAuth real no `wrangler dev` (5717): metadata, tela, `tools/list` filtrado, 403 do token de revisão em `/mcp` (`.verificacao/2026-11-29-t3-mcp-melhorias/ao-vivo.txt`) |
| 5 | Registro das chamadas, faxina e rate limit | 4 | 3, 4 | `node --test` e o `wrangler dev` com D1 local | 4 | passou (local): 4 testes (registro, corte em 200, faxina, 429); D1 local recebeu o schema sem erro; 429 só provado no teste (binding simulado) |
| 6 | Docs (README e `ia-revisao-diaria.md`) | 4 | — | leitura | 2 | passou (local): lido e conferido |
| 6b | Revisão do PR: `mcp_chamadas` no `TABELAS` do `migrar.mjs` e relógio do cron injetado no `enviarPendentes` | 5 | 3 | `node --test` às 00:52 BRT (no silêncio) | 4 | passou (local): 363/363; o teste do `migrar` agora cobre toda tabela e índice do `schema.sql` fora da base original e reprova sem a linha nova |
| 7 | Deploy e conferência em PROD (só leitura): discovery, 401 e `tools/list` | PR mergeado | 6, 8 | curl na URL real | 5 | não provado (depende do merge) |

## Ações críticas (só nível 3)
| # | Ação | Alvo real (ambiente, tabela, registros) | Simulação | Backup conferido | Plano de volta | Executada em |
|---|---|---|---|---|---|---|

## Pendências e fora de escopo
- Prompts MCP, resources, `outputSchema` e a spec 2026-07-28.
- Ação do Renan depois do deploy: adicionar o conector `/mcp/revisao` no claude.ai e trocar o conector da rotina.

## Retro
- Segurança: code-review high (Opus) achou bypasses da lista branca (CTE com nome de tabela real, `main.x`, `IN tabela`) e o lote JSON-RPC furando o limite; corrigidos com teste de regressão.
- Retrabalho: a lista branca por regex precisou de um 2º desenho (tabelas reais do `sqlite_master`). Lição: lista branca de SQL se testa com casos adversariais desde o 1º commit.
