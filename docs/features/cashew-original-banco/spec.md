# Spec · Cashew original com banco automático

- Projeto: feature avulsa (refazer do RenanCash; o que voltar depois ganha spec própria)
- Objetivo: o Cashew original, com as transações do banco entrando sozinhas.
- Fora do escopo: Início nova, Pendências, temas Bento/Editorial, IA, MCP, Saúde, Empréstimos por pessoa e rachar conta, web, widget, avisos do banco, migração de dados do app atual, mudança no Worker.

## Regras do importador
- Mão única: o banco só acrescenta. Nunca altera nem recria o que o Renan editou ou apagou.
- Única remoção (assumido; confirmar com o Renan no card): transação que o banco apagou e que o Renan não tocou sai do app. Sem isso, id trocado pelo banco com aviso atrasado vira duplicada. Editada nunca sai. Anterior à data de início também fica: a substituta dela não entraria.
- Nunca presume: nada de reembolso, rachar conta, empréstimo ou vínculo entre transações. Só usa o que o banco informa.
- Só entra transação efetivada (`status != PENDING` e `scheduled = 0`), das contas escolhidas, com data igual ou posterior à data de início. A data de início só barra o que é novo: o que já entrou continua reconhecido em qualquer data.
- Conta desconectada (banco reconectado) não lança nem apaga: só serve para reconhecer o que já entrou. A conta nova assume a carteira da antiga quando é a única igual (tipo, subtipo e nome; o banco também, quando o servidor o informa); senão aparece como conta nova e o Renan diz na tela se ela continua uma carteira.
- Fora do app novo: carteira `mb:<id da conta>`, transação `mb:<id do Pluggy>`. Cartão inverte o sinal (no servidor compra é positiva).
- Pagamento de fatura e transferência com `entre_minhas = 1` entram na categoria de ajuste de saldo do Cashew (não contam como gasto nem receita). Também as categorias do banco de transferência entre contas do mesmo titular, investimento, renda fixa e variável, fundos, poupança, previdência e margem (a lista do servidor, menos imposto sobre investimento, que é gasto). Título ensinado não vence essa regra. Pelo texto da descrição, só o pagamento de fatura, que costuma chegar sem categoria: na conta, "pagamento de fatura" ou "pgto fatura"; no cartão, crédito que começa com "pagamento" (as mesmas expressões do servidor). Aplicação e resgate sem categoria do banco entram em "A classificar".
- Categoria aprendida: o título que o Cashew guarda ao corrigir uma transação vale para as próximas cuja descrição o contém, sem diferenciar maiúsculas e acentos; o final de parcela ou dia ("2/5") é ignorado.

