# Cashew original com banco automático

- Objetivo: o Cashew original, com as transações do banco entrando sozinhas.
- Pronto quando: no celular do Renan, as compras do Inter aparecem no app com a cara do Cashew original, sem digitar e sem duplicar.
- Fora do escopo: Início nova, Pendências, temas Bento/Editorial, IA, MCP, Saúde, Empréstimos por pessoa e rachar conta, web, widget, avisos do banco, migração de dados do app atual, mudança no Worker.
- Nível: 2 (app novo ao lado do atual, começa limpo, nenhum dado real migrado; publicação e importador passam por revisão Opus)
- Etapa: 7 de 7 Entregar e retro
- Próximo passo: o Renan atualiza pelo aviso de versão nova e usa a fila "Validar" (tarefa 9) junto com o QA de 3 dias (tarefa 6) e a conferência do saldo inicial (tarefa 7); depois, card do merge · com você
- Branch e PR: claude/focused-newton-9ygfku · https://github.com/renanrmsantos14/renancash/pull/133
- Protótipo: sem protótipo (a única tela nova é Configurações › Banco, com os componentes do próprio Cashew)
- Go: 24/12/2026 19:18 por Renan (card)
- PROD: ainda não
- Atualizado: 25/12/2026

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
| 24/12/2026 | Recursos Pro liberados no app novo | a loja não tem produto para o id novo; a tela de compra travaria o uso | Claude (técnica) |
| 24/12/2026 | Conta desconectada não lança, só reconhece | a cópia que ela guarda no servidor trazia de volta o que o banco apagou | Claude (técnica, achado da revisão) |
| 24/12/2026 | Leitura incremental (`desde`) continua; ler sempre completo foi descartado | a resposta completa traz tudo do servidor a cada abertura do app; tamanho não medido (sem acesso ao D1) | Claude (técnica) |
| 24/12/2026 | Token, contas, data de início, cursor e memória do importador em arquivos próprios, fora das configurações do Cashew | as configurações do Cashew vão para o backup e a exportação | Claude (técnica) |
| 24/12/2026 | Pagamento de fatura também é reconhecido pelo texto (só ele), com as expressões do servidor | chega sem categoria do banco; sem isso a fatura viraria receita no cartão e gasto em dobro na conta (C10) | Claude (técnica, achado da revisão) |
| 24/12/2026 | Sucessão de conta não exige o nome do banco | o Meu Pluggy não informa o banco; sem isso reconectar nunca continuaria a carteira (C8) | Claude (técnica, achado da revisão) |
| 24/12/2026 | O importador nunca remove transação que continua no banco | o atalho da "substituta" podia tirar uma compra viva quando havia duas iguais | Claude (técnica, achado da revisão) |
| 24/12/2026 | Banco local trocado (backup, app zerado) é reconhecido pelo registro de exclusões do próprio Cashew, não por sinais do app | mais preciso (o que o Renan apagou continua apagado) e tira um gancho do original | Claude (técnica, achado da revisão) |
| 24/12/2026 | Arquivo do banco (com o token) fora do backup automático do Android | o token dá leitura de todas as transações; num aparelho novo basta conectar de novo | Claude (técnica; assumido) |
| 24/12/2026 | A conta do banco segue as transações quando a carteira troca de chave (apagar a carteira principal do Cashew, juntar carteiras) | o Cashew passa outra carteira para a chave "0" com as transações dentro; tratar como apagada trazia de volta o que o Renan apagou e dividia o saldo | Claude (técnica, achado da revisão) |
| 24/12/2026 | Carteira apagada com transações é distinguida de carteira juntada ou trocada pelo registro de exclusões do Cashew (transação apagada até um minuto antes da carteira) | sem isso a conta seguia uma transação que o Renan tinha levado para outra carteira; marcar de novo passa a respeitar o que foi apagado uma a uma | Claude (técnica, achado da revisão) |
| 24/12/2026 | Fatura reconhecida pelo texto vale mais que título aprendido | título casa por trecho; um título curto ("inter") faria a fatura do cartão contar como gasto em dobro | Claude (técnica) |
| 24/12/2026 | Publicação: pré-release `app-teste` para o PR (trocada a cada push) e `app-v<versão>` na `main`; build `1000 + execução` | um endereço fixo para instalar durante o QA; número crescente para instalar por cima | Claude (técnica) |
| 24/12/2026 | Leitura automática ao voltar ao app no máximo a cada 5 minutos | o Cashew avisa "voltou ao app" até ao fechar a barra de notificações | Claude (técnica) |
| 24/12/2026 | Carteira principal apagada com transações da conta: a conta para, vista pela contagem de exclusões da carteira "0" no Cashew | a chave "0" nunca some (outra carteira assume); sem isso a conta passava a lançar na carteira errada, até noutra moeda | Claude (técnica, achado da revisão) |
| 24/12/2026 | Salvar na tela não recria carteira apagada; só marcar de novo a conta que a tela já mostrava parada. A tela confere as carteiras ao abrir | qualquer mudança salva (a data, outra conta) refazia a carteira que o Renan tinha apagado | Claude (técnica, achado da revisão) |
| 24/12/2026 | Arquivo do importador gravado na mesma transação do banco local, também na leitura | remoção gravada só no app parecia exclusão do Renan, e a transação que a substituía nunca entrava | Claude (técnica, achado da revisão) |
| 24/12/2026 | Conta marcada de novo vale como na primeira vez (carteira nova, salvo "Continua a carteira"); o registro acompanha a carteira | a tela mostra "Carteira nova"; devolver a antiga em silêncio contrariava a tela, e deixar o registro na antiga duplicava na reconexão | Claude (técnica; assumido) |
| 24/12/2026 | A regra da conta desconectada no banco fica no serviço; a tela manda só as marcadas | a regra estava na tela e sem teste com o serviço de verdade | Claude (técnica, achado da revisão) |
| 24/12/2026 | Exclusões do Cashew lidas na ordem de gravação e agrupadas por carteira apagada; contam todas as exclusões ainda não conferidas | duas exclusões entre duas leituras faziam a conta seguir uma transação levada para outra carteira, ou perder o que tinha saído com a primeira | Claude (técnica, achado da revisão) |
| 24/12/2026 | Só carteira em real vale para a conta; noutra moeda a conta para e retoma quando volta | o banco manda valores em real: R$ 3 entrava como US$ 3 | Claude (técnica, achado da revisão) |
| 24/12/2026 | O registro de conta desmarcada também segue as transações; o de conta parada não | a conta que a continua não reconhecia na carteira de agora o que já tinha entrado, e duplicava | Claude (técnica, achado da revisão) |
| 24/12/2026 | O registro guarda onde a transação entrou quando a conta muda de carteira | sem isso a transação parecia movida pelo Renan, e a que o banco substituía ficava duplicada | Claude (técnica, achado da revisão) |
| 24/12/2026 | Backup restaurado de antes de mexer nas carteiras fica como limite conhecido, sem regra própria | a regra testada acertava um caso e errava outro (conta posta de propósito na principal); não há sinal que diferencie | Claude (técnica) |
| 24/12/2026 | Conta parada fica na lista ao salvar outra mudança; marcada de novo, escolhe a carteira | ela perdia o aviso, virava "Nova" e não retomava quando a carteira voltava para real | Claude (técnica, achado da revisão) |
| 24/12/2026 | "Apagar todos os dados" do Cashew também apaga o arquivo do banco (gancho em `aboutPage.dart`, registrado na trava) | o token que lê as transações e a memória do importador ficavam no aparelho depois de zerar o app | Claude (técnica; assumido) |
| 24/12/2026 | Erro do banco local aparece só com o tipo do erro | o texto do SQLite trazia descrição e valor da transação; um print do erro levaria dado real | Claude (segurança, achado da revisão) |
| 24/12/2026 | Segurança: revisado, 2 achados corrigidos (erro com dados da transação; token que ficava depois de zerar o app) | o terceiro, sobre a chave de assinatura no CI, não nasce deste PR e está em Pendências | Claude |
| 24/12/2026 | O que o banco apagou e o Renan não tocou sai do app | evita duplicada quando o banco troca o id; a editada nunca sai | Renan (card de 24/12, 23:40) |
| 24/12/2026 | Trava da retro aprovada: teste de sequências aleatórias com invariantes no CI do app, em PR próprio sobre a branch da feature | os 11 defeitos da regra conta ↔ carteira só apareceram com sequências aleatórias | Renan (card de 24/12, 23:40) |
| 25/12/2026 | Saldo inicial automático na conta corrente: uma transação de ajuste de saldo para a carteira bater com o banco; depois só as transações mexem no saldo | no QA a carteira do Santander apareceu negativa: o app só somava as transações desde a data de início. Reajustar a cada leitura esconderia transação faltando ou duplicada | Renan (card de 25/12) |
| 25/12/2026 | A conta do saldo inicial é a do "Corrigir saldo total" do Cashew (saldo do banco menos o total da carteira), só na leitura completa, e vale o saldo inicial que está na carteira | a 1ª versão somava o que o importador tinha lançado por conta: a revisão com sondas achou 8 defeitos (4 altos) e as sequências aleatórias, saldo repetido | técnica |
| 25/12/2026 | O saldo inicial espera o servidor terminar a sincronização que gravou o saldo, e o saldo de todas as contas correntes da carteira | o servidor grava o saldo antes das transações: uma leitura no meio fazia o saldo nascer com o banco inteiro e o histórico entrar por cima (2ª revisão, achado alto) | técnica |
| 25/12/2026 | Data de início recuada não usa o saldo do banco: o saldo inicial intocado sempre vai para a data nova | numa leitura sem saldo o ajuste era pulado e as antigas entravam inteiras; e só a primeira atrasada era absorvida (2ª revisão) | técnica |
| 25/12/2026 | Atualizador no app novo, dentro do #133: aviso ao abrir e "Procurar atualização" em Configurações › Banco; sem merge por enquanto | o Renan pediu o merge para a atualização aparecer no app, mas o app novo não tinha atualizador: o merge sozinho não mudava nada; descartados: só o merge, e seguir baixando pelo link | Renan (card de 25/12) |
| 25/12/2026 | Dois canais: o APK de PR enxerga a pré-release `app-teste`, o da `main` só as `app-v*` | senão todo PR aberto viraria aviso de versão nova para quem usa o app oficial | Assumido, avisado no chat |
| 25/12/2026 | Fila de validação no #133: toda transação do banco espera "Confirmar", "Categoria" ou "Não sei"; faixa na tela inicial; notificação ao chegar e lembrete às 20h | o Renan gostava de validar uma a uma no RenanCash; o ruim era sugestão errada, tela confusa e antiga sem saída ("pode fazer tudo isso sem me consultar") | Renan (mensagem de 25/12) |
| 25/12/2026 | Sugestão de dívida por pessoa: só repete a ligação que ele já fez (empréstimo de longo prazo do Cashew), vem marcada e ele desmarca | "Sugere, eu confirmo" e Go do contrato da sugestão | Renan (cards de 25/12) |
| 25/12/2026 | Nada do backup do Cashew é importado: categorias, orçamento e pessoas ele recria à mão | escolha dele; os backups são dado real e não entram no repositório | Renan (card de 25/12) |
| 25/12/2026 | Quem atualiza começa a fila só com "A classificar"; a primeira leitura depois de atualizar é completa | sem isso todo o histórico viraria pendência antiga; e os nomes de quem pagou só vêm na leitura completa | Assumido |
| 25/12/2026 | Lembrete às 20h fixo, sem tela de ajuste | menor coisa que funciona; vira ajuste se ele pedir | Assumido |
| 25/12/2026 | Tela Validar refeita no formato "uma por vez" (protótipo A de três) | o Renan rejeitou a lista de cartões ("odiei a UI") e escolheu no card | Renan (card de 25/12) || 25/12/2026 | Importar do backup do Cashew por um botão no app: categorias, títulos ensinados e orçamento; sem as pessoas das dívidas | ele pediu as categorias prontas; devolver um banco para restaurar perderia o que o banco trouxesse no intervalo | Renan (card de 25/12) || 25/12/2026 | Tela Validar: categorias em grade com ícone (8 + Outra) e lista "A seguir" | retorno dele sobre o build 1017: "dá pra melhorar a UI e usar melhor o espaço da tela" | Renan (25/12) |
## Causas lidas no código (nível 2; não confirmadas com dado real)
- Duplicada: pendente e parcela futura são apagadas e regravadas a cada sincronização, e o id pode mudar; reconexão do banco traz ids novos para as mesmas transações.
- Antiga como nova: reconexão reimporta até 180 dias; pendente antiga puxa a janela para trás; todo upsert renova `updated_at`.
- Faltando: o app atual descarta de propósito transferência, fatura e aplicação; conta com mais de 10 páginas falha inteira.
- Presumindo: rachar conta automático (Pix recebido igual a um Pix enviado, mesma pessoa, em 30 dias) e categoria por regra ou IA.
- Não confirmado: o conector Cloudflare desta sessão não tem permissão de consulta ao D1.

