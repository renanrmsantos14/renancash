# Cashew original com banco automático

- Objetivo: o Cashew original, com as transações do banco entrando sozinhas.
- Pronto quando: no celular do Renan, as compras do Inter aparecem no app com a cara do Cashew original, sem digitar e sem duplicar.
- Fora do escopo: Início nova, Pendências, temas Bento/Editorial, IA, MCP, Saúde, Empréstimos por pessoa e rachar conta, web, widget, avisos do banco, migração de dados do app atual, mudança no Worker.
- Nível: 2 (app novo ao lado do atual, começa limpo, nenhum dado real migrado; publicação e importador passam por revisão Opus)
- Etapa: 5 de 7 Construir
- Próximo passo: tarefa 1 (cópia fiel do Cashew em app/ e Checks do app) · sozinho
- Branch e PR: claude/focused-newton-9ygfku · ainda não
- Protótipo: sem protótipo (a única tela nova é Configurações › Banco, com os componentes do próprio Cashew)
- Go: 24/12/2026 19:18 por Renan (card)
- PROD: ainda não
- Atualizado: 24/12/2026 19:18

## Decisões
| Data | Decisão | Por quê | Quem decidiu |
|---|---|---|---|
| 24/12/2026 | Caminho: Cashew original + banco (não app próprio, não Cashew da loja) | gostava do original; só o preenchimento manual incomodava | Renan (card) |
| 24/12/2026 | Nada do RenanCash atual volta na 1ª versão | manter simples; cada item só volta se fizer falta | Renan (card) |
| 24/12/2026 | Começar limpo; o app atual continua instalado e intacto | não trazer a confusão junto | Renan (card) |
| 24/12/2026 | O importador nunca presume (reembolso, rachar conta, empréstimo) | "entrava assumindo coisa errada" era o que mais confundia | Renan (card, texto livre) |
| 24/12/2026 | Base: cópia fiel do Cashew `9cfbe50` (v5.4.3+416) em `app/`, em vez de reverter `budget/` | 100 dos 212 arquivos do original foram alterados no fork | Claude (técnica) |
| 24/12/2026 | Worker não muda: o app usa `POST /api/app/parear` e `GET /api/sync?desde=` | já entregam o dado cru do banco; dedupe e regras ficam no app | Claude (técnica) |
| 24/12/2026 | Mão única, id `mb:<id do Pluggy>`, só efetivadas, data de início | cobre as causas lidas no código (abaixo) | Claude (técnica) |
| 24/12/2026 | App novo com outro applicationId, em pré-release com tag `app-v*` | o atualizador do app atual pega o 1º `.apk` da "latest" | Claude (técnica) |
| 24/12/2026 | Trava "original intacto": o CI falha se mudar arquivo do original fora da lista permitida | mudança espalhada pelas telas foi a origem da confusão | Claude (técnica) |
| 24/12/2026 | Um PR só, em commits por tarefa | a sessão cloud publica numa branch só; a cópia do original não é código nosso | Claude (técnica) |

## Causas lidas no código (nível 2; não confirmadas com dado real)
- Duplicada: pendente e parcela futura são apagadas e regravadas a cada sincronização, e o id pode mudar; reconexão do banco traz ids novos para as mesmas transações.
- Antiga como nova: reconexão reimporta até 180 dias; pendente antiga puxa a janela para trás; todo upsert renova `updated_at`.
- Faltando: o app atual descarta de propósito transferência, fatura e aplicação; conta com mais de 10 páginas falha inteira.
- Presumindo: rachar conta automático (Pix recebido igual a um Pix enviado, mesma pessoa, em 30 dias) e categoria por regra ou IA.
- Não confirmado: o conector Cloudflare desta sessão não tem permissão de consulta ao D1.

## Tarefas e provas
| # | Tarefa | Depende de | Cenários (IDs da spec) | Modelo | Feita |
|---|---|---|---|---|---|
| 1 | Cópia fiel do Cashew em `app/`, ajustes de build, id, nome e ícone, "Checks do app" no CI e trava "original intacto" | — | C1 | Sonnet | |
| 2 | Núcleo do importador em Dart puro, um teste por regra | 1 | C4 a C12 | Opus | |
| 3 | Ligação: conectar, puxar do servidor, gravar no banco local, rodar ao abrir e ao voltar ao app | 2 | C2, C4 a C9, C13 | Opus | |
| 4 | Tela Configurações › Banco (tela: skill escolhida em `ui-regras`) | 3 | C2, C3, C13 | Sonnet | |
| 5 | Publicação: APK assinado em pré-release `app-v*`, sem virar "latest" | 1 | C14 | Opus | |
| 6 | QA no celular do Renan por 3 dias | 4, 5 | C15 | — | |

Como provar: 1 → "Checks do app" verde, APK no artefato e saída da trava; 2 e 3 → `flutter test` no CI (nível 4); 4 → prints claro e escuro no CI; 5 → API do GitHub mostra a `releases/latest` igual à de antes e a pré-release com `.apk` e `.sha256`; 6 → celular (nível 5).

## Ações críticas (só nível 3)
| # | Ação | Alvo real (ambiente, tabela, registros) | Simulação | Backup conferido | Plano de volta | Executada em |
|---|---|---|---|---|---|---|

## Pendências e fora de escopo
- Candidatos a voltar, um por vez: reembolso com um toque (o Renan escolhe a compra; nunca automático), conferência de saldo banco × app, atualizador dentro do app novo, ciclo do salário, avisos do banco, web.
- Retirar `budget/`, o espelho, a IA e o MCP do Worker: só com o app novo em uso e a pedido.
- PR #132 (Mapa do dinheiro) fica parado.
- Login Google e backup no Drive não funcionam sem Firebase próprio (inferência; igual ao fork de hoje).

## Retro
-