## Limites conhecidos
- Compra pendente só aparece quando o banco efetiva; no cartão isso pode levar dias (inferência; medir no QA).
- Apagada pelo Renan pode voltar uma vez se o banco trocar o id e o aviso de remoção só chegar depois: até o aviso, para o importador são duas compras iguais, e essa precisa entrar (teste "limite conhecido").
- Banco apaga uma transação e é reconectado antes de o app sincronizar: ela fica no app (sobra visível, nada some).
- Carteira de uma conta que troca de chave sem as transações saírem do app (o Cashew faz isso ao apagar a carteira principal; também ao juntar duas carteiras): a conta passa a lançar onde as transações dela estão. Carteira apagada com transações da conta dentro: a conta para, até ser marcada de novo na tela, mesmo que alguma transação dela tenha ficado noutra carteira. Marcar de novo traz o que saiu com a carteira; o que o Renan apagou antes, uma a uma, continua apagado, e o que ele levou para outra carteira não entra outra vez.
- Vale para a carteira principal do Cashew: apagada com as transações da conta dentro, a conta para em vez de lançar na carteira que o Cashew põe no lugar dela. Marcada de novo, ganha carteira própria.
- Conta parada só volta por escolha: salvar outra mudança na tela (a data, outra conta) não recria a carteira apagada nem tira a conta da lista; o aviso continua. Marcada de novo, dá para escolher outra carteira. A tela confere as carteiras ao abrir, sem depender do servidor.
- Conta desmarcada e marcada de novo vale como na primeira vez: carteira própria, salvo se o Renan escolher "Continua a carteira". O que já tinha entrado por ela fica onde está e não entra outra vez, nem quando o banco é reconectado.
- "Saiu com a carteira" é lido do registro de exclusões do Cashew, na ordem em que ele gravou: transação apagada à mão menos de um minuto antes de a carteira ser apagada conta como apagada junto com ela. Vale também para a carteira que recebeu as transações (juntada, ou promovida a principal) e foi apagada depois, e para a principal apagada mais de uma vez entre duas leituras. Carteira nova escolhida na tela e apagada ainda vazia: a conta volta a lançar onde as transações dela estão.
- Carteira da conta passada para outra moeda (o banco manda valores em real): a conta para e retoma sozinha quando a carteira volta para real. Marcada de novo sem escolher outra carteira, é recusada enquanto a carteira dela estiver noutra moeda.
- A conta segue as transações, não o destino da junção: se a única transação dela tinha sido levada para outra carteira e a carteira da conta é juntada numa terceira, a conta passa a lançar onde a transação está.
- Backup restaurado de antes de apagar, juntar ou trocar a carteira de uma conta: a conta continua como ficou depois da mudança (parada, ou lançando na carteira para onde tinha ido). É preciso conferir as carteiras em Configurações › Banco; marcar de novo não duplica.
- Dois cartões iguais (mesmo nome, tipo e banco), um deles nunca marcado: se o banco reconectar os dois e só a conta nova do não marcado chegar na leitura, ela assume a carteira do outro. Com o outro marcado e parado, não assume.
- Backup restaurado: o que falta no app sem exclusão registrada pelo Cashew volta a entrar; o que o Renan apagou continua apagado.
- "Apagar todos os dados" do Cashew também desconecta o banco neste aparelho: o token, as contas escolhidas e a memória do importador saem junto. Conectando de novo, entra tudo a partir da data escolhida, inclusive o que tinha sido apagado à mão (o Cashew zera o registro de exclusões).
- "Desconectar" apaga o token só no aparelho. No servidor ele vale até ser revogado no painel, e cada conexão cria um token novo.
- O app aprende a categoria quando a transação é corrigida na tela de edição, uma a uma, e só a categoria principal. Trocar a categoria de várias pela seleção múltipla não ensina, nem a subcategoria (comportamento do Cashew original).
- A sincronização entre aparelhos do próprio Cashew (login Google) não é suportada junto com o banco: uma exclusão vinda de outro aparelho não fica registrada e a transação voltaria. O modo demonstração do Cashew apaga o registro de exclusões ao sair.
- A transação entra ao meio-dia do dia que o banco informa. Com o aparelho num fuso a doze horas ou mais de distância, ela aparece no dia vizinho e passa a contar como editada (não some, pode sobrar).
- Memória do importador perdida (aparelho novo, app reinstalado): ele reconstrói pelo que está no app. Nessas transações a remoção pelo banco deixa de valer, e o que foi apagado antes pode voltar uma vez.
- O token do servidor não vai para o backup automático do Android: num aparelho novo é preciso conectar de novo (inferência pela documentação do Android; não provado em aparelho).
- Ao abrir o app a leitura acontece sempre; ao voltar para ele, no máximo uma vez a cada cinco minutos. "Sincronizar agora" lê sempre.
- A conta nova que assume a carteira é reconhecida pela descrição (tipo, subtipo e nome); o servidor não manda o número da conta nem, no Meu Pluggy, o nome do banco. Desconectar uma conta e conectar outra de outro banco com o mesmo tipo e o mesmo nome faz a nova continuar a carteira da antiga.
- Pagamento de fatura é reconhecido pelo texto. Uma conta de terceiro que o banco descreva como "pagamento de fatura" (telefone, internet) entra como ajuste de saldo e precisa ser corrigida à mão a cada mês (não visto em dado real; conferir no QA).
- Transação editada cujo id o banco troca, com o aviso de remoção chegando depois: ficam as duas à vista (a editada e a nova). O importador não remove transação que continua no banco.
- Não confirmados com dado real: data da parcela no cartão e compra em moeda estrangeira.