## Tarefas e provas
| # | Tarefa | Depende de | Cenários (IDs da spec) | Modelo | Feita |
|---|---|---|---|---|---|
| 1 | Cópia fiel do Cashew em `app/`, ajustes de build, id, nome e ícone, "Checks do app" no CI e trava "original intacto" | — | C1 | Sonnet | 24/12: "Checks do app" verde, APK no artefato |
| 2 | Núcleo do importador em Dart puro, um teste por regra | 1 | C4 a C12 | Opus | 24/12: 62 testes, 3 passadas de simplificação e code-review; 24/12: volta de revisão sem defeito, 4 guardas ganharam teste |
| 3 | Ligação: conectar, puxar do servidor, gravar no banco local, rodar ao abrir e ao voltar ao app | 2 | C2, C4 a C9, C13 | Opus | 24/12: 66 testes com servidor falso e banco em memória (serviço e tela), 2 passadas de simplificação (4 defeitos corrigidos), revisão de bugs com 5 achados corrigidos; volta de revisão com sondas (38 casos e 400 sequências aleatórias): 11 achados, 9 corrigidos com teste e 2 de backup restaurado deixados como limite; 29 regras conferidas trocando a linha e vendo o teste falhar; revisão da etapa 6 contra a spec: 1 médio e 4 baixos, 3 corrigidos com teste, 1 na spec e 1 em Pendências (86 testes) |
| 4 | Tela Configurações › Banco (tela: skill escolhida em `ui-regras`) | 3 | C2, C3, C13 | Sonnet | 24/12: prints claro e escuro de 6 estados (`prints/`), simplificação, segunda lente (1 defeito e buracos de teste corrigidos) e acabamento com `emil-design-eng`; falta ver no celular |
| 5 | Publicação: APK assinado em pré-release `app-v*`, sem virar "latest" | 1 | C14 | Opus | 24/12: pré-release `app-teste` com APK assinado, `releases/latest` igual à de antes; revisão com 6 achados tratados |
| 6 | QA no celular do Renan por 3 dias | 4, 5 | C15 | — | 25/12: 1º achado, saldo do Santander negativo (tarefa 7) |
| 7 | Saldo inicial automático da conta corrente (achado do QA) | 2, 3 | C16 | Opus nas duas revisões | 25/12: regra no núcleo e ligação com o total da carteira do Cashew; 1ª revisão com sondas (8 achados, regra refeita); 2ª revisão (6 achados: 3 corrigidos, 3 viraram limite na spec); regras desfeitas uma a uma, todas pegas pelos testes; 400 sequências aleatórias com o saldo conferido |
| 8 | Atualizador: procurar o APK mais novo nas releases, baixar, conferir tamanho e SHA-256 e abrir o instalador | 5 | C17 | Opus na revisão | 25/12: portado do atualizador do app antigo; 24 testes e 21 regras desfeitas; revisão com 11 achados (o grave: Voltar durante o download derrubava a tela), 8 corrigidos; prints da linha nova; 25/12: provado no celular do Renan (1011 → 1012) |
| 9 | Fila de validação: fila, "Não sei", sugestão de dívida por pessoa, faixa na tela inicial e avisos | 3, 4 | C18 a C20 | Opus na revisão | 25/12: testes do núcleo, do serviço e da tela; prints claro e escuro; revisão Opus com 7 achados (1 alto: ação gravava a cópia velha da tela e podia duplicar ou desfazer edição), 6 corrigidos e 1 aceito como limite; 28 regras desfeitas, 26 acusadas e 2 equivalentes; falta o celular |

