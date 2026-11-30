# MCP mais seguro e completo

- Nível: 2 (schema D1 novo, OAuth e segurança do conector)
- Etapa: 5 de 7 Construir
- Próximo passo: construir as tarefas 1 a 6 · sozinho
- Branch e PR: t3/mcp-melhorias · ainda não
- Protótipo: sem protótipo (sem UI no app; só a tela de autorização muda o texto)
- Go: 29/11/2026 15:24 por Renan (card)
- PROD: ainda não
- Atualizado: 29/11/2026 15:19

## Decisões
| Data | Decisão | Por quê | Quem decidiu |
|---|---|---|---|
| 29/11/2026 | Implementar as melhorias 1 a 6 da auditoria; 7 e 8 ficam de fora | 7 e 8 dependem de suporte não confirmado | Renan |
| 29/11/2026 | Rate limit de 120 chamadas/min por cliente | Rajadas da rotina | Renan |
| 29/11/2026 | Registro das chamadas guardado 90 dias | Auditoria e relatório | Renan |
| 29/11/2026 | O perfil da rotina inclui `atualizar_banco` | A rotina pode puxar o banco antes de revisar | Renan |
| 29/11/2026 | Perfil por URL (`/mcp/revisao`) e token amarrado pelo `resource` | Defesa em profundidade sem escopo novo no OAuth | Claude (técnica) |

## Tarefas e provas
| # | Tarefa | Depende de | Cenário (ação → resultado) | Prova | Nível | Resultado |
|---|---|---|---|---|---|---|
| 1 | Annotations, `2025-11-25` e teste de contrato | — | 1, 2 | `node --test` | 4 | |
| 2 | Paginação em `buscar_transacoes` e `ler_linhas` | — | 5 | `node --test` | 4 | |
| 3 | Lista branca do `consultar_sql` | — | 9 | `node --test` | 4 | |
| 4 | Perfil `/mcp/revisao` e token amarrado | 1 | 6, 7, 8 | `node --test` e o `wrangler dev` local com curl | 4 | |
| 5 | Registro das chamadas, faxina e rate limit | 4 | 3, 4 | `node --test` e o `wrangler dev` com D1 local | 4 | |
| 6 | Docs (README e `ia-revisao-diaria.md`) | 4 | — | leitura | 2 | |
| 7 | Deploy e conferência em PROD (só leitura): discovery, 401 e `tools/list` | PR mergeado | 6, 8 | curl na URL real | 5 | |

## Ações críticas (só nível 3)
| # | Ação | Alvo real (ambiente, tabela, registros) | Simulação | Backup conferido | Plano de volta | Executada em |
|---|---|---|---|---|---|---|

## Pendências e fora de escopo
- Prompts MCP, resources, `outputSchema` e a spec 2026-07-28.
- Ação do Renan depois do deploy: adicionar o conector `/mcp/revisao` no claude.ai e trocar o conector da rotina.

## Retro
-