## Cenários de aceite
Uma linha por cenário. O ID nunca muda nem é reaproveitado; cenário que sai vira `retirado`.

| ID | Cenário (ação → resultado) | Estado | Prova |
|---|---|---|---|
| C1 | Instalo o app novo → abre com as telas do Cashew original, em português, ao lado do RenanCash atual, que continua igual | não provado | APK compilado e assinado no [Checks do app](https://github.com/renanrmsantos14/renancash/pull/133/checks); abrir no celular é o QA (tarefa 6) |
| C2 | Configurações › Banco, informo a senha do painel → app conectado e as contas do banco listadas | passou (local) | testes do serviço e da tela com servidor falso, no [Checks do app](https://github.com/renanrmsantos14/renancash/pull/133/checks); servidor real no QA |
| C3 | Escolho as contas e a data de início → cada conta escolhida vira uma carteira; nada anterior à data entra | passou (local) | testes do serviço e da tela, no [Checks do app](https://github.com/renanrmsantos14/renancash/pull/133/checks); prints 2 e 5 em `prints/` |
| C4 | Compro no cartão ou faço um Pix → ao abrir o app a transação efetivada está na carteira certa, com data, valor e sinal certos, sem digitar | passou (local) | regras no núcleo (`dart test` em `app/packages/banco_nucleo`) e ligação com o Cashew (`flutter test test/banco`, servidor falso e banco do app em memória), no [Checks do app](https://github.com/renanrmsantos14/renancash/pull/133/checks); os ganchos de abrir e de voltar ao app só no celular |
| C5 | Abro o app várias vezes e o servidor reenvia a mesma transação → continua uma só | passou (local) | regras no núcleo (`dart test` em `app/packages/banco_nucleo`) e ligação com o Cashew (`flutter test test/banco`, servidor falso e banco do app em memória), no [Checks do app](https://github.com/renanrmsantos14/renancash/pull/133/checks) |
| C6 | Edito categoria, título ou valor de uma transação do banco → a próxima sincronização não desfaz | passou (local) | regras no núcleo (`dart test` em `app/packages/banco_nucleo`) e ligação com o Cashew (`flutter test test/banco`, servidor falso e banco do app em memória), no [Checks do app](https://github.com/renanrmsantos14/renancash/pull/133/checks) |
| C7 | Apago uma transação do banco → ela não volta | passou (local) | regras no núcleo (`dart test` em `app/packages/banco_nucleo`) e ligação com o Cashew (`flutter test test/banco`, servidor falso e banco do app em memória), no [Checks do app](https://github.com/renanrmsantos14/renancash/pull/133/checks) |
| C8 | Reconecto o banco (contas e transações chegam com ids novos) → nada do que já entrou entra de novo; duas compras iguais no mesmo dia continuam duas | passou (local) | regras no núcleo (`dart test` em `app/packages/banco_nucleo`) e ligação com o Cashew (`flutter test test/banco`, servidor falso e banco do app em memória), no [Checks do app](https://github.com/renanrmsantos14/renancash/pull/133/checks); se o banco mantém o nome da conta ao reconectar, só com dado real |
| C9 | Compra pendente ou parcela futura → não entra; entra uma vez quando é efetivada | passou (local) | regras no núcleo (`dart test` em `app/packages/banco_nucleo`) e ligação com o Cashew (`flutter test test/banco`, servidor falso e banco do app em memória), no [Checks do app](https://github.com/renanrmsantos14/renancash/pull/133/checks); a data real da parcela, só com dado real |
| C10 | Pago a fatura ou transfiro entre minhas contas → entra como ajuste de saldo, fora do gasto e da receita | passou (local) | regras no núcleo (`dart test`): entra na categoria de ajuste de saldo do Cashew, no [Checks do app](https://github.com/renanrmsantos14/renancash/pull/133/checks); que os totais a deixam de fora, ver no celular |
| C11 | Recebo um Pix de outra pessoa → entra como entrada simples, sem ligar a compra nenhuma | passou (local) | regra no núcleo (`dart test` em `app/packages/banco_nucleo`), no [Checks do app](https://github.com/renanrmsantos14/renancash/pull/133/checks) |
| C12 | Compra em lugar novo → entra em "A classificar" (decisão do Renan no card do Go); corrijo uma vez e as próximas do mesmo lugar entram na categoria certa | passou (local) | regras no núcleo (`dart test` em `app/packages/banco_nucleo`) e ligação com o Cashew (`flutter test test/banco`, servidor falso e banco do app em memória), no [Checks do app](https://github.com/renanrmsantos14/renancash/pull/133/checks); que corrigir na tela de edição ensina o app, ver no celular |
| C13 | Sem internet ou servidor fora → o app abre normal; Configurações › Banco mostra a última sincronização e o erro; nada é apagado | passou (local) | testes do serviço e da tela, no [Checks do app](https://github.com/renanrmsantos14/renancash/pull/133/checks); print 4 em `prints/`; abrir o app sem internet, no celular |
| C14 | O app novo é publicado → o RenanCash atual não oferece atualização para ele | passou (local) | API do GitHub: pré-release `app-teste` publicada e `releases/latest` continuou `v5.4.95+509`; o aviso no app atual, no celular |
| C15 | No celular do Renan, 3 dias de compras do Inter → todas aparecem, sem digitar e sem duplicar | pendente | — |

Estados: `pendente` · `em andamento` · `passou` · `passou (local)` · `falhou` · `não provado` · `retirado`.
`passou` só com prova na superfície que ele usa (link do print, vídeo, PR ou saída). Código pronto sem essa prova é `em andamento`.

## Dados e schema
- Servidor (Worker `renancash`, D1 `meu-banco`): nada muda. O app usa `POST /api/app/parear` (senha → token do aparelho) e `GET /api/sync?desde=` e lê só `contas`, `transacoes`, `removidas`, `agora`.
- App: schema do Cashew sem alteração (Drift, versão 46). Chaves com prefixo `mb:`. Token, endereço, contas escolhidas, data de início, cursor e a memória do importador ficam em arquivos próprios na pasta do app, fora das configurações do Cashew: assim o token não entra no backup nem na exportação.
- Base: cópia fiel de `jameskokoska/Cashew` no commit `9cfbe50` (v5.4.3+416), em `app/`.

## Quem depende do que muda
- App atual (`budget/`, `br.renan.meucashew`): não muda. O atualizador dele lê `releases/latest` e pega o primeiro `.apk`; por isso o app novo sai sempre como pré-release, que nunca é a `latest` (C14): `app-teste` para o APK de teste de um PR (cada push troca o APK) e `app-v<versão>` a cada mudança na `main`. O número de build cresce a cada execução do CI, então um APK novo instala por cima do anterior.
- `release-android.yml` e `deploy.yml`: não disparam com `app/`. O app novo tem workflows próprios.
- D1: o pareamento grava um token novo em `app_tokens` (uso normal; revogável no painel).
- Links `cashewapp.web.app`: os dois apps respondem a eles; o Android pergunta qual abrir. Fora do escopo.

## Irreversível
Nada. O token é revogável, a pré-release e a tag podem ser apagadas, e desinstalar o app novo não afeta o atual.
