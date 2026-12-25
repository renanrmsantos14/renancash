# Spec · Painel (interface nova do RenanCash 2)

- Projeto: feature avulsa
- Objetivo: abrir o app e ver o mês inteiro em blocos, achar um gasto pelo dia e validar com o polegar
- Fora do escopo: redesenhar Configurações, metas, dívidas, contas e telas internas (só ganham a cara nova); app atual (`budget/`); servidor; medir fluidez no aparelho

Desenhos: [Início, Dias e Validar](prints/desenho-inicio-dias-validar.png) · [Orçamentos, lançar/editar e Mais](prints/desenho-orcamentos-editar-mais.png)

## Cenários de aceite

| ID | Cenário (ação → resultado) | Estado | Prova |
|---|---|---|---|
| C1 | Abrir o app → blocos com livre no mês, para validar, hoje, entrou, saiu e onde foi, com os números iguais aos do Cashew | pendente | — |
| C2 | Abrir sem orçamento, ou sem transação no mês → o bloco grande mostra entrou menos saiu; nada quebra nem mostra zero enganoso | pendente | — |
| C3 | Trocar o mês no Início ou em Dias → os números mudam para aquele mês | pendente | — |
| C4 | Abrir Dias → calendário com o gasto de cada dia; sem dia escolhido, a lista do mês aparece embaixo | pendente | — |
| C5 | Tocar num dia → só as transações dele; tocar na transação → abre a edição; busca e filtros seguem acessíveis | pendente | — |
| C6 | Validar: arrastar para a direita ou Confirmar → confirma com a categoria marcada; para a esquerda ou Pular → próxima, sem gravar; Não sei → grava como hoje | pendente | — |
| C7 | Validar sem pendência, carregando e com erro → cada estado com texto próprio | pendente | — |
| C8 | Orçamentos → cartões com quanto resta, barra e marca de hoje; tocar abre o orçamento; histórico e editar seguem acessíveis | pendente | — |
| C9 | Lançar e editar → valor no topo, categorias em linha e os demais campos em lista; salvar grava os mesmos dados de hoje | pendente | — |
| C10 | Mais → todo item do menu de hoje continua acessível | pendente | — |
| C11 | Barra flutuante e botão + → trocam de aba e lançam; voltar do Android funciona; nada fica coberto no fim da rolagem | pendente | — |
| C12 | Blocos extras ligados em "Editar página inicial" → aparecem abaixo dos blocos do Painel | pendente | — |
| C13 | Tema claro e escuro, fonte grande do sistema e tela de 320 px → legível, sem texto cortado | pendente | — |
| C14 | `materialYou`, cor de destaque e fonte escolhidas → continuam valendo; sem escolha, valem as da pele | pendente | — |
| C15 | Demais telas (Configurações, Banco, metas, dívidas) → mesma estrutura, cara nova | pendente | — |
| C16 | Animações comuns → até 300 ms, desligadas quando o sistema pede menos movimento | pendente | — |

## Dados e schema
Nenhuma mudança. As telas leem as consultas que o Cashew já tem e gravam pelas funções atuais (`app/lib/banco/validar.dart`, `addTransactionPage.dart`).

## Quem depende do que muda
- `homePageStateKey`, `transactionsListPageStateKey` e `budgetsListPageStateKey` (atualização das telas por `struct/settings.dart` e outras): as telas novas ficam dentro das atuais, então as chaves continuam.
- Tela larga (tablet, web): mantém a disposição do Cashew, só com a cara nova.
- Aviso do banco que abre Validar: C6.

## Irreversível
Nada nos dados. A troca de interface volta com reversão do PR.
