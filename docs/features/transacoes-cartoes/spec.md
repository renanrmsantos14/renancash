# Spec · Transações em cartões

- Projeto: feature avulsa
- Objetivo: Transações com filtros em abas, total por dia, selo compacto, troca rápida de categoria e busca com total, quantidade e média
- Fora do escopo: Início, Validar, Orçamentos, servidor e app antigo (`budget/`)

## Cenários de aceite

| ID | Cenário (ação → resultado) | Estado | Prova |
|---|---|---|---|
| C1 | Abrir Transações → abas Tudo, Validar, Entradas, Fora e Não conta no lugar do funil e dos quatro blocos; cada dia num cartão | passou (local) | `painel_test`, prints/lista-antes-depois-escuro.png |
| C2 | Tocar numa aba → só as transações do grupo; aba sem nada diz "Nada em …"; sem orçamento geral não há aba Fora | passou (local) | `painel_test` |
| C3 | Título do dia → o total do que conta no orçamento naquele dia; dia só de entrada mostra a entrada | passou (local) | `painel_test`, prints/lista-antes-depois-escuro.png |
| C4 | Transação que não conta → linha fina, valor riscado e o motivo ao lado do nome; fora do orçamento → selo em texto sob o valor | passou (local) | `painel_test`, prints/lista-antes-depois-claro.png |
| C5 | Transação que espera no Validar → ponto azul; tocar na categoria, escolher outra → valida com a nova e avisa | passou (local) | `painel_test`, prints/validar-e-busca-escuro.png |
| C6 | Buscar → Total, Transações e Média do resultado (só o que conta); "Este ano", mês atual e "Tudo" trocam o período em um toque | passou (local) | `painel_test`, prints/validar-e-busca-escuro.png |
| C7 | Busca sem texto nem filtro → sem o cartão de total | passou (local) | `painel_test` |
| C8 | Claro e escuro → legível nos dois | passou (local) | prints/lista-antes-depois-claro.png, validar-claro.png, busca-claro.png |

## Dados e schema
Nenhuma mudança. A troca rápida grava pelo mesmo caminho do Validar (`ServicoBanco.validar`).

## Quem depende do que muda
- `transactionEntries.dart` (lista do Cashew, usada em várias telas): o cartão, o total e o filtro só valem dentro de `OQueConta`, que hoje só a tela de Transações monta.
- `transactionsSearchPage.dart`: ganha um bloco acima do resultado; os filtros do Cashew continuam.

## Irreversível
Nada. Volta com reversão do PR.