Como provar: 1 → "Checks do app" verde, APK no artefato e saída da trava; 2 e 3 → `flutter test` no CI (nível 4); 4 → prints claro e escuro no CI; 5 → API do GitHub mostra a `releases/latest` igual à de antes e a pré-release com `.apk` e `.sha256`; 6 → celular (nível 5).

## Ações críticas (só nível 3)
| # | Ação | Alvo real (ambiente, tabela, registros) | Simulação | Backup conferido | Plano de volta | Executada em |
|---|---|---|---|---|---|---|

## Pendências e fora de escopo
- Reembolso voltou em 26/12/2026, a pedido do Renan (ver `docs/features/reembolso/estado.md`): o app sugere, ele escolhe.
- Candidatos a voltar, um por vez: conferência de saldo banco × app, atualizador dentro do app novo, ciclo do salário, avisos do banco, web.
- Retirar `budget/`, o espelho, a IA e o MCP do Worker: só com o app novo em uso e a pedido.
- PR #132 (Mapa do dinheiro) fica parado.
- Login Google e backup no Drive não funcionam sem Firebase próprio (inferência; igual ao fork de hoje).
- Tarefa 4 precisa oferecer, para conta nova sem sucessão automática, "continua a carteira X": escolhida como conta à parte, repete na carteira nova o que já entrou (teste no núcleo).
- Segurança, fora deste PR: a `main` não tem proteção e a chave de assinatura é segredo de repositório, então qualquer branch com push consegue lê-la num workflow, com ou sem este PR. Endurecer pede proteção da `main`, segredos num `environment` restrito a ela e chave própria para o APK de teste (que deixaria de instalar por cima do publicado). Decisão do Renan.
- Aprender a categoria pela seleção múltipla e por subcategoria: o Cashew original não faz; candidato a voltar se fizer falta no QA.
- Conferência de saldo banco × app (avisar quando a carteira descola do banco) segue como candidato a voltar; o valor de partida ficou resolvido pelo saldo inicial.
- Servidor: sinal por conta de que as transações foram importadas (hoje a sincronização termina com sucesso mesmo com erro numa conta) e data da conta ao zerar o saldo de conexão removida. Sem eles o saldo inicial tem os dois limites escritos na spec.

