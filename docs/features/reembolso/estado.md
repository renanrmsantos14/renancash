# Reembolso (RenanCash 2)

- Objetivo: Pix que não é gasto nem ganho para de contar, e o que alguém devolve desconta do gasto
- Pronto quando: em Validar e na edição dá para marcar "não conta" e "abater de um gasto"; entrada, saída, orçamento e saldo conferidos em teste; "Checks do app" verde e APK de teste no PR
- Fora do escopo: marcar sozinho; app antigo (`budget/`); servidor
- Nível: 1
- Contrato: confirmado e ampliado por Renan ("Os dois agora")
- Branch: `claude/reembolso`

## Decisões
| Data | Decisão | Por quê | Quem decidiu |
|---|---|---|---|
| 26/12/2026 | "Não conta" e "abater de um gasto" juntos | card | Renan |
| 26/12/2026 | O app sugere a outra ponta do Pix; nada é marcado sem toque | presumir era o que mais confundia (decisão de `cashew-original-banco`) | assumido |
| 26/12/2026 | Usar a categoria `'0'` e a despesa positiva do Cashew, sem coluna nova | as somas do Cashew já respeitam as duas | assumido |
| 26/12/2026 | O abatimento conta no mês em que o dinheiro voltou | é a data do banco; igual ao app antigo | assumido |
| 26/12/2026 | Só oferece gastos de até 60 dias em que o valor cabe | evita gasto negativo | assumido |
