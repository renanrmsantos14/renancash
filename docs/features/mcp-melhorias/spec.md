# MCP mais seguro e completo

## Objetivo
Alinhar o servidor MCP do Worker (`apps/worker/src/mcp.js`) às boas práticas da spec MCP e da doc de conectores do Claude, e travar no servidor o que a rotina das 21h pode fazer.

## Fora de escopo
Prompts e resources MCP, `outputSchema`, suporte à spec 2026-07-28 (sem `initialize`) e remoção do lote JSON-RPC.

## Cenários de aceite
1. `tools/list` → toda ferramenta tem `title` e os quatro hints. Editar ou apagar tem `destructiveHint:true`; leitura tem `readOnlyHint:true`. Um teste de contrato garante isso.
2. `initialize` com `2025-11-25` → responde `2025-11-25`. Versão desconhecida → a mais nova.
3. Cada `tools/call` grava uma linha em `mcp_chamadas` com cliente, perfil, ferramenta, ok ou erro e duração; nunca os argumentos. Linhas com mais de 90 dias são apagadas no tick das 04h07.
4. Mais de 120 chamadas por minuto do mesmo cliente → HTTP 429 com mensagem dizendo quando tentar de novo.
5. `buscar_transacoes` e `ler_linhas` → devolvem `total`, `cortado` e `proximo_offset`. Com `offset`, continuam de onde pararam.
6. `POST /mcp/revisao` → `tools/list` só tem leitura (sem `consultar_sql`), `aplicar_ia`, `enviar_resumo` e `atualizar_banco`. Chamar outra ferramenta → erro dizendo que esse conector não permite.
7. Token emitido para `/mcp/revisao` (parâmetro `resource`) → recusado em `/mcp` com 403. O token do `/mcp` funciona nos dois.
8. `/.well-known/oauth-protected-resource/mcp/revisao` → `resource` aponta para `/mcp/revisao`. A tela de autorização diz o que esse conector pode fazer.
9. `consultar_sql` → só aceita as tabelas da lista branca (FROM/JOIN, mais os CTEs do próprio comando). Tabela fora dela, ou `sqlite_*`, → erro com a lista aceita.

## Dados e schema
- Tabela nova `mcp_chamadas (id, em, cliente, perfil, ferramenta, ok, ms, erro)`, com índice em `em`. Entra em `schema.sql` (aditivo, `IF NOT EXISTS`) e é aplicada pelo `migrar --remote` do Deploy Worker.
- `mcp_oauth.dados` dos tokens passa a guardar `{"perfil":"revisao"}` quando o `resource` pedido é `/mcp/revisao`. Os tokens já emitidos ficam sem perfil, que vale como completo.
- Binding novo de rate limit `LIMITE_MCP` (120 por 60 s) no `wrangler.toml`.

## Dependentes
- O conector atual do claude.ai (`/mcp`) continua igual: mesmo resource e mesmo escopo.
- A rotina das 21h precisa do conector novo "RenanCash revisão" (`/mcp/revisao`), e o conector completo sai dela. Isso é ação do Renan depois do deploy, e o `docs/ia-revisao-diaria.md` passa a dizer isso.
- Testes `test/mcp.test.mjs` e `test/revisao-claude.test.mjs`, além do README na seção "Conector MCP".

## Irreversível
Nada. A tabela é nova e o resto volta com revert e deploy.
