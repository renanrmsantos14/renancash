# Painel (interface nova do RenanCash 2)

- Objetivo: abrir o app e ver para quais categorias o dinheiro foi, achar um gasto e validar com o polegar
- Pronto quando: cenários C1 a C16 da spec com prova; prints antes/depois em claro e escuro; `conferir-original.sh`, analyze, testes e "Checks do app" verdes
- Fora do escopo: redesenhar telas internas (só cara nova); `budget/`; servidor; fluidez no aparelho
- Nível: 2 (interface inteira, sem mudança de dado)
- Etapa: 6 de 7 Revisão (PR)
- Próximo passo: Renan testa o build do PR no celular
- Branch e PR: `claude/pele-nova` · aberto
- Protótipo: 2 · Painel
- Go: 25/12/2026 17:41 por Renan (tudo num PR)
- PROD: ainda não
- Atualizado: 25/12/2026 22:10

## Decisões
| Data | Decisão | Por quê | Quem decidiu |
|---|---|---|---|
| 25/12/2026 | Mudar a estrutura, não só a pele; as direções A, B e C saíram | "quero mudanças macro, realmente mudar UI" | Renan |
| 25/12/2026 | Estrutura "2 · Painel" | escolha entre três desenhos | Renan |
| 25/12/2026 | Refazer as telas principais; o resto só ganha a cara nova | escolha no card | Renan |
| 25/12/2026 | Escuro é o tema do dia a dia; claro também é entregue | card | Renan |
| 25/12/2026 | Neutros e Inter; cor escolhida pinta só destaque | gosto registrado; card não respondido | assumido |
| 25/12/2026 | Telas novas em `app/lib/banco/painel/` | a trava do original já aceita essa pasta | assumido |
| 25/12/2026 | Direção "B": preto puro, lista sem blocos, ícones coloridos | escolha entre três direções; as anteriores pareciam genéricas | Renan |
| 25/12/2026 | Sem gráfico de linha; o centro do Início é a categoria | "gráfico de linha pra mim não faz sentido" | Renan |
| 25/12/2026 | Três gráficos que deslizam sobre a lista parada: rosca, caminho do dinheiro, fora do normal | escolha entre seis visões | Renan |
| 25/12/2026 | "Normal" é a média dos 3 meses anteriores | card | Renan |
| 25/12/2026 | Aviso só acima de 20% da média e com 5% ou mais do que saiu; some se algum dos 3 meses não teve gasto | sem isso quase toda linha ganhava selo | assumido |
| 25/12/2026 | Barra de menu "C": vidro, só ícones, com Validar ao lado; sem botão de lançar | "pode tirar o botão de lançar e quero uma barra moderna" | Renan |
| 25/12/2026 | Validar do Painel em vez da lista "A seguir" do #135 | "Pular" já leva à próxima | assumido |
| 26/12/2026 | Início: cartão do orçamento do mês (quanto gastei, por dia, resta) e as categorias da maior para a menor; saem os três gráficos e o aviso de "acima do normal" | "o que realmente importa para mim é o orçamento e o que eu gastei dentro desse orçamento"; nove desenhos com gráfico recusados | Renan |
| 26/12/2026 | Cartão do Início em dois blocos: gastei (barra com "Hoje") e, em verde, quanto posso gastar por dia e quanto resta | escolha entre três; a linha de números soltos (por dia, resta, dias) "não gostei" | Renan |
| 26/12/2026 | Mês passado = período anterior do orçamento, contado a partir do de hoje | orçamento que não começa no dia 1 repetia período | assumido |
| 26/12/2026 | Todo valor com R$ na frente | "eu gosto de ver R$" | Renan |
| 26/12/2026 | A lista soma só o que conta no orçamento, no período dele; semana, 3 meses e ano ficam sem o cartão | o cartão e a lista têm que bater | assumido |

## Tarefas e provas
| # | Tarefa | Depende de | Cenários (IDs da spec) | Modelo | Feita |
|---|---|---|---|---|---|
| 1 | Base visual (cor, tipo, raio, movimento) e barra flutuante | — | C11, C13 a C16 | Sonnet | sim |
| 2 | Início por categoria | 1 | C1 a C3, C12 | Sonnet | sim |
| 3 | Transações por dia | 1 | C3 a C5 | Sonnet | sim |
| 4 | Validar em baralho | 1 | C6, C7 | Sonnet | sim |
| 5 | Orçamentos e Mais | 1 | C8, C10 | Sonnet | sim |
| 6 | Lançar e editar | 1 | C9 | Opus | sim |
| 7 | Provas, revisão e PR | 2 a 6 | todos | Opus | sim |

## Pendências e fora de escopo
- Fluidez no aparelho: não provada na nuvem.
- Lançar à mão no topo de Transações: assumido. Quem trocar o atalho "Transações" da barra perde esse +; restam a busca e o detalhe de conta.

## Retro
-
