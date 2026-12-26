# Design · RenanCash 2 (Painel)

Vale para `app/lib/banco/painel/`. Os valores moram em `pele.dart` (`Tons`, `Letra`, `margem`, `raioBloco`); use-os, não cores ou tamanhos soltos.

## Base
- Escuro é o tema do dia a dia, em preto puro; o claro é entregue junto e todo print sai nos dois.
- Neutros e Inter. A cor de destaque escolhida pinta só destaque; verde só em entrada; laranja só em "fora do orçamento" e estouro; azul só em "espera no Validar".
- Todo valor com `R$` na frente (`dinheiro`).
- Sem gráfico de linha. O centro é o orçamento e a categoria.

## Estrutura
- Lista longa agrupa por dia; cada dia é um cartão (`CartaoDoDia`, raio `raioBloco`) com fio entre as linhas, e o título do dia leva o total à direita.
- Filtro de lista é aba de texto com traço embaixo e contagem só quando pede atenção. Nada de selo colorido nem de blocos de resumo acima da lista.
- O que não conta no orçamento encolhe: linha fina, ícone apagado, valor riscado, motivo ao lado do nome.
- Estado vai em texto pequeno sob o valor, não em selo com fundo.
- Ação frequente acontece na linha (trocar categoria); a tela cheia fica para o resto.
- Barra de vidro embaixo, só ícones, com Validar ao lado.

## Movimento
- Até 300 ms, desligado quando o sistema pede menos movimento. Lista não anima ao filtrar.

## Texto
- pt-BR, curto, sem jargão: "Não conta", "Fora do orçamento", "Nada em …".
- Nome comprido corta com reticências; letra 1,4 e tela de 320 px continuam legíveis.
