# Spec · Cashew original com banco automático

- Projeto: feature avulsa (refazer do RenanCash; o que voltar depois ganha spec própria)
- Objetivo: o Cashew original, com as transações do banco entrando sozinhas.
- Fora do escopo: Início nova, Pendências, temas Bento/Editorial, IA, MCP, Saúde, Empréstimos por pessoa e rachar conta, web, widget, avisos do banco, migração de dados do app atual, mudança no Worker.

## Regras do importador
- Mão única: o banco só acrescenta. Nunca altera nem recria o que o Renan editou ou apagou.
- Nunca presume: nada de reembolso, rachar conta, empréstimo ou vínculo entre transações. Só usa o que o banco informa.
- Só entra transação efetivada (`status != PENDING` e `scheduled = 0`), das contas escolhidas, com data igual ou posterior à data de início.
- Fora do app novo: carteira `mb:<id da conta>`, transação `mb:<id do Pluggy>`. Cartão inverte o sinal (no servidor compra é positiva).
- Pagamento de fatura e transferência com `entre_minhas = 1` entram na categoria de ajuste de saldo do Cashew (não contam como gasto nem receita).

## Cenários de aceite
Uma linha por cenário. O ID nunca muda nem é reaproveitado; cenário que sai vira `retirado`.

| ID | Cenário (ação → resultado) | Estado | Prova |
|---|---|---|---|
| C1 | Instalo o app novo → abre com as telas do Cashew original, em português, ao lado do RenanCash atual, que continua igual | pendente | — |
| C2 | Configurações › Banco, informo a senha do painel → app conectado e as contas do banco listadas | pendente | — |
| C3 | Escolho as contas e a data de início → cada conta escolhida vira uma carteira; nada anterior à data entra | pendente | — |
| C4 | Compro no cartão ou faço um Pix → ao abrir o app a transação efetivada está na carteira certa, com data, valor e sinal certos, sem digitar | pendente | — |
| C5 | Abro o app várias vezes e o servidor reenvia a mesma transação → continua uma só | pendente | — |
| C6 | Edito categoria, título ou valor de uma transação do banco → a próxima sincronização não desfaz | pendente | — |
| C7 | Apago uma transação do banco → ela não volta | pendente | — |
| C8 | Reconecto o banco (contas e transações chegam com ids novos) → nada do que já entrou entra de novo; duas compras iguais no mesmo dia continuam duas | pendente | — |
| C9 | Compra pendente ou parcela futura → não entra; entra uma vez quando é efetivada | pendente | — |
| C10 | Pago a fatura ou transfiro entre minhas contas → entra como ajuste de saldo, fora do gasto e da receita | pendente | — |
| C11 | Recebo um Pix de outra pessoa → entra como entrada simples, sem ligar a compra nenhuma | pendente | — |
| C12 | Compra em lugar novo → entra em "A classificar" (decisão do Renan no card do Go); corrijo uma vez e as próximas do mesmo lugar entram na categoria certa | pendente | — |
| C13 | Sem internet ou servidor fora → o app abre normal; Configurações › Banco mostra a última sincronização e o erro; nada é apagado | pendente | — |
| C14 | O app novo é publicado → o RenanCash atual não oferece atualização para ele | pendente | — |
| C15 | No celular do Renan, 3 dias de compras do Inter → todas aparecem, sem digitar e sem duplicar | pendente | — |

Estados: `pendente` · `em andamento` · `passou` · `passou (local)` · `falhou` · `não provado` · `retirado`.
`passou` só com prova na superfície que ele usa (link do print, vídeo, PR ou saída). Código pronto sem essa prova é `em andamento`.

## Dados e schema
- Servidor (Worker `renancash`, D1 `meu-banco`): nada muda. O app usa `POST /api/app/parear` (senha → token do aparelho) e `GET /api/sync?desde=` e lê só `contas`, `transacoes`, `removidas`, `agora`.
- App: schema do Cashew sem alteração (Drift, versão 46). Chaves com prefixo `mb:`. Token, endereço, contas escolhidas, data de início e cursor ficam nas preferências do app.
- Base: cópia fiel de `jameskokoska/Cashew` no commit `9cfbe50` (v5.4.3+416), em `app/`.

## Quem depende do que muda
- App atual (`budget/`, `br.renan.meucashew`): não muda. O atualizador dele lê `releases/latest` e pega o primeiro `.apk`; por isso o app novo sai como pré-release com tag `app-v*` (C14).
- `release-android.yml` e `deploy.yml`: não disparam com `app/`. O app novo tem workflows próprios.
- D1: o pareamento grava um token novo em `app_tokens` (uso normal; revogável no painel).
- Links `cashewapp.web.app`: os dois apps respondem a eles; o Android pergunta qual abrir. Fora do escopo.

## Irreversível
Nada. O token é revogável, a pré-release e a tag podem ser apagadas, e desinstalar o app novo não afeta o atual.
