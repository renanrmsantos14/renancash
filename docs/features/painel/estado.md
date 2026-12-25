# Painel (interface nova do RenanCash 2)

- Objetivo: abrir o app e ver o mês inteiro em blocos, achar um gasto pelo dia e validar com o polegar
- Pronto quando: cenários C1 a C16 da spec com prova; prints antes/depois em claro e escuro; `conferir-original.sh`, analyze, testes e "Checks do app" verdes
- Fora do escopo: redesenhar telas internas (só cara nova); `budget/`; servidor; fluidez no aparelho
- Nível: 2 (interface inteira, sem mudança de dado)
- Etapa: 4 de 7 Construção
- Próximo passo: base visual e barra flutuante · sozinho
- Branch e PR: `claude/pele-nova` · ainda não
- Protótipo: 2 · Painel
- Go: 25/12/2026 17:41 por Renan (tudo num PR)
- PROD: ainda não
- Atualizado: 25/12/2026 17:41

## Decisões
| Data | Decisão | Por quê | Quem decidiu |
|---|---|---|---|
| 25/12/2026 | Mudar a estrutura, não só a pele; as direções A, B e C saíram | "quero mudanças macro, realmente mudar UI" | Renan |
| 25/12/2026 | Estrutura "2 · Painel" | escolha entre três desenhos | Renan |
| 25/12/2026 | Refazer as telas principais; o resto só ganha a cara nova | escolha no card | Renan |
| 25/12/2026 | Escuro é o tema do dia a dia; claro também é entregue | card | Renan |
| 25/12/2026 | Grafite neutro e Inter; cor escolhida pinta só destaque | gosto registrado; card não respondido | assumido |
| 25/12/2026 | Telas novas em `app/lib/banco/painel/` | a trava do original já aceita essa pasta | assumido |

## Tarefas e provas
| # | Tarefa | Depende de | Cenários (IDs da spec) | Modelo | Feita |
|---|---|---|---|---|---|
| 1 | Base visual (cor, tipo, raio, movimento) e barra flutuante | — | C11, C13 a C16 | Sonnet | |
| 2 | Início em blocos | 1 | C1 a C3, C12 | Sonnet | |
| 3 | Dias (calendário e lista) | 1 | C3 a C5 | Sonnet | |
| 4 | Validar em baralho | 1 | C6, C7 | Sonnet | |
| 5 | Orçamentos e Mais | 1 | C8, C10 | Sonnet | |
| 6 | Lançar e editar | 1 | C9 | Opus | |
| 7 | Provas, revisão e PR | 2 a 6 | todos | Opus | |

## Pendências e fora de escopo
- Fluidez no aparelho: não provada na nuvem.

## Retro
-
