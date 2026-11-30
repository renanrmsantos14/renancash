---
name: verificar-mapa-dinheiro
description: "Verifica o Mapa do dinheiro (Análise › cartão 'Mapa do dinheiro'): diagrama de fluxo do mês com entradas à esquerda, saídas à direita, sobra ou falta como último ramo, toque que destaca o caminho, detalhe por subcategoria/estabelecimento/origem, troca de mês animada e leitura só do banco local. Use após mudar budget/lib/pages/mapaDinheiroPage.dart, budget/lib/struct/mapaDinheiro.dart, budget/lib/widgets/editorial/sankeyMapa.dart ou o atalho em budget/lib/pages/analiseOrcamentos.dart."
---
# Verificar Mapa do dinheiro

## Cobre
- `lib/struct/mapaDinheiro.dart` (puro, sem Flutter): `montarGrafoMapa` agrupa até 6 ramos + "Outras" (cinza, `agrupado`), põe a sobra como último ramo da direita e a falta como último da esquerda, e monta o detalhe de um ramo (`foco`: `sai:<cat>` abre por subcategoria se houver, senão por estabelecimento; `ent:<cat>` abre por origem; "Outras" abre nas categorias que juntou). `calcularLayoutMapa` e `LayoutMapa.lerp` (transição).
- `lib/widgets/editorial/sankeyMapa.dart`: painter, toque (nós e faixas), brilho no caminho selecionado, `corDoNoMapa` (mesma cor no gráfico e no painel).
- `lib/pages/mapaDinheiroPage.dart`: `mapaCarregarMes` (regras do Geral) e a tela (seletor de mês, resumo Entrou/Saiu/Sobrou, painel da seleção, estado vazio e de erro).
- Atalho: cartão `AtalhoMapaDinheiro` em `lib/pages/analiseOrcamentos.dart`.

## Regras que precisam valer
1. Só leitura: nada na tela cria, altera ou apaga transação.
2. Mês do calendário, com as regras do Geral: carteiras dele sem as arquivadas, transações que o Geral aceita (`budget: geral`), só pagas; fora empréstimo (mesmo em "A classificar"), dívida/crédito, ajuste de saldo, transferência, fatura e investimento. "A classificar" entra.
3. Rachadas como na Início: gasto rachado vale só a minha parte (`valorNaLista`), Pix de reembolso/troco (`ocultos`) fica de fora. Quando `meuBancoRachadas` muda, a tela limpa o cache e relê o mês.
4. Cada coluna soma o mesmo que o centro (entrou + falta = saiu + sobra).
5. Sem animação do app (Configurações › Animações) ou com "reduzir movimento" do sistema, tudo muda na hora.

## Como verificar
1. `cd budget && flutter test test/mapa_dinheiro_test.dart test/mapa_carregar_test.dart test/prints_mapa_dinheiro_test.dart` → 16 testes do módulo e do carregador (banco em memória: entra gasto e receita pagos; ficam fora crédito, não pago, transferência, Pix oculto e outro mês) + 6 de tela (resumo e sobra, tocar e abrir detalhe, estabelecimento, mês com falta e mês vazio, tocar no vazio, falha de leitura e recarga pelas rachadas). Os 9 de print ficam pulados sem `PRINTS=1`.
2. `flutter analyze` nos arquivos acima → 0 avisos.
3. Prints: `PRINTS=1 flutter test test/prints_mapa_dinheiro_test.dart --update-goldens` grava na raiz do repo em `.verificacao/prints/` `mapa_geral_<modo>`, `mapa_selecao_<modo>`, `mapa_detalhe_<modo>`, `mapa_falta_<modo>` (claro e escuro) e os quadros `anim/q*.png`. Abra os PNGs: rótulos sem cortar nem cruzar o meio, "Outras" em cinza, sobra na cor de destaque e falta na de alerta, mesma cor na barrinha do painel e no ramo.
4. GIF (sem ffmpeg), na raiz do repo: `cd .verificacao/prints && convert -delay 6 -loop 0 anim/q*.png -resize 390x -layers Optimize -colors 128 mapa_animacao.gif`.
5. No aparelho (não provável no CI): Análise › "Mapa do dinheiro" com dados reais; totais de Entrou/Saiu batem com o resumo do mês da tela Transações para as mesmas carteiras.

## Casos de borda
- Dois toques rápidos em "mês anterior" andam dois meses (`_alvo`), e não passa do mês atual.
- Toque num nó que está sumindo na transição conta como toque no vazio.
- Mês empatado (diferença < meio centavo) não mostra sobra nem falta, e o resumo mostra "Sobrou R$ 0,00".
- O cache do mês não acompanha transação nova enquanto a tela está aberta (só as rachadas): fechar e abrir de novo relê.
- Sem leitor de tela: o diagrama não tem rótulos de semântica (lacuna conhecida).