## Retro
- A regra conta ↔ carteira (apagar, juntar, mover, trocar a moeda) foi escrita caso a caso. Três revisões por leitura não acharam o que 38 sondas e 400 sequências aleatórias acharam: 11 defeitos e duas voltas no serviço.
- A fronteira tela ↔ serviço (quem mantém a conta que a tela não manda) deu achado em três revisões seguidas: conta desconectada, conta parada sem aviso, conta parada ao salvar outra mudança. A regra mudou de lado sem um teste do contrato inteiro.
- Correção de revisor aplicada sem teste que falhasse sem ela: duas foram desfeitas, e a de backup restaurado saiu por acertar um caso e errar outro.
- Números e datas escritos à mão no estado e no PR (testes, regras conferidas, fuso) divergiram e pediram commits só de acerto.
- Trava da retro (aprovada no card da entrega), em PR próprio sobre a branch da feature (`claude/banco-sequencias-aleatorias`): 400 sequências aleatórias de carteiras dentro do `flutter test test/banco` do CI do app. A cada passo conferem que nada duplica, nada some, e que o saldo inicial nasce batendo com o banco, não se repete e não volta depois de apagado. Sozinha acusou 5 de 13 regras desfeitas: pega o defeito que só aparece com passos embaralhados e não substitui o teste por regra.
- Saldo inicial: a 1ª versão passou em 29 testes e em 17 trocas de regra, todos escritos por quem escreveu a regra, e tinha 8 defeitos. Quem achou foi o revisor com sondas próprias e o teste de sequências aleatórias. Os ajudantes de teste mandavam saldo fixo em toda conta, e por isso a falta da regra nunca apareceu antes do QA.
- Saldo inicial, 2ª revisão: o defeito mais grave não estava no app, estava na ordem em que o servidor grava (saldo antes das transações). Nenhum teste do app o mostraria: o servidor de mentira sempre respondia com tudo pronto. Regra que depende de dado de outro sistema pede ler como esse sistema grava.
