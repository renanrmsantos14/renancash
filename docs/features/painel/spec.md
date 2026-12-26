# Spec · Painel (interface nova do RenanCash 2)

- Projeto: feature avulsa
- Objetivo: abrir o app e ver quanto gastei do orçamento do mês e em quais categorias, achar um gasto e validar com o polegar
- Fora do escopo: redesenhar Configurações, metas, dívidas, contas e telas internas (só ganham a cara nova); app atual (`budget/`); servidor; medir fluidez no aparelho

Desenhos do começo (a estrutura do Início e o calendário mudaram depois, ver `estado.md`): [Início, Dias e Validar](prints/desenho-inicio-dias-validar.png) · [Orçamentos, lançar/editar e Mais](prints/desenho-orcamentos-editar-mais.png)

## Cenários de aceite

| ID | Cenário (ação → resultado) | Estado | Prova |
|---|---|---|---|
| C1 | Abrir o app → quanto gastei do orçamento do mês, quanto dá por dia e quanto resta; embaixo, as categorias da maior para a menor | passou (local) | `painel_test`, prints/inicio-orcamento.png |
| C2 | Abrir sem gasto → "Nenhum gasto"; sem orçamento geral → o que saiu e "Novo orçamento"; estourado → quanto passei, sem "por dia"; mês passado → quanto sobrou | passou (local) | `painel_test`, prints/inicio-orcamento.png |
| C3 | Trocar mês ou período (semana, 3 meses, ano) no Início, ou o mês em Transações → os números mudam | passou (local) | `painel_test` |
| C4 | Tocar numa categoria → abrem ali as subcategorias e o que resta do limite; tocar numa subcategoria → as compras dela; sem subcategoria fica em Outros | passou (local) | `painel_test`, prints/inicio-lista.png |
| C5 | Transações → lista por dia; Saiu e Entrou filtram; tocar abre a edição; busca e filtros acessíveis | passou (local) | `painel_test` |
| C6 | Validar: arrastar para a direita ou Confirmar → confirma com a categoria marcada; para a esquerda ou Pular → próxima, sem gravar; Não sei → grava como hoje | passou (local) | `tela_validar_test`, prints/quadros-validar.png |
| C7 | Validar sem pendência, carregando e com erro → cada estado com texto próprio | passou (local) | `tela_validar_test`, prints/vazio.png |
| C8 | Orçamentos → quanto resta, barra e marca de hoje; tocar abre; histórico e editar acessíveis | passou (local) | `painel_test` |
| C9 | Lançar e editar → valor no topo, categorias em linha, demais campos em lista; salvar grava os mesmos dados | passou (local) | `painel_test` |
| C10 | Mais → todo item do menu do Cashew continua acessível | passou (local) | `painel_test` |
| C11 | Barra de vidro → troca de aba; ao lado, Validar com o número, que some sem pendente; lançar à mão fica no + do topo de Transações; nada fica coberto no fim da rolagem nem o botão próprio da página | passou (local) | `painel_test`, prints/quadros-barra.png |
| C12 | Blocos extras ligados em "Editar página inicial" → aparecem abaixo da lista | passou (local) | `painel_test` |
| C13 | Claro e escuro, letra 1,4 e tela de 320 px → legível; nome comprido corta com reticências | passou (local) | prints/depois-*.png, letra-grande-320.png |
| C14 | `materialYou`, cor de destaque e fonte escolhidas → continuam valendo | passou (local) | `painel_test` |
| C15 | Demais telas → mesma estrutura, cara nova | passou (local) | prints/depois-outras-telas.png |
| C16 | Animações comuns → até 300 ms, desligadas quando o sistema pede menos movimento | passou (local) | `painel_test`, prints/quadros-inicio.png |

## Dados e schema
Nenhuma mudança. As telas leem as consultas que o Cashew já tem e gravam pelas funções atuais (`app/lib/banco/validar.dart`, `addTransactionPage.dart`).

## Quem depende do que muda
- `homePageStateKey`, `transactionsListPageStateKey` e `budgetsListPageStateKey` (atualização das telas por `struct/settings.dart` e outras): as telas novas ficam dentro das atuais, então as chaves continuam.
- Tela larga (tablet, web): mantém a disposição do Cashew, só com a cara nova.
- Aviso do banco que abre Validar: C6.

## Irreversível
Nada nos dados. A troca de interface volta com reversão do PR.
