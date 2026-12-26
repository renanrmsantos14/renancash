# Transações em cartões

- Objetivo: Transações com filtros em abas, total por dia, selo compacto, troca rápida de categoria e busca com total, quantidade e média
- Pronto quando: prints antes/depois da tela real no PR e checks verdes
- Fora do escopo: Início, Validar, Orçamentos, servidor e app antigo (`budget/`)
- Nível: 2 (várias partes da tela, sem mudança de dado)
- Etapa: 6 de 7 Revisão (PR)
- Próximo passo: Renan confere os prints e dá o ok do merge
- Branch e PR: `claude/happy-carson-27wkn5` · [#144](https://github.com/renanrmsantos14/renancash/pull/144) aberto
- Protótipo: C (dias em cartões) com a busca do D
- Go: 26/12/2026 por Renan (card)
- PROD: ainda não (merge na `main` publica)
- Atualizado: 26/12/2026 19:50

## Decisões
| Data | Decisão | Por quê | Quem decidiu |
|---|---|---|---|
| 26/12/2026 | Protótipo C, "mais moderno e consolidado"; a busca com total do D entra junto | escolha entre quatro desenhos | Renan |
| 26/12/2026 | Dias em cartões | escolha entre três visuais | Renan |
| 26/12/2026 | Filtros em abas de texto | escolha entre três; pediu os selos de filtro mais modernos | Renan |
| 26/12/2026 | A aba Validar usa a mesma fila da tela Validar | um número só para a mesma coisa | assumido |
| 26/12/2026 | O funil sai do topo; os filtros completos ficam na busca | as abas cobrem o uso do dia a dia | assumido |
| 26/12/2026 | Escolher a categoria na linha já valida a transação | é o que o Validar faz ao confirmar | assumido |
| 26/12/2026 | Linha fina mostra só o motivo (ou "Não conta" sem motivo) | "Não conta · Ainda não paga" cortava no celular | assumido |
| 26/12/2026 | Total e média da busca somam só o que conta | bate com o total do dia e com o Início | assumido |

## Tarefas e provas
| # | Tarefa | Depende de | Cenários (IDs da spec) | Modelo | Feita |
|---|---|---|---|---|---|
| 1 | Spec, estado e print de antes | — | — | principal | sim |
| 2 | Lista: abas, cartões por dia, total do dia, selo compacto, linha fina | 1 | C1 a C4, C8 | principal | sim |
| 3 | Para validar: ponto azul e troca rápida de categoria | 2 | C5 | principal | sim |
| 4 | Busca com total, quantidade e média | 1 | C6, C7 | principal | sim |
| 5 | Revisão, qualidade, verificação e PR | 2 a 4 | todos | Sonnet (revisores) | sim |

Provado até: testes de tela e prints gerados pelo teste (local). Falta: o app no aparelho, que só sai do APK do "Checks do app".

## Pendências
- Juntar o par de reembolso (recebido e enviado) numa linha só.
- Resultado da busca agrupado por mês e em cartões, como a lista.
- "Desfazer" no aviso da troca rápida de categoria.
- Troca rápida: tocar a categoria-mãe de uma pendente que tinha subcategoria apaga a subcategoria (igual ao "Outra categoria" do Validar).
- Tela de 320 px com letra grande: o rótulo "Fora do orçamento" aperta o título da linha.
- O campo da busca mostra "Procurar..." mesmo quando abre com texto.
- Seletor de categoria da troca rápida e o da tela Validar fazem o mesmo: juntar quando mexer no Validar.
- Eficiência: a busca lê o resultado inteiro uma segunda vez para o resumo, e o dia em cartão monta todas as linhas do dia de uma vez. Sem efeito visível hoje; rever se a lista pesar.

## Retro
- Decisão de gosto pede imagem antes do card: o primeiro card só com texto voltou como "quero imagens, protótipos".
